import 'dart:convert';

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

  // ── Offline Map Routes ("Itinéraires hors ligne") ──────────────────────────

  Future<List<OfflineMapRoute>> listOfflineRoutes() async {
    final rows = await (_db.select(_db.offlineMapRoutesTable)
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .get();
    return rows.map(_mapOfflineRoute).toList();
  }

  Future<OfflineMapRoute?> getOfflineRoute(String id) async {
    final row = await (_db.select(_db.offlineMapRoutesTable)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _mapOfflineRoute(row);
  }

  Future<OfflineMapRoute> saveOfflineRoute(OfflineMapRoute route) async {
    final id = route.id.trim().isEmpty ? _uuid.v4() : route.id.trim();
    final now = DateTime.now();
    final updated = route.copyWith(id: id, updatedAt: now);

    await _db.into(_db.offlineMapRoutesTable).insertOnConflictUpdate(
          OfflineMapRoutesTableCompanion.insert(
            id: id,
            name: updated.name.trim().isEmpty ? 'Itinéraire' : updated.name.trim(),
            profile: Value(updated.profile.name),
            originLabel: updated.origin.label ?? 'Départ',
            originLat: updated.origin.lat,
            originLng: updated.origin.lng,
            destLabel: updated.destination.label ?? 'Arrivée',
            destLat: updated.destination.lat,
            destLng: updated.destination.lng,
            waypointsJson: Value(
              jsonEncode(updated.waypoints.map((w) => w.toJson()).toList()),
            ),
            distanceMeters: updated.distanceMeters,
            durationSeconds: updated.durationSeconds,
            geometryJson: Value(
              jsonEncode(updated.geometry.map((p) => p.toPair()).toList()),
            ),
            stepsJson: Value(
              jsonEncode(updated.steps.map((s) => s.toJson()).toList()),
            ),
            tileKeysJson: Value(jsonEncode(updated.tileKeys)),
            tileBytes: Value(updated.tileBytes),
            tileStatus: Value(updated.tileStatus),
            createdAt: updated.createdAt,
            updatedAt: now,
          ),
        );
    return updated;
  }

  Future<void> updateOfflineRouteName(String id, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await (_db.update(_db.offlineMapRoutesTable)..where((t) => t.id.equals(id)))
        .write(
      OfflineMapRoutesTableCompanion(
        name: Value(trimmed),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> updateOfflineRouteTiles(
    String id, {
    required List<String> tileKeys,
    required int tileBytes,
    required String tileStatus,
  }) async {
    await (_db.update(_db.offlineMapRoutesTable)..where((t) => t.id.equals(id)))
        .write(
      OfflineMapRoutesTableCompanion(
        tileKeysJson: Value(jsonEncode(tileKeys)),
        tileBytes: Value(tileBytes),
        tileStatus: Value(tileStatus),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteOfflineRoute(String id) async {
    await (_db.delete(_db.offlineMapRoutesTable)
          ..where((t) => t.id.equals(id)))
        .go();
  }

  Future<Set<String>> listAllReferencedTileKeys() async {
    final rows = await _db.select(_db.offlineMapRoutesTable).get();
    final referenced = <String>{};
    for (final row in rows) {
      for (final key in _decodeStringList(row.tileKeysJson)) {
        referenced.add(key);
      }
    }
    return referenced;
  }

  OfflineMapRoute _mapOfflineRoute(OfflineMapRoutesTableData r) =>
      OfflineMapRoute(
        id: r.id,
        name: r.name,
        profile: MapRouteProfile.fromName(r.profile),
        origin: MapPoint(
          lat: r.originLat,
          lng: r.originLng,
          label: r.originLabel,
        ),
        destination: MapPoint(
          lat: r.destLat,
          lng: r.destLng,
          label: r.destLabel,
        ),
        waypoints: _decodeWaypoints(r.waypointsJson),
        distanceMeters: r.distanceMeters,
        durationSeconds: r.durationSeconds,
        geometry: _decodeGeometry(r.geometryJson),
        steps: _decodeSteps(r.stepsJson),
        tileKeys: _decodeStringList(r.tileKeysJson),
        tileBytes: r.tileBytes,
        tileStatus: r.tileStatus,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      );

  static List<MapPoint> _decodeWaypoints(String raw) {
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((m) => MapPoint.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static List<MapPoint> _decodeGeometry(String raw) {
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      final out = <MapPoint>[];
      for (final item in list) {
        if (item is List && item.length >= 2) {
          out.add(MapPoint.fromPair(item));
        } else if (item is Map) {
          out.add(MapPoint.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static List<MapRouteStep> _decodeSteps(String raw) {
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((m) => MapRouteStep.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static List<String> _decodeStringList(String raw) {
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return list.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }
}
