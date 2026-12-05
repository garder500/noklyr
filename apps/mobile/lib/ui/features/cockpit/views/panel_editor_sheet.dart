import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/panel_source_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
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
              setSheetState(() => error = 'Titre requis');
              return;
            }
            Object? decoded;
            try {
              decoded = jsonDecode(payloadCtrl.text);
            } catch (e) {
              setSheetState(() => error = 'JSON invalide : $e');
              return;
            }
            if (decoded is! Map) {
              setSheetState(
                () => error = 'JSON invalide : un objet JSON est attendu',
              );
              return;
            }
            final url = urlCtrl.text.trim();
            String? dataSourceJson;
            if (url.isNotEmpty) {
              if (!url.startsWith('http://') && !url.startsWith('https://')) {
                setSheetState(() => error = 'URL invalide (http ou https)');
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
                    initial == null ? 'Nouveau panneau' : 'Modifier le panneau',
                    style: Theme.of(ctx).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: titleCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Titre',
                      hintText: 'Revenu mensuel',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: subtitleCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Sous-titre',
                      hintText: 'Optionnel',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<DashboardPanelKind>(
                    initialValue: kind,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Type de panneau',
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
                          'Contenu JSON',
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
                        child: const Text('Patron'),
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
                    'Source en direct (optionnel)',
                    style: Theme.of(ctx).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Une URL remplace le contenu figé par sa réponse JSON.',
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 10.5),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: urlCtrl,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'URL',
                      hintText: 'https://api.exemple.com/metrics',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: pathCtrl,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Chemin (optionnel)',
                      hintText: 'data.metrics',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: secondsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Rafraîchir toutes les (secondes)',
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
                          child: const Text('Retirer la source'),
                        ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Annuler'),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: save,
                        child: const Text('Enregistrer'),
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
