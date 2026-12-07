import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/vfs/context_truncation.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

typedef ScriptOverrideInvoker = Future<Map<String, dynamic>> Function({
  required String script,
  required Map<String, dynamic> args,
  String? cwd,
  required int timeoutSeconds,
});

/// Multi-runtime dynamic script executor for `invoke_script`, `sandbox_exec`,
/// and persisted `DynamicTool`s:
/// - `js`: Local JavaScriptEngine / V8 WebView sandbox with confined workspace FS
/// - `python`: On-demand Pyodide WASM offline sandbox mounted on workspace
/// - `sh`: Local `/system/bin/sh` anchored in confined workspace directory
/// - `ssh`: Ephemeral Bash/Python script executed on a configured SSH Node
class ScriptRunnerService {
  ScriptRunnerService({
    required this.nodesRepository,
    this.workspaceStore,
    this.runtimeManager,
    this.jsRunnerOverride,
    this.pythonRunnerOverride,
    SshService? sshService,
    MethodChannel? webViewChannel,
    Uuid? uuid,
  })  : _sshService = sshService ?? const SshService(),
        _webViewChannel =
            webViewChannel ?? const MethodChannel('com.noklyr.app/webview'),
        _uuid = uuid ?? const Uuid();

  static const int maxOutputChars = 16384;
  static const int maxStreamCaptureBytes = 256 * 1024;

  final NodesRepository nodesRepository;
  final WorkspaceStore? workspaceStore;
  final SandboxRuntimeManager? runtimeManager;
  final ScriptOverrideInvoker? jsRunnerOverride;
  final ScriptOverrideInvoker? pythonRunnerOverride;
  final SshService _sshService;
  final MethodChannel _webViewChannel;
  final Uuid _uuid;

  Future<Map<String, dynamic>> run({
    required DynamicToolRuntime runtime,
    required String script,
    Map<String, dynamic> args = const {},
    String? nodeIdOrLabel,
    String? cwd,
    int timeoutSeconds = 15,
    CodeSandboxCancellationToken? cancellationToken,
    bool readOnlyWorkspace = false,
  }) async {
    final safeTimeout = timeoutSeconds.clamp(1, 60);
    return switch (runtime) {
      DynamicToolRuntime.js => _runJs(
          script,
          args,
          cwd,
          safeTimeout,
          cancellationToken: cancellationToken,
          readOnlyWorkspace: readOnlyWorkspace,
        ),
      DynamicToolRuntime.python => _runPython(
          script,
          args,
          cwd,
          safeTimeout,
          cancellationToken: cancellationToken,
          readOnlyWorkspace: readOnlyWorkspace,
        ),
      DynamicToolRuntime.sh => _runLocalSh(
          script,
          args,
          cwd,
          safeTimeout,
          cancellationToken: cancellationToken,
        ),
      DynamicToolRuntime.ssh => _runSsh(
          script,
          args,
          nodeIdOrLabel,
          safeTimeout,
          cancellationToken: cancellationToken,
        ),
    };
  }

  ({Directory dir, String normalizedCwd}) _resolveConfinedWorkingDir(String? cwd) {
    final store = workspaceStore!;
    final parsed = VfsPath.parse(cwd == null || cwd.trim().isEmpty ? '/' : cwd);
    if (parsed.mountKind != VfsMountKind.workspace) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Sandbox shell cwd must be inside local workspace (got ${parsed.normalized}).',
        path: parsed.normalized,
      );
    }
    final canonicalRoot = store.rootDir.resolveSymbolicLinksSync();
    final targetPath = parsed.segments.isEmpty
        ? canonicalRoot
        : p.joinAll([canonicalRoot, ...parsed.segments]);

    // Symlink confinement check on deepest existing ancestor.
    var probe = targetPath;
    while (true) {
      final type = FileSystemEntity.typeSync(probe, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        final resolved = FileSystemEntity.isDirectorySync(probe)
            ? Directory(probe).resolveSymbolicLinksSync()
            : File(probe).resolveSymbolicLinksSync();
        final inside = resolved == canonicalRoot ||
            resolved.startsWith('$canonicalRoot${Platform.pathSeparator}');
        if (!inside) {
          throw VfsException(
            VfsErrorCode.pathTraversal,
            'Working directory escapes workspace root via symlink.',
            path: parsed.normalized,
          );
        }
        break;
      }
      final parent = p.dirname(probe);
      if (parent == probe) break;
      probe = parent;
    }

    final dir = Directory(targetPath);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return (dir: dir, normalizedCwd: parsed.normalized);
  }

  Future<Map<String, dynamic>> _runJs(
    String script,
    Map<String, dynamic> args,
    String? cwd,
    int timeoutSeconds, {
    CodeSandboxCancellationToken? cancellationToken,
    bool readOnlyWorkspace = false,
  }) async {
    final watch = Stopwatch()..start();
    if (cancellationToken?.isCancelled == true) {
      return {
        'runtime': 'js',
        'ok': false,
        'status': 'cancelled',
        'cancelled': true,
        'error': 'Cancelled by the user.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    }
    if (jsRunnerOverride != null) {
      final decoded = await jsRunnerOverride!(
        script: script,
        args: args,
        cwd: cwd,
        timeoutSeconds: timeoutSeconds,
      );
      watch.stop();
      return _normalizeStructuredResult(
        'js',
        decoded,
        durationMs: watch.elapsedMilliseconds,
      );
    }
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Local JS WebView runtime is only available on Android',
      );
    }
    final cleanCwd = VfsPath.parse(cwd ?? '/').normalized;
    final sessionId = _uuid.v4();
    void onCancel() {
      _webViewChannel
          .invokeMethod<bool>('cancelSandboxSession', {'sessionId': sessionId})
          .catchError((_) => false);
    }

    cancellationToken?.addListener(onCancel);
    try {
      final raw = await _webViewChannel
          .invokeMethod<String>(
            'evalJs',
            {
              'sessionId': sessionId,
              'script': script,
              'argsJson': jsonEncode(args),
              'timeoutMs': timeoutSeconds * 1000,
              if (workspaceStore != null) 'workspaceDir': workspaceStore!.rootDir.path,
              if (runtimeManager != null)
                'jsPackagesDir': runtimeManager!.jsPackagesDirectory.path,
              'cwd': cleanCwd,
              'readOnly': readOnlyWorkspace,
            },
          )
          .timeout(Duration(seconds: timeoutSeconds + 5));
      watch.stop();
      return _formatChannelJson('js', raw, durationMs: watch.elapsedMilliseconds);
    } on TimeoutException {
      onCancel();
      watch.stop();
      return {
        'runtime': 'js',
        'ok': false,
        'status': 'timeout',
        'timedOut': true,
        'error': 'JS script timed out after ${timeoutSeconds}s.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    } finally {
      cancellationToken?.removeListener(onCancel);
    }
  }

  Future<Map<String, dynamic>> _runPython(
    String script,
    Map<String, dynamic> args,
    String? cwd,
    int timeoutSeconds, {
    CodeSandboxCancellationToken? cancellationToken,
    bool readOnlyWorkspace = false,
  }) async {
    final watch = Stopwatch()..start();
    if (cancellationToken?.isCancelled == true) {
      return {
        'runtime': 'python',
        'ok': false,
        'status': 'cancelled',
        'cancelled': true,
        'error': 'Cancelled by the user.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    }
    if (pythonRunnerOverride != null) {
      final decoded = await pythonRunnerOverride!(
        script: script,
        args: args,
        cwd: cwd,
        timeoutSeconds: timeoutSeconds,
      );
      watch.stop();
      return _normalizeStructuredResult(
        'python',
        decoded,
        durationMs: watch.elapsedMilliseconds,
      );
    }
    final mgr = runtimeManager;
    if (mgr == null || !await mgr.isPyodideInstalled()) {
      watch.stop();
      return {
        'runtime': 'python',
        'ok': false,
        'status': 'error',
        'error_code': 'runtime_not_installed',
        'error':
            'Runtime Python (Pyodide WASM) non installé ou corrompu. Téléchargez-le dans Réglages > Runtimes Sandbox.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    }
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Local Pyodide Python runtime is only available on Android',
      );
    }
    final cleanCwd = VfsPath.parse(cwd ?? '/').normalized;
    final sessionId = _uuid.v4();
    void onCancel() {
      _webViewChannel
          .invokeMethod<bool>('cancelSandboxSession', {'sessionId': sessionId})
          .catchError((_) => false);
    }

    cancellationToken?.addListener(onCancel);
    try {
      final timeoutMs = (timeoutSeconds * 1000).clamp(2000, 60000);
      final raw = await _webViewChannel
          .invokeMethod<String>(
            'runPython',
            {
              'sessionId': sessionId,
              'script': script,
              'argsJson': jsonEncode(args),
              'pyodideDir': mgr.pyodideDirectory.path,
              if (workspaceStore != null) 'workspaceDir': workspaceStore!.rootDir.path,
              'cwd': cleanCwd,
              'timeoutMs': timeoutMs,
              'readOnly': readOnlyWorkspace,
            },
          )
          .timeout(Duration(milliseconds: timeoutMs + 5000));
      watch.stop();
      return _formatChannelJson('python', raw, durationMs: watch.elapsedMilliseconds);
    } on TimeoutException {
      onCancel();
      watch.stop();
      return {
        'runtime': 'python',
        'ok': false,
        'status': 'timeout',
        'timedOut': true,
        'error': 'Python script timed out after ${timeoutSeconds}s.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    } finally {
      cancellationToken?.removeListener(onCancel);
    }
  }

  Future<Map<String, dynamic>> _runLocalSh(
    String script,
    Map<String, dynamic> args,
    String? cwd,
    int timeoutSeconds, {
    CodeSandboxCancellationToken? cancellationToken,
  }) async {
    final watch = Stopwatch()..start();
    final sandboxTmp = Directory.systemTemp.createTempSync('noklyr_sh_');
    Process? process;
    StreamSubscription<List<int>>? outSub;
    StreamSubscription<List<int>>? errSub;
    Timer? timeoutTimer;
    void Function()? cancelListener;

    try {
      String workPath = sandboxTmp.path;
      String? workspaceRootPath;
      String normalizedCwd = '/';
      if (workspaceStore != null) {
        await workspaceStore!.ensureInitialized();
        final resolved = _resolveConfinedWorkingDir(cwd);
        workPath = resolved.dir.path;
        workspaceRootPath = workspaceStore!.rootDir.path;
        normalizedCwd = resolved.normalizedCwd;
      }

      if (cancellationToken?.isCancelled == true) {
        watch.stop();
        return {
          'runtime': 'sh',
          'cwd': normalizedCwd,
          'exitCode': -1,
          'ok': false,
          'status': 'cancelled',
          'cancelled': true,
          'timedOut': false,
          'stdout': '',
          'stderr': 'Cancelled by the user.',
          'duration_ms': watch.elapsedMilliseconds,
        };
      }

      final shellPath = Platform.isAndroid ? '/system/bin/sh' : '/bin/sh';
      process = await Process.start(
        shellPath,
        ['-c', script],
        workingDirectory: workPath,
        environment: {
          'NOKLYR_ARGS': jsonEncode(args),
          'NOKLYR_WORKSPACE': ?workspaceRootPath,
          'NOKLYR_CWD': normalizedCwd,
          'HOME': workPath,
          'TMPDIR': sandboxTmp.path,
        },
      );

      final outCap = _BoundedStreamCollector(maxStreamCaptureBytes);
      final errCap = _BoundedStreamCollector(maxStreamCaptureBytes);
      final outDone = Completer<void>();
      final errDone = Completer<void>();

      outSub = process.stdout.listen(
        outCap.add,
        onDone: () {
          if (!outDone.isCompleted) outDone.complete();
        },
        onError: (_) {
          if (!outDone.isCompleted) outDone.complete();
        },
      );
      errSub = process.stderr.listen(
        errCap.add,
        onDone: () {
          if (!errDone.isCompleted) errDone.complete();
        },
        onError: (_) {
          if (!errDone.isCompleted) errDone.complete();
        },
      );

      var timedOut = false;
      var cancelled = false;
      final exited = Completer<int>();
      unawaited(
        process.exitCode.then((code) {
          if (!exited.isCompleted) exited.complete(code);
        }),
      );

      void killProcess() {
        try {
          process?.kill(ProcessSignal.sigkill);
        } catch (_) {}
      }

      timeoutTimer = Timer(Duration(seconds: timeoutSeconds), () {
        if (!exited.isCompleted) {
          timedOut = true;
          killProcess();
        }
      });

      if (cancellationToken != null) {
        cancelListener = () {
          if (!exited.isCompleted) {
            cancelled = true;
            killProcess();
          }
        };
        cancellationToken.addListener(cancelListener);
      }

      final exitCode = await exited.future;
      await Future.wait([
        outDone.future.timeout(const Duration(milliseconds: 500), onTimeout: () {}),
        errDone.future.timeout(const Duration(milliseconds: 500), onTimeout: () {}),
      ]);

      watch.stop();
      final stdoutRes = outCap.format(maxOutputChars);
      final stderrRes = errCap.format(maxOutputChars);
      final truncated = stdoutRes.truncated || stderrRes.truncated;
      final status = cancelled
          ? 'cancelled'
          : (timedOut ? 'timeout' : (exitCode == 0 ? 'ok' : 'error'));

      return {
        'runtime': 'sh',
        'cwd': normalizedCwd,
        'exitCode': exitCode,
        'ok': !timedOut && !cancelled && exitCode == 0,
        'status': status,
        'timedOut': timedOut,
        'cancelled': cancelled,
        'duration_ms': watch.elapsedMilliseconds,
        'stdout': stdoutRes.text,
        'stderr': stderrRes.text,
        'truncated': truncated,
        if (stdoutRes.truncated) 'omitted_stdout_bytes': stdoutRes.omittedBytes,
        if (stdoutRes.truncated) 'omitted_stdout_lines': stdoutRes.omittedLines,
        if (stderrRes.truncated) 'omitted_stderr_bytes': stderrRes.omittedBytes,
        if (stderrRes.truncated) 'omitted_stderr_lines': stderrRes.omittedLines,
      };
    } finally {
      timeoutTimer?.cancel();
      if (cancelListener != null) {
        cancellationToken?.removeListener(cancelListener);
      }
      await outSub?.cancel().catchError((_) {});
      await errSub?.cancel().catchError((_) {});
      try {
        process?.kill(ProcessSignal.sigkill);
      } catch (_) {}
      try {
        sandboxTmp.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>> _runSsh(
    String script,
    Map<String, dynamic> args,
    String? nodeIdOrLabel,
    int timeoutSeconds, {
    CodeSandboxCancellationToken? cancellationToken,
  }) async {
    final watch = Stopwatch()..start();
    if (cancellationToken?.isCancelled == true) {
      return {
        'runtime': 'ssh',
        'ok': false,
        'status': 'cancelled',
        'cancelled': true,
        'error': 'Cancelled by the user.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    }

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
      throw VfsException(
        VfsErrorCode.policyBlocked,
        'SSH execution denied by node policy on ${node.label}.',
        path: '/nodes/${node.label}',
      );
    }

    final ctx = await nodesRepository.resolveConnectionContext(node);

    final b64Script = base64Encode(utf8.encode(script));
    final b64Args = base64Encode(utf8.encode(jsonEncode(args)));
    final remoteCmd =
        'NOKLYR_ARGS=\$(echo "$b64Args" | base64 -d) sh -c "\$(echo "$b64Script" | base64 -d)"';

    final cancelCompleter = Completer<SnippetExecutionResult>();
    void onCancel() {
      if (!cancelCompleter.isCompleted) {
        cancelCompleter.completeError(_CancelledSignal());
      }
    }

    cancellationToken?.addListener(onCancel);
    try {
      final execFuture = _sshService.execOneShot(
        ctx.node,
        remoteCmd,
        key: ctx.key,
        trustFingerprint: ctx.node.hostKeyFingerprint,
        jumpNode: ctx.jumpNode,
        jumpKey: ctx.jumpKey,
        jumpTrustFingerprint: ctx.jumpNode?.hostKeyFingerprint,
      );
      final out = await Future.any([
        execFuture,
        cancelCompleter.future,
      ]).timeout(Duration(seconds: timeoutSeconds));

      watch.stop();
      final outTrunc = ContextTruncation.truncateText(
        out.stdout,
        maxChars: maxOutputChars,
      );
      final errTrunc = ContextTruncation.truncateText(
        out.stderr,
        maxChars: maxOutputChars,
      );
      final truncated = outTrunc.truncated || errTrunc.truncated;
      return {
        'runtime': 'ssh',
        'node': node.label,
        'exitCode': out.exitCode,
        'ok': out.exitCode == 0,
        'status': out.exitCode == 0 ? 'ok' : 'error',
        'duration_ms': watch.elapsedMilliseconds,
        'stdout': outTrunc.text,
        'stderr': errTrunc.text,
        'truncated': truncated,
        if (outTrunc.truncated) 'omitted_stdout_bytes': outTrunc.omittedBytes,
        if (outTrunc.truncated) 'omitted_stdout_lines': outTrunc.omittedLines,
        if (errTrunc.truncated) 'omitted_stderr_bytes': errTrunc.omittedBytes,
        if (errTrunc.truncated) 'omitted_stderr_lines': errTrunc.omittedLines,
      };
    } on _CancelledSignal {
      watch.stop();
      return {
        'runtime': 'ssh',
        'node': node.label,
        'ok': false,
        'status': 'cancelled',
        'cancelled': true,
        'error': 'Cancelled by the user.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    } on TimeoutException {
      watch.stop();
      return {
        'runtime': 'ssh',
        'node': node.label,
        'ok': false,
        'status': 'timeout',
        'timedOut': true,
        'error': 'SSH execution timed out after ${timeoutSeconds}s.',
        'duration_ms': watch.elapsedMilliseconds,
      };
    } finally {
      cancellationToken?.removeListener(onCancel);
    }
  }

  static Map<String, dynamic> _normalizeStructuredResult(
    String runtime,
    Map<String, dynamic> decoded, {
    required int durationMs,
  }) {
    final stdout = decoded['stdout']?.toString();
    final stderr = decoded['stderr']?.toString();
    final outTrunc = stdout != null
        ? ContextTruncation.truncateText(stdout, maxChars: maxOutputChars)
        : null;
    final errTrunc = stderr != null
        ? ContextTruncation.truncateText(stderr, maxChars: maxOutputChars)
        : null;
    final ok = decoded['ok'] == true;
    final cancelled = decoded['cancelled'] == true;
    final timedOut = decoded['timedOut'] == true;
    final status = decoded['status']?.toString() ??
        (cancelled
            ? 'cancelled'
            : (timedOut ? 'timeout' : (ok ? 'ok' : 'error')));

    final result = <String, dynamic>{
      'runtime': runtime,
      ...decoded,
      'status': status,
      'duration_ms': durationMs,
    };
    if (outTrunc != null) result['stdout'] = outTrunc.text;
    if (errTrunc != null) result['stderr'] = errTrunc.text;
    if ((outTrunc?.truncated ?? false) || (errTrunc?.truncated ?? false)) {
      result['truncated'] = true;
      if (outTrunc != null && outTrunc.truncated) {
        result['omitted_stdout_bytes'] = outTrunc.omittedBytes;
        result['omitted_stdout_lines'] = outTrunc.omittedLines;
      }
      if (errTrunc != null && errTrunc.truncated) {
        result['omitted_stderr_bytes'] = errTrunc.omittedBytes;
        result['omitted_stderr_lines'] = errTrunc.omittedLines;
      }
    }
    return result;
  }

  static Map<String, dynamic> _formatChannelJson(
    String runtime,
    String? raw, {
    required int durationMs,
  }) {
    if (raw == null || raw.isEmpty) {
      return {
        'runtime': runtime,
        'ok': true,
        'status': 'ok',
        'result': null,
        'logs': const <String>[],
        'duration_ms': durationMs,
      };
    }
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final normalized = _normalizeStructuredResult(
      runtime,
      decoded,
      durationMs: durationMs,
    );
    final serialized = jsonEncode(normalized);
    if (serialized.length > maxOutputChars) {
      final trunc = _truncateWithStats(serialized);
      return {
        'runtime': runtime,
        'ok': normalized['ok'] == true,
        'status': normalized['status'],
        'output': trunc.text,
        'truncated': true,
        'omitted_bytes': trunc.omittedBytes,
        'omitted_lines': trunc.omittedLines,
        'duration_ms': durationMs,
      };
    }
    return normalized;
  }

  static TruncationResult _truncateWithStats(String s) =>
      ContextTruncation.truncateText(s, maxChars: maxOutputChars);
}

class _CancelledSignal implements Exception {}

class _BoundedStreamCollector {
  _BoundedStreamCollector(this.maxBytes);

  final int maxBytes;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  int _droppedBytes = 0;
  int _droppedLines = 0;

  void add(List<int> chunk) {
    final remaining = maxBytes - _buffer.length;
    if (remaining <= 0) {
      _countDropped(chunk);
      return;
    }
    if (chunk.length <= remaining) {
      _buffer.add(chunk);
    } else {
      _buffer.add(chunk.sublist(0, remaining));
      _countDropped(chunk.sublist(remaining));
    }
  }

  void _countDropped(List<int> dropped) {
    _droppedBytes += dropped.length;
    var nl = 0;
    for (final b in dropped) {
      if (b == 10) nl++;
    }
    _droppedLines += nl == 0 && dropped.isNotEmpty ? 1 : nl;
  }

  TruncationResult format(int maxChars) {
    final decoded = utf8.decode(_buffer.takeBytes(), allowMalformed: true);
    final trunc = ContextTruncation.truncateText(decoded, maxChars: maxChars);
    if (_droppedBytes == 0) return trunc;

    final totalOmittedBytes = trunc.omittedBytes + _droppedBytes;
    final totalOmittedLines = trunc.omittedLines + _droppedLines;
    final baseText = trunc.truncated
        ? trunc.text.replaceFirst(RegExp(r'\n\.\.\. \[truncated:[^\]]*\]$'), '')
        : trunc.text;
    return TruncationResult(
      text:
          '$baseText\n... [truncated: $totalOmittedLines lines, $totalOmittedBytes bytes omitted]',
      truncated: true,
      omittedChars: trunc.omittedChars + _droppedBytes,
      omittedBytes: totalOmittedBytes,
      omittedLines: totalOmittedLines,
    );
  }
}
