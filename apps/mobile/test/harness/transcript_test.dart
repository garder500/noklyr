import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/transcript.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

import 'harness_engine_test.dart' show FakeModels, FakeTools, text;

final _t = DateTime.utc(2026, 12, 4);
var _n = 0;
AgentMessage row(AgentMessageRole role, String content,
        {String? step, String? call, String? out, String? reasoning, ApprovalStatus? st}) =>
    AgentMessage(
      id: 'r${_n++}',
      endpointId: 'ep',
      conversationId: 'c',
      role: role,
      content: content,
      stepId: step,
      toolCallId: call,
      toolName: call == null ? null : 'tool_$call',
      toolInput: call == null ? null : '{"a":1}',
      toolOutput: out,
      reasoningJson: reasoning,
      approvalStatus: st,
      createdAt: _t,
    );

AgentEndpoint ep(AgentBackendKind k, {String model = 'deepseek-chat', String base = 'https://x'}) =>
    AgentEndpoint(id: 'ep', label: 'E', baseUrl: base, kind: k, model: model, createdAt: _t);

void main() {
  // One model response: text + two calls; the second (approved) row is saved
  // after an approval card and another call's row.
  final stepRows = [
    row(AgentMessageRole.user, 'check both'),
    row(AgentMessageRole.assistant, 'Checking.', step: 's1'),
    row(AgentMessageRole.tool, 'a', step: 's1', call: 'a', out: '{"ok":true}',
        reasoning: '{"field":"reasoning_content","text":"think"}'),
    row(AgentMessageRole.approval, 'b', step: 's1', call: 'b', st: ApprovalStatus.approved),
    row(AgentMessageRole.tool, 'b', step: 's1', call: 'b', out: 'done'),
  ];

  test('Anthropic: one assistant turn with all tool_use, one user turn with all results', () {
    final body = AgentClientService.buildAnthropicRequestBody(
        endpoint: ep(AgentBackendKind.anthropic, model: 'claude-x'), history: stepRows);
    final msgs = body['messages'] as List;
    expect(msgs.map((m) => m['role']), ['user', 'assistant', 'user']);
    final blocks = (msgs[1]['content'] as List).map((b) => b['type']).toList();
    expect(blocks, ['text', 'tool_use', 'tool_use']);
    final results = msgs[2]['content'] as List;
    expect(results.map((r) => r['tool_use_id']), ['a', 'b']);
  });

  test('OpenAI: one assistant message with tool_calls + persisted reasoning, then results', () {
    final body = AgentClientService.buildOpenAiRequestBody(
        endpoint: ep(AgentBackendKind.openAiCompatible), history: stepRows,
        reasoningFor: (_) => {'reasoning_content': ''});
    final msgs = body['messages'] as List;
    expect(msgs.map((m) => m['role']), ['user', 'assistant', 'tool', 'tool']);
    expect(msgs[1]['content'], 'Checking.');
    expect(msgs[1]['reasoning_content'], 'think');
    expect((msgs[1]['tool_calls'] as List).map((c) => c['id']), ['a', 'b']);
  });

  test('a tool row without output gets an interrupted result (no dangling tool_use)', () {
    final rows = [
      row(AgentMessageRole.user, 'go'),
      row(AgentMessageRole.tool, 'x', step: 's2', call: 'x'),
    ];
    final anth = AgentClientService.buildAnthropicRequestBody(
        endpoint: ep(AgentBackendKind.anthropic, model: 'claude-x'), history: rows);
    final res = ((anth['messages'] as List).last['content'] as List).single as Map;
    expect(res['is_error'], true);
    expect(res['content'], kInterruptedResult);
    final oai = AgentClientService.buildOpenAiRequestBody(
        endpoint: ep(AgentBackendKind.openAiCompatible, model: 'gpt'), history: rows);
    expect((oai['messages'] as List).last['content'], kInterruptedResult);
  });

  final compacted = [
    row(AgentMessageRole.user, 'OLD QUESTION'),
    row(AgentMessageRole.assistant, 'OLD ANSWER'),
    row(AgentMessageRole.compaction, 'User asked about nodes; n2 is down.'),
    row(AgentMessageRole.user, 'and now?'),
  ];

  test('compaction: every backend starts at the last compaction', () {
    final anth = AgentClientService.buildAnthropicRequestBody(
        endpoint: ep(AgentBackendKind.anthropic, model: 'claude-x'), history: compacted);
    final oai = AgentClientService.buildOpenAiRequestBody(
        endpoint: ep(AgentBackendKind.openAiCompatible), history: compacted);
    final local = AgentClientService.buildLocalPrompt(
        endpoint: ep(AgentBackendKind.localOnDevice, base: '/m/gemma-4.litertlm', model: ''),
        history: compacted);
    for (final s in [anth.toString(), oai.toString(), local]) {
      expect(s, contains('n2 is down'));
      expect(s, contains('and now?'));
      expect(s, isNot(contains('OLD QUESTION')));
      expect(s, isNot(contains('OLD ANSWER')));
    }
  });

  test('engine persists reasoning with the tool calls; replayed after a restart', () async {
    final db = NoklyrDatabase.memory();
    final repo = AgentRepository(database: db);
    final e = await repo.createEndpoint(
        label: 'D', baseUrl: 'https://api.deepseek.com', kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-reasoner');
    final conv = await repo.createConversation(endpointId: e.id, title: 't');
    final models = FakeModels([
      () => Stream.fromIterable(const [
            AgentReasoningEvent(field: 'reasoning_content', text: 'I should read.'),
            AgentToolCallEvent(toolCallId: 'k1', name: 'read', input: '{}'),
            AgentDoneEvent(),
          ]),
      () => text('ok'),
    ]);
    await HarnessEngine(repository: repo,
            tools: FakeTools({'read': EffectiveToolDecision.allow}), models: models)
        .start(endpoint: e, conversationId: conv.id, prompt: 'go')
        .drain<void>();
    final rows = await repo.listMessages(conv.id);
    expect(rows.firstWhere((m) => m.role == AgentMessageRole.tool).reasoningJson,
        contains('I should read.'));
    // A fresh service (no in-memory reasoning) still replays it.
    final body = AgentClientService.buildOpenAiRequestBody(endpoint: e, history: rows);
    final assistant = (body['messages'] as List).firstWhere((m) => m['tool_calls'] != null);
    expect(assistant['reasoning_content'], 'I should read.');
    await db.close();
  });
}
