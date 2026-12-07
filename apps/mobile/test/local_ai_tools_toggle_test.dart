import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/data/services/app_docs.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_controller.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_providers.dart';
import 'package:noklyr/ui/features/agent/views/agent_view.dart';

class _NoopSandbox implements CodeSandbox {
  @override
  Future<CodeSandboxResult> execute({
    required String sdkPreludeJs,
    required String code,
    required SandboxToolCaller onToolCall,
    Duration timeout = const Duration(seconds: 30),
    CodeSandboxCancellationToken? cancellationToken,
  }) async => const CodeSandboxResult(ok: true, result: 'noop');
}

class _FakePreferences extends AgentPreferences {
  String? value;

  @override
  Future<String?> defaultEndpointId() async => value;

  @override
  Future<void> setDefaultEndpointId(String? endpointId) async =>
      value = endpointId;
}

AgentEndpoint _makeEndpoint({
  required AgentBackendKind kind,
  required bool enableTools,
  ToolCallingMode toolCallingMode = ToolCallingMode.fileDriven,
}) => AgentEndpoint(
  id: 'ep-${kind.name}-$enableTools',
  label: 'Assistant',
  baseUrl: kind == AgentBackendKind.localOnDevice
      ? 'aicore'
      : 'https://api.example.test',
  kind: kind,
  model: kind == AgentBackendKind.localOnDevice ? 'gemma-e2b' : 'deepseek-chat',
  executionMode: AgentExecutionMode.policy,
  toolCallingMode: toolCallingMode,
  enableTools: enableTools,
  createdAt: DateTime.utc(2026, 12, 7),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late NoklyrDatabase db;
  late AgentRepository agentRepo;
  late LocalToolsRegistry registry;
  late CodeModeToolHost codeHost;
  late FileDrivenToolHost fileHost;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('noklyr_tools_toggle');
    final store = WorkspaceStore(rootDir: root);
    await store.ensureInitialized();
    final vfs = NoklyrVfs(workspace: store);
    db = NoklyrDatabase.memory();
    agentRepo = AgentRepository(database: db);
    registry = LocalToolsRegistry(
      nodesRepository: NodesRepository(database: db),
      storageRepository: StorageRepository(database: db),
      agentRepository: agentRepo,
      cockpitRepository: CockpitRepository(database: db),
    );
    codeHost = CodeModeToolHost(
      inner: LocalToolsHost(registry),
      sandbox: _NoopSandbox(),
    );
    fileHost = FileDrivenToolHost(vfs: vfs, inner: codeHost);
  });

  tearDown(() async {
    AgentClientService.forceAndroidForTest = false;
    await db.close();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('disabling enableTools clears catalogs, suffixes, and denies calls across all hosts', () async {
    const sampleTool = HarnessToolDefinition(
      name: 'web_search',
      description: 'Search',
      inputSchema: {},
      source: HarnessToolSource.localWeb,
    );

    final disabledLocal = _makeEndpoint(
      kind: AgentBackendKind.localOnDevice,
      enableTools: false,
      toolCallingMode: ToolCallingMode.fileDriven,
    );
    expect(await registry.buildToolCatalog(disabledLocal), isEmpty);
    expect(await fileHost.catalog(disabledLocal), isEmpty);
    expect(await fileHost.systemPromptSuffix(disabledLocal), isNull);
    expect(
      await fileHost.decide(disabledLocal, sampleTool, const {}),
      EffectiveToolDecision.deny,
    );

    final disabledCode = _makeEndpoint(
      kind: AgentBackendKind.anthropic,
      enableTools: false,
      toolCallingMode: ToolCallingMode.code,
    );
    expect(await codeHost.catalog(disabledCode), isEmpty);
    expect(await codeHost.systemPromptSuffix(disabledCode), isNull);
    expect(
      await codeHost.decide(disabledCode, sampleTool, const {}),
      EffectiveToolDecision.deny,
    );

    expect(
      AppDocs.composeSuffix(soulSuffix: 'SOUL', includeCapabilities: false),
      'SOUL',
    );
  });

  test('buildLocalPrompt omits run_tool & <tool_call> instructions when enableTools is false', () {
    const tools = [
      HarnessToolDefinition(
        name: 'mcp__bot-creator__list_bots',
        description: 'List bots',
        inputSchema: {'type': 'object'},
        source: HarnessToolSource.externalMcp,
        mcpServerId: 'srv-1',
        remoteToolName: 'list_bots',
      ),
    ];
    final history = [
      AgentMessage(
        id: 'm1',
        endpointId: 'ep',
        conversationId: 'c1',
        role: AgentMessageRole.user,
        content: 'Bonjour',
        createdAt: DateTime.utc(2026),
      ),
    ];

    final enabledPrompt = AgentClientService.buildLocalPrompt(
      endpoint: _makeEndpoint(
        kind: AgentBackendKind.localOnDevice,
        enableTools: true,
      ),
      history: history,
      tools: tools,
    );
    expect(enabledPrompt, contains('<tool_call>'));
    expect(enabledPrompt, contains('run_tool'));

    final disabledPrompt = AgentClientService.buildLocalPrompt(
      endpoint: _makeEndpoint(
        kind: AgentBackendKind.localOnDevice,
        enableTools: false,
      ),
      history: history,
      tools: tools,
    );
    expect(disabledPrompt, isNot(contains('<tool_call>')));
    expect(disabledPrompt, isNot(contains('run_tool')));
  });

  test('streamLocalOnDevice neither force-routes nor parses <tool_call> when enableTools is false', () async {
    AgentClientService.forceAndroidForTest = true;
    const channel = MethodChannel('com.noklyr.app/aicore');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      return 'Bonjour sans outils ! <tool_call>{"name":"run_tool","arguments":{"query":"bots"}}</tool_call>';
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    const tools = [
      HarnessToolDefinition(
        name: 'mcp__bot-creator__list_bots',
        description: 'List bots',
        inputSchema: {'type': 'object'},
        source: HarnessToolSource.externalMcp,
        mcpServerId: 'srv-1',
        remoteToolName: 'list_bots',
      ),
    ];
    final history = [
      AgentMessage(
        id: 'm1',
        endpointId: 'ep',
        conversationId: 'c1',
        role: AgentMessageRole.user,
        content: 'Utilise mon mcp bot-creator pour lister mes bots',
        createdAt: DateTime.utc(2026),
      ),
    ];

    final client = AgentClientService();

    // When enableTools is true: force-routes immediately to run_tool.
    final eventsOn = await client
        .streamLocalOnDevice(
          endpoint: _makeEndpoint(
            kind: AgentBackendKind.localOnDevice,
            enableTools: true,
          ),
          history: history,
          tools: tools,
        )
        .toList();
    expect(
      eventsOn.whereType<AgentToolCallEvent>().map((e) => e.name),
      contains('run_tool'),
    );

    // When enableTools is false: NO forced route and NO parsed <tool_call>.
    final eventsOff = await client
        .streamLocalOnDevice(
          endpoint: _makeEndpoint(
            kind: AgentBackendKind.localOnDevice,
            enableTools: false,
          ),
          history: history,
          tools: tools,
        )
        .toList();
    expect(eventsOff.whereType<AgentToolCallEvent>(), isEmpty);
    expect(
      eventsOff.whereType<AgentTextDeltaEvent>().map((e) => e.delta).join(),
      contains('Bonjour sans outils'),
    );
  });

  test('AgentEndpointFormController defaults enableTools to false for new local assistants', () {
    final form = AgentEndpointFormController();
    expect(form.enableTools, isTrue);

    form.switchProvider(AgentProviderPreset.local);
    expect(form.isLocal, isTrue);
    expect(form.enableTools, isFalse);

    form.switchProvider(AgentProviderPreset.anthropic);
    expect(form.isLocal, isFalse);
    expect(form.enableTools, isTrue);

    // Explicit user choice is preserved across provider switches.
    form.setEnableTools(true);
    form.switchProvider(AgentProviderPreset.local);
    expect(form.enableTools, isTrue);
    form.dispose();

    // Existing endpoint preserves its persisted setting on edit.
    final editForm = AgentEndpointFormController(
      initialEndpoint: _makeEndpoint(
        kind: AgentBackendKind.localOnDevice,
        enableTools: true,
      ),
    );
    expect(editForm.enableTools, isTrue);
    editForm.dispose();
  });

  testWidgets('AgentViewModel.setToolsEnabled and + sheet toggle persist pure chat mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final vm = AgentViewModel(
      repository: agentRepo,
      toolsRegistry: registry,
      preferences: _FakePreferences(),
    );
    await vm.initialize();
    await vm.addEndpoint(
      label: 'Gemma local',
      baseUrl: '/models/gemma.litertlm',
      kind: AgentBackendKind.localOnDevice,
      enableTools: true,
    );
    expect(vm.selectedEndpoint!.enableTools, isTrue);
    expect(vm.activeTools, isNotEmpty);

    await tester.pumpWidget(
      MaterialApp(
        theme: NoklyrTheme.dark(),
        home: AgentView(viewModel: vm),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }

    // Open composer `+` sheet and toggle tools off.
    await tester.tap(find.byKey(const Key('composer-plus')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('composer-toggle-tools')));
    await tester.pumpAndSettle();

    expect(vm.selectedEndpoint!.enableTools, isFalse);
    expect(vm.activeTools, isEmpty);
    expect(find.textContaining('Chat pur · outils désactivés'), findsOneWidget);

    vm.dispose();
  });
}
