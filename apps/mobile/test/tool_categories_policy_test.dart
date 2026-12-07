import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// LOT 2 : catégories read/write/exec + projet actif dans le catalogue, les
/// politiques et les accès bornés (SSH / S3 / Companion).
void main() {
  late NoklyrDatabase db;
  late AgentRepository agents;
  late CockpitRepository cockpit;
  late NodesRepository nodes;
  late StorageRepository storage;
  late ProjectStore projects;
  late LocalToolsRegistry registry;
  late AgentEndpoint endpoint;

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

  Future<ExternalMcpServer> mcpServer(
    String label,
    List<String> toolNames, {
    ToolPolicy defaultPolicy = ToolPolicy.confirm,
  }) async {
    final created = await agents.createExternalMcpServer(
      label: label,
      url: 'https://mcp.example.com/$label',
      defaultPolicy: defaultPolicy,
    );
    final cached = jsonEncode(<Map<String, dynamic>>[
      for (final name in toolNames)
        {
          'name': name,
          'description': name,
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

  Future<ProjectConfig> activateProject({
    List<String> sshNodeIds = const [],
    List<String> s3ProfileIds = const [],
    List<String> mcpServerIds = const [],
    Map<String, List<String>> mcpToolAllowlist = const {},
    Map<ToolAccessCategory, ToolPolicy> categoryPolicies =
        ProjectConfig.defaultCategoryPolicies,
    List<ToolRule> rules = const [],
    Set<NativeToolGroup> disabledNativeToolGroups = const {},
  }) async {
    final project = await cockpit.createProject(name: 'Alpha');
    final config = ProjectConfig(
      projectId: project.id,
      slug: 'alpha',
      name: project.name,
      sshNodeIds: sshNodeIds,
      s3ProfileIds: s3ProfileIds,
      mcpServerIds: mcpServerIds,
      mcpToolAllowlist: mcpToolAllowlist,
      categoryPolicies: categoryPolicies,
      rules: rules,
      disabledNativeToolGroups: disabledNativeToolGroups,
    );
    await projects.saveProject(config);
    await projects.setActiveProject(project.id);
    await registry.refreshActiveProject();
    return config;
  }

  group('catalogue MCP borné par le projet actif', () {
    test('serveur MCP hors projet : ses outils sont absents', () async {
      await mcpServer('GitHub', ['list_issues']);
      await mcpServer('Linear', ['list_projects']);

      final config = await activateProject();
      expect(config.mcpServerIds, isEmpty);

      final catalog = await registry.buildToolCatalog(endpoint);
      final names = catalog.map((tool) => tool.name).toList();

      // Aucun serveur listé ⇒ AUCUN outil MCP.
      expect(names.where((name) => name.startsWith('mcp__')), isEmpty);
      // Les outils natifs ne sont jamais filtrés par le projet.
      expect(names, contains('noklyr_memory_set'));
    });

    test('serveur listé mais outil hors allowlist : absent', () async {
      final gh = await mcpServer('GitHub', ['list_issues', 'get_issue']);
      await activateProject(
        mcpServerIds: [gh.id],
        mcpToolAllowlist: {
          gh.id: ['get_issue'],
        },
      );

      final names = (await registry.buildToolCatalog(
        endpoint,
      )).map((tool) => tool.name).toList();

      expect(names, contains('mcp__github__get_issue'));
      expect(names, isNot(contains('mcp__github__list_issues')));
    });
  });

  group('politique des outils MCP', () {
    test('mcp__* en mode policy => confirm par défaut, jamais allow', () async {
      final gh = await mcpServer('GitHub', ['list_issues']);
      await activateProject(mcpServerIds: [gh.id]);

      final catalog = await registry.buildToolCatalog(endpoint);
      final tool = catalog.firstWhere(
        (item) => item.name == 'mcp__github__list_issues',
      );

      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: tool,
          arguments: const {},
        ),
        EffectiveToolDecision.confirm,
      );
    });

    test('une règle de catégorie du projet passe avant la politique par '
        'défaut de la catégorie', () async {
      final config = await activateProject(
        categoryPolicies: const {
          ToolAccessCategory.read: ToolPolicy.confirm,
          ToolAccessCategory.write: ToolPolicy.confirm,
          ToolAccessCategory.exec: ToolPolicy.confirm,
        },
      );
      await projects.saveProject(
        config.copyWith(
          rules: [
            ToolRule(
              id: 'read-auto',
              scope: RuleScope.project,
              projectId: config.projectId,
              match: RuleMatch.category,
              pattern: 'read',
              policy: ToolPolicy.auto,
            ),
          ],
        ),
      );
      await registry.refreshActiveProject();

      final catalog = await registry.buildToolCatalog(endpoint);
      final readTool = catalog.firstWhere(
        (item) => item.name == 'noklyr_memory_get',
      );
      expect(registry.categoryFor(readTool), ToolAccessCategory.read);
      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: readTool,
          arguments: const {'key': 'prod'},
        ),
        EffectiveToolDecision.allow,
      );
    });

    test('DENY du serveur MCP gagne contre une règle projet auto', () async {
      final gh = await mcpServer(
        'GitHub',
        ['delete_issue'],
        defaultPolicy: ToolPolicy.deny,
      );
      final config = await activateProject(mcpServerIds: [gh.id]);
      await projects.saveProject(
        config.copyWith(
          rules: [
            ToolRule(
              id: 'write-auto',
              scope: RuleScope.project,
              projectId: config.projectId,
              match: RuleMatch.category,
              pattern: 'write',
              policy: ToolPolicy.auto,
            ),
          ],
        ),
      );
      await registry.refreshActiveProject();

      final catalog = await registry.buildToolCatalog(endpoint);
      final tool = catalog.firstWhere(
        (item) => item.name == 'mcp__github__delete_issue',
      );
      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: tool,
          arguments: const {},
        ),
        EffectiveToolDecision.deny,
      );
    });
  });

  group('accès bornés du projet', () {
    test('SSH hors sshNodeIds => deny, node autorisé inchangé', () async {
      final allowed = await nodes.createNode(
        label: 'edge-a',
        host: '10.0.0.10',
        username: 'deploy',
        authKind: SshAuthKind.password,
      );
      await nodes.createNode(
        label: 'edge-b',
        host: '10.0.0.11',
        username: 'deploy',
        authKind: SshAuthKind.password,
      );
      await activateProject(sshNodeIds: [allowed.id]);

      final catalog = await registry.buildToolCatalog(endpoint);
      final sshExec = catalog.firstWhere(
        (tool) => tool.name == 'noklyr_ssh_exec',
      );

      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: sshExec,
          arguments: const {'node': 'edge-b', 'command': 'uptime'},
        ),
        EffectiveToolDecision.deny,
      );
      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: sshExec,
          arguments: const {'node': 'edge-a', 'command': 'uptime'},
        ),
        EffectiveToolDecision.confirm,
      );
      // Le refus est explicite et actionnable.
      expect(
        await registry.describeDenial(
          tool: sshExec,
          arguments: const {'node_id': 'edge-b'},
        ),
        contains('hors du périmètre'),
      );
    });

    test('S3 hors s3ProfileIds => deny, profil autorisé inchangé', () async {
      final allowed = await storage.createProfile(
        label: 'r2-prod',
        provider: S3ProviderPreset.r2,
        endpoint: 'https://r2.example.com',
        region: 'auto',
        bucket: 'backups',
        accessKeyId: 'k1',
        secretAccessKey: 's1',
      );
      await storage.createProfile(
        label: 'r2-staging',
        provider: S3ProviderPreset.r2,
        endpoint: 'https://r2.example.com',
        region: 'auto',
        bucket: 'staging',
        accessKeyId: 'k2',
        secretAccessKey: 's2',
      );
      await activateProject(s3ProfileIds: [allowed.id]);

      final catalog = await registry.buildToolCatalog(endpoint);
      final presign = catalog.firstWhere(
        (tool) => tool.name == 'noklyr_s3_presign_url',
      );

      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: presign,
          arguments: const {'profile': 'r2-staging', 'key': 'a.txt'},
        ),
        EffectiveToolDecision.deny,
      );
      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: presign,
          arguments: const {'profile': 'r2-prod', 'key': 'a.txt'},
        ),
        isNot(EffectiveToolDecision.deny),
      );
    });
  });

  group('régression sans projet actif', () {
    test('catalogue et politique identiques à avant', () async {
      final gh = await mcpServer('GitHub', ['list_issues']);
      final bare = LocalToolsRegistry(
        nodesRepository: nodes,
        storageRepository: storage,
        agentRepository: agents,
      );

      final names = (await bare.buildToolCatalog(
        endpoint,
      )).map((tool) => tool.name).toList();
      expect(names, contains('mcp__github__list_issues'));
      expect(names, contains('noklyr_list_nodes'));

      final tool = (await bare.buildToolCatalog(endpoint)).firstWhere(
        (item) => item.name == 'mcp__github__list_issues',
      );
      expect(tool.source, HarnessToolSource.externalMcp);
      expect(
        await bare.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: tool,
          arguments: const {},
        ),
        EffectiveToolDecision.confirm,
      );
      expect(bare.activeProject, isNull);
      expect(gh.id, isNotEmpty);
    });
  });

  test('alwaysAllowCategory écrit la règle du projet actif', () async {
    final config = await activateProject();
    expect(
      config.policyForCategory(ToolAccessCategory.write),
      ToolPolicy.confirm,
    );

    expect(await registry.alwaysAllowCategory(ToolAccessCategory.write), isTrue);

    final reloaded = await projects.getProject(config.projectId);
    final rule = reloaded!.rules.single;
    expect(rule.match, RuleMatch.category);
    expect(rule.pattern, 'write');
    expect(rule.policy, ToolPolicy.auto);
    expect(rule.scope, RuleScope.project);
    expect(rule.projectId, config.projectId);

    final catalog = await registry.buildToolCatalog(endpoint);
    final writeTool = catalog.firstWhere(
      (item) => item.name == 'noklyr_memory_set',
    );
    expect(
      await registry.evaluatePolicy(
        mode: AgentExecutionMode.policy,
        tool: writeTool,
        arguments: const {'key': 'a', 'value': 'b'},
      ),
      EffectiveToolDecision.allow,
    );
  });

  test('disabledNativeToolGroups filtre le catalogue et force DENY', () async {
    await activateProject(
      disabledNativeToolGroups: const {
        NativeToolGroup.web,
        NativeToolGroup.ssh,
      },
    );

    final catalog = await registry.buildToolCatalog(endpoint);
    final names = {for (final t in catalog) t.name};
    expect(names, isNot(contains('web_search')));
    expect(names, isNot(contains('web_scrape')));
    expect(names, isNot(contains('noklyr_ssh_exec')));
    expect(names, contains('noklyr_memory_list'));

    expect(
      await registry.evaluatePolicy(
        mode: AgentExecutionMode.auto,
        tool: const HarnessToolDefinition(
          name: 'web_search',
          description: 'Search',
          inputSchema: {},
          source: HarnessToolSource.localWeb,
        ),
        arguments: const {'query': 'noklyr'},
      ),
      EffectiveToolDecision.deny,
    );
  });
}
