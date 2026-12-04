import 'dart:convert';
import 'dart:math' as math;

import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/harness/transcript.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/tool_result_formatter.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

const kCompactionSystemPrompt =
    'You compact a conversation between a user and an AI assistant that uses '
    'tools (servers, storage, MCP, memory). Write a faithful summary that lets '
    'the assistant continue without the original turns:\n'
    '- the user\'s goals and preferences;\n'
    '- decisions taken and their reasons;\n'
    '- facts learned, with exact names, IDs, numbers, paths, states;\n'
    '- tools used and what they returned (key results only);\n'
    '- open tasks / what was about to happen next.\n'
    'Use short bullet points, in the conversation\'s language. No preamble.';

/// Summarizes the older part of a conversation into a `compaction` row.
///
/// Nothing is deleted: older rows stay visible; the transcript sent to the
/// model starts at the compaction (see [rowsSinceCompaction]).
class Compactor {
  Compactor({required this.repository, required this.models});

  final AgentRepository repository;
  final ModelGateway models;

  /// Auto-compaction threshold (share of the context window).
  static const autoThreshold = 0.8;

  /// Estimated prompt size before the next request: the last measured prompt
  /// plus what was added since (tool results of the previous step...).
  static int estimateTokens(AgentConversation conv, List<AgentMessage> rows) {
    var pendingChars = 0;
    for (final m in rowsSinceCompaction(rows)) {
      if (!m.createdAt.isBefore(conv.updatedAt)) {
        pendingChars += m.content.length + (m.toolOutput?.length ?? 0);
      }
    }
    return conv.contextPromptTokens + (pendingChars / 3.5).ceil();
  }

  static bool needsCompaction(
    AgentEndpoint endpoint,
    AgentConversation conv,
    List<AgentMessage> rows,
  ) {
    // On-device prompts are already fitted to the tiny window (and their
    // token counts are estimates): no automatic compaction there.
    if (endpoint.kind == AgentBackendKind.localOnDevice) return false;
    return estimateTokens(conv, rows) >=
        ContextMeter.windowFor(endpoint) * autoThreshold;
  }

  /// Compacts [conversationId]. Returns the new compaction row, or null when
  /// there is nothing old enough to summarize.
  Future<AgentMessage?> compact({
    required AgentEndpoint endpoint,
    required String conversationId,
  }) async {
    final rows = await repository.listMessages(conversationId);
    final active = rowsSinceCompaction(rows);

    // Keep the last 2 user turns (and everything after) verbatim. Cutting
    // right before a user message never splits a tool call from its result.
    final userIdx = [
      for (var i = 0; i < active.length; i++)
        if (active[i].role == AgentMessageRole.user) i,
    ];
    if (userIdx.length < 2) return null;
    final cut = userIdx[userIdx.length - 2];
    final old = active.sublist(0, cut);
    if (old.where((m) => m.role != AgentMessageRole.compaction).isEmpty) {
      return null;
    }
    final keepFrom = active[cut];

    // The summary request must itself fit the window: keep the most recent
    // part of the old turns within ~50% of it.
    final window = ContextMeter.windowFor(endpoint);
    final maxChars = math.min(60000, (window * 3.5 * 0.5).floor());
    final rendered = _render(old, maxChars);

    String summary;
    var method = 'llm';
    try {
      summary = (await models.complete(
        endpoint: endpoint,
        system: kCompactionSystemPrompt,
        user: rendered,
      )).trim();
      if (summary.isEmpty) throw StateError('empty summary');
    } catch (_) {
      summary = _fallbackDigest(old);
      method = 'fallback';
    }

    final row = await repository.saveMessage(
      endpointId: endpoint.id,
      conversationId: conversationId,
      role: AgentMessageRole.compaction,
      content: summary,
      toolInput: jsonEncode({
        'keepFrom': keepFrom.id,
        'summarized': old.length,
        'method': method,
      }),
    );

    // Context estimate until the next request measures it.
    final conv = await repository.getConversation(conversationId);
    if (conv != null) {
      final kept = rowsSinceCompaction([...rows, row]);
      final chars = kept.fold<int>(
        0,
        (n, m) => n + m.content.length + (m.toolOutput?.length ?? 0),
      );
      await repository.updateConversation(
        conv.copyWith(
          contextPromptTokens: (chars / 3.5).ceil(),
          updatedAt: DateTime.now(),
        ),
      );
    }
    return row;
  }

  static String _render(List<AgentMessage> rows, int maxChars) {
    String clip(String s, int n) =>
        s.length <= n ? s : '${s.substring(0, n)}…[+${s.length - n} chars]';
    final parts = <String>[];
    for (final m in rows) {
      switch (m.role) {
        case AgentMessageRole.compaction:
          parts.add('Earlier summary:\n${m.content}');
        case AgentMessageRole.user:
          parts.add('User: ${clip(m.content, 4000)}');
        case AgentMessageRole.assistant:
          if (m.content.trim().isNotEmpty) {
            parts.add('Assistant: ${clip(m.content, 4000)}');
          }
        case AgentMessageRole.tool:
          final out = ToolResultFormatter.format(m.toolOutput ?? '(no result)');
          parts.add(
            'Tool ${m.toolName}(${clip(m.toolInput ?? '{}', 300)}) -> '
            '${clip(out, 1500)}',
          );
        case AgentMessageRole.approval:
          break;
      }
    }
    // Over budget: keep the most recent turns (older ones are less useful).
    final kept = <String>[];
    var used = 0;
    for (final p in parts.reversed) {
      if (used + p.length > maxChars && kept.isNotEmpty) {
        kept.add('[older turns omitted]');
        break;
      }
      kept.add(p);
      used += p.length;
    }
    return kept.reversed.join('\n\n');
  }

  /// Used when the model cannot summarize: a deterministic digest.
  static String _fallbackDigest(List<AgentMessage> rows) {
    final b = StringBuffer('(automatic digest, the summary model failed)\n');
    for (final m in rows) {
      final line = switch (m.role) {
        AgentMessageRole.user => '- user: ${m.content}',
        AgentMessageRole.assistant => '- assistant: ${m.content}',
        AgentMessageRole.tool =>
          '- tool ${m.toolName}: ${ToolResultFormatter.format(m.toolOutput ?? '')}',
        AgentMessageRole.compaction => '- earlier: ${m.content}',
        AgentMessageRole.approval => '',
      };
      if (line.isEmpty) continue;
      b.writeln(line.length > 220 ? '${line.substring(0, 220)}…' : line);
      if (b.length > 6000) break;
    }
    return b.toString().trim();
  }
}
