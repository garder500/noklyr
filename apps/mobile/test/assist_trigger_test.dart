import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/wake_word_service.dart';

void main() {
  group('WakeWordService.checkPendingLaunch', () {
    test('returns the payload consumed from Android', () async {
      final service = WakeWordService(
        invoker: (method, args) async {
          if (method == 'consumePendingLaunch') {
            return <String, dynamic>{
              'source': 'assist',
              'command': '',
              'autoListen': true,
            };
          }
          return null;
        },
      );

      final event = await service.checkPendingLaunch();

      expect(event, isNotNull);
      expect(event!.source, 'assist');
      expect(event.autoListen, isTrue);
      // The event stays available for AgentView, which consumes it.
      expect(service.pendingTrigger.value, isNotNull);
      expect(service.takePendingTrigger(), isNotNull);
    });

    test('returns an event pushed before any listener subscribed', () async {
      // Cold start: MainActivity may call onAssistTriggered through the channel
      // before NoklyrShell/AgentView register their listeners. Nobody reads a
      // ValueNotifier's current value on subscribe, so the startup check must
      // hand it back explicitly or the assist gesture is silently dropped.
      final service = WakeWordService(invoker: (method, args) async => null);
      service.pendingTrigger.value = const AssistTriggerEvent(
        source: 'wake_word',
        command: 'ouvre le vault',
        autoListen: false,
      );

      final event = await service.checkPendingLaunch();

      expect(event, isNotNull);
      expect(event!.command, 'ouvre le vault');
      expect(service.pendingTrigger.value, isNotNull,
          reason: 'reading must not consume it');
    });

    test('returns null when nothing is pending', () async {
      final service = WakeWordService(invoker: (method, args) async => null);
      expect(await service.checkPendingLaunch(), isNull);
    });

    test('the same native trigger is only handled once (nonce dedupe)', () async {
      // At cold start the event arrives twice: the live onAssistTriggered
      // invokeMethod and the boot-time consume. Acting twice would open the
      // assistant overlay twice, so the nonce must collapse them.
      final calls = <String>[];
      final service = WakeWordService(
        invoker: (method, args) async {
          calls.add(method);
          if (method == 'consumePendingLaunch') {
            return <String, dynamic>{
              'source': 'assist',
              'command': '',
              'autoListen': true,
              'nonce': '1728000000000',
            };
          }
          return null;
        },
      );

      var notifications = 0;
      service.pendingTrigger.addListener(() => notifications++);

      final first = await service.checkPendingLaunch();
      final second = await service.checkPendingLaunch();

      expect(first, isNotNull);
      expect(second, isNotNull, reason: 'the value stays readable');
      expect(notifications, 1, reason: 'one trigger, one notification');
      expect(
        calls.where((m) => m == 'clearPendingLaunch').length,
        1,
        reason: 'the native slot is released exactly once, after handling',
      );
    });

    test('reading a pending launch clears the native slot explicitly', () async {
      // Regression: the slot used to be cleared on read in Kotlin, so an early
      // reader (background isolate, rebuilt shell) swallowed the launch and the
      // app stayed on Cockpit. Clearing must be an explicit, separate call.
      final calls = <String>[];
      final service = WakeWordService(
        invoker: (method, args) async {
          calls.add(method);
          return method == 'consumePendingLaunch'
              ? <String, dynamic>{'source': 'assist', 'nonce': '1'}
              : null;
        },
      );

      await service.checkPendingLaunch();

      expect(calls, contains('clearPendingLaunch'));
    });
  });
}
