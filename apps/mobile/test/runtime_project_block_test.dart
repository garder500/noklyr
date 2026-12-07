import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/runtime_context_builder.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Bloc `## Projet actif` du Runtime Context : déterministe, trié, sans secret.
void main() {
  late NoklyrDatabase db;
  late AgentRepository agents;
  late CockpitRepository cockpit;
  late NodesRepository nodes;
  late StorageRepository storage;
  late ProjectStore projects;
  late LocalToolsRegistry registry;
  late AgentEndpoint endpoint;

  RuntimeContextBuilder builder() => RuntimeContextBuilder(
    registry: registry,
    now: () => DateTime.utc(2026, 12, 4, 10, 30),
    localeProvider: () => 'fr-FR',
    osProvider: () => 'linux',
  );

  setUp(() async {
    db = NoklyrDatabase.memory();
    agents = AgentRepository(database: db);
    cockpit = CockpitRepository(database: db);
    nodes = NodesRepository(database: db);
    storage = StorageRepository(database: db);
    projects = ProjectStore(
      agentRepository: agents,
      cockpitRepository: cockpit,
    );
    registry = LocalToolsRegistry(
      nodesRepository: nodes,
      storageRepository: storage,
      agentRepository: agents,
      cockpitRepository: cockpit,
      projectStore: projects,
    );
    endpoint = await agents.createEndpoint(
      label: 'Claude',
      baseUrl: 'https://api.anthropic.com',
      kind: AgentBackendKind.anthropic,
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<ExternalMcpServer> mcpServer(String label) async {
    final created = await agents.createExternalMcpServer(
      label: label,
      url: 'https://secret.example.com/$label',
      authHeader: 'Bearer super-secret-token',
    );
    final cached = jsonEncode([
      {
        'name': 'list_things',
        'description': 'things',
        'inputSchema': {'type': 'object', 'properties': <String, dynamic>{}},
      },
    ]);
    await agents.updateExternalMcpServer(
      created.copyWith(cachedToolsJson: cached),
    );
    return (await agents.listExternalMcpServers()).firstWhere(
      (server) => server.id == created.id,
    );
  }

  test('aucun projet actif : aucun bloc, sortie inchangée', () async {
    await mcpServer('GitHub');

    final text = await builder().build(endpoint);
    expect(text, isNotNull);
    expect(text, startsWith('## Runtime Context'));
    expect(text, isNot(contains('## Projet actif')));
    expect(text, contains('External MCP servers: GitHub'));
  });

  test('projet actif : bloc présent, trié, sans secret ni identifiant brut',
      () async {
    final linear = await mcpServer('Linear');
    final github = await mcpServer('GitHub');
    final node = await nodes.createNode(
      label: 'edge-a',
      host: '10.0.0.10',
      username: 'deploy',
      authKind: SshAuthKind.password,
    );
    final profile = await storage.createProfile(
      label: 'r2-prod',
      provider: S3ProviderPreset.r2,
      endpoint: 'https://r2.example.com',
      region: 'auto',
      bucket: 'backups',
      accessKeyId: 'k1',
      secretAccessKey: 's1',
    );
    final project = await cockpit.createProject(
      name: 'Refonte Éclair',
      description: 'Migration',
    );
    await projects.saveProject(
      ProjectConfig(
        projectId: project.id,
        slug: 'refonte-eclair',
        name: project.name,
        executionMode: AgentExecutionMode.ask,
        toolMode: ToolCallingMode.plan,
        sshNodeIds: [node.id],
        s3ProfileIds: [profile.id],
        companionScopes: const [
          CompanionScope(peerId: 'peer-1', project: 'refonte-eclair'),
        ],
        mcpServerIds: [linear.id, github.id],
        categoryPolicies: const {
          ToolAccessCategory.read: ToolPolicy.auto,
          ToolAccessCategory.write: ToolPolicy.confirm,
          ToolAccessCategory.exec: ToolPolicy.deny,
        },
        updatedAt: DateTime(2026, 1, 2, 12),
      ),
    );
    await projects.setActiveProject(project.id);

    final text = (await builder().build(endpoint))!;

    expect(text, contains('## Projet actif'));
    expect(text, contains('Projet : Refonte Éclair (slug : refonte-eclair)'));
    expect(text, contains('Surcharges : Exécution ask · Outils plan'));
    expect(text, contains('Accès : SSH 1 · S3 1 · Companion 1'));
    expect(text, contains('Serveurs MCP : GitHub, Linear'));
    expect(
      text,
      contains('Politiques : Lecture auto · Écriture confirm · Exécution deny'),
    );
    expect(text, contains('Config mise à jour : 2026-01-02 (Friday)'));

    // Aucun secret, hôte, URL ni identifiant brut de credential.
    expect(text, isNot(contains('secret.example.com')));
    expect(text, isNot(contains('super-secret-token')));
    expect(text, isNot(contains(github.id)));
    expect(text, isNot(contains(linear.id)));
    expect(text, isNot(contains(node.id)));
    expect(text, isNot(contains(profile.id)));

    // Tri stable : deux constructions identiques.
    final again = await builder().build(endpoint);
    expect(again, text);
  });

  test('serveur MCP inconnu : compté, jamais exposé par son id', () async {
    final project = await cockpit.createProject(name: 'Alpha');
    await projects.saveProject(
      ProjectConfig(
        projectId: project.id,
        slug: 'alpha',
        name: project.name,
        mcpServerIds: const ['ghost-server-id'],
        updatedAt: DateTime(2026, 1, 2, 12),
      ),
    );
    await projects.setActiveProject(project.id);

    final text = (await builder().build(endpoint))!;
    expect(text, contains('Serveurs MCP : 1 configuré(s), non synchronisé(s)'));
    expect(text, isNot(contains('ghost-server-id')));
  });
}
