import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

/// Result returned by a [CodeSandbox] execution.
class CodeSandboxResult {
  const CodeSandboxResult({
    required this.ok,
    this.result,
    this.logs = const [],
    this.error,
    this.cancelled = false,
    this.timedOut = false,
  });

  final bool ok;
  final dynamic result;
  final List<String> logs;
  final String? error;
  final bool cancelled;
  final bool timedOut;
}

/// Cooperative cancellation & timeout token for a sandbox run.
class CodeSandboxCancellationToken {
  bool _cancelled = false;
  bool _timedOut = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;
  bool get isTimedOut => _timedOut;

  void cancel({bool timedOut = false}) {
    if (_cancelled) return;
    _cancelled = true;
    _timedOut = timedOut;
    final snapshot = List<void Function()>.from(_listeners);
    _listeners.clear();
    for (final fn in snapshot) {
      fn();
    }
  }

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

/// Execution timer that excludes paused intervals (e.g. human approval waits)
/// from the active timeout budget. Supports nested/concurrent pauses via [_pauseDepth].
class PausableExecutionTimer {
  PausableExecutionTimer(this.limit, this.onTimeout);

  final Duration limit;
  final void Function() onTimeout;

  final Stopwatch _stopwatch = Stopwatch();
  Timer? _timer;
  int _pauseDepth = 0;
  bool _disposed = false;

  int get activeElapsedMs => _stopwatch.elapsedMilliseconds;
  bool get isPaused => _pauseDepth > 0;

  void start() {
    if (_disposed) return;
    _pauseDepth = 0;
    _stopwatch.start();
    _arm();
  }

  void pause() {
    if (_disposed) return;
    _pauseDepth++;
    if (_pauseDepth == 1) {
      _timer?.cancel();
      _timer = null;
      _stopwatch.stop();
    }
  }

  void resume() {
    if (_disposed || _pauseDepth == 0) return;
    _pauseDepth--;
    if (_pauseDepth == 0) {
      _stopwatch.start();
      _arm();
    }
  }

  void cancel() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _stopwatch.stop();
  }

  void _arm() {
    _timer?.cancel();
    final remaining = limit - _stopwatch.elapsed;
    if (remaining <= Duration.zero) {
      cancel();
      onTimeout();
      return;
    }
    _timer = Timer(remaining, () {
      if (_disposed || isPaused) return;
      cancel();
      onTimeout();
    });
  }
}

typedef SandboxToolCaller = Future<String> Function(
  String rawToolName,
  Map<String, dynamic> args,
);

/// Abstract JavaScript sandbox used by Code Mode (Android WebView in prod,
/// Node/mock in unit tests).
abstract interface class CodeSandbox {
  Future<CodeSandboxResult> execute({
    required String sdkPreludeJs,
    required String code,
    required SandboxToolCaller onToolCall,
    Duration timeout = const Duration(seconds: 30),
    CodeSandboxCancellationToken? cancellationToken,
  });
}

class _PendingWebViewSession {
  _PendingWebViewSession({
    required this.onToolCall,
    required this.completer,
  });

  final SandboxToolCaller onToolCall;
  final Completer<CodeSandboxResult> completer;
}

/// Ephemeral hardened Android WebView V8 sandbox communicating over
/// `com.noklyr.app/webview`.
class WebViewCodeSandbox implements CodeSandbox {
  WebViewCodeSandbox({
    MethodChannel? channel,
    Uuid? uuid,
    this.androidPlatformOverride,
  })  : _channel = channel ?? const MethodChannel('com.noklyr.app/webview'),
        _uuid = uuid ?? const Uuid();

  final MethodChannel _channel;
  final Uuid _uuid;
  final bool? androidPlatformOverride;

  static final Map<String, _PendingWebViewSession> _sessions = {};
  static final Set<MethodChannel> _handlersInstalled = {};

  void _ensureHandlerInstalled() {
    if (_handlersInstalled.contains(_channel)) return;
    _handlersInstalled.add(_channel);
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'codeModeToolCall') return null;
      final args = call.arguments;
      if (args is! Map) {
        return {'ok': false, 'error': 'Invalid tool bridge arguments'};
      }
      final sessionId = args['sessionId']?.toString() ?? '';
      final toolName = args['toolName']?.toString() ?? '';
      final rawArgsJson = args['argsJson']?.toString() ?? '{}';
      final session = _sessions[sessionId];
      if (session == null) {
        return {'ok': false, 'error': 'Code Mode session is no longer active'};
      }
      Map<String, dynamic> parsedArgs = const {};
      try {
        final decoded = jsonDecode(rawArgsJson);
        if (decoded is Map<String, dynamic>) {
          parsedArgs = decoded;
        }
      } catch (_) {}

      try {
        final result = await session.onToolCall(toolName, parsedArgs);
        return {'ok': true, 'result': result};
      } catch (e) {
        return {'ok': false, 'error': e.toString()};
      }
    });
  }

  @override
  Future<CodeSandboxResult> execute({
    required String sdkPreludeJs,
    required String code,
    required SandboxToolCaller onToolCall,
    Duration timeout = const Duration(seconds: 30),
    CodeSandboxCancellationToken? cancellationToken,
  }) async {
    final isAndroid = androidPlatformOverride ?? Platform.isAndroid;
    if (!isAndroid) {
      throw UnsupportedError(
        'Code Mode WebView JS sandbox is only available on Android',
      );
    }

    _ensureHandlerInstalled();

    final sessionId = _uuid.v4();
    final completer = Completer<CodeSandboxResult>();
    _sessions[sessionId] = _PendingWebViewSession(
      onToolCall: onToolCall,
      completer: completer,
    );

    final effectiveToken = cancellationToken ?? CodeSandboxCancellationToken();
    Timer? fallbackTimer;
    if (cancellationToken == null) {
      fallbackTimer = Timer(timeout, () {
        effectiveToken.cancel(timedOut: true);
      });
    }

    void onCancel() {
      _sessions.remove(sessionId);
      // Fire-and-forget native cleanup so the caller finishes immediately.
      _channel
          .invokeMethod<bool>('cancelCodeSession', {'sessionId': sessionId})
          .catchError((_) => false);
      if (!completer.isCompleted) {
        completer.complete(
          CodeSandboxResult(
            ok: false,
            cancelled: !effectiveToken.isTimedOut,
            timedOut: effectiveToken.isTimedOut,
            error: effectiveToken.isTimedOut
                ? 'Code execution timed out after ${timeout.inSeconds}s.'
                : 'Cancelled by the user.',
          ),
        );
      }
    }

    effectiveToken.addListener(onCancel);

    unawaited(() async {
      try {
        final raw = await _channel.invokeMethod<String>(
          'startCodeSession',
          {
            'sessionId': sessionId,
            'sdkPreludeJs': sdkPreludeJs,
            'code': code,
          },
        );
        if (completer.isCompleted) return;
        if (raw == null || raw.isEmpty) {
          completer.complete(const CodeSandboxResult(ok: true, result: null));
          return;
        }
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final rawLogs = decoded['logs'];
        final logs = rawLogs is List
            ? [for (final l in rawLogs) l.toString()]
            : const <String>[];
        completer.complete(
          CodeSandboxResult(
            ok: decoded['ok'] == true,
            result: decoded['result'],
            logs: logs,
            error: decoded['error']?.toString(),
          ),
        );
      } catch (e) {
        if (!completer.isCompleted) {
          completer.complete(
            CodeSandboxResult(ok: false, error: 'Sandbox error: $e'),
          );
        }
      }
    }());

    try {
      return await completer.future;
    } finally {
      fallbackTimer?.cancel();
      effectiveToken.removeListener(onCancel);
      _sessions.remove(sessionId);
    }
  }
}
