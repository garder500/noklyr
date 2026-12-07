import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Plan Mode question the agent persisted through `ask_user`.
///
/// Renders a QCM (single choice), a multi-select or a free-text field, plus an
/// optional "autre" field when the agent allowed it. The answer is submitted
/// once and stored in `plan_questions_table` by the ViewModel.
class PlanQuestionCard extends StatefulWidget {
  const PlanQuestionCard({
    super.key,
    required this.question,
    required this.onSubmit,
    this.enabled = true,
  });

  final PlanQuestion question;
  final bool enabled;
  final void Function(List<String> options, String? text) onSubmit;

  @override
  State<PlanQuestionCard> createState() => _PlanQuestionCardState();
}

class _PlanQuestionCardState extends State<PlanQuestionCard> {
  final _textCtrl = TextEditingController();
  final Set<String> _selected = {};

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  bool get _isMulti => widget.question.kind == PlanQuestionKind.multiChoice;
  bool get _isChoice => widget.question.kind != PlanQuestionKind.freeText;

  bool get _canSubmit {
    if (!widget.enabled) return false;
    return _selected.isNotEmpty || _textCtrl.text.trim().isNotEmpty;
  }

  void _toggle(String option) {
    if (!_isMulti) {
      setState(() {
        _selected
          ..clear()
          ..add(option);
      });
      return;
    }
    setState(() {
      if (!_selected.remove(option)) _selected.add(option);
    });
  }

  void _submit() {
    if (!_canSubmit) return;
    final text = _textCtrl.text.trim();
    widget.onSubmit(
      _selected.toList(growable: false),
      text.isEmpty ? null : text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final question = widget.question;
    final showOther = question.kind == PlanQuestionKind.freeText ||
        question.allowOther;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: NoklyrSurfaceCard(
        elevated: true,
        borderColor: sem.accent.withValues(alpha: 0.45),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.help_outline, size: 15, color: sem.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    context.tr(
                      'L’agent attend ta réponse',
                      'Agent is waiting for your answer',
                    ),
                    style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                        .copyWith(
                          color: sem.accent,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(question.prompt, style: Theme.of(context).textTheme.bodyMedium),
            if (_isChoice) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final option in question.options)
                    _OptionChip(
                      label: option,
                      selected: _selected.contains(option),
                      onTap: widget.enabled ? () => _toggle(option) : null,
                    ),
                ],
              ),
            ],
            if (showOther) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _textCtrl,
                enabled: widget.enabled,
                minLines: 1,
                maxLines: 4,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: _isChoice
                      ? context.tr(
                          'Autre réponse (facultatif)',
                          'Other answer (optional)',
                        )
                      : context.tr('Ta réponse…', 'Your answer…'),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                if (_isMulti)
                  Text(
                    context.tr(
                      '${_selected.length} sélectionnée${_selected.length > 1 ? 's' : ''}',
                      '${_selected.length} selected',
                    ),
                    style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: _canSubmit ? _submit : null,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(context.tr('Répondre', 'Submit')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? sem.accent.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? sem.accent : cs.outline,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check, size: 13, color: sem.accent),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                color: selected ? sem.accent : cs.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Approuver & Exécuter" bar shown once a plan file was written.
class PlanApproveBar extends StatelessWidget {
  const PlanApproveBar({
    super.key,
    required this.path,
    required this.onApprove,
    this.busy = false,
  });

  final String path;
  final VoidCallback onApprove;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: NoklyrSurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        borderColor: sem.accent.withValues(alpha: 0.45),
        child: Row(
          children: [
            Icon(Icons.description_outlined, size: 15, color: sem.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('Plan prêt', 'Plan ready'),
                    style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                        .copyWith(
                          color: sem.accent,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                        ),
                  ),
                  Text(
                    path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: busy ? null : onApprove,
              icon: const Icon(Icons.play_arrow, size: 16),
              label: Text(
                context.tr('Approuver & Exécuter', 'Approve & Execute'),
              ),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
