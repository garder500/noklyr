import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:noklyr/data/services/ssh_key_generator.dart';
import 'package:noklyr/data/services/ssh_proxy_socket.dart';
import 'package:noklyr/data/ssh/ssh_connection_pool.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:xterm/xterm.dart';

/// Thrown when connecting to a host whose SSH host key has not been trusted yet.
class HostKeyFirstSeenException implements Exception {
  HostKeyFirstSeenException({
    required this.host,
    required this.keyType,
    required this.fingerprint,
    this.nodeId,
    this.isJumpHost = false,
  });

  final String host;
  final String keyType;
  final String fingerprint;
  final String? nodeId;
  final bool isJumpHost;

  @override
  String toString() => 'Unverified host key ($keyType) for $host: $fingerprint';
}

/// Blocking MITM alert thrown when a known host presents a different SSH key.
class HostKeyMismatchException implements Exception {
  HostKeyMismatchException({
    required this.host,
    required this.expectedFingerprint,
    required this.actualFingerprint,
    this.nodeId,
    this.isJumpHost = false,
  });

  final String host;
  final String expectedFingerprint;
  final String actualFingerprint;
  final String? nodeId;
  final bool isJumpHost;

  @override
  String toString() =>
      'HOST KEY MISMATCH for $host! Expected $expectedFingerprint, got $actualFingerprint';
}

/// Un saut de la chaîne de bastions multi-sauts.
///
/// `SshService.connect(jumpChain: [...])` ouvre le socket direct/proxy vers le
/// premier saut, puis chaque saut suivant via `forwardLocal` sur le précédent.
/// Le nœud cible est raccordé au dernier saut.
class SshJumpHop {
  const SshJumpHop({
    required this.node,
    this.key,
    this.trustFingerprint,
  });

  final SshNode node;
  final SshKeyRecord? key;

  /// Empreinte approuvée (TOFU) ou à approuver pour ce saut.
  final String? trustFingerprint;
}

/// Génère le préambule shell (variables d'environnement + commande de
/// démarrage) à injecter **juste après** l'ouverture du shell distant.
///
/// Contrat : le préambule renvoyé se termine par un saut de ligne (ou est vide)
/// et ne contient que des `export` sûr-quotés suivis de la commande de
/// démarrage. L'appelant l'écrit tel quel dans le PTY (`shell.write`).
class SshShellPrelude {
  const SshShellPrelude._();

  static final RegExp _envName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  /// Construit `export K='V'; …; <startCommand>` ou `''` si rien à injecter.
  static String build(SshNode node) {
    final parts = <String>[];
    node.env.forEach((key, value) {
      if (!_envName.hasMatch(key)) return;
      parts.add("export $key=${quote(value)}");
    });
    final start = node.startCommand?.trim();
    if (start != null && start.isNotEmpty) parts.add(start);
    if (parts.isEmpty) return '';
    return '${parts.join('; ')}\n';
  }

  /// Quoting POSIX (`'` → `'\''`) : sûr pour valeurs multi-lignes ou `$`.
  static String quote(String value) => "'${value.replaceAll("'", "'\\''")}'";
}

/// Préambule shell d'un nœud (voir [SshShellPrelude.build]).
String buildShellPrelude(SshNode node) => SshShellPrelude.build(node);

/// Adapte un [Socket] `dart:io` (dont [openSshSocket]) en [SSHSocket].
class _SocketSshAdapter implements SSHSocket {
  _SocketSshAdapter(this._socket);

  final Socket _socket;

  @override
  Stream<Uint8List> get stream => _socket;

  @override
  StreamSink<List<int>> get sink => _socket;

  @override
  Future<void> get done => _socket.done;

  @override
  Future<void> close() => _socket.close();

  @override
  void destroy() => _socket.destroy();

  @override
  Future<void> flush() => _socket.flush();
}

/// Résultat d'une connexion SSH établie.
typedef SshConnection = ({
  SSHClient client,
  String fingerprint,
  SSHClient? jumpClient,
  String? jumpFingerprint,
  List<SSHClient> jumpClients,
});

/// Stage identifiers returned by [SshService.testConnection].
enum SshDiagStage {
  reachability,
  bastion,
  hostKey,
  authentication,
  shellProbe,
}

/// Single step outcome from [SshService.testConnection].
class SshConnectionDiagnosticStep {
  const SshConnectionDiagnosticStep({
    required this.stage,
    required this.label,
    required this.passed,
    required this.detail,
    this.latencyMs,
  });

  final SshDiagStage stage;
  final String label;
  final bool passed;
  final String detail;
  final int? latencyMs;
}

/// Progressive multi-step result from [SshService.testConnection].
class SshConnectionDiagnosticResult {
  const SshConnectionDiagnosticResult({
    required this.ok,
    required this.steps,
    required this.isPrivateNetwork,
    this.error,
    this.observedTargetFingerprint,
    this.observedJumpFingerprint,
    this.pendingTofuTarget,
    this.pendingTofuJump,
    this.mismatchTarget,
    this.mismatchJump,
    this.detectedOs,
  });

  final bool ok;
  final List<SshConnectionDiagnosticStep> steps;
  final bool isPrivateNetwork;
  final String? error;
  final String? observedTargetFingerprint;
  final String? observedJumpFingerprint;
  final HostKeyFirstSeenException? pendingTofuTarget;
  final HostKeyFirstSeenException? pendingTofuJump;
  final HostKeyMismatchException? mismatchTarget;
  final HostKeyMismatchException? mismatchJump;
  final String? detectedOs;
}

/// Generates ready-to-copy reverse tunnel commands to expose an isolated
/// machine behind NAT/CGNAT/firewall via a reachable SSH relay node.
class SshReverseTunnelHelper {
  const SshReverseTunnelHelper._();

  static ({String forwardCmd, String autosshCmd, String systemdUnit})
      buildCommands({
    required SshNode relayNode,
    int remotePort = 2222,
    String localTargetHost = '127.0.0.1',
    int localTargetPort = 22,
    String serviceName = 'noklyr-reverse-tunnel',
  }) {
    final portFlag = relayNode.port == 22 ? '' : ' -p ${relayNode.port}';
    final target = '${relayNode.username}@${relayNode.host}';
    final forwardSpec =
        '127.0.0.1:$remotePort:$localTargetHost:$localTargetPort';
    const sshOpts =
        '-N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3';

    final forwardCmd = 'ssh $sshOpts -R $forwardSpec$portFlag $target';
    final autosshCmd =
        'AUTOSSH_GATETIME=0 autossh -M 0 $sshOpts -R $forwardSpec$portFlag $target';

    final execStart = '/usr/bin/$autosshCmd';
    final systemdUnit = '''
[Unit]
Description=Noklyr Reverse SSH Tunnel ($remotePort -> $localTargetHost:$localTargetPort)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Restart=always
RestartSec=10
Environment=AUTOSSH_GATETIME=0
ExecStart=$execStart

[Install]
WantedBy=multi-user.target
'''.trim();

    return (
      forwardCmd: forwardCmd,
      autosshCmd: autosshCmd,
      systemdUnit: systemdUnit,
    );
  }
}

/// Live interactive SSH PTY session bound to an [xterm.Terminal].
class SshTerminalSession {
  SshTerminalSession({
    required this.node,
    required this.client,
    required this.shell,
    required this.terminal,
    required this._onClosed,
    this.jumpClient,
    this.jumpChainClients = const [],
  }) {
    _stdoutSub = shell.stdout
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(terminal.write);

    _stderrSub = shell.stderr
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(terminal.write);

    terminal.onOutput = (data) {
      shell.write(Uint8List.fromList(utf8.encode(data)));
    };

    terminal.onResize = (width, height, pixelWidth, pixelHeight) {
      shell.resizeTerminal(width, height, pixelWidth, pixelHeight);
    };

    shell.done.then((_) {
      isClosed = true;
      terminal.write('\r\n[Session closed]\r\n');
      jumpClient?.close();
      _onClosed();
    });
  }

  final SshNode node;
  final SSHClient client;
  final SSHClient? jumpClient;

  /// Tous les clients de la chaîne de bastions (multi-sauts), fermés avec la
  /// session. Vide en connexion directe.
  final List<SSHClient> jumpChainClients;

  final SSHSession shell;
  final Terminal terminal;
  final VoidCallback _onClosed;

  late final StreamSubscription<String> _stdoutSub;
  late final StreamSubscription<String> _stderrSub;
  bool isClosed = false;

  void sendText(String text) {
    if (isClosed) return;
    shell.write(Uint8List.fromList(utf8.encode(text)));
  }

  void sendBytes(List<int> bytes) {
    if (isClosed) return;
    shell.write(Uint8List.fromList(bytes));
  }

  Future<void> close() async {
    if (isClosed) return;
    isClosed = true;
    await _stdoutSub.cancel();
    await _stderrSub.cancel();
    shell.close();
    client.close();
    for (final hop in jumpChainClients) {
      if (identical(hop, jumpClient)) continue;
      hop.close();
    }
    jumpClient?.close();
  }
}

typedef VoidCallback = void Function();

/// Builds the `dartssh2` identity list for [node] from the Vault key [key].
///
/// Returns `null` for password / keyboard-interactive auth or when no key is
/// bound, so the caller falls back to [SSHClient.onPasswordRequest] or
/// [SSHClient.onUserInfoRequest]. For key auth the stored passphrase is
/// forwarded to [SSHKeyPair.fromPem] (positional `password`), which is what
/// decrypts an encrypted OpenSSH private key. Unencrypted keys have a `null`
/// passphrase and parse exactly as before.
///
/// Throws whatever `dartssh2` throws when the key is encrypted and the
/// passphrase is missing or wrong — that is the desired loud failure.
List<SSHKeyPair>? resolveIdentities(SshNode node, SshKeyRecord? key) {
  if (!node.authKind.usesKey || key == null) return null;
  return SSHKeyPair.fromPem(key.privateKeyPem, key.passphrase);
}

/// Détecte un prompt de type code à usage unique (2FA / OTP).
final RegExp _otpPromptPattern = RegExp(
  r'(code|otp|one[- ]?time|verification|verify|token|2fa|mfa|passcode|'
  r'authenticator|duo|radius|challenge)',
  caseSensitive: false,
);

/// Répond aux prompts `keyboard-interactive` (2FA / OTP / RADIUS).
///
/// Un prompt **sans écho** qui ressemble à un code reçoit `extraPassword` en
/// priorité (le code à usage unique), puis `password` ; un prompt **avec écho**
/// (nom d'utilisateur, question libre) reçoit `password`. Fonction pure pour
/// être testable sans serveur SSH.
List<String> answerKeyboardInteractive(
  SshNode node,
  List<SSHUserInfoPrompt> prompts,
) {
  final primary = node.password ?? '';
  final secondary = node.extraPassword ?? '';
  return [
    for (final prompt in prompts)
      if (!prompt.echo && _otpPromptPattern.hasMatch(prompt.promptText))
        (secondary.isNotEmpty ? secondary : primary)
      else
        (primary.isNotEmpty ? primary : secondary),
  ];
}


/// Stateless SSH transport service powered by `dartssh2`, supporting direct
/// overlay VPN links, native Bastion jump hosts (`forwardLocal`), and outbound
/// reverse tunnels.
class SshService {
  const SshService();

  /// Pool partagé de l'application : une seule connexion vivante par
  /// `(nœud, clé, bastion)`, commandes sérialisées, fermeture après inactivité.
  static SshConnectionPool get sharedPool =>
      _sharedPool ??= SshConnectionPool(service: const SshService());

  static SshConnectionPool? _sharedPool;

  /// Exécute [command] via [sharedPool] : pas de TCP + handshake + auth par
  /// appel, contrairement à [execOneShot] qui reste le transport one-shot.
  Future<SnippetExecutionResult> execPooled(
    SshNode node,
    String command, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) => sharedPool.exec(
    node,
    command,
    key: key,
    trustFingerprint: trustFingerprint,
    jumpNode: jumpNode,
    jumpKey: jumpKey,
    jumpTrustFingerprint: jumpTrustFingerprint,
  );

  /// Ferme toutes les connexions du [sharedPool].
  Future<void> closePooledConnections() => sharedPool.closeAll();

  /// Returns true for RFC1918, Tailscale/CGNAT (`100.64.0.0/10`), loopback,
  /// IPv6 ULA, or internal DNS names.
  static bool isPrivateOrOverlayHost(String rawHost) {
    final host = rawHost.trim().toLowerCase();
    if (host.isEmpty) return false;
    if (host == 'localhost' || host == '::1') return true;
    if (host.endsWith('.ts.net') ||
        host.endsWith('.tailscale.net') ||
        host.endsWith('.internal') ||
        host.endsWith('.local') ||
        host.endsWith('.lan') ||
        host.endsWith('.home') ||
        host.endsWith('.wg')) {
      return true;
    }

    final parsedIp = InternetAddress.tryParse(host);
    if (parsedIp == null) {
      return !host.contains('.');
    }

    if (parsedIp.type == InternetAddressType.IPv6) {
      final addr = parsedIp.address.toLowerCase();
      return parsedIp.isLoopback ||
          addr.startsWith('fc') ||
          addr.startsWith('fd') ||
          addr.startsWith('fe80');
    }

    final octets = parsedIp.rawAddress;
    if (octets.length != 4) return false;
    final a = octets[0];
    final b = octets[1];
    if (a == 10 || a == 127) return true;
    if (a == 192 && b == 168) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    // RFC 6598 CGNAT & Tailscale 100.64.0.0/10
    if (a == 100 && b >= 64 && b <= 127) return true;
    if (a == 169 && b == 254) return true;
    return false;
  }

  /// Lightweight TCP reachability + latency check on the SSH port.
  Future<int?> pingTcp(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final sw = Stopwatch()..start();
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      sw.stop();
      socket.destroy();
      return sw.elapsedMilliseconds;
    } catch (_) {
      return null;
    }
  }

  /// Connects an [SSHClient] enforcing TOFU host-key verification across
  /// Direct / Overlay VPN, Bastion Jump Host, multi-hop [jumpChain], outbound
  /// proxy and Reverse Tunnel modes.
  ///
  /// Set [trustFingerprint] (or [jumpTrustFingerprint], or each
  /// [SshJumpHop.trustFingerprint]) to accept a newly seen or reset
  /// fingerprint. [proxy] overrides `node.proxy` for the first socket.
  ///
  /// [agents] alimente l'agent forwarding (`SSHKeyPairAgent`) quand
  /// `node.agentForwarding` est vrai : l'appelant y passe les clés
  /// déverrouillées du Vault.
  Future<SshConnection> connect(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
    Duration timeout = const Duration(seconds: 8),
    List<SshJumpHop>? jumpChain,
    SshProxyConfig? proxy,
    List<SSHKeyPair> agents = const [],
  }) async {
    if (jumpChain != null && jumpChain.isNotEmpty) {
      return _connectViaChain(
        node: node,
        hops: jumpChain,
        key: key,
        trustFingerprint: trustFingerprint,
        proxy: proxy,
        timeout: timeout,
        agents: agents,
      );
    }

    if (node.accessMode == SshAccessMode.bastion) {
      if (jumpNode == null) {
        throw StateError(
          'Node "${node.label}" uses Bastion mode but no jump host is configured.',
        );
      }
      return _connectViaJump(
        node: node,
        forwardHost: node.host,
        forwardPort: node.port,
        key: key,
        trustFingerprint: trustFingerprint,
        jumpNode: jumpNode,
        jumpKey: jumpKey,
        jumpTrustFingerprint: jumpTrustFingerprint,
        proxy: proxy,
        timeout: timeout,
        agents: agents,
      );
    }

    if (node.accessMode == SshAccessMode.reverseTunnel && jumpNode != null) {
      return _connectViaJump(
        node: node,
        forwardHost: '127.0.0.1',
        forwardPort: node.tunnelRemotePort ?? node.port,
        key: key,
        trustFingerprint: trustFingerprint,
        jumpNode: jumpNode,
        jumpKey: jumpKey,
        jumpTrustFingerprint: jumpTrustFingerprint,
        proxy: proxy,
        timeout: timeout,
        agents: agents,
      );
    }

    final target = _dialTargetFor(node);
    final direct = await _connectSingleClient(
      node: node,
      hostOverride: target.host,
      portOverride: target.port,
      key: key,
      trustFingerprint: trustFingerprint,
      timeout: timeout,
      isJumpHost: false,
      proxy: proxy,
      agents: agents,
    );
    return (
      client: direct.client,
      fingerprint: direct.fingerprint,
      jumpClient: null,
      jumpFingerprint: null,
      jumpClients: const <SSHClient>[],
    );
  }

  /// Chaîne de bastions multi-sauts : socket (proxy/direct) vers le premier
  /// saut, puis un `forwardLocal` par saut, puis le nœud cible.
  Future<SshConnection> _connectViaChain({
    required SshNode node,
    required List<SshJumpHop> hops,
    required SshKeyRecord? key,
    required String? trustFingerprint,
    required SshProxyConfig? proxy,
    required Duration timeout,
    required List<SSHKeyPair> agents,
  }) async {
    if (hops.isEmpty) {
      throw StateError('Chaîne de bastions vide pour « ${node.label} ».');
    }
    final clients = <SSHClient>[];
    final fingerprints = <String>[];
    try {
      final first = hops.first;
      final socket = await openSshSocket(
        host: first.node.host,
        port: first.node.port,
        proxy: first.node.proxy ?? proxy,
        timeout: _connectTimeout(first.node, timeout),
      );
      final firstConn = await _connectWithSocket(
        socket: _SocketSshAdapter(socket),
        node: first.node,
        key: first.key,
        trustFingerprint: first.trustFingerprint,
        isJumpHost: true,
        agents: agents,
      );
      clients.add(firstConn.client);
      fingerprints.add(firstConn.fingerprint);

      for (final hop in hops.skip(1)) {
        final channel = await clients.last
            .forwardLocal(hop.node.host, hop.node.port)
            .timeout(_connectTimeout(hop.node, timeout));
        final conn = await _connectWithSocket(
          socket: channel,
          node: hop.node,
          key: hop.key,
          trustFingerprint: hop.trustFingerprint,
          isJumpHost: true,
          agents: agents,
        );
        clients.add(conn.client);
        fingerprints.add(conn.fingerprint);
      }

      final target = _dialTargetFor(node);
      final targetChannel = await clients.last
          .forwardLocal(target.host, target.port)
          .timeout(_connectTimeout(node, timeout));
      final targetConn = await _connectWithSocket(
        socket: targetChannel,
        node: node,
        key: key,
        trustFingerprint: trustFingerprint,
        isJumpHost: false,
        agents: agents,
      );

      return (
        client: targetConn.client,
        fingerprint: targetConn.fingerprint,
        jumpClient: clients.first,
        jumpFingerprint: fingerprints.first,
        jumpClients: List<SSHClient>.unmodifiable(clients),
      );
    } catch (_) {
      for (final client in clients) {
        client.close();
      }
      rethrow;
    }
  }

  Future<SshConnection> _connectViaJump({
    required SshNode node,
    required String forwardHost,
    required int forwardPort,
    required SshKeyRecord? key,
    required String? trustFingerprint,
    required SshNode jumpNode,
    required SshKeyRecord? jumpKey,
    required String? jumpTrustFingerprint,
    required Duration timeout,
    SshProxyConfig? proxy,
    List<SSHKeyPair> agents = const [],
  }) async {
    final jumpConn = await _connectSingleClient(
      node: jumpNode,
      key: jumpKey,
      trustFingerprint: jumpTrustFingerprint,
      timeout: timeout,
      isJumpHost: true,
      proxy: proxy,
      agents: agents,
    );
    try {
      final forwardSocket = await jumpConn.client
          .forwardLocal(forwardHost, forwardPort)
          .timeout(timeout);
      final targetConn = await _connectWithSocket(
        socket: forwardSocket,
        node: node,
        key: key,
        trustFingerprint: trustFingerprint,
        isJumpHost: false,
        agents: agents,
      );
      return (
        client: targetConn.client,
        fingerprint: targetConn.fingerprint,
        jumpClient: jumpConn.client,
        jumpFingerprint: jumpConn.fingerprint,
        jumpClients: List<SSHClient>.unmodifiable([jumpConn.client]),
      );
    } catch (_) {
      jumpConn.client.close();
      rethrow;
    }
  }

  /// Adresse réellement dialée pour [node] (tunnel sortant = loopback).
  ({String host, int port}) _dialTargetFor(SshNode node) => (
    host: node.accessMode == SshAccessMode.reverseTunnel
        ? '127.0.0.1'
        : node.host,
    port: node.accessMode == SshAccessMode.reverseTunnel
        ? (node.tunnelRemotePort ?? node.port)
        : node.port,
  );

  /// Timeout de connexion d'un nœud (`connectTimeoutSeconds`, 0 = hérité).
  Duration _connectTimeout(SshNode node, Duration fallback) =>
      node.connectTimeoutSeconds > 0
      ? Duration(seconds: node.connectTimeoutSeconds)
      : fallback;

  Future<({SSHClient client, String fingerprint})> _connectSingleClient({
    required SshNode node,
    String? hostOverride,
    int? portOverride,
    SshKeyRecord? key,
    String? trustFingerprint,
    required Duration timeout,
    required bool isJumpHost,
    SshProxyConfig? proxy,
    List<SSHKeyPair> agents = const [],
  }) async {
    final socket = await openSshSocket(
      host: hostOverride ?? node.host,
      port: portOverride ?? node.port,
      proxy: node.proxy ?? proxy,
      timeout: _connectTimeout(node, timeout),
    );
    return _connectWithSocket(
      socket: _SocketSshAdapter(socket),
      node: node,
      hostLabelOverride: hostOverride,
      key: key,
      trustFingerprint: trustFingerprint,
      isJumpHost: isJumpHost,
      agents: agents,
    );
  }

  Future<({SSHClient client, String fingerprint})> _connectWithSocket({
    required SSHSocket socket,
    required SshNode node,
    String? hostLabelOverride,
    SshKeyRecord? key,
    String? trustFingerprint,
    required bool isJumpHost,
    List<SSHKeyPair> agents = const [],
  }) async {
    String? verifiedFingerprint;
    Object? tofuError;

    List<SSHKeyPair>? identities = resolveIdentities(node, key);
    final connectTimeout = _connectTimeout(node, const Duration(seconds: 15));

    final hostLabel = hostLabelOverride ?? node.host;
    final client = SSHClient(
      socket,
      username: node.username,
      identities: identities,
      keepAliveInterval: node.keepAliveSeconds > 0
          ? Duration(seconds: node.keepAliveSeconds)
          : null,
      handshakeTimeout: connectTimeout,
      authTimeout: connectTimeout,
      onPasswordRequest:
          node.authKind == SshAuthKind.password ? () => node.password ?? '' : null,
      onUserInfoRequest: node.authKind == SshAuthKind.keyboardInteractive
          ? (request) => answerKeyboardInteractive(node, request.prompts)
          : null,
      agentHandler: node.agentForwarding && agents.isNotEmpty
          ? SSHKeyPairAgent(agents)
          : null,
      onVerifyHostKey: (type, fingerprintBytes) {
        final digest = sha256.convert(fingerprintBytes);
        final fp = 'SHA256:${base64Encode(digest.bytes).replaceAll('=', '')}';
        verifiedFingerprint = fp;

        final expected = trustFingerprint ?? node.hostKeyFingerprint;
        if (expected == null || expected.isEmpty) {
          tofuError = HostKeyFirstSeenException(
            host: isJumpHost ? 'Bastion $hostLabel' : hostLabel,
            keyType: type,
            fingerprint: fp,
            nodeId: node.id,
            isJumpHost: isJumpHost,
          );
          return false;
        }
        if (expected != fp) {
          tofuError = HostKeyMismatchException(
            host: isJumpHost ? 'Bastion $hostLabel' : hostLabel,
            expectedFingerprint: expected,
            actualFingerprint: fp,
            nodeId: node.id,
            isJumpHost: isJumpHost,
          );
          return false;
        }
        return true;
      },
    );

    try {
      await client.authenticated;
    } catch (_) {
      client.close();
      if (tofuError != null) {
        throw tofuError!;
      }
      rethrow;
    }

    return (
      client: client,
      fingerprint: verifiedFingerprint ?? node.hostKeyFingerprint ?? '',
    );
  }

  /// Runs progressive SSH connection diagnostics (reachability -> optional
  /// Bastion -> TOFU -> authentication -> `uname -sr` shell check) without
  /// mutating saved host records.
  Future<SshConnectionDiagnosticResult> testConnection(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final steps = <SshConnectionDiagnosticStep>[];
    final viaJump = jumpNode != null &&
        (node.accessMode == SshAccessMode.bastion ||
            node.accessMode == SshAccessMode.reverseTunnel);
    final entryHost = viaJump ? jumpNode.host : node.host;
    final entryPort = viaJump
        ? jumpNode.port
        : (node.accessMode == SshAccessMode.reverseTunnel
            ? (node.tunnelRemotePort ?? node.port)
            : node.port);
    final isPrivate = isPrivateOrOverlayHost(entryHost) ||
        isPrivateOrOverlayHost(node.host);

    final latency = await pingTcp(entryHost, entryPort, timeout: timeout);
    if (latency == null) {
      final hint = isPrivate
          ? '$entryHost:$entryPort injoignable. Active Tailscale/WireGuard ou configure un Bastion / Tunnel.'
          : '$entryHost:$entryPort injoignable (timeout ou port fermé).';
      steps.add(
        SshConnectionDiagnosticStep(
          stage: SshDiagStage.reachability,
          label: 'Réseau ($entryHost:$entryPort)',
          passed: false,
          detail: hint,
        ),
      );
      return SshConnectionDiagnosticResult(
        ok: false,
        steps: steps,
        isPrivateNetwork: isPrivate,
        error: hint,
      );
    }

    steps.add(
      SshConnectionDiagnosticStep(
        stage: SshDiagStage.reachability,
        label: 'Réseau ($entryHost:$entryPort)',
        passed: true,
        latencyMs: latency,
        detail: 'Port ouvert (${latency}ms)',
      ),
    );

    SSHClient? targetClient;
    SSHClient? jumpClient;
    String? observedJumpFp;
    String? observedTargetFp;

    try {
      if (viaJump) {
        final jumpConn = await _connectSingleClient(
          node: jumpNode,
          key: jumpKey,
          trustFingerprint: jumpTrustFingerprint,
          timeout: timeout,
          isJumpHost: true,
        );
        jumpClient = jumpConn.client;
        observedJumpFp = jumpConn.fingerprint;
        steps.add(
          SshConnectionDiagnosticStep(
            stage: SshDiagStage.bastion,
            label: 'Bastion (${jumpNode.endpointDisplay})',
            passed: true,
            detail: 'Relay connecté · TOFU vérifié',
          ),
        );

        final forwardHost = node.accessMode == SshAccessMode.reverseTunnel
            ? '127.0.0.1'
            : node.host;
        final forwardPort = node.accessMode == SshAccessMode.reverseTunnel
            ? (node.tunnelRemotePort ?? node.port)
            : node.port;
        final forwardSocket = await jumpClient
            .forwardLocal(forwardHost, forwardPort)
            .timeout(timeout);
        final targetConn = await _connectWithSocket(
          socket: forwardSocket,
          node: node,
          key: key,
          trustFingerprint: trustFingerprint,
          isJumpHost: false,
        );
        targetClient = targetConn.client;
        observedTargetFp = targetConn.fingerprint;
      } else {
        final targetConn = await _connectSingleClient(
          node: node,
          hostOverride: node.host,
          portOverride: node.accessMode == SshAccessMode.reverseTunnel
              ? (node.tunnelRemotePort ?? node.port)
              : node.port,
          key: key,
          trustFingerprint: trustFingerprint,
          timeout: timeout,
          isJumpHost: false,
        );
        targetClient = targetConn.client;
        observedTargetFp = targetConn.fingerprint;
      }

      steps.add(
        SshConnectionDiagnosticStep(
          stage: SshDiagStage.hostKey,
          label: 'Identité SSH (TOFU)',
          passed: true,
          detail: observedTargetFp.isEmpty
              ? 'Empreinte vérifiée'
              : observedTargetFp,
        ),
      );
      steps.add(
        SshConnectionDiagnosticStep(
          stage: SshDiagStage.authentication,
          label: 'Authentification (${node.authKind.label})',
          passed: true,
          detail: 'Session authentifiée pour ${node.username}',
        ),
      );

      final probeSession = await targetClient
          .execute('uname -sr 2>/dev/null || echo ok')
          .timeout(timeout);
      final stdoutBytes = await probeSession.stdout.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      await probeSession.done.timeout(timeout);
      final osLine = utf8.decode(stdoutBytes, allowMalformed: true).trim();

      steps.add(
        SshConnectionDiagnosticStep(
          stage: SshDiagStage.shellProbe,
          label: 'Exécution distante',
          passed: true,
          detail: osLine.isEmpty ? 'Shell prêt' : osLine,
        ),
      );

      return SshConnectionDiagnosticResult(
        ok: true,
        steps: steps,
        isPrivateNetwork: isPrivate,
        observedTargetFingerprint: observedTargetFp,
        observedJumpFingerprint: observedJumpFp,
        detectedOs: osLine.isEmpty ? null : osLine,
      );
    } on HostKeyFirstSeenException catch (e) {
      if (e.isJumpHost && viaJump) {
        steps.add(
          SshConnectionDiagnosticStep(
            stage: SshDiagStage.bastion,
            label: 'Bastion (${jumpNode.endpointDisplay})',
            passed: false,
            detail: 'Empreinte Bastion non approuvée (${e.fingerprint})',
          ),
        );
        return SshConnectionDiagnosticResult(
          ok: false,
          steps: steps,
          isPrivateNetwork: isPrivate,
          observedJumpFingerprint: e.fingerprint,
          pendingTofuJump: e,
          error: 'Empreinte SSH du Bastion à confirmer (TOFU).',
        );
      }
      steps.add(
        SshConnectionDiagnosticStep(
          stage: SshDiagStage.hostKey,
          label: 'Identité SSH (TOFU)',
          passed: false,
          detail: 'Nouvelle empreinte détectée : ${e.fingerprint}',
        ),
      );
      return SshConnectionDiagnosticResult(
        ok: false,
        steps: steps,
        isPrivateNetwork: isPrivate,
        observedJumpFingerprint: observedJumpFp,
        observedTargetFingerprint: e.fingerprint,
        pendingTofuTarget: e,
        error: 'Empreinte SSH à approuver (TOFU).',
      );
    } on HostKeyMismatchException catch (e) {
      final isJump = e.isJumpHost && viaJump;
      steps.add(
        SshConnectionDiagnosticStep(
          stage: isJump ? SshDiagStage.bastion : SshDiagStage.hostKey,
          label: isJump
              ? 'Bastion (${jumpNode.endpointDisplay})'
              : 'Identité SSH (TOFU)',
          passed: false,
          detail: 'Empreinte modifiée ! Reçu ${e.actualFingerprint}',
        ),
      );
      return SshConnectionDiagnosticResult(
        ok: false,
        steps: steps,
        isPrivateNetwork: isPrivate,
        observedJumpFingerprint: isJump ? e.actualFingerprint : observedJumpFp,
        observedTargetFingerprint: isJump ? observedTargetFp : e.actualFingerprint,
        mismatchJump: isJump ? e : null,
        mismatchTarget: isJump ? null : e,
        error: e.toString(),
      );
    } catch (e) {
      final raw = e.toString();
      final isAuthFail = raw.contains('Auth') || raw.contains('SSHAuthFail');
      steps.add(
        SshConnectionDiagnosticStep(
          stage: isAuthFail
              ? SshDiagStage.authentication
              : SshDiagStage.shellProbe,
          label: isAuthFail ? 'Authentification' : 'Connexion SSH',
          passed: false,
          detail: isAuthFail
              ? 'Clé refusée ou identifiant/mot de passe invalide.'
              : raw,
        ),
      );
      return SshConnectionDiagnosticResult(
        ok: false,
        steps: steps,
        isPrivateNetwork: isPrivate,
        observedJumpFingerprint: observedJumpFp,
        observedTargetFingerprint: observedTargetFp,
        error: raw,
      );
    } finally {
      targetClient?.close();
      jumpClient?.close();
    }
  }

  /// Executes a single one-shot command over SSH without allocating a PTY.
  Future<SnippetExecutionResult> execOneShot(
    SshNode node,
    String command, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) async {
    final sw = Stopwatch()..start();
    final conn = await connect(
      node,
      key: key,
      trustFingerprint: trustFingerprint,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
      jumpTrustFingerprint: jumpTrustFingerprint,
    );
    try {
      final session = await conn.client.execute(command);
      final stdoutBytes = await session.stdout.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      final stderrBytes = await session.stderr.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      await session.done;
      sw.stop();

      return SnippetExecutionResult(
        command: command,
        stdout: utf8.decode(stdoutBytes, allowMalformed: true),
        stderr: utf8.decode(stderrBytes, allowMalformed: true),
        exitCode: session.exitCode ?? 0,
        durationMs: sw.elapsedMilliseconds,
        verifiedFingerprint: conn.fingerprint,
      );
    } finally {
      conn.client.close();
      conn.jumpClient?.close();
    }
  }

  /// Collects lightweight agentless metrics (uptime, 1m/5m/15m load, CPU %,
  /// RAM + cache, Swap, disk `/`).
  Future<NodeMetrics> fetchAgentlessMetrics(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) async {
    const probeCmd =
        r'echo "---UPTIME---"; uptime -p 2>/dev/null || uptime; '
        r'echo "---LOAD---"; cat /proc/loadavg 2>/dev/null | awk "{print \$1,\$2,\$3}"; '
        r'echo "---CPU---"; (nproc 2>/dev/null || echo 1); awk "/^cpu /{print \$2,\$3,\$4,\$5,\$6,\$7,\$8}" /proc/stat 2>/dev/null; sleep 0.2; awk "/^cpu /{print \$2,\$3,\$4,\$5,\$6,\$7,\$8}" /proc/stat 2>/dev/null; '
        r'echo "---RAM---"; free -m 2>/dev/null | awk "/^Mem:/{print \$3,\$2,\$6}"; '
        r'echo "---SWAP---"; free -m 2>/dev/null | awk "/^Swap:/{print \$3,\$2}"; '
        r'echo "---DISK---"; df -h / 2>/dev/null | awk "NR==2{print \$5,\$3,\$2}"';

    final res = await execOneShot(
      node,
      probeCmd,
      key: key,
      trustFingerprint: trustFingerprint,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
      jumpTrustFingerprint: jumpTrustFingerprint,
    );

    return parseMetricsOutput(res.stdout);
  }

  /// Parses the structured output of the agentless SSH metrics probe.
  static NodeMetrics parseMetricsOutput(String raw) {
    String section(String tag) {
      final marker = '---$tag---';
      final start = raw.indexOf(marker);
      if (start == -1) return '';
      final after = raw.substring(start + marker.length);
      final next = after.indexOf('---');
      return (next == -1 ? after : after.substring(0, next)).trim();
    }

    final uptimeRaw = section('UPTIME').replaceFirst(RegExp(r'^up\s+'), '');
    final loadTokens = section('LOAD')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final loadAvg = loadTokens.isEmpty ? '—' : loadTokens.first;
    final load1m =
        loadTokens.isNotEmpty ? double.tryParse(loadTokens[0]) : null;
    final load5m =
        loadTokens.length > 1 ? double.tryParse(loadTokens[1]) : null;
    final load15m =
        loadTokens.length > 2 ? double.tryParse(loadTokens[2]) : null;

    var cpuCores = 0;
    int? cpuUsedPercent;
    final cpuSection = section('CPU');
    if (cpuSection.isNotEmpty) {
      final lines = cpuSection
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isNotEmpty) {
        cpuCores = int.tryParse(lines[0]) ?? 0;
      }
      if (lines.length >= 3) {
        List<int> parseCols(String line) => line
            .split(RegExp(r'\s+'))
            .map(int.tryParse)
            .whereType<int>()
            .toList();
        final c0 = parseCols(lines[1]);
        final c1 = parseCols(lines[2]);
        if (c0.length >= 4 && c1.length >= 4) {
          final total0 = c0.fold<int>(0, (a, b) => a + b);
          final total1 = c1.fold<int>(0, (a, b) => a + b);
          final idle0 = c0[3] + (c0.length > 4 ? c0[4] : 0);
          final idle1 = c1[3] + (c1.length > 4 ? c1[4] : 0);
          final dTotal = total1 - total0;
          final dIdle = idle1 - idle0;
          if (dTotal > 0) {
            cpuUsedPercent =
                (((dTotal - dIdle) / dTotal) * 100).round().clamp(0, 100);
          }
        }
      }
    }

    final ramParts = section('RAM').split(RegExp(r'\s+'));
    final ramUsed = ramParts.isNotEmpty ? int.tryParse(ramParts[0]) ?? 0 : 0;
    final ramTotal = ramParts.length > 1 ? int.tryParse(ramParts[1]) ?? 0 : 0;
    final ramCached = ramParts.length > 2 ? int.tryParse(ramParts[2]) ?? 0 : 0;

    final swapParts = section('SWAP').split(RegExp(r'\s+'));
    final swapUsed = swapParts.isNotEmpty ? int.tryParse(swapParts[0]) ?? 0 : 0;
    final swapTotal = swapParts.length > 1 ? int.tryParse(swapParts[1]) ?? 0 : 0;

    final diskParts = section('DISK').split(RegExp(r'\s+'));
    final diskPct = diskParts.isNotEmpty
        ? int.tryParse(diskParts[0].replaceAll('%', '')) ?? 0
        : 0;
    final diskSummary = diskParts.length >= 3
        ? '${diskParts[1]} / ${diskParts[2]}'
        : '—';

    return NodeMetrics(
      uptime: uptimeRaw.isEmpty ? '—' : uptimeRaw,
      loadAvg: loadAvg,
      load1m: load1m,
      load5m: load5m,
      load15m: load15m,
      cpuCores: cpuCores,
      cpuUsedPercent: cpuUsedPercent,
      ramUsedMb: ramUsed,
      ramTotalMb: ramTotal,
      ramCachedMb: ramCached,
      swapUsedMb: swapUsed,
      swapTotalMb: swapTotal,
      diskUsedPercent: diskPct.clamp(0, 100),
      diskSummary: diskSummary,
      fetchedAt: DateTime.now(),
    );
  }

  /// Opens a full interactive PTY session bound to an [xterm.Terminal].
  Future<
      ({
        SshTerminalSession session,
        String fingerprint,
        String? jumpFingerprint,
      })> openShellSession(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
    List<SshJumpHop>? jumpChain,
    SshProxyConfig? proxy,
    List<SSHKeyPair> agents = const [],
    required VoidCallback onClosed,
  }) async {
    final conn = await connect(
      node,
      key: key,
      trustFingerprint: trustFingerprint,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
      jumpTrustFingerprint: jumpTrustFingerprint,
      jumpChain: jumpChain,
      proxy: proxy,
      agents: agents,
    );

    final terminal = Terminal(maxLines: 5000);
    final viaLabel = jumpChain != null && jumpChain.isNotEmpty
        ? ' via ${jumpChain.map((h) => h.node.label).join(' → ')}'
        : (jumpNode != null ? ' via ${jumpNode.label}' : '');
    terminal.write(
      'Connected to ${node.endpointDisplay}$viaLabel (${node.authKind.label} · TOFU verified)\r\n',
    );

    final shell = await conn.client.shell(
      pty: SSHPtyConfig(
        type: node.termType.isEmpty ? 'xterm-256color' : node.termType,
        width: 80,
        height: 24,
      ),
    );

    // Variables d'environnement + commande de démarrage du nœud : injectées
    // avant que l'utilisateur ne prenne la main (contrat `buildShellPrelude`).
    final prelude = buildShellPrelude(node);
    if (prelude.isNotEmpty) {
      shell.write(Uint8List.fromList(utf8.encode('$prelude\r')));
    }

    final session = SshTerminalSession(
      node: node,
      client: conn.client,
      jumpClient: conn.jumpClient,
      jumpChainClients: conn.jumpClients,
      shell: shell,
      terminal: terminal,
      onClosed: onClosed,
    );

    return (
      session: session,
      fingerprint: conn.fingerprint,
      jumpFingerprint: conn.jumpFingerprint,
    );
  }

  /// Appends [publicKeyOpenSsh] idempotently into `~/.ssh/authorized_keys` on
  /// [node] using [SshKeyGenerator.buildOneClickInstallCommand].
  Future<void> installPublicKey(
    SshNode node, {
    required String publicKeyOpenSsh,
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) async {
    final cmd = SshKeyGenerator.buildOneClickInstallCommand(publicKeyOpenSsh);
    final res = await execOneShot(
      node,
      cmd,
      key: key,
      trustFingerprint: trustFingerprint,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
      jumpTrustFingerprint: jumpTrustFingerprint,
    );
    if (res.exitCode != 0) {
      throw StateError(
        'Échec installation clé (exit ${res.exitCode}) : ${res.combinedOutput}',
      );
    }
  }
}
