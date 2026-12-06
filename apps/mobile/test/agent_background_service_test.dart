import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/agent_background_service.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';

class _RecordingNotifications extends NotificationService {
  final List<({int id, String title, String body})> shown = [];
  final List<int> cancelledIds = [];

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    shown.add((id: id, title: title, body: body));
  }

  @override
  Future<void> cancel(int id) async {
    cancelledIds.add(id);
  }
}

class _FakeModelGateway implements ModelGateway {
  _FakeModelGateway(this.onStream);

  final Stream<AgentStreamEvent> Function() onStream;

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) =>
      onStream();

  @override
  Future<String> complete({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async =>
      '';

  @override
  Future<String> completeLocal({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async =>
      '';
}

class _EmptyToolHost implements ToolHost {
  @override
  List<String> get issues => const [];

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
}

void main() {
  group('AgentBackgroundService', () {
    test('throttles status updates, skips alerts in foreground, alerts on background finish/approval',
        () async {
      final notifs = _RecordingNotifications();
      final nativeLog = <String>[];
      var now = DateTime(2026, 12, 4, 23, 50, 0);
      var inBg = false;

      final bg = AgentBackgroundService(
        notificationService: notifs,
        startNative: (t, s) async => nativeLog.add('start:$t|$s'),
        updateNative: (t, s) async => nativeLog.add('update:$t|$s'),
        stopNative: () async => nativeLog.add('stop'),
        isBackgroundOverride: () => inBg,
        clock: () => now,
        minUpdateInterval: const Duration(milliseconds: 800),
        enablePlatformChannel: false,
      );

      await bg.startRun(assistantLabel: 'DeepSeek');
      expect(bg.isActive, isTrue);
      expect(nativeLog.last, 'start:Noklyr · DeepSeek|Réflexion en cours…');

      // Rapid non-forced update within 800ms should be throttled.
      now = now.add(const Duration(milliseconds: 200));
      await bg.updateStatus('Outil : ssh_probe');
      expect(nativeLog, hasLength(1));

      // Forced update overrides throttle.
      await bg.updateStatus('Approbation requise : ssh', force: true);
      expect(
        nativeLog.last,
        'update:Noklyr · DeepSeek|Approbation requise : ssh',
      );

      // Foreground completion should stop service without spawning extra notification.
      await bg.finishRun(
        assistantLabel: 'DeepSeek',
        outcome: RunOutcome.completed,
        preview: '**Resultat** OK',
      );
      expect(bg.isActive, isFalse);
      expect(nativeLog.last, 'stop');
      expect(notifs.shown, isEmpty);

      // Background completion alerts user with stripped markdown preview.
      inBg = true;
      await bg.startRun(assistantLabel: 'DeepSeek');
      await bg.finishRun(
        assistantLabel: 'DeepSeek',
        outcome: RunOutcome.completed,
        preview: '# Titre\nTout est **opérationnel** sur `vps-01`.',
      );
      expect(notifs.shown, hasLength(1));
      expect(notifs.shown.single.title, 'Noklyr · DeepSeek');
      expect(
        notifs.shown.single.body,
        'Titre Tout est opérationnel sur vps-01.',
      );

      // Background approval alert
      await bg.startRun(assistantLabel: 'DeepSeek');
      await bg.finishRun(
        assistantLabel: 'DeepSeek',
        outcome: RunOutcome.awaitingApproval,
      );
      expect(notifs.shown, hasLength(2));
      expect(notifs.shown.last.title, 'Approbation requise · DeepSeek');

      // User Stop suppresses completion notification
      await bg.startRun(assistantLabel: 'DeepSeek');
      await bg.finishRun(
        assistantLabel: 'DeepSeek',
        outcome: RunOutcome.stopped,
      );
      expect(notifs.shown, hasLength(2));
    });

    test('tracks AppLifecycleState and clears alert + syncs on resume', () async {
      final notifs = _RecordingNotifications();
      var resumedCount = 0;

      final bg = AgentBackgroundService(
        notificationService: notifs,
        enablePlatformChannel: false,
      )..onAppResumed = () => resumedCount++;

      expect(bg.isAppInBackground, isFalse);
      bg.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(bg.isAppInBackground, isTrue);

      bg.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(bg.isAppInBackground, isFalse);
      expect(
        notifs.cancelledIds,
        contains(AgentBackgroundService.completionNotifId),
      );
      expect(resumedCount, 1);
    });
  });

  group('AgentViewModel background execution wiring', () {
    test('promotes run to background service, emits completion alert when paused, and stops cleanly',
        () async {
      final db = NoklyrDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final notifs = _RecordingNotifications();
      final nativeEvents = <String>[];
      final bg = AgentBackgroundService(
        notificationService: notifs,
        startNative: (t, s) async => nativeEvents.add('start:$t'),
        updateNative: (t, s) async => nativeEvents.add('update:$s'),
        stopNative: () async => nativeEvents.add('stop'),
        enablePlatformChannel: false,
      );

      final agentRepo = AgentRepository(database: db);
      final toolsRegistry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: agentRepo,
        automationsRepository: AutomationsRepository(database: db),
        cockpitRepository: CockpitRepository(database: db),
        apiConnectorsRepository: ApiConnectorsRepository(database: db),
        notificationService: notifs,
      );

      final controller = StreamController<AgentStreamEvent>();
      final engine = HarnessEngine(
        repository: agentRepo,
        tools: _EmptyToolHost(),
        models: _FakeModelGateway(() => controller.stream),
      );

      final vm = AgentViewModel(
        repository: agentRepo,
        toolsRegistry: toolsRegistry,
        engine: engine,
        backgroundService: bg,
      );
      addTearDown(vm.dispose);

      await vm.addEndpoint(
        label: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com',
        kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-chat',
      );
      bg.onStopRequested = () => vm.stopStreaming();

      final sendFuture = vm.sendPrompt('Analyse le serveur');
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(vm.isStreaming, isTrue);
      expect(nativeEvents, contains('start:Noklyr · DeepSeek'));

      // User leaves app while model is thinking
      bg.didChangeAppLifecycleState(AppLifecycleState.paused);
      controller.add(
        const AgentReasoningDeltaEvent(field: 'reasoning', delta: 'Check CPU'),
      );
      controller.add(
        const AgentTextDeltaEvent('Tout va bien après analyse.'),
      );
      controller.add(const AgentDoneEvent());
      await controller.close();
      await sendFuture;

      expect(vm.isStreaming, isFalse);
      expect(nativeEvents.last, 'stop');
      expect(notifs.shown, hasLength(1));
      expect(notifs.shown.single.body, 'Tout va bien après analyse.');

      // Verify Stop callback triggers engine cancellation
      final stuckController = StreamController<AgentStreamEvent>();
      addTearDown(stuckController.close);
      final stuckEngine = HarnessEngine(
        repository: agentRepo,
        tools: _EmptyToolHost(),
        models: _FakeModelGateway(() => stuckController.stream),
      );
      final vm2 = AgentViewModel(
        repository: agentRepo,
        toolsRegistry: toolsRegistry,
        engine: stuckEngine,
        backgroundService: bg,
      );
      addTearDown(vm2.dispose);
      await vm2.initialize();
      bg.onStopRequested = () => vm2.stopStreaming();

      final run2 = vm2.sendPrompt('Long task');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(vm2.isStreaming, isTrue);

      bg.onStopRequested!.call();
      await run2.timeout(const Duration(seconds: 2));
      expect(vm2.isStreaming, isFalse);
    });

    test('shows interactive approval prompt in background and resumes cleanly via respondToApprovalById',
        () async {
      final db = NoklyrDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final notifs = _RecordingNotifications();
      final approvalPrompts = <({String id, String title, String body})>[];
      var approvalCancelledCount = 0;

      final bg = AgentBackgroundService(
        notificationService: notifs,
        showApprovalNative: (id, title, body) async =>
            approvalPrompts.add((id: id, title: title, body: body)),
        cancelApprovalNative: () async => approvalCancelledCount++,
        enablePlatformChannel: false,
      );
      bg.didChangeAppLifecycleState(AppLifecycleState.paused);

      final agentRepo = AgentRepository(database: db);
      final toolsRegistry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: agentRepo,
        automationsRepository: AutomationsRepository(database: db),
        cockpitRepository: CockpitRepository(database: db),
        apiConnectorsRepository: ApiConnectorsRepository(database: db),
        notificationService: notifs,
      );

      var turn = 0;
      var executedTool = false;
      final engine = HarnessEngine(
        repository: agentRepo,
        tools: _ApprovalTestToolHost(
          onExecute: () async {
            executedTool = true;
            return 'stdout: restarted service';
          },
        ),
        models: _FakeModelGateway(() {
          turn++;
          if (turn == 1) {
            return Stream.fromIterable([
              const AgentToolCallEvent(
                toolCallId: 'call_1',
                name: 'ssh_exec',
                input: '{"command":"systemctl restart caddy"}',
              ),
              const AgentDoneEvent(),
            ]);
          }
          return Stream.fromIterable([
            const AgentTextDeltaEvent('Service redémarré après accord.'),
            const AgentDoneEvent(),
          ]);
        }),
      );

      final vm = AgentViewModel(
        repository: agentRepo,
        toolsRegistry: toolsRegistry,
        engine: engine,
        backgroundService: bg,
      );
      addTearDown(vm.dispose);
      await vm.addEndpoint(
        label: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com',
        kind: AgentBackendKind.openAiCompatible,
        model: 'deepseek-chat',
      );

      await vm.sendPrompt('Redémarre caddy');

      // Approval notification shown with Accept/Deny metadata; no duplicate generic alert.
      expect(approvalPrompts, hasLength(1));
      expect(approvalPrompts.single.title, 'Accord requis · DeepSeek');
      expect(approvalPrompts.single.body, contains('ssh_exec'));
      expect(notifs.shown, isEmpty);
      expect(executedTool, isFalse);

      // Simulate user tapping "Accepter" directly from Android notification
      await vm.respondToApprovalById(
        approvalPrompts.single.id,
        approved: true,
      );

      expect(approvalCancelledCount, 1);
      expect(executedTool, isTrue);
      expect(notifs.shown, hasLength(1));
      expect(notifs.shown.single.body, 'Service redémarré après accord.');
    });
  });
}

class _ApprovalTestToolHost implements ToolHost {
  _ApprovalTestToolHost({required this.onExecute});

  final Future<String> Function() onExecute;

  @override
  List<String> get issues => const [];

  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async => const [
    HarnessToolDefinition(
      name: 'ssh_exec',
      description: 'Execute SSH command',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localSsh,
    ),
  ];

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async =>
      EffectiveToolDecision.confirm;

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) =>
      onExecute();
}
