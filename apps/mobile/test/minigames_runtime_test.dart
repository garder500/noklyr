import 'dart:ui' show Brightness;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/minigames/mini_game_generator_service.dart';
import 'package:noklyr/data/minigames/mini_game_validator.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  final localEp = AgentEndpoint(
    id: 'local-1',
    label: 'Gemma On-Device',
    baseUrl: 'aicore',
    kind: AgentBackendKind.localOnDevice,
    createdAt: DateTime(2026),
  );
  final remoteEp = AgentEndpoint(
    id: 'remote-1',
    label: 'DeepSeek Remote',
    baseUrl: 'https://api.deepseek.com',
    kind: AgentBackendKind.openAiCompatible,
    model: 'deepseek-chat',
    createdAt: DateTime(2026),
  );

  group('Lot 4 MiniGameValidator & MiniGameGeneratorService', () {
    test('extracts HTML, injects mobile CSS/viewport, flags CDN & missing Top Score', () {
      expect(MiniGameValidator.extractHtml('plain text no tags'), isNull);

      const raw = '''
```html
<!doctype html>
<html>
<head><script src="https://cdn.example.com/lib.js"></script></head>
<body><button>Play</button></body>
</html>
```
''';
      final extracted = MiniGameValidator.extractHtml(raw);
      expect(extracted, isNotNull);

      final gameReport = MiniGameValidator.validateAndRepair(
        extracted!,
        category: 'game',
      );
      expect(gameReport.valid, isFalse);
      expect(gameReport.missingItems, contains('top_score_persistence'));
      expect(gameReport.warnings, contains('external_cdn_dependency'));
      expect(gameReport.repairedHtml, contains('viewport-fit=cover'));
      expect(gameReport.repairedHtml, contains('100dvh'));
      expect(gameReport.repairedHtml, contains('touch-action: manipulation'));

      final appReport = MiniGameValidator.validateAndRepair(
        extracted,
        category: 'app',
      );
      expect(appReport.valid, isTrue);
      expect(appReport.missingItems, isEmpty);
    });

    test('MiniGameGeneratorService runs automatic 1-pass Top Score repair when omitted', () async {
      final calls = <String>[];
      final gen = MiniGameGeneratorService(
        invoker: (ep, system, user, maxTokens) async {
          calls.add(user);
          if (calls.length == 1) {
            return '<!doctype html><html><head></head><body><div>Game without score hook</div></body></html>';
          }
          return '''
<!doctype html>
<html><head></head><body>
<div>SCORE <span id="s">0</span> TOP <span id="b">0</span></div>
<script>
const best = window.NOKLYR_HIGH_SCORE || 0;
window.NoklyrGame?.reportScore(10);
window.NoklyrGame?.saveScore(10);
</script>
</body></html>
''';
        },
      );

      final prompt = MiniGameGeneratorService.buildGeneratePrompt(
        title: 'Donjon IA',
        description: 'RPG tour par tour',
        category: 'game',
      );
      expect(prompt, contains('100dvh'));
      expect(prompt, contains('window.GameAI'));
      expect(prompt, contains('window.NoklyrGame?.saveScore'));

      final outcome = await gen.generateGame(
        endpoint: remoteEp,
        title: 'Donjon IA',
        description: 'RPG tour par tour',
        category: 'game',
      );
      expect(calls, hasLength(2));
      expect(outcome.repairedTopScore, isTrue);
      expect(outcome.report.valid, isTrue);
      expect(outcome.htmlCode, contains('saveScore('));
      expect(outcome.htmlCode, contains('viewport-fit=cover'));
    });
  });

  group('Lot 4 MiniGameAiBridge (Local-First routing, fallbacks & budgets)', () {
    test('routes Local-First then falls back to Remote on error/timeout', () async {
      final invoked = <String>[];
      var failLocal = false;

      final bridge = MiniGameAiBridge(
        endpointsProvider: () => [remoteEp, localEp],
        selectedEndpointProvider: () => remoteEp,
        invoker: (ep, sys, prompt, maxTokens) async {
          invoked.add(ep.id);
          if (ep.id == localEp.id && failLocal) {
            throw StateError('Local NPU busy');
          }
          if (prompt.contains('json-test')) {
            return '```json\n{"enemy":"Golem","hp":42}\n```';
          }
          return 'Attack incoming from ${ep.label}!';
        },
      );

      // 1. Both available -> Local wins despite Remote being selected in Agent tab
      final resLocal = await bridge.handleRequest({
        'kind': 'ask',
        'prompt': 'taunt',
      });
      expect(resLocal['ok'], isTrue);
      expect(resLocal['engine'], 'local');
      expect(invoked, [localEp.id]);

      // 2. Local fails -> automatic fallback to Remote
      failLocal = true;
      invoked.clear();
      final resFallback = await bridge.handleRequest({
        'kind': 'askJson',
        'prompt': 'json-test',
        'fallback': {'enemy': 'Slime', 'hp': 10},
      });
      expect(invoked, [localEp.id, remoteEp.id]);
      expect(resFallback['ok'], isTrue);
      expect(resFallback['engine'], 'remote');
      expect((resFallback['data'] as Map)['enemy'], 'Golem');

      // 3. localOnly blocks Remote fallback and returns safe offline fallback
      bridge.setPreference(MiniGameAiPreference.localOnly);
      invoked.clear();
      final resOffline = await bridge.handleRequest({
        'kind': 'askJson',
        'prompt': 'json-test',
        'fallback': {'enemy': 'Rat', 'hp': 5},
      });
      expect(invoked, [localEp.id]);
      expect(resOffline['ok'], isFalse);
      expect(resOffline['engine'], 'fallback');
      expect((resOffline['data'] as Map)['enemy'], 'Rat');
    });

    test('enforces per-minute and per-session rate caps gracefully', () async {
      final bridge = MiniGameAiBridge(
        endpointsProvider: () => [localEp],
        selectedEndpointProvider: () => localEp,
        maxPerMinute: 2,
        maxPerSession: 3,
        invoker: (ep, sys, prompt, maxTokens) async => 'ok',
      );

      expect((await bridge.handleRequest({'kind': 'ask', 'prompt': '1'}))['ok'], isTrue);
      expect((await bridge.handleRequest({'kind': 'ask', 'prompt': '2'}))['ok'], isTrue);

      final throttled = await bridge.handleRequest({
        'kind': 'ask',
        'prompt': '3',
        'fallback': 'offline-reply',
      });
      expect(throttled['ok'], isFalse);
      expect(throttled['text'], 'offline-reply');
      expect(throttled['error'], contains('max 2/min'));
    });

    test('enforces timeout cleanly and returns fallback', () async {
      final bridge = MiniGameAiBridge(
        endpointsProvider: () => [localEp],
        selectedEndpointProvider: () => localEp,
        timeout: const Duration(milliseconds: 20),
        invoker: (ep, sys, prompt, maxTokens) async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return 'late';
        },
      );

      final res = await bridge.handleRequest({
        'kind': 'ask',
        'prompt': 'slow',
        'fallback': 'cached-hint',
      });
      expect(res['ok'], isFalse);
      expect(res['engine'], 'fallback');
      expect(res['text'], 'cached-hint');
    });
  });

  group('Lot 4 Repository Top Score Reset & Theme/Bridge Injector', () {
    test('MiniGamesRepository.resetHighScore clears saved record cleanly', () async {
      final db = NoklyrDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = MiniGamesRepository(db);

      final created = await repo.createGame(
        title: 'Test Runner',
        description: 'Score persistence check',
        htmlCode: '<!doctype html><html><head></head><body></body></html>',
      );
      await repo.updateHighScore(created.id, 420);
      expect((await repo.findByIdOrTitle(created.id))?.highScore, 420);

      await repo.resetHighScore(created.id);
      expect((await repo.findByIdOrTitle(created.id))?.highScore, 0);
    });

    test('MiniGameBridgeInjector injects Dark/Light CSS tokens, GameAI, and HighScore sync', () {
      final bridge = MiniGameAiBridge(
        endpointsProvider: () => [localEp],
        selectedEndpointProvider: () => localEp,
      );
      final game = MiniGame(
        id: 'g-1',
        title: 'Test Game',
        description: 'Desc',
        htmlCode: '<!doctype html><html><head></head><body></body></html>',
        highScore: 99,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final darkHtml = MiniGameBridgeInjector.inject(
        game,
        brightness: Brightness.dark,
        aiBridge: bridge,
      );
      expect(darkHtml, contains('--noklyr-bg: #0A0B0E'));
      expect(darkHtml, contains('window.NOKLYR_HIGH_SCORE = 99'));
      expect(darkHtml, contains('window.GameAI'));
      expect(darkHtml, contains('window.__noklyrSyncHighScore'));

      final lightHtml = MiniGameBridgeInjector.inject(
        game,
        brightness: Brightness.light,
        aiBridge: bridge,
      );
      expect(lightHtml, contains('--noklyr-bg: #F7F8FA'));
      expect(lightHtml, contains('window.NOKLYR_THEME = "light"'));
    });
  });
}
