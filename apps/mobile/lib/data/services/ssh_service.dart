import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:xterm/xterm.dart';

/// Thrown when connecting to a host whose SSH host key has not been trusted yet.
class HostKeyFirstSeenException implements Exception {
  HostKeyFirstSeenException({
    required this.host,
    required this.keyType,
    required this.fingerprint,
  });

  final String host;
  final String keyType;
  final String fingerprint;

  @override
  String toString() => 'Unverified host key ($keyType) for $host: $fingerprint';
}

/// Blocking MITM alert thrown when a known host presents a different SSH key.
class HostKeyMismatchException implements Exception {
  HostKeyMismatchException({
    required this.host,
    required this.expectedFingerprint,
    required this.actualFingerprint,
  });

  final String host;
  final String expectedFingerprint;
  final String actualFingerprint;

  @override
  String toString() =>
      'HOST KEY MISMATCH for $host! Expected $expectedFingerprint, got $actualFingerprint';
}

/// Live interactive SSH PTY session bound to an [xterm.Terminal].
class SshTerminalSession {
  SshTerminalSession({
    required this.node,
    required this.client,
    required this.shell,
    required this.terminal,
    required this._onClosed,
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
      _onClosed();
    });
  }

  final SshNode node;
  final SSHClient client;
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
  }
}

typedef VoidCallback = void Function();

/// Stateless SSH transport service powered by `dartssh2`.
class SshService {
  const SshService();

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

  /// Connects an [SSHClient] enforcing TOFU host-key verification.
  /// Set [trustFingerprint] to accept a newly seen or reset fingerprint.
  Future<({SSHClient client, String fingerprint})> connect(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final socket = await SSHSocket.connect(
      node.host,
      node.port,
      timeout: timeout,
    );

    String? verifiedFingerprint;
    Object? tofuError;

    List<SSHKeyPair>? identities;
    if (node.authKind != SshAuthKind.password && key != null) {
      identities = SSHKeyPair.fromPem(key.privateKeyPem);
    }

    final client = SSHClient(
      socket,
      username: node.username,
      identities: identities,
      onPasswordRequest:
          node.authKind == SshAuthKind.password ? () => node.password ?? '' : null,
      onVerifyHostKey: (type, fingerprintBytes) {
        final digest = sha256.convert(fingerprintBytes);
        final fp = 'SHA256:${base64Encode(digest.bytes).replaceAll('=', '')}';
        verifiedFingerprint = fp;

        final expected = trustFingerprint ?? node.hostKeyFingerprint;
        if (expected == null || expected.isEmpty) {
          tofuError = HostKeyFirstSeenException(
            host: node.host,
            keyType: type,
            fingerprint: fp,
          );
          return false;
        }
        if (expected != fp) {
          tofuError = HostKeyMismatchException(
            host: node.host,
            expectedFingerprint: expected,
            actualFingerprint: fp,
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

  /// Executes a single one-shot command over SSH without allocating a PTY.
  Future<SnippetExecutionResult> execOneShot(
    SshNode node,
    String command, {
    SshKeyRecord? key,
    String? trustFingerprint,
  }) async {
    final sw = Stopwatch()..start();
    final conn = await connect(
      node,
      key: key,
      trustFingerprint: trustFingerprint,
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
      );
    } finally {
      conn.client.close();
    }
  }

  /// Collects lightweight agentless metrics (uptime, load, RAM, disk `/`).
  Future<NodeMetrics> fetchAgentlessMetrics(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
  }) async {
    const probeCmd =
        r'echo "---UPTIME---"; uptime -p 2>/dev/null || uptime; '
        r'echo "---LOAD---"; cat /proc/loadavg 2>/dev/null | awk "{print \$1}"; '
        r'echo "---RAM---"; free -m 2>/dev/null | awk "/^Mem:/{print \$3,\$2}"; '
        r'echo "---DISK---"; df -h / 2>/dev/null | awk "NR==2{print \$5,\$3,\$2}"';

    final res = await execOneShot(
      node,
      probeCmd,
      key: key,
      trustFingerprint: trustFingerprint,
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
    final loadRaw = section('LOAD');
    final ramParts = section('RAM').split(RegExp(r'\s+'));
    final diskParts = section('DISK').split(RegExp(r'\s+'));

    final ramUsed = ramParts.isNotEmpty ? int.tryParse(ramParts[0]) ?? 0 : 0;
    final ramTotal = ramParts.length > 1 ? int.tryParse(ramParts[1]) ?? 0 : 0;
    final diskPct = diskParts.isNotEmpty
        ? int.tryParse(diskParts[0].replaceAll('%', '')) ?? 0
        : 0;
    final diskSummary = diskParts.length >= 3
        ? '${diskParts[1]} / ${diskParts[2]}'
        : '—';

    return NodeMetrics(
      uptime: uptimeRaw.isEmpty ? '—' : uptimeRaw,
      loadAvg: loadRaw.isEmpty ? '—' : loadRaw,
      ramUsedMb: ramUsed,
      ramTotalMb: ramTotal,
      diskUsedPercent: diskPct.clamp(0, 100),
      diskSummary: diskSummary,
      fetchedAt: DateTime.now(),
    );
  }

  /// Opens a full interactive PTY session bound to an [xterm.Terminal].
  Future<({SshTerminalSession session, String fingerprint})> openShellSession(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    required VoidCallback onClosed,
  }) async {
    final conn = await connect(
      node,
      key: key,
      trustFingerprint: trustFingerprint,
    );

    final terminal = Terminal(maxLines: 5000);
    terminal.write(
      'Connected to ${node.endpointDisplay} (${node.authKind.label} · TOFU verified)\r\n',
    );

    final shell = await conn.client.shell(
      pty: const SSHPtyConfig(
        type: 'xterm-256color',
        width: 80,
        height: 24,
      ),
    );

    final session = SshTerminalSession(
      node: node,
      client: conn.client,
      shell: shell,
      terminal: terminal,
      onClosed: onClosed,
    );

    return (session: session, fingerprint: conn.fingerprint);
  }
}
