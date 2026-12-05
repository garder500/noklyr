import 'dart:io';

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

  test('unknown role names fall back to assistant (older builds, compaction)', () {
    expect(AgentMessageRole.fromName('compaction'), AgentMessageRole.compaction);
    expect(AgentMessageRole.fromName('future_role'), AgentMessageRole.assistant);
  });
}
