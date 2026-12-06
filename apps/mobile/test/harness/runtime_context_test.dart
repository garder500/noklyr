import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/harness/runtime_context_builder.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

class _CaptureModels implements ModelGateway {
  final List<String?> capturedSuffixes = [];

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) {
    capturedSuffixes.add(systemPromptSuffix);
    return Stream.fromIterable(const [
      AgentTextDeltaEvent('ok'),
      AgentDoneEvent(stopReason: 'end_turn'),
    ]);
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

class _NoopSandbox implements CodeSandbox {
  @override
  Future<CodeSandboxResult> execute({
    required String sdkPreludeJs,
    required String code,
    required Future<String> Function(String rawName, Map<String, dynamic> args)
    onToolCall,
    Duration timeout = const Duration(seconds: 30),
    CodeSandboxCancellationToken? cancellationToken,
  }) async => const CodeSandboxResult(ok: true, result: null);
}

void main() {
  group('RuntimeContextBuilder format helpers', () {
    test('formatDate includes ISO date and weekday without time', () {
      expect(
        RuntimeContextBuilder.formatDate(DateTime.utc(2026, 12, 4, 14, 59)),
        '2026-12-04 (Friday)',
      );
      expect(
        RuntimeContextBuilder.formatDate(DateTime.utc(2026, 12, 6, 0, 1)),
        '2026-12-06 (Sunday)',
      );
    });

    test('formatTimezone formats UTC and local zones without GMT duplication', () {
      expect(
        RuntimeContextBuilder.formatTimezone(DateTime.utc(2026, 12, 4)),
        'UTC+00:00',
      );
      final localFormatted = RuntimeContextBuilder.formatTimezone(
        DateTime(2026, 12, 4, 14, 30),
      );
      expect(localFormatted, matches(RegExp(r'^(.+ \()?UTC[+-]\d{2}:\d{2}\)?$')));
      expect(localFormatted.contains('GMT'), isFalse);
    });
  });

  group('RuntimeContextBuilder & HarnessEngine integration', () {
    late NoklyrDatabase db;
    late AgentRepository agentRepo;
    late NodesRepository nodesRepo;
    late StorageRepository storageRepo;
    late ApiConnectorsRepository connectorsRepo;
    late AutomationsRepository automationsRepo;
    late LocalToolsRegistry registry;

    setUp(() {
      db = NoklyrDatabase.memory();
      agentRepo = AgentRepository(database: db);
      nodesRepo = NodesRepository(database: db);
      storageRepo = StorageRepository(database: db);
      connectorsRepo = ApiConnectorsRepository(database: db);
      automationsRepo = AutomationsRepository(database: db);
      registry = LocalToolsRegistry(
        nodesRepository: nodesRepo,
        storageRepository: storageRepo,
        agentRepository: agentRepo,
        apiConnectorsRepository: connectorsRepo,
        automationsRepository: automationsRepo,
      );
    });

    tearDown(() => db.close());

    test('returns null for localOnDevice and remoteGateway', () async {
      final builder = RuntimeContextBuilder(registry: registry);
      final localEp = AgentEndpoint(
        id: 'local',
        label: 'Gemma',
        baseUrl: '/m.litertlm',
        kind: AgentBackendKind.localOnDevice,
        model: 'gemma-3n',
        createdAt: DateTime(2026),
      );
      final gwEp = AgentEndpoint(
        id: 'gw',
        label: 'ZeroClaw',
        baseUrl: 'wss://gw.example.com',
        kind: AgentBackendKind.remoteGateway,
        createdAt: DateTime(2026),
      );

      expect(await builder.build(localEp), isNull);
      expect(await builder.build(gwEp), isNull);
    });

    test('builds deterministic, secret-free context for remote models', () async {
      await nodesRepo.createNode(
        label: 'z-worker',
        host: '198.51.100.77',
        username: 'root_secret',
        authKind: SshAuthKind.password,
        password: 'ULTRA_SECRET_SSH_PW',
        tags: ['gpu', 'eu'],
      );
      await nodesRepo.createNode(
        label: 'a-manager',
        host: '198.51.100.10',
        username: 'ops',
        authKind: SshAuthKind.ed25519Key,
        tags: ['prod'],
      );

      await storageRepo.createProfile(
        label: 'z-archive',
        provider: S3ProviderPreset.minio,
        endpoint: 'https://secret-s3.internal',
        region: 'us-east-1',
        bucket: 'cold-store',
        accessKeyId: 'AKIA_SECRET_KEY',
        secretAccessKey: 'SECRET_ACCESS_KEY_XYZ',
      );
      await storageRepo.createProfile(
        label: 'a-media',
        provider: S3ProviderPreset.r2,
        endpoint: 'https://r2.internal',
        region: 'auto',
        bucket: 'hot-media',
        accessKeyId: 'R2_KEY',
        secretAccessKey: 'R2_SECRET',
      );

      final enabledMcp = await agentRepo.createExternalMcpServer(
        label: 'Bot Creator',
        url: 'https://mcp.secret.example/mcp',
        authHeader: 'Bearer MCP_TOP_SECRET',
      );
      final disabledMcp = await agentRepo.createExternalMcpServer(
        label: 'Legacy MCP',
        url: 'https://legacy.secret.example/mcp',
      );
      await agentRepo.updateExternalMcpServer(disabledMcp.copyWith(enabled: false));

      await connectorsRepo.createConnector(
        label: 'Billing',
        preset: ApiConnectorPreset.stripe,
        baseUrl: 'https://api.stripe.com',
        secretToken: 'sk_live_SECRET_STRIPE',
      );

      await automationsRepo.createTask(
        title: 'Daily health',
        kind: AutomationKind.sshCheck,
        intervalMinutes: 60,
        nextRunAt: DateTime.utc(2026, 12, 5, 8, 0),
        commandOrPrompt: 'uptime',
      );
      await automationsRepo.createTask(
        title: 'Backup verify',
        kind: AutomationKind.reminder,
        nextRunAt: DateTime.utc(2026, 12, 6, 12, 0),
        commandOrPrompt: 'Check backups',
      );
      final pausedTask = await automationsRepo.createTask(
        title: 'Paused',
        kind: AutomationKind.reminder,
        nextRunAt: DateTime.utc(2026, 12, 7, 12, 0),
        commandOrPrompt: 'Paused reminder',
      );
      await automationsRepo.updateTask(pausedTask.copyWith(enabled: false));

      for (var i = 0; i < 13; i++) {
        final value = switch (i) {
          0 => 'line1\n  line2   trimmed',
          1 => 'long_${'x' * 140}',
          _ => 'val_$i',
        };
        await agentRepo.setMemory('k_${i.toString().padLeft(2, '0')}', value);
      }

      registry.mcpIssues.add('Legacy MCP: disabled');

      final ep = AgentEndpoint(
        id: 'ep-remote',
        label: 'DeepSeek Prod',
        baseUrl: 'https://api.deepseek.com/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-chat',
        apiKey: 'API_ENDPOINT_KEY_SECRET',
        executionMode: AgentExecutionMode.policy,
        toolCallingMode: ToolCallingMode.code,
        enabledMcpServerIds: [enabledMcp.id],
        createdAt: DateTime(2026),
      );

      final morning = RuntimeContextBuilder(
        registry: registry,
        now: () => DateTime.utc(2026, 12, 4, 9, 15, 1),
        localeProvider: () => 'fr_FR',
        osProvider: () => 'android',
      );
      final night = RuntimeContextBuilder(
        registry: registry,
        now: () => DateTime.utc(2026, 12, 4, 23, 59, 59),
        localeProvider: () => 'fr_FR',
        osProvider: () => 'android',
      );

      final text = (await morning.build(ep))!;
      expect(text, await night.build(ep));

      expect(text, startsWith('## Runtime Context'));
      expect(text, contains('Date: 2026-12-04 (Friday) · Timezone: UTC+00:00'));
      expect(
        text,
        contains(
          'Locale: fr_FR · Client: Noklyr Mobile (android) · Formatting: GitHub Flavored Markdown',
        ),
      );
      expect(
        text,
        contains(
          'Assistant: DeepSeek Prod · Model: deepseek-chat · Tools: Code Mode · Policy: Policy (read-only allowed; mutations require approval; DENY blocks)',
        ),
      );
      expect(text, contains('SSH nodes: a-manager [prod], z-worker [gpu, eu]'));
      expect(
        text,
        contains(
          'S3 profiles: a-media (r2 · bucket: hot-media), z-archive (minio · bucket: cold-store)',
        ),
      );
      expect(text, contains('External MCP servers: Bot Creator'));
      expect(text, isNot(contains('External MCP servers: Legacy MCP')));
      expect(text, contains('MCP issues: Legacy MCP: disabled'));
      expect(text, contains('API connectors: Billing (stripe)'));
      expect(text, contains('Active automations: 2 scheduled task(s)'));
      expect(text, contains('k_00=line1 line2 trimmed'));
      expect(text, contains('k_01=long_${'x' * 112}...'));
      expect(text, contains('(+1 more via recall_memory)'));

      // Prompt cache & security checks: no HH:MM timestamps, no secrets.
      for (final forbidden in const [
        '09:15',
        '23:59',
        '198.51.100.77',
        'root_secret',
        'ULTRA_SECRET_SSH_PW',
        'AKIA_SECRET_KEY',
        'SECRET_ACCESS_KEY_XYZ',
        'https://secret-s3.internal',
        'Bearer MCP_TOP_SECRET',
        'https://mcp.secret.example',
        'sk_live_SECRET_STRIPE',
        'https://api.stripe.com',
        'API_ENDPOINT_KEY_SECRET',
      ]) {
        expect(text, isNot(contains(forbidden)));
      }

      // Verify Ask & Auto policy variants on Anthropic / Classic endpoints.
      final anthropicClassicAsk = ep.copyWith(
        kind: AgentBackendKind.anthropic,
        toolCallingMode: ToolCallingMode.classic,
        executionMode: AgentExecutionMode.ask,
      );
      final askText = (await morning.build(anthropicClassicAsk))!;
      expect(
        askText,
        contains(
          'Tools: Classic · Policy: Ask (all actions require approval; DENY blocks)',
        ),
      );
    });

    test('HarnessEngine appends runtimeContext after Code Mode index and skips local', () async {
      final host = CodeModeToolHost(
        inner: LocalToolsHost(registry),
        sandbox: _NoopSandbox(),
      );
      final models = _CaptureModels();
      var runtimeCalls = 0;
      final builder = RuntimeContextBuilder(
        registry: registry,
        now: () => DateTime.utc(2026, 12, 4, 15, 0),
        localeProvider: () => 'en_US',
        osProvider: () => 'android',
      );

      final engine = HarnessEngine(
        repository: agentRepo,
        tools: host,
        models: models,
        runtimeContext: (ep) {
          runtimeCalls++;
          return builder.build(ep);
        },
      );

      // 1) Remote Code Mode -> Code Mode namespace index first, Runtime Context second.
      final remoteCodeEp = await agentRepo.createEndpoint(
        label: 'Claude Code',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
        toolCallingMode: ToolCallingMode.code,
      );
      final convCode = await agentRepo.createConversation(
        endpointId: remoteCodeEp.id,
        title: 'code',
      );
      await engine
          .start(
            endpoint: remoteCodeEp,
            conversationId: convCode.id,
            prompt: 'hi',
          )
          .drain<void>();

      final codeSuffix = models.capturedSuffixes.last!;
      final codeIdx = codeSuffix.indexOf('[CODE MODE]');
      final runtimeIdx = codeSuffix.indexOf('## Runtime Context');
      expect(codeIdx, isNonNegative);
      expect(runtimeIdx, greaterThan(codeIdx));
      expect(
        codeSuffix,
        contains('Date: 2026-12-04 (Friday) · Timezone: UTC+00:00'),
      );
      expect(CodeModeCatalog.fixedTools, hasLength(2));

      // 2) Remote Classic Mode -> Runtime Context alone.
      final remoteClassicEp = await agentRepo.createEndpoint(
        label: 'DeepSeek Classic',
        baseUrl: 'https://api.deepseek.com/v1',
        kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-chat',
        toolCallingMode: ToolCallingMode.classic,
      );
      final convClassic = await agentRepo.createConversation(
        endpointId: remoteClassicEp.id,
        title: 'classic',
      );
      await engine
          .start(
            endpoint: remoteClassicEp,
            conversationId: convClassic.id,
            prompt: 'hi',
          )
          .drain<void>();

      final classicSuffix = models.capturedSuffixes.last!;
      // AppDocs.composeSuffix() prefixe desormais le vocabulaire de l'app :
      // le runtime context reste present, simplement plus en tete.
      expect(classicSuffix, contains('## Runtime Context'));
      expect(classicSuffix, isNot(contains('[CODE MODE]')));

      // 3) Local on-device -> runtimeContext NOT called, suffix stays null.
      final callsBeforeLocal = runtimeCalls;
      final localEp = await agentRepo.createEndpoint(
        label: 'Local Gemma',
        baseUrl: '/models/gemma-4.litertlm',
        kind: AgentBackendKind.localOnDevice,
        model: 'gemma-4',
      );
      final convLocal = await agentRepo.createConversation(
        endpointId: localEp.id,
        title: 'local',
      );
      await engine
          .start(endpoint: localEp, conversationId: convLocal.id, prompt: 'hi')
          .drain<void>();

      expect(runtimeCalls, callsBeforeLocal);
      // L'intention du test est « pas de runtime context pour un modele local » :
      // le vocabulaire AppDocs, lui, accompagne desormais tous les modes.
      expect(models.capturedSuffixes.last, isNot(contains('## Runtime Context')));
    });
  });
}
