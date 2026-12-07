import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';

/// La barre du bas doit tenir sur UNE seule rangée au repos, quelle que soit la
/// largeur : `+` · champ · micro · envoyer. Le modèle, les modes et le contexte
/// vivent dans l'en-tête et dans la feuille ouverte par `+`.
void main() {
  Future<void> pumpComposer(
    WidgetTester tester, {
    required double widthDp,
  }) async {
    tester.view.physicalSize = Size(widthDp * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: DockedAgentComposer(
              controller: TextEditingController(),
              isStreaming: false,
              pendingAttachments: const [],
              onRemoveAttachment: (_) {},
              onPickAttachment: () {},
              onToggleVoice: () {},
              executionModeLabel: 'Auto',
              toolModeLabel: 'File',
              onSelectExecutionMode: (_) {},
              onSelectToolMode: (_) {},
              onSend: () {},
              onStop: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sur 360 dp la barre tient sur une rangée, sans débordement', (
    tester,
  ) async {
    await pumpComposer(tester, widthDp: 360);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('composer-plus')), findsOneWidget);
    expect(find.byKey(const Key('composer-send')), findsOneWidget);
    expect(find.text('Votre message'), findsOneWidget);

    // Les anciens contrôles permanents ne sont plus dans la barre.
    expect(find.text('Auto'), findsNothing);
    expect(find.text('File'), findsNothing);

    // `+`, le champ, le micro et l'envoi partagent le même centre vertical.
    final plusDy = tester.getCenter(find.byKey(const Key('composer-plus'))).dy;
    final fieldDy = tester.getCenter(find.byType(TextField)).dy;
    final voiceDy = tester.getCenter(find.byKey(const Key('composer-voice'))).dy;
    final sendDy = tester.getCenter(find.byKey(const Key('composer-send'))).dy;
    expect((plusDy - fieldDy).abs(), lessThanOrEqualTo(2));
    expect((plusDy - voiceDy).abs(), lessThanOrEqualTo(2));
    expect((plusDy - sendDy).abs(), lessThanOrEqualTo(2));

    final fieldWidget = tester.widget<TextField>(find.byType(TextField));
    expect(fieldWidget.decoration?.filled, isFalse);

    final rect = tester.getRect(find.byType(DockedAgentComposer));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(360));
    expect(rect.bottom, lessThanOrEqualTo(800));
  });

  testWidgets('sur 420 dp aussi, une seule rangée', (tester) async {
    await pumpComposer(tester, widthDp: 420);

    expect(tester.takeException(), isNull);
    final plusDy = tester.getCenter(find.byKey(const Key('composer-plus'))).dy;
    final sendDy = tester.getCenter(find.byKey(const Key('composer-send'))).dy;
    expect((plusDy - sendDy).abs(), lessThan(6));
    expect(find.text('Votre message'), findsOneWidget);
  });

  testWidgets('le bouton + ouvre la feuille des outils et des modes', (
    tester,
  ) async {
    await pumpComposer(tester, widthDp: 360);

    await tester.tap(find.byKey(const Key('composer-plus')));
    await tester.pumpAndSettle();

    expect(find.text('PIÈCES JOINTES'), findsOneWidget);
    expect(find.text('MODE D’EXÉCUTION'), findsOneWidget);
    expect(find.text('MODE D’OUTILS'), findsOneWidget);
  });
}