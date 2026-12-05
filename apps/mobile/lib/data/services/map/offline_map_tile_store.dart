import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:noklyr/data/services/map/map_math.dart';
import 'package:noklyr/data/services/map/map_routing_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Ancestor tile fallback result when a deeper zoom tile is missing offline.
class CachedAncestorTile {
  const CachedAncestorTile({
    required this.coord,
    required this.bytes,
    required this.subLeft,
    required this.subTop,
    required this.subSize,
  });

  final MapTileCoord coord;
  final Uint8List bytes;
  final double subLeft;
  final double subTop;
  final double subSize;
}

/// Summary returned after downloading an offline route's corridor tiles.
class TileDownloadResult {
  const TileDownloadResult({
    required this.cachedKeys,
    required this.totalBytes,
    required this.complete,
    required this.failedCount,
    required this.cancelled,
  });

  final List<String> cachedKeys;
  final int totalBytes;
  final bool complete;
  final int failedCount;
  final bool cancelled;
}

class _MemoryTileEntry {
  const _MemoryTileEntry(this.bytes, {required this.pinned});

  final Uint8List bytes;
  final bool pinned;
}

/// Disk-backed slippy tile cache (`pinned/` for saved offline routes + LRU `browse/`).
class OfflineMapTileStore {
  OfflineMapTileStore({
    Directory? rootDir,
    http.Client? client,
    this.tileUrlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    this.maxBrowseBytes = 25 * 1024 * 1024,
    this.maxMemoryEntries = 180,
  }) : _injectedRootDir = rootDir,
       _client = client ?? http.Client(),
       _ownsClient = client == null;

  final Directory? _injectedRootDir;
  final http.Client _client;
  final bool _ownsClient;
  final String tileUrlTemplate;
  final int maxBrowseBytes;
  final int maxMemoryEntries;

  Directory? _cachedRootDir;
  final LinkedHashMap<String, _MemoryTileEntry> _memCache =
      LinkedHashMap<String, _MemoryTileEntry>();
  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  bool _trimmingBrowse = false;

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Future<Directory> _resolveRootDir() async {
    if (_cachedRootDir != null) return _cachedRootDir!;
    if (_injectedRootDir != null) {
      _cachedRootDir = _injectedRootDir;
      return _cachedRootDir!;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'offline_map_tiles'));
    await dir.create(recursive: true);
    _cachedRootDir = dir;
    return dir;
  }

  File _tileFile(Directory root, String bucket, MapTileCoord c) =>
      File(p.join(root.path, bucket, '${c.z}', '${c.x}', '${c.y}.png'));

  void _putMemory(String key, Uint8List bytes, {required bool pinned}) {
    final existing = _memCache.remove(key);
    final keepPinned = pinned || (existing?.pinned ?? false);
    _memCache[key] = _MemoryTileEntry(bytes, pinned: keepPinned);
    while (_memCache.length > maxMemoryEntries) {
      _memCache.remove(_memCache.keys.first);
    }
  }

  Uint8List? _touchMemory(String key) {
    final existing = _memCache.remove(key);
    if (existing == null) return null;
    _memCache[key] = existing;
    return existing.bytes;
  }

  static bool isValidPngBytes(Uint8List bytes) =>
      bytes.length > 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47;

  Future<Uint8List?> readCachedTile(MapTileCoord coord) async {
    final mem = _touchMemory(coord.key);
    if (mem != null) return mem;

    final root = await _resolveRootDir();
    final pinnedFile = _tileFile(root, 'pinned', coord);
    if (await pinnedFile.exists()) {
      final bytes = await pinnedFile.readAsBytes();
      if (isValidPngBytes(bytes)) {
        _putMemory(coord.key, bytes, pinned: true);
        return bytes;
      }
    }

    final browseFile = _tileFile(root, 'browse', coord);
    if (await browseFile.exists()) {
      final bytes = await browseFile.readAsBytes();
      if (isValidPngBytes(bytes)) {
        _putMemory(coord.key, bytes, pinned: false);
        return bytes;
      }
    }
    return null;
  }

  /// Finds the nearest cached lower-zoom ancestor tile (up to [maxLevelsUp])
  /// along with the exact normalized `[0..1]` crop rectangle inside it.
  Future<CachedAncestorTile?> findBestCachedAncestor(
    MapTileCoord coord, {
    int maxLevelsUp = 4,
  }) async {
    for (var diff = 1; diff <= maxLevelsUp; diff++) {
      final parentZ = coord.z - diff;
      if (parentZ < 0) break;
      final parentX = coord.x >> diff;
      final parentY = coord.y >> diff;
      final parentCoord = MapTileCoord(parentZ, parentX, parentY);
      final bytes = await readCachedTile(parentCoord);
      if (bytes == null) continue;

      final scale = 1 << diff;
      final subSize = 1.0 / scale;
      final subLeft = (coord.x - (parentX << diff)) * subSize;
      final subTop = (coord.y - (parentY << diff)) * subSize;
      return CachedAncestorTile(
        coord: parentCoord,
        bytes: bytes,
        subLeft: subLeft,
        subTop: subTop,
        subSize: subSize,
      );
    }
    return null;
  }

  Uri _tileUri(MapTileCoord coord) {
    final url = tileUrlTemplate
        .replaceAll('{z}', '${coord.z}')
        .replaceAll('{x}', '${coord.x}')
        .replaceAll('{y}', '${coord.y}');
    return Uri.parse(url);
  }

  Future<Uint8List?> _downloadBytes(MapTileCoord coord) async {
    final resp = await _client
        .get(_tileUri(coord), headers: {'User-Agent': kMapUserAgent})
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) return null;
    final bytes = resp.bodyBytes;
    if (!isValidPngBytes(bytes)) return null;
    return bytes;
  }

  Future<void> _writeAtomic(File file, Uint8List bytes) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp.${DateTime.now().microsecondsSinceEpoch}');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }

  /// Fetches a tile over HTTP, stores it in `browse/`, and caches it in memory.
  /// Network failures propagate (or return null on HTTP non-200 / invalid PNG).
  Future<Uint8List?> fetchTileOnline(MapTileCoord coord) {
    final inflight = _inFlight[coord.key];
    if (inflight != null) return inflight;

    final future = () async {
      try {
        final bytes = await _downloadBytes(coord);
        if (bytes == null) return null;
        final root = await _resolveRootDir();
        await _writeAtomic(_tileFile(root, 'browse', coord), bytes);
        _putMemory(coord.key, bytes, pinned: false);
        unawaited(_enforceBrowseLimit(root));
        return bytes;
      } finally {
        _inFlight.remove(coord.key);
      }
    }();

    _inFlight[coord.key] = future;
    return future;
  }

  /// Downloads and locks every tile in [tiles] inside `pinned/` for offline use.
  Future<TileDownloadResult> downloadCorridor(
    List<MapTileCoord> tiles, {
    void Function(int done, int total, int bytes)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (tiles.isEmpty) {
      return const TileDownloadResult(
        cachedKeys: [],
        totalBytes: 0,
        complete: true,
        failedCount: 0,
        cancelled: false,
      );
    }

    final root = await _resolveRootDir();
    final total = tiles.length;
    var cursor = 0;
    var done = 0;
    var totalBytes = 0;
    var failedCount = 0;
    var cancelled = false;
    final keyResults = List<String?>.filled(total, null);

    Future<void> worker() async {
      var didFetchNetwork = false;
      while (true) {
        if (isCancelled?.call() == true) {
          cancelled = true;
          return;
        }
        if (cursor >= total) return;
        final idx = cursor++;
        final coord = tiles[idx];

        final pinnedFile = _tileFile(root, 'pinned', coord);
        Uint8List? bytes;

        if (await pinnedFile.exists()) {
          final existing = await pinnedFile.readAsBytes();
          if (isValidPngBytes(existing)) {
            bytes = existing;
          }
        }

        if (bytes == null) {
          final browseFile = _tileFile(root, 'browse', coord);
          if (await browseFile.exists()) {
            final browsed = await browseFile.readAsBytes();
            if (isValidPngBytes(browsed)) {
              await _writeAtomic(pinnedFile, browsed);
              bytes = browsed;
            }
          }
        }

        if (bytes == null) {
          if (didFetchNetwork) {
            await Future<void>.delayed(const Duration(milliseconds: 60));
            if (isCancelled?.call() == true) {
              cancelled = true;
              return;
            }
          }
          didFetchNetwork = true;
          for (var attempt = 0; attempt < 2; attempt++) {
            try {
              bytes = await _downloadBytes(coord);
              if (bytes != null) break;
            } catch (_) {
              if (attempt == 0) {
                await Future<void>.delayed(const Duration(milliseconds: 120));
              }
            }
          }
          if (bytes != null) {
            await _writeAtomic(pinnedFile, bytes);
          }
        }

        if (bytes != null) {
          _putMemory(coord.key, bytes, pinned: true);
          keyResults[idx] = coord.key;
          totalBytes += bytes.length;
        } else {
          failedCount++;
        }

        done++;
        onProgress?.call(done, total, totalBytes);
      }
    }

    await Future.wait([worker(), worker()]);

    final cachedKeys = keyResults.whereType<String>().toList();
    final complete =
        !cancelled && failedCount == 0 && cachedKeys.length == tiles.length;
    return TileDownloadResult(
      cachedKeys: cachedKeys,
      totalBytes: totalBytes,
      complete: complete,
      failedCount: failedCount,
      cancelled: cancelled,
    );
  }

  /// Deletes PNG files in `pinned/` not in [stillReferencedKeys].
  Future<int> pruneUnreferencedPinnedTiles(Set<String> stillReferencedKeys) async {
    final root = await _resolveRootDir();
    final pinnedDir = Directory(p.join(root.path, 'pinned'));
    if (!await pinnedDir.exists()) return 0;

    var deleted = 0;
    await for (final entity in pinnedDir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      if (!entity.path.endsWith('.png')) continue;
      final rel = p.relative(entity.path, from: pinnedDir.path);
      final normalizedKey = rel
          .replaceAll('\\', '/')
          .replaceFirst(RegExp(r'\.png$'), '');
      if (!stillReferencedKeys.contains(normalizedKey)) {
        await entity.delete();
        final entry = _memCache[normalizedKey];
        if (entry != null && entry.pinned) {
          _memCache.remove(normalizedKey);
        }
        deleted++;
      }
    }
    await _removeEmptyDirs(pinnedDir);
    return deleted;
  }

  /// Clears transient `browse/` cache files and unpinned memory tiles.
  Future<int> clearBrowseCache() async {
    final root = await _resolveRootDir();
    final browseDir = Directory(p.join(root.path, 'browse'));
    var freed = 0;
    if (await browseDir.exists()) {
      await for (final entity in browseDir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          freed += await entity.length();
          await entity.delete();
        }
      }
      await _removeEmptyDirs(browseDir);
    }
    final keysToRemove = _memCache.entries
        .where((e) => !e.value.pinned)
        .map((e) => e.key)
        .toList();
    for (final k in keysToRemove) {
      _memCache.remove(k);
    }
    return freed;
  }

  Future<({int pinnedBytes, int browseBytes, int pinnedCount})> storageStats() async {
    final root = await _resolveRootDir();
    final pinnedDir = Directory(p.join(root.path, 'pinned'));
    final browseDir = Directory(p.join(root.path, 'browse'));
    var pinnedBytes = 0;
    var pinnedCount = 0;
    var browseBytes = 0;

    if (await pinnedDir.exists()) {
      await for (final entity in pinnedDir.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.png')) {
          pinnedCount++;
          pinnedBytes += await entity.length();
        }
      }
    }
    if (await browseDir.exists()) {
      await for (final entity in browseDir.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.png')) {
          browseBytes += await entity.length();
        }
      }
    }
    return (
      pinnedBytes: pinnedBytes,
      browseBytes: browseBytes,
      pinnedCount: pinnedCount,
    );
  }

  Future<void> _enforceBrowseLimit(Directory root) async {
    if (_trimmingBrowse) return;
    _trimmingBrowse = true;
    try {
      final browseDir = Directory(p.join(root.path, 'browse'));
      if (!await browseDir.exists()) return;
      final files = <({File file, DateTime modified, int size})>[];
      var total = 0;
      await for (final entity in browseDir.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.png')) {
          final stat = await entity.stat();
          total += stat.size;
          files.add((file: entity, modified: stat.modified, size: stat.size));
        }
      }
      if (total <= maxBrowseBytes) return;
      files.sort((a, b) => a.modified.compareTo(b.modified));
      for (final f in files) {
        if (total <= (maxBrowseBytes * 0.8).round()) break;
        if (await f.file.exists()) {
          await f.file.delete();
          total -= f.size;
        }
      }
      await _removeEmptyDirs(browseDir);
    } finally {
      _trimmingBrowse = false;
    }
  }

  Future<void> _removeEmptyDirs(Directory dir) async {
    if (!await dir.exists()) return;
    final subDirs = <Directory>[];
    await for (final entity in dir.list(recursive: false, followLinks: false)) {
      if (entity is Directory) subDirs.add(entity);
    }
    for (final sub in subDirs) {
      await _removeEmptyDirs(sub);
      try {
        if (await sub.list().isEmpty) {
          await sub.delete();
        }
      } catch (_) {}
    }
  }
}
