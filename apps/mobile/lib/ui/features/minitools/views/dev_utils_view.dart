import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';

enum _DevUtilTab { entities, codec, regex }

/// Local Dev & Smart Utilities:
/// - ML Kit Entity Extractor (dates, URLs, emails, phone numbers, IBANs)
/// - JSON Formatter / JWT Decoder / Base64 Encoder-Decoder
/// - Live Regex Tester
class DevUtilsView extends StatefulWidget {
  const DevUtilsView({
    super.key,
    required this.mlKit,
  });

  final MlKitToolsService mlKit;

  @override
  State<DevUtilsView> createState() => _DevUtilsViewState();
}

class _DevUtilsViewState extends State<DevUtilsView> {
  _DevUtilTab _tab = _DevUtilTab.entities;

  // Entities
  final _entityCtrl = TextEditingController();
  List<ExtractedEntity> _entities = const [];
  bool _extracting = false;

  // Codec
  final _codecInCtrl = TextEditingController();
  String _codecOut = '';

  // Regex
  final _regexPatCtrl = TextEditingController(text: r'\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Z|a-z]{2,}\b');
  final _regexTextCtrl = TextEditingController();

  String? _error;

  @override
  void dispose() {
    _entityCtrl.dispose();
    _codecInCtrl.dispose();
    _regexPatCtrl.dispose();
    _regexTextCtrl.dispose();
    super.dispose();
  }

  Future<void> _runEntityExtraction() async {
    final text = _entityCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _extracting = true;
      _error = null;
    });
    try {
      final res = await widget.mlKit.extractEntities(text);
      if (!mounted) return;
      setState(() {
        _entities = res;
        _extracting = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _extracting = false;
        });
      }
    }
  }

  void _prettyJson() {
    setState(() => _error = null);
    try {
      final decoded = jsonDecode(_codecInCtrl.text.trim());
      setState(() {
        _codecOut = const JsonEncoder.withIndent('  ').convert(decoded);
      });
    } catch (e) {
      setState(() => _error = context.tr('JSON invalide : $e', 'Invalid JSON: $e'));
    }
  }

  void _decodeJwt() {
    setState(() => _error = null);
    try {
      final parts = _codecInCtrl.text.trim().split('.');
      if (parts.length < 2) {
        throw FormatException(context.tr('Ce n’est pas un JWT', 'Not a JWT'));
      }
      String decodePart(String p) {
        final norm = base64Url.normalize(p);
        return utf8.decode(base64Url.decode(norm));
      }

      final header = jsonDecode(decodePart(parts[0]));
      final payload = jsonDecode(decodePart(parts[1]));
      setState(() {
        _codecOut = const JsonEncoder.withIndent('  ').convert({
          'header': header,
          'payload': payload,
        });
      });
    } catch (e) {
      setState(() => _error = context.tr('JWT invalide : $e', 'Invalid JWT: $e'));
    }
  }

  void _base64Encode() {
    setState(() {
      _error = null;
      _codecOut = base64Encode(utf8.encode(_codecInCtrl.text));
    });
  }

  void _base64Decode() {
    setState(() => _error = null);
    try {
      final norm = base64.normalize(_codecInCtrl.text.trim());
      setState(() => _codecOut = utf8.decode(base64Decode(norm)));
    } catch (e) {
      setState(
        () => _error = context.tr('Base64 invalide : $e', 'Invalid Base64: $e'),
      );
    }
  }

  void _copy(String s) {
    Clipboard.setData(ClipboardData(text: s));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l10n.actionCopied),
        duration: const Duration(milliseconds: 1000),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr('Utilitaires Dev & IA', 'Dev & Smart Utilities'),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
          children: [
            SegmentedButton<_DevUtilTab>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: _DevUtilTab.entities,
                  label: Text(context.tr('Entités', 'Entities'), maxLines: 1),
                ),
                const ButtonSegment(
                  value: _DevUtilTab.codec,
                  label: Text('JSON/JWT', maxLines: 1),
                ),
                const ButtonSegment(
                  value: _DevUtilTab.regex,
                  label: Text('Regex', maxLines: 1),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (v) => setState(() {
                _tab = v.first;
                _error = null;
              }),
            ),
            const SizedBox(height: 14),
            if (_error != null) ...[
              NoklyrErrorBanner(
                message: _error!,
                onDismiss: () => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
            ],
            if (_tab == _DevUtilTab.entities) ...[
              TextField(
                controller: _entityCtrl,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Collez du texte (e-mails, URL, dates, IBAN, téléphones)',
                    'Paste text (emails, URLs, dates, IBANs, phones)',
                  ),
                  hintText: context.tr(
                    'Réunion demain à 14:30 — voir https://noklyr.dev',
                    'Meeting tomorrow at 14:30 — see https://noklyr.dev',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _extracting ? null : _runEntityExtraction,
                child: Text(
                  _extracting
                      ? context.tr(
                          'Extraction locale…',
                          'Extracting locally...',
                        )
                      : context.tr(
                          'Extraire les entités (ML Kit)',
                          'Extract Entities (ML Kit)',
                        ),
                ),
              ),
              const SizedBox(height: 14),
              for (final e in _entities)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: cs.outline),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: cs.outline),
                        ),
                        child: Text(
                          e.type.toUpperCase(),
                          style: NoklyrTheme.monoStyle(context, fontSize: 10)
                              .copyWith(
                                color: NoklyrTheme.semantic(context).success,
                              ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          e.text,
                          style: NoklyrTheme.monoStyle(context, fontSize: 12)
                              .copyWith(color: cs.onSurface),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy_outlined, size: 16),
                        onPressed: () => _copy(e.text),
                      ),
                    ],
                  ),
                ),
            ] else if (_tab == _DevUtilTab.codec) ...[
              TextField(
                controller: _codecInCtrl,
                maxLines: 5,
                style: NoklyrTheme.monoStyle(context, fontSize: 11.5)
                    .copyWith(color: cs.onSurface),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Entrée (JSON, JWT ou Base64)',
                    'Input (JSON, JWT, or Base64)',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _prettyJson,
                    child: Text(context.tr('Formater JSON', 'JSON Pretty')),
                  ),
                  OutlinedButton(
                    onPressed: _decodeJwt,
                    child: Text(context.tr('Décoder JWT', 'Decode JWT')),
                  ),
                  OutlinedButton(
                    onPressed: _base64Encode,
                    child: Text(context.tr('Encoder B64', 'B64 Encode')),
                  ),
                  OutlinedButton(
                    onPressed: _base64Decode,
                    child: Text(context.tr('Décoder B64', 'B64 Decode')),
                  ),
                ],
              ),
              if (_codecOut.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: cs.outline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            context.tr('SORTIE', 'OUTPUT'),
                            style: NoklyrTheme.monoStyle(context, fontSize: 10),
                          ),
                          const Spacer(),
                          InkWell(
                            onTap: () => _copy(_codecOut),
                            child: Icon(
                              Icons.copy_outlined,
                              size: 15,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        _codecOut,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11.5)
                            .copyWith(color: cs.onSurface, height: 1.45),
                      ),
                    ],
                  ),
                ),
              ],
            ] else ...[
              TextField(
                controller: _regexPatCtrl,
                onChanged: (_) => setState(() {}),
                style: NoklyrTheme.monoStyle(context, fontSize: 12)
                    .copyWith(color: cs.onSurface),
                decoration: InputDecoration(
                  labelText: context.tr('Motif Regex', 'Regex Pattern'),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _regexTextCtrl,
                maxLines: 5,
                onChanged: (_) => setState(() {}),
                style: NoklyrTheme.monoStyle(context, fontSize: 12)
                    .copyWith(color: cs.onSurface),
                decoration: InputDecoration(
                  labelText: context.tr('Texte de test', 'Test String'),
                ),
              ),
              const SizedBox(height: 12),
              _buildRegexMatches(context),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRegexMatches(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_regexPatCtrl.text.isEmpty || _regexTextCtrl.text.isEmpty) {
      return Text(
        context.tr(
          'Saisissez un motif et un texte pour inspecter les correspondances.',
          'Enter a pattern and test string to inspect matches.',
        ),
        style: NoklyrTheme.monoStyle(context, fontSize: 11),
      );
    }
    try {
      final re = RegExp(_regexPatCtrl.text);
      final matches = re.allMatches(_regexTextCtrl.text).toList();
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: cs.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr(
                '${matches.length} CORRESPONDANCE(S)',
                '${matches.length} MATCH(ES)',
              ),
              style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(
                color: matches.isEmpty
                    ? cs.onSurfaceVariant
                    : NoklyrTheme.semantic(context).success,
                fontWeight: FontWeight.w600,
              ),
            ),
            for (var i = 0; i < matches.length; i++) ...[
              const SizedBox(height: 6),
              SelectableText(
                '[$i] ${matches[i].group(0)}',
                style: NoklyrTheme.monoStyle(context, fontSize: 11.5)
                    .copyWith(color: cs.onSurface),
              ),
            ],
          ],
        ),
      );
    } catch (e) {
      return NoklyrErrorBanner(
        message: context.tr('Regex invalide : $e', 'Invalid regex: $e'),
      );
    }
  }
}
