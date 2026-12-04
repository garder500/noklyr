import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for paired `noklyr-mcp` companion nodes.
class McpPeersRepository {
  McpPeersRepository({
    required NoklyrDatabase database,
    Uuid? uuid,
  })  : _db = database,
        _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  Future<List<McpPeer>> listPeers() async {
    final rows = await (_db.select(_db.mcpPeersTable)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows.map(_mapPeer).toList();
  }

  Future<McpPeer> savePeer({
    required String label,
    required String endpoint,
    required String serverPublicKeyB64,
    required String publicKeyFingerprint,
    required String devicePrivateKeyB64,
  }) async {
    final peer = McpPeer(
      id: _uuid.v4(),
      label: label.trim(),
      endpoint: endpoint.trim(),
      serverPublicKeyB64: serverPublicKeyB64,
      publicKeyFingerprint: publicKeyFingerprint,
      devicePrivateKeyB64: devicePrivateKeyB64,
      createdAt: DateTime.now(),
    );

    await _db.into(_db.mcpPeersTable).insert(
          McpPeersTableCompanion.insert(
            id: peer.id,
            label: peer.label,
            endpoint: peer.endpoint,
            serverPublicKeyB64: peer.serverPublicKeyB64,
            publicKeyFingerprint: peer.publicKeyFingerprint,
            devicePrivateKeyB64: peer.devicePrivateKeyB64,
            createdAt: peer.createdAt,
          ),
        );
    return peer;
  }

  Future<void> markSynced(String id, DateTime syncedAt) async {
    await (_db.update(_db.mcpPeersTable)..where((t) => t.id.equals(id))).write(
      McpPeersTableCompanion(lastSyncedAt: Value(syncedAt)),
    );
  }

  Future<void> deletePeer(String id) async {
    await (_db.delete(_db.mcpPeersTable)..where((t) => t.id.equals(id))).go();
  }

  McpPeer _mapPeer(McpPeersTableData row) => McpPeer(
        id: row.id,
        label: row.label,
        endpoint: row.endpoint,
        serverPublicKeyB64: row.serverPublicKeyB64,
        publicKeyFingerprint: row.publicKeyFingerprint,
        devicePrivateKeyB64: row.devicePrivateKeyB64,
        lastSyncedAt: row.lastSyncedAt,
        createdAt: row.createdAt,
      );
}
