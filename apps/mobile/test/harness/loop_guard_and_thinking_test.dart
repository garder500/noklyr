import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/harness/loop_guard.dart';
import 'package:noklyr/data/harness/thinking_parser.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/widgets/turn_activity_card.dart';
import 'package:noklyr/ui/features/agent/widgets/turn_timeline_grouper.dart';

class _ScriptedModels implements ModelGateway {
  _ScriptedModels(this.scripts);

  final List<Stream<AgentStreamEvent> Function()> scripts;
  int _idx = 0;

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
  }) {
    if (_idx >= scripts.length) {
      return Stream.value(const AgentErrorEvent('no more scripts'));
    }
    return scripts[_idx++]();
  }

  @override
  Future<String> complete({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async => 'summary';

  @override
  Future<String> completeLocal({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async => '{}';
}

class _FakeTools implements ToolHost {
  _FakeTools({this.onExec});

  final String Function(String name, Map<String, dynamic> args)? onExec;
  int execCount = 0;

  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async => [
    const HarnessToolDefinition(
      name: 'probe',
      description: 'probe',
      inputSchema: {'type': 'object'},
      source: HarnessToolSource.localMemory,
    ),
  ];

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async => EffectiveToolDecision.allow;

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async {
    execCount++;
    return onExec?.call(tool.name, arguments) ?? 'ok:$execCount';
  }

  @override
  List<String> get issues => const [];
}

void main() {
  test('ThinkTagStreamParser splits <think> and <thought> cleanly across chunks', () {
    final parser = ThinkTagStreamParser();
    final segs = [
      ...parser.addChunk('<thi'),
      ...parser.addChunk('nk>first '),
      ...parser.addChunk('thought</thi'),
      ...parser.addChunk('nk>Hello <tool_call>{}</tool_call>'),
      ...parser.addChunk(' <though'),
      ...parser.addChunk('t>second</thought>!'),
      ...parser.flush(),
    ];

    final thinking = [for (final s in segs) if (s.isThinking) s.text].join();
    final visible = [for (final s in segs) if (!s.isThinking) s.text].join();

    expect(thinking, 'first thoughtsecond');
    expect(visible, 'Hello <tool_call>{}</tool_call> !');
    expect(parser.accumulatedThinking, 'first thoughtsecond');
  });

  test('AgentClientService streams live thinking deltas for OpenAI and Anthropic', () async {
    final openAiClient = MockClient.streaming((req, _) async {
      final sse = [
        'data: ${jsonEncode({'choices': [{'delta': {'reasoning_content': 'Step 1 '}}]})}\n\n',
        'data: ${jsonEncode({'choices': [{'delta': {'reasoning_content': 'plan'}}]})}\n\n',
        'data: ${jsonEncode({'choices': [{'delta': {'content': 'Answer'}, 'finish_reason': 'stop'}]})}\n\n',
        'data: [DONE]\n\n',
      ];
      return http.StreamedResponse(
        Stream.fromIterable(sse.map(utf8.encode)),
        200,
      );
    });

    final epOpenAi = AgentEndpoint(
      id: 'ep1',
      label: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com',
      kind: AgentBackendKind.openAiCompatible,
      model: 'deepseek-reasoner',
      createdAt: DateTime.now(),
    );
    final eventsOpenAi = await AgentClientService(httpClient: openAiClient)
        .streamOpenAiCompatible(
          endpoint: epOpenAi,
          history: [
            AgentMessage(
              id: 'm1',
              endpointId: 'ep1',
              conversationId: 'c1',
              role: AgentMessageRole.user,
              content: 'hi',
              createdAt: DateTime.now(),
            ),
          ],
        )
        .toList();

    expect(
      eventsOpenAi.whereType<AgentReasoningDeltaEvent>().map((e) => e.delta),
      ['Step 1 ', 'plan'],
    );
    expect(eventsOpenAi.whereType<AgentReasoningEvent>().single.text, 'Step 1 plan');

    final anthropicClient = MockClient.streaming((req, _) async {
      final sse = [
        'data: ${jsonEncode({'type': 'content_block_delta', 'delta': {'type': 'thinking_delta', 'thinking': 'Analyze '}})}\n\n',
        'data: ${jsonEncode({'type': 'content_block_delta', 'delta': {'type': 'thinking_delta', 'thinking': 'deeply'}})}\n\n',
        'data: ${jsonEncode({'type': 'content_block_delta', 'delta': {'type': 'text_delta', 'text': 'Done'}})}\n\n',
        'data: ${jsonEncode({'type': 'message_stop'})}\n\n',
      ];
      return http.StreamedResponse(
        Stream.fromIterable(sse.map(utf8.encode)),
        200,
      );
    });

    final epAnthropic = AgentEndpoint(
      id: 'ep2',
      label: 'Claude',
      baseUrl: 'https://api.anthropic.com',
      kind: AgentBackendKind.anthropic,
      model: 'claude-sonnet-4-6',
      createdAt: DateTime.now(),
    );
    final eventsAnthropic = await AgentClientService(httpClient: anthropicClient)
        .streamAnthropic(
          endpoint: epAnthropic,
          history: [
            AgentMessage(
              id: 'm2',
              endpointId: 'ep2',
              conversationId: 'c2',
              role: AgentMessageRole.user,
              content: 'hi',
              createdAt: DateTime.now(),
            ),
          ],
        )
        .toList();

    expect(
      eventsAnthropic.whereType<AgentReasoningDeltaEvent>().map((e) => e.delta),
      ['Analyze ', 'deeply'],
    );
    expect(
      eventsAnthropic.whereType<AgentReasoningEvent>().single.text,
      'Analyze deeply',
    );
  });

  group('HarnessEngine unbounded loop, LoopGuard, timeout & live thinking', () {
    late NoklyrDatabase db;
    late AgentRepository repo;
    late AgentEndpoint epUnlimited;
    late String convId;

    setUp(() async {
      db = NoklyrDatabase.memory();
      repo = AgentRepository(database: db);
      epUnlimited = await repo.createEndpoint(
        label: 'Unbounded',
        baseUrl: 'https://x',
        kind: AgentBackendKind.openAiCompatible,
        maxSteps: 0,
      );
      convId = (await repo.createConversation(
        endpointId: epUnlimited.id,
        title: 't',
      )).id;
    });

    tearDown(() => db.close());

    test('runs past legacy 8-step ceiling when maxSteps=0 (11 steps)', () async {
      final scripts = <Stream<AgentStreamEvent> Function()>[
        for (var i = 0; i < 11; i++)
          () => Stream.fromIterable([
            AgentToolCallEvent(
              toolCallId: 'c$i',
              name: 'probe',
              input: jsonEncode({'step': i}),
            ),
            const AgentDoneEvent(),
          ]),
        () => Stream.fromIterable([
          const AgentReasoningDeltaEvent(
            field: 'reasoning_content',
            delta: 'Synthesizing 11 probes...',
          ),
          const AgentTextDeltaEvent('Completed after 11 iterations.'),
          const AgentDoneEvent(),
        ]),
      ];

      final tools = _FakeTools();
      final engine = HarnessEngine(
        repository: repo,
        tools: tools,
        models: _ScriptedModels(scripts),
        flushInterval: Duration.zero,
      );

      final events = await engine
          .start(endpoint: epUnlimited, conversationId: convId, prompt: 'scan all')
          .toList();

      expect(events.whereType<RunFinished>().single.outcome, RunOutcome.completed);
      expect(tools.execCount, 11);
      expect(
        events.whereType<RunThinking>().any(
          (t) => t.text.contains('Synthesizing 11 probes'),
        ),
        isTrue,
      );
      final rows = await repo.listMessages(convId);
      expect(rows.last.role, AgentMessageRole.assistant);
      expect(rows.last.content, 'Completed after 11 iterations.');
      expect(rows.last.reasoningJson, contains('Synthesizing 11 probes'));
    });

    test('LoopGuard stops 4 consecutive identical tool calls', () async {
      final scripts = <Stream<AgentStreamEvent> Function()>[
        for (var i = 0; i < 5; i++)
          () => Stream.fromIterable([
            AgentToolCallEvent(
              toolCallId: 'c$i',
              name: 'probe',
              input: '{"b":2,"a":1}',
            ),
            const AgentDoneEvent(),
          ]),
      ];

      final tools = _FakeTools();
      final engine = HarnessEngine(
        repository: repo,
        tools: tools,
        models: _ScriptedModels(scripts),
      );

      final events = await engine
          .start(endpoint: epUnlimited, conversationId: convId, prompt: 'loop')
          .toList();

      expect(
        events.whereType<RunFinished>().single.outcome,
        RunOutcome.loopDetected,
      );
      expect(tools.execCount, 4);
      final rows = await repo.listMessages(convId);
      expect(rows.last.content, contains('Stopped repeated loop'));
    });

    test('LoopGuard detects 3 consecutive identical tool failures inside HarnessEngine', () async {
      final scripts = <Stream<AgentStreamEvent> Function()>[
        for (var i = 0; i < 4; i++)
          () => Stream.fromIterable([
            AgentToolCallEvent(
              toolCallId: 'c$i',
              name: 'probe',
              input: jsonEncode({'cmd': 'ls $i'}),
            ),
            const AgentDoneEvent(),
          ]),
      ];

      final tools = _FakeTools(onExec: (_, _) => 'Error: Connection refused');
      final engine = HarnessEngine(
        repository: repo,
        tools: tools,
        models: _ScriptedModels(scripts),
      );

      final events = await engine
          .start(endpoint: epUnlimited, conversationId: convId, prompt: 'fail')
          .toList();

      expect(
        events.whereType<RunFinished>().single.outcome,
        RunOutcome.loopDetected,
      );
      expect(tools.execCount, 3);
      final rows = await repo.listMessages(convId);
      expect(rows.last.content, contains('Stopped repeated failure loop'));

      final guard = LoopGuard();
      expect(
        guard.observeBatch(
          calls: [(name: 'ssh', input: '{"cmd":"ls 1"}')],
          outputs: ['Error: Connection refused'],
        ),
        isNull,
      );
    });

    test('stepInactivityTimeout terminates stalled model streams cleanly', () async {
      final controller = StreamController<AgentStreamEvent>();
      addTearDown(controller.close);

      final engine = HarnessEngine(
        repository: repo,
        tools: _FakeTools(),
        models: _ScriptedModels([() => controller.stream]),
        stepInactivityTimeout: const Duration(milliseconds: 50),
      );

      final events = await engine
          .start(endpoint: epUnlimited, conversationId: convId, prompt: 'hang')
          .toList();

      expect(events.whereType<RunFinished>().single.outcome, RunOutcome.timeout);
      expect(events.whereType<RunError>().single.message, contains('timed out'));
    });
  });

  testWidgets('TurnTimelineGrouper & TurnActivityView condense tools above final answer', (
    tester,
  ) async {
    final base = DateTime(2026, 12, 4, 12, 0, 0);
    final messages = [
      AgentMessage(
        id: 'u1',
        endpointId: 'ep',
        conversationId: 'c1',
        role: AgentMessageRole.user,
        content: 'Check status',
        createdAt: base,
      ),
      AgentMessage(
        id: 'a_inter',
        endpointId: 'ep',
        conversationId: 'c1',
        role: AgentMessageRole.assistant,
        content: 'Checking node metrics first...',
        stepId: 's1',
        reasoningJson: jsonEncode({
          'field': 'reasoning_content',
          'text': 'Need to probe CPU and RAM',
        }),
        createdAt: base.add(const Duration(seconds: 1)),
      ),
      AgentMessage(
        id: 't1',
        endpointId: 'ep',
        conversationId: 'c1',
        role: AgentMessageRole.tool,
        content: 'noklyr_ssh_probe_metrics',
        toolCallId: 'call_1',
        toolName: 'noklyr_ssh_probe_metrics',
        toolInput: '{"node":"vps"}',
        toolOutput: '{"cpu":"12%"}',
        stepId: 's1',
        createdAt: base.add(const Duration(seconds: 2)),
      ),
      AgentMessage(
        id: 't2',
        endpointId: 'ep',
        conversationId: 'c1',
        role: AgentMessageRole.tool,
        content: 'noklyr_list_buckets',
        toolCallId: 'call_2',
        toolName: 'noklyr_list_buckets',
        toolInput: '{}',
        toolOutput: '[]',
        stepId: 's2',
        createdAt: base.add(const Duration(seconds: 3)),
      ),
      AgentMessage(
        id: 'a_final',
        endpointId: 'ep',
        conversationId: 'c1',
        role: AgentMessageRole.assistant,
        content: 'Everything is healthy at 12% CPU.',
        stepId: 's3',
        createdAt: base.add(const Duration(seconds: 4)),
      ),
    ];

    final grouped = TurnTimelineGrouper.group(messages);
    expect(grouped, hasLength(2));
    expect(grouped[0], isA<UserTimelineItem>());
    final turn = grouped[1] as AssistantTurnTimelineItem;
    expect(turn.toolActionCount, 2);
    expect(turn.intermediateMessages.single.content, 'Checking node metrics first...');
    expect(turn.finalAssistantMessage?.content, 'Everything is healthy at 12% CPU.');

    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TurnActivityView(
              turn: turn,
              assistantName: 'DeepSeek',
              onApprovalDecision: (_, _) {},
            ),
          ),
        ),
      ),
    );

    // Final output is immediately visible while tools/thinking start collapsed.
    expect(find.text('Everything is healthy at 12% CPU.'), findsOneWidget);
    expect(find.textContaining('Outils exécutés (2)'), findsOneWidget);
    expect(find.text('Need to probe CPU and RAM'), findsNothing);

    // Expand activity drawer to inspect thinking & tools.
    await tester.tap(find.textContaining('Outils exécutés (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Need to probe CPU and RAM'), findsOneWidget);
    expect(find.text('Checking node metrics first...'), findsOneWidget);
  });

  group('Anthropic extended thinking, streaming reliability & empty-turn guard', () {
    test('defaultAnthropicMaxTokens selects 16384 for Claude 3.7/4 and 8192 otherwise', () {
      AgentEndpoint epWith(String model) => AgentEndpoint(
        id: 'ep',
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: model,
        createdAt: DateTime(2026),
      );
      expect(AgentClientService.defaultAnthropicMaxTokens(epWith('claude-sonnet-4-6')), 16384);
      expect(AgentClientService.defaultAnthropicMaxTokens(epWith('claude-3-7-sonnet-20250219')), 16384);
      expect(AgentClientService.defaultAnthropicMaxTokens(epWith('claude-3-5-sonnet-20241022')), 8192);
    });

    test('streamAnthropic captures signature, redacted_thinking, activity & unclosed tool_use; replays cleanly without cache_control on thinking', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final repo = AgentRepository(database: db);
      final ep = await repo.createEndpoint(
        label: 'Anthropic',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
      );
      final conv = await repo.createConversation(endpointId: ep.id, title: 't');

      final sse = [
        'event: content_block_start\ndata: ${jsonEncode({'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'thinking', 'thinking': ''}})}\n\n',
        'data: ${jsonEncode({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'thinking_delta', 'thinking': 'Step A'}})}\n\n',
        'data: ${jsonEncode({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'signature_delta', 'signature': 'sig_abc'}})}\n\n',
        'data: ${jsonEncode({'type': 'content_block_stop', 'index': 0})}\n\n',
        'data: ${jsonEncode({'type': 'content_block_start', 'index': 1, 'content_block': {'type': 'redacted_thinking', 'data': 'opaque_xyz'}})}\n\n',
        'data: ${jsonEncode({'type': 'content_block_stop', 'index': 1})}\n\n',
        'data: ${jsonEncode({'type': 'content_block_start', 'index': 2, 'content_block': {'type': 'tool_use', 'id': 'tu_1', 'name': 'probe'}})}\n\n',
        'data: ${jsonEncode({'type': 'content_block_delta', 'index': 2, 'delta': {'type': 'input_json_delta', 'partial_json': '{"x":42}'}})}\n\n',
        // No content_block_stop before message_stop: tool_use must still flush even when stop_reason != max_tokens!
        'data: ${jsonEncode({'type': 'message_delta', 'delta': {'stop_reason': 'tool_use'}})}\n\n',
        'data: ${jsonEncode({'type': 'message_stop'})}\n\n',
      ];
      var callIdx = 0;
      final client = MockClient.streaming((req, _) async {
        callIdx++;
        if (callIdx == 1) {
          return http.StreamedResponse(Stream.fromIterable(sse.map(utf8.encode)), 200);
        }
        return http.StreamedResponse(
          Stream.fromIterable([
            'data: ${jsonEncode({'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': '<think>Quick</think>Done.'}})}\n\n',
            'data: ${jsonEncode({'type': 'message_stop'})}\n\n',
          ].map(utf8.encode)),
          200,
        );
      });

      final engine = HarnessEngine(
        repository: repo,
        tools: _FakeTools(),
        models: ClientModelGateway(AgentClientService(httpClient: client)),
      );
      final events = await engine.start(endpoint: ep, conversationId: conv.id, prompt: 'go').toList();
      expect((events.last as RunFinished).outcome, RunOutcome.completed);
      expect(events.whereType<RunStatus>().any((s) => (s.status ?? '').contains('Préparation de probe')), isTrue);

      final rows = await repo.listMessages(conv.id);
      final reqBody = AgentClientService.buildAnthropicRequestBody(endpoint: ep, history: rows);
      final msgs = reqBody['messages'] as List;
      final firstAssistantBlocks = msgs[1]['content'] as List;
      expect(firstAssistantBlocks[0]['type'], 'thinking');
      expect(firstAssistantBlocks[0]['signature'], 'sig_abc');
      expect(firstAssistantBlocks[1]['type'], 'redacted_thinking');
      expect(firstAssistantBlocks[1]['data'], 'opaque_xyz');
      expect(firstAssistantBlocks[2]['type'], 'tool_use');

      // Penultimate message is an assistant message (before final user? here last msg is final assistant): verify cache_control is NOT placed on a thinking block.
      final penult = msgs[msgs.length - 2] as Map;
      final penultBlocks = penult['content'] as List;
      for (final b in penultBlocks.cast<Map>()) {
        if (b['type'] == 'thinking' || b['type'] == 'redacted_thinking') {
          expect(b.containsKey('cache_control'), isFalse);
        }
      }
    });

    test('streamAnthropic handles SSE errors and non-SSE JSON fallback; OpenAI handles reasoning_details and SSE errors', () async {
      final epAnth = AgentEndpoint(
        id: 'e1',
        label: 'A',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
        createdAt: DateTime(2026),
      );
      final userMsg = AgentMessage(
        id: 'u1',
        endpointId: 'e1',
        conversationId: 'c1',
        role: AgentMessageRole.user,
        content: 'hi',
        createdAt: DateTime(2026),
      );

      final nonSseFallbackClient = MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'type': 'message',
            'stop_reason': 'end_turn',
            'content': [
              {'type': 'thinking', 'thinking': 'Deep', 'signature': 's1'},
              {'type': 'text', 'text': 'Hello non-SSE'},
            ],
          }))),
          200,
        );
      });
      final evFallback = await AgentClientService(httpClient: nonSseFallbackClient)
          .streamAnthropic(endpoint: epAnth, history: [userMsg])
          .toList();
      expect(evFallback.whereType<AgentTextDeltaEvent>().single.delta, 'Hello non-SSE');
      expect(evFallback.whereType<AgentReasoningEvent>().single.blocks, isNotNull);

      final sseErrorClient = MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('event: error\ndata: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}\n\n')),
          200,
        );
      });
      final evErr = await AgentClientService(httpClient: sseErrorClient)
          .streamAnthropic(endpoint: epAnth, history: [userMsg])
          .toList();
      expect(evErr.whereType<AgentErrorEvent>().single.message, contains('Overloaded'));

      final epOai = epAnth.copyWith(kind: AgentBackendKind.openAiCompatible, model: 'anthropic/claude-sonnet-4');
      final openRouterClient = MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          Stream.fromIterable([
            'data: ${jsonEncode({'choices': [{'delta': {'reasoning_details': [{'type': 'reasoning.text', 'text': 'OR-think'}]}}]})}\n\n',
            'data: ${jsonEncode({'choices': [{'delta': {'content': '<think>Tag</think>Reply'}, 'finish_reason': 'stop'}]})}\n\n',
            'data: [DONE]\n\n',
          ].map(utf8.encode)),
          200,
        );
      });
      final evOai = await AgentClientService(httpClient: openRouterClient)
          .streamOpenAiCompatible(endpoint: epOai, history: [userMsg])
          .toList();
      expect(evOai.whereType<AgentReasoningEvent>().single.text, 'OR-thinkTag');
      expect(evOai.whereType<AgentTextDeltaEvent>().map((e) => e.delta).join(), 'Reply');
    });

    test('HarnessEngine emits RunError on empty response and retries on pause_turn', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final repo = AgentRepository(database: db);
      final ep = await repo.createEndpoint(
        label: 'A',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final conv = await repo.createConversation(endpointId: ep.id, title: 't');

      // 1. Thinking only + no text/tools -> explicit RunError instead of silent completion.
      final emptyEngine = HarnessEngine(
        repository: repo,
        tools: _FakeTools(),
        models: _ScriptedModels([
          () => Stream.fromIterable(const [
            AgentReasoningDeltaEvent(field: 'thinking', delta: 'Thinking...'),
            AgentDoneEvent(stopReason: 'max_tokens'),
          ]),
        ]),
      );
      final emptyEvents = await emptyEngine.start(endpoint: ep, conversationId: conv.id, prompt: 'go').toList();
      expect((emptyEvents.last as RunFinished).outcome, RunOutcome.error);
      expect(emptyEvents.whereType<RunError>().single.message, contains('max_tokens'));

      // 2. pause_turn continues automatically and returns final text cleanly.
      final pauseEngine = HarnessEngine(
        repository: repo,
        tools: _FakeTools(),
        models: _ScriptedModels([
          () => Stream.value(const AgentDoneEvent(stopReason: 'pause_turn')),
          () => Stream.fromIterable(const [
            AgentTextDeltaEvent('Resumed output.'),
            AgentDoneEvent(stopReason: 'end_turn'),
          ]),
        ]),
      );
      final pauseEvents = await pauseEngine.start(endpoint: ep, conversationId: conv.id, prompt: 'pause test').toList();
      expect((pauseEvents.last as RunFinished).outcome, RunOutcome.completed);
      expect(pauseEvents.whereType<RunError>(), isEmpty);
    });
  });
}
