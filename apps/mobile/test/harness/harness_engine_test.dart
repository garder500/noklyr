import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Scripted model: each call to [stream] plays the next script.
class FakeModels implements ModelGateway {
  FakeModels(this.scripts);

  final List<Stream<AgentStreamEvent> Function()> scripts;
  final List<List<AgentMessage>> histories = [];

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) {
    histories.add(history);
    if (histories.length > scripts.length) {
      return Stream.value(const AgentErrorEvent('no more scripts'));
    }
    return scripts[histories.length - 1]();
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

Stream<AgentStreamEvent> text(String t) => Stream.fromIterable([
  AgentTextDeltaEvent(t),
  const AgentUsageEvent(inputTokens: 100, outputTokens: 10, cacheReadTokens: 50),
  const AgentDoneEvent(),
]);

Stream<AgentStreamEvent> calls(List<(String id, String name)> cs) =>
    Stream.fromIterable([
      for (final (id, name) in cs)
        AgentToolCallEvent(toolCallId: id, name: name, input: '{"x":1}'),
      const AgentDoneEvent(),
    ]);

HarnessToolDefinition _tool(String name) => HarnessToolDefinition(
  name: name,
  description: name,
  inputSchema: const {'type': 'object'},
  source: HarnessToolSource.localMemory,
);

class FakeTools implements ToolHost {
  FakeTools(this.decisions, {this.gate});

  final Map<String, EffectiveToolDecision> decisions;
  final Completer<void>? gate;
  final List<String> executed = [];

  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async =>
      [for (final n in decisions.keys) _tool(n)];

  @override
  Future<EffectiveToolDecision> decide(AgentEndpoint e, HarnessToolDefinition t,
          Map<String, dynamic> a) async =>
      decisions[t.name]!;

  @override
  Future<String> execute(HarnessToolDefinition tool, Map<String, dynamic> a) async {
    executed.add(tool.name);
    if (gate != null) await gate!.future;
    return 'out:${tool.name}';
  }

  @override
  List<String> get issues => const [];
}

void main() {
  late NoklyrDatabase db;
  late AgentRepository repo;
  late AgentEndpoint ep;
  late String convId;

  setUp(() async {
    db = NoklyrDatabase.memory();
    repo = AgentRepository(database: db);
    ep = await repo.createEndpoint(
      label: 'E',
      baseUrl: 'https://x',
      kind: AgentBackendKind.openAiCompatible,
      maxSteps: 4,
    );
    convId = (await repo.createConversation(endpointId: ep.id, title: 't')).id;
  });
  tearDown(() => db.close());

  Future<RunOutcome> runAll(Stream<RunEvent> s) async {
    RunOutcome? out;
    await for (final e in s) {
      if (e is RunFinished) out = e.outcome;
    }
    return out!;
  }

  test('text-only turn: user + assistant saved, context = last prompt', () async {
    final models = FakeModels([() => text('Hi!')]);
    final engine = HarnessEngine(repository: repo, tools: FakeTools({}), models: models);
    expect(await runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'Hello')),
        RunOutcome.completed);
    final msgs = await repo.listMessages(convId);
    expect(msgs.map((m) => m.role), [AgentMessageRole.user, AgentMessageRole.assistant]);
    expect(msgs.last.content, 'Hi!');
    final conv = (await repo.getConversation(convId))!;
    expect(conv.contextPromptTokens, 150);
  });

  test('tool loop: allowed call runs, then the model answers', () async {
    final models = FakeModels([() => calls([('c1', 'read')]), () => text('Done')]);
    final tools = FakeTools({'read': EffectiveToolDecision.allow});
    final engine = HarnessEngine(repository: repo, tools: tools, models: models);
    expect(await runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'go')),
        RunOutcome.completed);
    final toolRow = (await repo.listMessages(convId))
        .firstWhere((m) => m.role == AgentMessageRole.tool);
    expect(toolRow.toolOutput, 'out:read');
    expect(toolRow.stepId, isNotNull);
    expect(models.histories[1].any((m) => m.id == toolRow.id), isTrue);
    // Context is the last request's prompt, not 2 x 150.
    expect((await repo.getConversation(convId))!.contextPromptTokens, 150);
  });

  test('batch allow/confirm/deny: every call handled, model waits, resume from a NEW engine', () async {
    final tools = FakeTools({
      'read': EffectiveToolDecision.allow,
      'write': EffectiveToolDecision.confirm,
      'nuke': EffectiveToolDecision.deny,
    });
    final models1 = FakeModels([() => calls([('a', 'read'), ('b', 'write'), ('c', 'nuke')])]);
    final e1 = HarnessEngine(repository: repo, tools: tools, models: models1);
    expect(await runAll(e1.start(endpoint: ep, conversationId: convId, prompt: 'go')),
        RunOutcome.awaitingApproval);
    expect(models1.histories, hasLength(1));
    var msgs = await repo.listMessages(convId);
    final card = msgs.singleWhere((m) => m.role == AgentMessageRole.approval);
    expect(card.approvalStatus, ApprovalStatus.pending);
    expect(msgs.where((m) => m.role == AgentMessageRole.tool).map((m) => m.toolOutput),
        ['out:read', 'Permission denied by Noklyr policy (DENY).']);

    // App restarted: a fresh engine resumes from the DB.
    final models2 = FakeModels([() => text('All done')]);
    final e2 = HarnessEngine(repository: repo, tools: tools, models: models2);
    expect(await runAll(e2.resume(endpoint: ep, conversationId: convId,
        approvalMessageId: card.id, approved: true)), RunOutcome.completed);
    msgs = await repo.listMessages(convId);
    final writeRow = msgs.singleWhere((m) => m.role == AgentMessageRole.tool && m.toolName == 'write');
    expect(writeRow.toolOutput, 'out:write');
    expect(writeRow.stepId, card.stepId);
    expect(msgs.last.content, 'All done');
  });

  test('two confirms: the model is called only after both are decided', () async {
    final tools = FakeTools({'w1': EffectiveToolDecision.confirm, 'w2': EffectiveToolDecision.confirm});
    final models = FakeModels([() => calls([('a', 'w1'), ('b', 'w2')]), () => text('ok')]);
    final engine = HarnessEngine(repository: repo, tools: tools, models: models);
    await runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'go'));
    final cards = (await repo.listMessages(convId))
        .where((m) => m.role == AgentMessageRole.approval).toList();
    expect(await runAll(engine.resume(endpoint: ep, conversationId: convId,
        approvalMessageId: cards[0].id, approved: false)), RunOutcome.awaitingApproval);
    expect(models.histories, hasLength(1));
    expect(await runAll(engine.resume(endpoint: ep, conversationId: convId,
        approvalMessageId: cards[1].id, approved: true)), RunOutcome.completed);
    final outs = (await repo.listMessages(convId))
        .where((m) => m.role == AgentMessageRole.tool).map((m) => m.toolOutput).toList();
    expect(outs, ['User denied execution of w1.', 'out:w2']);
    expect(tools.executed, ['w2']);
  });

  test('new prompt while a card is pending answers it as not approved', () async {
    final tools = FakeTools({'w': EffectiveToolDecision.confirm});
    final models = FakeModels([() => calls([('a', 'w')]), () => text('fine')]);
    final engine = HarnessEngine(repository: repo, tools: tools, models: models);
    await runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'go'));
    await runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'forget it'));
    final msgs = await repo.listMessages(convId);
    expect(msgs.singleWhere((m) => m.role == AgentMessageRole.approval).approvalStatus,
        ApprovalStatus.denied);
    expect(msgs.singleWhere((m) => m.role == AgentMessageRole.tool).toolOutput,
        startsWith('Not approved'));
  });

  test('stop during the model stream ends the run as stopped', () async {
    final ctl = StreamController<AgentStreamEvent>();
    final models = FakeModels([() => ctl.stream]);
    final engine = HarnessEngine(repository: repo, tools: FakeTools({}), models: models);
    final outcome = runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'go'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    ctl.add(const AgentTextDeltaEvent('partial'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await engine.stop();
    expect(await outcome.timeout(const Duration(seconds: 2)), RunOutcome.stopped);
    expect((await repo.listMessages(convId)).last.content, 'partial');
    expect(engine.isRunning, isFalse);
    await ctl.close();
  });

  test('stop during a tool: remaining calls answered, no further model call', () async {
    final gate = Completer<void>();
    final tools = FakeTools({'slow': EffectiveToolDecision.allow, 'next': EffectiveToolDecision.allow}, gate: gate);
    final models = FakeModels([() => calls([('a', 'slow'), ('b', 'next')]), () => text('never')]);
    final engine = HarnessEngine(repository: repo, tools: tools, models: models);
    final outcome = runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'go'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await engine.stop();
    gate.complete();
    expect(await outcome.timeout(const Duration(seconds: 2)), RunOutcome.stopped);
    final outs = (await repo.listMessages(convId))
        .where((m) => m.role == AgentMessageRole.tool).map((m) => m.toolOutput).toList();
    expect(outs, ['out:slow', 'Cancelled by the user.']);
    expect(models.histories, hasLength(1));
  });

  test('step limit: visible notice, outcome stepLimit', () async {
    final models = FakeModels([for (var i = 0; i < 4; i++) () => calls([('c$i', 'read')])]);
    final engine = HarnessEngine(repository: repo,
        tools: FakeTools({'read': EffectiveToolDecision.allow}), models: models);
    expect(await runAll(engine.start(endpoint: ep, conversationId: convId, prompt: 'go')),
        RunOutcome.stepLimit);
    expect((await repo.listMessages(convId)).last.content, contains('Stopped after 4 steps'));
  });

  test('provider error is reported and ends the run', () async {
    final models = FakeModels([() => Stream.value(const AgentErrorEvent('HTTP 500'))]);
    final engine = HarnessEngine(repository: repo, tools: FakeTools({}), models: models);
    final events = await engine.start(endpoint: ep, conversationId: convId, prompt: 'x').toList();
    expect(events.whereType<RunError>().single.message, 'HTTP 500');
    expect((events.last as RunFinished).outcome, RunOutcome.error);
  });

  test('legacy approval card (pre-harness, no stepId) is resumed alone', () async {
    await repo.saveMessage(endpointId: ep.id, conversationId: convId,
        role: AgentMessageRole.user, content: 'old');
    // An already-answered legacy call with the same repeated local id.
    await repo.saveMessage(endpointId: ep.id, conversationId: convId,
        role: AgentMessageRole.tool, content: 'w', toolCallId: 'local_call_0',
        toolName: 'w', toolInput: '{}', toolOutput: 'old result');
    final card = await repo.saveMessage(endpointId: ep.id, conversationId: convId,
        role: AgentMessageRole.approval, content: 'w', toolCallId: 'local_call_0',
        toolName: 'w', toolInput: '{}', approvalId: 'local_call_0',
        approvalStatus: ApprovalStatus.pending);
    final tools = FakeTools({'w': EffectiveToolDecision.confirm});
    final models = FakeModels([() => text('done')]);
    final engine = HarnessEngine(repository: repo, tools: tools, models: models);
    expect(await runAll(engine.resume(endpoint: ep, conversationId: convId,
        approvalMessageId: card.id, approved: true)), RunOutcome.completed);
    expect(tools.executed, ['w']);
  });
}

