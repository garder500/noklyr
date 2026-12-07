import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/editor/code_editor_view.dart';

Widget _wrap(Widget child) =>
    MaterialApp(theme: NoklyrTheme.dark(), home: child);

CodeEditorView _editor({
  String path = '/notes.json',
  String text = '{"a":1}',
  Future<void> Function(String)? onSave,
  bool readOnly = false,
  VoidCallback? onClose,
}) => CodeEditorView(
  path: path,
  initialText: text,
  onSave: onSave ?? (_) async {},
  readOnly: readOnly,
  onClose: onClose,
);

TextField _field(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(const ValueKey('editor-field')));

void main() {
  testWidgets('header : nom, chemin et badge Enregistré', (tester) async {
    await tester.pumpWidget(_wrap(_editor()));

    expect(find.text('notes.json'), findsOneWidget);
    expect(find.text('/notes.json'), findsOneWidget);
    expect(find.text('Enregistré'), findsOneWidget);
    expect(find.text('Aucun diagnostic'), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-close')), findsOneWidget);
  });

  testWidgets('le gutter affiche un numéro par ligne', (tester) async {
    await tester.pumpWidget(_wrap(_editor(text: 'a\nb\nc')));

    final gutter = tester.widget<Text>(
      find.byKey(const ValueKey('editor-gutter')),
    );
    expect(gutter.data, '1\n2\n3');
  });

  testWidgets('Lint ne sauvegarde pas et passe le badge en Modifié', (
    tester,
  ) async {
    var saves = 0;
    await tester.pumpWidget(_wrap(_editor(onSave: (_) async => saves++)));

    await tester.tap(find.byKey(const ValueKey('editor-lint')));
    await tester.pumpAndSettle();

    expect(saves, 0);
    expect(_field(tester).controller!.text, '{\n  "a": 1\n}');
    expect(find.text('Modifié'), findsOneWidget);
    final save = tester.widget<FilledButton>(
      find.byKey(const ValueKey('editor-save')),
    );
    expect(save.onPressed, isNotNull);
  });

  testWidgets('Enregistrer envoie un texte normalisé une seule fois', (
    tester,
  ) async {
    var saves = 0;
    String? received;
    await tester.pumpWidget(
      _wrap(
        _editor(
          path: '/journal.md',
          text: 'a',
          onSave: (text) async {
            saves++;
            received = text;
          },
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('editor-field')),
      'a  \r\nb\r\n\r\n\r\n',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('editor-save')));
    await tester.pumpAndSettle();

    expect(saves, 1);
    expect(received, 'a\nb\n');
    expect(_field(tester).controller!.text, 'a\nb\n');
    expect(find.text('Enregistré'), findsOneWidget);
  });

  testWidgets('readOnly désactive Lint et Enregistrer sans appeler onSave', (
    tester,
  ) async {
    var saves = 0;
    await tester.pumpWidget(
      _wrap(
        _editor(text: 'contenu', readOnly: true, onSave: (_) async => saves++),
      ),
    );

    expect(find.text('Lecture seule'), findsOneWidget);
    final save = tester.widget<FilledButton>(
      find.byKey(const ValueKey('editor-save')),
    );
    expect(save.onPressed, isNull);
    final lint = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('editor-lint')),
    );
    expect(lint.onPressed, isNull);
    expect(saves, 0);
  });

  testWidgets('fermer un fichier modifié demande confirmation', (tester) async {
    var closed = 0;
    await tester.pumpWidget(_wrap(_editor(text: 'a', onClose: () => closed++)));

    await tester.enterText(find.byKey(const ValueKey('editor-field')), 'b');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('editor-close')));
    await tester.pumpAndSettle();

    expect(find.text('Modifications non enregistrées'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('editor-discard')));
    await tester.pumpAndSettle();

    expect(find.text('Modifications non enregistrées'), findsNothing);
    expect(closed, 1);
  });

  testWidgets('Tab insère deux espaces, ⇤ les retire, un chip insère {', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(_editor(text: 'x')));

    await tester.enterText(find.byKey(const ValueKey('editor-field')), 'x');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('editor-acc-tab')));
    await tester.pump();
    expect(_field(tester).controller!.text, 'x  ');

    await tester.tap(find.byKey(const ValueKey('editor-acc-shift-tab')));
    await tester.pump();
    expect(_field(tester).controller!.text, 'x');

    await tester.tap(find.byKey(const ValueKey('editor-char-{')));
    await tester.pump();
    expect(_field(tester).controller!.text, 'x{');
  });

  testWidgets('la recherche compte les occurrences et navigue', (tester) async {
    await tester.pumpWidget(_wrap(_editor(text: 'foo bar foo')));

    await tester.tap(find.byKey(const ValueKey('editor-acc-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('editor-search-field')),
      'foo',
    );
    await tester.pumpAndSettle();

    expect(find.text('1/2'), findsOneWidget);
    expect(_field(tester).controller!.selection.baseOffset, 0);

    await tester.tap(find.byKey(const ValueKey('editor-next')));
    await tester.pumpAndSettle();
    expect(_field(tester).controller!.selection.baseOffset, 8);
  });
}
