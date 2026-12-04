import 'dart:convert';

import 'package:noklyr/domain/models/noklyr_models.dart';

/// Provider-neutral view of a conversation, built from stored rows.
///
/// Rules (shared by every request builder):
/// 1. It starts at the LAST compaction row: older rows stay in the DB for
///    display but are replaced by the summary.
/// 2. Rows of one model response (same stepId) form ONE assistant turn
///    (text + all its tool calls), wherever their rows were saved (tool rows
///    of approved calls are saved later than the response).
/// 3. Every tool call has a result: a missing output (app killed, stop) is
///    answered as interrupted, so providers never get a dangling tool_use.
/// 4. Approval rows are UI only. Legacy rows (no stepId) keep their old
///    one-turn-per-row shape so existing requests stay byte-identical.
sealed class TranscriptEntry {
  const TranscriptEntry();
}

class TUser extends TranscriptEntry {
  const TUser(this.text);
  final String text;
}

class TAssistant extends TranscriptEntry {
  TAssistant({
    this.text = '',
    List<TCall>? calls,
    this.reasoning,
    this.legacy = false,
  }) : calls = calls ?? [];

  String text;
  final List<TCall> calls;

  /// {"field": ..., "text": ...} to replay with the tool calls, if any.
  Map<String, String>? reasoning;

  /// Built from a single legacy row (text-only or one tool call).
  final bool legacy;
}

class TCall {
  const TCall({
    required this.id,
    required this.name,
    required this.input,
    required this.output,
    this.isError = false,
  });

  final String id;
  final String name;
  final String input;
  final String output;
  final bool isError;
}

const kInterruptedResult = '[no result: the tool call was interrupted]';

/// Rows from the last compaction on; the compaction row itself first.
List<AgentMessage> rowsSinceCompaction(List<AgentMessage> rows) {
  final i = rows.lastIndexWhere((m) => m.role == AgentMessageRole.compaction);
  return i <= 0 ? rows : rows.sublist(i);
}

String compactionPreamble(String summary) =>
    '<conversation_summary>\n'
    'Earlier turns of this conversation were compacted. Summary:\n'
    '$summary\n'
    '</conversation_summary>';

List<TranscriptEntry> buildTranscript(List<AgentMessage> rows) {
  final out = <TranscriptEntry>[];
  final steps = <String, TAssistant>{};

  for (final m in rowsSinceCompaction(rows)) {
    switch (m.role) {
      case AgentMessageRole.compaction:
        out.add(TUser(compactionPreamble(m.content)));
      case AgentMessageRole.user:
        out.add(TUser(m.content));
      case AgentMessageRole.approval:
        break;
      case AgentMessageRole.assistant:
        final step = m.stepId;
        if (step == null) {
          out.add(TAssistant(text: m.content, legacy: true));
        } else {
          final e = steps.putIfAbsent(step, () {
            final created = TAssistant();
            out.add(created);
            return created;
          });
          e.text = e.text.isEmpty ? m.content : '${e.text}\n${m.content}';
          e.reasoning ??= _reasoning(m.reasoningJson);
        }
      case AgentMessageRole.tool:
        final call = TCall(
          id: m.toolCallId ?? m.id,
          name: m.toolName ?? 'tool',
          input: m.toolInput ?? '{}',
          output: m.toolOutput ?? kInterruptedResult,
          isError: m.toolOutput == null,
        );
        final step = m.stepId;
        if (step == null) {
          out.add(TAssistant(calls: [call], legacy: true));
        } else {
          final e = steps.putIfAbsent(step, () {
            final created = TAssistant();
            out.add(created);
            return created;
          });
          e.calls.add(call);
          e.reasoning ??= _reasoning(m.reasoningJson);
        }
    }
  }
  return out;
}

Map<String, String>? _reasoning(String? json) {
  if (json == null) return null;
  try {
    final d = jsonDecode(json);
    if (d is Map && d['field'] is String && d['text'] is String) {
      return {d['field'] as String: d['text'] as String};
    }
  } catch (_) {}
  return null;
}
