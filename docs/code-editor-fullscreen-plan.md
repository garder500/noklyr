# Noklyr — éditeur de code plein écran (VS Code mobile)

Base : `main` (après `464ab98`). Réutilise l'existant : `lib/data/workspace/code_formatter.dart`
(`detectLanguage`, `lint`, `format`, `normalizeForSave`) et `NoklyrVfs` (politiques + verrou Plan).

## Vue dédiée

`lib/ui/features/editor/code_editor_view.dart` — `CodeEditorView`, `Scaffold` plein écran poussé
avec `MaterialPageRoute(fullscreenDialog: true)` :

- **Header compact** : nom du fichier, chemin VFS en monospace tronqué, badge d'état
  (`Modifié`, `Non enregistré`, `Lecture seule`, `Enregistré`), diagnostics (`2 ⚠`), actions
  `Lint`, `Enregistrer` (désactivé si `readOnly`), `✕` (retour, `PopScope` + dialogue de
  confirmation si `dirty`).
- **Corps** : `SingleChildScrollView` → `Row(gutter, Expanded(TextField(maxLines: null)))` ; le
  gutter affiche les numéros, aligné au même `TextStyle`/`height` (JetBrains Mono, 13, `height: 1.45`).
  Le champ grandit, la page scrolle : les numéros restent alignés sans synchronisation de scroll.
- **Barre d'accessoires** ancrée au-dessus du clavier (`AnimatedPadding` piloté par
  `MediaQuery.viewInsets.bottom`) : `Tab` (indent 2 espaces), `⇤` (Shift+Tab), undo/redo
  (`UndoHistoryController`), recherche, et les caractères du langage
  (`{ } [ ] ( ) = : " ' /`, `#` en Markdown/YAML/shell, `$` en shell) — insertion au curseur.

## Coloration

`lib/data/workspace/code_syntax.dart` (pur Dart, testable sans widget) :

```dart
enum CodeTokenKind { plain, keyword, string, number, comment, key, punctuation, tag, attribute }
class CodeToken { final int start, end; final CodeTokenKind kind; }

List<CodeToken> tokenizeCode({required String path, required String content});
int lineCountOf(String text);

class CodeEditingController extends TextEditingController {
  CodeEditingController({required this.path, super.text, required this.palette});
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing});
}

class CodeSyntaxPalette { const CodeSyntaxPalette({required this.keyword, required this.string,
  required this.number, required this.comment, required this.key, required this.punctuation,
  required this.plain}); }
```

Langages : JSON, YAML, TOML, Markdown, HTML, CSS, JS/TS, Dart, Rust, Python, Shell ; repli
`plain`. Le tokenizer est **mono-passe, sans regex catastrophique**, ne produit jamais de
chevauchement (liste triée, `start < end`, couvre tout `[0, len)` avec `plain` par défaut) et
gère chaînes échappées + commentaires `//`, `#`, `/* */`, `<!-- -->`.

## Lint vs Save

- **Lint** : action explicite seulement → `format(path:, content:)` dans le buffer, aucune écriture,
  ajuste le badge en `Modifié`. Jamais pendant la frappe.
- **Save** : `normalizeForSave(path:, content:)` (LF, espaces de fin, tabs → 2 espaces, un seul saut
  final, recompression pour `/minigames/`, `/artifacts/`, `dist/`, `*.lock`, `*.min.*`) **puis**
  `onSave(normalized)`. Erreur ⇒ bandeau, buffer intact. `readOnly` ⇒ Save désactivé et
  `onSave` jamais appelé.
- Les gardes-fous VFS restent dans `NoklyrVfs.write` (Mode Plan, `AUTO/CONFIRM/DENY`) : l'éditeur
  ne fait qu'afficher le refus (`Lecture seule` ou bandeau d'erreur).

## Câblage

`workspace_files_view.dart` : ouvrir un fichier texte pousse `CodeEditorView` au lieu de la carte
inline (lecture seule si `resolvePolicy(write) == deny`). `NoklyrCodeEditor` (carte) garde un bouton
« plein écran » qui pousse la même vue — SOUL et Skills en profitent sans duplication.

## Tests

`test/code_syntax_test.dart` (tokens par langage, invariant de non-chevauchement, échappements),
`test/code_editor_view_test.dart` (header/gutter/badge, Lint ne sauvegarde pas, Save normalise et
appelle `onSave` une fois, `readOnly` bloque, dialogue de sortie si modifié, accessoires insèrent
au curseur).
