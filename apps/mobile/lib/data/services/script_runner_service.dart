import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Multi-runtime dynamic script executor for `invoke_script` and persisted `DynamicTool`s:
/// - `js`: Local V8/WebView sandbox on Android (async/await, fetch, JSON, RegExp, console.log)
/// - `sh`: Local Android `/system/bin/sh` sandbox inside app temp directory (Toybox)
/// - `ssh`: Ephemeral Bash/Python script executed on a configured SSH Node
class ScriptRunnerService {
  ScriptRunnerService({
    required this.nodesRepository,
    SshService? sshService,
    MethodChannel? webViewChannel,
  })  : _sshService = sshService ?? const SshService(),
        _webViewChannel =
            webViewChannel ?? const MethodChannel('com.noklyr.app/webview');

  static const int maxOutputChars = 16384;

  final NodesRepository nodesRepository;
  final SshService _sshService;
  final MethodChannel _webViewChannel;

  Future<Map<String, dynamic>> run({
    required DynamicToolRuntime runtime,
    required String script,
    Map<String, dynamic> args = const {},
    String? nodeIdOrLabel,
    int timeoutSeconds = 15,
  }) async {
    final safeTimeout = timeoutSeconds.clamp(1, 30);
    return switch (runtime) {
      DynamicToolRuntime.js => _runJs(script, args, safeTimeout),
      DynamicToolRuntime.sh => _runLocalSh(script, args, safeTimeout),
      DynamicToolRuntime.ssh => _runSsh(script, args, nodeIdOrLabel, safeTimeout),
    };
  }

  Future<Map<String, dynamic>> _runJs(
    String script,
    Map<String, dynamic> args,
    int timeoutSeconds,
  ) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Local JS WebView runtime is only available on Android');
    }
    final raw = await _webViewChannel.invokeMethod<String>(
      'evalJs',
      {
        'script': script,
        'argsJson': jsonEncode(args),
        'timeoutMs': timeoutSeconds * 1000,
      },
    );
    if (raw == null || raw.isEmpty) {
      return {'runtime': 'js', 'ok': true, 'result': null, 'logs': const <String>[]};
    }
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final serialized = jsonEncode(decoded);
    if (serialized.length > maxOutputChars) {
      return {
        'runtime': 'js',
        'ok': decoded['ok'] == true,
        'output': _truncate(serialized),
      };
    }
    return {
      'runtime': 'js',
      ...decoded,
    };
  }

  Future<Map<String, dynamic>> _runLocalSh(
    String script,
    Map<String, dynamic> args,
    int timeoutSeconds,
  ) async {
    final sandboxDir = Directory.systemTemp.createTempSync('noklyr_sh_');
    try {
      final shellPath = Platform.isAndroid ? '/system/bin/sh' : '/bin/sh';
      final result = await Process.run(
        shellPath,
        ['-c', script],
        workingDirectory: sandboxDir.path,
        environment: {
          'NOKLYR_ARGS': jsonEncode(args),
          'HOME': sandboxDir.path,
          'TMPDIR': sandboxDir.path,
        },
      ).timeout(Duration(seconds: timeoutSeconds));

      return {
        'runtime': 'sh',
        'exitCode': result.exitCode,
        'stdout': _truncate(result.stdout.toString()),
        'stderr': _truncate(result.stderr.toString()),
      };
    } finally {
      try {
        sandboxDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>> _runSsh(
    String script,
    Map<String, dynamic> args,
    String? nodeIdOrLabel,
    int timeoutSeconds,
  ) async {
    final nodes = await nodesRepository.listNodes();
    if (nodes.isEmpty) {
      throw Exception('No SSH nodes configured in Vault.');
    }
    final node = (nodeIdOrLabel == null || nodeIdOrLabel.trim().isEmpty)
        ? nodes.first
        : nodes.firstWhere(
            (n) =>
                n.id == nodeIdOrLabel ||
                n.label.toLowerCase() == nodeIdOrLabel.trim().toLowerCase(),
            orElse: () => throw Exception('SSH node not found: $nodeIdOrLabel'),
          );

    if (node.mcpExecPolicy == ToolPolicy.deny) {
      throw Exception('SSH execution denied by node policy on ${node.label}.');
    }

    SshKeyRecord? key;
    if (node.sshKeyId != null && node.sshKeyId!.isNotEmpty) {
      final keys = await nodesRepository.listKeys();
      key = keys.where((k) => k.id == node.sshKeyId).firstOrNull;
    }

    final b64Script = base64Encode(utf8.encode(script));
    final b64Args = base64Encode(utf8.encode(jsonEncode(args)));
    final remoteCmd =
        'NOKLYR_ARGS=\$(echo "$b64Args" | base64 -d) sh -c "\$(echo "$b64Script" | base64 -d)"';

    final out = await _sshService
        .execOneShot(node, remoteCmd, key: key)
        .timeout(Duration(seconds: timeoutSeconds));

    return {
      'runtime': 'ssh',
      'node': node.label,
      'exitCode': out.exitCode,
      'stdout': _truncate(out.stdout),
      'stderr': _truncate(out.stderr),
    };
  }

  static String _truncate(String s) {
    if (s.length <= maxOutputChars) return s;
    return '${s.substring(0, maxOutputChars)}\n... [truncated at $maxOutputChars chars]';
  }
}
