import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/compactor.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/transcript.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

import 'harness_engine_test.dart' show FakeModels, FakeTools, text;

class FailingSummary extends FakeModels {
  FailingSummary(super.scripts);
  @override
  Future<String> complete({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) => Future.error(StateError('down'));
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
      label: 'E', baseUrl: 'https://x', kind: AgentBackendKind.openAiCompatible, model: 'm');
    convId = (await repo.createConversation(endpointId: ep.id, title: 't')).id;
  });
  tearDown(() => db.close());

  Future<void> say(AgentMessageRole role, String content) => repo.saveMessage(
      endpointId: ep.id, conversationId: convId, role: role, content: content);

  Future<void> seed() async {
    await say(AgentMessageRole.user, 'Q1 about nodes');
    await say(AgentMessageRole.assistant, 'A1: n2 is down');
    await say(AgentMessageRole.user, 'Q2');
    await say(AgentMessageRole.assistant, 'A2');
    await say(AgentMessageRole.user, 'Q3 latest');
  }

  test('keeps the last 2 user turns, summarizes the rest, deletes nothing', () async {
    await seed();
    final c = Compactor(repository: repo, models: FakeModels([]));
    final row = await c.compact(endpoint: ep, conversationId: convId);
    expect(row, isNotNull);
    expect(row!.content, 'summary');
    final rows = await repo.listMessages(convId);
    expect(rows, hasLength(6)); // 5 originals + compaction
    final active = rowsSinceCompaction(rows);
    expect(active.first.role, AgentMessageRole.compaction);
    expect(active.skip(1).map((m) => m.content), ['Q2', 'A2', 'Q3 latest']);
    final body = AgentClientService.buildOpenAiRequestBody(endpoint: ep, history: rows);
    final sent = body['messages'].toString();
    expect(sent, contains('summary'));
    expect(sent, isNot(contains('Q1 about nodes')));
    expect(sent, contains('Q3 latest'));
  });

  test('fallback digest when the summary model fails', () async {
    await seed();
    final row = await Compactor(repository: repo, models: FailingSummary([]))
        .compact(endpoint: ep, conversationId: convId);
    expect(row!.content, contains('automatic digest'));
    expect(row.content, contains('n2 is down'));
  });

  test('nothing to compact with fewer than 2 user turns', () async {
    await say(AgentMessageRole.user, 'only one');
    expect(await Compactor(repository: repo, models: FakeModels([]))
        .compact(endpoint: ep, conversationId: convId), isNull);
  });

  test('auto-compaction before the model call near the window limit', () async {
    final small = ep.copyWith(contextWindow: 1000);
    await repo.updateEndpoint(small);
    await seed();
    final conv = (await repo.getConversation(convId))!;
    await repo.updateConversation(conv.copyWith(contextPromptTokens: 900));
    final models = FakeModels([() => text('fine')]);
    await HarnessEngine(repository: repo, tools: FakeTools({}), models: models)
        .start(endpoint: small, conversationId: convId, prompt: 'Q4')
        .drain<void>();
    final sent = models.histories.single;
    expect(sent.any((m) => m.role == AgentMessageRole.compaction), isTrue);
    final body = AgentClientService.buildOpenAiRequestBody(endpoint: small, history: sent);
    expect(body['messages'].toString(), isNot(contains('Q1 about nodes')));
  });

  test('context overflow error: compact then retry once', () async {
    await seed();
    final models = FakeModels([
      () => Stream.value(const AgentErrorEvent(
          'HTTP 400: maximum context length is 128000 tokens')),
      () => text('recovered'),
    ]);
    final events = await HarnessEngine(repository: repo, tools: FakeTools({}), models: models)
        .start(endpoint: ep, conversationId: convId, prompt: 'Q4')
        .toList();
    expect((events.last as RunFinished).outcome, RunOutcome.completed);
    expect(models.histories, hasLength(2));
    expect((await repo.listMessages(convId)).last.content, 'recovered');
  });

  test('on-device endpoints are never auto-compacted', () async {
    final local = AgentEndpoint(id: 'l', label: 'L', baseUrl: '/m.litertlm',
        kind: AgentBackendKind.localOnDevice, createdAt: DateTime(2026));
    final conv = AgentConversation(id: 'c', endpointId: 'l', title: 't',
        contextPromptTokens: 5000, createdAt: DateTime(2026), updatedAt: DateTime(2026));
    expect(Compactor.needsCompaction(local, conv, const []), isFalse);
  });

  test('second compaction does not replay the first summary', () async {
    await seed();
    final c = Compactor(repository: repo, models: FakeModels([]));
    expect(await c.compact(endpoint: ep, conversationId: convId), isNotNull);
    await say(AgentMessageRole.user, 'Q4 newest');
    expect(await c.compact(endpoint: ep, conversationId: convId), isNotNull);
    final rows = await repo.listMessages(convId);
    final active = rowsSinceCompaction(rows);
    expect(active.where((m) => m.role == AgentMessageRole.compaction), hasLength(1));
    final local = AgentEndpoint(id: 'l', label: 'L', baseUrl: '/m.litertlm',
        kind: AgentBackendKind.localOnDevice, createdAt: DateTime(2026));
    final outputs = [
      AgentClientService.buildOpenAiRequestBody(endpoint: ep, history: rows).toString(),
      AgentClientService.buildAnthropicRequestBody(endpoint: ep, history: rows).toString(),
      AgentClientService.buildLocalPrompt(endpoint: local, history: rows),
    ];
    for (final o in outputs) {
      expect('<conversation_summary>'.allMatches(o), hasLength(1));
      expect(o, contains('Q4 newest'));
    }
  });

  test('autoCompactEnabled: false skips both proactive and overflow compaction', () async {
    final off = ep.copyWith(contextWindow: 1000, autoCompactEnabled: false);
    await repo.updateEndpoint(off);
    await seed();
    final conv = (await repo.getConversation(convId))!;
    final highConv = conv.copyWith(contextPromptTokens: 900);
    await repo.updateConversation(highConv);
    final rows = await repo.listMessages(convId);
    expect(Compactor.needsCompaction(off, highConv, rows), isFalse);

    final proactiveModels = FakeModels([() => text('ok')]);
    await HarnessEngine(
      repository: repo,
      tools: FakeTools({}),
      models: proactiveModels,
    ).start(endpoint: off, conversationId: convId, prompt: 'Q4').drain<void>();
    expect(
      proactiveModels.histories.single.any(
        (m) => m.role == AgentMessageRole.compaction,
      ),
      isFalse,
    );

    final overflowModels = FakeModels([
      () => Stream.value(
        const AgentErrorEvent('HTTP 400: maximum context length exceeded'),
      ),
    ]);
    final events = await HarnessEngine(
      repository: repo,
      tools: FakeTools({}),
      models: overflowModels,
    ).start(endpoint: off, conversationId: convId, prompt: 'Q5').toList();
    expect((events.last as RunFinished).outcome, RunOutcome.error);
    expect(overflowModels.histories, hasLength(1));
  });

  test('custom autoCompactThresholdPercent (20% of 1M) triggers at 200k', () async {
    final custom = ep.copyWith(
      contextWindow: 1000000,
      autoCompactThresholdPercent: 20,
    );
    await say(AgentMessageRole.user, 'hi');
    final conv = (await repo.getConversation(convId))!;
    final rows = await repo.listMessages(convId);
    final settled = conv.copyWith(
      updatedAt: rows.last.createdAt.add(const Duration(seconds: 1)),
    );
    expect(
      Compactor.needsCompaction(
        custom,
        settled.copyWith(contextPromptTokens: 199999),
        rows,
      ),
      isFalse,
    );
    expect(
      Compactor.needsCompaction(
        custom,
        settled.copyWith(contextPromptTokens: 200000),
        rows,
      ),
      isTrue,
    );
  });

  test('usage-less providers still trigger auto-compaction via active char floor', () async {
    final small = ep.copyWith(contextWindow: 1000);
    await repo.saveMessage(
      endpointId: ep.id,
      conversationId: convId,
      role: AgentMessageRole.user,
      content: 'prompt',
    );
    await repo.saveMessage(
      endpointId: ep.id,
      conversationId: convId,
      role: AgentMessageRole.tool,
      content: 'execute_code',
      toolCallId: 'c1',
      toolName: 'execute_code',
      toolInput: '{"code":"${'x' * 4000}"}',
      toolOutput: 'ok',
      stepId: 's1',
    );
    final conv = (await repo.getConversation(convId))!;
    expect(conv.contextPromptTokens, 0);
    final rows = await repo.listMessages(convId);
    expect(Compactor.needsCompaction(small, conv, rows), isTrue);
  });

  test('2-turn chat compacts Q1+A1 while keeping Q2 verbatim', () async {
    await say(AgentMessageRole.user, 'Q1 detailed question');
    await say(AgentMessageRole.assistant, 'A1 detailed answer');
    await say(AgentMessageRole.user, 'Q2 latest prompt');

    final row = await Compactor(
      repository: repo,
      models: FakeModels([]),
    ).compact(endpoint: ep, conversationId: convId);
    expect(row, isNotNull);

    final rows = await repo.listMessages(convId);
    final active = rowsSinceCompaction(rows);
    expect(active.first.role, AgentMessageRole.compaction);
    expect(active.skip(1).map((m) => m.content), ['Q2 latest prompt']);

    final openAiBody = AgentClientService.buildOpenAiRequestBody(
      endpoint: ep,
      history: rows,
    ).toString();
    final anthropicBody = AgentClientService.buildAnthropicRequestBody(
      endpoint: ep,
      history: rows,
    ).toString();
    for (final sent in [openAiBody, anthropicBody]) {
      expect(sent, contains('summary'));
      expect(sent, isNot(contains('Q1 detailed question')));
      expect(sent, contains('Q2 latest prompt'));
    }
  });

  test('single-turn multi-step tool loop compacts earlier step while keeping latest step intact', () async {
    await say(AgentMessageRole.user, 'Inspect all servers');
    await repo.saveMessage(
      endpointId: ep.id,
      conversationId: convId,
      role: AgentMessageRole.tool,
      content: 'execute_code',
      toolCallId: 'call_s1',
      toolName: 'execute_code',
      toolInput: '{"code":"step1_secret_code"}',
      toolOutput: 'step1_huge_output',
      stepId: 'step_1',
    );
    await repo.saveMessage(
      endpointId: ep.id,
      conversationId: convId,
      role: AgentMessageRole.tool,
      content: 'execute_code',
      toolCallId: 'call_s2',
      toolName: 'execute_code',
      toolInput: '{"code":"step2_latest_code"}',
      toolOutput: 'step2_latest_output',
      stepId: 'step_2',
    );

    final row = await Compactor(
      repository: repo,
      models: FakeModels([]),
    ).compact(endpoint: ep, conversationId: convId);
    expect(row, isNotNull);

    final rows = await repo.listMessages(convId);
    final active = rowsSinceCompaction(rows);
    expect(active.map((m) => m.role).toList(), [
      AgentMessageRole.compaction,
      AgentMessageRole.tool,
    ]);
    expect(active.last.toolCallId, 'call_s2');

    final openAiBody = AgentClientService.buildOpenAiRequestBody(
      endpoint: ep,
      history: rows,
    );
    final openAiStr = openAiBody.toString();
    final anthropicStr = AgentClientService.buildAnthropicRequestBody(
      endpoint: ep,
      history: rows,
    ).toString();
    for (final sent in [openAiStr, anthropicStr]) {
      expect(sent, contains('summary'));
      expect(sent, isNot(contains('step1_secret_code')));
      expect(sent, contains('step2_latest_code'));
      expect(sent, contains('step2_latest_output'));
    }

    // Second pass with only 1 remaining step cannot compact further.
    expect(
      await Compactor(
        repository: repo,
        models: FakeModels([]),
      ).compact(endpoint: ep, conversationId: convId),
      isNull,
    );
  });

  test('HarnessEngine emits live RunStatus during compaction and clears it', () async {
    await seed();
    final events = await HarnessEngine(
      repository: repo,
      tools: FakeTools({}),
      models: FakeModels([]),
    ).compactNow(endpoint: ep, conversationId: convId).toList();

    final statuses = events.whereType<RunStatus>().map((e) => e.status).toList();
    expect(statuses, ['Compacting context...', null]);
    expect((events.last as RunFinished).outcome, RunOutcome.completed);
  });
}

