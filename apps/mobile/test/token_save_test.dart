import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/harness/compactor.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/harness/runtime_context_builder.dart';
import 'package:noklyr/data/harness/transcript.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/tool_result_formatter.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

class _TrackingModels implements ModelGateway {
  final List<(String? model, String system, String user)> completeCalls = [];

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) => const Stream.empty();

  @override
  Future<String> complete({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async {
    completeCalls.add((endpoint.model, system, user));
    return 'LLM summary via ${endpoint.model}';
  }

  @override
  Future<String> completeLocal({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async => '{}';
}

void main() {
  group('ToolResultFormatter Token Save', () {
    test('encodes 4+ homogeneous objects in compact tabular form (>40% smaller)', () {
      final raw = jsonEncode({
        'nodes': [
          {'id': 'n1', 'status': 'up', 'cpu': 12, 'role': 'edge'},
          {'id': 'n2', 'status': 'up', 'cpu': 18, 'role': 'api'},
          {'id': 'n3', 'status': 'down', 'cpu': 0, 'role': 'worker'},
          {'id': 'n4', 'status': 'up', 'cpu': null, 'role': 'db|primary'},
          {'id': 'n5', 'status': 'up', 'cpu': 7, 'role': 'cache'},
          {'id': 'n6', 'status': 'up', 'cpu': 9, 'role': 'gateway'},
        ],
      });
      final out = AgentClientService.compactToolOutputForRemote(raw);
      expect(out, contains('nodes (6) [id | status | cpu | role]:'));
      expect(out, contains('  n1 | up | 12 | edge'));
      expect(out, contains('  n4 | up | - | db¦primary'));
      expect(out.length, lessThan((raw.length * 0.6).round()));
    });

    test('cleanPlainText strips ANSI CSI/OSC, \\r progress, and deduplicates lines', () {
      const messy =
          '\x1B]0;term\x07\x1B[32mBuild started\x1B[0m\r\n'
          'Progress 10%\rProgress 50%\rProgress 100%\n'
          '\n\n\n'
          'Compiling widget.dart   \n'
          'Compiling widget.dart\n'
          'Compiling widget.dart\n'
          'Compiling widget.dart\n'
          'Done\n';
      final cleaned = ToolResultFormatter.cleanPlainText(messy);
      expect(
        cleaned,
        'Build started\nProgress 100%\n\nCompiling widget.dart (×4)\nDone\n',
      );
      expect(ToolResultFormatter.cleanPlainText('hello'), 'hello');
    });

    test('headTailTruncate keeps start and trailing error', () {
      final huge =
          'HEADER START line\n${'middle noise line\n' * 100}TAIL FATAL EXCEPTION';
      final cut = ToolResultFormatter.headTailTruncate(huge, 260);
      expect(cut, startsWith('HEADER START line'));
      expect(cut, contains('head+tail preserved'));
      expect(cut, endsWith('TAIL FATAL EXCEPTION'));
    });
  });

  group('CodeModeCatalog compact index & signatures', () {
    test('renders compact sigs for noklyr.*, bare names for <=20 MCP, search_tools hint for >20 MCP', () {
      final tools = <HarnessToolDefinition>[
        const HarnessToolDefinition(
          name: 'noklyr_list_nodes',
          description: 'List configured SSH nodes.',
          inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
          source: HarnessToolSource.localSsh,
        ),
        const HarnessToolDefinition(
          name: 'noklyr_ssh_exec_readonly',
          description: 'Run a read-only command on an SSH node.',
          inputSchema: {
            'type': 'object',
            'properties': {
              'node': {'type': 'string'},
              'command': {'type': 'string'},
              'timeout': {'type': 'integer'},
            },
            'required': ['node', 'command'],
          },
          source: HarnessToolSource.localSsh,
        ),
        for (var i = 0; i < 3; i++)
          HarnessToolDefinition(
            name: 'mcp__small__tool_$i',
            description: 'Small MCP tool $i',
            inputSchema: const {'type': 'object', 'properties': <String, dynamic>{}},
            source: HarnessToolSource.externalMcp,
            mcpServerId: 'small',
            remoteToolName: 'tool_$i',
          ),
        for (var i = 0; i < 21; i++)
          HarnessToolDefinition(
            name: 'mcp__big__action_$i',
            description: 'Big MCP tool $i',
            inputSchema: const {'type': 'object', 'properties': <String, dynamic>{}},
            source: HarnessToolSource.externalMcp,
            mcpServerId: 'big',
            remoteToolName: 'action_$i',
          ),
      ];

      final bindings = CodeModeCatalog.buildBindings(tools);
      final suffix = CodeModeCatalog.buildSystemPromptSuffix(bindings);

      expect(
        suffix,
        contains(
          '- noklyr.ssh (2 tools): execReadonly(node, command, timeout?), listNodes()',
        ),
      );
      expect(suffix, contains('- mcp.small (3 tools): tool0, tool1, tool2'));
      expect(suffix, contains('- mcp.big (21 tools — use search_tools)'));
      expect(suffix, contains('Write tight JS'));

      final sig = CodeModeCatalog.renderTsSignature(
        bindings.firstWhere((b) => b.rawTool.name == 'noklyr_ssh_exec_readonly'),
      );
      expect(sig, isNot(contains('(raw:')));
    });
  });

  group('History hygiene, Two-stage Compactor & Savings', () {
    late NoklyrDatabase db;
    late AgentRepository repo;
    late NodesRepository nodesRepo;
    late StorageRepository storageRepo;
    late AgentEndpoint ep;
    late String convId;

    setUp(() async {
      db = NoklyrDatabase.memory();
      repo = AgentRepository(database: db);
      nodesRepo = NodesRepository(database: db);
      storageRepo = StorageRepository(database: db);
      ep = await repo.createEndpoint(
        label: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-reasoner',
        compactionModel: 'deepseek-chat',
      );
      convId = (await repo.createConversation(endpointId: ep.id, title: 't')).id;
    });

    tearDown(() => db.close());

    test('strips reasoning_content on completed prior turns but keeps active turn', () async {
      await repo.saveMessage(
        endpointId: ep.id,
        conversationId: convId,
        role: AgentMessageRole.user,
        content: 'Q1',
      );
      await repo.saveMessage(
        endpointId: ep.id,
        conversationId: convId,
        role: AgentMessageRole.tool,
        content: 'execute_code',
        toolCallId: 'call_old',
        toolName: 'execute_code',
        toolInput: '{"code":"1"}',
        toolOutput: 'ok1',
        stepId: 's_old',
        reasoningJson: '{"field":"reasoning_content","text":"OLD_THOUGHT"}',
      );
      await repo.saveMessage(
        endpointId: ep.id,
        conversationId: convId,
        role: AgentMessageRole.user,
        content: 'Q2',
      );
      await repo.saveMessage(
        endpointId: ep.id,
        conversationId: convId,
        role: AgentMessageRole.tool,
        content: 'execute_code',
        toolCallId: 'call_cur',
        toolName: 'execute_code',
        toolInput: '{"code":"2"}',
        toolOutput: 'ok2',
        stepId: 's_cur',
        reasoningJson: '{"field":"reasoning_content","text":"CURRENT_THOUGHT"}',
      );

      final rows = await repo.listMessages(convId);
      final body = AgentClientService.buildOpenAiRequestBody(
        endpoint: ep,
        history: rows,
      );
      final msgs = body['messages'] as List;
      final oldAssistant = msgs.firstWhere(
        (m) =>
            m['role'] == 'assistant' &&
            m['tool_calls'] != null &&
            m['tool_calls'].toString().contains('call_old'),
      ) as Map;
      final curAssistant = msgs.firstWhere(
        (m) =>
            m['role'] == 'assistant' &&
            m['tool_calls'] != null &&
            m['tool_calls'].toString().contains('call_cur'),
      ) as Map;

      expect(oldAssistant.containsKey('reasoning_content'), isFalse);
      expect(curAssistant['reasoning_content'], 'CURRENT_THOUGHT');
    });

    test('Compactor Stage 1 masks large tool outputs with 0 LLM calls, preserves DB UI rows, Stage 2 uses compactionModel', () async {
      final smallEp = ep.copyWith(contextWindow: 1500);
      await repo.saveMessage(
        endpointId: ep.id,
        conversationId: convId,
        role: AgentMessageRole.user,
        content: 'Search and run tools',
      );
      await repo.saveMessage(
        endpointId: ep.id,
        conversationId: convId,
        role: AgentMessageRole.tool,
        content: 'search_tools',
        toolCallId: 'c_search',
        toolName: 'search_tools',
        toolInput: '{"query":"*"}',
        toolOutput: 'MATCH_DATA_${'x' * 2400}',
        stepId: 's1',
      );
      await repo.saveMessage(
        endpointId: ep.id,
        conversationId: convId,
        role: AgentMessageRole.assistant,
        content: 'Done step 1',
      );
      await repo.saveMessage(
        endpointId: ep.id,
        conversationId: convId,
        role: AgentMessageRole.user,
        content: 'Next Q2',
      );

      final tracker = _TrackingModels();
      final compactor = Compactor(repository: repo, models: tracker);

      // Stage 1: zero LLM calls, emits mask compaction row.
      final maskRow = await compactor.compact(
        endpoint: smallEp,
        conversationId: convId,
      );
      expect(maskRow, isNotNull);
      expect(isMaskCompaction(maskRow!), isTrue);
      expect(tracker.completeCalls, isEmpty);

      // DB still keeps raw output intact for Chat UI expansion.
      final allRows = await repo.listMessages(convId);
      final rawSearchRow = allRows.firstWhere((m) => m.toolCallId == 'c_search');
      expect(rawSearchRow.toolOutput, contains('MATCH_DATA_'));

      // Transcript sent to model replaces masked output with compact stub.
      final transcript = buildTranscript(allRows);
      final toolTCall = transcript
          .whereType<TAssistant>()
          .expand((a) => a.calls)
          .firstWhere((c) => c.id == 'c_search');
      expect(toolTCall.output, startsWith('[pruned: search_tools output'));

      // Token estimation drops after masking.
      final conv = (await repo.getConversation(convId))!;
      expect(Compactor.estimateTokens(conv, allRows), lessThan(400));

      // Savings report reflects cache + compression + pruned savings.
      final report = ContextMeter.estimateSavings(
        conv.copyWith(cacheReadTokens: 12000),
        allRows,
        AgentClientService.compactToolOutputForRemote,
      );
      expect(report.cacheReadTokens, 12000);
      expect(report.prunedSavedTokens, greaterThan(500));
      expect(report.totalSavedTokens, greaterThan(12500));

      // Stage 2 with allowMaskOnly: false routes LLM summary to compactionModel.
      final fullRow = await compactor.compact(
        endpoint: smallEp,
        conversationId: convId,
        allowMaskOnly: false,
      );
      expect(fullRow, isNotNull);
      expect(isMaskCompaction(fullRow!), isFalse);
      expect(tracker.completeCalls.single.$1, 'deepseek-chat');
    });

    test('RuntimeContextBuilder includes configured ResponseStyle directive', () async {
      final registry = LocalToolsRegistry(
        nodesRepository: nodesRepo,
        storageRepository: storageRepo,
        agentRepository: repo,
      );
      final builder = RuntimeContextBuilder(
        registry: registry,
        now: () => DateTime.utc(2026, 12, 4),
        localeProvider: () => 'fr_FR',
        osProvider: () => 'android',
      );

      expect(
        await builder.build(ep.copyWith(responseStyle: ResponseStyle.concise)),
        contains('Style: Concise'),
      );
      expect(
        await builder.build(ep.copyWith(responseStyle: ResponseStyle.normal)),
        contains('Style: Balanced'),
      );
      expect(
        await builder.build(ep.copyWith(responseStyle: ResponseStyle.detailed)),
        contains('Style: Detailed'),
      );
    });
  });
}
