import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/workspace/code_formatter.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/editor/code_editor_view.dart';

/// Éditeur de code partagé du VFS.
///
/// Le bouton « Lint / Formater » est **manuel** : il ne touche qu'à l'affichage
/// (aucune écriture, aucun formatage pendant la frappe). « Enregistrer » passe
/// par [normalizeForSave] puis [onSave] — le seul chemin d'écriture.
class NoklyrCodeEditor extends StatefulWidget {
  const NoklyrCodeEditor({
    super.key,
    required this.path,
    required this.initialText,
    required this.onSave,
    this.readOnly = false,
    this.controller,
    this.onChanged,
    this.maxLines,
  });

  final String path;
  final String initialText;
  final Future<void> Function(String normalizedText) onSave;
  final bool readOnly;

  /// Contrôleur externe optionnel (l'éditeur ne le libère pas).
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;

  /// Hauteur maximale quand le parent n'impose pas de hauteur (listes).
  final int? maxLines;

  @override
  State<NoklyrCodeEditor> createState() => _NoklyrCodeEditorState();
}

class _NoklyrCodeEditorState extends State<NoklyrCodeEditor> {
  final FocusNode _focusNode = FocusNode();
  late final bool _ownsController = widget.controller == null;
  late final TextEditingController _controller = widget.controller ??
      TextEditingController(text: widget.initialText);
  late CodeLanguage _language;
  late LintReport _report;
  late String _saved = widget.initialText;
  bool _saving = false;
  bool _normalized = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _language = detectLanguage(widget.path, widget.initialText);
    _report = lint(path: widget.path, content: widget.initialText);
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    if (_ownsController) _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  String get _fileName => widget.path.split('/').last;

  bool get _dirty => _controller.text != _saved;

  void _applyText(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: const TextSelection.collapsed(offset: 0),
    );
  }

  void _lintAndFormat() {
    final current = _controller.text;
    final report = lint(path: widget.path, content: current);
    final formatted = report.hasErrors
        ? current
        : format(path: widget.path, content: current);
    setState(() {
      // Diagnostiques recalculés sur le texte formaté : le compteur doit
      // refléter ce que l'utilisateur a maintenant sous les yeux.
      _report = formatted == current
          ? report
          : lint(path: widget.path, content: formatted);
      _normalized = false;
      _language = detectLanguage(widget.path, formatted);
      if (formatted != current) {
        _applyText(formatted);
        widget.onChanged?.call(formatted);
      }
    });
  }

  Future<void> _openFullscreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CodeEditorView(
          path: widget.path,
          initialText: _controller.text,
          readOnly: widget.readOnly,
          onSave: (text) async {
            await widget.onSave(text);
            if (!mounted) return;
            setState(() {
              _saved = text;
              _normalized = true;
              _error = null;
              _report = lint(path: widget.path, content: text);
              _language = detectLanguage(widget.path, text);
            });
            _applyText(text);
            widget.onChanged?.call(text);
          },
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (widget.readOnly || _saving) return;
    final normalized =
        normalizeForSave(path: widget.path, content: _controller.text);
    setState(() {
      _saving = true;
      _normalized = false;
      _error = null;
      if (normalized != _controller.text) {
        _applyText(normalized);
        widget.onChanged?.call(normalized);
      }
    });
    try {
      await widget.onSave(normalized);
      if (!mounted) return;
      setState(() {
        _saved = normalized;
        _normalized = true;
        _report = lint(path: widget.path, content: normalized);
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = context.tr(
        'Échec de l’enregistrement : $error',
        'Save failed: $error',
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openDiagnostics() async {
    final report = lint(path: widget.path, content: _controller.text);
    setState(() => _report = report);
    await showNoklyrSheet<void>(
      context: context,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Diagnostics',
                  style: Theme.of(sheetContext).textTheme.titleSmall,
                ),
              ),
              NoklyrStatusPill(
                label: _diagnosticsLabel(sheetContext, report),
                tone: report.hasErrors
                    ? NoklyrTone.danger
                    : report.findings.isEmpty
                        ? NoklyrTone.success
                        : NoklyrTone.warning,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (report.findings.isEmpty)
            Text(
              sheetContext.tr(
                'Aucun diagnostic : le fichier est propre.',
                'No diagnostics: file is clean.',
              ),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: report.findings.length,
                itemBuilder: (_, index) {
                  final finding = report.findings[index];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      finding.isError
                          ? Icons.error_outline
                          : Icons.warning_amber_outlined,
                      size: 18,
                      color: finding.isError
                          ? NoklyrTheme.semantic(context).danger
                          : NoklyrTheme.semantic(context).warning,
                    ),
                    title: Text(
                      finding.message,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    subtitle: Text(
                      sheetContext.tr(
                        'ligne ${finding.line} · ${finding.code}',
                        'line ${finding.line} · ${finding.code}',
                      ),
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _jumpToLine(finding.line);
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  void _jumpToLine(int line) {
    final lines = _controller.text.split('\n');
    var offset = 0;
    for (var i = 0; i < line - 1 && i < lines.length; i++) {
      offset += lines[i].length + 1;
    }
    final maxOffset = _controller.text.length;
    _focusNode.requestFocus();
    _controller.selection = TextSelection.collapsed(
      offset: offset.clamp(0, maxOffset).toInt(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final bounded = constraints.maxHeight.isFinite;
        return Column(
          mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context, cs),
            if (_normalized)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: NoklyrStatusPill(
                    label: context.tr('Normalisé', 'Formatted'),
                    tone: NoklyrTone.success,
                    icon: Icons.check_circle_outline,
                  ),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: NoklyrStatusPill(
                  label: _error!,
                  tone: NoklyrTone.danger,
                ),
              ),
            const SizedBox(height: 8),
            if (bounded)
              Expanded(child: _buildField(context, expands: true))
            else
              _buildField(context, expands: false),
          ],
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, ColorScheme cs) {
    final sem = NoklyrTheme.semantic(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.description_outlined, size: 16, color: sem.accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoklyrTheme.monoStyle(context, fontSize: 12).copyWith(
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
            ),
            if (_dirty && !widget.readOnly)
              NoklyrStatusPill(
                label: context.l10n.statusModified,
                tone: NoklyrTone.warning,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            NoklyrStatusPill(label: _languageLabel(context, _language)),
            if (widget.readOnly)
              NoklyrStatusPill(
                label: context.tr('Lecture seule', 'Read-only'),
                tone: NoklyrTone.neutral,
                icon: Icons.lock_outline,
              ),
            NoklyrStatusPill(
              label: _diagnosticsLabel(context, _report),
              tone: _report.hasErrors
                  ? NoklyrTone.danger
                  : _report.findings.isEmpty
                      ? NoklyrTone.success
                      : NoklyrTone.warning,
              onTap: _openDiagnostics,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('code-editor-lint'),
              onPressed: _lintAndFormat,
              icon: const Icon(Icons.auto_fix_high_outlined, size: 16),
              label: Text(context.tr('Lint / Formater', 'Lint / Format')),
            ),
            Tooltip(
              message: context.tr(
                'Ouvrir l’éditeur plein écran',
                'Open fullscreen editor',
              ),
              child: OutlinedButton.icon(
                key: const ValueKey('editor-expand'),
                onPressed: _openFullscreen,
                icon: const Icon(Icons.open_in_full, size: 16),
                label: Text(context.tr('Plein écran', 'Fullscreen')),
              ),
            ),
            FilledButton.icon(
              key: const ValueKey('code-editor-save'),
              onPressed: widget.readOnly || _saving ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 16),
              label: Text(
                _saving ? context.l10n.actionSaving : context.l10n.actionSave,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildField(BuildContext context, {required bool expands}) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final field = TextField(
      key: const ValueKey('code-editor-field'),
      controller: _controller,
      focusNode: _focusNode,
      readOnly: widget.readOnly,
      expands: expands,
      minLines: expands ? null : 8,
      maxLines: expands ? null : (widget.maxLines ?? 20),
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      style: NoklyrTheme.monoStyle(context, fontSize: 12.5).copyWith(
        color: cs.onSurface,
        height: 1.35,
      ),
      decoration: InputDecoration(
        border: InputBorder.none,
        isDense: true,
        hintText: context.tr('Fichier vide…', 'Empty file…'),
        contentPadding: const EdgeInsets.all(12),
      ),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: sem.codeBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outline),
      ),
      child: field,
    );
  }
}

String _languageLabel(BuildContext context, CodeLanguage language) =>
    switch (language) {
      CodeLanguage.json => 'JSON',
      CodeLanguage.yaml => 'YAML',
      CodeLanguage.toml => 'TOML',
      CodeLanguage.markdown => 'Markdown',
      CodeLanguage.html => 'HTML',
      CodeLanguage.css => 'CSS',
      CodeLanguage.js => 'JavaScript',
      CodeLanguage.plain => context.tr('Texte', 'Plain text'),
    };

String _diagnosticsLabel(BuildContext context, LintReport report) {
  final count = report.findings.length;
  if (count == 0) {
    return context.tr('Aucun diagnostic', 'No diagnostics');
  }
  if (count == 1) {
    return context.tr('1 diagnostic', '1 diagnostic');
  }
  return context.tr('$count diagnostics', '$count diagnostics');
}