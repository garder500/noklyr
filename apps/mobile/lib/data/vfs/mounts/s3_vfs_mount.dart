import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/s3_service.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

class _S3ListBudget {
  _S3ListBudget({required this.maxEntries});
  final int maxEntries;
  int count = 0;
  bool truncated = false;
}

/// Virtual `/s3` mount exposing S3 profiles -> buckets -> objects over HTTP SigV4.
class S3VfsMount {
  S3VfsMount({
    required this.storageRepository,
    S3Service? s3Service,
    this.maxReadBytes = VfsLimits.defaultMaxReadBytes,
    this.maxListEntries = VfsLimits.defaultMaxRemoteListEntries,
    this.maxListPages = VfsLimits.defaultMaxRemoteListPages,
    this.timeout = VfsLimits.defaultRemoteTimeout,
  }) : _s3 = s3Service ?? S3Service(timeout: timeout);

  final StorageRepository storageRepository;
  final S3Service _s3;
  final int maxReadBytes;
  final int maxListEntries;
  final int maxListPages;
  final Duration timeout;

  Future<ToolPolicy> resolvePolicy(VfsPath path, VfsOperation op) async {
    final segs = path.mountSegments;
    if (segs.isEmpty) {
      return op == VfsOperation.list ? ToolPolicy.auto : ToolPolicy.confirm;
    }
    final profiles = await storageRepository.listProfiles();
    final profile = _findProfile(profiles, segs.first);
    if (profile == null) {
      return op == VfsOperation.list || op == VfsOperation.read
          ? ToolPolicy.auto
          : ToolPolicy.confirm;
    }
    return switch (op) {
      VfsOperation.list => profile.mcpListPolicy,
      VfsOperation.read => profile.mcpGetPolicy,
      VfsOperation.write || VfsOperation.edit => profile.mcpPutPolicy,
      VfsOperation.delete => profile.mcpDeletePolicy,
    };
  }

  Future<List<VfsEntry>> list(VfsPath path, {int depth = 1}) async {
    final detailed = await listDetailed(path, depth: depth);
    return detailed.entries;
  }

  Future<VfsListResult> listDetailed(VfsPath path, {int depth = 1}) async {
    final segs = path.mountSegments;
    final boundedDepth = depth.clamp(1, 3);
    final profiles = await storageRepository.listProfiles();
    final budget = _S3ListBudget(maxEntries: maxListEntries);

    if (segs.isEmpty) {
      if (profiles.isEmpty) {
        return const VfsListResult(entries: []);
      }
      final out = <VfsEntry>[];
      for (final profile in profiles) {
        if (budget.count >= budget.maxEntries) {
          budget.truncated = true;
          break;
        }
        final profSeg = _profileSegment(profile);
        final entry = VfsEntry(
          path: '/s3/$profSeg',
          name: profSeg,
          isDir: true,
          mountKind: VfsMountKind.s3,
        );
        out.add(entry);
        budget.count++;
        if (boundedDepth > 1 && budget.count < budget.maxEntries) {
          out.addAll(
            await _listProfileBuckets(
              profile,
              profSeg,
              remainingDepth: boundedDepth - 1,
              budget: budget,
            ),
          );
        }
      }
      return VfsListResult(
        entries: out,
        truncated: budget.truncated,
        scannedEntries: out.length,
        note: budget.truncated
            ? 'S3 listing capped at $maxListEntries entries / $maxListPages pages per prefix.'
            : null,
      );
    }

    final profile = _requireProfile(profiles, segs.first, path.normalized);
    final profSeg = _profileSegment(profile);

    if (segs.length == 1) {
      final entries = await _listProfileBuckets(
        profile,
        profSeg,
        remainingDepth: boundedDepth,
        budget: budget,
      );
      return VfsListResult(
        entries: entries,
        truncated: budget.truncated,
        scannedEntries: entries.length,
        note: budget.truncated
            ? 'S3 listing capped at $maxListEntries entries / $maxListPages pages per prefix.'
            : null,
      );
    }

    final bucket = segs[1];
    final keyOrPrefix = segs.length > 2 ? segs.sublist(2).join('/') : '';
    final folderPrefix = keyOrPrefix.isEmpty ? '' : '$keyOrPrefix/';

    final results = await _listBucketPrefix(
      profile,
      profSeg,
      bucket,
      folderPrefix,
      remainingDepth: boundedDepth,
      vfsRootPath: path.normalized,
      budget: budget,
    );

    if (results.isEmpty && keyOrPrefix.isNotEmpty) {
      // Check if the path points to a single object rather than a prefix.
      final probe = await _wrapS3(
        path.normalized,
        () => _s3.listObjectsPage(
          profile,
          bucket: bucket,
          prefix: keyOrPrefix,
          maxKeys: 5,
        ),
      );
      for (final obj in probe.entries) {
        if (!obj.isPrefix && obj.key == keyOrPrefix) {
          return VfsListResult(
            entries: [
              VfsEntry(
                path: '/s3/$profSeg/$bucket/${obj.key}',
                name: obj.name,
                isDir: false,
                sizeBytes: obj.sizeBytes,
                modifiedAt: obj.lastModified,
                mountKind: VfsMountKind.s3,
              ),
            ],
            scannedEntries: 1,
          );
        }
      }
    }

    return VfsListResult(
      entries: results,
      truncated: budget.truncated,
      scannedEntries: results.length,
      note: budget.truncated
          ? 'S3 listing capped at $maxListEntries entries / $maxListPages pages per prefix.'
          : null,
    );
  }

  Future<VfsReadResult> read(
    VfsPath path, {
    int? startLine,
    int? endLine,
    int maxChars = 32000,
  }) async {
    final target = await _requireObjectTarget(path);
    final bytes = await _wrapS3(
      path.normalized,
      () => _s3.getObjectBytes(
        target.profile,
        target.key,
        bucket: target.bucket,
        maxBytes: maxReadBytes,
      ),
    );
    return WorkspaceStore.decodeReadResult(
      path: path.normalized,
      bytes: bytes,
      startLine: startLine,
      endLine: endLine,
      maxChars: maxChars,
    );
  }

  /// Upload binaire (device → S3) : mêmes garde-fous que [write], aucune
  /// conversion texte — les octets partent tels quels.
  Future<VfsEntry> writeBytes(VfsPath path, List<int> rawBytes) async {
    final target = await _requireObjectTarget(path);
    final bytes = Uint8List.fromList(rawBytes);
    await _wrapS3(
      path.normalized,
      () => _s3.putObjectBytes(
        target.profile,
        target.key,
        bytes,
        bucket: target.bucket,
        contentType: _inferContentType(target.key),
      ),
    );
    return VfsEntry(
      path: path.normalized,
      name: path.segments.last,
      isDir: false,
      sizeBytes: bytes.length,
      modifiedAt: DateTime.now().toUtc(),
      mountKind: VfsMountKind.s3,
    );
  }

  Future<VfsEntry> write(VfsPath path, String content) async {
    final target = await _requireObjectTarget(path);
    final bytes = Uint8List.fromList(utf8.encode(content));
    await _wrapS3(
      path.normalized,
      () => _s3.putObjectBytes(
        target.profile,
        target.key,
        bytes,
        bucket: target.bucket,
        contentType: _inferContentType(target.key),
      ),
    );
    return VfsEntry(
      path: path.normalized,
      name: path.segments.last,
      isDir: false,
      sizeBytes: bytes.length,
      modifiedAt: DateTime.now().toUtc(),
      mountKind: VfsMountKind.s3,
    );
  }

  Future<VfsEditResult> edit(
    VfsPath path, {
    required String oldText,
    required String newText,
    bool replaceAll = false,
  }) async {
    final target = await _requireObjectTarget(path);
    final bytes = await _wrapS3(
      path.normalized,
      () => _s3.getObjectBytes(
        target.profile,
        target.key,
        bucket: target.bucket,
        maxBytes: maxReadBytes,
      ),
    );
    late final String original;
    try {
      original = utf8.decode(bytes);
    } on FormatException {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Cannot text-edit a binary S3 object.',
        path: path.normalized,
      );
    }

    final edited = WorkspaceStore.applyTextEdit(
      path: path.normalized,
      original: original,
      oldText: oldText,
      newText: newText,
      replaceAll: replaceAll,
    );

    final outBytes = Uint8List.fromList(utf8.encode(edited.updated));
    await _wrapS3(
      path.normalized,
      () => _s3.putObjectBytes(
        target.profile,
        target.key,
        outBytes,
        bucket: target.bucket,
        contentType: _inferContentType(target.key),
      ),
    );
    return edited.result;
  }

  Future<bool> delete(VfsPath path) async {
    final target = await _requireObjectTarget(path);
    await _wrapS3(
      path.normalized,
      () => _s3.deleteObject(target.profile, target.key, bucket: target.bucket),
    );
    return true;
  }

  Future<List<VfsEntry>> _listProfileBuckets(
    S3Profile profile,
    String profSeg, {
    required int remainingDepth,
    required _S3ListBudget budget,
  }) async {
    final buckets = profile.isDiscoveryMode
        ? await _wrapS3('/s3/$profSeg', () => _s3.listBuckets(profile))
        : [S3BucketInfo(name: profile.bucket.trim())];

    final out = <VfsEntry>[];
    for (final b in buckets) {
      if (budget.count >= budget.maxEntries) {
        budget.truncated = true;
        break;
      }
      if (b.name.trim().isEmpty) continue;
      final bucketPath = '/s3/$profSeg/${b.name}';
      out.add(
        VfsEntry(
          path: bucketPath,
          name: b.name,
          isDir: true,
          modifiedAt: b.creationDate,
          mountKind: VfsMountKind.s3,
        ),
      );
      budget.count++;
      if (remainingDepth > 1 && budget.count < budget.maxEntries) {
        out.addAll(
          await _listBucketPrefix(
            profile,
            profSeg,
            b.name,
            '',
            remainingDepth: remainingDepth - 1,
            vfsRootPath: bucketPath,
            budget: budget,
          ),
        );
      }
    }
    return out;
  }

  Future<List<VfsEntry>> _listBucketPrefix(
    S3Profile profile,
    String profSeg,
    String bucket,
    String prefix, {
    required int remainingDepth,
    required String vfsRootPath,
    required _S3ListBudget budget,
  }) async {
    final entries = <S3ObjectEntry>[];
    String? token;
    var pages = 0;
    do {
      if (budget.count >= budget.maxEntries || pages >= maxListPages) {
        budget.truncated = true;
        break;
      }
      pages++;
      final page = await _wrapS3(
        vfsRootPath,
        () => _s3.listObjectsPage(
          profile,
          bucket: bucket,
          prefix: prefix,
          continuationToken: token,
          maxKeys: 200,
        ),
      );
      entries.addAll(page.entries);
      token = page.isTruncated ? page.nextContinuationToken : null;
      if (token != null && token.isNotEmpty && pages >= maxListPages) {
        budget.truncated = true;
        break;
      }
    } while (token != null &&
        token.isNotEmpty &&
        budget.count + entries.length < budget.maxEntries);

    final out = <VfsEntry>[];
    for (final item in entries) {
      if (budget.count >= budget.maxEntries) {
        budget.truncated = true;
        break;
      }
      final cleanKey = item.key.replaceAll(RegExp(r'/+$'), '');
      if (cleanKey.isEmpty) continue;
      final vfsItemPath = '/s3/$profSeg/$bucket/$cleanKey';
      out.add(
        VfsEntry(
          path: vfsItemPath,
          name: item.name,
          isDir: item.isPrefix,
          sizeBytes: item.isPrefix ? 0 : item.sizeBytes,
          modifiedAt: item.lastModified,
          mountKind: VfsMountKind.s3,
        ),
      );
      budget.count++;
      if (item.isPrefix &&
          remainingDepth > 1 &&
          budget.count < budget.maxEntries) {
        final subPrefix = item.key.endsWith('/') ? item.key : '${item.key}/';
        out.addAll(
          await _listBucketPrefix(
            profile,
            profSeg,
            bucket,
            subPrefix,
            remainingDepth: remainingDepth - 1,
            vfsRootPath: vfsItemPath,
            budget: budget,
          ),
        );
      }
    }
    return out;
  }

  Future<({S3Profile profile, String bucket, String key})> _requireObjectTarget(
    VfsPath path,
  ) async {
    final segs = path.mountSegments;
    if (segs.length < 3) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'S3 object path must include /s3/<profile>/<bucket>/<key>.',
        path: path.normalized,
      );
    }
    final profiles = await storageRepository.listProfiles();
    final profile = _requireProfile(profiles, segs.first, path.normalized);
    final bucket = segs[1];
    final key = segs.sublist(2).join('/');
    if (bucket.isEmpty || key.isEmpty) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'S3 object path requires non-empty bucket and key.',
        path: path.normalized,
      );
    }
    return (profile: profile, bucket: bucket, key: key);
  }

  S3Profile _requireProfile(
    List<S3Profile> profiles,
    String ref,
    String fullPath,
  ) {
    final match = _findProfile(profiles, ref);
    if (match == null) {
      throw VfsException(
        VfsErrorCode.notFound,
        'S3 profile "$ref" not found.',
        path: fullPath,
      );
    }
    return match;
  }

  static S3Profile? _findProfile(List<S3Profile> profiles, String ref) {
    final q = ref.trim().toLowerCase();
    for (final p in profiles) {
      if (p.id.toLowerCase() == q ||
          p.label.trim().toLowerCase() == q ||
          _profileSegment(p).toLowerCase() == q ||
          _slug(p.label) == q) {
        return p;
      }
    }
    return null;
  }

  static String _profileSegment(S3Profile p) {
    final sanitized = p.label.trim().replaceAll('/', '-');
    return sanitized.isEmpty ? p.id : sanitized;
  }

  static String _slug(String raw) => raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  static String _inferContentType(String key) {
    final lower = key.toLowerCase();
    if (lower.endsWith('.json')) return 'application/json; charset=utf-8';
    if (lower.endsWith('.md')) return 'text/markdown; charset=utf-8';
    if (lower.endsWith('.yaml') || lower.endsWith('.yml')) {
      return 'application/yaml; charset=utf-8';
    }
    if (lower.endsWith('.html')) return 'text/html; charset=utf-8';
    if (lower.endsWith('.svg')) return 'image/svg+xml; charset=utf-8';
    if (lower.endsWith('.css')) return 'text/css; charset=utf-8';
    if (lower.endsWith('.js')) return 'application/javascript; charset=utf-8';
    return 'text/plain; charset=utf-8';
  }

  Future<T> _wrapS3<T>(String path, Future<T> Function() fn) async {
    try {
      return await fn().timeout(timeout);
    } on S3Exception catch (e) {
      final code = switch (e.statusCode) {
        404 => VfsErrorCode.notFound,
        401 || 403 => VfsErrorCode.permissionDenied,
        413 => VfsErrorCode.fileTooLarge,
        >= 500 => VfsErrorCode.mountDisconnected,
        _ => VfsErrorCode.unavailable,
      };
      throw VfsException(code, e.message, path: path);
    } on TimeoutException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'S3 mount timed out after ${timeout.inSeconds}s: $e',
        path: path,
      );
    } on SocketException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'S3 mount unreachable: ${e.message}',
        path: path,
      );
    } on HandshakeException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'S3 TLS handshake failed: ${e.message}',
        path: path,
      );
    } on http.ClientException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'S3 connection failed: ${e.message}',
        path: path,
      );
    }
  }
}
