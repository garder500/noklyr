import 'dart:convert';

import 'package:noklyr/data/harness/code_mode/code_mode_trace.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Base item produced by [TurnTimelineGrouper] for the Agent chat timeline.
sealed class ChatTimelineItem {
  const ChatTimelineItem();
}

class UserTimelineItem extends ChatTimelineItem {
  const UserTimelineItem(this.message);
  final AgentMessage message;
}

class CompactionTimelineItem extends ChatTimelineItem {
  const CompactionTimelineItem(this.message);
  final AgentMessage message;
}

class ThinkingTraceEntry {
  const ThinkingTraceEntry({
    required this.stepId,
    required this.text,
  });

  final String stepId;
  final String text;
}

/// One chronological step of an assistant turn: a thinking trace, an
/// intermediate assistant note, a tool call, or a decided approval. Each step
/// is rendered as its own independently collapsible card.
sealed class TurnStep {
  const TurnStep({required this.key});

  /// Stable identity of the step within its turn (used for expansion state).
  final String key;
}

class ThinkingTurnStep extends TurnStep {
  const ThinkingTurnStep({
    required super.key,
    required this.stepId,
    required this.text,
    this.isLive = false,
  });

  final String stepId;
  final String text;

  /// True for the reasoning currently streaming (not yet persisted).
  final bool isLive;
}

class NoteTurnStep extends TurnStep {
  const NoteTurnStep({required super.key, required this.message});
  final AgentMessage message;
}

class ToolTurnStep extends TurnStep {
  const ToolTurnStep({required super.key, required this.message});
  final AgentMessage message;
}

class ApprovalTurnStep extends TurnStep {
  const ApprovalTurnStep({required super.key, required this.message});
  final AgentMessage message;
}

/// All steps (thinking, intermediate assistant notes, tool calls, approvals,
/// and the prominent final assistant response) grouped into one visual turn.
class AssistantTurnTimelineItem extends ChatTimelineItem {
  const AssistantTurnTimelineItem({
    required this.turnKey,
    this.thinkingEntries = const [],
    this.intermediateMessages = const [],
    this.toolRows = const [],
    this.pendingApprovals = const [],
    this.decidedApprovals = const [],
    this.steps = const [],
    this.finalAssistantMessage,
    this.isActive = false,
    this.liveThinkingText,
    this.liveStatus,
    this.durationMs,
  });

  final String turnKey;
  final List<ThinkingTraceEntry> thinkingEntries;
  final List<AgentMessage> intermediateMessages;
  final List<AgentMessage> toolRows;
  final List<AgentMessage> pendingApprovals;
  final List<AgentMessage> decidedApprovals;

  /// Chronological steps of the turn (thinking, notes, tool calls, decided
  /// approvals). Empty for turns built by hand: [timelineSteps] then rebuilds
  /// an order from the flat lists.
  final List<TurnStep> steps;
  final AgentMessage? finalAssistantMessage;
  final bool isActive;
  final String? liveThinkingText;
  final String? liveStatus;
  final int? durationMs;

  bool get hasActivityDrawer =>
      isActive ||
      thinkingEntries.isNotEmpty ||
      (liveThinkingText != null && liveThinkingText!.trim().isNotEmpty) ||
      intermediateMessages.isNotEmpty ||
      toolRows.isNotEmpty ||
      decidedApprovals.isNotEmpty;

  /// Steps to render, in chronological order. Falls back to the flat lists
  /// (thinking first, then notes, tools and decided approvals) when the item
  /// was not produced by [TurnTimelineGrouper.group].
  List<TurnStep> get timelineSteps {
    if (steps.isNotEmpty) return steps;
    final rebuilt = <TurnStep>[];
    for (var i = 0; i < thinkingEntries.length; i++) {
      rebuilt.add(
        ThinkingTurnStep(
          key: 'thinking:$i',
          stepId: thinkingEntries[i].stepId,
          text: thinkingEntries[i].text,
        ),
      );
    }
    for (final m in intermediateMessages) {
      rebuilt.add(NoteTurnStep(key: 'note:${m.id}', message: m));
    }
    for (final m in toolRows) {
      rebuilt.add(ToolTurnStep(key: 'tool:${m.id}', message: m));
    }
    for (final m in decidedApprovals) {
      rebuilt.add(ApprovalTurnStep(key: 'approval:${m.id}', message: m));
    }
    return rebuilt;
  }

  /// Count of logical tool actions executed (counting Code Mode sub-calls if >0,
  /// else raw tool rows).
  int get toolActionCount {
    if (toolRows.isEmpty) return 0;
    var count = 0;
    for (final row in toolRows) {
      if (row.toolName == 'execute_code') {
        final trace = CodeRunTrace.tryParse(row.content);
        if (trace != null && trace.calls.isNotEmpty) {
          count += trace.calls.length;
          continue;
        }
      }
      count += 1;
    }
    return count;
  }
}

/// Groups a flat [AgentMessage] history into condensed user / compaction / turn
/// blocks so intermediate steps & tool calls stay neatly collapsed while the
/// final response remains primary and readable.
class TurnTimelineGrouper {
  const TurnTimelineGrouper._();

  static List<ChatTimelineItem> group(
    List<AgentMessage> messages, {
    bool isStreaming = false,
    String? liveThinkingText,
    String? liveStatus,
    DateTime? runStartedAt,
  }) {
    final items = <ChatTimelineItem>[];
    final segment = <AgentMessage>[];

    void flushSegment({required bool active}) {
      if (segment.isEmpty) {
        if (active) {
          items.add(
            AssistantTurnTimelineItem(
              turnKey: 'live_pending',
              isActive: true,
              liveThinkingText: liveThinkingText,
              liveStatus: liveStatus,
            ),
          );
        }
        return;
      }
      items.add(
        _buildTurnItem(
          List<AgentMessage>.from(segment),
          isActive: active,
          liveThinkingText: active ? liveThinkingText : null,
          liveStatus: active ? liveStatus : null,
          runStartedAt: active ? runStartedAt : null,
        ),
      );
      segment.clear();
    }

    for (final msg in messages) {
      if (msg.role == AgentMessageRole.user) {
        flushSegment(active: false);
        items.add(UserTimelineItem(msg));
      } else if (msg.role == AgentMessageRole.compaction) {
        flushSegment(active: false);
        items.add(CompactionTimelineItem(msg));
      } else {
        segment.add(msg);
      }
    }

    if (segment.isNotEmpty || isStreaming) {
      flushSegment(active: isStreaming);
    }

    return items;
  }

  static AssistantTurnTimelineItem _buildTurnItem(
    List<AgentMessage> segment, {
    required bool isActive,
    String? liveThinkingText,
    String? liveStatus,
    DateTime? runStartedAt,
  }) {
    // Identify final assistant output: the last assistant row ONLY if no tool or
    // approval rows appeared after it (meaning the agent actually finished its
    // tool loop with a final answer). Notice: an assistant notice saved after
    // tool calls (e.g. LoopGuard) also sits at the end cleanly.
    final lastAssistantIdx = segment.lastIndexWhere(
      (m) => m.role == AgentMessageRole.assistant,
    );
    final hasLaterNonAssistant =
        lastAssistantIdx != -1 &&
        segment
            .sublist(lastAssistantIdx + 1)
            .any((m) => m.role != AgentMessageRole.assistant);

    final AgentMessage? finalAssistant =
        (lastAssistantIdx != -1 && !hasLaterNonAssistant)
        ? segment[lastAssistantIdx]
        : null;

    final intermediateMessages = <AgentMessage>[];
    final toolRows = <AgentMessage>[];
    final pendingApprovals = <AgentMessage>[];
    final decidedApprovals = <AgentMessage>[];
    final thinkingEntries = <ThinkingTraceEntry>[];
    final seenThinking = <String>{};
    final steps = <TurnStep>[];

    void recordThinking(AgentMessage m) {
      final text = extractReasoningText(m.reasoningJson);
      if (text == null || text.trim().isEmpty) return;
      final key = '${m.stepId ?? m.id}:$text';
      if (seenThinking.add(key)) {
        thinkingEntries.add(
          ThinkingTraceEntry(stepId: m.stepId ?? m.id, text: text.trim()),
        );
        steps.add(
          ThinkingTurnStep(
            key: 'thinking:${thinkingEntries.length - 1}',
            stepId: m.stepId ?? m.id,
            text: text.trim(),
          ),
        );
      }
    }

    for (var i = 0; i < segment.length; i++) {
      final m = segment[i];
      recordThinking(m);

      switch (m.role) {
        case AgentMessageRole.assistant:
          if (identical(m, finalAssistant)) break;
          if (m.content.trim().isNotEmpty) {
            intermediateMessages.add(m);
            steps.add(NoteTurnStep(key: 'note:${m.id}', message: m));
          }
        case AgentMessageRole.tool:
          toolRows.add(m);
          steps.add(ToolTurnStep(key: 'tool:${m.id}', message: m));
        case AgentMessageRole.approval:
          if (m.approvalStatus == ApprovalStatus.pending) {
            // Pending approvals stay their own prominent interactive card.
            pendingApprovals.add(m);
          } else {
            decidedApprovals.add(m);
            steps.add(ApprovalTurnStep(key: 'approval:${m.id}', message: m));
          }
        case AgentMessageRole.user:
        case AgentMessageRole.compaction:
          break;
      }
    }

    // Avoid showing duplicate live thinking text when the active turn's last
    // step already finalized its persisted thinking entry matching it.
    String? effectiveLiveThinking = liveThinkingText?.trim();
    if (effectiveLiveThinking != null && effectiveLiveThinking.isEmpty) {
      effectiveLiveThinking = null;
    }
    if (effectiveLiveThinking != null &&
        thinkingEntries.isNotEmpty &&
        thinkingEntries.last.text == effectiveLiveThinking) {
      effectiveLiveThinking = null;
    }

    int? durationMs;
    if (!isActive && segment.isNotEmpty) {
      final spanMs = segment.last.createdAt
          .difference(segment.first.createdAt)
          .inMilliseconds;
      var codeTraceMs = 0;
      for (final row in toolRows) {
        if (row.toolName == 'execute_code') {
          codeTraceMs += CodeRunTrace.tryParse(row.content)?.durationMs ?? 0;
        }
      }
      final best = spanMs >= codeTraceMs ? spanMs : codeTraceMs;
      if (best > 0) durationMs = best;
    } else if (isActive && runStartedAt != null) {
      durationMs = DateTime.now().difference(runStartedAt).inMilliseconds;
    }

    return AssistantTurnTimelineItem(
      turnKey: segment.first.id,
      thinkingEntries: thinkingEntries,
      intermediateMessages: intermediateMessages,
      toolRows: toolRows,
      pendingApprovals: pendingApprovals,
      decidedApprovals: decidedApprovals,
      steps: steps,
      finalAssistantMessage: finalAssistant,
      isActive: isActive,
      liveThinkingText: effectiveLiveThinking,
      liveStatus: liveStatus,
      durationMs: durationMs,
    );
  }

  static String? extractReasoningText(String? reasoningJson) {
    if (reasoningJson == null || reasoningJson.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(reasoningJson);
      if (decoded is Map && decoded['text'] != null) {
        return decoded['text'].toString();
      }
    } catch (_) {}
    return null;
  }
}
