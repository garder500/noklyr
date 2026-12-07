import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:noklyr/data/vfs/context_truncation.dart';
import 'package:noklyr/data/vfs/mounts/companion_vfs_mount.dart';
import 'package:noklyr/data/vfs/mounts/nodes_vfs_mount.dart';
import 'package:noklyr/data/vfs/mounts/s3_vfs_mount.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Unified virtual filesystem routing `/` workspace files and virtual mounts
/// (`/s3/...`, `/nodes/...`, `/companion/...`) under one policy-guarded API.
class NoklyrVfs {
  NoklyrVfs({
    required this.workspace,
    this.s3Mount,
    this.nodesMount,
    this.companionMount,
    this.maxRemoteGrepFiles = VfsLimits.defaultMaxRemoteGrepFiles,
    this.maxGlobResults = VfsLimits.defaultMaxGlobResults,
    this.remoteScanTimeout = const Duration(seconds: 20),
    VfsAccessLock? accessLock,
  }) : _accessLock = accessLock ?? const VfsAccessLock.unrestricted();

  final WorkspaceStore workspace;
  final S3VfsMount? s3Mount;
  final NodesVfsMount? nodesMount;
  final CompanionVfsMount? companionMount;
  final int maxRemoteGrepFiles;
  final int maxGlobResults;
  final Duration remoteScanTimeout;
  VfsAccessLock _accessLock;

  static const int _maxMountedGrepBytes = 512 * 1024;
  static const int _uploadChunkSize = 64 * 1024;

  VfsAccessLock get accessLock => _accessLock;

  void setAccessLock(VfsAccessLock lock) {
    _accessLock = lock;
  }

  Future<T> runWithAccessLock<T>(
    VfsAccessLock lock,
    Future<T> Function() body,
  ) async {
    final prev = _accessLock;
    _accessLock = lock;
    try {
      return await body();
    } finally {
      _accessLock = prev;
    }
  }

  /// Resolves the granular [ToolPolicy] governing [op] on [rawPath].
  Future<ToolPolicy> resolvePolicy(String rawPath, VfsOperation op) async {
    final parsed = VfsPath.parse(rawPath);
    if (_accessLock.readOnly) {
      if ((op == VfsOperation.write || op == VfsOperation.edit) &&
          !_accessLock.isWriteAllowed(parsed)) {
        return ToolPolicy.deny;
      }
      if (op == VfsOperation.delete && !_accessLock.isDeleteAllowed(parsed)) {
        return ToolPolicy.deny;
      }
    }
    switch (parsed.mountKind) {
      case VfsMountKind.workspace:
        if (op == VfsOperation.list || op == VfsOperation.read) {
          return ToolPolicy.auto;
        }
        // Prompt edits to system identity (`SOUL.md`) or installed skills
        // always require user confirmation under policy mode.
        if (_isProtectedWorkspaceFile(parsed, op)) {
          return ToolPolicy.confirm;
        }
        return ToolPolicy.auto;
      case VfsMountKind.s3:
        if (s3Mount == null) {
          return op == VfsOperation.list || op == VfsOperation.read
              ? ToolPolicy.auto
              : ToolPolicy.confirm;
        }
        return s3Mount!.resolvePolicy(parsed, op);
      case VfsMountKind.node:
        if (nodesMount == null) {
          return op == VfsOperation.list || op == VfsOperation.read
              ? ToolPolicy.auto
              : ToolPolicy.confirm;
        }
        return nodesMount!.resolvePolicy(parsed, op);
      case VfsMountKind.companion:
        if (companionMount == null) {
          return op == VfsOperation.list || op == VfsOperation.read
              ? ToolPolicy.auto
              : ToolPolicy.confirm;
        }
        return companionMount!.resolvePolicy(parsed, op);
    }
  }

  Future<List<VfsEntry>> list(
    String rawPath, {
    int depth = 1,
    bool includeHidden = false,
  }) async {
    final detailed = await listDetailed(
      rawPath,
      depth: depth,
      includeHidden: includeHidden,
    );
    return detailed.entries;
  }

  Future<VfsListResult> listDetailed(
    String rawPath, {
    int depth = 1,
    bool includeHidden = false,
  }) async {
    final parsed = VfsPath.parse(rawPath);
    switch (parsed.mountKind) {
      case VfsMountKind.workspace:
        final entries = await workspace.list(
          parsed,
          depth: depth,
          includeHidden: includeHidden,
        );
        if (!parsed.isRoot) {
          return VfsListResult(
            entries: entries,
            scannedEntries: entries.length,
          );
        }

        final existingPaths = {for (final e in entries) e.path};
        final combined = <VfsEntry>[...entries];
        void addMountDir(String path, String name, VfsMountKind kind) {
          if (existingPaths.contains(path)) return;
          combined.add(
            VfsEntry(
              path: path,
              name: name,
              isDir: true,
              mountKind: kind,
            ),
          );
        }

        if (s3Mount != null) addMountDir('/s3', 's3', VfsMountKind.s3);
        if (nodesMount != null) addMountDir('/nodes', 'nodes', VfsMountKind.node);
        if (companionMount != null) {
          addMountDir('/companion', 'companion', VfsMountKind.companion);
        }
        combined.sort((a, b) {
          if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
        return VfsListResult(
          entries: combined,
          scannedEntries: combined.length,
        );
      case VfsMountKind.s3:
        return _requireMount(s3Mount, 'S3', parsed.normalized)
            .listDetailed(parsed, depth: depth);
      case VfsMountKind.node:
        return _requireMount(nodesMount, 'Nodes', parsed.normalized)
            .listDetailed(parsed, depth: depth);
      case VfsMountKind.companion:
        return _requireMount(companionMount, 'Companion', parsed.normalized)
            .listDetailed(parsed, depth: depth);
    }
  }

  Future<List<VfsEntry>> glob(
    String pattern, {
    String? basePath,
  }) async {
    final detailed = await globDetailed(pattern, basePath: basePath);
    return detailed.entries;
  }

  Future<VfsGlobResult> globDetailed(
    String pattern, {
    String? basePath,
  }) async {
    final parsedBase = VfsPath.parse(basePath ?? '/');
    if (parsedBase.mountKind == VfsMountKind.workspace) {
      final matches = await workspace.glob(pattern, basePath: parsedBase);
      final truncated = matches.length > maxGlobResults;
      final capped = truncated ? matches.sublist(0, maxGlobResults) : matches;
      return VfsGlobResult(
        entries: capped,
        truncated: truncated,
        omittedEntries: matches.length - capped.length,
        note: truncated
            ? '${matches.length - capped.length} glob result(s) omitted (cap $maxGlobResults).'
            : null,
      );
    }
    final listed = await listDetailed(parsedBase.normalized, depth: 3);
    final allMatches = [
      for (final entry in listed.entries)
        if (!entry.isDir && VfsPath.matchGlob(pattern, entry.path)) entry,
    ];
    final capped = allMatches.length > maxGlobResults
        ? allMatches.sublist(0, maxGlobResults)
        : allMatches;
    final omitted = allMatches.length - capped.length;
    final truncated = listed.truncated || omitted > 0;
    return VfsGlobResult(
      entries: capped,
      truncated: truncated,
      omittedEntries: omitted,
      note: truncated ? (listed.note ?? '$omitted glob result(s) omitted (cap $maxGlobResults).') : null,
    );
  }

  Future<VfsReadResult> read(
    String rawPath, {
    int? startLine,
    int? endLine,
    int maxChars = 32000,
  }) async {
    final parsed = VfsPath.parse(rawPath);
    return switch (parsed.mountKind) {
      VfsMountKind.workspace => workspace.read(
          parsed,
          startLine: startLine,
          endLine: endLine,
          maxChars: maxChars,
        ),
      VfsMountKind.s3 => _requireMount(s3Mount, 'S3', parsed.normalized).read(
          parsed,
          startLine: startLine,
          endLine: endLine,
          maxChars: maxChars,
        ),
      VfsMountKind.node => _requireMount(
          nodesMount,
          'Nodes',
          parsed.normalized,
        ).read(
          parsed,
          startLine: startLine,
          endLine: endLine,
          maxChars: maxChars,
        ),
      VfsMountKind.companion => _requireMount(
          companionMount,
          'Companion',
          parsed.normalized,
        ).read(
          parsed,
          startLine: startLine,
          endLine: endLine,
          maxChars: maxChars,
        ),
    };
  }

  Future<VfsEntry> write(String rawPath, String content) async {
    final parsed = VfsPath.parse(rawPath);
    _enforceWriteAccess(parsed);
    return switch (parsed.mountKind) {
      VfsMountKind.workspace => workspace.write(parsed, content),
      VfsMountKind.s3 =>
        _requireMount(s3Mount, 'S3', parsed.normalized).write(parsed, content),
      VfsMountKind.node => _requireMount(
          nodesMount,
          'Nodes',
          parsed.normalized,
        ).write(parsed, content),
      VfsMountKind.companion => _requireMount(
          companionMount,
          'Companion',
          parsed.normalized,
        ).write(parsed, content),
    };
  }

  /// Téléverse [bytes] sans passer par UTF-8 / base64 (SFTP réel).
  ///
  /// Applique le verrou Plan Mode ([VfsAccessLock]) et la politique du montage
  /// exactement comme [write] ; une politique `deny` lève `policyBlocked`.
  Future<VfsEntry> writeBytes(String rawPath, List<int> bytes) async {
    final parsed = VfsPath.parse(rawPath);
    _enforceWriteAccess(parsed);
    final policy = await resolvePolicy(rawPath, VfsOperation.write);
    if (policy == ToolPolicy.deny) {
      throw VfsException(
        VfsErrorCode.policyBlocked,
        'Écriture refusée par la politique de ce montage.',
        path: parsed.normalized,
      );
    }
    return switch (parsed.mountKind) {
      VfsMountKind.node => _requireMount(
          nodesMount,
          'Nodes',
          parsed.normalized,
        ).writeBytes(parsed, bytes),
      VfsMountKind.s3 => _requireMount(
          s3Mount,
          'S3',
          parsed.normalized,
        ).writeBytes(parsed, bytes),
      VfsMountKind.workspace => workspace.writeBytes(parsed, bytes),
      VfsMountKind.companion => throw _binaryUnsupported(parsed),
    };
  }

  /// Téléverse le fichier local [localPath] vers [vfsPath] par blocs de 64 Ko.
  ///
  /// Retourne le nombre d'octets transférés.
  Future<int> uploadFile(String localPath, String vfsPath) async {
    final file = File(localPath);
    if (!await file.exists()) {
      throw VfsException(
        VfsErrorCode.notFound,
        'Fichier local introuvable : $localPath',
        path: vfsPath,
      );
    }
    final builder = BytesBuilder(copy: false);
    RandomAccessFile? handle;
    try {
      handle = await file.open();
      while (true) {
        final chunk = await handle.read(_uploadChunkSize);
        if (chunk.isEmpty) break;
        builder.add(chunk);
      }
    } on FileSystemException catch (e) {
      throw VfsException(
        VfsErrorCode.unavailable,
        'Lecture locale impossible ($localPath) : ${e.message}',
        path: vfsPath,
      );
    } finally {
      await handle?.close();
    }
    final bytes = builder.takeBytes();
    await writeBytes(vfsPath, bytes);
    return bytes.length;
  }

  static VfsException _binaryUnsupported(VfsPath path) => VfsException(
        VfsErrorCode.unsupported,
        'Ce montage n’accepte pas les fichiers binaires.',
        path: path.normalized,
      );

  Future<VfsEditResult> edit(
    String rawPath, {
    required String oldText,
    required String newText,
    bool replaceAll = false,
  }) async {
    final parsed = VfsPath.parse(rawPath);
    _enforceWriteAccess(parsed);
    return switch (parsed.mountKind) {
      VfsMountKind.workspace => workspace.edit(
          parsed,
          oldText: oldText,
          newText: newText,
          replaceAll: replaceAll,
        ),
      VfsMountKind.s3 => _requireMount(s3Mount, 'S3', parsed.normalized).edit(
          parsed,
          oldText: oldText,
          newText: newText,
          replaceAll: replaceAll,
        ),
      VfsMountKind.node => _requireMount(
          nodesMount,
          'Nodes',
          parsed.normalized,
        ).edit(
          parsed,
          oldText: oldText,
          newText: newText,
          replaceAll: replaceAll,
        ),
      VfsMountKind.companion => _requireMount(
          companionMount,
          'Companion',
          parsed.normalized,
        ).edit(
          parsed,
          oldText: oldText,
          newText: newText,
          replaceAll: replaceAll,
        ),
    };
  }

  Future<List<VfsSearchMatch>> grep(
    String pattern, {
    String? basePath,
    String? globPattern,
    int maxMatches = 100,
  }) async {
    final detailed = await grepDetailed(
      pattern,
      basePath: basePath,
      globPattern: globPattern,
      maxMatches: maxMatches,
    );
    return detailed.matches;
  }

  Future<VfsGrepResult> grepDetailed(
    String pattern, {
    String? basePath,
    String? globPattern,
    int maxMatches = 100,
    int maxOutputChars = VfsLimits.defaultMaxGrepOutputChars,
  }) async {
    final parsedBase = VfsPath.parse(basePath ?? '/');
    if (parsedBase.mountKind == VfsMountKind.workspace) {
      return workspace.grepDetailed(
        pattern,
        basePath: parsedBase,
        globPattern: globPattern,
        maxMatches: maxMatches,
        maxOutputChars: maxOutputChars,
      );
    }

    final regex = WorkspaceStore.compileSearchRegex(pattern);
    final listed = await listDetailed(parsedBase.normalized, depth: 3);
    final matches = <VfsSearchMatch>[];
    final watch = Stopwatch()..start();
    var filesScanned = 0;
    var skippedLargeFiles = 0;
    var omittedMatches = 0;
    var omittedBytes = 0;
    var totalChars = 0;
    var truncated = listed.truncated;
    var scanCapped = listed.truncated;
    String? note = listed.note;

    for (final entry in listed.entries) {
      if (entry.isDir) continue;
      if (globPattern != null &&
          globPattern.trim().isNotEmpty &&
          !VfsPath.matchGlob(globPattern, entry.path)) {
        continue;
      }
      if (entry.sizeBytes > _maxMountedGrepBytes) {
        skippedLargeFiles++;
        continue;
      }
      if (filesScanned >= maxRemoteGrepFiles ||
          watch.elapsed >= remoteScanTimeout) {
        truncated = true;
        scanCapped = true;
        note =
            'Remote fs_grep scan stopped after $filesScanned file(s) '
            '(${watch.elapsed.inSeconds}s, cap $maxRemoteGrepFiles files). Narrow base_path or glob.';
        break;
      }
      filesScanned++;

      final VfsReadResult file;
      try {
        file = await read(entry.path, maxChars: _maxMountedGrepBytes);
      } on VfsException catch (e) {
        if (e.code == VfsErrorCode.fileTooLarge) {
          skippedLargeFiles++;
          continue;
        }
        if (e.code == VfsErrorCode.notFound ||
            e.code == VfsErrorCode.permissionDenied) {
          continue;
        }
        rethrow;
      }
      if (file.isBinary) continue;
      final lines = const LineSplitter().convert(file.content);
      for (var i = 0; i < lines.length; i++) {
        if (!regex.hasMatch(lines[i])) continue;
        final clipped = ContextTruncation.truncateSingleLine(
          lines[i],
          maxChars: VfsLimits.defaultMaxGrepLineChars,
        );
        final estChars = entry.path.length + clipped.length + 32;
        if (matches.length >= maxMatches ||
            (matches.isNotEmpty && totalChars + estChars > maxOutputChars)) {
          truncated = true;
          omittedMatches++;
          omittedBytes += utf8.encode(lines[i]).length;
          continue;
        }
        matches.add(
          VfsSearchMatch(
            path: entry.path,
            lineNumber: i + 1,
            line: clipped,
          ),
        );
        totalChars += estChars;
      }
    }

    return VfsGrepResult(
      matches: matches,
      truncated: truncated,
      omittedMatches: omittedMatches,
      omittedBytes: omittedBytes,
      filesScanned: filesScanned,
      skippedLargeFiles: skippedLargeFiles,
      scanCapped: scanCapped,
      note: note ??
          (truncated
              ? '$omittedMatches match(es) ($omittedBytes bytes) omitted; narrow base_path or glob.'
              : null),
    );
  }

  Future<bool> delete(String rawPath) async {
    final parsed = VfsPath.parse(rawPath);
    _enforceWriteAccess(parsed, isDelete: true);
    return switch (parsed.mountKind) {
      VfsMountKind.workspace => workspace.delete(parsed),
      VfsMountKind.s3 =>
        _requireMount(s3Mount, 'S3', parsed.normalized).delete(parsed),
      VfsMountKind.node =>
        _requireMount(nodesMount, 'Nodes', parsed.normalized).delete(parsed),
      VfsMountKind.companion => _requireMount(
          companionMount,
          'Companion',
          parsed.normalized,
        ).delete(parsed),
    };
  }

  void _enforceWriteAccess(VfsPath path, {bool isDelete = false}) {
    if (!_accessLock.readOnly) return;
    final allowed = isDelete
        ? _accessLock.isDeleteAllowed(path)
        : _accessLock.isWriteAllowed(path);
    if (!allowed) {
      final allowList = _accessLock.allowedWritePaths.isEmpty
          ? 'none (strict read-only)'
          : _accessLock.allowedWritePaths.join(', ');
      throw VfsException(
        VfsErrorCode.policyBlocked,
        'VFS is locked read-only (allowed write targets: $allowList).',
        path: path.normalized,
      );
    }
  }

  static bool _isProtectedWorkspaceFile(VfsPath path, VfsOperation op) {
    final segs = path.segments;
    if (segs.isEmpty) return op == VfsOperation.delete;
    if (segs.length == 1 && segs.first == 'SOUL.md') return true;
    if (segs.first == 'skills') return true;
    if (segs.length == 3 &&
        segs.first == 'projects' &&
        segs.last == 'SOUL.md') {
      return true;
    }
    if (op == VfsOperation.delete &&
        segs.length == 1 &&
        (segs.first == 'MEMORY.md' ||
            WorkspaceStore.standardDirectories.contains(segs.first))) {
      return true;
    }
    return false;
  }

  T _requireMount<T>(T? mount, String name, String path) {
    if (mount == null) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        '$name virtual mount is not configured or connected.',
        path: path,
      );
    }
    return mount;
  }
}
