import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';
import 'package:noklyr/ui/features/agent/widgets/timeline_step_card.dart';
import 'package:noklyr/ui/features/agent/widgets/turn_timeline_grouper.dart';

/// Renders one complete assistant turn as a chronological list of step cards:
/// 1. A turn header (summary + "Tout déplier" / "Tout replier" toolbar) that
///    also expands/collapses every step when tapped.
/// 2. One independently collapsible card per step: thinking trace, assistant
///    note, tool call (diff / screenshot / raw output / typed error) and
///    decided approval.
/// 3. Pending approvals stay prominent and interactive.
/// 4. The final assistant answer (`EditorialAssistantTurn`) remains primary.
class TurnActivityView extends StatefulWidget {
  const TurnActivityView({
    super.key,
    required this.turn,
    required this.assistantName,
    this.footerMeta,
    required this.onApprovalDecision,
    this.onAcceptHostKey,
    this.toolExecution,
    this.approvalCardBuilder,
  });

  final AssistantTurnTimelineItem turn;
  final String assistantName;
  final String? footerMeta;
  final void Function(AgentMessage approval, bool approved) onApprovalDecision;
  final void Function(String node, String fingerprint)? onAcceptHostKey;

  /// Remplace la carte d'approbation par défaut (badge de catégorie + règle
  /// « toujours autoriser » du projet actif).
  final Widget Function(AgentMessage approval)? approvalCardBuilder;

  /// Structured `RunToolExecution` metadata per tool call (empty after a
  /// restart: the cards then fall back to what the message itself carries).
  final ToolExecutionResolver? toolExecution;

  @override
  State<TurnActivityView> createState() => _TurnActivityViewState();
}

class _TurnActivityViewState extends State<TurnActivityView> {
  /// Keys of the steps the user explicitly unfolded.
  final Set<String> _expandedKeys = <String>{};

  /// Steps of the turn, including the reasoning still streaming (which is not
  /// persisted yet and therefore never comes from the grouper).
  List<TurnStep> get _steps {
    final base = widget.turn.timelineSteps;
    final live = widget.turn.liveThinkingText?.trim();
    if (live == null || live.isEmpty) return base;
    final alreadyTracked = base.any(
      (s) => s is ThinkingTurnStep && s.text == live,
    );
    if (alreadyTracked) return base;
    return [
      ...base,
      ThinkingTurnStep(
        key: 'thinking:live',
        stepId: 'live',
        text: live,
        isLive: true,
      ),
    ];
  }

  String _formatDuration(int? ms) => formatStepDuration(ms);

  String _summaryLabel(BuildContext context, AssistantTurnTimelineItem t) {
    final hasThinking =
        t.thinkingEntries.isNotEmpty ||
        (t.liveThinkingText?.trim().isNotEmpty ?? false);
    final toolCount = t.toolActionCount;
    final parts = <String>[];

    if (t.isActive) {
      final status = t.liveStatus?.trim();
      parts.add(
        status != null && status.isNotEmpty
            ? status
            : context.tr('Réflexion en cours…', 'Thinking…'),
      );
      if (toolCount > 0) {
        parts.add(
          context.tr(
            '$toolCount outil${toolCount > 1 ? 's' : ''}',
            '$toolCount tool${toolCount > 1 ? 's' : ''}',
          ),
        );
      }
      return parts.join(' · ');
    }

    if (hasThinking) parts.add(context.tr('Réflexion', 'Thinking'));
    if (toolCount > 0) {
      parts.add(
        context.tr(
          'Outils exécutés ($toolCount)',
          'Tools executed ($toolCount)',
        ),
      );
    }
    if (parts.isEmpty && t.intermediateMessages.isNotEmpty) {
      parts.add(
        context.tr(
          'Étapes intermédiaires (${t.intermediateMessages.length})',
          'Intermediate steps (${t.intermediateMessages.length})',
        ),
      );
    }
    if (parts.isEmpty && t.decidedApprovals.isNotEmpty) {
      parts.add(
        context.tr(
          'Approbations (${t.decidedApprovals.length})',
          'Approvals (${t.decidedApprovals.length})',
        ),
      );
    }
    final dur = _formatDuration(t.durationMs);
    if (dur.isNotEmpty) parts.add(dur);
    if (parts.isEmpty) parts.add(context.tr('Activité', 'Activity'));
    return parts.join(' · ');
  }

  void _toggleStep(TurnStep step) {
    setState(() {
      if (!_expandedKeys.remove(step.key)) _expandedKeys.add(step.key);
    });
  }

  void _expandAll(List<TurnStep> steps) {
    setState(() {
      _expandedKeys
        ..clear()
        ..addAll(steps.map((s) => s.key));
    });
  }

  void _collapseAll() {
    setState(_expandedKeys.clear);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final turn = widget.turn;
    final steps = _steps;
    final allExpanded =
        steps.isNotEmpty && steps.every((s) => _expandedKeys.contains(s.key));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (turn.hasActivityDrawer) ...[
          NoklyrSurfaceCard(
            elevated: turn.isActive,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            borderColor: turn.isActive
                ? sem.accent.withValues(alpha: 0.4)
                : cs.outline,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () =>
                  allExpanded ? _collapseAll() : _expandAll(steps),
              child: Row(
                children: [
                  if (turn.isActive) ...[
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: sem.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ] else ...[
                    Icon(
                      turn.toolActionCount > 0
                          ? Icons.build_circle_outlined
                          : Icons.psychology_outlined,
                      size: 14,
                      color: sem.accent,
                    ),
                    const SizedBox(width: 7),
                  ],
                  Expanded(
                    child: Text(
                      _summaryLabel(context, turn),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(context, fontSize: 11)
                          .copyWith(
                            color: turn.isActive
                                ? cs.onSurface
                                : cs.onSurfaceVariant,
                            fontWeight: turn.isActive
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                    ),
                  ),
                  if (steps.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () => allExpanded
                          ? _collapseAll()
                          : _expandAll(steps),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Text(
                          allExpanded
                              ? context.tr('Tout replier', 'Collapse all')
                              : context.tr('Tout déplier', 'Expand all'),
                          style: NoklyrTheme.monoStyle(
                            context,
                            fontSize: 10,
                          ).copyWith(color: sem.accent),
                        ),
                      ),
                    ),
                  ],
                  Icon(
                    allExpanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ],

        // Chronological, independently collapsible step cards.
        for (final step in steps) ...[
          const SizedBox(height: 6),
          TimelineStepCard(
            key: ValueKey('step_${step.key}'),
            step: step,
            expanded: _expandedKeys.contains(step.key),
            onToggle: () => _toggleStep(step),
            resolveExecution: widget.toolExecution,
          ),
        ],

        // Pending approvals are always prominent and interactive.
        for (final app in turn.pendingApprovals) ...[
          const SizedBox(height: 10),
          widget.approvalCardBuilder?.call(app) ??
              EditorialApprovalInspector(
                key: ValueKey(app.id),
                message: app,
                onDecide: (ok) => widget.onApprovalDecision(app, ok),
              ),
        ],

        // Final output is the main, immediately readable element.
        if (turn.finalAssistantMessage != null) ...[
          const SizedBox(height: 10),
          EditorialAssistantTurn(
            message: turn.finalAssistantMessage!,
            assistantName: widget.assistantName,
            footerMeta: widget.footerMeta,
          ),
        ],
      ],
    );
  }
}
