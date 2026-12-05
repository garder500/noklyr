import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/views/assistant_overlay_panels.dart';
import 'package:noklyr/ui/features/agent/widgets/assistant_status_badge.dart';

/// Widget tests for the assistant overlay's state machine.
///
/// They pump [AssistantTurnPanel] directly: no bottom sheet, no Drift database,
/// no Android service, no microphone. That is what makes them finish in
/// milliseconds — an earlier version booted a real [showModalBottomSheet] over a
/// database and never produced a result.
void main() {
  late int micCalls;
  late int stopCalls;
  late int stopThinkingCalls;
  late int retryCalls;
  late int newQuestionCalls;
  late int closeCalls;

  setUp(() {
    micCalls = 0;
    stopCalls = 0;
    stopThinkingCalls = 0;
    retryCalls = 0;
    newQuestionCalls = 0;
    closeCalls = 0;
  });

  Widget panel({
    required AssistantPhase phase,
    String heard = '',
    String reply = '',
    String? errorMessage,
    String assistantLabel = '',
    String streamingStatus = '',
  }) {
    return MaterialApp(
      theme: NoklyrTheme.dark(),
      home: Scaffold(
        body: AssistantTurnPanel(
          phase: phase,
          heard: heard,
          reply: reply,
          errorMessage: errorMessage,
          assistantLabel: assistantLabel,
          streamingStatus: streamingStatus,
          onMic: () => micCalls++,
          onStopListening: () => stopCalls++,
          onStopThinking: () => stopThinkingCalls++,
          onRetry: () => retryCalls++,
          onNewQuestion: () => newQuestionCalls++,
          onClose: () => closeCalls++,
        ),
      ),
    );
  }

  group('no assistant configured', () {
    testWidgets('explains the problem instead of promising a reply',
        (tester) async {
      await tester.pumpWidget(panel(phase: AssistantPhase.noAssistant));

      expect(find.text('Aucun assistant configuré'), findsOneWidget);
      expect(find.text('Configurer un assistant'), findsOneWidget);
      // A mic that can never answer would be a lie.
      expect(find.text('Appuyez pour parler'), findsNothing);
      expect(find.text('À l’écoute…'), findsNothing);
      expect(micCalls, 0);
    });

    testWidgets('still shows what the user said', (tester) async {
      await tester.pumpWidget(
        panel(phase: AssistantPhase.noAssistant, heard: 'Ouvre le vault'),
      );

      expect(find.text('DEMANDE CAPTURÉE'), findsOneWidget);
      expect(find.textContaining('Ouvre le vault'), findsOneWidget);
    });
  });

  group('idle and listening', () {
    testWidgets('idle invites a question', (tester) async {
      await tester.pumpWidget(panel(phase: AssistantPhase.idle));

      expect(find.text('Appuyez pour parler'), findsOneWidget);
      expect(find.text('Aucun assistant configuré'), findsNothing);
    });

    testWidgets('listening shows the transcript and can be cancelled',
        (tester) async {
      await tester.pumpWidget(
        panel(phase: AssistantPhase.listening, heard: 'comment ça va'),
      );

      expect(find.text('À l’écoute…'), findsOneWidget);
      expect(find.textContaining('comment ça va'), findsOneWidget);

      await tester.tap(find.byType(AssistantMicButton));
      await tester.pump();

      expect(stopCalls, 1, reason: 'tapping a live mic stops it');
    });
  });

  group('thinking', () {
    testWidgets('names the assistant it is sending to', (tester) async {
      await tester.pumpWidget(
        panel(
          phase: AssistantPhase.thinking,
          assistantLabel: 'DeepSeek',
          streamingStatus: 'Réflexion…',
        ),
      );

      expect(find.text('Envoi à DeepSeek…'), findsOneWidget);
      expect(find.text('Réflexion…'), findsOneWidget);
    });

    testWidgets('falls back to a neutral label and can be stopped',
        (tester) async {
      await tester.pumpWidget(panel(phase: AssistantPhase.thinking));

      expect(find.text('Envoi à l’assistant…'), findsOneWidget);
      expect(find.text('En attente de la réponse…'), findsOneWidget);

      await tester.tap(find.text('Arrêter'));
      await tester.pump();

      expect(stopThinkingCalls, 1);
    });
  });

  group('answered', () {
    testWidgets('shows the reply with follow-up actions', (tester) async {
      await tester.pumpWidget(
        panel(
          phase: AssistantPhase.answered,
          heard: 'combien de fichiers',
          reply: 'Douze fichiers markdown.',
        ),
      );
      await tester.pump();

      expect(find.text('Douze fichiers markdown.'), findsOneWidget);
      expect(find.textContaining('combien de fichiers'), findsOneWidget);

      await tester.tap(find.text('Nouvelle question'));
      await tester.pump();
      expect(newQuestionCalls, 1);

      await tester.tap(find.text('Ouvrir dans l’Agent'));
      await tester.pump();
      expect(closeCalls, 1);
    });
  });

  group('error', () {
    testWidgets('shows the failure and offers a retry', (tester) async {
      await tester.pumpWidget(
        panel(
          phase: AssistantPhase.error,
          errorMessage: 'Clé API refusée (401).',
        ),
      );

      expect(find.text('L’assistant a échoué'), findsOneWidget);
      expect(find.text('Clé API refusée (401).'), findsOneWidget);

      await tester.tap(find.text('Réessayer'));
      await tester.pump();
      expect(retryCalls, 1);
    });
  });
}
