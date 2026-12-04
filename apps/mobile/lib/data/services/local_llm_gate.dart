import 'dart:async';

/// Global mutex for on-device LLM generations.
///
/// The native `local_llm_stream` EventChannel accepts one listener at a time
/// and the LiteRT engine is shared: two concurrent generations (agent chat +
/// Translate Pro, or a sub-call while streaming) would cancel or corrupt each
/// other. Every local generation must run inside [LocalLlmGate.instance].
class LocalLlmGate {
  LocalLlmGate._();

  static final LocalLlmGate instance = LocalLlmGate._();

  Future<void> _tail = Future<void>.value();

  /// Waits for the previous holder, then returns a release callback.
  /// Always call it (use try/finally).
  Future<void Function()> acquire() async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    await previous;
    var released = false;
    return () {
      if (released) return;
      released = true;
      done.complete();
    };
  }

  /// Runs [body] while holding the gate.
  Future<T> run<T>(Future<T> Function() body) async {
    final release = await acquire();
    try {
      return await body();
    } finally {
      release();
    }
  }
}
