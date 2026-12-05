import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Assistants, projects, buckets and MCP servers must be reachable by the agent.
void main() {
  late NoklyrDatabase db;
  late CockpitRepository cockpit;
  late StorageRepository storage;
  late AgentRepository agents;
  late LocalToolsRegistry registry;

  setUp(() {
    db = NoklyrDatabase.memory();
    cockpit = CockpitRepository(database: db);
    storage = StorageRepository(database: db);
    agents = AgentRepository(database: db);
    registry = LocalToolsRegistry(
      nodesRepository: NodesRepository(database: db),
      storageRepository: storage,
      agentRepository: agents,
      cockpitRepository: cockpit,
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<String> run(String name, Map<String, dynamic> args) =>
      registry.executeTool(
        HarnessToolDefinition(
          name: name,
          description: '',
          inputSchema: const {},
          source: HarnessToolSource.localCockpit,
        ),
        args,
      );

  test('assistant is created, bound to a project, edited then deleted',
      () async {
    await cockpit.createProject(name: 'Infra');

    final created = jsonDecode(await run('noklyr_create_assistant', {
      'label': 'Claude',
      'kind': 'anthropic',
      'base_url': 'https://api.anthropic.com',
      'model': 'claude-sonnet-4-5',
      'project': 'Infra',
    })) as Map<String, dynamic>;
    expect(created['kind'], 'anthropic');

    final endpoint = (await agents.listEndpoints()).single;
    expect(endpoint.label, 'Claude');
    expect(endpoint.kind, AgentBackendKind.anthropic);
    expect(endpoint.projectId, isNotNull);

    await run('noklyr_update_assistant', {
      'assistant': 'Claude',
      'label': 'Claude prod',
      'model': 'claude-opus-4',
    });
    final edited = (await agents.listEndpoints()).single;
    expect(edited.label, 'Claude prod');
    expect(edited.model, 'claude-opus-4');
    expect(edited.baseUrl, 'https://api.anthropic.com');
    expect(edited.projectId, endpoint.projectId);

    await run('noklyr_delete_assistant', {'assistant': 'Claude prod'});
    expect(await agents.listEndpoints(), isEmpty);
  });

  test('assistant refuses an unknown project', () async {
    final raw = await run('noklyr_create_assistant', {
      'label': 'X',
      'base_url': 'https://x.test',
      'project': 'nope',
    });
    expect(raw, contains('unknown project'));
    expect(await agents.listEndpoints(), isEmpty);
  });

  test('project rename then delete detaches assistants', () async {
    final project = await cockpit.createProject(name: 'Old');
    await agents.createEndpoint(
      label: 'A',
      baseUrl: 'https://a.test',
      kind: AgentBackendKind.openAiCompatible,
      projectId: project.id,
    );

    await run('noklyr_rename_project', {'project': 'Old', 'name': 'New'});
    expect((await cockpit.listProjects()).single.name, 'New');

    await run('noklyr_delete_project', {'project': 'New'});
    expect(await cockpit.listProjects(), isEmpty);
    final endpoint = (await agents.listEndpoints()).single;
    expect(endpoint.projectId, isNull);
    expect(endpoint.label, 'A');
  });

  test('bucket profile is edited then deleted', () async {
    await storage.createProfile(
      label: 'R2',
      provider: S3ProviderPreset.r2,
      endpoint: 'https://acc.r2.cloudflarestorage.com',
      region: 'auto',
      bucket: 'assets',
      accessKeyId: 'AK',
      secretAccessKey: 'SK',
    );

    final updated = jsonDecode(await run('noklyr_update_s3_bucket', {
      'bucket': 'R2',
      'bucket_name': 'assets-v2',
      'region': 'eu',
      'share_with_mcp': true,
    })) as Map<String, dynamic>;
    expect(updated['bucket'], 'assets-v2');

    final profile = (await storage.listProfiles()).single;
    expect(profile.bucket, 'assets-v2');
    expect(profile.region, 'eu');
    expect(profile.shareWithMcp, isTrue);
    expect(profile.accessKeyId, 'AK');

    await run('noklyr_delete_s3_bucket', {'bucket': 'R2'});
    expect(await storage.listProfiles(), isEmpty);
  });

  test('external MCP server is edited then deleted', () async {
    await agents.createExternalMcpServer(
      label: 'Docs',
      url: 'https://mcp.test',
    );

    final updated = jsonDecode(await run('noklyr_update_external_mcp', {
      'server': 'Docs',
      'url': 'https://mcp2.test',
      'enabled': false,
      'default_policy': 'auto',
    })) as Map<String, dynamic>;
    expect(updated['url'], 'https://mcp2.test');

    final server = (await agents.listExternalMcpServers()).single;
    expect(server.url, 'https://mcp2.test');
    expect(server.enabled, isFalse);
    expect(server.defaultPolicy, ToolPolicy.auto);

    await run('noklyr_delete_external_mcp', {'server': 'Docs'});
    expect(await agents.listExternalMcpServers(), isEmpty);
  });
}
