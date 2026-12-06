import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/plan_question_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';

/// Scripted model, same shape as `test/harness/harness_engine_test.dart`.
class _FakeModels implements ModelGateway {
  _FakeModels(this.scripts);

  final List<Stream<AgentStreamEvent> Function()> scripts;
  int calls = 0;

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) {
    calls++;
    if (calls > scripts.length) {
      return Stream.value(const AgentErrorEvent('no more scripts'));
    }
    return scripts[calls - 1]();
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

/// Inner host with no tool of its own: Plan Mode must not need it.
class _FakeInner implements ContextualToolHost {
  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async =>
      const [];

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
  ) async => '{}';

  @override
  Future<String> executeWithContext(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
    ToolExecutionContext context,
  ) async => '{}';

  @override
  Future<String?> systemPromptSuffix(AgentEndpoint endpoint) async => null;

  @override
  List<String> get issues => const [];
}

AgentEndpoint _planEndpoint() => AgentEndpoint(
  id: 'ep-plan',
  label: 'Plan',
  baseUrl: 'https://example.test',
  kind: AgentBackendKind.openAiCompatible,
  toolCallingMode: ToolCallingMode.plan,
  createdAt: DateTime(2026, 1, 1),
);

void main() {
  group('Verrou d’écriture du Mode Plan', () {
    test('seul /plans/<slug>.md est inscriptible', () {
      final lock = AgentViewModel.planAccessLock();

      expect(lock.readOnly, isTrue);
      expect(lock.isWriteAllowed(VfsPath.parse('/plans/refonte.md')), isTrue);
      expect(lock.isWriteAllowed(VfsPath.parse('/plans/sous/x.md')), isTrue);
      expect(lock.isWriteAllowed(VfsPath.parse('/MEMORY.md')), isFalse);
      expect(lock.isWriteAllowed(VfsPath.parse('/SOUL.md')), isFalse);
      expect(lock.isWriteAllowed(VfsPath.parse('/plans')), isFalse);
      expect(lock.isWriteAllowed(VfsPath.parse('/')), isFalse);
      // Aucune exécution de script/SSH n'est autorisée pendant un plan.
      expect(lock.allowReadOnlySandboxEval, isFalse);
    });
  });

  group('FileDrivenToolHost en Mode Plan', () {
    late Directory root;
    late WorkspaceStore workspace;
    late NoklyrVfs vfs;
    late List<({String prompt, PlanQuestionKind kind, List<String> options})>
    asked;

    setUp(() async {
      root = Directory.systemTemp.createTempSync('noklyr_plan');
      workspace = WorkspaceStore(rootDir: root);
      await workspace.ensureInitialized();
      vfs = NoklyrVfs(workspace: workspace);
      asked = [];
    });

    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    FileDrivenToolHost host() => FileDrivenToolHost(
      vfs: vfs,
      inner: _FakeInner(),
      questionSink:
          ({
            required String prompt,
            required PlanQuestionKind kind,
            required List<String> options,
            required bool allowOther,
          }) async {
            asked.add((prompt: prompt, kind: kind, options: options));
            return 'q-1';
          },
    );

    test('le catalogue expose fs_* + ask_user, sans sandbox ni exécution', () async {
      final h = host();
      await vfs.runWithAccessLock(AgentViewModel.planAccessLock(), () async {
        final names = (await h.catalog(_planEndpoint()))
            .map((t) => t.name)
            .toList();
        expect(names, contains('fs_read'));
        expect(names, contains('fs_grep'));
        expect(names, contains('fs_write'));
        expect(names, contains('ask_user'));
        expect(names, isNot(contains('sandbox_exec')));
        expect(names, isNot(contains('invoke_script')));
      });
    });

    test('fs_write hors /plans/ est refusé, dans /plans/ il passe', () async {
      final h = host();
      await vfs.runWithAccessLock(AgentViewModel.planAccessLock(), () async {
        final refused = await h.executeWithContext(
          _planEndpoint(),
          _toolNamed(await h.catalog(_planEndpoint()), 'fs_write'),
          {'path': '/MEMORY.md', 'content': 'interdit'},
          _context(),
        );
        expect(refused, contains('"ok":false'));
        expect(
          refused,
          anyOf(contains('readOnly'), contains('policyBlocked')),
          reason: 'le verrou doit refuser explicitement, pas échouer en silence',
        );

        final allowed = await h.executeWithContext(
          _planEndpoint(),
          _toolNamed(await h.catalog(_planEndpoint()), 'fs_write'),
          {'path': '/plans/refonte.md', 'content': '# Plan\n\n1. Étape'},
          _context(),
        );
        expect(allowed, contains('"written":true'));
        expect(
          (await workspace.read(VfsPath.parse('/plans/refonte.md'))).content,
          contains('1. Étape'),
        );
      });
    });

    test('ask_user persiste la question et rend awaiting_user', () async {
      final h = host();
      await vfs.runWithAccessLock(AgentViewModel.planAccessLock(), () async {
        final catalog = await h.catalog(_planEndpoint());
        final out = await h.executeWithContext(
          _planEndpoint(),
          _toolNamed(catalog, 'ask_user'),
          {
            'prompt': 'Quelle branche ?',
            'kind': 'single_choice',
            'options': ['main', 'dev'],
          },
          _context(),
        );
        expect(out, contains('"status":"awaiting_user"'));
        expect(asked.single.prompt, 'Quelle branche ?');
        expect(asked.single.options, ['main', 'dev']);
        expect(h.takePendingQuestionId(), 'q-1');
        expect(h.takePendingQuestionId(), isNull);
      });
    });

    test('ask_user refuse un QCM à moins de deux options', () async {
      final h = host();
      await vfs.runWithAccessLock(AgentViewModel.planAccessLock(), () async {
        final out = await h.executeWithContext(
          _planEndpoint(),
          _toolNamed(await h.catalog(_planEndpoint()), 'ask_user'),
          {
            'prompt': 'Une seule option ?',
            'kind': 'single_choice',
            'options': ['seule'],
          },
          _context(),
        );
        expect(out, contains('"ok":false'));
        expect(out, contains('invalidPath'));
        expect(asked, isEmpty);
      });
    });
  });

  group('HarnessEngine en Mode Plan', () {
    test('un tour qui appelle ask_user finit en awaitingUserInput et persiste la question', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final repo = AgentRepository(database: db);
      final questions = PlanQuestionRepository(database: db);

      final endpoint = await repo.createEndpoint(
        label: 'Plan',
        baseUrl: 'https://example.test',
        kind: AgentBackendKind.openAiCompatible,
        toolCallingMode: ToolCallingMode.plan,
      );
      final conversation = await repo.createConversation(
        endpointId: endpoint.id,
        title: 'plan',
      );

      final root = Directory.systemTemp.createTempSync('noklyr_plan_run');
      addTearDown(() {
        if (root.existsSync()) root.deleteSync(recursive: true);
      });
      final workspace = WorkspaceStore(rootDir: root);
      await workspace.ensureInitialized();
      final vfs = NoklyrVfs(workspace: workspace);

      final host = FileDrivenToolHost(
        vfs: vfs,
        inner: _FakeInner(),
        questionSink:
            ({
              required String prompt,
              required PlanQuestionKind kind,
              required List<String> options,
              required bool allowOther,
            }) async {
              final q = await questions.createPending(
                conversationId: conversation.id,
                prompt: prompt,
                kind: kind,
                options: options,
                allowOther: allowOther,
              );
              return q.id;
            },
      );

      final models = _FakeModels([
        () => Stream.fromIterable([
          const AgentToolCallEvent(
            toolCallId: 'call-1',
            name: 'ask_user',
            input:
                '{"prompt":"Quelle base ?","kind":"single_choice",'
                '"options":["Postgres","SQLite"]}',
          ),
          const AgentDoneEvent(),
        ]),
      ]);

      final engine = HarnessEngine(
        repository: repo,
        tools: host,
        models: models,
      );

      final outcomes = <RunOutcome>[];
      await for (final event in engine.start(
        endpoint: endpoint,
        conversationId: conversation.id,
        prompt: 'Prépare le plan',
        accessLock: AgentViewModel.planAccessLock(),
      )) {
        if (event is RunFinished) outcomes.add(event.outcome);
      }

      expect(outcomes, [RunOutcome.awaitingUserInput]);
      // Le modèle n'a été appelé qu'une fois : pas de relance après la question.
      expect(models.calls, 1);
      final pending = await questions.pendingForConversation(conversation.id);
      expect(pending?.prompt, 'Quelle base ?');
      expect(pending?.options, ['Postgres', 'SQLite']);
    });
  });
}

HarnessToolDefinition _toolNamed(
  List<HarnessToolDefinition> catalog,
  String name,
) => catalog.firstWhere((t) => t.name == name);

ToolExecutionContext _context() => ToolExecutionContext(
  onProgressUpdate: (_) async {},
  requestApproval: ({
    required String toolName,
    required String inputJson,
    String? target,
  }) async => true,
  isCancelled: () => false,
  onCancel: (_) {},
);