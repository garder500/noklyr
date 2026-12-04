import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/background_loop_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  group('Automations, Reminders & Background Loop', () {
    late NoklyrDatabase db;
    late NodesRepository nodesRepo;
    late StorageRepository storageRepo;
    late AgentRepository agentRepo;
    late AutomationsRepository automationsRepo;
    late LocalToolsRegistry registry;
    late BackgroundLoopService loopService;

    setUp(() {
      db = NoklyrDatabase.memory();
      nodesRepo = NodesRepository(database: db);
      storageRepo = StorageRepository(database: db);
      agentRepo = AgentRepository(database: db);
      automationsRepo = AutomationsRepository(database: db);
      final notifications = NotificationService(enabled: false);
      registry = LocalToolsRegistry(
        nodesRepository: nodesRepo,
        storageRepository: storageRepo,
        agentRepository: agentRepo,
        automationsRepository: automationsRepo,
        notificationService: notifications,
      );
      loopService = BackgroundLoopService(
        automationsRepository: automationsRepo,
        nodesRepository: nodesRepo,
        agentRepository: agentRepo,
        notificationService: notifications,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('AI tools can schedule, list, and delete reminders & background loops',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);

      final scheduleReminder =
          catalog.firstWhere((t) => t.name == 'noklyr_schedule_reminder');
      final listTool =
          catalog.firstWhere((t) => t.name == 'noklyr_list_automations');
      final deleteTool =
          catalog.firstWhere((t) => t.name == 'noklyr_delete_automation');

      final resRaw = await registry.executeTool(scheduleReminder, {
        'title': 'Check prod deploy',
        'message': 'Verify caddy & containers',
        'in_minutes': 20,
      });
      final res = jsonDecode(resRaw) as Map<String, dynamic>;
      expect(res['title'], 'Check prod deploy');

      final listRaw = await registry.executeTool(listTool, {});
      final list = jsonDecode(listRaw) as List<dynamic>;
      expect(list.length, 1);

      final delMsg = await registry.executeTool(
        deleteTool,
        {'id_or_title': 'Check prod deploy'},
      );
      expect(delMsg, contains('Deleted'));
      expect(await automationsRepo.listTasks(), isEmpty);
    });

    test('BackgroundLoopService executes due one-shot and recurring tasks',
        () async {
      final past = DateTime.now().subtract(const Duration(minutes: 2));

      final oneShot = await automationsRepo.createTask(
        title: 'One-shot reminder',
        kind: AutomationKind.reminder,
        nextRunAt: past,
        commandOrPrompt: 'Take a break',
      );

      final recurring = await automationsRepo.createTask(
        title: 'Recurring reminder',
        kind: AutomationKind.reminder,
        intervalMinutes: 60,
        nextRunAt: past,
        commandOrPrompt: 'Hourly ping',
      );

      final count = await loopService.runDueTasksNow();
      expect(count, 2);

      final all = await automationsRepo.listTasks();
      final updatedOneShot = all.firstWhere((t) => t.id == oneShot.id);
      final updatedRecurring = all.firstWhere((t) => t.id == recurring.id);

      // One-shot disables itself after triggering
      expect(updatedOneShot.enabled, isFalse);
      expect(updatedOneShot.lastStatus, 'Triggered');

      // Recurring stays enabled and advances nextRunAt by 60 minutes
      expect(updatedRecurring.enabled, isTrue);
      expect(updatedRecurring.nextRunAt.isAfter(DateTime.now()), isTrue);
    });
  });
}
