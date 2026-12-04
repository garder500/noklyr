import 'dart:io';

import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:workmanager/workmanager.dart';

const noklyrPeriodicLoopTaskName = 'noklyr_background_loop';

/// Top-level Android WorkManager entry point executing due reminders, SSH checks,
/// and scheduled AI assistant prompts while the app is closed.
@pragma('vm:entry-point')
void noklyrBackgroundCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    final db = await NoklyrDatabase.openEncrypted();
    try {
      final notifications = NotificationService();
      await notifications.initialize();

      final service = BackgroundLoopService(
        automationsRepository: AutomationsRepository(database: db),
        nodesRepository: NodesRepository(database: db),
        agentRepository: AgentRepository(database: db),
        notificationService: notifications,
      );

      await service.runDueTasksNow();
      return true;
    } finally {
      await db.close();
    }
  });
}

/// Orchestrates Android WorkManager periodic background loops and executes due [AutomationTask]s.
class BackgroundLoopService {
  BackgroundLoopService({
    required this.automationsRepository,
    required this.nodesRepository,
    required this.agentRepository,
    required this.notificationService,
    SshService? sshService,
    AgentClientService? agentClientService,
  })  : _sshService = sshService ?? const SshService(),
        _agentClient = agentClientService ?? AgentClientService();

  final AutomationsRepository automationsRepository;
  final NodesRepository nodesRepository;
  final AgentRepository agentRepository;
  final NotificationService notificationService;
  final SshService _sshService;
  final AgentClientService _agentClient;

  /// Registers the periodic Android WorkManager heartbeat (minimum 15 minutes on Android).
  static Future<void> registerBackgroundLoop() async {
    if (!Platform.isAndroid) return;
    await Workmanager().initialize(noklyrBackgroundCallbackDispatcher);
    await Workmanager().registerPeriodicTask(
      noklyrPeriodicLoopTaskName,
      noklyrPeriodicLoopTaskName,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }

  /// Evaluates and executes all due tasks right now, returning the count executed.
  Future<int> runDueTasksNow({DateTime? now}) async {
    final ts = now ?? DateTime.now();
    final due = await automationsRepository.listDueTasks(ts);
    for (final task in due) {
      await executeTask(task, now: ts);
    }
    return due.length;
  }

  /// Executes a single [AutomationTask] immediately (used both by WorkManager and manual "Run Now").
  Future<AutomationTask> executeTask(
    AutomationTask task, {
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    String status = 'OK';
    bool shouldNotify = task.notifyCondition == NotifyCondition.always;
    String notifyBody = task.commandOrPrompt;

    try {
      switch (task.kind) {
        case AutomationKind.reminder:
          status = 'Triggered';
          shouldNotify = true;
          notifyBody = task.commandOrPrompt.isEmpty
              ? task.title
              : task.commandOrPrompt;

        case AutomationKind.sshCheck:
          final node = task.targetNodeId == null
              ? null
              : await nodesRepository.getNode(task.targetNodeId!);
          if (node == null) {
            status = 'Error: node not found';
            shouldNotify = true;
            notifyBody = status;
          } else {
            final ctx = await nodesRepository.resolveConnectionContext(node);
            final res = await _sshService.execOneShot(
              ctx.node,
              task.commandOrPrompt,
              key: ctx.key,
              jumpNode: ctx.jumpNode,
              jumpKey: ctx.jumpKey,
            );
            final failed = res.exitCode != 0;
            status = 'exit=${res.exitCode} (${res.durationMs}ms)';
            notifyBody = res.combinedOutput;
            if (failed) shouldNotify = true;
          }

        case AutomationKind.agentPrompt:
          final endpoints = await agentRepository.listEndpoints();
          final ep = task.targetEndpointId != null
              ? endpoints
                  .where((e) => e.id == task.targetEndpointId)
                  .firstOrNull
              : endpoints.firstOrNull;
          if (ep == null) {
            status = 'Error: no assistant configured';
            shouldNotify = true;
            notifyBody = status;
          } else if (ep.kind == AgentBackendKind.localOnDevice ||
              ep.kind == AgentBackendKind.remoteGateway) {
            // The on-device engine lives in the app's main isolate and the
            // gateway needs the app's WebSocket: neither runs in WorkManager.
            status = 'Error: "${ep.label}" (${ep.kind.shortTag}) cannot run '
                'background automations; pick a remote API assistant.';
            shouldNotify = true;
            notifyBody = status;
          } else {
            final promptMsg = AgentMessage(
              id: 'bg_${ts.microsecondsSinceEpoch}',
              endpointId: ep.id,
              conversationId: 'bg',
              role: AgentMessageRole.user,
              content: task.commandOrPrompt,
              createdAt: ts,
            );
            final stream = ep.kind == AgentBackendKind.anthropic
                ? _agentClient.streamAnthropic(endpoint: ep, history: [promptMsg])
                : _agentClient.streamOpenAiCompatible(
                    endpoint: ep,
                    history: [promptMsg],
                  );
            final reply = StringBuffer();
            await for (final ev in stream) {
              if (ev is AgentTextDeltaEvent) reply.write(ev.delta);
              if (ev is AgentErrorEvent) {
                throw Exception(ev.message);
              }
            }
            notifyBody = reply.toString().trim();
            status = notifyBody.isEmpty ? 'Empty reply' : 'Completed';
            shouldNotify = true;
          }
      }
    } catch (e) {
      status = 'Error: $e';
      notifyBody = status;
      shouldNotify = true;
    }

    if (shouldNotify) {
      await notificationService.showNow(
        id: task.notificationId,
        title: task.title,
        body: notifyBody.length > 240
            ? '${notifyBody.substring(0, 240)}...'
            : notifyBody,
      );
    }

    final updated = task.copyWith(
      lastRunAt: ts,
      lastStatus: status,
      enabled: task.isRecurring ? task.enabled : false,
      nextRunAt: task.isRecurring
          ? ts.add(Duration(minutes: task.intervalMinutes!))
          : task.nextRunAt,
    );
    await automationsRepository.updateTask(updated);
    return updated;
  }
}
