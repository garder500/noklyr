import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';

/// Le composer a deux états dans la MÊME carte arrondie :
/// - repos : une rangée `+ · champ · micro · ➤` ;
/// - frappe : le champ sur sa ligne, les contrôles en dessous (+ · modèle ·
///   micro · ➤), sans que la zone de saisie ne colle au bord.
void main() {
  late TextEditingController controller;

  setUp(() => controller = TextEditingController());
  tearDown(() => controller.dispose());

  Future<void> pump(WidgetTester tester, {double width = 400}) async {
    tester.view.physicalSize = Size(width * 3, 844 * 3);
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
              controller: controller,
              isStreaming: false,
              pendingAttachments: const <AgentAttachment>[],
              onRemoveAttachment: (_) {},
              onPickAttachment: () {},
              isListening: false,
              onToggleVoice: () {},
              executionModeLabel: 'Auto',
              toolModeLabel: 'File',
              modelLabel: 'DeepSeek · deepseek-flash',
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

  testWidgets('au repos : une seule rangée, pas de pastille modèle', (
    tester,
  ) async {
    await pump(tester);

    expect(find.byKey(const Key('composer-plus')), findsOneWidget);
    expect(find.byKey(const Key('composer-send')), findsOneWidget);
    expect(find.byKey(const Key('composer-model')), findsNothing);

    // `+` et le champ sont sur la même ligne.
    final plus = tester.getCenter(find.byKey(const Key('composer-plus')));
    final field = tester.getCenter(find.byType(TextField));
    expect((plus.dy - field.dy).abs(), lessThan(12));
  });

  testWidgets('à la frappe : champ au-dessus, contrôles en dessous', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    // La pastille modèle n'apparaît qu'en cours de frappe.
    expect(find.byKey(const Key('composer-model')), findsOneWidget);

    final field = tester.getRect(find.byType(TextField));
    final plus = tester.getRect(find.byKey(const Key('composer-plus')));
    final model = tester.getRect(find.byKey(const Key('composer-model')));
    final send = tester.getRect(find.byKey(const Key('composer-send')));

    // Le champ est bien au-dessus de la rangée de contrôles…
    expect(plus.top, greaterThan(field.bottom - 1));
    expect(send.top, greaterThan(field.bottom - 1));
    // … et les contrôles partagent la même ligne.
    expect((plus.center.dy - model.center.dy).abs(), lessThan(6));
    expect((model.center.dy - send.center.dy).abs(), lessThan(6));
    // Rien ne déborde de la carte.
    expect(send.bottom, lessThan(844));
  });

  testWidgets('taper du texte sans focus garde la vue « frappe »', (
    tester,
  ) async {
    await pump(tester);

    controller.text = 'Bonjour';
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('composer-model')), findsOneWidget);
  });

  testWidgets('le bouton envoyer bascule en Stop pendant le stream', (
    tester,
  ) async {
    await pump(tester);
    // Le même composer, en streaming : l'icône devient Stop.
    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: DockedAgentComposer(
              controller: controller,
              isStreaming: true,
              pendingAttachments: const <AgentAttachment>[],
              onRemoveAttachment: (_) {},
              onPickAttachment: () {},
              onSend: () {},
              onStop: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
  });
}
