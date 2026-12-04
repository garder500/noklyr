import 'dart:convert';

/// Healthy loop guardrail detecting dead loops (identical consecutive tool call
/// batches) and stuck repeated errors across unbounded harness iterations.
class LoopGuard {
  LoopGuard({
    this.maxConsecutiveRepeatedCalls = 4,
    this.maxConsecutiveErrors = 3,
  });

  final int maxConsecutiveRepeatedCalls;
  final int maxConsecutiveErrors;

  String? _lastCallSig;
  int _repeatCalls = 0;

  String? _lastErrorSig;
  int _repeatErrors = 0;

  /// Records one executed tool-call batch. Returns a human-readable reason to
  /// halt the loop cleanly if a dead loop or repeated failure is detected.
  String? observeBatch({
    required List<({String name, String input})> calls,
    required List<String> outputs,
  }) {
    if (calls.isEmpty) return null;

    final callSig = [
      for (final c in calls) '${c.name}:${_canonicalInput(c.input)}',
    ].join('||');
    if (callSig == _lastCallSig) {
      _repeatCalls++;
    } else {
      _lastCallSig = callSig;
      _repeatCalls = 1;
    }
    if (_repeatCalls >= maxConsecutiveRepeatedCalls) {
      final names = calls.map((c) => c.name).toSet().join(', ');
      return 'Stopped repeated loop: "$names" was called with identical arguments $_repeatCalls times in a row.';
    }

    final errors = [
      for (final out in outputs) ?_extractError(out),
    ];
    if (outputs.isNotEmpty && errors.length == outputs.length) {
      final errSig = errors.join('||');
      if (errSig == _lastErrorSig) {
        _repeatErrors++;
      } else {
        _lastErrorSig = errSig;
        _repeatErrors = 1;
      }
      if (_repeatErrors >= maxConsecutiveErrors) {
        final preview = errors.first.length > 160
            ? '${errors.first.substring(0, 157)}...'
            : errors.first;
        return 'Stopped repeated failure loop: tool execution failed $_repeatErrors times in a row ($preview).';
      }
    } else {
      _lastErrorSig = null;
      _repeatErrors = 0;
    }

    return null;
  }

  static String _canonicalInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '{}';
    try {
      final decoded = jsonDecode(trimmed);
      return jsonEncode(_sortKeys(decoded));
    } catch (_) {
      return trimmed.replaceAll(RegExp(r'\s+'), ' ');
    }
  }

  static Object? _sortKeys(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => k.toString()).toList()..sort();
      return {for (final k in keys) k: _sortKeys(v[k])};
    }
    if (v is List) {
      return [for (final item in v) _sortKeys(item)];
    }
    return v;
  }

  static String? _extractError(String output) {
    final trimmed = output.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('Error:') ||
        trimmed.startsWith('Tool execution error:') ||
        trimmed.startsWith('User denied') ||
        trimmed.startsWith('Permission denied')) {
      return trimmed.replaceAll(RegExp(r'\s+'), ' ');
    }
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map && decoded['ok'] == false) {
          final err = decoded['error']?.toString().trim();
          if (err != null && err.isNotEmpty) {
            return err.replaceAll(RegExp(r'\s+'), ' ');
          }
          return 'ok:false';
        }
      } catch (_) {}
    }
    return null;
  }
}
