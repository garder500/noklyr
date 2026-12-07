import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Turns `external_mcp_servers_table` back into its pre-v21 shape.
///
/// Every legacy simulation below starts from a freshly created (v21) database
/// and then walks the schema back to an older version. The v20->v21 upgrade
/// adds the OAuth columns, so a simulation that leaves them in place would hit
/// `SqliteException(1): duplicate column name` inside `onUpgrade`.
Future<void> _dropOauthColumns(NoklyrDatabase db) async {
  for (final column in const [
    'oauth_client_id',
    'oauth_client_secret',
    'oauth_token_endpoint',
    'oauth_resource',
    'oauth_scopes',
    'oauth_access_token',
    'oauth_refresh_token',
    'oauth_expires_at',
    'oauth_connected_at',
  ]) {
    await db.customStatement(
      'ALTER TABLE external_mcp_servers_table DROP COLUMN $column',
    );
  }
  await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_endpoint_id');
  await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_model');
  await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN enable_visual_preview');
  await db.customStatement('ALTER TABLE mini_games_table DROP COLUMN config_json');
  await db.customStatement('DROP TABLE IF EXISTS mini_game_matches_table');
  await db.customStatement('DROP TABLE IF EXISTS artifacts_table');
  await db.customStatement('DROP TABLE IF EXISTS offline_map_routes_table');
}

/// Turns the SSH nodes table back into its pre-v27 shape and removes the v27
/// tables, so a legacy simulation does not hit `SqliteException(1): duplicate
/// column name` inside `onUpgrade`.
Future<void> _dropV27(NoklyrDatabase db) async {
  for (final column in const [
    'group_id',
    'jump_chain_node_ids_json',
    'proxy_json',
    'forwards_json',
    'env_json',
    'start_command',
    'term_type',
    'keep_alive_seconds',
    'connect_timeout_seconds',
    'agent_forwarding',
    'extra_password',
  ]) {
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN $column');
  }
  await db.customStatement('DROP TABLE IF EXISTS ssh_groups_table');
  await db.customStatement('DROP TABLE IF EXISTS plan_questions_table');
}

/// Drops the v28 column added on agent_endpoints_table.
Future<void> _dropV28(NoklyrDatabase db) async {
  await db.customStatement(
    'ALTER TABLE agent_endpoints_table DROP COLUMN enable_tools',
  );
}

void main() {
  test('v12 -> v18 adds v13..v18 columns on agent & ssh tables, keeps data', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig');
    final file = File('${dir.path}/db.sqlite');

    // 1) Create a DB, then turn it back into a v12 schema with data.
    var db = NoklyrDatabase(NativeDatabase(file));
    var repo = AgentRepository(database: db);
    final nodesRepo = NodesRepository(database: db);
    final ep = await repo.createEndpoint(
      label: 'E', baseUrl: 'https://x', kind: AgentBackendKind.openAiCompatible);
    final node = await nodesRepo.createNode(
      label: 'vps',
      host: '10.0.0.1',
      username: 'root',
      authKind: SshAuthKind.password,
    );
    final conv = await repo.createConversation(endpointId: ep.id, title: 't');
    await repo.saveMessage(
        endpointId: ep.id, conversationId: conv.id,
        role: AgentMessageRole.user, content: 'hello');
    await db.customStatement('ALTER TABLE agent_messages_table DROP COLUMN step_id');
    await db.customStatement('ALTER TABLE agent_messages_table DROP COLUMN reasoning_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN context_window');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN tool_calling_mode');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN auto_compact_enabled');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN auto_compact_threshold_percent');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN response_style');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN compaction_model');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN extra_headers_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN provider_order_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN project_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN access_mode');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN jump_host_node_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN tunnel_remote_port');
    await db.customStatement('ALTER TABLE ssh_keys_table DROP COLUMN passphrase');
    await _dropOauthColumns(db);
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 12');
    await db.close();

    // 2) Reopen: onUpgrade(12 -> 17) must add all v13..v17 columns.
    db = NoklyrDatabase(NativeDatabase(file));
    repo = AgentRepository(database: db);
    final nodesAfter = await NodesRepository(database: db).listNodes();
    expect(nodesAfter.single.id, node.id);
    expect(nodesAfter.single.accessMode, SshAccessMode.direct);
    expect(nodesAfter.single.jumpHostNodeId, isNull);
    expect(nodesAfter.single.tunnelRemotePort, isNull);
    final msgs = await repo.listMessages(conv.id);
    expect(msgs.single.content, 'hello');
    expect(msgs.single.stepId, isNull);
    final saved = await repo.saveMessage(
        endpointId: ep.id, conversationId: conv.id,
        role: AgentMessageRole.tool, content: 't', stepId: 's1',
        reasoningJson: '{"field":"reasoning_content","text":"r"}');
    final back = (await repo.listMessages(conv.id)).last;
    expect(back.id, saved.id);
    expect(back.stepId, 's1');
    expect(back.reasoningJson, contains('reasoning_content'));
    final e2 = (await repo.listEndpoints()).single;
    expect(e2.contextWindow, isNull);
    expect(e2.toolCallingMode, ToolCallingMode.code);
    expect(e2.autoCompactEnabled, isTrue);
    expect(e2.autoCompactThresholdPercent, 80);
    expect(e2.responseStyle, ResponseStyle.concise);
    expect(e2.compactionModel, isNull);
    await repo.updateEndpoint(
      e2.copyWith(
        contextWindow: 64000,
        toolCallingMode: ToolCallingMode.classic,
        autoCompactEnabled: false,
        autoCompactThresholdPercent: 25,
        responseStyle: ResponseStyle.detailed,
        compactionModel: 'deepseek-chat',
      ),
    );
    final e3 = (await repo.listEndpoints()).single;
    expect(e3.contextWindow, 64000);
    expect(e3.toolCallingMode, ToolCallingMode.classic);
    expect(e3.autoCompactEnabled, isFalse);
    expect(e3.autoCompactThresholdPercent, 25);
    expect(e3.responseStyle, ResponseStyle.detailed);
    expect(e3.compactionModel, 'deepseek-chat');

    // v18: SSH key passphrase column exists on a migrated (not fresh) DB.
    final nodesRepo2 = NodesRepository(database: db);
    final migratedKey = await nodesRepo2.saveKey(
      label: 'encrypted',
      algorithm: 'ed25519',
      privateKeyPem: '-----BEGIN OPENSSH PRIVATE KEY-----\nx\n-----END OPENSSH PRIVATE KEY-----',
      passphrase: 'noklyr-test',
    );
    expect((await nodesRepo2.getKey(migratedKey.id))!.passphrase, 'noklyr-test');
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v13 -> v16 adds toolCallingMode, autoCompact, responseStyle and compactionModel defaults', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v13');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    var repo = AgentRepository(database: db);
    final ep = await repo.createEndpoint(
      label: 'E13', baseUrl: 'https://x', kind: AgentBackendKind.anthropic);
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN tool_calling_mode');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN auto_compact_enabled');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN auto_compact_threshold_percent');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN response_style');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN compaction_model');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN extra_headers_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN provider_order_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN project_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN access_mode');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN jump_host_node_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN tunnel_remote_port');
    await db.customStatement('ALTER TABLE ssh_keys_table DROP COLUMN passphrase');
    await _dropOauthColumns(db);
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 13');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    repo = AgentRepository(database: db);
    final loaded = (await repo.listEndpoints()).single;
    expect(loaded.id, ep.id);
    expect(loaded.toolCallingMode, ToolCallingMode.code);
    expect(loaded.autoCompactEnabled, isTrue);
    expect(loaded.autoCompactThresholdPercent, 80);
    expect(loaded.responseStyle, ResponseStyle.concise);
    expect(loaded.compactionModel, isNull);
    await repo.updateEndpoint(loaded.copyWith(toolCallingMode: ToolCallingMode.classic));
    expect((await repo.listEndpoints()).single.toolCallingMode, ToolCallingMode.classic);
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v14 -> v16 adds autoCompact, responseStyle and compactionModel', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v14');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    var repo = AgentRepository(database: db);
    final ep = await repo.createEndpoint(
      label: 'E14', baseUrl: 'https://x', kind: AgentBackendKind.openAiCompatible);
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN auto_compact_enabled');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN auto_compact_threshold_percent');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN response_style');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN compaction_model');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN extra_headers_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN provider_order_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN project_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN access_mode');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN jump_host_node_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN tunnel_remote_port');
    await db.customStatement('ALTER TABLE ssh_keys_table DROP COLUMN passphrase');
    await _dropOauthColumns(db);
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 14');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    repo = AgentRepository(database: db);
    final loaded = (await repo.listEndpoints()).single;
    expect(loaded.id, ep.id);
    expect(loaded.autoCompactEnabled, isTrue);
    expect(loaded.autoCompactThresholdPercent, 80);
    expect(loaded.responseStyle, ResponseStyle.concise);
    expect(loaded.compactionModel, isNull);
    await repo.updateEndpoint(
      loaded.copyWith(autoCompactEnabled: false, autoCompactThresholdPercent: 50),
    );
    final updated = (await repo.listEndpoints()).single;
    expect(updated.autoCompactEnabled, isFalse);
    expect(updated.autoCompactThresholdPercent, 50);
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v15 -> v16 adds responseStyle and compactionModel and supports clear', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v15');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    var repo = AgentRepository(database: db);
    final ep = await repo.createEndpoint(
      label: 'E15', baseUrl: 'https://x', kind: AgentBackendKind.anthropic);
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN response_style');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN compaction_model');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN extra_headers_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN provider_order_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN project_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN access_mode');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN jump_host_node_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN tunnel_remote_port');
    await db.customStatement('ALTER TABLE ssh_keys_table DROP COLUMN passphrase');
    await _dropOauthColumns(db);
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 15');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    repo = AgentRepository(database: db);
    final loaded = (await repo.listEndpoints()).single;
    expect(loaded.id, ep.id);
    expect(loaded.responseStyle, ResponseStyle.concise);
    expect(loaded.compactionModel, isNull);

    await repo.updateEndpoint(
      loaded.copyWith(
        responseStyle: ResponseStyle.normal,
        compactionModel: 'claude-haiku-4-5',
      ),
    );
    final withModel = (await repo.listEndpoints()).single;
    expect(withModel.responseStyle, ResponseStyle.normal);
    expect(withModel.compactionModel, 'claude-haiku-4-5');

    await repo.updateEndpoint(withModel.copyWith(clearCompactionModel: true));
    final cleared = (await repo.listEndpoints()).single;
    expect(cleared.compactionModel, isNull);
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v16 -> v17 migrates default maxSteps=8 to 0 (unlimited), keeps custom caps, adds SSH tunnel columns', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v16');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    var repo = AgentRepository(database: db);
    final defEp = await repo.createEndpoint(
      label: 'Default8',
      baseUrl: 'https://x',
      kind: AgentBackendKind.openAiCompatible,
      maxSteps: 8,
    );
    final customEp = await repo.createEndpoint(
      label: 'Custom12',
      baseUrl: 'https://x',
      kind: AgentBackendKind.anthropic,
      maxSteps: 12,
    );
    final ssh = await NodesRepository(database: db).createNode(
      label: 'n',
      host: '100.64.0.1',
      username: 'u',
      authKind: SshAuthKind.password,
    );
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN access_mode');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN jump_host_node_id');
    await db.customStatement('ALTER TABLE ssh_nodes_table DROP COLUMN tunnel_remote_port');
    await db.customStatement('ALTER TABLE ssh_keys_table DROP COLUMN passphrase');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN extra_headers_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN provider_order_json');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN project_id');
    await _dropOauthColumns(db);
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 16');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    final endpoints = await AgentRepository(database: db).listEndpoints();
    final afterDef = endpoints.firstWhere((e) => e.id == defEp.id);
    final afterCustom = endpoints.firstWhere((e) => e.id == customEp.id);
    expect(afterDef.maxSteps, 0);
    expect(afterCustom.maxSteps, 12);

    final nodesRepo2 = NodesRepository(database: db);
    final nodeAfter = (await nodesRepo2.listNodes()).single;
    expect(nodeAfter.id, ssh.id);
    expect(nodeAfter.accessMode, SshAccessMode.direct);
    await nodesRepo2.updateNode(
      nodeAfter.copyWith(
        accessMode: SshAccessMode.reverseTunnel,
        tunnelRemotePort: 2222,
      ),
    );
    final updatedNode = (await nodesRepo2.listNodes()).single;
    expect(updatedNode.accessMode, SshAccessMode.reverseTunnel);
    expect(updatedNode.tunnelRemotePort, 2222);

    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v19 -> v20 adds project_id on agent_endpoints_table, keeps assistants, nullable default', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v19');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    var repo = AgentRepository(database: db);
    final ep = await repo.createEndpoint(
      label: 'E19',
      baseUrl: 'https://x',
      kind: AgentBackendKind.openAiCompatible,
    );
    final conv = await repo.createConversation(endpointId: ep.id, title: 't');
    await repo.saveMessage(
      endpointId: ep.id,
      conversationId: conv.id,
      role: AgentMessageRole.user,
      content: 'bonjour',
    );

    // Simulate a v19 vault: the project_id column did not exist yet.
    await db.customStatement(
      'ALTER TABLE agent_endpoints_table DROP COLUMN project_id',
    );
    await _dropOauthColumns(db);
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 19');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    repo = AgentRepository(database: db);
    final loaded = (await repo.listEndpoints()).single;
    expect(loaded.id, ep.id);
    expect(loaded.label, 'E19');
    expect(loaded.projectId, isNull);
    expect((await repo.listMessages(conv.id)).single.content, 'bonjour');

    // The migrated column is writable and readable through the repository.
    final projects = CockpitRepository(database: db);
    final project = await projects.createProject(name: 'Projet v20');
    await repo.updateEndpoint(loaded.copyWith(projectId: project.id));
    expect((await repo.listEndpoints()).single.projectId, project.id);

    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('messages saved in the same second keep insertion order', () async {
    final db = NoklyrDatabase.memory();
    final repo = AgentRepository(database: db);
    final ep = await repo.createEndpoint(
      label: 'E', baseUrl: 'https://x', kind: AgentBackendKind.openAiCompatible);
    final conv = await repo.createConversation(endpointId: ep.id, title: 't');
    final ids = <String>[];
    for (var i = 0; i < 20; i++) {
      ids.add((await repo.saveMessage(
              endpointId: ep.id, conversationId: conv.id,
              role: AgentMessageRole.tool, content: '$i'))
          .id);
    }
    expect((await repo.listMessages(conv.id)).map((m) => m.id).toList(), ids);
    await db.close();
  });

  test('v21 -> v22 adds config_json on mini_games_table and mini_game_matches_table, keeps data', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v21');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    final now = DateTime.utc(2026);
    await db.into(db.miniGamesTable).insert(
      MiniGamesTableCompanion.insert(
        id: 'mg-1',
        title: 'Quest',
        description: 'RPG',
        htmlCode: '<!doctype html><html></html>',
        updatedAt: now,
        createdAt: now,
      ),
    );
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_endpoint_id');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_model');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN enable_visual_preview');
    await db.customStatement('ALTER TABLE mini_games_table DROP COLUMN config_json');
    await db.customStatement('DROP TABLE IF EXISTS mini_game_matches_table');
    await db.customStatement('DROP TABLE IF EXISTS artifacts_table');
    await db.customStatement('DROP TABLE IF EXISTS offline_map_routes_table');
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 21');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    final game = await (db.select(db.miniGamesTable)
          ..where((t) => t.id.equals('mg-1')))
        .getSingle();
    expect(game.title, 'Quest');
    expect(game.configJson, '{}');
    await db.into(db.miniGameMatchesTable).insert(
      MiniGameMatchesTableCompanion.insert(
        id: 'match-1',
        gameId: 'mg-1',
        name: 'Campagne 1',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final matches = await db.select(db.miniGameMatchesTable).get();
    expect(matches.single.name, 'Campagne 1');
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v22 -> v23 adds offline_map_routes_table and preserves map_pins_table & mini_games_table', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v22');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    final now = DateTime.utc(2026);
    await db.into(db.mapPinsTable).insert(
      MapPinsTableCompanion.insert(
        id: 'pin-22',
        label: 'Refuge',
        lat: 45.8,
        lng: 6.8,
        createdAt: now,
      ),
    );
    await db.into(db.miniGamesTable).insert(
      MiniGamesTableCompanion.insert(
        id: 'mg-22',
        title: 'Game 22',
        description: 'RPG',
        htmlCode: '<!doctype html><html></html>',
        updatedAt: now,
        createdAt: now,
      ),
    );
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_endpoint_id');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_model');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN enable_visual_preview');
    await db.customStatement('DROP TABLE IF EXISTS offline_map_routes_table');
    await db.customStatement('DROP TABLE IF EXISTS artifacts_table');
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 22');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    final pins = await db.select(db.mapPinsTable).get();
    expect(pins.single.label, 'Refuge');
    final games = await db.select(db.miniGamesTable).get();
    expect(games.single.title, 'Game 22');

    await db.into(db.offlineMapRoutesTable).insert(
      OfflineMapRoutesTableCompanion.insert(
        id: 'route-23',
        name: 'Col du Mont',
        originLabel: 'A',
        originLat: 45.8,
        originLng: 6.8,
        destLabel: 'B',
        destLat: 45.9,
        destLng: 6.9,
        distanceMeters: 12000,
        durationSeconds: 3600,
        createdAt: now,
        updatedAt: now,
      ),
    );
    final routes = await db.select(db.offlineMapRoutesTable).get();
    expect(routes.single.name, 'Col du Mont');
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v23 -> v24 adds artifacts_table (global & scoped) and preserves existing tables', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v23');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    final now = DateTime.utc(2026);
    await db.into(db.miniGamesTable).insert(
      MiniGamesTableCompanion.insert(
        id: 'mg-23',
        title: 'Game 23',
        description: 'SVG Quest',
        htmlCode: '<!doctype html><html></html>',
        updatedAt: now,
        createdAt: now,
      ),
    );
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_endpoint_id');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_model');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN enable_visual_preview');
    await db.customStatement('DROP TABLE IF EXISTS artifacts_table');
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 23');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    final games = await db.select(db.miniGamesTable).get();
    expect(games.single.title, 'Game 23');

    await db.into(db.artifactsTable).insert(
      ArtifactsTableCompanion.insert(
        id: 'art-24-global',
        scope: const Value('global'),
        scopeId: const Value(''),
        name: 'icons/logo.svg',
        title: const Value('Logo Noklyr'),
        mimeType: 'image/svg+xml',
        content: '<svg></svg>',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await db.into(db.artifactsTable).insert(
      ArtifactsTableCompanion.insert(
        id: 'art-24-game',
        scope: const Value('game'),
        scopeId: const Value('mg-23'),
        name: 'sprites/hero.svg',
        mimeType: 'image/svg+xml',
        content: '<svg></svg>',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final artifacts = await db.select(db.artifactsTable).get();
    expect(artifacts.map((a) => '${a.scope}:${a.name}').toSet(), {
      'global:icons/logo.svg',
      'game:sprites/hero.svg',
    });
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v24 -> v25 adds vision columns on agent_endpoints_table and preserves assistants & artifacts', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v24');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    final now = DateTime.utc(2026);
    final agentRepo = AgentRepository(database: db);
    final ep = await agentRepo.createEndpoint(
      label: 'Coder DeepSeek',
      baseUrl: 'https://api.deepseek.com/v1',
      kind: AgentBackendKind.openAiCompatible,
      model: 'deepseek-chat',
    );
    await db.into(db.artifactsTable).insert(
      ArtifactsTableCompanion.insert(
        id: 'art-25',
        scope: const Value('global'),
        name: 'notes.md',
        mimeType: 'text/markdown',
        content: '# Hi',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_endpoint_id');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN vision_model');
    await db.customStatement('ALTER TABLE agent_endpoints_table DROP COLUMN enable_visual_preview');
    await db.customStatement('ALTER TABLE artifacts_table DROP COLUMN storage_path');
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 24');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    final migratedRepo = AgentRepository(database: db);
    final loaded = (await migratedRepo.listEndpoints()).single;
    expect(loaded.id, ep.id);
    expect(loaded.visionEndpointId, isNull);
    expect(loaded.visionModel, isNull);
    expect(loaded.enableVisualPreview, isTrue);

    await migratedRepo.updateEndpoint(
      loaded.copyWith(
        visionEndpointId: 'vision-ep',
        visionModel: 'gpt-4o',
        enableVisualPreview: false,
      ),
    );
    final updated = (await migratedRepo.listEndpoints()).single;
    expect(updated.visionEndpointId, 'vision-ep');
    expect(updated.visionModel, 'gpt-4o');
    expect(updated.enableVisualPreview, isFalse);

    final artifacts = await db.select(db.artifactsTable).get();
    expect(artifacts.single.name, 'notes.md');
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v25 -> v26 adds storage_path column on artifacts_table and preserves existing rows', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v25');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    final now = DateTime.utc(2026);
    await db.into(db.artifactsTable).insert(
      ArtifactsTableCompanion.insert(
        id: 'art-25-bin',
        scope: const Value('global'),
        name: 'icons/logo.png',
        mimeType: 'image/png',
        content: 'iVBORw0KGgo=',
        isBase64: const Value(true),
        sizeBytes: const Value(8),
        createdAt: now,
        updatedAt: now,
      ),
    );
    await db.customStatement('ALTER TABLE artifacts_table DROP COLUMN storage_path');
    await _dropV27(db);
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 25');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    final row = await (db.select(db.artifactsTable)
          ..where((t) => t.id.equals('art-25-bin')))
        .getSingle();
    expect(row.name, 'icons/logo.png');
    expect(row.isBase64, isTrue);
    expect(row.storagePath, isNull);
    expect(row.content, 'iVBORw0KGgo=');
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('v27 -> v28 adds enable_tools defaulting to true and preserves data', () async {
    final dir = Directory.systemTemp.createTempSync('noklyr_mig_v27');
    final file = File('${dir.path}/db.sqlite');

    var db = NoklyrDatabase(NativeDatabase(file));
    final repo = AgentRepository(database: db);
    final ep = await repo.createEndpoint(
      label: 'Gemma',
      baseUrl: '/models/gemma.litertlm',
      kind: AgentBackendKind.localOnDevice,
    );
    await _dropV28(db);
    await db.customStatement('PRAGMA user_version = 27');
    await db.close();

    db = NoklyrDatabase(NativeDatabase(file));
    final migrated = AgentRepository(database: db);
    final loaded = (await migrated.listEndpoints()).single;
    expect(loaded.id, ep.id);
    expect(loaded.enableTools, isTrue);

    await migrated.updateEndpoint(loaded.copyWith(enableTools: false));
    final updated = (await migrated.listEndpoints()).single;
    expect(updated.enableTools, isFalse);

    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('unknown role names fall back to assistant (older builds, compaction)', () {
    expect(AgentMessageRole.fromName('compaction'), AgentMessageRole.compaction);
    expect(AgentMessageRole.fromName('future_role'), AgentMessageRole.assistant);
  });
}