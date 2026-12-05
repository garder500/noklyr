import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Brightness;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/minigames/mini_game_artifact_bundler.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/app_docs.dart';
import 'package:noklyr/data/services/game_net/game_web_host.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  group('AppArtifact model & normalization', () {
    test('normalizes nested paths and rejects traversal / empty / invalid chars', () {
      expect(AppArtifact.normalizeName(r'./sprites\hero.svg'), 'sprites/hero.svg');
      expect(AppArtifact.normalizeName('/levels/world-1.json'), 'levels/world-1.json');

      for (final bad in ['', '   ', '../secret.txt', 'sprites/../a.svg', r'bad path.svg', 'a//b.svg', '@global/a.svg']) {
        expect(
          () => AppArtifact.normalizeName(bad),
          throwsFormatException,
          reason: 'Should reject "$bad"',
        );
      }

      expect(AppArtifact.inferMimeType('hero.svg'), 'image/svg+xml');
      expect(AppArtifact.inferMimeType('levels/w1.json'), 'application/json');
      expect(AppArtifact.inferMimeType('styles.css'), 'text/css');
      expect(AppArtifact.inferMimeType('engine.js'), 'application/javascript');
      expect(AppArtifact.inferMimeType('README.md'), 'text/markdown');
      expect(AppArtifact.inferMimeType('tile.png'), 'image/png');
      expect(AppArtifact.inferIsBase64('image/svg+xml'), isFalse);
      expect(AppArtifact.inferIsBase64('image/png'), isTrue);
      expect(ArtifactScope.fromName('minigame'), ArtifactScope.game);
      expect(ArtifactScope.fromName('project'), ArtifactScope.project);
      expect(ArtifactScope.fromName('chat'), ArtifactScope.conversation);
      expect(ArtifactScope.fromName(null), ArtifactScope.global);
    });
  });

  group('ArtifactsRepository & MiniGamesRepository CRUD & cascades', () {
    test('manages global, game, project & conversation scopes with search and cascades', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final artifactsRepo = ArtifactsRepository(db);
      final cockpitRepo = CockpitRepository(database: db);
      final miniRepo = MiniGamesRepository(
        db,
        artifactsRepository: artifactsRepo,
      );

      final globalIcon = await artifactsRepo.upsertArtifact(
        scope: ArtifactScope.global,
        name: 'icons/shield.svg',
        title: 'Bouclier',
        description: 'Icône partagée SVG',
        content: '<svg viewBox="0 0 16 16"><path d="M8 1L2 4v5c0 4 6 6 6 6s6-2 6-6V4z"/></svg>',
      );
      expect(globalIcon.isGlobal, isTrue);
      expect(globalIcon.refUri, 'artifact:@global/icons/shield.svg');
      expect((await artifactsRepo.listGlobal()).single.id, globalIcon.id);

      final proj = await cockpitRepo.createProject(name: 'Ops Infra');
      await artifactsRepo.upsertArtifact(
        scope: ArtifactScope.project,
        scopeId: proj.id,
        name: 'docs/runbook.md',
        title: 'Runbook Prod',
        content: '# Procédure\nTout est OK.',
      );
      await artifactsRepo.upsertArtifact(
        scope: ArtifactScope.conversation,
        scopeId: 'conv-42',
        name: 'notes/summary.md',
        content: 'Résumé',
      );

      final filtered = await artifactsRepo.listAll(query: 'bouclier');
      expect(filtered.map((a) => a.name).toList(), ['icons/shield.svg']);

      // Deleting the project cascades project-scoped artifacts but keeps global ones.
      await cockpitRepo.deleteProject(proj.id);
      expect(await artifactsRepo.listForScope(ArtifactScope.project, proj.id), isEmpty);
      expect(await artifactsRepo.listGlobal(), hasLength(1));

      final game = await miniRepo.createGame(
        title: 'SVG Arena',
        description: 'Multi-arena with SVG assets',
        htmlCode: '<!doctype html><html><head></head><body><script>window.NoklyrGame?.saveScore(1)</script></body></html>',
      );

      final a1 = await miniRepo.upsertArtifact(
        gameId: game.id,
        name: './sprites/hero.svg',
        content: '<svg viewBox="0 0 32 32"><circle cx="16" cy="16" r="14"/></svg>',
      );
      expect(a1.scope, ArtifactScope.game);
      expect(a1.gameId, game.id);
      expect(a1.name, 'sprites/hero.svg');
      expect(a1.mimeType, 'image/svg+xml');
      expect(a1.isBase64, isFalse);
      expect(a1.sha256, hasLength(64));

      // Upserting same normalized name preserves artifact id & updates sha256.
      final a1Updated = await miniRepo.upsertArtifact(
        gameId: game.id,
        name: 'sprites/hero.svg',
        content: '<svg viewBox="0 0 64 64"><rect width="64" height="64"/></svg>',
      );
      expect(a1Updated.id, a1.id);
      expect(a1Updated.sha256, isNot(a1.sha256));

      await miniRepo.upsertArtifact(
        gameId: game.id,
        name: 'levels/world1.json',
        content: '{"waves":3}',
      );

      // 512 KB limit enforced.
      final oversized = 'a' * (MiniGamesRepository.maxArtifactBytes + 1);
      await expectLater(
        () => miniRepo.upsertArtifact(
          gameId: game.id,
          name: 'huge.txt',
          content: oversized,
        ),
        throwsFormatException,
      );

      final stats = await miniRepo.countArtifactsByGame();
      expect(stats[game.id]?.count, 2);
      expect(stats[game.id]?.totalBytes, greaterThan(20));

      final listed = await miniRepo.listArtifacts(game.id);
      expect(listed.map((a) => a.name).toList(), ['levels/world1.json', 'sprites/hero.svg']);

      expect(await miniRepo.deleteArtifact(game.id, 'levels/world1.json'), isTrue);
      expect(await miniRepo.deleteArtifact(game.id, 'missing.svg'), isFalse);

      await miniRepo.deleteGame(game.id);
      expect(await miniRepo.listArtifacts(game.id), isEmpty);
      expect(await artifactsRepo.listGlobal(), hasLength(1));
    });
  });

  group('MiniGameArtifactBundler & Host/Guest parity', () {
    test('inlines CSS/JS, resolves CSS url(), deduplicates img src, escapes </script>, and keeps Host/Guest bundleHash identical', () {
      const rawHtml = '''<!doctype html>
<html>
<head>
  <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
  <link rel="stylesheet" href="artifact:styles/game.css">
  <script src="artifact:scripts/logic.js"></script>
</head>
<body>
  <img id="hero" src="artifact:sprites/hero.svg">
  <img id="hero2" src="artifact:sprites/hero.svg">
  <img id="shield" src="artifact:@global/icons/shield.svg">
  <img id="ghost" src="artifact:sprites/missing.svg">
  <script>
    const pal = window.NoklyrAssets.json('shared/palette.json');
    window.NoklyrGame?.saveScore(0);
  </script>
</body>
</html>''';

      final now = DateTime.utc(2026);
      final artifacts = [
        AppArtifact(
          id: '1',
          scope: ArtifactScope.game,
          scopeId: 'g1',
          name: 'styles/game.css',
          mimeType: 'text/css',
          content: 'body { background: url("artifact:sprites/bg.svg"); padding-bottom: env(safe-area-inset-bottom); }',
          sizeBytes: 95,
          sha256: 'hash-css',
          createdAt: now,
          updatedAt: now,
        ),
        AppArtifact(
          id: '2',
          scope: ArtifactScope.game,
          scopeId: 'g1',
          name: 'scripts/logic.js',
          mimeType: 'application/javascript',
          content: 'var marker = "</script>"; window.logicLoaded = true;',
          sizeBytes: 49,
          sha256: 'hash-js',
          createdAt: now,
          updatedAt: now,
        ),
        AppArtifact(
          id: '3',
          scope: ArtifactScope.game,
          scopeId: 'g1',
          name: 'sprites/hero.svg',
          mimeType: 'image/svg+xml',
          content: '<svg><text>Hero</text></svg><script>alert(1)</script>',
          sizeBytes: 54,
          sha256: 'hash-hero',
          createdAt: now,
          updatedAt: now,
        ),
        AppArtifact(
          id: '4',
          scope: ArtifactScope.game,
          scopeId: 'g1',
          name: 'sprites/bg.svg',
          mimeType: 'image/svg+xml',
          content: '<svg><rect width="10" height="10"/></svg>',
          sizeBytes: 41,
          sha256: 'hash-bg',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final globals = [
        AppArtifact(
          id: 'g-shield',
          scope: ArtifactScope.global,
          name: 'icons/shield.svg',
          mimeType: 'image/svg+xml',
          content: '<svg><polygon points="8,1 15,8 8,15 1,8"/></svg>',
          sizeBytes: 50,
          sha256: 'hash-shield',
          createdAt: now,
          updatedAt: now,
        ),
        AppArtifact(
          id: 'g-palette',
          scope: ArtifactScope.global,
          name: 'shared/palette.json',
          mimeType: 'application/json',
          content: '{"accent":"#6384FF"}',
          sizeBytes: 20,
          sha256: 'hash-pal',
          createdAt: now,
          updatedAt: now,
        ),
        AppArtifact(
          id: 'g-unused',
          scope: ArtifactScope.global,
          name: 'heavy/unused.txt',
          mimeType: 'text/plain',
          content: 'X' * 4096,
          sizeBytes: 4096,
          sha256: 'hash-unused',
          createdAt: now,
          updatedAt: now,
        ),
        // Same name as local 'sprites/hero.svg': local must win!
        AppArtifact(
          id: 'g-override',
          scope: ArtifactScope.global,
          name: 'sprites/hero.svg',
          mimeType: 'image/svg+xml',
          content: '<svg><text>GlobalHeroShouldNotOverrideLocal</text></svg>',
          sizeBytes: 58,
          sha256: 'hash-global-hero',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final bundled = MiniGameArtifactBundler.bundle(
        rawHtml,
        artifacts,
        globalArtifacts: globals,
      );
      expect(bundled.missingReferences, ['sprites/missing.svg']);
      expect(bundled.includedGlobalCount, 2);
      expect(bundled.html, contains('<style data-noklyr-artifact="styles/game.css">'));
      expect(bundled.html, contains('url("data:image/svg+xml;base64,'));
      expect(bundled.html, contains('<script data-noklyr-artifact="scripts/logic.js">'));
      expect(bundled.html, contains(r'var marker = "<\/script>";'));
      expect(bundled.html, contains('data-noklyr-src="sprites/hero.svg"'));
      expect(bundled.html, contains('data-noklyr-src="@global/icons/shield.svg"'));
      expect(bundled.html, contains('"@global/shared/palette.json"'));
      expect(bundled.html, isNot(contains('heavy/unused.txt')));
      expect(bundled.html, isNot(contains('GlobalHeroShouldNotOverrideLocal')));
      expect(bundled.html, isNot(contains('<script>alert(1)</script>')));
      expect(bundled.html, contains('window.NoklyrAssets'));
      expect(bundled.html, contains(bundled.bundleHash));

      // Verify adding/removing unused global assets adds 0 bytes and keeps identical bundleHash.
      final bundledWithoutUnused = MiniGameArtifactBundler.bundle(
        rawHtml,
        artifacts,
        globalArtifacts: globals.take(2).toList(),
      );
      expect(bundled.totalBytes, bundledWithoutUnused.totalBytes);
      expect(bundled.bundleHash, bundledWithoutUnused.bundleHash);

      // Verify Host (MiniGameBridgeInjector) and Guest (GameWebHost) emit identical NOKLYR_BUNDLE_HASH
      // even though the host strips viewport-fit=cover / env(safe-area-inset-*).
      final game = MiniGame(
        id: 'g1',
        title: 'Bundled Quest',
        description: 'SVG Test',
        htmlCode: rawHtml,
        configJson: '{"speed":2,"map":"arena"}',
        createdAt: now,
        updatedAt: now,
      );
      final ai = MiniGameAiBridge(
        endpointsProvider: () => const [],
        selectedEndpointProvider: () => null,
      );
      final hostHtml = MiniGameBridgeInjector.inject(
        game,
        brightness: Brightness.dark,
        aiBridge: ai,
        artifacts: artifacts,
        globalArtifacts: globals,
      );
      final guestHtml = GameWebHost(
        game: game,
        token: 'tok123',
        brightness: Brightness.dark,
        artifacts: artifacts,
        globalArtifacts: globals,
      ).buildPage();

      expect(hostHtml, contains('var HASH = ${jsonEncode(bundled.bundleHash)}'));
      expect(guestHtml, contains('var HASH = ${jsonEncode(bundled.bundleHash)}'));
      expect(hostHtml, contains('window.NOKLYR_BUNDLE_HASH = HASH'));
      expect(guestHtml, contains('window.NOKLYR_BUNDLE_HASH = HASH'));
      // Host neutralizes safe-area inside the inlined CSS artifact too.
      expect(hostHtml, isNot(contains('env(safe-area-inset-bottom)')));
      expect(hostHtml, isNot(contains('viewport-fit=cover')));
      // Guest receives host game config & asset manifest.
      expect(guestHtml, contains('{"speed":2,"map":"arena"}'));
      expect(guestHtml, contains('window.NoklyrAssets'));
    });

    test('zero-artifact game adds 0 bytes even when many global artifacts exist', () {
      const simpleHtml = '<!doctype html><html><head></head><body>Hi</body></html>';
      final now = DateTime.utc(2026);
      final globals = [
        AppArtifact(
          id: 'g1',
          scope: ArtifactScope.global,
          name: 'big/doc.md',
          mimeType: 'text/markdown',
          content: 'hello ' * 500,
          sizeBytes: 3000,
          sha256: 's',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final res = MiniGameArtifactBundler.bundle(
        simpleHtml,
        const [],
        globalArtifacts: globals,
      );
      expect(res.includedGlobalCount, 0);
      expect(res.html, simpleHtml);
      expect(res.totalBytes, utf8.encode(simpleHtml).length);
    });

    test('GameWebHost serves local and @global artifacts over /artifacts/... with token guards', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);

      final now = DateTime.utc(2026);
      final game = MiniGame(
        id: 'g-http',
        title: 'HTTP Assets',
        description: 'Test',
        htmlCode: '<!doctype html><html><head></head><body></body></html>',
        createdAt: now,
        updatedAt: now,
      );
      final artifacts = [
        AppArtifact(
          id: 'a1',
          scope: ArtifactScope.game,
          scopeId: game.id,
          name: 'sprites/hero.svg',
          mimeType: 'image/svg+xml',
          content: '<svg id="h"/>',
          sizeBytes: 12,
          sha256: 'abc',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final globalArtifacts = [
        AppArtifact(
          id: 'g1',
          scope: ArtifactScope.global,
          name: 'icons/badge.svg',
          mimeType: 'image/svg+xml',
          content: '<svg id="global-badge"/>',
          sizeBytes: 24,
          sha256: 'def',
          createdAt: now,
          updatedAt: now,
        ),
      ];
      final webHost = GameWebHost(
        game: game,
        token: 'secret-token',
        brightness: Brightness.dark,
        artifacts: artifacts,
        globalArtifacts: globalArtifacts,
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen(webHost.handle);

      final base = 'http://127.0.0.1:${server.port}';
      final okResp = await http.get(
        Uri.parse('$base/artifacts/sprites/hero.svg?t=secret-token'),
      );
      expect(okResp.statusCode, 200);
      expect(okResp.headers['content-type'], contains('image/svg+xml'));
      expect(okResp.body, '<svg id="h"/>');

      final globalExplicitResp = await http.get(
        Uri.parse('$base/artifacts/@global/icons/badge.svg?t=secret-token'),
      );
      expect(globalExplicitResp.statusCode, 200);
      expect(globalExplicitResp.body, '<svg id="global-badge"/>');

      final badTok = await http.get(
        Uri.parse('$base/artifacts/sprites/hero.svg?t=wrong'),
      );
      expect(badTok.statusCode, 403);

      final missingResp = await http.get(
        Uri.parse('$base/artifacts/sprites/unknown.svg?t=secret-token'),
      );
      expect(missingResp.statusCode, 404);
    });
  });

  group('LocalToolsRegistry noklyr_artifacts, noklyr_minigame_artifacts & Code Mode', () {
    test('supports global & project noklyr_artifacts plus game-scoped artifacts and Code Mode bindings', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final artifactsRepo = ArtifactsRepository(db);
      final cockpitRepo = CockpitRepository(database: db);
      final repo = MiniGamesRepository(db, artifactsRepository: artifactsRepo);
      final registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: AgentRepository(database: db),
        cockpitRepository: cockpitRepo,
        miniGamesRepository: repo,
        artifactsRepository: artifactsRepo,
      );
      final ep = AgentEndpoint(
        id: 'ep',
        label: 'Test',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        createdAt: DateTime(2026),
      );
      final tools = await registry.buildToolCatalog(ep);
      final toolNames = tools.map((t) => t.name).toSet();
      expect(toolNames, containsAll(['noklyr_artifacts', 'noklyr_minigame_artifacts']));

      final bindings = CodeModeCatalog.buildBindings(tools);
      expect(
        bindings.map((b) => b.sdkPath),
        containsAll(['noklyr.artifacts.manage', 'noklyr.minigames.artifacts']),
      );

      HarnessToolDefinition toolNamed(String name) =>
          tools.firstWhere((t) => t.name == name);

      // Global artifact lifecycle: upsert, list, read, patch, delete.
      final globalUpserted = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_artifacts'), {
          'action': 'upsert',
          'name': 'reports/deploy.md',
          'title': 'Deploy Check',
          'content': '# Deploy\nStatus: pending',
        }),
      ) as Map<String, dynamic>;
      expect(globalUpserted['status'], 'upserted');
      expect(globalUpserted['artifact']['scope'], 'global');
      expect(globalUpserted['artifact']['ref'], 'artifact:@global/reports/deploy.md');

      final globalPatched = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_artifacts'), {
          'action': 'patch',
          'name': 'reports/deploy.md',
          'search': 'Status: pending',
          'replace': 'Status: green',
        }),
      ) as Map<String, dynamic>;
      expect(globalPatched['status'], 'patched');

      final globalRead = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_artifacts'), {
          'action': 'read',
          'name': 'reports/deploy.md',
        }),
      ) as Map<String, dynamic>;
      expect(globalRead['content'], contains('Status: green'));
      expect(globalRead['title'], 'Deploy Check');

      // Project-scoped artifact resolved by project name.
      await cockpitRepo.createProject(name: 'Relay');
      final projUpserted = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_artifacts'), {
          'action': 'upsert',
          'scope': 'project',
          'scope_id': 'Relay',
          'name': 'arch.svg',
          'content': '<svg/>',
        }),
      ) as Map<String, dynamic>;
      expect(projUpserted['status'], 'upserted');
      expect(projUpserted['artifact']['scope'], 'project');

      final allList = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_artifacts'), {
          'action': 'list',
          'all_scopes': true,
        }),
      ) as Map<String, dynamic>;
      expect(allList['artifacts_count'], 2);

      // Mini-Game referencing global artifact reports included_global_artifacts.
      await registry.executeTool(toolNamed('noklyr_artifacts'), {
        'action': 'upsert',
        'name': 'icons/star.svg',
        'content': '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="5"/></svg>',
      });

      final createdOut = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_create_minigame'), {
          'title': 'Dungeon SVG',
          'description': 'SVG Dungeon Crawler',
          'html_code': '''<!doctype html><html><head></head><body>
<img src="artifact:sprites/knight.svg">
<img src="artifact:@global/icons/star.svg">
<script>window.NoklyrGame?.saveScore(0);</script>
</body></html>''',
          'artifacts': [
            {
              'name': 'sprites/knight.svg',
              'content': '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="8" fill="#6384FF"/></svg>',
            },
          ],
        }),
      ) as Map<String, dynamic>;
      expect(createdOut['status'], 'created');
      expect(createdOut['artifacts_count'], 1);
      expect(createdOut['included_global_artifacts'], 1);
      expect(createdOut['estimated_bundle_bytes'], greaterThan(100));
      expect(createdOut['missing_artifact_refs'], isNull);

      final listed = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_list_minigames'), {}),
      ) as List;
      final row = listed.cast<Map<String, dynamic>>().firstWhere(
        (g) => g['title'] == 'Dungeon SVG',
      );
      expect(row['artifacts_count'], 1);

      final readGame = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_read_minigame'), {
          'id_or_title': 'Dungeon SVG',
          'include_html': false,
        }),
      ) as Map<String, dynamic>;
      expect(readGame['artifacts_count'], 1);
      expect((readGame['artifacts'] as List).single['name'], 'sprites/knight.svg');

      final upserted = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_minigame_artifacts'), {
          'id_or_title': 'Dungeon SVG',
          'action': 'upsert',
          'name': 'levels/floor1.json',
          'content': '{\n  "boss": "Slime",\n  "hp": 100\n}',
        }),
      ) as Map<String, dynamic>;
      expect(upserted['status'], 'upserted');
      expect(upserted['artifacts_count'], 2);

      final patched = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_minigame_artifacts'), {
          'id_or_title': 'Dungeon SVG',
          'action': 'patch',
          'name': 'levels/floor1.json',
          'search': '"hp": 100',
          'replace': '"hp": 250',
        }),
      ) as Map<String, dynamic>;
      expect(patched['status'], 'patched');

      final readArt = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_minigame_artifacts'), {
          'id_or_title': 'Dungeon SVG',
          'action': 'read',
          'name': 'levels/floor1.json',
        }),
      ) as Map<String, dynamic>;
      expect(readArt['content'], contains('"hp": 250'));

      final deleted = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_minigame_artifacts'), {
          'id_or_title': 'Dungeon SVG',
          'action': 'delete',
          'name': 'levels/floor1.json',
        }),
      ) as Map<String, dynamic>;
      expect(deleted['status'], 'deleted');
      expect(deleted['artifacts_count'], 1);

      final delGlobal = jsonDecode(
        await registry.executeTool(toolNamed('noklyr_artifacts'), {
          'action': 'delete',
          'name': 'reports/deploy.md',
        }),
      ) as Map<String, dynamic>;
      expect(delGlobal['status'], 'deleted');

      final docs = AppDocs.search('artifact');
      expect(docs, contains('noklyr_artifacts'));
      expect(docs, contains('noklyr_minigame_artifacts'));
      expect(docs, contains('NoklyrAssets'));
    });
  });
}
