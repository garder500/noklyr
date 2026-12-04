import 'package:flutter/foundation.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/services/background_loop_service.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Presentation state & commands for local Reminders & Background Loops.
class AutomationsViewModel extends ChangeNotifier {
  AutomationsViewModel({
    required this._repository,
    required this._notificationService,
    required this._loopService,
  });

  final AutomationsRepository _repository;
  final NotificationService _notificationService;
  final BackgroundLoopService _loopService;

  List<AutomationTask> _tasks = const [];
  String? _runningTaskId;

  List<AutomationTask> get tasks => _tasks;
  String? get runningTaskId => _runningTaskId;

  Future<void> initialize() async {
    _tasks = await _repository.listTasks();
    notifyListeners();
  }

  Future<void> reload() async {
    _tasks = await _repository.listTasks();
    notifyListeners();
  }

  Future<AutomationTask> createReminder({
    required String title,
    required String message,
    required int inMinutes,
    int? repeatMinutes,
  }) async {
    final nextRun = DateTime.now().add(Duration(minutes: inMinutes));
    final task = await _repository.createTask(
      title: title,
      kind: AutomationKind.reminder,
      intervalMinutes: repeatMinutes,
      nextRunAt: nextRun,
      commandOrPrompt: message,
    );
    await _notificationService.scheduleReminder(
      id: task.notificationId,
      title: task.title,
      body: message,
      scheduledAt: nextRun,
    );
    await reload();
    return task;
  }

  Future<AutomationTask> createBackgroundLoop({
    required String title,
    required AutomationKind kind,
    required int intervalMinutes,
    required String commandOrPrompt,
    String? targetNodeId,
    NotifyCondition notifyCondition = NotifyCondition.onFailure,
  }) async {
    final clamped = intervalMinutes.clamp(15, 10080);
    final task = await _repository.createTask(
      title: title,
      kind: kind,
      intervalMinutes: clamped,
      nextRunAt: DateTime.now().add(Duration(minutes: clamped)),
      targetNodeId: targetNodeId,
      commandOrPrompt: commandOrPrompt,
      notifyCondition: notifyCondition,
    );
    await reload();
    return task;
  }

  Future<void> toggleTask(AutomationTask task, bool enabled) async {
    await _repository.updateTask(task.copyWith(enabled: enabled));
    if (!enabled) {
      await _notificationService.cancel(task.notificationId);
    }
    await reload();
  }

  Future<void> runNow(AutomationTask task) async {
    _runningTaskId = task.id;
    notifyListeners();
    try {
      await _loopService.executeTask(task);
    } finally {
      _runningTaskId = null;
      await reload();
    }
  }

  Future<void> deleteTask(AutomationTask task) async {
    await _notificationService.cancel(task.notificationId);
    await _repository.deleteTask(task.id);
    await reload();
  }
}
