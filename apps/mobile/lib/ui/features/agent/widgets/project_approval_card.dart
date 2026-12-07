import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/l10n_labels.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';

/// Carte d'approbation consciente du projet : badge de catégorie
/// (Lecture / Écriture / Exécution) et action « Toujours autoriser … » qui
/// enregistre une règle `catégorie → auto` sur le projet actif.
///
/// Le libellé reste toujours explicite, y compris pour `Exécution` : aucune
/// case à cocher silencieuse.
class ProjectApprovalCard extends StatefulWidget {
  const ProjectApprovalCard({
    super.key,
    required this.message,
    required this.category,
    required this.onDecide,
    required this.onAlwaysAllow,
    this.projectName,
  });

  final AgentMessage message;
  final ToolAccessCategory category;
  final void Function(bool approved) onDecide;
  final Future<void> Function() onAlwaysAllow;

  /// Projet actif, ou null : la règle devient globale.
  final String? projectName;

  @override
  State<ProjectApprovalCard> createState() => _ProjectApprovalCardState();
}

class _ProjectApprovalCardState extends State<ProjectApprovalCard> {
  bool _saving = false;

  Future<void> _alwaysAllow() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onAlwaysAllow();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final message = widget.message;
    final title = humanizeToolName(message.toolName);
    final summary = summarizeToolArgs(message.toolInput, message.toolTarget);
    final (badgeColor, badgeBackground) = switch (widget.category) {
      ToolAccessCategory.read => (
        cs.onSurfaceVariant,
        cs.surfaceContainerHighest,
      ),
      ToolAccessCategory.write => (sem.warning, sem.warningBg),
      ToolAccessCategory.exec => (sem.danger, sem.dangerBg),
    };
    final catLabel = widget.category.localizedLabel(context);
    final catDesc = widget.category.localizedDescription(context);
    final allowLabel = widget.projectName == null
        ? context.tr(
            'Toujours autoriser $catLabel (global)',
            'Always allow $catLabel (global)',
          )
        : context.tr(
            'Toujours autoriser $catLabel sur ce projet',
            'Always allow $catLabel on this project',
          );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: switch (widget.category) {
            ToolAccessCategory.read => cs.outline,
            ToolAccessCategory.write => sem.warning.withValues(alpha: 0.5),
            ToolAccessCategory.exec => sem.danger.withValues(alpha: 0.6),
          },
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(7),
              ),
              border: Border(bottom: BorderSide(color: cs.outline)),
            ),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBackground,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    catLabel,
                    style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(
                      color: badgeColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Spacer(),
                Text(
                  context.tr('CONFIRM', 'CONFIRM'),
                  style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(
                    color: sem.warning,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.isEmpty ? catDesc : '$summary · $catDesc',
                  style: NoklyrTheme.monoStyle(
                    context,
                    fontSize: 11,
                  ).copyWith(color: cs.onSurfaceVariant),
                ),
                if (message.toolInput != null &&
                    message.toolInput!.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 130),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        formatPayload(message.toolInput!),
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => widget.onDecide(false),
                        child: Text(context.l10n.actionDeny),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving ? null : () => widget.onDecide(true),
                        child: Text(context.l10n.actionAllow),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _saving ? null : _alwaysAllow,
                    icon: _saving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.lock_open, size: 15),
                    label: Text(allowLabel, textAlign: TextAlign.center),
                  ),
                ),
                if (widget.projectName != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      context.tr(
                        'Portée : projet ${widget.projectName}',
                        'Scope: project ${widget.projectName}',
                      ),
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 10,
                      ).copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
