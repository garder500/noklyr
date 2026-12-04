import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for local reminders and background loop automations.
class AutomationsRepository {
  AutomationsRepository({
    required NoklyrDatabase database,
    Uuid? uuid,
  })  : _db = database,
        _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  Future<List<AutomationTask>> listTasks() async {
    final rows = await (_db.select(_db.automationsTable)
          ..orderBy([(t) => OrderingTerm.asc(t.nextRunAt)]))
        .get();
    return rows.map(_mapTask).toList();
  }

  Future<List<AutomationTask>> listDueTasks(DateTime now) async {
    final rows = await (_db.select(_db.automationsTable)
          ..where(
            (t) =>
                t.enabled.equals(true) &
                t.nextRunAt.isSmallerOrEqualValue(now),
          ))
        .get();
    return rows.map(_mapTask).toList();
  }

  Future<AutomationTask> createTask({
    required String title,
    required AutomationKind kind,
    int? intervalMinutes,
    required DateTime nextRunAt,
    String? targetNodeId,
    String? targetEndpointId,
    required String commandOrPrompt,
    NotifyCondition notifyCondition = NotifyCondition.always,
  }) async {
    final task = AutomationTask(
      id: _uuid.v4(),
      title: title.trim(),
      kind: kind,
      intervalMinutes: intervalMinutes,
      nextRunAt: nextRunAt,
      targetNodeId: targetNodeId,
      targetEndpointId: targetEndpointId,
      commandOrPrompt: commandOrPrompt.trim(),
      notifyCondition: notifyCondition,
      createdAt: DateTime.now(),
    );

    await _db.into(_db.automationsTable).insert(_toCompanion(task));
    return task;
  }

  Future<void> updateTask(AutomationTask task) async {
    await (_db.update(_db.automationsTable)
          ..where((t) => t.id.equals(task.id)))
        .write(_toCompanion(task));
  }

  Future<void> deleteTask(String id) async {
    await (_db.delete(_db.automationsTable)..where((t) => t.id.equals(id)))
        .go();
  }

  AutomationTask _mapTask(AutomationsTableData row) => AutomationTask(
        id: row.id,
        title: row.title,
        kind: AutomationKind.fromName(row.kind),
        enabled: row.enabled,
        intervalMinutes: row.intervalMinutes,
        nextRunAt: row.nextRunAt,
        targetNodeId: row.targetNodeId,
        targetEndpointId: row.targetEndpointId,
        commandOrPrompt: row.commandOrPrompt,
        notifyCondition: NotifyCondition.fromName(row.notifyCondition),
        lastRunAt: row.lastRunAt,
        lastStatus: row.lastStatus,
        createdAt: row.createdAt,
      );

  AutomationsTableCompanion _toCompanion(AutomationTask t) =>
      AutomationsTableCompanion(
        id: Value(t.id),
        title: Value(t.title),
        kind: Value(t.kind.name),
        enabled: Value(t.enabled),
        intervalMinutes: Value(t.intervalMinutes),
        nextRunAt: Value(t.nextRunAt),
        targetNodeId: Value(t.targetNodeId),
        targetEndpointId: Value(t.targetEndpointId),
        commandOrPrompt: Value(t.commandOrPrompt),
        notifyCondition: Value(t.notifyCondition.name),
        lastRunAt: Value(t.lastRunAt),
        lastStatus: Value(t.lastStatus),
        createdAt: Value(t.createdAt),
      );
}
