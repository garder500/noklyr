import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';

void main() {
  group('Lot C — Wake Word Matcher & Service', () {
    test('WakeWordMatcher.normalize strips accents, punctuation, extra spaces',
        () {
      expect(
        WakeWordMatcher.normalize('  Héy, Nöklyr !!  C’est œil — 42  '),
        'hey noklyr c est oeil 42',
      );
      expect(WakeWordMatcher.normalize('HEY   JARVIS...'), 'hey jarvis');
    });

    test('matches exact, accented, typo variants and extracts trailing command',
        () {
      final exact = WakeWordMatcher.match('Hey Noklyr', 'Hey Noklyr');
      expect(exact.matched, isTrue);
      expect(exact.trailingCommand, isEmpty);

      final accented = WakeWordMatcher.match('héy nöklyr', 'Hey Noklyr');
      expect(accented.matched, isTrue);
      expect(accented.trailingCommand, isEmpty);

      final typo1 = WakeWordMatcher.match(
        'hey noclyr, donne la météo',
        'Hey Noklyr',
      );
      expect(typo1.matched, isTrue);
      expect(typo1.trailingCommand, 'donne la météo');

      final typo2 = WakeWordMatcher.match('hey noklir', 'Hey Noklyr');
      expect(typo2.matched, isTrue);

      final custom = WakeWordMatcher.match(
        'ok alors Hey Jarvis lance un audit du serveur',
        'Hey Jarvis',
      );
      expect(custom.matched, isTrue);
      expect(custom.trailingCommand, 'lance un audit du serveur');

      final calendarCmd = WakeWordMatcher.match(
        'Hey Noklyr, ajoute un rendez-vous demain à 15h',
        'Hey Noklyr',
      );
      expect(calendarCmd.matched, isTrue);
      expect(calendarCmd.trailingCommand, 'ajoute un rendez-vous demain à 15h');
    });

    test('rejects unrelated transcripts and partial phrases', () {
      expect(
        WakeWordMatcher.match('bonjour comment ça va', 'Hey Noklyr').matched,
        isFalse,
      );
      expect(
        WakeWordMatcher.match('noklyr', 'Hey Noklyr').matched,
        isFalse,
      );
      expect(
        WakeWordMatcher.match('hey', 'Hey Noklyr').matched,
        isFalse,
      );
      expect(
        WakeWordMatcher.match('hey google ouvre la carte', 'Hey Noklyr')
            .matched,
        isFalse,
      );
    });

    test('WakeWordService getConfig, setPhrase, setEnabled & pending triggers',
        () async {
      var phrase = 'Hey Noklyr';
      var enabled = false;
      Map<String, dynamic>? pendingLaunch = {
        'source': 'assist',
        'command': 'fais un audit du téléphone',
        'autoListen': false,
      };
      final calls = <String>[];

      final service = WakeWordService(
        invoker: (method, args) async {
          calls.add(method);
          switch (method) {
            case 'getConfig':
              return {
                'enabled': enabled,
                'phrase': phrase,
                'locale': 'fr-FR',
                'running': enabled,
                'hasMicPermission': true,
              };
            case 'setPhrase':
              phrase = args?['phrase']?.toString() ?? phrase;
              return {
                'enabled': enabled,
                'phrase': phrase,
                'locale': 'fr-FR',
                'running': enabled,
                'hasMicPermission': true,
              };
            case 'setEnabled':
              enabled = args?['enabled'] == true;
              return {
                'enabled': enabled,
                'phrase': phrase,
                'locale': 'fr-FR',
                'running': enabled,
                'hasMicPermission': true,
              };
            case 'consumePendingLaunch':
              final out = pendingLaunch;
              pendingLaunch = null;
              return out;
          }
          return null;
        },
      );
      addTearDown(service.dispose);

      final initial = await service.getConfig();
      expect(initial.enabled, isFalse);
      expect(initial.phrase, 'Hey Noklyr');
      expect(initial.hasMicPermission, isTrue);

      final updatedPhrase = await service.setPhrase('Hey Jarvis');
      expect(updatedPhrase.phrase, 'Hey Jarvis');

      final started = await service.setEnabled(true);
      expect(started.enabled, isTrue);
      expect(started.running, isTrue);

      await service.checkPendingLaunch();
      expect(service.pendingTrigger.value, isNotNull);
      final taken = service.takePendingTrigger();
      expect(taken?.source, 'assist');
      expect(taken?.command, 'fais un audit du téléphone');
      expect(service.takePendingTrigger(), isNull);
    });

    testWidgets('DockedAgentComposer renders voice mic toggle and responds',
        (tester) async {
      final ctrl = TextEditingController();
      addTearDown(ctrl.dispose);
      var tappedVoice = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: DockedAgentComposer(
                controller: ctrl,
                modelLabel: 'claude-sonnet',
                executionModeLabel: 'Policy',
                contextPercent: 12,
                isStreaming: false,
                pendingAttachments: const [],
                onRemoveAttachment: (_) {},
                onPickAttachment: () {},
                isListening: false,
                onToggleVoice: () => tappedVoice = true,
                onTapModel: () {},
                onCycleMode: () {},
                onTapContext: () {},
                onSend: () {},
                onStop: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.mic_none_rounded));
      await tester.pump();
      expect(tappedVoice, isTrue);
    });
  });
}
