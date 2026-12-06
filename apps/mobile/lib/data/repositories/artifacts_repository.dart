import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:noklyr/data/repositories/artifact_blob_store.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single repository for Vault-persisted [AppArtifact]s across scopes
/// (`global`, `game`, `project`, `conversation`).
///
/// When [blobDirectory] is provided, binary artifacts are stored directly as
/// raw files on disk (`storagePath`) while SQLite retains metadata + SHA-256 and
/// leaves `content` empty, avoiding +33% base64 bloat in the encrypted DB.
class ArtifactsRepository {
  ArtifactsRepository(this._db, {this._blobDirectory});

  final NoklyrDatabase _db;
  final Directory? _blobDirectory;
  static const _uuid = Uuid();
  static const int maxArtifactBytes = 512 * 1024;
  static const int maxBinaryArtifactBytes = 8 * 1024 * 1024;

  Future<List<AppArtifact>> listAll({
    ArtifactScope? scope,
    String? scopeId,
    String? query,
  }) async {
    final stmt = _db.select(_db.artifactsTable)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    if (scope != null) {
      stmt.where((t) => t.scope.equals(scope.name));
    }
    if (scopeId != null && scopeId.trim().isNotEmpty) {
      final cleanId = scopeId.trim();
      stmt.where((t) => t.scopeId.equals(cleanId));
    }
    final rows = await stmt.get();
    var list = rows.map(_map).toList();
    final q = query?.trim().toLowerCase() ?? '';
    if (q.isNotEmpty) {
      list = list
          .where(
            (a) =>
                a.name.toLowerCase().contains(q) ||
                a.title.toLowerCase().contains(q) ||
                a.description.toLowerCase().contains(q) ||
                a.mimeType.toLowerCase().contains(q),
          )
          .toList();
    }
    return list;
  }

  Future<List<AppArtifact>> listForScope(
    ArtifactScope scope, [
    String scopeId = '',
  ]) async {
    final cleanScopeId = AppArtifact.normalizeScopeId(scope, scopeId);
    final rows = await (_db.select(_db.artifactsTable)
          ..where(
            (t) =>
                t.scope.equals(scope.name) & t.scopeId.equals(cleanScopeId),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
    return rows.map(_map).toList();
  }

  Future<List<AppArtifact>> listGlobal() => listForScope(ArtifactScope.global);

  Future<AppArtifact?> getArtifact({
    required ArtifactScope scope,
    String scopeId = '',
    required String name,
  }) async {
    final cleanName = AppArtifact.normalizeName(name);
    final cleanScopeId = AppArtifact.normalizeScopeId(scope, scopeId);
    final row = await (_db.select(_db.artifactsTable)
          ..where(
            (t) =>
                t.scope.equals(scope.name) &
                t.scopeId.equals(cleanScopeId) &
                t.name.equals(cleanName),
          ))
        .getSingleOrNull();
    return row == null ? null : _map(row);
  }

  Future<AppArtifact?> getById(String id) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return null;
    final row = await (_db.select(_db.artifactsTable)
          ..where((t) => t.id.equals(cleanId)))
        .getSingleOrNull();
    return row == null ? null : _map(row);
  }

  Future<Uint8List?> readBytes(AppArtifact artifact) =>
      readArtifactBytes(artifact);

  Future<String> readBase64(AppArtifact artifact) =>
      readArtifactBase64(artifact);

  /// Persists raw binary [bytes] directly without forcing base64 in SQLite.
  Future<AppArtifact> upsertBinaryArtifact({
    ArtifactScope scope = ArtifactScope.global,
    String scopeId = '',
    required String name,
    required Uint8List bytes,
    String? title,
    String? description,
    String? mimeType,
  }) {
    final cleanName = AppArtifact.normalizeName(name);
    final resolvedMime = (mimeType != null && mimeType.trim().isNotEmpty)
        ? mimeType.trim().toLowerCase()
        : AppArtifact.inferMimeType(cleanName);
    return _saveArtifact(
      scope: scope,
      scopeId: scopeId,
      cleanName: cleanName,
      resolvedMime: resolvedMime,
      isBase64: true,
      rawBytes: bytes,
      textContent: null,
      title: title,
      description: description,
    );
  }

  Future<AppArtifact> upsertArtifact({
    ArtifactScope scope = ArtifactScope.global,
    String scopeId = '',
    required String name,
    required String content,
    String? title,
    String? description,
    String? mimeType,
    bool? isBase64,
  }) {
    final cleanName = AppArtifact.normalizeName(name);
    final resolvedMime = (mimeType != null && mimeType.trim().isNotEmpty)
        ? mimeType.trim().toLowerCase()
        : AppArtifact.inferMimeType(cleanName);
    final resolvedB64 = isBase64 ?? AppArtifact.inferIsBase64(resolvedMime);

    final Uint8List rawBytes;
    final String? textContent;
    if (resolvedB64) {
      final compact = content.replaceAll(RegExp(r'\s+'), '');
      rawBytes = Uint8List.fromList(base64Decode(compact));
      textContent = _blobDirectory == null ? compact : null;
    } else {
      rawBytes = Uint8List.fromList(utf8.encode(content));
      textContent = content;
    }

    return _saveArtifact(
      scope: scope,
      scopeId: scopeId,
      cleanName: cleanName,
      resolvedMime: resolvedMime,
      isBase64: resolvedB64,
      rawBytes: rawBytes,
      textContent: textContent,
      title: title,
      description: description,
    );
  }

  Future<AppArtifact> _saveArtifact({
    required ArtifactScope scope,
    required String scopeId,
    required String cleanName,
    required String resolvedMime,
    required bool isBase64,
    required Uint8List rawBytes,
    required String? textContent,
    String? title,
    String? description,
  }) async {
    final cleanScopeId = AppArtifact.normalizeScopeId(scope, scopeId);
    if (scope != ArtifactScope.global && cleanScopeId.isEmpty) {
      throw FormatException(
        'scope_id requis pour un artifact de portée ${scope.name}.',
      );
    }

    final cap = isBase64 ? maxBinaryArtifactBytes : maxArtifactBytes;
    if (rawBytes.length > cap) {
      throw FormatException(
        'Artifact "$cleanName" trop volumineux (${rawBytes.length} o > max $cap o).',
      );
    }

    final digest = sha256.convert(rawBytes).toString();
    final now = DateTime.now();
    final existing = await getArtifact(
      scope: scope,
      scopeId: cleanScopeId,
      name: cleanName,
    );
    final id = existing?.id ?? _uuid.v4();
    final createdAt = existing?.createdAt ?? now;
    final resolvedTitle = title?.trim() ?? existing?.title ?? '';
    final resolvedDescription =
        description?.trim() ?? existing?.description ?? '';

    String storedContent;
    String? storagePath;
    if (isBase64 && _blobDirectory != null) {
      final targetPath =
          '${_blobDirectory.path}${Platform.pathSeparator}${artifactBlobFilename(id, cleanName)}';
      await writeArtifactBlobAtomically(targetPath, rawBytes);
      storagePath = targetPath;
      storedContent = '';
      if (existing?.storagePath != null &&
          existing!.storagePath != targetPath) {
        await deleteArtifactBlobQuietly(existing.storagePath);
      }
    } else {
      storedContent = textContent ?? base64Encode(rawBytes);
      storagePath = null;
      if (existing?.storagePath != null) {
        await deleteArtifactBlobQuietly(existing!.storagePath);
      }
    }

    await _db.into(_db.artifactsTable).insertOnConflictUpdate(
          ArtifactsTableCompanion.insert(
            id: id,
            scope: Value(scope.name),
            scopeId: Value(cleanScopeId),
            name: cleanName,
            title: Value(resolvedTitle),
            description: Value(resolvedDescription),
            mimeType: resolvedMime,
            content: storedContent,
            isBase64: Value(isBase64),
            storagePath: Value(storagePath),
            sizeBytes: Value(rawBytes.length),
            sha256: Value(digest),
            createdAt: createdAt,
            updatedAt: now,
          ),
        );

    return AppArtifact(
      id: id,
      scope: scope,
      scopeId: cleanScopeId,
      name: cleanName,
      title: resolvedTitle,
      description: resolvedDescription,
      mimeType: resolvedMime,
      content: storedContent,
      isBase64: isBase64,
      storagePath: storagePath,
      sizeBytes: rawBytes.length,
      sha256: digest,
      createdAt: createdAt,
      updatedAt: now,
    );
  }

  /// Moves any legacy base64-inline binary rows into direct files inside
  /// [_blobDirectory] and clears `content` in SQLite. Safe & idempotent.
  Future<int> migrateInlineBinaryArtifacts() async {
    final dir = _blobDirectory;
    if (dir == null) return 0;

    final rows = await (_db.select(_db.artifactsTable)
          ..where(
            (t) =>
                t.isBase64.equals(true) &
                (t.storagePath.isNull() | t.storagePath.equals('')) &
                t.content.isNotValue(''),
          ))
        .get();
    var migrated = 0;
    for (final row in rows) {
      try {
        final compact = row.content.replaceAll(RegExp(r'\s+'), '');
        if (compact.isEmpty) continue;
        final bytes = Uint8List.fromList(base64Decode(compact));
        final targetPath =
            '${dir.path}${Platform.pathSeparator}${artifactBlobFilename(row.id, row.name)}';
        await writeArtifactBlobAtomically(targetPath, bytes);
        final digest = sha256.convert(bytes).toString();
        await (_db.update(_db.artifactsTable)
              ..where((t) => t.id.equals(row.id)))
            .write(
          ArtifactsTableCompanion(
            content: const Value(''),
            storagePath: Value(targetPath),
            sizeBytes: Value(bytes.length),
            sha256: Value(digest),
          ),
        );
        migrated++;
      } catch (_) {
        // Leave malformed legacy rows untouched so nothing is lost.
      }
    }
    return migrated;
  }

  Future<bool> deleteArtifact({
    required ArtifactScope scope,
    String scopeId = '',
    required String name,
  }) async {
    final cleanName = AppArtifact.normalizeName(name);
    final cleanScopeId = AppArtifact.normalizeScopeId(scope, scopeId);
    final existing = await getArtifact(
      scope: scope,
      scopeId: cleanScopeId,
      name: cleanName,
    );
    final count = await (_db.delete(_db.artifactsTable)
          ..where(
            (t) =>
                t.scope.equals(scope.name) &
                t.scopeId.equals(cleanScopeId) &
                t.name.equals(cleanName),
          ))
        .go();
    if (existing != null) {
      await deleteArtifactBlobQuietly(existing.storagePath);
    }
    return count > 0;
  }

  Future<bool> deleteById(String id) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return false;
    final existing = await getById(cleanId);
    final count = await (_db.delete(_db.artifactsTable)
          ..where((t) => t.id.equals(cleanId)))
        .go();
    if (existing != null) {
      await deleteArtifactBlobQuietly(existing.storagePath);
    }
    return count > 0;
  }

  Future<int> deleteByScope(ArtifactScope scope, String scopeId) async {
    final cleanScopeId = AppArtifact.normalizeScopeId(scope, scopeId);
    final rows = await (_db.select(_db.artifactsTable)
          ..where(
            (t) =>
                t.scope.equals(scope.name) & t.scopeId.equals(cleanScopeId),
          ))
        .get();
    final count = await (_db.delete(_db.artifactsTable)
          ..where(
            (t) =>
                t.scope.equals(scope.name) & t.scopeId.equals(cleanScopeId),
          ))
        .go();
    for (final row in rows) {
      await deleteArtifactBlobQuietly(row.storagePath);
    }
    return count;
  }

  Future<Map<String, ({int count, int totalBytes})>> statsByScopeId(
    ArtifactScope scope,
  ) async {
    final rows = await (_db.select(_db.artifactsTable)
          ..where((t) => t.scope.equals(scope.name)))
        .get();
    final stats = <String, ({int count, int totalBytes})>{};
    for (final r in rows) {
      final prev = stats[r.scopeId] ?? (count: 0, totalBytes: 0);
      stats[r.scopeId] = (
        count: prev.count + 1,
        totalBytes: prev.totalBytes + r.sizeBytes,
      );
    }
    return stats;
  }

  AppArtifact _map(ArtifactsTableData r) => AppArtifact(
        id: r.id,
        scope: ArtifactScope.fromName(r.scope),
        scopeId: r.scopeId,
        name: r.name,
        title: r.title,
        description: r.description,
        mimeType: r.mimeType,
        content: r.content,
        isBase64: r.isBase64,
        storagePath: r.storagePath,
        sizeBytes: r.sizeBytes,
        sha256: r.sha256,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      );
}
