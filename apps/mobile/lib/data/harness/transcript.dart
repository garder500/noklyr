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
    this.anthropicThinkingBlocks,
    this.legacy = false,
  }) : calls = calls ?? [];

  String text;
  final List<TCall> calls;

  /// {"field": ..., "text": ...} to replay with the tool calls, if any.
  Map<String, String>? reasoning;

  /// Ordered Anthropic `thinking` (with `signature`) / `redacted_thinking`
  /// blocks to replay at the start of an assistant turn.
  List<Map<String, dynamic>>? anthropicThinkingBlocks;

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

bool isMaskCompaction(AgentMessage m) {
  if (m.role != AgentMessageRole.compaction) return false;
  try {
    final d = jsonDecode(m.toolInput ?? '');
    return d is Map && d['mode'] == 'mask';
  } catch (_) {
    return false;
  }
}

String? compactionMaskBefore(AgentMessage m) {
  try {
    final d = jsonDecode(m.toolInput ?? '');
    if (d is Map && d['mode'] == 'mask' && d['maskBefore'] is String) {
      return d['maskBefore'] as String;
    }
  } catch (_) {}
  return null;
}

String prunedToolStub(AgentMessage m) {
  final chars = m.toolOutput?.length ?? 0;
  final size = chars >= 1000
      ? '${(chars / 1000).toStringAsFixed(1)}k chars'
      : '$chars chars';
  return '[pruned: ${m.toolName ?? 'tool'} output ($size); findings summarized in assistant reply]';
}

bool isPrunableToolRow(AgentMessage m) =>
    m.role == AgentMessageRole.tool &&
    m.toolOutput != null &&
    (m.toolName == 'search_tools' || m.toolOutput!.length > 1200);

/// Returns `maskBefore` row id of the latest zero-LLM observation-mask row
/// that occurred after the last full LLM compaction, if any.
String? activeMaskBoundaryId(List<AgentMessage> rows) {
  final fullIdx = rows.lastIndexWhere(
    (m) => m.role == AgentMessageRole.compaction && !isMaskCompaction(m),
  );
  final maskIdx = rows.lastIndexWhere(isMaskCompaction);
  if (maskIdx < 0 || maskIdx < fullIdx) return null;
  return compactionMaskBefore(rows[maskIdx]);
}

/// The last full compaction row first, then the non-compaction rows it kept verbatim.
///
/// A compaction row is saved AFTER the turns it keeps, so it records the id
/// of the first kept row in `toolInput`: `{"keepFrom": "<row id>"}`.
List<AgentMessage> rowsSinceCompaction(List<AgentMessage> rows) {
  final i = rows.lastIndexWhere(
    (m) => m.role == AgentMessageRole.compaction && !isMaskCompaction(m),
  );
  if (i < 0) {
    return [
      for (final m in rows)
        if (!isMaskCompaction(m)) m,
    ];
  }
  final c = rows[i];
  final keepFrom = compactionKeepFrom(c);
  final k = keepFrom == null ? -1 : rows.indexWhere((m) => m.id == keepFrom);
  final kept = k < 0 ? rows.sublist(i + 1) : rows.sublist(k);
  // An older compaction saved among the kept rows is already folded into
  // this summary: never replay it as a second summary turn.
  return [
    c,
    for (final m in kept)
      if (m.role != AgentMessageRole.compaction) m,
  ];
}

/// Id of the first row a compaction kept verbatim (null = rows after it).
String? compactionKeepFrom(AgentMessage compaction) {
  try {
    final d = jsonDecode(compaction.toolInput ?? '');
    if (d is Map && d['keepFrom'] is String) return d['keepFrom'] as String;
  } catch (_) {}
  return null;
}

String compactionPreamble(String summary) =>
    '<conversation_summary>\n'
    'Earlier turns of this conversation were compacted. Summary:\n'
    '$summary\n'
    '</conversation_summary>';

List<TranscriptEntry> buildTranscript(List<AgentMessage> rows) {
  final out = <TranscriptEntry>[];
  final steps = <String, TAssistant>{};
  final active = rowsSinceCompaction(rows);
  final maskBoundaryId = activeMaskBoundaryId(rows);
  final maskBoundaryIdx = maskBoundaryId == null
      ? -1
      : active.indexWhere((m) => m.id == maskBoundaryId);

  for (var idx = 0; idx < active.length; idx++) {
    final m = active[idx];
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
          e.anthropicThinkingBlocks ??= _anthropicBlocks(m.reasoningJson);
        }
      case AgentMessageRole.tool:
        final output =
            (maskBoundaryIdx > 0 &&
                idx < maskBoundaryIdx &&
                isPrunableToolRow(m))
            ? prunedToolStub(m)
            : (m.toolOutput ?? kInterruptedResult);
        final call = TCall(
          id: m.toolCallId ?? m.id,
          name: m.toolName ?? 'tool',
          input: m.toolInput ?? '{}',
          output: output,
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
          e.anthropicThinkingBlocks ??= _anthropicBlocks(m.reasoningJson);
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
      final field = d['field'] as String;
      final text = d['text'] as String;
      if (field == 'anthropic_thinking') {
        return text.isEmpty ? null : {'reasoning_content': text};
      }
      return {field: text};
    }
  } catch (_) {}
  return null;
}

List<Map<String, dynamic>>? _anthropicBlocks(String? json) {
  if (json == null || json.trim().isEmpty) return null;
  try {
    final d = jsonDecode(json);
    if (d is! Map) return null;
    final rawBlocks = d['blocks'];
    if (rawBlocks is! List || rawBlocks.isEmpty) return null;
    final out = <Map<String, dynamic>>[];
    for (final b in rawBlocks) {
      if (b is! Map) continue;
      final type = b['type']?.toString();
      if (type == 'thinking') {
        final sig = b['signature']?.toString() ?? '';
        if (sig.isNotEmpty) {
          out.add({
            'type': 'thinking',
            'thinking': b['thinking']?.toString() ?? '',
            'signature': sig,
          });
        }
      } else if (type == 'redacted_thinking') {
        final data = b['data']?.toString() ?? '';
        if (data.isNotEmpty) {
          out.add({'type': 'redacted_thinking', 'data': data});
        }
      }
    }
    return out.isEmpty ? null : out;
  } catch (_) {
    return null;
  }
}
