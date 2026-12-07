import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/workspace/code_formatter.dart';
import 'package:noklyr/data/workspace/code_syntax.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/editor/widgets/editor_accessories_bar.dart';

enum _LeaveAction { save, discard }

/// Éditeur de code plein écran du VFS.
///
/// Lint ne touche qu’au tampon (aucune écriture) ; [onSave] n’est appelé que
/// par `Enregistrer`, après [normalizeForSave], et jamais en lecture seule.
class CodeEditorView extends StatefulWidget {
  const CodeEditorView({
    super.key,
    required this.path,
    required this.initialText,
    required this.onSave,
    this.readOnly = false,
    this.onClose,
  });

  final String path;
  final String initialText;
  final Future<void> Function(String normalizedText) onSave;
  final bool readOnly;

  /// Fermeture personnalisée ; sinon `Navigator.pop`.
  final VoidCallback? onClose;

  @override
  State<CodeEditorView> createState() => _CodeEditorViewState();
}

class _CodeEditorViewState extends State<CodeEditorView> {
  CodeEditingController? _controller;
  final FocusNode _focusNode = FocusNode();
  final UndoHistoryController _undoController = UndoHistoryController();
  final TextEditingController _searchController = TextEditingController();
  final List<int> _matches = <int>[];
  late String _saved = widget.initialText;
  late String _lastText = widget.initialText;
  late CodeLanguage _language;
  late LintReport _report;
  bool _saving = false;
  bool _allowPop = false;
  bool _searchOpen = false;
  int _matchIndex = -1;
  String? _error;

  CodeEditingController get _text => _controller!;

  bool get _dirty => _text.text != _saved;

  String get _fileName => widget.path.split('/').last;

  @override
  void initState() {
    super.initState();
    _language = detectLanguage(widget.path, widget.initialText);
    _report = lint(path: widget.path, content: widget.initialText);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final palette = CodeSyntaxPalette.monochrome(Theme.of(context).colorScheme);
    final existing = _controller;
    if (existing == null) {
      _controller = CodeEditingController(
        path: widget.path,
        text: widget.initialText,
        palette: palette,
      )..addListener(_onChanged);
    } else {
      existing.palette = palette;
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onChanged);
    _controller?.dispose();
    _focusNode.dispose();
    _undoController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onChanged() {
    final content = _text.text;
    if (content == _lastText) return;
    _lastText = content;
    if (!mounted) return;
    setState(() {
      _report = lint(path: widget.path, content: content);
      _language = detectLanguage(widget.path, content);
    });
    if (_searchOpen) _refreshSearch(keepIndex: true);
  }

  // -------------------------------------------------------------------------
  // Actions
  // -------------------------------------------------------------------------

  void _lint() {
    if (widget.readOnly) return;
    final current = _text.text;
    final report = lint(path: widget.path, content: current);
    final formatted = report.hasErrors
        ? current
        : format(path: widget.path, content: current);
    if (formatted == current) {
      setState(() => _report = report);
      return;
    }
    _text.value = TextEditingValue(
      text: formatted,
      selection: const TextSelection.collapsed(offset: 0),
    );
    setState(() {
      _report = lint(path: widget.path, content: formatted);
      _language = detectLanguage(widget.path, formatted);
    });
  }

  Future<bool> _save() async {
    if (widget.readOnly || _saving) return false;
    final normalized = normalizeForSave(path: widget.path, content: _text.text);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(normalized);
      if (!mounted) return true;
      if (_text.text != normalized) {
        _text.value = TextEditingValue(
          text: normalized,
          selection: TextSelection.collapsed(offset: normalized.length),
        );
      }
      setState(() {
        _saved = normalized;
        _saving = false;
        _report = lint(path: widget.path, content: normalized);
      });
      return true;
    } on Object catch (error) {
      if (!mounted) return false;
      setState(() {
        _saving = false;
        _error = context.tr(
          'Échec de l’enregistrement : $error',
          'Failed to save: $error',
        );
      });
      return false;
    }
  }

  void _insertAtCursor(String fragment) {
    if (widget.readOnly) return;
    final value = _text.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    _text.value = TextEditingValue(
      text: value.text.replaceRange(start, end, fragment),
      selection: TextSelection.collapsed(offset: start + fragment.length),
    );
    _focusNode.requestFocus();
  }

  void _outdent() {
    if (widget.readOnly) return;
    final value = _text.value;
    final selection = value.selection;
    if (!selection.isValid) return;
    var offset = selection.start;
    var removed = 0;
    while (removed < 2 &&
        offset - removed - 1 >= 0 &&
        value.text[offset - removed - 1] == ' ') {
      removed++;
    }
    if (removed == 0) return;
    _text.value = TextEditingValue(
      text: value.text.replaceRange(offset - removed, offset, ''),
      selection: TextSelection.collapsed(offset: offset - removed),
    );
  }

  Future<void> _requestClose() async {
    if (!_dirty) {
      _leave();
      return;
    }
    final action = await _confirmLeave();
    if (!mounted || action == null) return;
    if (action == _LeaveAction.save) {
      final saved = await _save();
      if (!saved || !mounted) return;
    }
    _leave();
  }

  void _leave() {
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose();
      return;
    }
    if (!mounted) return;
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<_LeaveAction?> _confirmLeave() {
    return showDialog<_LeaveAction>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Modifications non enregistrées', 'Unsaved changes'),
        ),
        content: Text(
          dialogContext.tr(
            'Enregistrez vos modifications avant de quitter, ou abandonnez-les.',
            'Save your changes before leaving, or discard them.',
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('editor-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.l10n.actionCancel),
          ),
          TextButton(
            key: const ValueKey('editor-discard'),
            onPressed: () =>
                Navigator.of(dialogContext).pop(_LeaveAction.discard),
            child: Text(dialogContext.l10n.actionDiscard),
          ),
          FilledButton(
            key: const ValueKey('editor-save-and-close'),
            onPressed: () => Navigator.of(dialogContext).pop(_LeaveAction.save),
            child: Text(dialogContext.l10n.actionSave),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Recherche
  // -------------------------------------------------------------------------

  String _searchStatus(BuildContext context) {
    if (_searchController.text.isEmpty) return '0/0';
    if (_matches.isEmpty) return context.tr('Aucun résultat', 'No matches');
    return '${_matchIndex + 1}/${_matches.length}';
  }

  void _toggleSearch() {
    if (_searchOpen) {
      _closeSearch();
      return;
    }
    setState(() => _searchOpen = true);
  }

  void _closeSearch() {
    _searchController.clear();
    setState(() {
      _searchOpen = false;
      _matches.clear();
      _matchIndex = -1;
    });
    _focusNode.requestFocus();
  }

  void _refreshSearch({bool keepIndex = false}) {
    final query = _searchController.text;
    final text = _text.text;
    final matches = <int>[];
    if (query.isNotEmpty) {
      final haystack = text.toLowerCase();
      final needle = query.toLowerCase();
      var from = 0;
      while (matches.length < 500) {
        final index = haystack.indexOf(needle, from);
        if (index < 0) break;
        matches.add(index);
        from = index + needle.length;
      }
    }
    final previous = _matchIndex;
    setState(() {
      _matches
        ..clear()
        ..addAll(matches);
      if (matches.isEmpty) {
        _matchIndex = -1;
      } else if (keepIndex && previous >= 0) {
        _matchIndex = previous.clamp(0, matches.length - 1);
      } else {
        _matchIndex = 0;
      }
    });
    if (_matchIndex >= 0) _selectMatch(_matchIndex, focus: false);
  }

  void _stepMatch(int delta) {
    if (_matches.isEmpty) return;
    final next = (_matchIndex + delta) % _matches.length;
    _selectMatch(next < 0 ? next + _matches.length : next);
  }

  void _selectMatch(int index, {bool focus = true}) {
    if (_matches.isEmpty) return;
    final start = _matches[index];
    final length = _searchController.text.length;
    _text.selection = TextSelection(
      baseOffset: start,
      extentOffset: start + length,
    );
    if (focus) _focusNode.requestFocus();
    setState(() => _matchIndex = index);
  }

  // -------------------------------------------------------------------------
  // Rendu
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: _allowPop || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestClose();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(context, cs),
              Divider(height: 1, color: cs.outline),
              if (widget.readOnly)
                _buildBanner(context, _readOnlyMessage(context)),
              if (_error != null) _buildBanner(context, _error!, error: true),
              Expanded(child: _buildBody(context, cs)),
              AnimatedPadding(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                padding: EdgeInsets.only(bottom: insets),
                child: EditorAccessoriesBar(
                  path: widget.path,
                  language: _language,
                  undoController: _undoController,
                  searchController: _searchController,
                  searchOpen: _searchOpen,
                  searchStatus: _searchStatus(context),
                  onInsertTab: () => _insertAtCursor('  '),
                  onOutdent: _outdent,
                  onInsert: _insertAtCursor,
                  onToggleSearch: _toggleSearch,
                  onSearchChanged: (_) => _refreshSearch(),
                  onNextMatch: () => _stepMatch(1),
                  onPrevMatch: () => _stepMatch(-1),
                  onCloseSearch: _closeSearch,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _readOnlyMessage(BuildContext context) => context.tr(
    'Lecture seule : écriture désactivée par la politique du VFS.',
    'Read-only: writing disabled by VFS policy.',
  );

  String _stateLabel(BuildContext context) {
    if (widget.readOnly) return context.tr('Lecture seule', 'Read-only');
    return _dirty
        ? context.tr('Modifié', 'Modified')
        : context.tr('Enregistré', 'Saved');
  }

  NoklyrTone get _stateTone {
    if (widget.readOnly) return NoklyrTone.neutral;
    return _dirty ? NoklyrTone.warning : NoklyrTone.success;
  }

  String _diagnosticsLabel(BuildContext context) {
    final count = _report.findings.length;
    if (count == 0) return context.tr('Aucun diagnostic', 'No diagnostics');
    if (count == 1) return context.tr('1 diagnostic', '1 diagnostic');
    return '$count diagnostics';
  }

  NoklyrTone get _diagnosticsTone {
    if (_report.hasErrors) return NoklyrTone.danger;
    return _report.findings.isEmpty ? NoklyrTone.success : NoklyrTone.warning;
  }

  Widget _buildHeader(BuildContext context, ColorScheme cs) {
    final sem = NoklyrTheme.semantic(context);
    return Container(
      color: cs.surface,
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.code, size: 16, color: sem.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(context, fontSize: 13)
                          .copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    Text(
                      widget.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              NoklyrStatusPill(label: _stateLabel(context), tone: _stateTone),
              IconButton(
                key: const ValueKey('editor-close'),
                tooltip: context.tr('Fermer l’éditeur', 'Close editor'),
                visualDensity: VisualDensity.compact,
                onPressed: _requestClose,
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              NoklyrStatusPill(
                label: _diagnosticsLabel(context),
                tone: _diagnosticsTone,
                icon: _report.hasErrors
                    ? Icons.error_outline
                    : Icons.check_circle_outline,
              ),
              OutlinedButton.icon(
                key: const ValueKey('editor-lint'),
                onPressed: widget.readOnly || _saving ? null : _lint,
                icon: const Icon(Icons.auto_fix_high_outlined, size: 16),
                label: const Text('Lint'),
              ),
              FilledButton.icon(
                key: const ValueKey('editor-save'),
                onPressed: widget.readOnly || _saving || !_dirty ? null : _save,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: Text(
                  _saving
                      ? context.tr('Enregistrement…', 'Saving…')
                      : context.l10n.actionSave,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBanner(
    BuildContext context,
    String message, {
    bool error = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return Container(
      width: double.infinity,
      color: error ? sem.dangerBg : cs.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Text(
        message,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: error ? sem.danger : cs.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ColorScheme cs) {
    final sem = NoklyrTheme.semantic(context);
    return Container(
      color: sem.codeBackground,
      child: SingleChildScrollView(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildGutter(context, cs),
            Expanded(child: _buildField(context, cs)),
          ],
        ),
      ),
    );
  }

  Widget _buildGutter(BuildContext context, ColorScheme cs) {
    final lines = lineCountOf(_text.text);
    final numbers = [for (var i = 1; i <= lines; i++) '$i'].join('\n');
    return Container(
      width: lines.toString().length * 8.0 + 18,
      padding: const EdgeInsets.fromLTRB(4, 8, 6, 8),
      child: Text(
        numbers,
        key: const ValueKey('editor-gutter'),
        textAlign: TextAlign.right,
        style: NoklyrTheme.monoStyle(
          context,
          fontSize: 13,
        ).copyWith(color: cs.onSurfaceVariant, height: 1.45),
      ),
    );
  }

  Widget _buildField(BuildContext context, ColorScheme cs) {
    return TextField(
      key: const ValueKey('editor-field'),
      controller: _text,
      focusNode: _focusNode,
      undoController: _undoController,
      readOnly: widget.readOnly,
      autofocus: false,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      textAlignVertical: TextAlignVertical.top,
      cursorColor: cs.onSurface,
      style: NoklyrTheme.monoStyle(
        context,
        fontSize: 13,
      ).copyWith(color: cs.onSurface, height: 1.45),
      decoration: InputDecoration(
        border: InputBorder.none,
        isDense: true,
        filled: false,
        hintText: context.tr('Fichier vide…', 'Empty file…'),
        contentPadding: const EdgeInsets.fromLTRB(6, 8, 8, 8),
      ),
    );
  }
}
