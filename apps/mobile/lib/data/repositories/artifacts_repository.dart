import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single repository for Vault-persisted [AppArtifact]s across scopes
/// (`global`, `game`, `project`, `conversation`).
class ArtifactsRepository {
  ArtifactsRepository(this._db);

  final NoklyrDatabase _db;
  static const _uuid = Uuid();
  static const int maxArtifactBytes = 512 * 1024;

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

  Future<AppArtifact> upsertArtifact({
    ArtifactScope scope = ArtifactScope.global,
    String scopeId = '',
    required String name,
    required String content,
    String? title,
    String? description,
    String? mimeType,
    bool? isBase64,
  }) async {
    final cleanName = AppArtifact.normalizeName(name);
    final cleanScopeId = AppArtifact.normalizeScopeId(scope, scopeId);
    if (scope != ArtifactScope.global && cleanScopeId.isEmpty) {
      throw FormatException(
        'scope_id requis pour un artifact de portée ${scope.name}.',
      );
    }

    final resolvedMime = (mimeType != null && mimeType.trim().isNotEmpty)
        ? mimeType.trim().toLowerCase()
        : AppArtifact.inferMimeType(cleanName);
    final resolvedB64 = isBase64 ?? AppArtifact.inferIsBase64(resolvedMime);

    final String storedContent;
    final List<int> rawBytes;
    if (resolvedB64) {
      final compact = content.replaceAll(RegExp(r'\s+'), '');
      rawBytes = base64Decode(compact);
      storedContent = compact;
    } else {
      rawBytes = utf8.encode(content);
      storedContent = content;
    }

    if (rawBytes.length > maxArtifactBytes) {
      throw FormatException(
        'Artifact "$cleanName" trop volumineux (${rawBytes.length} o > max $maxArtifactBytes o).',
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
            isBase64: Value(resolvedB64),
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
      isBase64: resolvedB64,
      sizeBytes: rawBytes.length,
      sha256: digest,
      createdAt: createdAt,
      updatedAt: now,
    );
  }

  Future<bool> deleteArtifact({
    required ArtifactScope scope,
    String scopeId = '',
    required String name,
  }) async {
    final cleanName = AppArtifact.normalizeName(name);
    final cleanScopeId = AppArtifact.normalizeScopeId(scope, scopeId);
    final count = await (_db.delete(_db.artifactsTable)
          ..where(
            (t) =>
                t.scope.equals(scope.name) &
                t.scopeId.equals(cleanScopeId) &
                t.name.equals(cleanName),
          ))
        .go();
    return count > 0;
  }

  Future<bool> deleteById(String id) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty) return false;
    final count = await (_db.delete(_db.artifactsTable)
          ..where((t) => t.id.equals(cleanId)))
        .go();
    return count > 0;
  }

  Future<int> deleteByScope(ArtifactScope scope, String scopeId) {
    final cleanScopeId = AppArtifact.normalizeScopeId(scope, scopeId);
    return (_db.delete(_db.artifactsTable)
          ..where(
            (t) =>
                t.scope.equals(scope.name) & t.scopeId.equals(cleanScopeId),
          ))
        .go();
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
        sizeBytes: r.sizeBytes,
        sha256: r.sha256,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      );
}
