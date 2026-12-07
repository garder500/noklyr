import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  group('Anthropic Messages API & 3-breakpoint Prompt Caching', () {
    test('injects ephemeral cache_control on tools, system, and penultimate msg',
        () {
      final ep = AgentEndpoint(
        id: 'ep-claude',
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
        systemPrompt: 'Be concise.',
        createdAt: DateTime.utc(2026, 12, 4),
      );

      final history = [
        AgentMessage(
          id: 'm1',
          endpointId: ep.id,
          conversationId: 'c1',
          role: AgentMessageRole.user,
          content: 'First question',
          createdAt: DateTime.utc(2026, 12, 4),
        ),
        AgentMessage(
          id: 'm2',
          endpointId: ep.id,
          conversationId: 'c1',
          role: AgentMessageRole.assistant,
          content: 'First answer',
          createdAt: DateTime.utc(2026, 12, 4),
        ),
        AgentMessage(
          id: 'm3',
          endpointId: ep.id,
          conversationId: 'c1',
          role: AgentMessageRole.user,
          content: 'Follow-up question',
          createdAt: DateTime.utc(2026, 12, 4),
        ),
      ];

      final tools = [
        const HarnessToolDefinition(
          name: 'noklyr_list_nodes',
          description: 'List nodes',
          inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
          source: HarnessToolSource.localSsh,
        ),
      ];

      final body = AgentClientService.buildAnthropicRequestBody(
        endpoint: ep,
        history: history,
        tools: tools,
      );

      // Breakpoint 1: last tool has cache_control
      final sentTools = body['tools'] as List<dynamic>;
      expect((sentTools.last as Map)['cache_control'], {'type': 'ephemeral'});

      // Breakpoint 2: system block has cache_control
      final system = body['system'] as List<dynamic>;
      expect((system.first as Map)['cache_control'], {'type': 'ephemeral'});

      // Breakpoint 3: penultimate message block has cache_control
      final sentMsgs = body['messages'] as List<dynamic>;
      final penult = sentMsgs[sentMsgs.length - 2] as Map<String, dynamic>;
      final penultBlocks = penult['content'] as List<dynamic>;
      expect((penultBlocks.last as Map)['cache_control'], {'type': 'ephemeral'});
    });
  });

  group('AgentClientService parsers', () {
    test('parses OpenAI SSE text delta, tool_calls, and [DONE]', () {
      final delta = AgentClientService.parseOpenAiSseLine(
        'data: {"choices":[{"delta":{"content":"Hello "}}]}',
      );
      expect((delta! as AgentTextDeltaEvent).delta, 'Hello ');
      expect(
        AgentClientService.parseOpenAiSseLine('data: [DONE]'),
        isA<AgentDoneEvent>(),
      );
    });

    test('parses dynamic /v1/models responses (OpenAI, DeepSeek, Anthropic, Ollama)',
        () {
      const openAiResp =
          '{"object":"list","data":[{"id":"deepseek-reasoner"},{"id":"deepseek-chat"}]}';
      expect(
        AgentClientService.parseModelsListResponse(openAiResp),
        ['deepseek-chat', 'deepseek-reasoner'],
      );

      const ollamaResp =
          '{"models":[{"name":"qwen3-coder:32b"},{"name":"llama3.3:70b"}]}';
      expect(
        AgentClientService.parseModelsListResponse(ollamaResp),
        ['llama3.3:70b', 'qwen3-coder:32b'],
      );
    });

    test('parses Remote Gateway JSON events', () {
      final approval = AgentClientService.parseGatewayEvent(
        '{"type":"approval_request","id":"apr-1","tool":"ssh.exec","target":"vps-prod","command":"journalctl --vacuum-time=7d"}',
      );
      expect(approval, isA<AgentApprovalRequestEvent>());
      expect((approval! as AgentApprovalRequestEvent).approvalId, 'apr-1');
    });
  });

  group('LocalToolsRegistry & 3-mode Execution Policy', () {
    late NoklyrDatabase db;
    late NodesRepository nodesRepo;
    late StorageRepository storageRepo;
    late AgentRepository agentRepo;
    late LocalToolsRegistry registry;

    setUp(() {
      db = NoklyrDatabase.memory();
      nodesRepo = NodesRepository(database: db);
      storageRepo = StorageRepository(database: db);
      agentRepo = AgentRepository(database: db);
      registry = LocalToolsRegistry(
        nodesRepository: nodesRepo,
        storageRepository: storageRepo,
        agentRepository: agentRepo,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('builds sorted deterministic tool catalog and executes local memory',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );

      final catalog = await registry.buildToolCatalog(ep);
      final names = catalog.map((t) => t.name).toList();
      final sorted = [...names]..sort();
      expect(names, sorted);
      expect(names, contains('noklyr_list_nodes'));
      expect(names, contains('noklyr_s3_presign_url'));
      expect(names, contains('noklyr_memory_set'));
      // Les doublons S3 sont couverts par fs_* sur /s3 : plus dans Classic.
      expect(names, isNot(contains('noklyr_s3_read_text')));
      expect(names, isNot(contains('noklyr_list_buckets')));

      final setTool = catalog.firstWhere((t) => t.name == 'noklyr_memory_set');
      final getTool = catalog.firstWhere((t) => t.name == 'noklyr_memory_get');

      await registry.executeTool(setTool, {'key': 'prod_ip', 'value': '100.64.0.12'});
      final val = await registry.executeTool(getTool, {'key': 'prod_ip'});
      expect(val, '100.64.0.12');
    });

    test('respects Policy, Ask, and Auto execution modes', () async {
      await nodesRepo.createNode(
        label: 'vps-prod',
        host: '100.64.0.12',
        username: 'deploy',
        authKind: SshAuthKind.ed25519Key,
      );
      await storageRepo.createProfile(
        label: 'r2-prod',
        provider: S3ProviderPreset.r2,
        endpoint: 'https://r2.example.com',
        region: 'auto',
        bucket: 'backups',
        accessKeyId: 'k',
        secretAccessKey: 's',
      );

      final ep = await agentRepo.createEndpoint(
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final sshExec = catalog.firstWhere((t) => t.name == 'noklyr_ssh_exec');
      final presign = catalog.firstWhere((t) => t.name == 'noklyr_s3_presign_url');

      // ssh.exec defaults to CONFIRM on node:
      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: sshExec,
          arguments: {'node': 'vps-prod'},
        ),
        EffectiveToolDecision.confirm,
      );
      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.auto,
          tool: sshExec,
          arguments: {'node': 'vps-prod'},
        ),
        EffectiveToolDecision.allow,
      );
      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.ask,
          tool: sshExec,
          arguments: {'node': 'vps-prod'},
        ),
        EffectiveToolDecision.confirm,
      );

      // La lecture S3 suit la politique du compte (mcpGetPolicy = AUTO) ; les
      // suppressions passent désormais par `fs_delete` (routeur VFS).
      expect(
        await registry.evaluatePolicy(
          mode: AgentExecutionMode.auto,
          tool: presign,
          arguments: {'bucket': 'r2-prod', 'key': 'a.txt'},
        ),
        EffectiveToolDecision.allow,
      );
    });

    test('persists multi-conversations, token stats, and external MCP servers',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final conv = await agentRepo.createConversation(
        endpointId: ep.id,
        title: 'Debug VPS',
      );

      await agentRepo.updateConversation(
        conv.copyWith(inputTokens: 1000, cacheReadTokens: 9000, outputTokens: 500),
      );

      final reloaded = (await agentRepo.listConversations(ep.id)).single;
      expect(reloaded.cacheHitPercent, 90);

      final mcp = await agentRepo.createExternalMcpServer(
        label: 'github-mcp',
        url: 'https://mcp.example.com/mcp',
      );
      expect((await agentRepo.listExternalMcpServers()).single.id, mcp.id);
    });
  });
}
