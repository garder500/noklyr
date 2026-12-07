import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/panel_source_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Brouillon validé renvoyé par [showPanelEditorSheet].
class PanelDraft {
  const PanelDraft({
    required this.title,
    this.subtitle,
    required this.kind,
    required this.payloadJson,
    this.dataSourceJson,
  });

  final String title;
  final String? subtitle;
  final DashboardPanelKind kind;
  final String payloadJson;
  final String? dataSourceJson;
}

/// Exemples valides, indexés par `kind.name` (indépendant des cas de l'enum).
const Map<String, String> _patrons = {
  'kpi': '{"value":"12 480 €","delta":"+8,3 %","note":"MRR"}',
  'lineChart':
      '{"unit":"€","points":[{"label":"Lun","value":120},'
      '{"label":"Mar","value":190}]}',
  'barChart':
      '{"unit":"€","points":[{"label":"Lun","value":120},'
      '{"label":"Mar","value":190}]}',
  'table': '{"columns":["Service","État"],"rows":[["API","ok"],["DB","ok"]]}',
  'statusList':
      '{"services":[{"name":"API","status":"ok","latency":"120 ms"}]}',
  'keyValue': '{"entries":[{"key":"Version","value":"2.3.0"}]}',
  'markdown': '{"markdown":"## Titre\\nTexte"}',
  'artifact': '{"artifact_name":"rapport.md","scope":"global","note":"Aperçu rapide"}',
};

String _patronPour(DashboardPanelKind kind) =>
    _patrons[kind.name] ?? _patrons['kpi']!;

/// Feuille de création ou d'édition d'un panneau Cockpit.
///
/// [initial] nul ⇒ création (type KPI, champs vides). Retourne null si
/// l'utilisateur annule.
Future<PanelDraft?> showPanelEditorSheet(
  BuildContext context, {
  DashboardPanel? initial,
}) {
  final source = PanelDataSource.parse(initial?.dataSourceJson);
  final titleCtrl = TextEditingController(text: initial?.title ?? '');
  final subtitleCtrl = TextEditingController(text: initial?.subtitle ?? '');
  final payloadCtrl = TextEditingController(text: initial?.payloadJson ?? '');
  final urlCtrl = TextEditingController(text: source?.url ?? '');
  final pathCtrl = TextEditingController(text: source?.path ?? '');
  final secondsCtrl = TextEditingController(
    text: '${source?.refreshSeconds ?? 60}',
  );
  var kind = initial?.kind ?? DashboardPanelKind.kpi;
  String? error;

  return showModalBottomSheet<PanelDraft>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final cs = Theme.of(ctx).colorScheme;

          void save() {
            final title = titleCtrl.text.trim();
            if (title.isEmpty) {
              setSheetState(
                () => error = ctx.tr('Titre requis', 'Title required'),
              );
              return;
            }
            Object? decoded;
            try {
              decoded = jsonDecode(payloadCtrl.text);
            } catch (e) {
              setSheetState(
                () => error = ctx.tr('JSON invalide : $e', 'Invalid JSON: $e'),
              );
              return;
            }
            if (decoded is! Map) {
              setSheetState(
                () => error = ctx.tr(
                  'JSON invalide : un objet JSON est attendu',
                  'Invalid JSON: expected a JSON object',
                ),
              );
              return;
            }
            final url = urlCtrl.text.trim();
            String? dataSourceJson;
            if (url.isNotEmpty) {
              if (!url.startsWith('http://') && !url.startsWith('https://')) {
                setSheetState(
                  () => error = ctx.tr(
                    'URL invalide (http ou https)',
                    'Invalid URL (http or https)',
                  ),
                );
                return;
              }
              dataSourceJson = PanelDataSource.encode(
                url: url,
                path: pathCtrl.text,
                refreshSeconds: int.tryParse(secondsCtrl.text.trim()) ?? 60,
                headers: source?.headers ?? const {},
              );
            }
            final subtitle = subtitleCtrl.text.trim();
            Navigator.of(ctx).pop(
              PanelDraft(
                title: title,
                subtitle: subtitle.isEmpty ? null : subtitle,
                kind: kind,
                payloadJson: jsonEncode(decoded),
                dataSourceJson: dataSourceJson,
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              18,
              18,
              18 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    initial == null
                        ? ctx.tr('Nouveau panneau', 'New panel')
                        : ctx.tr('Modifier le panneau', 'Edit panel'),
                    style: Theme.of(ctx).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: titleCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: ctx.tr('Titre', 'Title'),
                      hintText: ctx.tr('Revenu mensuel', 'Monthly revenue'),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: subtitleCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: ctx.tr('Sous-titre', 'Subtitle'),
                      hintText: ctx.tr('Optionnel', 'Optional'),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<DashboardPanelKind>(
                    initialValue: kind,
                    isDense: true,
                    decoration: InputDecoration(
                      labelText: ctx.tr('Type de panneau', 'Panel type'),
                      isDense: true,
                    ),
                    items: [
                      for (final option in DashboardPanelKind.values)
                        DropdownMenuItem(
                          value: option,
                          child: Text(option.label),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setSheetState(() {
                        kind = value;
                        error = null;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          ctx.tr('Contenu JSON', 'JSON payload'),
                          style: NoklyrTheme.monoStyle(ctx, fontSize: 11)
                              .copyWith(
                                color: cs.onSurfaceVariant,
                                letterSpacing: 0.4,
                              ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setSheetState(() {
                          payloadCtrl.text = _patronPour(kind);
                          error = null;
                        }),
                        child: Text(ctx.tr('Patron', 'Template')),
                      ),
                    ],
                  ),
                  TextField(
                    controller: payloadCtrl,
                    keyboardType: TextInputType.multiline,
                    minLines: 5,
                    maxLines: 5,
                    autocorrect: false,
                    style: NoklyrTheme.monoStyle(
                      ctx,
                      fontSize: 12,
                    ).copyWith(color: cs.onSurface),
                    decoration: InputDecoration(
                      hintText: _patronPour(kind),
                      hintMaxLines: 2,
                      isDense: true,
                      border: const OutlineInputBorder(),
                      filled: true,
                      fillColor: cs.surfaceContainerHighest,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    ctx.tr(
                      'Source en direct (optionnel)',
                      'Live data source (optional)',
                    ),
                    style: Theme.of(ctx).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ctx.tr(
                      'Une URL remplace le contenu figé par sa réponse JSON.',
                      'A URL replaces the static payload with its live JSON response.',
                    ),
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 10.5),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: urlCtrl,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'URL',
                      hintText: ctx.tr(
                        'https://api.exemple.com/metrics',
                        'https://api.example.com/metrics',
                      ),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: pathCtrl,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: ctx.tr('Chemin (optionnel)', 'JSON path (optional)'),
                      hintText: 'data.metrics',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: secondsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: ctx.tr(
                        'Rafraîchir toutes les (secondes)',
                        'Refresh every (seconds)',
                      ),
                      hintText: '60',
                      isDense: true,
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        error!,
                        style: TextStyle(fontSize: 12, color: cs.error),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (initial != null)
                        TextButton(
                          onPressed: () => setSheetState(() {
                            urlCtrl.clear();
                            pathCtrl.clear();
                            error = null;
                          }),
                          child: Text(
                            ctx.tr('Retirer la source', 'Remove source'),
                          ),
                        ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text(ctx.l10n.actionCancel),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: save,
                        child: Text(ctx.l10n.actionSave),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
