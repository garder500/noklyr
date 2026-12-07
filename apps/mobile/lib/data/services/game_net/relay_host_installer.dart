/// Sélection d'un Host SSH public et installation automatique de `noklyr-relay`.
///
/// L'app filtre les nœuds SSH enregistrés dans l'onglet Nodes pour ne retenir
/// que les hôtes accessibles directement par Internet (en excluant Mesh/VPN,
/// réseaux locaux, Bastion et ReverseTunnel), sonde `/health`, et installe
/// `noklyr-relay` via SSH en 1 tap si nécessaire.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

import 'relay_preferences.dart';

const int defaultRelayPort = 8099;
const String targetRelayVersion = '0.2.0';
/// Canal flottant dédié au relais : jamais `releases/latest`, qui est partagé
/// avec les releases du compagnon (une seule « Latest » par dépôt).
const String defaultRelayInstallerUrl =
    'https://github.com/garder500/noklyr/releases/download/relay-latest/install-relay.sh';

/// Réponse structurée de `GET /health` d'un relais Noklyr.
class RelayHealthInfo {
  const RelayHealthInfo({
    required this.ok,
    this.version,
    this.maxPageBytes,
  });

  final bool ok;
  final String? version;
  final int? maxPageBytes;

  bool get isOutdated =>
      ok &&
      (version == null ||
          version!.isEmpty ||
          RelayHostInstaller.compareSemver(version!, targetRelayVersion) < 0);
}

typedef RelaySshExecutor = Future<SnippetExecutionResult> Function(
  SshNode node,
  String command, {
  SshKeyRecord? key,
  String? trustFingerprint,
});

/// Résultat structuré d'une tentative d'installation / vérification via SSH.
class RelayInstallOutcome {
  const RelayInstallOutcome({
    required this.ok,
    required this.relayUrl,
    required this.message,
    this.alreadyRunning = false,
    this.updated = false,
    this.firewallSuspected = false,
    this.pendingTofuFirstSeen,
    this.pendingTofuMismatch,
    this.health,
    this.remoteOutput = '',
  });

  final bool ok;
  final String relayUrl;
  final String message;
  final bool alreadyRunning;
  final bool updated;
  final bool firewallSuspected;
  final HostKeyFirstSeenException? pendingTofuFirstSeen;
  final HostKeyMismatchException? pendingTofuMismatch;
  final RelayHealthInfo? health;
  final String remoteOutput;
}

/// Filtre les Hosts publics éligibles, sonde `/health` et installe le relais.
class RelayHostInstaller {
  RelayHostInstaller({
    this.httpClient,
    SshService? sshService,
    this.execOverride,
    this.installerUrl = defaultRelayInstallerUrl,
  }) : _ssh = sshService ?? const SshService();

  final http.Client? httpClient;
  final SshService _ssh;
  final RelaySshExecutor? execOverride;
  final String installerUrl;

  /// Vrai uniquement pour un Host direct sur Internet (ni VPN/Mesh, ni LAN).
  static bool isEligiblePublicHost(SshNode node) =>
      node.accessMode == SshAccessMode.direct &&
      node.host.trim().isNotEmpty &&
      !SshService.isPrivateOrOverlayHost(node.host);

  static List<SshNode> eligibleHosts(List<SshNode> nodes) =>
      nodes.where(isEligiblePublicHost).toList(growable: false);

  /// URL directe par défaut sur le port du relais (`http://<host>:8099`).
  static String defaultRelayUrlFor(
    SshNode node, {
    int port = defaultRelayPort,
  }) {
    final host = node.host.trim();
    final formatted =
        host.contains(':') && !host.startsWith('[') ? '[$host]' : host;
    return 'http://$formatted:$port';
  }

  /// Compare deux versions semver (`"0.1.0"`, `"v0.2.0"`).
  static int compareSemver(String a, String b) {
    List<int> parse(String raw) {
      var cleaned = raw.trim();
      if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
        cleaned = cleaned.substring(1);
      }
      cleaned = cleaned.split(RegExp(r'[-+]')).first;
      final parts = cleaned.split('.');
      return List<int>.generate(
        3,
        (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
      );
    }

    final pa = parse(a);
    final pb = parse(b);
    for (var i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
    }
    return 0;
  }

  /// Interroge `<baseUrl>/health` sous 3 s et renvoie sa version si disponible.
  Future<RelayHealthInfo?> probeHealthInfo(String baseUrl) async {
    final normalized = RelayPreferences.normalizeBaseUrl(baseUrl);
    if (normalized == null) return null;
    final uri = Uri.parse('$normalized/health');
    final owned = httpClient == null;
    final client = httpClient ?? http.Client();
    try {
      final response =
          await client.get(uri).timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['ok'] != true) return null;
      final rawVer = decoded['version']?.toString().trim();
      final maxBytes = (decoded['maxPageBytes'] as num?)?.toInt();
      return RelayHealthInfo(
        ok: true,
        version: (rawVer == null || rawVer.isEmpty) ? null : rawVer,
        maxPageBytes: maxBytes,
      );
    } catch (_) {
      return null;
    } finally {
      if (owned) client.close();
    }
  }

  /// Vérifie que `<baseUrl>/health` répond `200 {"ok":true}` sous 3 s.
  Future<bool> probeHealth(String baseUrl) async =>
      (await probeHealthInfo(baseUrl))?.ok == true;

  /// Génère la commande shell POSIX idempotente exécutée via SSH sur le Host.
  static String buildInstallCommand({
    required String publicUrl,
    int port = defaultRelayPort,
    String installerUrl = defaultRelayInstallerUrl,
    bool forceUpdate = false,
  }) {
    final qUrl = _shQuote(publicUrl);
    final qBind = _shQuote('0.0.0.0:$port');
    final qInstaller = _shQuote(installerUrl);
    final preCheck = forceUpdate
        ? '''
was_running=0
if probe http://127.0.0.1:$port/health; then
  was_running=1
fi'''
        : '''
was_running=0
if probe http://127.0.0.1:$port/health; then
  echo "NOKLYR_RELAY_ALREADY_RUNNING"
  exit 0
fi''';
    return '''
set -eu
if command -v curl >/dev/null 2>&1; then
  fetch() { curl -fsSL "\$1"; }
  probe() { curl -fsS "\$1" >/dev/null 2>&1; }
elif command -v wget >/dev/null 2>&1; then
  fetch() { wget -qO- "\$1"; }
  probe() { wget -qO- "\$1" >/dev/null 2>&1; }
else
  echo "NOKLYR_NO_CURL_WGET" >&2
  exit 127
fi
$preCheck
tmp="\$(mktemp /tmp/noklyr-install-relay.XXXXXX.sh)"
trap 'rm -f "\$tmp"' EXIT
fetch $qInstaller > "\$tmp"
run_bash="bash"
if [ "\$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
  run_bash="sudo -n bash"
fi
\$run_bash "\$tmp" --from-release --bind $qBind --public-url $qUrl
if probe http://127.0.0.1:$port/health; then
  if [ "\$was_running" -eq 1 ]; then
    echo "NOKLYR_RELAY_UPDATED"
  else
    echo "NOKLYR_RELAY_READY"
  fi
else
  echo "NOKLYR_RELAY_NOT_HEALTHY" >&2
  exit 1
fi
''';
  }

  /// Met à jour `noklyr-relay` sur [node] via SSH en forçant le téléchargement
  /// de la dernière release, dans le strict respect du TOFU SSH.
  Future<RelayInstallOutcome> updateOnNode({
    required SshNode node,
    NodesRepository? repository,
    String? publicUrlOverride,
    String? trustFingerprint,
    int port = defaultRelayPort,
  }) =>
      installOnNode(
        node: node,
        repository: repository,
        publicUrlOverride: publicUrlOverride,
        trustFingerprint: trustFingerprint,
        port: port,
        forceUpdate: true,
      );

  /// Installe (ou vérifie) `noklyr-relay` sur [node] via SSH, dans le respect
  /// strict du TOFU SSH.
  Future<RelayInstallOutcome> installOnNode({
    required SshNode node,
    NodesRepository? repository,
    String? publicUrlOverride,
    String? trustFingerprint,
    int port = defaultRelayPort,
    bool forceUpdate = false,
  }) async {
    final targetUrl = RelayPreferences.normalizeBaseUrl(
          publicUrlOverride ?? defaultRelayUrlFor(node, port: port),
        ) ??
        defaultRelayUrlFor(node, port: port);

    final command = buildInstallCommand(
      publicUrl: targetUrl,
      port: port,
      installerUrl: installerUrl,
      forceUpdate: forceUpdate,
    );

    final SshResolvedContext ctx;
    try {
      ctx = repository != null
          ? await repository.resolveConnectionContext(node)
          : SshResolvedContext(node: node);
    } catch (error) {
      return RelayInstallOutcome(
        ok: false,
        relayUrl: targetUrl,
        message: 'Contexte SSH invalide : $error',
      );
    }

    final SnippetExecutionResult res;
    try {
      if (execOverride != null) {
        res = await execOverride!(
          ctx.node,
          command,
          key: ctx.key,
          trustFingerprint: trustFingerprint,
        );
      } else {
        res = await _ssh.execOneShot(
          ctx.node,
          command,
          key: ctx.key,
          trustFingerprint: trustFingerprint,
          jumpNode: ctx.jumpNode,
          jumpKey: ctx.jumpKey,
        );
      }
    } on HostKeyFirstSeenException catch (info) {
      return RelayInstallOutcome(
        ok: false,
        relayUrl: targetUrl,
        message: "Empreinte SSH de ${node.label} à confirmer (TOFU).",
        pendingTofuFirstSeen: info,
      );
    } on HostKeyMismatchException catch (info) {
      return RelayInstallOutcome(
        ok: false,
        relayUrl: targetUrl,
        message: "L'empreinte SSH de ${node.label} a changé (connexion bloquée).",
        pendingTofuMismatch: info,
      );
    } catch (error) {
      return RelayInstallOutcome(
        ok: false,
        relayUrl: targetUrl,
        message: 'Connexion SSH à ${node.label} impossible : $error',
      );
    }

    final output = res.combinedOutput;
    if (res.exitCode != 0) {
      return RelayInstallOutcome(
        ok: false,
        relayUrl: targetUrl,
        message: _errorMessageFor(res),
        remoteOutput: output,
      );
    }

    final alreadyRunning = res.stdout.contains('NOKLYR_RELAY_ALREADY_RUNNING');
    final updated = res.stdout.contains('NOKLYR_RELAY_UPDATED');
    final health = await probeHealthInfo(targetUrl);
    if (health != null && health.ok) {
      final verLabel =
          health.version != null ? ' (v${health.version})' : '';
      return RelayInstallOutcome(
        ok: true,
        relayUrl: targetUrl,
        alreadyRunning: alreadyRunning,
        updated: updated,
        health: health,
        message: updated
            ? 'Relais mis à jour$verLabel et actif sur ${node.label}.'
            : (alreadyRunning
                ? 'Relais déjà actif sur ${node.label}.'
                : 'Relais installé$verLabel et actif sur ${node.label}.'),
        remoteOutput: output,
      );
    }

    return RelayInstallOutcome(
      ok: false,
      relayUrl: targetUrl,
      alreadyRunning: alreadyRunning,
      firewallSuspected: true,
      message:
          'Le relais tourne sur ${node.label}, mais le port $port/tcp semble bloqué par un pare-feu (ex. sudo ufw allow $port/tcp).',
      remoteOutput: output,
    );
  }

  static String _errorMessageFor(SnippetExecutionResult res) {
    final err = res.stderr.trim();
    if (err.contains('NOKLYR_NO_CURL_WGET')) {
      return 'Ni curl ni wget n\'est installé sur le serveur cible.';
    }
    if (err.isNotEmpty) {
      final lastLine = err.split('\n').last.trim();
      if (lastLine.isNotEmpty) {
        return 'Installation échouée (code ${res.exitCode}) : $lastLine';
      }
    }
    return 'Installation échouée sur le serveur (code ${res.exitCode}).';
  }

  static String _shQuote(String value) =>
      "'${value.replaceAll("'", "'\"'\"'")}'";
}
