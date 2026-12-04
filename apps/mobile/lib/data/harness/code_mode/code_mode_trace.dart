import 'dart:convert';

/// Execution status of a single SDK call made inside an `execute_code` run.
enum CodeSubCallStatus {
  running,
  confirm,
  ok,
  denied,
  error;

  static CodeSubCallStatus fromName(String raw) =>
      CodeSubCallStatus.values.firstWhere(
        (v) => v.name == raw,
        orElse: () => CodeSubCallStatus.error,
      );
}

/// Trace entry for one SDK sub-call inside a Code Mode script.
class CodeSubCallTrace {
  const CodeSubCallTrace({
    required this.sdk,
    required this.raw,
    this.target,
    required this.status,
    this.durationMs,
  });

  final String sdk;
  final String raw;
  final String? target;
  final CodeSubCallStatus status;
  final int? durationMs;

  CodeSubCallTrace copyWith({
    CodeSubCallStatus? status,
    int? durationMs,
  }) =>
      CodeSubCallTrace(
        sdk: sdk,
        raw: raw,
        target: target,
        status: status ?? this.status,
        durationMs: durationMs ?? this.durationMs,
      );

  Map<String, dynamic> toJson() => {
        'sdk': sdk,
        'raw': raw,
        if (target != null && target!.isNotEmpty) 'target': target,
        'status': status.name,
        if (durationMs != null) 'durationMs': durationMs,
      };

  factory CodeSubCallTrace.fromJson(Map<String, dynamic> json) =>
      CodeSubCallTrace(
        sdk: json['sdk']?.toString() ?? '',
        raw: json['raw']?.toString() ?? '',
        target: json['target']?.toString(),
        status: CodeSubCallStatus.fromName(
          json['status']?.toString() ?? 'error',
        ),
        durationMs: (json['durationMs'] as num?)?.toInt(),
      );
}

/// Structured live trace persisted in `AgentMessage.content` for `execute_code`
/// rows (UI-only; `transcript.dart` never sends `content` of tool rows to the LLM).
class CodeRunTrace {
  const CodeRunTrace({
    this.version = 1,
    required this.status,
    this.durationMs,
    this.calls = const [],
  });

  final int version;

  /// `'running' | 'done' | 'error' | 'cancelled'`
  final String status;
  final int? durationMs;
  final List<CodeSubCallTrace> calls;

  String toJsonString() => jsonEncode({
        'v': version,
        'status': status,
        if (durationMs != null) 'durationMs': durationMs,
        'calls': [for (final c in calls) c.toJson()],
      });

  static CodeRunTrace? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> || decoded['v'] == null) {
        return null;
      }
      final rawCalls = decoded['calls'];
      final calls = rawCalls is List
          ? [
              for (final item in rawCalls.whereType<Map<String, dynamic>>())
                CodeSubCallTrace.fromJson(item),
            ]
          : const <CodeSubCallTrace>[];
      return CodeRunTrace(
        version: (decoded['v'] as num?)?.toInt() ?? 1,
        status: decoded['status']?.toString() ?? 'done',
        durationMs: (decoded['durationMs'] as num?)?.toInt(),
        calls: calls,
      );
    } catch (_) {
      return null;
    }
  }
}
