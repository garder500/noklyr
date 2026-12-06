import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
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
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/sandbox/views/sandbox_runtimes_view.dart';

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
      const CodeSandboxResult(ok: true, result: 'noop');
}

class _StubInnerHost implements ContextualToolHost {
  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async =>
      const [];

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
      '';

  @override
  Future<String> executeWithContext(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
    ToolExecutionContext context,
  ) async =>
      '';

  @override
  List<String> get issues => const [];

  @override
  Future<String?> systemPromptSuffix(AgentEndpoint endpoint) async => null;
}

class _MultimodalScriptedGateway implements ModelGateway {
  final List<List<AgentAttachment>> capturedAttachments = [];
  int _step = 0;

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) {
    capturedAttachments.add(attachments);
    _step++;
    if (_step == 1) {
      return Stream.fromIterable(const [
        AgentToolCallEvent(
          toolCallId: 'call_ui_1',
          name: 'sandbox_test_ui',
          input: '{"path":"/projects/app/index.html","steps":[{"action":"click","selector":"#go"}]}',
        ),
        AgentDoneEvent(stopReason: 'tool_use'),
      ]);
    }
    return Stream.fromIterable(const [
      AgentTextDeltaEvent('Screenshot verified!'),
      AgentDoneEvent(stopReason: 'end_turn'),
    ]);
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

void main() {
  group('Lot 2 Unified Sandbox & Auto-Test', () {
    late Directory wsDir;
    late Directory runtimesDir;
    late WorkspaceStore workspace;
    late NoklyrDatabase db;
    late NodesRepository nodesRepo;
    late AgentRepository agentRepo;

    setUp(() async {
      wsDir = await Directory.systemTemp.createTemp('noklyr_sb_ws_');
      runtimesDir = await Directory.systemTemp.createTemp('noklyr_sb_rt_');
      workspace = WorkspaceStore(rootDir: wsDir);
      await workspace.ensureInitialized();
      db = NoklyrDatabase.memory();
      nodesRepo = NodesRepository(database: db);
      agentRepo = AgentRepository(database: db);
    });

    tearDown(() async {
      await db.close();
      if (await wsDir.exists()) await wsDir.delete(recursive: true);
      if (await runtimesDir.exists()) await runtimesDir.delete(recursive: true);
    });

    test('SandboxRuntimeManager downloads Pyodide core files atomically and deletes cleanly', () async {
      final client = MockClient((req) async {
        final name = req.url.pathSegments.last;
        return switch (name) {
          'pyodide.asm.wasm' =>
            http.Response.bytes([0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00], 200),
          'python_stdlib.zip' =>
            http.Response.bytes([0x50, 0x4B, 0x03, 0x04, 0x14, 0x00], 200),
          'pyodide-lock.json' => http.Response('{"info":{"version":"0.26.4"}}', 200),
          'pyodide.js' || 'pyodide.asm.js' => http.Response('// $name\nconsole.log("ok");', 200),
          _ => http.Response('missing', 404),
        };
      });

      final mgr = SandboxRuntimeManager(
        runtimesRoot: runtimesDir,
        httpClient: client,
      );
      expect(await mgr.isPyodideInstalled(), isFalse);

      final progresses = <PyodideDownloadProgress>[];
      final status = await mgr.downloadPyodide(onProgress: progresses.add);
      expect(status.pyodideInstalled, isTrue);
      expect(status.pyodideSizeBytes, greaterThan(0));
      expect(await mgr.isPyodideInstalled(), isTrue);
      expect(progresses.last.completedFiles, SandboxRuntimeManager.pyodideCoreFiles.length);

      await mgr.deletePyodide();
      expect(await mgr.isPyodideInstalled(), isFalse);
    });

    test('Workspace-anchored sh execution reads/writes workspace files and blocks escape', () async {
      final runner = ScriptRunnerService(
        nodesRepository: nodesRepo,
        workspaceStore: workspace,
      );
      await workspace.write(VfsPath.parse('/projects/demo/input.txt'), 'hello-vfs');

      final res = await runner.run(
        runtime: DynamicToolRuntime.sh,
        cwd: '/projects/demo',
        script: 'cat input.txt && printf "from-sh" > out.txt',
      );
      expect(res['exitCode'], 0);
      expect(res['stdout'], 'hello-vfs');
      final out = await workspace.read(VfsPath.parse('/projects/demo/out.txt'));
      expect(out.content, 'from-sh');

      await expectLater(
        () => runner.run(
          runtime: DynamicToolRuntime.sh,
          cwd: '/projects/../outside',
          script: 'pwd',
        ),
        throwsA(isA<VfsException>()),
      );
    });

    test('compileUiStepsToJs & SandboxService.testUi save PNG + forward screenshot into next LLM step', () async {
      final compiled = VisualPreviewService.compileUiStepsToJs(const [
        {'action': 'wait_for', 'selector': '#btn', 'ms': 1200},
        {'action': 'click', 'selector': '#btn'},
        {'action': 'type', 'selector': '#name', 'value': 'Noklyr'},
        {'action': 'assert_exists', 'selector': '#done'},
        {'action': 'assert_text', 'selector': '#done', 'contains': 'OK'},
      ]);
      expect(compiled, contains('waitFor("#btn"'));
      expect(compiled, contains('click("#btn")'));
      expect(compiled, contains('type("#name", "Noklyr")'));
      expect(compiled, contains('includes("OK")'));

      await workspace.write(
        VfsPath.parse('/projects/app/index.html'),
        '<html><body><button id="go">Go</button><script src="./app.js"></script></body></html>',
      );

      String? capturedBasePath;
      String? capturedWorkspaceDir;
      String? capturedAllowedSubfolder;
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
        }) async {
          capturedWorkspaceDir = workspaceDir;
          capturedAllowedSubfolder = allowedSubfolder;
          capturedBasePath = basePath;
          return const WebViewCaptureResult(
            pngBase64: _tinyPngBase64,
            width: 390,
            height: 844,
            cssWidth: 390,
            cssHeight: 844,
            nonBlankPercent: 64,
            consoleLogs: ['Button clicked'],
            consoleErrors: [],
            assertions: [
              {'ok': true, 'message': 'Rendered cleanly'},
            ],
            domMetrics: {'horizontalOverflowPx': 0, 'canvasCount': 1},
          );
        },
      );

      final sandbox = SandboxService(
        workspace: workspace,
        scriptRunner: ScriptRunnerService(
          nodesRepository: nodesRepo,
          workspaceStore: workspace,
        ),
        visualPreview: preview,
        agentRepository: agentRepo,
      );

      final host = FileDrivenToolHost(
        vfs: NoklyrVfs(workspace: workspace),
        inner: CodeModeToolHost(inner: _StubInnerHost(), sandbox: _NoopSandbox()),
        sandboxService: sandbox,
      );

      final ep = await agentRepo.createEndpoint(
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
        toolCallingMode: ToolCallingMode.fileDriven,
        executionMode: AgentExecutionMode.policy,
      );
      final conv = await agentRepo.createConversation(endpointId: ep.id, title: 't');
      final gateway = _MultimodalScriptedGateway();
      final engine = HarnessEngine(
        repository: agentRepo,
        tools: host,
        models: gateway,
      );

      await engine
          .start(
            endpoint: ep,
            conversationId: conv.id,
            prompt: 'Test app UI',
          )
          .drain<void>();

      expect(capturedWorkspaceDir, wsDir.path);
      expect(capturedAllowedSubfolder, '/projects/app');
      expect(capturedBasePath, '/projects/app');
      expect(gateway.capturedAttachments, hasLength(2));
      expect(gateway.capturedAttachments[0], isEmpty);
      expect(gateway.capturedAttachments[1], hasLength(1));
      expect(gateway.capturedAttachments[1].single.isImage, isTrue);
      expect(gateway.capturedAttachments[1].single.base64Data, _tinyPngBase64);

      final savedFiles = await workspace.glob(
        '**/*.png',
        basePath: VfsPath.parse('/artifacts/previews'),
      );
      expect(savedFiles, isNotEmpty);
    });

    test('OpenAI request builder appends tool screenshot in follow-up user message', () {
      final ep = AgentEndpoint(
        id: 'oai1',
        label: 'GPT',
        baseUrl: 'https://api.openai.com/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'gpt-4o',
        createdAt: DateTime.utc(2026),
      );
      final history = [
        AgentMessage(
          id: 'm1',
          endpointId: ep.id,
          conversationId: 'c1',
          role: AgentMessageRole.user,
          content: 'Check UI',
          createdAt: DateTime.utc(2026),
        ),
        AgentMessage(
          id: 'm2',
          endpointId: ep.id,
          conversationId: 'c1',
          role: AgentMessageRole.tool,
          content: 'sandbox_test_ui',
          toolCallId: 'tc_1',
          toolName: 'sandbox_test_ui',
          toolInput: '{"path":"/projects/app/index.html"}',
          toolOutput: '{"ok":true}',
          stepId: 's1',
          createdAt: DateTime.utc(2026),
        ),
      ];
      final body = AgentClientService.buildOpenAiRequestBody(
        endpoint: ep,
        history: history,
        latestAttachments: const [
          AgentAttachment(
            name: 'ui_test.png',
            mimeType: 'image/png',
            base64Data: _tinyPngBase64,
            isImage: true,
          ),
        ],
      );
      final msgs = body['messages'] as List<dynamic>;
      expect((msgs.last as Map)['role'], 'user');
      final parts = (msgs.last as Map)['content'] as List<dynamic>;
      expect(parts.any((p) => (p as Map)['type'] == 'image_url'), isTrue);
      // Original user message stays intact as plain text.
      expect((msgs.first as Map)['content'], 'Check UI');
    });

    test('FileDrivenToolHost enforces granular policies for sandbox_exec and sandbox_test_ui', () async {
      final runner = ScriptRunnerService(
        nodesRepository: nodesRepo,
        workspaceStore: workspace,
        jsRunnerOverride: ({
          required String script,
          required Map<String, dynamic> args,
          String? cwd,
          required int timeoutSeconds,
        }) async =>
            {'ok': true, 'result': 42},
        pythonRunnerOverride: ({
          required String script,
          required Map<String, dynamic> args,
          String? cwd,
          required int timeoutSeconds,
        }) async =>
            {'ok': true, 'stdout': 'py-ok'},
      );
      final sandbox = SandboxService(
        workspace: workspace,
        scriptRunner: runner,
        visualPreview: VisualPreviewService(),
      );
      final host = FileDrivenToolHost(
        vfs: NoklyrVfs(workspace: workspace),
        inner: CodeModeToolHost(inner: _StubInnerHost(), sandbox: _NoopSandbox()),
        sandboxService: sandbox,
      );

      final ep = AgentEndpoint(
        id: 'ep1',
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
        executionMode: AgentExecutionMode.policy,
        toolCallingMode: ToolCallingMode.fileDriven,
        createdAt: DateTime.utc(2026),
      );

      final cat = await host.catalog(ep);
      final names = [for (final t in cat) t.name];
      expect(names, containsAll(['sandbox_exec', 'sandbox_test_ui']));

      final sandboxExecDef = cat.firstWhere((t) => t.name == 'sandbox_exec');
      final sandboxUiDef = cat.firstWhere((t) => t.name == 'sandbox_test_ui');

      expect(
        await host.decide(ep, sandboxUiDef, {'html': '<p>hi</p>'}),
        EffectiveToolDecision.allow,
      );
      expect(
        await host.decide(ep, sandboxExecDef, {'runtime': 'js', 'script': 'return 1;'}),
        EffectiveToolDecision.allow,
      );
      expect(
        await host.decide(ep, sandboxExecDef, {'runtime': 'python', 'script': 'print(1)'}),
        EffectiveToolDecision.allow,
      );
      expect(
        await host.decide(ep, sandboxExecDef, {'runtime': 'sh', 'script': 'ls'}),
        EffectiveToolDecision.confirm,
      );
      expect(
        await host.decide(ep, sandboxExecDef, {'runtime': 'companion', 'script': 'ls'}),
        EffectiveToolDecision.confirm,
      );

      final lockedNode = await nodesRepo.createNode(
        label: 'locked-prod',
        host: '10.0.0.5',
        username: 'deploy',
        authKind: SshAuthKind.ed25519Key,
      );
      await nodesRepo.updateNode(
        lockedNode.copyWith(mcpExecPolicy: ToolPolicy.deny),
      );
      expect(
        await host.decide(ep, sandboxExecDef, {
          'runtime': 'ssh',
          'node': 'locked-prod',
          'script': 'uptime',
        }),
        EffectiveToolDecision.deny,
      );

      final outJs = jsonDecode(
        await host.execute(sandboxExecDef, {'runtime': 'js', 'script': 'return 42;'}),
      ) as Map<String, dynamic>;
      expect(outJs['result'], 42);
      final outPy = jsonDecode(
        await host.execute(sandboxExecDef, {'runtime': 'python', 'script': 'print("hi")'}),
      ) as Map<String, dynamic>;
      expect(outPy['stdout'], 'py-ok');
    });

    testWidgets('SandboxRuntimesView renders at 360dp 1.3x scale without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final mgr = SandboxRuntimeManager(runtimesRoot: runtimesDir);
      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: SandboxRuntimesView(runtimeManager: mgr),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump();
        if (!tester.any(find.byType(CircularProgressIndicator))) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Python 3 (Pyodide WASM)'), findsOneWidget);
      expect(find.text('Télécharger Pyodide'), findsOneWidget);
    });

    test('SandboxRuntimeManager cleans partial files on error, rejects corruption, and resumes cleanly', () async {
      final validAssets = <String, List<int>>{
        'pyodide.js': utf8.encode('// pyodide.js\nconsole.log("ok");'),
        'pyodide.asm.js': utf8.encode('// pyodide.asm.js\nconsole.log("ok");'),
        'pyodide.asm.wasm': [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00],
        'python_stdlib.zip': [0x50, 0x4B, 0x03, 0x04, 0x14, 0x00],
        'pyodide-lock.json': utf8.encode('{"info":{"version":"0.26.4"}}'),
      };

      // 0. Network interruption mid-stream leaves no .tmp file and keeps isPyodideInstalled() == false.
      final dropClient = _StreamDropHttpClient(
        assets: validAssets,
        dropOnFile: 'pyodide.asm.wasm',
      );
      final dropMgr = SandboxRuntimeManager(
        runtimesRoot: runtimesDir,
        httpClient: dropClient,
      );
      await expectLater(dropMgr.downloadPyodide(), throwsA(isA<SocketException>()));
      expect(await dropMgr.isPyodideInstalled(), isFalse);
      final leftoverAfterDrop = dropMgr.pyodideDirectory
          .listSync()
          .where((e) => e.path.contains('.tmp.'))
          .toList();
      expect(leftoverAfterDrop, isEmpty);

      // 1. Corrupt WASM payload is rejected and leaves no .tmp or .ready.json.
      final corruptMgr = SandboxRuntimeManager(
        runtimesRoot: runtimesDir,
        httpClient: MockClient((req) async {
          final name = req.url.pathSegments.last;
          if (name == 'pyodide.asm.wasm') {
            return http.Response('<html>502 Bad Gateway</html>', 200);
          }
          return http.Response.bytes(validAssets[name] ?? const [], 200);
        }),
      );
      await expectLater(corruptMgr.downloadPyodide(), throwsFormatException);
      expect(await corruptMgr.isPyodideInstalled(), isFalse);
      final leftoverTmp = corruptMgr.pyodideDirectory
          .listSync()
          .where((e) => e.path.contains('.tmp.'))
          .toList();
      expect(leftoverTmp, isEmpty);

      // 2. Retry resumes cleanly, skipping already-verified pyodide.js & pyodide.asm.js.
      final requested = <String>[];
      final resumeMgr = SandboxRuntimeManager(
        runtimesRoot: runtimesDir,
        httpClient: MockClient((req) async {
          final name = req.url.pathSegments.last;
          requested.add(name);
          return http.Response.bytes(validAssets[name] ?? const [], 200);
        }),
      );
      final status = await resumeMgr.downloadPyodide();
      expect(status.pyodideInstalled, isTrue);
      expect(requested, isNot(contains('pyodide.js')));
      expect(requested, isNot(contains('pyodide.asm.js')));
      expect(requested, containsAll(['pyodide.asm.wasm', 'python_stdlib.zip', 'pyodide-lock.json']));
      expect(await resumeMgr.isPyodideInstalled(), isTrue);

      // 3. Corrupted cached file invalidates isPyodideInstalled().
      await File('${resumeMgr.pyodideDirectory.path}/pyodide.asm.wasm')
          .writeAsBytes(const [1, 2, 3, 4]);
      expect(await resumeMgr.isPyodideInstalled(), isFalse);
    });

    test('sh sandbox kills child process on timeout and user cancellation and reports omitted bytes/lines', () async {
      final runner = ScriptRunnerService(
        nodesRepository: nodesRepo,
        workspaceStore: workspace,
      );

      // Timeout kills sleeping child quickly (1s timeout on 10s sleep).
      final sw = Stopwatch()..start();
      final timedOutRes = await runner.run(
        runtime: DynamicToolRuntime.sh,
        cwd: '/projects',
        timeoutSeconds: 1,
        script: 'echo started && sleep 10',
      );
      sw.stop();
      expect(timedOutRes['ok'], isFalse);
      expect(timedOutRes['timedOut'], isTrue);
      expect(timedOutRes['status'], 'timeout');
      expect(sw.elapsedMilliseconds, lessThan(4500));

      // Cancellation token kills child immediately.
      final cancelToken = CodeSandboxCancellationToken();
      Timer(const Duration(milliseconds: 120), () => cancelToken.cancel());
      final cancelSw = Stopwatch()..start();
      final cancelRes = await runner.run(
        runtime: DynamicToolRuntime.sh,
        cwd: '/projects',
        timeoutSeconds: 15,
        cancellationToken: cancelToken,
        script: 'sleep 10',
      );
      cancelSw.stop();
      expect(cancelRes['ok'], isFalse);
      expect(cancelRes['cancelled'], isTrue);
      expect(cancelRes['status'], 'cancelled');
      expect(cancelSw.elapsedMilliseconds, lessThan(3000));

      // Huge stdout is bounded & truncated with omitted line/byte counts.
      final hugeRes = await runner.run(
        runtime: DynamicToolRuntime.sh,
        cwd: '/projects',
        timeoutSeconds: 10,
        script: 'i=0; while [ \$i -lt 1500 ]; do echo "log_line_\$i abcdefghijklmnopqrstuvwxyz"; i=\$((i+1)); done',
      );
      expect(hugeRes['ok'], isTrue);
      expect(hugeRes['truncated'], isTrue);
      expect(hugeRes['omitted_stdout_bytes'], greaterThan(0));
      expect(hugeRes['omitted_stdout_lines'], greaterThan(0));
      expect(hugeRes['stdout'].toString(), contains('bytes omitted'));
    });

    test('WebView https://noklyr.local/ enforces strict subfolder confinement and blocks /SOUL.md', () async {
      await workspace.write(VfsPath.parse('/minigames/snake/index.html'), '<h1>Snake</h1>');
      await workspace.write(VfsPath.parse('/projects/app/index.html'), '<h1>App</h1>');
      await workspace.write(VfsPath.parse('/artifacts/chart.svg'), '<svg></svg>');

      final gameConf = SandboxService.resolvePreviewConfinement(
        VfsPath.parse('/minigames/snake/index.html'),
      );
      expect(gameConf.allowedSubfolder, '/minigames/snake');
      expect(
        SandboxService.isPreviewRequestAllowed(
          '/minigames/snake/assets/sprite.png',
          allowedSubfolder: gameConf.allowedSubfolder,
        ),
        isTrue,
      );
      // Must strictly block sensitive workspace files, other games, mounts & traversal.
      const forbiddenRequests = [
        '/SOUL.md',
        '/MEMORY.md',
        '/skills/code-review/SKILL.md',
        '/plans/secret.md',
        '/s3/prod/bucket/key',
        '/nodes/vps/etc/passwd',
        '/companion/pc/repo/main.dart',
        '/minigames/other/index.html',
        '/minigames/snake_sibling/index.html',
        '/minigames/snake/../../SOUL.md',
        '/minigames/snake/%2e%2e/%2e%2e/SOUL.md',
        '/minigames/snake/%252e%252e/MEMORY.md',
      ];
      for (final req in forbiddenRequests) {
        expect(
          SandboxService.isPreviewRequestAllowed(
            req,
            allowedSubfolder: gameConf.allowedSubfolder,
          ),
          isFalse,
          reason: 'Should block $req from ${gameConf.allowedSubfolder}',
        );
      }

      // Inline HTML (allowedSubfolder == null) exposes zero workspace files.
      expect(
        SandboxService.isPreviewRequestAllowed('/artifacts/chart.svg', allowedSubfolder: null),
        isFalse,
      );

      // Previewing /SOUL.md or /MEMORY.md directly via SandboxService.testUi is denied.
      final sandbox = SandboxService(
        workspace: workspace,
        scriptRunner: ScriptRunnerService(
          nodesRepository: nodesRepo,
          workspaceStore: workspace,
        ),
        visualPreview: VisualPreviewService(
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
                nonBlankPercent: 50,
              ),
        ),
      );

      await expectLater(
        () => sandbox.testUi(path: '/SOUL.md'),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.permissionDenied),
        ),
      );
      await expectLater(
        () => sandbox.testUi(path: '/MEMORY.md'),
        throwsA(
          isA<VfsException>()
              .having((e) => e.code, 'code', VfsErrorCode.permissionDenied),
        ),
      );
    });

    test('VisualPreviewService cancels native WebView session and bounds huge console logs', () async {
      final methods = <String>[];
      const channel = MethodChannel('com.noklyr.app/webview_cancel_test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'captureRender') {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          return null;
        }
        return true;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final preview = VisualPreviewService(webViewChannel: channel);
      final token = CodeSandboxCancellationToken();
      Timer(const Duration(milliseconds: 40), () => token.cancel());

      await expectLater(
        () => preview.inspect(
          targetLabel: 'inline',
          rawHtml: '<p>hi</p>',
          skipVisionReview: true,
          cancellationToken: token,
        ),
        throwsStateError,
      );
      expect(methods, containsAll(['captureRender', 'cancelSandboxSession']));

      final hugeLogPreview = VisualPreviewService(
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
            WebViewCaptureResult(
              pngBase64: _tinyPngBase64,
              width: 390,
              height: 844,
              cssWidth: 390,
              cssHeight: 844,
              nonBlankPercent: 50,
              consoleLogs: List.generate(120, (i) => 'entry_$i ${'x' * 220}'),
              omittedConsoleLogs: 12,
            ),
      );
      final report = await hugeLogPreview.inspect(
        targetLabel: 'inline',
        rawHtml: '<p>logs</p>',
        skipVisionReview: true,
      );
      final json = report.toJson();
      final telemetry = json['render_telemetry'] as Map<String, dynamic>;
      expect(telemetry['console_truncated'], isTrue);
      expect(telemetry['omitted_console_logs'], greaterThan(12));
      expect(
        telemetry['console_truncation_notice'].toString(),
        contains('bytes omitted'),
      );
    });
  });
}

class _StreamDropHttpClient extends http.BaseClient {
  _StreamDropHttpClient({
    required this.assets,
    required this.dropOnFile,
  });

  final Map<String, List<int>> assets;
  final String dropOnFile;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final name = request.url.pathSegments.last;
    if (name == dropOnFile) {
      final stream = Stream<List<int>>.fromFutures([
        Future.value([0x00, 0x61]),
        Future<List<int>>.error(const SocketException('Connection reset')),
      ]);
      return http.StreamedResponse(stream, 200);
    }
    final bytes = assets[name] ?? const <int>[];
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      200,
      contentLength: bytes.length,
    );
  }
}
