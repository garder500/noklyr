import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_code_editor.dart';

Widget _wrap(NoklyrCodeEditor editor) => MaterialApp(
      theme: NoklyrTheme.dark(),
      home: Scaffold(body: editor),
    );

TextField _field(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(const ValueKey('code-editor-field')));

void main() {
  testWidgets('Lint / Formater ne déclenche aucun onSave', (tester) async {
    var saves = 0;
    String? received;
    await tester.pumpWidget(
      _wrap(
        NoklyrCodeEditor(
          path: '/notes.json',
          initialText: '{"a":1}',
          onSave: (text) async {
            saves++;
            received = text;
          },
        ),
      ),
    );

    await tester.tap(find.text('Lint / Formater'));
    await tester.pumpAndSettle();

    expect(saves, 0);
    expect(received, isNull);
    expect(_field(tester).controller!.text, '{\n  "a": 1\n}');
    expect(find.text('Normalisé'), findsNothing);
  });

  testWidgets('Enregistrer transmet un texte normalisé', (tester) async {
    var saves = 0;
    String? received;
    await tester.pumpWidget(
      _wrap(
        NoklyrCodeEditor(
          path: '/journal.md',
          initialText: 'a  \r\nb\r\n\r\n\r\n',
          onSave: (text) async {
            saves++;
            received = text;
          },
        ),
      ),
    );

    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(saves, 1);
    expect(received, 'a\nb\n');
    expect(find.text('Normalisé'), findsOneWidget);
    expect(_field(tester).controller!.text, 'a\nb\n');
  });

  testWidgets('le bouton diagnostics ouvre la liste des anomalies', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        NoklyrCodeEditor(
          path: '/notes.md',
          initialText: 'a  \nb  \n',
          onSave: (_) async {},
        ),
      ),
    );

    expect(find.text('2 diagnostics'), findsOneWidget);
    await tester.tap(find.text('2 diagnostics'));
    await tester.pumpAndSettle();

    expect(find.text('Diagnostics'), findsOneWidget);
    expect(find.textContaining('Espaces de fin de ligne'), findsWidgets);
  });

  testWidgets('readOnly affiche l’indicateur et désactive Enregistrer', (
    tester,
  ) async {
    var saves = 0;
    await tester.pumpWidget(
      _wrap(
        NoklyrCodeEditor(
          path: '/notes.md',
          initialText: 'contenu',
          readOnly: true,
          onSave: (_) async => saves++,
        ),
      ),
    );

    expect(find.text('Lecture seule'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('code-editor-save')),
    );
    expect(button.onPressed, isNull);
    expect(saves, 0);
  });

  testWidgets('un onSave en échec affiche une erreur en français', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        NoklyrCodeEditor(
          path: '/plans/x.md',
          initialText: 'contenu',
          onSave: (_) async => throw StateError('disque plein'),
        ),
      ),
    );

    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Échec de l’enregistrement'), findsOneWidget);
    expect(find.text('Normalisé'), findsNothing);
  });
}
