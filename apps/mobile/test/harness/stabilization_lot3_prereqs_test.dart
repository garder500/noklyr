import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/sandbox/sandbox_service.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/visual_preview_service.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

const _tinyPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

class _NoopSandbox implements CodeSandbox {
  @override
  Future<CodeSandboxResult> execute({
    required String sdkPreludeJs,
    required String code,
    required SandboxToolCaller onToolCall,
    Duration timeout = const Duration(seconds: 30),
    CodeSandboxCancellationToken? cancellationToken,
  }) async =>
      const CodeSandboxResult(ok: true, result: 'ok');
}

class _FakeInnerHost implements ContextualToolHost {
  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async =>
      const [
        HarnessToolDefinition(
          name: 'noklyr_ssh_exec_readonly',
          description: 'Readonly SSH.',
          inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
          source: HarnessToolSource.localSsh,
        ),
        HarnessToolDefinition(
          name: 'invoke_script',
          description: 'Mutating script.',
          inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
          source: HarnessToolSource.dynamicScript,
        ),
      ];

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async =>
      EffectiveToolDecision.allow;

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async =>
      'executed:${tool.name}';

  @override
  Future<String> executeWithContext(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
    ToolExecutionContext context,
  ) =>
      execute(tool, arguments);

  @override
  List<String> get issues => const [];

  @override
  Future<String?> systemPromptSuffix(AgentEndpoint endpoint) async => null;
}

class _ScriptedTimelineGateway implements ModelGateway {
  _ScriptedTimelineGateway(this.turns);

  final List<List<AgentStreamEvent>> turns;
  int _idx = 0;

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) {
    if (_idx >= turns.length) {
      return Stream.fromIterable(const [
        AgentTextDeltaEvent('done'),
        AgentDoneEvent(stopReason: 'end_turn'),
      ]);
    }
    return Stream.fromIterable(turns[_idx++]);
  }

  @override
  Future<String> complete({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async =>
      'ok';

  @override
  Future<String> completeLocal({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async =>
      'ok';
}

ToolExecutionContext _noopContext() => ToolExecutionContext(
      onProgressUpdate: (_) async {},
      requestApproval: ({
        required String toolName,
        required String inputJson,
        String? target,
      }) async =>
          true,
      isCancelled: () => false,
      onCancel: (_) {},
    );

void main() {
  group('Area 5 Lot 3 Prerequisites — Read-Only Plan Lock & Timeline Events', () {
    late Directory wsDir;
    late WorkspaceStore workspace;
    late NoklyrDatabase db;
    late NodesRepository nodesRepo;
    late AgentRepository agentRepo;
    late NoklyrVfs vfs;
    late FileDrivenToolHost host;
    late AgentEndpoint endpoint;

    setUp(() async {
      wsDir = await Directory.systemTemp.createTemp('noklyr_lot3_prereq_');
      workspace = WorkspaceStore(rootDir: wsDir);
      await workspace.ensureInitialized();
      db = NoklyrDatabase.memory();
      nodesRepo = NodesRepository(database: db);
      agentRepo = AgentRepository(database: db);

      final preview = VisualPreviewService(
        captureOverride: ({
          required String html,
          required int cssWidth,
          required int cssHeight,
          required int waitMs,
          String? evalJs,
          String? workspaceDir,
          String? allowedSubfolder,
          String? basePath,
          required int backgroundColor,
        }) async =>
            const WebViewCaptureResult(
              pngBase64: _tinyPngBase64,
              width: 390,
              height: 844,
              cssWidth: 390,
              cssHeight: 844,
              nonBlankPercent: 72,
            ),
      );
      final sandbox = SandboxService(
        workspace: workspace,
        scriptRunner: ScriptRunnerService(
          nodesRepository: nodesRepo,
          workspaceStore: workspace,
          jsRunnerOverride: ({
            required String script,
            required Map<String, dynamic> args,
            String? cwd,
            required int timeoutSeconds,
          }) async =>
              {'ok': true, 'result': 'js-ok'},
        ),
        visualPreview: preview,
      );
      vfs = NoklyrVfs(workspace: workspace);
      host = FileDrivenToolHost(
        vfs: vfs,
        inner: CodeModeToolHost(inner: _FakeInnerHost(), sandbox: _NoopSandbox()),
        sandboxService: sandbox,
      );
      endpoint = await agentRepo.createEndpoint(
        label: 'Planner',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
        executionMode: AgentExecutionMode.auto,
        toolCallingMode: ToolCallingMode.fileDriven,
      );
    });

    tearDown(() async {
      await db.close();
      if (await wsDir.exists()) {
        await wsDir.delete(recursive: true);
      }
    });

    test('readOnlyExcept locks all writes, deletes, sh, and mutating tools except /plans/<slug>.md', () async {
      await workspace.write(VfsPath.parse('/projects/app/main.dart'), 'void main() {}');
      final cat = await host.catalog(endpoint);
      HarnessToolDefinition tool(String name) => cat.firstWhere((t) => t.name == name);

      final lock = VfsAccessLock.readOnlyExcept(
        allowedWritePaths: ['/plans/auth-refactor.md'],
      );

      await vfs.runWithAccessLock(lock, () async {
        // Allowed: writing and editing ONLY /plans/auth-refactor.md.
        expect(
          await host.decide(endpoint, tool('fs_write'), {
            'path': '/plans/auth-refactor.md',
            'content': '# Plan v1\n',
          }),
          EffectiveToolDecision.allow,
        );
        final written = jsonDecode(
          await host.executeWithContext(
            endpoint,
            tool('fs_write'),
            {'path': '/plans/auth-refactor.md', 'content': '# Plan v1\n- step 1\n'},
            _noopContext(),
          ),
        ) as Map<String, dynamic>;
        expect(written['written'], isTrue);
        expect(written['diff'], contains('+# Plan v1'));

        // Allowed: reading anywhere.
        expect(
          await host.decide(endpoint, tool('fs_read'), {'path': '/projects/app/main.dart'}),
          EffectiveToolDecision.allow,
        );

        // Blocked: writing/editing any other file (even another /plans/ file or /SOUL.md).
        for (final forbiddenPath in [
          '/plans/other.md',
          '/SOUL.md',
          '/projects/app/main.dart',
          '/s3/prod/b/k',
        ]) {
          expect(
            await host.decide(endpoint, tool('fs_write'), {'path': forbiddenPath, 'content': 'x'}),
            EffectiveToolDecision.deny,
            reason: 'fs_write must be denied for $forbiddenPath',
          );
          final execBlocked = jsonDecode(
            await host.executeWithContext(
              endpoint,
              tool('fs_write'),
              {'path': forbiddenPath, 'content': 'x'},
              _noopContext(),
            ),
          ) as Map<String, dynamic>;
          expect(execBlocked['ok'], isFalse);
          expect(execBlocked['error_code'], 'policyBlocked');
        }

        // Blocked: fs_delete everywhere (including the target plan).
        expect(
          await host.decide(endpoint, tool('fs_delete'), {'path': '/plans/auth-refactor.md'}),
          EffectiveToolDecision.deny,
        );
        final delBlocked = jsonDecode(
          await host.executeWithContext(
            endpoint,
            tool('fs_delete'),
            {'path': '/plans/auth-refactor.md'},
            _noopContext(),
          ),
        ) as Map<String, dynamic>;
        expect(delBlocked['error_code'], 'policyBlocked');

        // Blocked: indirect mutations via sandbox_exec (sh/js/python/ssh/companion) and invoke_script.
        for (final rt in ['sh', 'js', 'python', 'ssh', 'companion']) {
          expect(
            await host.decide(endpoint, tool('sandbox_exec'), {'runtime': rt, 'script': 'echo x'}),
            EffectiveToolDecision.deny,
            reason: 'sandbox_exec($rt) must be denied under plan read-only lock',
          );
          final execRes = jsonDecode(
            await host.executeWithContext(
              endpoint,
              tool('sandbox_exec'),
              {'runtime': rt, 'script': 'echo x'},
              _noopContext(),
            ),
          ) as Map<String, dynamic>;
          expect(execRes['error_code'], 'policyBlocked');
        }

        expect(
          await host.decide(endpoint, tool('invoke_script'), {'name': 'deploy'}),
          EffectiveToolDecision.deny,
        );

        // Allowed read-only inner tool stays allowed.
        expect(
          await host.decide(endpoint, tool('noklyr_ssh_exec_readonly'), {'command': 'uptime'}),
          EffectiveToolDecision.allow,
        );

        // sandbox_test_ui stays allowed on /projects/app/index.html but NEVER saves a PNG file.
        await vfs.workspace.write(VfsPath.parse('/projects/app/index.html'), '<h1>Hi</h1>');
        final uiOut = jsonDecode(
          await host.executeWithContext(
            endpoint,
            tool('sandbox_test_ui'),
            {'path': '/projects/app/index.html', 'save_screenshot': true},
            _noopContext(),
          ),
        ) as Map<String, dynamic>;
        expect(uiOut['ok'], isTrue);
        expect(uiOut['screenshot_vfs_path'], isNull);
        final savedPreviews = await vfs.glob('**/*.png', basePath: '/artifacts');
        expect(savedPreviews, isEmpty);
      });

      // After runWithAccessLock finishes, VFS returns to unrestricted.
      expect(vfs.accessLock.readOnly, isFalse);
      expect(
        await host.decide(endpoint, tool('fs_write'), {'path': '/artifacts/free.md', 'content': 'ok'}),
        EffectiveToolDecision.allow,
      );
    });

    test('HarnessEngine emits structured RunToolExecution metadata & applies per-run accessLock', () async {
      await workspace.write(VfsPath.parse('/projects/app/index.html'), '<h1>Hello</h1>');
      final conv = await agentRepo.createConversation(endpointId: endpoint.id, title: 'plan-run');
      final gateway = _ScriptedTimelineGateway([
        [
          const AgentToolCallEvent(
            toolCallId: 'c_write',
            name: 'fs_write',
            input: '{"path":"/plans/rollout.md","content":"# Rollout\\n- alpha\\n"}',
          ),
          const AgentToolCallEvent(
            toolCallId: 'c_edit',
            name: 'fs_edit',
            input: '{"path":"/plans/rollout.md","old_text":"alpha","new_text":"beta"}',
          ),
          const AgentToolCallEvent(
            toolCallId: 'c_blocked',
            name: 'sandbox_exec',
            input: '{"runtime":"sh","script":"touch /tmp/nope"}',
          ),
          const AgentDoneEvent(stopReason: 'tool_use'),
        ],
      ]);

      final engine = HarnessEngine(
        repository: agentRepo,
        tools: host,
        models: gateway,
      );

      final events = await engine
          .start(
            endpoint: endpoint,
            conversationId: conv.id,
            prompt: 'Write rollout plan',
            accessLock: VfsAccessLock.readOnlyExcept(
              allowedWritePaths: ['/plans/rollout.md'],
            ),
          )
          .toList();

      // Lock must be cleanly restored after run ends.
      expect(vfs.accessLock.readOnly, isFalse);

      final toolEvents = [
        for (final e in events.whereType<RunToolExecution>()) e.metadata,
      ];

      final writeDone = toolEvents.lastWhere((m) => m.toolCallId == 'c_write');
      expect(writeDone.status, ToolExecutionStatus.ok);
      expect(writeDone.path, '/plans/rollout.md');
      expect(writeDone.diff, contains('+# Rollout'));
      expect(writeDone.durationMs, isNotNull);

      final editDone = toolEvents.lastWhere((m) => m.toolCallId == 'c_edit');
      expect(editDone.status, ToolExecutionStatus.ok);
      expect(editDone.path, '/plans/rollout.md');
      expect(editDone.diff, contains('-- alpha'));
      expect(editDone.diff, contains('+- beta'));
      expect(editDone.durationMs, isNotNull);

      final blockedDone = toolEvents.lastWhere((m) => m.toolCallId == 'c_blocked');
      expect(blockedDone.status, ToolExecutionStatus.denied);
      expect(blockedDone.errorCode, 'policyBlocked');

      // Also verify parseToolOutputMetadata handles sandbox_test_ui / noklyr_preview_render screenshots.
      final previewMeta = HarnessEngine.parseToolOutputMetadata(
        toolCallId: 'c_preview',
        toolName: 'noklyr_preview_render',
        output: jsonEncode({
          'ok': true,
          'status': 'ok',
          'screenshot_path': 'artifact://game/1/previews/snake.png',
          'duration_ms': 142,
        }),
      );
      expect(previewMeta.status, ToolExecutionStatus.ok);
      expect(previewMeta.screenshotPath, 'artifact://game/1/previews/snake.png');
      expect(previewMeta.durationMs, 142);
    });
  });
}
