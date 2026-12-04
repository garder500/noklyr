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

  /// Per-assistant auto-compaction trigger threshold (10%–95% of window).
  static double thresholdFor(AgentEndpoint endpoint) =>
      endpoint.autoCompactThresholdPercent.clamp(10, 95) / 100.0;

  /// Estimated prompt size before the next request: combines the last
  /// measured prompt + pending turns, and a character-based floor across active
  /// rows so providers omitting SSE usage still trigger auto-compaction.
  static int estimateTokens(AgentConversation conv, List<AgentMessage> rows) {
    final active = rowsSinceCompaction(rows);
    final maskBoundaryId = activeMaskBoundaryId(rows);
    final maskBoundaryIdx = maskBoundaryId == null
        ? -1
        : active.indexWhere((m) => m.id == maskBoundaryId);

    var pendingChars = 0;
    var activeChars = 0;
    for (var idx = 0; idx < active.length; idx++) {
      final m = active[idx];
      final outLen =
          (maskBoundaryIdx > 0 &&
              idx < maskBoundaryIdx &&
              isPrunableToolRow(m))
          ? prunedToolStub(m).length
          : (m.toolOutput?.length ?? 0);
      final chars = m.content.length + (m.toolInput?.length ?? 0) + outLen;
      activeChars += chars;
      if (!m.createdAt.isBefore(conv.updatedAt)) {
        pendingChars += chars;
      }
    }
    return math.max(
      conv.contextPromptTokens + (pendingChars / 3.5).ceil(),
      (activeChars / 3.5).ceil(),
    );
  }

  static bool needsCompaction(
    AgentEndpoint endpoint,
    AgentConversation conv,
    List<AgentMessage> rows,
  ) {
    // On-device prompts are already fitted to the tiny window (and their
    // token counts are estimates): no automatic compaction there.
    if (endpoint.kind == AgentBackendKind.localOnDevice ||
        !endpoint.autoCompactEnabled) {
      return false;
    }
    return estimateTokens(conv, rows) >=
        ContextMeter.windowFor(endpoint) * thresholdFor(endpoint);
  }

  /// Compacts [conversationId]. Stage 1 (`allowMaskOnly: true`) tries zero-LLM
  /// masking of old large tool/`search_tools` outputs before falling back to
  /// Stage 2 full LLM summarization. Returns null when nothing is old enough.
  Future<AgentMessage?> compact({
    required AgentEndpoint endpoint,
    required String conversationId,
    bool allowMaskOnly = true,
  }) async {
    final rows = await repository.listMessages(conversationId);
    final active = rowsSinceCompaction(rows);

    // Prefer keeping the last 2 user turns verbatim; fall back to keeping 1
    // user turn, or keeping the latest tool-loop step when a single prompt ran
    // many heavy tool steps. Cutting at a user message or stepId boundary
    // never splits a tool call from its result.
    final userIdx = [
      for (var i = 0; i < active.length; i++)
        if (active[i].role == AgentMessageRole.user) i,
    ];
    bool hasCompactable(int cutIdx) =>
        cutIdx > 0 &&
        active
            .sublist(0, cutIdx)
            .any((m) => m.role != AgentMessageRole.compaction);

    int? cut;
    if (userIdx.length >= 2 && hasCompactable(userIdx[userIdx.length - 2])) {
      cut = userIdx[userIdx.length - 2];
    } else if (userIdx.length >= 2 && hasCompactable(userIdx.last)) {
      cut = userIdx.last;
    } else if (userIdx.length <= 1) {
      final scanFrom = userIdx.isEmpty ? 0 : userIdx.single + 1;
      final stepStarts = <int>[];
      String? lastStep;
      for (var i = scanFrom; i < active.length; i++) {
        final step = active[i].stepId;
        if (step != null && step != lastStep) {
          stepStarts.add(i);
          lastStep = step;
        }
      }
      if (stepStarts.length >= 2 && hasCompactable(stepStarts.last)) {
        cut = stepStarts.last;
      }
    }
    if (cut == null) return null;
    final old = active.sublist(0, cut);
    final keepFrom = active[cut];

    if (allowMaskOnly) {
      final existingMaskId = activeMaskBoundaryId(rows);
      final existingMaskIdx = existingMaskId == null
          ? 0
          : math.max(0, active.indexWhere((m) => m.id == existingMaskId));

      var prunableCount = 0;
      var savedChars = 0;
      for (var idx = existingMaskIdx; idx < cut; idx++) {
        final m = active[idx];
        if (isPrunableToolRow(m)) {
          final rawLen = m.toolOutput!.length;
          final stubLen = prunedToolStub(m).length;
          if (rawLen > stubLen) {
            prunableCount++;
            savedChars += rawLen - stubLen;
          }
        }
      }

      if (prunableCount > 0 && savedChars >= 2000) {
        var totalActiveChars = 0;
        for (var idx = 0; idx < active.length; idx++) {
          final m = active[idx];
          final alreadyMasked = idx < existingMaskIdx && isPrunableToolRow(m);
          final outLen = alreadyMasked
              ? prunedToolStub(m).length
              : (m.toolOutput?.length ?? 0);
          totalActiveChars +=
              m.content.length + (m.toolInput?.length ?? 0) + outLen;
        }
        final postMaskFromChars =
            ((totalActiveChars - savedChars) / 3.5).ceil();
        final conv = await repository.getConversation(conversationId);
        final savedTokens = (savedChars / 3.5).round();
        final postMaskEst = math.max(
          postMaskFromChars,
          math.max(0, (conv?.contextPromptTokens ?? 0) - savedTokens),
        );
        final limit = ContextMeter.windowFor(endpoint) * thresholdFor(endpoint);
        if (postMaskEst < limit * 0.9) {
          final maskRow = await repository.saveMessage(
            endpointId: endpoint.id,
            conversationId: conversationId,
            role: AgentMessageRole.compaction,
            content:
                'Pruned $prunableCount large tool output(s) (~${ContextMeter.short(savedTokens)} tokens freed, no LLM call). All user and assistant messages remain verbatim.',
            toolInput: jsonEncode({
              'mode': 'mask',
              'maskBefore': keepFrom.id,
              'prunedCount': prunableCount,
              'savedChars': savedChars,
            }),
          );
          if (conv != null) {
            await repository.updateConversation(
              conv.copyWith(
                contextPromptTokens: postMaskEst,
                updatedAt: DateTime.now(),
              ),
            );
          }
          return maskRow;
        }
      }
    }

    // The summary request must itself fit the window: keep the most recent
    // part of the old turns within ~50% of it.
    final window = ContextMeter.windowFor(endpoint);
    final maxChars = math.min(60000, (window * 3.5 * 0.5).floor());
    final rendered = _render(old, maxChars);

    final summaryEp =
        (endpoint.compactionModel != null &&
            endpoint.compactionModel!.trim().isNotEmpty)
        ? endpoint.copyWith(model: endpoint.compactionModel!.trim())
        : endpoint;

    String summary;
    var method = 'llm';
    try {
      summary = (await models.complete(
        endpoint: summaryEp,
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
        (n, m) =>
            n +
            m.content.length +
            (m.toolInput?.length ?? 0) +
            (m.toolOutput?.length ?? 0),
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
