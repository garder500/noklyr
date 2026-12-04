import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Persists AI/user-created `DynamicTool` scripts and Mini-Map `MapPin` locations in the Vault.
class DynamicToolsRepository {
  DynamicToolsRepository(this._db);

  final NoklyrDatabase _db;
  static const _uuid = Uuid();

  // ── Dynamic Tools ──────────────────────────────────────────────────────────

  Future<List<DynamicTool>> listTools() async {
    final rows = await (_db.select(_db.dynamicToolsTable)
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
    return rows.map(_mapTool).toList();
  }

  Future<DynamicTool?> getToolByName(String name) async {
    final row = await (_db.select(_db.dynamicToolsTable)
          ..where((t) => t.name.equals(name)))
        .getSingleOrNull();
    return row == null ? null : _mapTool(row);
  }

  Future<DynamicTool> upsertTool({
    required String name,
    required String description,
    required DynamicToolRuntime runtime,
    String? nodeId,
    required String script,
    String inputSchemaJson = '{"type":"object","properties":{}}',
    ToolPolicy policy = ToolPolicy.confirm,
  }) async {
    final sanitized = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (sanitized.isEmpty) {
      throw ArgumentError('Tool name must contain alphanumeric characters');
    }

    final existing = await getToolByName(sanitized);
    final id = existing?.id ?? _uuid.v4();
    final now = existing?.createdAt ?? DateTime.now();

    await _db.into(_db.dynamicToolsTable).insertOnConflictUpdate(
          DynamicToolsTableCompanion.insert(
            id: id,
            name: sanitized,
            description: description.trim(),
            runtime: Value(runtime.name),
            nodeId: Value(nodeId),
            script: script,
            inputSchemaJson: Value(inputSchemaJson),
            policy: Value(policy.name),
            createdAt: now,
          ),
        );

    return DynamicTool(
      id: id,
      name: sanitized,
      description: description.trim(),
      runtime: runtime,
      nodeId: nodeId,
      script: script,
      inputSchemaJson: inputSchemaJson,
      policy: policy,
      createdAt: now,
    );
  }

  Future<void> updateToolPolicy(String id, ToolPolicy policy) async {
    await (_db.update(_db.dynamicToolsTable)..where((t) => t.id.equals(id)))
        .write(DynamicToolsTableCompanion(policy: Value(policy.name)));
  }

  Future<void> deleteTool(String idOrName) async {
    await (_db.delete(_db.dynamicToolsTable)
          ..where((t) => t.id.equals(idOrName) | t.name.equals(idOrName)))
        .go();
  }

  DynamicTool _mapTool(DynamicToolsTableData r) => DynamicTool(
        id: r.id,
        name: r.name,
        description: r.description,
        runtime: DynamicToolRuntime.fromName(r.runtime),
        nodeId: r.nodeId,
        script: r.script,
        inputSchemaJson: r.inputSchemaJson,
        policy: ToolPolicy.fromName(r.policy),
        createdAt: r.createdAt,
      );

  // ── Mini-Map Pins ──────────────────────────────────────────────────────────

  Future<List<MapPin>> listPins() async {
    final rows = await (_db.select(_db.mapPinsTable)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows
        .map(
          (r) => MapPin(
            id: r.id,
            label: r.label,
            lat: r.lat,
            lng: r.lng,
            note: r.note,
            createdAt: r.createdAt,
          ),
        )
        .toList();
  }

  Future<MapPin> addPin({
    required String label,
    required double lat,
    required double lng,
    String? note,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    await _db.into(_db.mapPinsTable).insert(
          MapPinsTableCompanion.insert(
            id: id,
            label: label.trim(),
            lat: lat,
            lng: lng,
            note: Value(note?.trim()),
            createdAt: now,
          ),
        );
    return MapPin(
      id: id,
      label: label.trim(),
      lat: lat,
      lng: lng,
      note: note?.trim(),
      createdAt: now,
    );
  }

  Future<void> deletePin(String id) async {
    await (_db.delete(_db.mapPinsTable)..where((t) => t.id.equals(id))).go();
  }
}
