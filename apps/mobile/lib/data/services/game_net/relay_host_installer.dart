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
const String defaultRelayInstallerUrl =
    'https://github.com/garder500/noklyr/releases/latest/download/install-relay.sh';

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
    this.firewallSuspected = false,
    this.pendingTofuFirstSeen,
    this.pendingTofuMismatch,
    this.remoteOutput = '',
  });

  final bool ok;
  final String relayUrl;
  final String message;
  final bool alreadyRunning;
  final bool firewallSuspected;
  final HostKeyFirstSeenException? pendingTofuFirstSeen;
  final HostKeyMismatchException? pendingTofuMismatch;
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

  /// Vérifie que `<baseUrl>/health` répond `200 {"ok":true}` sous 3 s.
  Future<bool> probeHealth(String baseUrl) async {
    final normalized = RelayPreferences.normalizeBaseUrl(baseUrl);
    if (normalized == null) return false;
    final uri = Uri.parse('$normalized/health');
    final owned = httpClient == null;
    final client = httpClient ?? http.Client();
    try {
      final response =
          await client.get(uri).timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) return false;
      final decoded = jsonDecode(response.body);
      return decoded is Map && decoded['ok'] == true;
    } catch (_) {
      return false;
    } finally {
      if (owned) client.close();
    }
  }

  /// Génère la commande shell POSIX idempotente exécutée via SSH sur le Host.
  static String buildInstallCommand({
    required String publicUrl,
    int port = defaultRelayPort,
    String installerUrl = defaultRelayInstallerUrl,
  }) {
    final qUrl = _shQuote(publicUrl);
    final qBind = _shQuote('0.0.0.0:$port');
    final qInstaller = _shQuote(installerUrl);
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
if probe http://127.0.0.1:$port/health; then
  echo "NOKLYR_RELAY_ALREADY_RUNNING"
  exit 0
fi
tmp="\$(mktemp /tmp/noklyr-install-relay.XXXXXX.sh)"
trap 'rm -f "\$tmp"' EXIT
fetch $qInstaller > "\$tmp"
run_bash="bash"
if [ "\$(id -u)" -ne 0 ] && command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
  run_bash="sudo -n bash"
fi
\$run_bash "\$tmp" --from-release --bind $qBind --public-url $qUrl
if probe http://127.0.0.1:$port/health; then
  echo "NOKLYR_RELAY_READY"
else
  echo "NOKLYR_RELAY_NOT_HEALTHY" >&2
  exit 1
fi
''';
  }

  /// Installe (ou vérifie) `noklyr-relay` sur [node] via SSH, dans le respect
  /// strict du TOFU SSH.
  Future<RelayInstallOutcome> installOnNode({
    required SshNode node,
    NodesRepository? repository,
    String? publicUrlOverride,
    String? trustFingerprint,
    int port = defaultRelayPort,
  }) async {
    final targetUrl = RelayPreferences.normalizeBaseUrl(
          publicUrlOverride ?? defaultRelayUrlFor(node, port: port),
        ) ??
        defaultRelayUrlFor(node, port: port);

    final command = buildInstallCommand(
      publicUrl: targetUrl,
      port: port,
      installerUrl: installerUrl,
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
    final reachable = await probeHealth(targetUrl);
    if (reachable) {
      return RelayInstallOutcome(
        ok: true,
        relayUrl: targetUrl,
        alreadyRunning: alreadyRunning,
        message: alreadyRunning
            ? 'Relais déjà actif sur ${node.label}.'
            : 'Relais installé et actif sur ${node.label}.',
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
