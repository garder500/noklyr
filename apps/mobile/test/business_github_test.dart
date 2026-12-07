import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  group('Lot 2: GitHub / Business API Connectors, S3 Patch & Multimodal', () {
    late NoklyrDatabase db;
    late ApiConnectorsRepository connectorsRepo;
    late AgentRepository agentRepo;
    late LocalToolsRegistry registry;

    setUp(() {
      db = NoklyrDatabase.memory();
      connectorsRepo = ApiConnectorsRepository(database: db);
      agentRepo = AgentRepository(database: db);
      registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: agentRepo,
        apiConnectorsRepository: connectorsRepo,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('persists GitHub & Stripe connectors and exposes tools with policies',
        () async {
      await connectorsRepo.createConnector(
        label: 'GitHub',
        preset: ApiConnectorPreset.github,
        baseUrl: 'https://api.github.com',
        secretToken: 'ghp_example',
      );
      await connectorsRepo.createConnector(
        label: 'Stripe Live',
        preset: ApiConnectorPreset.stripe,
        baseUrl: 'https://api.stripe.com/v1',
        secretToken: 'rk_live_example',
        defaultPolicy: ToolPolicy.auto,
      );

      final ep = await agentRepo.createEndpoint(
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );

      final catalog = await registry.buildToolCatalog(ep);
      final names = catalog.map((t) => t.name).toList();
      expect(names, contains('noklyr_s3_presign_url'));
      expect(names, contains('noklyr_github_patch_file'));
      expect(names, contains('noklyr_github_ci_runs'));
      expect(names, contains('noklyr_business_api_fetch'));

      // Read-only GitHub CI tool is AUTO under Policy mode; commit requires CONFIRM
      final ciTool =
          catalog.firstWhere((t) => t.name == 'noklyr_github_ci_runs');
      final commitTool =
          catalog.firstWhere((t) => t.name == 'noklyr_github_commit_file');

      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: ciTool,
          arguments: {'repo': 'garder500/noklyr'},
        ),
        EffectiveToolDecision.allow,
      );
      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: commitTool,
          arguments: {'repo': 'garder500/noklyr'},
        ),
        EffectiveToolDecision.confirm,
      );
    });

    test('Anthropic request embeds multimodal image attachment cleanly', () {
      final ep = AgentEndpoint(
        id: 'ep1',
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        createdAt: DateTime.utc(2026, 12, 4),
      );
      final history = [
        AgentMessage(
          id: 'm1',
          endpointId: ep.id,
          conversationId: 'c1',
          role: AgentMessageRole.user,
          content: 'Analyze this invoice',
          createdAt: DateTime.utc(2026, 12, 4),
        ),
      ];
      final attachment = AgentAttachment(
        name: 'invoice.png',
        mimeType: 'image/png',
        base64Data: base64Encode([137, 80, 78, 71]),
        isImage: true,
      );

      final body = AgentClientService.buildAnthropicRequestBody(
        endpoint: ep,
        history: history,
        latestAttachments: [attachment],
      );

      final msgs = body['messages'] as List<dynamic>;
      final contentBlocks = (msgs.first as Map)['content'] as List<dynamic>;
      expect((contentBlocks.first as Map)['type'], 'image');
      expect(
        ((contentBlocks.first as Map)['source'] as Map)['media_type'],
        'image/png',
      );
    });

    test('AI can add SSH nodes, snippets, and external MCP servers from chat',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com',
        kind: AgentBackendKind.openAiCompatible,
      );
      final catalog = await registry.buildToolCatalog(ep);

      final addNode = catalog.firstWhere((t) => t.name == 'noklyr_add_node');
      final addSnippet =
          catalog.firstWhere((t) => t.name == 'noklyr_add_snippet');
      final addMcp =
          catalog.firstWhere((t) => t.name == 'noklyr_add_external_mcp');

      await registry.executeTool(addNode, {
        'ssh_command': 'ssh deploy@100.64.0.77 -p 2222',
        'label': 'prod-chat',
        'tags': 'Prod, Tailscale',
        // A node now requires an authentication path (vault key or password).
        'auth': 'password',
        'password': 'test-secret',
      });
      await registry.executeTool(addSnippet, {
        'name': 'Check Docker',
        'command': 'docker ps',
        'node': 'prod-chat',
      });
      await registry.executeTool(addMcp, {
        'label': 'linear-mcp',
        'url': 'https://mcp.linear.app/mcp',
        'skip_discover': true,
      });

      final nodes = await registry.nodesRepository.listNodes();
      expect(nodes.single.label, 'prod-chat');
      expect(nodes.single.port, 2222);

      final servers = await agentRepo.listExternalMcpServers();
      expect(servers.single.label, 'linear-mcp');
      final refreshedEp = (await agentRepo.listEndpoints()).single;
      expect(refreshedEp.enabledMcpServerIds, contains(servers.single.id));
    });
  });
}
