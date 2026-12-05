import 'dart:convert';
import 'dart:ui' show Brightness;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/minigames/mini_game_generator_service.dart';
import 'package:noklyr/data/minigames/mini_game_validator.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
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

    test('MiniGameBridgeInjector neutralizes double safe-area insets by default', () {
      final bridge = MiniGameAiBridge(
        endpointsProvider: () => const [],
        selectedEndpointProvider: () => null,
      );
      final game = MiniGame(
        id: 'g-safe',
        title: 'Safe Test',
        description: 'Desc',
        htmlCode: '''<!doctype html><html><head>
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<style>
  nav { padding-bottom: env(safe-area-inset-bottom); margin-top: env(safe-area-inset-top, var(--t, 4px)); }
  .bar { height: calc(56px + env(safe-area-inset-bottom, 12px)); padding-left: env(safe-area-inset-left); }
</style>
</head><body></body></html>''',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final neutralized = MiniGameBridgeInjector.inject(
        game,
        brightness: Brightness.dark,
        aiBridge: bridge,
      );
      expect(neutralized, isNot(contains('viewport-fit=cover')));
      expect(neutralized, isNot(contains('safe-area-inset-')));
      expect(neutralized, contains('padding-bottom: 0px; margin-top: 0px;'));
      expect(neutralized, contains('height: calc(56px + 0px); padding-left: 0px;'));

      final preserved = MiniGameBridgeInjector.inject(
        game,
        brightness: Brightness.dark,
        aiBridge: bridge,
        neutralizeSafeAreaInsets: false,
      );
      expect(preserved, contains('viewport-fit=cover'));
      expect(preserved, contains('env(safe-area-inset-bottom)'));
    });

    test('Validator accepts multiplayer/config/match hooks without requiring saveScore', () {
      const multiHtml = '<!doctype html><html><head></head><body><script>window.NoklyrMultiplayer?.send({});</script></body></html>';
      final multiReport = MiniGameValidator.validateAndRepair(multiHtml, category: 'game');
      expect(multiReport.valid, isTrue);

      const matchHtml = '<!doctype html><html><head></head><body><script>window.NoklyrGame?.matches?.create({});</script></body></html>';
      final matchReport = MiniGameValidator.validateAndRepair(matchHtml, category: 'game');
      expect(matchReport.valid, isTrue);
    });

    test('MiniGamesRepository supports rich configJson and multiple matches with cascade delete', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final repo = MiniGamesRepository(db);

      final created = await repo.createGame(
        title: 'Donjon Campagne',
        description: 'RPG tactique',
        htmlCode: '<!doctype html><html><head></head><body><script>window.NoklyrGame?.saveMatch({});</script></body></html>',
        configJson: '{"difficulty":"hard","maxPlayers":4}',
      );
      expect(created.configJson, '{"difficulty":"hard","maxPlayers":4}');

      await repo.updateConfig(created.id, '{"difficulty":"nightmare"}');
      expect((await repo.findByIdOrTitle(created.id))?.configJson, '{"difficulty":"nightmare"}');

      final m1 = await repo.createMatch(
        gameId: created.id,
        name: 'Aventure Solo',
        configJson: '{"mode":"solo"}',
        stateJson: '{"floor":3}',
        summary: 'Étage 3',
        score: 120,
      );
      final m2 = await repo.createMatch(
        gameId: created.id,
        name: 'Soirée Multi',
        status: 'finished',
        summary: 'Victoire',
        score: 500,
      );
      expect(await repo.countMatchesByGame(), {created.id: 2});
      final matches = await repo.listMatches(created.id);
      expect(matches.map((m) => m.id).toSet(), {m1.id, m2.id});

      final m1Updated = await repo.updateMatch(m1.copyWith(stateJson: '{"floor":4}', summary: 'Étage 4'));
      expect((await repo.getMatch(m1.id))?.stateJson, '{"floor":4}');
      expect(m1Updated.summary, 'Étage 4');

      final ai = MiniGameAiBridge(
        endpointsProvider: () => [localEp],
        selectedEndpointProvider: () => localEp,
      );
      final injected = MiniGameBridgeInjector.inject(
        (await repo.findByIdOrTitle(created.id))!,
        brightness: Brightness.dark,
        aiBridge: ai,
        activeMatch: m1Updated,
        matches: [m1Updated, m2],
      );
      expect(injected, contains('window.NOKLYR_GAME_CONFIG = {"difficulty":"nightmare"}'));
      expect(injected, contains('window.NOKLYR_ACTIVE_MATCH'));
      expect(injected, contains('"floor":4'));
      expect(injected, contains('window.NOKLYR_MATCHES'));

      await repo.deleteMatch(m2.id);
      expect(await repo.countMatchesByGame(), {created.id: 1});

      await repo.deleteGame(created.id);
      expect(await repo.listMatches(created.id), isEmpty);
    });

    test('LocalToolsRegistry exposes read, patch (atomic + guards), matches & Code Mode routes', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final miniRepo = MiniGamesRepository(db);
      final registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: AgentRepository(database: db),
        miniGamesRepository: miniRepo,
      );
      final ep = AgentEndpoint(
        id: 'ep',
        label: 'A',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        createdAt: DateTime(2026),
      );
      final tools = await registry.buildToolCatalog(ep);
      final names = tools.map((t) => t.name).toSet();
      expect(names, containsAll([
        'noklyr_list_minigames',
        'noklyr_read_minigame',
        'noklyr_create_minigame',
        'noklyr_patch_minigame',
        'noklyr_update_minigame',
        'noklyr_delete_minigame',
        'noklyr_minigame_matches',
      ]));

      final bindings = CodeModeCatalog.buildBindings(tools);
      expect(
        bindings.map((b) => b.sdkPath),
        containsAll(['noklyr.minigames.read', 'noklyr.minigames.patch', 'noklyr.minigames.matches']),
      );

      HarnessToolDefinition toolNamed(String n) => tools.firstWhere((t) => t.name == n);

      final createRes = jsonDecode(await registry.executeTool(toolNamed('noklyr_create_minigame'), {
        'title': 'Loup-Garou',
        'description': 'Jeu de rôles multi',
        'config_json': {'roles': ['loup', 'voyante'], 'daySeconds': 90},
        'html_code': '<!doctype html>\n<html><head></head><body>\n<h1>V1</h1>\n<button>Action</button>\n<button>Action</button>\n<script>window.NoklyrMultiplayer?.send({});</script>\n</body></html>',
      })) as Map<String, dynamic>;
      expect(createRes['status'], 'created');

      // Locate with search, then read the surrounding line slice cleanly
      final searchRes = jsonDecode(await registry.executeTool(toolNamed('noklyr_read_minigame'), {
        'id_or_title': 'Loup-Garou',
        'include_html': false,
        'search': 'V1',
      })) as Map<String, dynamic>;
      final hitLine = ((searchRes['search_hits'] as List).single as Map)['line'] as int;

      final readRes = jsonDecode(await registry.executeTool(toolNamed('noklyr_read_minigame'), {
        'id_or_title': 'Loup-Garou',
        'start_line': hitLine - 1,
        'end_line': hitLine + 1,
      })) as Map<String, dynamic>;
      expect(readRes['start_line'], hitLine - 1);
      expect(readRes['end_line'], hitLine + 1);
      expect(readRes['html_code'], contains('<h1>V1</h1>'));

      // Ambiguous patch fails safely
      final ambRes = await registry.executeTool(toolNamed('noklyr_patch_minigame'), {
        'id_or_title': 'Loup-Garou',
        'search': '<button>Action</button>',
        'replace': '<button>Vote</button>',
      });
      expect(ambRes, contains('matched 2 occurrences'));

      // Multi-edit atomic patch + config update succeeds
      final patchRes = jsonDecode(await registry.executeTool(toolNamed('noklyr_patch_minigame'), {
        'id_or_title': 'Loup-Garou',
        'edits': [
          {'search': '<h1>V1</h1>', 'replace': '<h1>V2</h1>'},
          {'search': '<button>Action</button>', 'replace': '<button>Jouer</button>', 'replace_all': true},
        ],
        'config_json': '{"roles":["loup","voyante","sorciere"],"daySeconds":120}',
      })) as Map<String, dynamic>;
      expect(patchRes['status'], 'patched');
      expect(patchRes['applied_edits'], 2);

      // Manage multiple matches via tool
      final mCreate = jsonDecode(await registry.executeTool(toolNamed('noklyr_minigame_matches'), {
        'id_or_title': 'Loup-Garou',
        'action': 'create',
        'name': 'Soirée Vendredi',
        'state_json': {'night': 1, 'alive': 6},
        'summary': 'Nuit 1 · 6 joueurs',
        'score': 1,
      })) as Map<String, dynamic>;
      expect(mCreate['status'], 'created');
      final matchId = (mCreate['match'] as Map)['id'] as String;

      final listGames = jsonDecode(await registry.executeTool(toolNamed('noklyr_list_minigames'), {})) as List;
      final lg = listGames.firstWhere((e) => e['title'] == 'Loup-Garou') as Map;
      expect(lg['matches_count'], 1);
      expect(lg['has_config'], isTrue);

      final mUpdate = jsonDecode(await registry.executeTool(toolNamed('noklyr_minigame_matches'), {
        'id_or_title': 'Loup-Garou',
        'action': 'update',
        'match_id': matchId,
        'status': 'finished',
        'summary': 'Village gagnant',
      })) as Map<String, dynamic>;
      expect((mUpdate['match'] as Map)['status'], 'finished');

      final mList = jsonDecode(await registry.executeTool(toolNamed('noklyr_minigame_matches'), {
        'id_or_title': 'Loup-Garou',
        'action': 'list',
      })) as List;
      expect(mList, hasLength(1));

      final mDel = jsonDecode(await registry.executeTool(toolNamed('noklyr_minigame_matches'), {
        'id_or_title': 'Loup-Garou',
        'action': 'delete',
        'match_id': matchId,
      })) as Map<String, dynamic>;
      expect(mDel['status'], 'deleted');
    });
  });
}
