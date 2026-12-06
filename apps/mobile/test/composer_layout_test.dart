import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';

/// Le composer empilait modèle + mode + mode d'outils + % de contexte +
/// 3 boutons sur une seule ligne : sur 360 dp le libellé du modèle se réduisait
/// à « dee… » et la rangée touchait le bord. Il doit passer sur deux lignes.
void main() {
  Future<void> pumpComposer(WidgetTester tester, {required double widthDp}) async {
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
              modelLabel: 'deepseek-flash',
              executionModeLabel: 'Auto',
              toolModeLabel: 'File',
              contextPercent: 3,
              autoCompactThresholdPercent: 80,
              isStreaming: false,
              pendingAttachments: const [],
              onRemoveAttachment: (_) {},
              onPickAttachment: () {},
              onToggleVoice: () {},
              onTapModel: () {},
              onCycleMode: () {},
              onToggleToolMode: () {},
              onTapContext: () {},
              onSend: () {},
              onStop: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sur 360 dp le composer passe sur deux lignes, sans débordement', (
    tester,
  ) async {
    await pumpComposer(tester, widthDp: 360);

    expect(tester.takeException(), isNull);
    // Le libellé du modèle garde de la place (plusieurs caractères lisibles).
    expect(find.text('deepseek-flash'), findsOneWidget);
    // Le badge de contexte est sur une autre ligne que le modèle.
    final modelDy = tester.getTopLeft(find.text('deepseek-flash')).dy;
    final ctxDy = tester.getTopLeft(find.text('3%')).dy;
    expect(ctxDy, greaterThan(modelDy));

    // Rien ne sort de l'écran ni de la largeur disponible.
    final rect = tester.getRect(find.byType(DockedAgentComposer));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(360));
    expect(rect.bottom, lessThanOrEqualTo(800));
  });

  testWidgets('sur 420 dp tout tient sur une seule ligne', (tester) async {
    await pumpComposer(tester, widthDp: 420);

    expect(tester.takeException(), isNull);
    final modelDy = tester.getTopLeft(find.text('deepseek-flash')).dy;
    final ctxDy = tester.getTopLeft(find.text('3%')).dy;
    expect(ctxDy, closeTo(modelDy, 4));
  });
}
