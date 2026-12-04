import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for S3-compatible storage profiles stored in the Vault.
class StorageRepository {
  StorageRepository({
    required NoklyrDatabase database,
    Uuid? uuid,
  })  : _db = database,
        _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  Future<List<S3Profile>> listProfiles() async {
    final rows = await (_db.select(_db.s3ProfilesTable)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows.map(_mapProfile).toList();
  }

  Future<S3Profile> createProfile({
    required String label,
    required S3ProviderPreset provider,
    required String endpoint,
    required String region,
    required String bucket,
    required String accessKeyId,
    required String secretAccessKey,
    bool pathStyle = true,
  }) async {
    final profile = S3Profile(
      id: _uuid.v4(),
      label: label.trim(),
      provider: provider,
      endpoint: endpoint.trim(),
      region: region.trim().isEmpty ? provider.defaultRegion : region.trim(),
      bucket: bucket.trim(),
      accessKeyId: accessKeyId.trim(),
      secretAccessKey: secretAccessKey.trim(),
      pathStyle: pathStyle,
      createdAt: DateTime.now(),
    );

    await _db.into(_db.s3ProfilesTable).insert(_toCompanion(profile));
    return profile;
  }

  Future<void> updateProfile(S3Profile profile) async {
    await (_db.update(_db.s3ProfilesTable)
          ..where((t) => t.id.equals(profile.id)))
        .write(_toCompanion(profile));
  }

  Future<void> deleteProfile(String id) async {
    await (_db.delete(_db.s3ProfilesTable)..where((t) => t.id.equals(id))).go();
  }

  S3Profile _mapProfile(S3ProfilesTableData row) => S3Profile(
        id: row.id,
        label: row.label,
        provider: S3ProviderPreset.fromName(row.provider),
        endpoint: row.endpoint,
        region: row.region,
        bucket: row.bucket,
        accessKeyId: row.accessKeyId,
        secretAccessKey: row.secretAccessKey,
        pathStyle: row.pathStyle,
        shareWithMcp: row.shareWithMcp,
        mcpListPolicy: ToolPolicy.fromName(row.mcpListPolicy),
        mcpGetPolicy: ToolPolicy.fromName(row.mcpGetPolicy),
        mcpPutPolicy: ToolPolicy.fromName(row.mcpPutPolicy),
        mcpDeletePolicy: ToolPolicy.fromName(row.mcpDeletePolicy),
        createdAt: row.createdAt,
      );

  S3ProfilesTableCompanion _toCompanion(S3Profile profile) =>
      S3ProfilesTableCompanion(
        id: Value(profile.id),
        label: Value(profile.label),
        provider: Value(profile.provider.name),
        endpoint: Value(profile.endpoint),
        region: Value(profile.region),
        bucket: Value(profile.bucket),
        accessKeyId: Value(profile.accessKeyId),
        secretAccessKey: Value(profile.secretAccessKey),
        pathStyle: Value(profile.pathStyle),
        shareWithMcp: Value(profile.shareWithMcp),
        mcpListPolicy: Value(profile.mcpListPolicy.name),
        mcpGetPolicy: Value(profile.mcpGetPolicy.name),
        mcpPutPolicy: Value(profile.mcpPutPolicy.name),
        mcpDeletePolicy: Value(profile.mcpDeletePolicy.name),
        createdAt: Value(profile.createdAt),
      );
}
