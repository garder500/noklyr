import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/workspace/code_formatter.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Caractères insérables au curseur selon le langage détecté.
///
/// `CodeLanguage` ne distingue pas les scripts shell : l’extension de [path]
/// sert uniquement à ajouter `#` et `$` pour `*.sh`, `*.bash`, etc.
List<String> editorInsertionChars(CodeLanguage language, {String path = ''}) {
  final lower = path.toLowerCase();
  final shell = const {
    '.sh',
    '.bash',
    '.zsh',
    '.ksh',
    '.fish',
  }.any(lower.endsWith);
  final chars = <String>['{', '}', '[', ']', '(', ')', '=', ':', '"', "'", '/'];
  if (language == CodeLanguage.markdown ||
      language == CodeLanguage.yaml ||
      shell) {
    chars.add('#');
  }
  if (shell) chars.add(r'$');
  return List<String>.unmodifiable(chars);
}

/// Barre d’accessoires de l’éditeur (Tab, désindentation, historique,
/// recherche et caractères du langage).
class EditorAccessoriesBar extends StatelessWidget {
  const EditorAccessoriesBar({
    super.key,
    required this.path,
    required this.language,
    required this.undoController,
    required this.searchController,
    required this.searchOpen,
    required this.searchStatus,
    required this.onInsertTab,
    required this.onOutdent,
    required this.onInsert,
    required this.onToggleSearch,
    required this.onSearchChanged,
    required this.onNextMatch,
    required this.onPrevMatch,
    required this.onCloseSearch,
  });

  final String path;
  final CodeLanguage language;
  final UndoHistoryController undoController;
  final TextEditingController searchController;
  final bool searchOpen;
  final String searchStatus;
  final VoidCallback onInsertTab;
  final VoidCallback onOutdent;
  final ValueChanged<String> onInsert;
  final VoidCallback onToggleSearch;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onNextMatch;
  final VoidCallback onPrevMatch;
  final VoidCallback onCloseSearch;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(top: BorderSide(color: cs.outline)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (searchOpen) _searchRow(context, cs),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                _action(
                  context,
                  key: const ValueKey('editor-acc-tab'),
                  tooltip: context.tr(
                    'Insérer deux espaces',
                    'Insert two spaces',
                  ),
                  label: 'Tab',
                  onPressed: onInsertTab,
                ),
                _action(
                  context,
                  key: const ValueKey('editor-acc-shift-tab'),
                  tooltip: context.tr(
                    'Retirer jusqu’à deux espaces avant le curseur',
                    'Remove up to two spaces before cursor',
                  ),
                  label: '⇤',
                  onPressed: onOutdent,
                ),
                ValueListenableBuilder<UndoHistoryValue>(
                  valueListenable: undoController,
                  builder: (context, value, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: const ValueKey('editor-acc-undo'),
                        tooltip: context.tr('Annuler', 'Undo'),
                        visualDensity: VisualDensity.compact,
                        onPressed: value.canUndo ? undoController.undo : null,
                        icon: const Icon(Icons.undo, size: 18),
                      ),
                      IconButton(
                        key: const ValueKey('editor-acc-redo'),
                        tooltip: context.tr('Rétablir', 'Redo'),
                        visualDensity: VisualDensity.compact,
                        onPressed: value.canRedo ? undoController.redo : null,
                        icon: const Icon(Icons.redo, size: 18),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('editor-acc-search'),
                  tooltip: context.l10n.actionSearch,
                  visualDensity: VisualDensity.compact,
                  onPressed: onToggleSearch,
                  icon: const Icon(Icons.search, size: 18),
                ),
                for (final char in editorInsertionChars(
                  language,
                  path: path,
                )) ...[
                  _action(
                    context,
                    key: ValueKey('editor-char-$char'),
                    tooltip: context.tr('Insérer « $char »', 'Insert "$char"'),
                    label: char,
                    onPressed: () => onInsert(char),
                    dense: true,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchRow(BuildContext context, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('editor-search-field'),
              controller: searchController,
              onChanged: onSearchChanged,
              textInputAction: TextInputAction.search,
              style: NoklyrTheme.monoStyle(
                context,
                fontSize: 12,
              ).copyWith(color: cs.onSurface),
              decoration: InputDecoration(
                hintText: context.tr(
                  'Rechercher dans le fichier…',
                  'Search in file…',
                ),
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 16),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            searchStatus,
            style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
          ),
          IconButton(
            key: const ValueKey('editor-prev'),
            tooltip: context.tr('Occurrence précédente', 'Previous match'),
            visualDensity: VisualDensity.compact,
            onPressed: onPrevMatch,
            icon: const Icon(Icons.keyboard_arrow_up, size: 18),
          ),
          IconButton(
            key: const ValueKey('editor-next'),
            tooltip: context.tr('Occurrence suivante', 'Next match'),
            visualDensity: VisualDensity.compact,
            onPressed: onNextMatch,
            icon: const Icon(Icons.keyboard_arrow_down, size: 18),
          ),
          IconButton(
            key: const ValueKey('editor-search-close'),
            tooltip: context.tr('Fermer la recherche', 'Close search'),
            visualDensity: VisualDensity.compact,
            onPressed: onCloseSearch,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _action(
    BuildContext context, {
    required Key key,
    required String tooltip,
    required String label,
    required VoidCallback onPressed,
    bool dense = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Tooltip(
        message: tooltip,
        child: TextButton(
          key: key,
          onPressed: onPressed,
          style: TextButton.styleFrom(
            minimumSize: Size(dense ? 34 : 44, 36),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: NoklyrTheme.monoStyle(
              context,
              fontSize: dense ? 13 : 11,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
          child: Text(label),
        ),
      ),
    );
  }
}
