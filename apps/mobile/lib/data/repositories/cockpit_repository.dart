import 'package:drift/drift.dart';
import 'package:noklyr/data/repositories/artifact_blob_store.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for Business/Infra Projects and AI-generated Cockpit Panels.
class CockpitRepository {
  CockpitRepository({required NoklyrDatabase database, Uuid? uuid})
    : _db = database,
      _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  // ---------------------------------------------------------------------------
  // Projects
  // ---------------------------------------------------------------------------

  Future<List<NoklyrProject>> listProjects() async {
    final rows = await (_db.select(
      _db.projectsTable,
    )..orderBy([(t) => OrderingTerm.asc(t.createdAt)])).get();
    return rows
        .map(
          (r) => NoklyrProject(
            id: r.id,
            name: r.name,
            description: r.description,
            createdAt: r.createdAt,
          ),
        )
        .toList();
  }

  Future<NoklyrProject> createProject({
    required String name,
    String? description,
  }) async {
    final project = NoklyrProject(
      id: _uuid.v4(),
      name: name.trim(),
      description: description?.trim().isEmpty == true
          ? null
          : description?.trim(),
      createdAt: DateTime.now(),
    );
    await _db
        .into(_db.projectsTable)
        .insert(
          ProjectsTableCompanion.insert(
            id: project.id,
            name: project.name,
            description: Value(project.description),
            createdAt: project.createdAt,
          ),
        );
    return project;
  }

  Future<void> renameProject(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await (_db.update(_db.projectsTable)..where((t) => t.id.equals(id))).write(
      ProjectsTableCompanion(name: Value(trimmed)),
    );
  }

  /// Deletes a project with its panels. Assistants that belonged to it are
  /// kept but detached (`projectId` reset to NULL) so none is orphaned.
  Future<void> deleteProject(String id) async {
    await (_db.update(_db.agentEndpointsTable)
          ..where((t) => t.projectId.equals(id)))
        .write(const AgentEndpointsTableCompanion(projectId: Value(null)));
    final projectArtifactRows = await (_db.select(_db.artifactsTable)
          ..where(
            (t) =>
                t.scope.equals(ArtifactScope.project.name) &
                t.scopeId.equals(id),
          ))
        .get();
    await (_db.delete(
      _db.artifactsTable,
    )..where(
          (t) =>
              t.scope.equals(ArtifactScope.project.name) &
              t.scopeId.equals(id),
        ))
        .go();
    for (final row in projectArtifactRows) {
      await deleteArtifactBlobQuietly(row.storagePath);
    }
    await (_db.delete(
      _db.dashboardPanelsTable,
    )..where((t) => t.projectId.equals(id))).go();
    await (_db.delete(_db.projectsTable)..where((t) => t.id.equals(id))).go();
  }

  // ---------------------------------------------------------------------------
  // Declarative Dashboard Panels
  // ---------------------------------------------------------------------------

  Future<List<DashboardPanel>> listPanels({String? projectId}) async {
    final query = _db.select(_db.dashboardPanelsTable)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    if (projectId != null) {
      query.where((t) => t.projectId.equals(projectId));
    }
    final rows = await query.get();
    return rows.map(_mapPanel).toList();
  }

  Future<DashboardPanel> savePanel({
    String? id,
    String? projectId,
    required String title,
    String? subtitle,
    required DashboardPanelKind kind,
    required String payloadJson,
    String? dataSourceJson,
  }) async {
    final now = DateTime.now();
    final panel = DashboardPanel(
      id: id ?? _uuid.v4(),
      projectId: projectId,
      title: title.trim(),
      subtitle: subtitle?.trim().isEmpty == true ? null : subtitle?.trim(),
      kind: kind,
      payloadJson: payloadJson,
      dataSourceJson: dataSourceJson,
      updatedAt: now,
      createdAt: now,
    );

    await _db
        .into(_db.dashboardPanelsTable)
        .insertOnConflictUpdate(
          DashboardPanelsTableCompanion(
            id: Value(panel.id),
            projectId: Value(panel.projectId),
            title: Value(panel.title),
            subtitle: Value(panel.subtitle),
            kind: Value(panel.kind.name),
            payloadJson: Value(panel.payloadJson),
            dataSourceJson: Value(panel.dataSourceJson),
            updatedAt: Value(panel.updatedAt),
            createdAt: Value(panel.createdAt),
          ),
        );
    return panel;
  }

  /// Stores a payload fetched from the panel's live source. Keeps the binding
  /// intact so the next refresh still knows where the data comes from.
  Future<void> updatePanelPayload(String id, String payloadJson) async {
    await (_db.update(
      _db.dashboardPanelsTable,
    )..where((t) => t.id.equals(id))).write(
      DashboardPanelsTableCompanion(
        payloadJson: Value(payloadJson),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> updatePanelSource(String id, String? dataSourceJson) async {
    await (_db.update(
      _db.dashboardPanelsTable,
    )..where((t) => t.id.equals(id))).write(
      DashboardPanelsTableCompanion(
        dataSourceJson: Value(dataSourceJson),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deletePanel(String id) async {
    await (_db.delete(
      _db.dashboardPanelsTable,
    )..where((t) => t.id.equals(id))).go();
  }

  DashboardPanel _mapPanel(DashboardPanelsTableData row) => DashboardPanel(
    id: row.id,
    projectId: row.projectId,
    title: row.title,
    subtitle: row.subtitle,
    kind: DashboardPanelKind.fromName(row.kind),
    payloadJson: row.payloadJson,
    dataSourceJson: row.dataSourceJson,
    updatedAt: row.updatedAt,
    createdAt: row.createdAt,
  );
}
