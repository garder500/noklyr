import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for encrypted Business & Dev API connectors (GitHub, Stripe, PayPal, Custom).
class ApiConnectorsRepository {
  ApiConnectorsRepository({
    required NoklyrDatabase database,
    Uuid? uuid,
  })  : _db = database,
        _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  Future<List<ApiConnector>> listConnectors() async {
    final rows = await (_db.select(_db.apiConnectorsTable)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows.map(_map).toList();
  }

  Future<ApiConnector?> findByRefOrPreset(
    String ref, {
    ApiConnectorPreset? fallbackPreset,
  }) async {
    final all = await listConnectors();
    final lower = ref.trim().toLowerCase();
    for (final c in all) {
      if (c.id == ref || c.label.toLowerCase() == lower) return c;
    }
    if (fallbackPreset != null) {
      for (final c in all) {
        if (c.preset == fallbackPreset) return c;
      }
    }
    return null;
  }

  Future<ApiConnector> createConnector({
    required String label,
    required ApiConnectorPreset preset,
    required String baseUrl,
    required String secretToken,
    ToolPolicy defaultPolicy = ToolPolicy.confirm,
  }) async {
    final connector = ApiConnector(
      id: _uuid.v4(),
      label: label.trim(),
      preset: preset,
      baseUrl: baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
      secretToken: secretToken.trim(),
      defaultPolicy: defaultPolicy,
      createdAt: DateTime.now(),
    );

    await _db.into(_db.apiConnectorsTable).insert(
          ApiConnectorsTableCompanion.insert(
            id: connector.id,
            label: connector.label,
            preset: connector.preset.name,
            baseUrl: connector.baseUrl,
            secretToken: connector.secretToken,
            defaultPolicy: Value(connector.defaultPolicy.name),
            createdAt: connector.createdAt,
          ),
        );
    return connector;
  }

  Future<void> updateConnector(ApiConnector connector) async {
    await (_db.update(_db.apiConnectorsTable)
          ..where((t) => t.id.equals(connector.id)))
        .write(
      ApiConnectorsTableCompanion(
        label: Value(connector.label),
        baseUrl: Value(connector.baseUrl),
        secretToken: Value(connector.secretToken),
        defaultPolicy: Value(connector.defaultPolicy.name),
      ),
    );
  }

  Future<void> deleteConnector(String id) async {
    await (_db.delete(_db.apiConnectorsTable)..where((t) => t.id.equals(id)))
        .go();
  }

  ApiConnector _map(ApiConnectorsTableData r) => ApiConnector(
        id: r.id,
        label: r.label,
        preset: ApiConnectorPreset.fromName(r.preset),
        baseUrl: r.baseUrl,
        secretToken: r.secretToken,
        defaultPolicy: ToolPolicy.fromName(r.defaultPolicy),
        createdAt: r.createdAt,
      );
}
