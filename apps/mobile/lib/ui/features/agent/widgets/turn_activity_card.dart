import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';
import 'package:noklyr/ui/features/agent/widgets/turn_timeline_grouper.dart';

/// Renders one complete assistant turn:
/// 1. Live activity & streaming `thinking` while working, auto-condensed into a
///    compact collapsible summary bar once completed.
/// 2. Pending interactive tool approval cards (always visible when awaiting user).
/// 3. The prominent final assistant answer (`EditorialAssistantTurn`).
class TurnActivityView extends StatefulWidget {
  const TurnActivityView({
    super.key,
    required this.turn,
    required this.assistantName,
    this.footerMeta,
    required this.onApprovalDecision,
    this.onAcceptHostKey,
  });

  final AssistantTurnTimelineItem turn;
  final String assistantName;
  final String? footerMeta;
  final void Function(AgentMessage approval, bool approved) onApprovalDecision;
  final void Function(String node, String fingerprint)? onAcceptHostKey;

  @override
  State<TurnActivityView> createState() => _TurnActivityViewState();
}

class _TurnActivityViewState extends State<TurnActivityView> {
  bool _expanded = false;
  bool _expandLiveThinking = false;
  final _thinkingScrollCtrl = ScrollController();

  @override
  void dispose() {
    _thinkingScrollCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant TurnActivityView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.turn.liveThinkingText != oldWidget.turn.liveThinkingText &&
        _thinkingScrollCtrl.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_thinkingScrollCtrl.hasClients) {
          _thinkingScrollCtrl.jumpTo(
            _thinkingScrollCtrl.position.maxScrollExtent,
          );
        }
      });
    }
  }

  String _formatDuration(int? ms) {
    if (ms == null || ms <= 0) return '';
    if (ms < 1000) return '${ms}ms';
    if (ms < 60000) return '${(ms / 1000).toStringAsFixed(1)}s';
    final min = ms ~/ 60000;
    final sec = ((ms % 60000) / 1000).round();
    return '${min}m${sec}s';
  }

  String _summaryLabel() {
    final t = widget.turn;
    final hasThinking =
        t.thinkingEntries.isNotEmpty ||
        (t.liveThinkingText?.trim().isNotEmpty ?? false);
    final toolCount = t.toolActionCount;
    final parts = <String>[];

    if (t.isActive) {
      final status = t.liveStatus?.trim();
      parts.add(
        status != null && status.isNotEmpty ? status : 'Réflexion en cours…',
      );
      if (toolCount > 0) {
        parts.add('$toolCount outil${toolCount > 1 ? 's' : ''}');
      }
      return parts.join(' · ');
    }

    if (hasThinking) parts.add('Réflexion');
    if (toolCount > 0) {
      parts.add('Outils exécutés ($toolCount)');
    }
    if (parts.isEmpty && t.intermediateMessages.isNotEmpty) {
      parts.add(
        'Étapes intermédiaires (${t.intermediateMessages.length})',
      );
    }
    if (parts.isEmpty && t.decidedApprovals.isNotEmpty) {
      parts.add('Approbations (${t.decidedApprovals.length})');
    }
    final dur = _formatDuration(t.durationMs);
    if (dur.isNotEmpty) parts.add(dur);
    if (parts.isEmpty) parts.add('Activité');
    return parts.join(' · ');
  }

  Widget _buildToolWidget(AgentMessage msg) {
    if (msg.toolName == CodeModeCatalog.executeToolName) {
      return CodeExecutionCard(key: ValueKey(msg.id), message: msg);
    }
    if (msg.toolName == CodeModeCatalog.searchToolName) {
      return SearchToolsPill(key: ValueKey(msg.id), message: msg);
    }
    return CollapsibleToolInspector(
      key: ValueKey(msg.id),
      message: msg,
      onAcceptHostKey: widget.onAcceptHostKey,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final turn = widget.turn;
    final hasLiveThinking =
        turn.isActive &&
        turn.liveThinkingText != null &&
        turn.liveThinkingText!.trim().isNotEmpty;
    final runningTools = [
      for (final r in turn.toolRows)
        if (r.toolOutput == null) r,
    ];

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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _expanded = !_expanded),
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
                          _summaryLabel(),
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
                      const SizedBox(width: 6),
                      if (!turn.isActive && !_expanded)
                        Text(
                          'voir les détails',
                          style: NoklyrTheme.monoStyle(
                            context,
                            fontSize: 10,
                          ).copyWith(color: sem.accent),
                        ),
                      const SizedBox(width: 2),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),

                // Live streaming thinking preview while the model works.
                if (hasLiveThinking && !_expanded) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    constraints: BoxConstraints(
                      maxHeight: _expandLiveThinking ? 260 : 96,
                    ),
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: sem.codeBackground,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: sem.borderSubtle),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'THINKING',
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 9.5,
                              ).copyWith(
                                color: sem.accent,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.7,
                              ),
                            ),
                            const Spacer(),
                            InkWell(
                              onTap: () => setState(
                                () => _expandLiveThinking = !_expandLiveThinking,
                              ),
                              child: Text(
                                _expandLiveThinking ? 'réduire' : 'agrandir',
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 9.5,
                                ).copyWith(color: cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Flexible(
                          child: SingleChildScrollView(
                            controller: _thinkingScrollCtrl,
                            child: Text(
                              turn.liveThinkingText!.trim(),
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 11,
                              ).copyWith(
                                color: cs.onSurfaceVariant,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Live executing tools shown compactly even when collapsed.
                if (turn.isActive && !_expanded && runningTools.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final r in runningTools) _buildToolWidget(r),
                ],

                // Expanded full breakdown (thinking traces, intermediate notes,
                // decided approvals, and every executed tool).
                if (_expanded) ...[
                  const SizedBox(height: 10),
                  Divider(color: cs.outline),
                  const SizedBox(height: 8),
                  if (turn.thinkingEntries.isNotEmpty || hasLiveThinking) ...[
                    for (var i = 0; i < turn.thinkingEntries.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _ThinkingBlock(
                        label: turn.thinkingEntries.length > 1
                            ? 'THINKING · ÉTAPE ${i + 1}'
                            : 'THINKING',
                        text: turn.thinkingEntries[i].text,
                      ),
                    ],
                    if (hasLiveThinking) ...[
                      if (turn.thinkingEntries.isNotEmpty)
                        const SizedBox(height: 8),
                      _ThinkingBlock(
                        label: 'THINKING (LIVE)',
                        text: turn.liveThinkingText!.trim(),
                      ),
                    ],
                    if (turn.intermediateMessages.isNotEmpty ||
                        turn.toolRows.isNotEmpty)
                      const SizedBox(height: 10),
                  ],
                  if (turn.intermediateMessages.isNotEmpty) ...[
                    for (final inter in turn.intermediateMessages) ...[
                      Text(
                        inter.content,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ],
                  if (turn.toolRows.isNotEmpty) ...[
                    for (var i = 0; i < turn.toolRows.length; i++) ...[
                      if (i > 0) const SizedBox(height: 6),
                      _buildToolWidget(turn.toolRows[i]),
                    ],
                  ],
                  if (turn.decidedApprovals.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (final app in turn.decidedApprovals) ...[
                      EditorialApprovalInspector(
                        key: ValueKey(app.id),
                        message: app,
                        onDecide: (ok) => widget.onApprovalDecision(app, ok),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ],
                ],
              ],
            ),
          ),
          if (turn.pendingApprovals.isNotEmpty ||
              turn.finalAssistantMessage != null)
            const SizedBox(height: 10),
        ],

        // Pending approvals are always prominent and interactive.
        for (final app in turn.pendingApprovals) ...[
          EditorialApprovalInspector(
            key: ValueKey(app.id),
            message: app,
            onDecide: (ok) => widget.onApprovalDecision(app, ok),
          ),
          const SizedBox(height: 10),
        ],

        // Final output is the main, immediately readable element.
        if (turn.finalAssistantMessage != null)
          EditorialAssistantTurn(
            message: turn.finalAssistantMessage!,
            assistantName: widget.assistantName,
            footerMeta: widget.footerMeta,
          ),
      ],
    );
  }
}

class _ThinkingBlock extends StatelessWidget {
  const _ThinkingBlock({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: sem.codeBackground,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: sem.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: NoklyrTheme.monoStyle(context, fontSize: 9.5).copyWith(
              color: sem.accent,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 5),
          SelectableText(
            text,
            style: NoklyrTheme.monoStyle(context, fontSize: 11).copyWith(
              color: cs.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
