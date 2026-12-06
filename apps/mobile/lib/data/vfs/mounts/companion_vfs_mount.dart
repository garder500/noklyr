import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:noklyr/data/services/companion_service.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Descriptor binding a paired desktop companion host to a [CompanionService].
class MountedCompanion {
  const MountedCompanion({
    required this.id,
    required this.label,
    required this.service,
  });

  final String id;
  final String label;
  final CompanionService service;
}

/// Virtual `/companion` mount exposing paired desktop workspaces over HTTP v1.
class CompanionVfsMount {
  CompanionVfsMount({
    Future<List<MountedCompanion>> Function()? companionsProvider,
    this.maxReadBytes = VfsLimits.defaultMaxReadBytes,
    this.maxListEntries = VfsLimits.defaultMaxRemoteListEntries,
    this.timeout = VfsLimits.defaultRemoteTimeout,
  }) : _companionsProvider = companionsProvider ?? _emptyCompanions;

  final Future<List<MountedCompanion>> Function() _companionsProvider;
  final int maxReadBytes;
  final int maxListEntries;
  final Duration timeout;

  static Future<List<MountedCompanion>> _emptyCompanions() async => const [];

  ToolPolicy resolvePolicy(VfsPath path, VfsOperation op) {
    return switch (op) {
      VfsOperation.list || VfsOperation.read => ToolPolicy.auto,
      VfsOperation.write ||
      VfsOperation.edit ||
      VfsOperation.delete => ToolPolicy.confirm,
    };
  }

  Future<List<VfsEntry>> list(VfsPath path, {int depth = 1}) async {
    final detailed = await listDetailed(path, depth: depth);
    return detailed.entries;
  }

  Future<VfsListResult> listDetailed(VfsPath path, {int depth = 1}) async {
    final segs = path.mountSegments;
    final companions = await _companionsProvider();

    if (segs.isEmpty) {
      return VfsListResult(
        entries: [
          for (final pc in companions)
            VfsEntry(
              path: '/companion/${_pcSegment(pc)}',
              name: _pcSegment(pc),
              isDir: true,
              mountKind: VfsMountKind.companion,
            ),
        ],
        scannedEntries: companions.length,
      );
    }

    final pc = _requireCompanion(companions, segs.first, path.normalized);
    final pcSeg = _pcSegment(pc);
    final projects = await _wrapCompanion(
      path.normalized,
      () => pc.service.listProjects(),
    );

    if (segs.length == 1) {
      return VfsListResult(
        entries: [
          for (final proj in projects)
            VfsEntry(
              path: '/companion/$pcSeg/${_projectSegment(proj)}',
              name: _projectSegment(proj),
              isDir: true,
              mountKind: VfsMountKind.companion,
              readOnly: !proj.write,
            ),
        ],
        scannedEntries: projects.length,
      );
    }

    final project = _requireProject(projects, segs[1], path.normalized);
    final projSeg = _projectSegment(project);
    final relPath = segs.length > 2 ? segs.sublist(2).join('/') : '.';
    final tree = await _wrapCompanion(
      path.normalized,
      () => pc.service.listTree(
        project.id,
        path: relPath,
        depth: depth.clamp(1, 3),
      ),
    );

    final prefix = relPath == '.' ? '' : '$relPath/';
    final truncated = tree.entries.length > maxListEntries;
    final capped = truncated
        ? tree.entries.take(maxListEntries)
        : tree.entries;
    final out = [
      for (final entry in capped)
        VfsEntry(
          path: '/companion/$pcSeg/$projSeg/$prefix${entry.name}',
          name: entry.name,
          isDir: entry.isDir,
          sizeBytes: entry.size ?? 0,
          modifiedAt: entry.modified,
          mountKind: VfsMountKind.companion,
          readOnly: !project.write,
        ),
    ];
    return VfsListResult(
      entries: out,
      truncated: truncated,
      scannedEntries: out.length,
      note: truncated
          ? 'Companion listing capped at $maxListEntries entries.'
          : null,
    );
  }

  Future<VfsReadResult> read(
    VfsPath path, {
    int? startLine,
    int? endLine,
    int maxChars = 32000,
  }) async {
    final target = await _requireProjectFile(path);
    if (!target.project.read) {
      throw VfsException(
        VfsErrorCode.permissionDenied,
        'Companion project "${target.project.name}" does not grant read access.',
        path: path.normalized,
      );
    }
    final file = await _wrapCompanion(
      path.normalized,
      () => target.pc.service.readFile(
        target.project.id,
        target.relPath,
        maxBytes: maxReadBytes,
      ),
    );
    final bytes = file.isBase64
        ? base64Decode(file.content)
        : utf8.encode(file.content);
    if (file.truncated || bytes.length > maxReadBytes) {
      throw VfsException(
        VfsErrorCode.fileTooLarge,
        'Companion file exceeds max readable size ($maxReadBytes bytes).',
        path: path.normalized,
      );
    }
    return WorkspaceStore.decodeReadResult(
      path: path.normalized,
      bytes: bytes,
      startLine: startLine,
      endLine: endLine,
      maxChars: maxChars,
    );
  }

  Future<VfsEntry> write(VfsPath path, String content) async {
    final target = await _requireProjectFile(path);
    if (!target.project.write) {
      throw VfsException(
        VfsErrorCode.readOnly,
        'Companion project "${target.project.name}" is read-only.',
        path: path.normalized,
      );
    }
    final result = await _wrapCompanion(
      path.normalized,
      () => target.pc.service.writeFile(
        target.project.id,
        target.relPath,
        content,
      ),
    );
    return VfsEntry(
      path: path.normalized,
      name: path.segments.last,
      isDir: false,
      sizeBytes: result.size,
      modifiedAt: DateTime.now().toUtc(),
      mountKind: VfsMountKind.companion,
    );
  }

  Future<VfsEditResult> edit(
    VfsPath path, {
    required String oldText,
    required String newText,
    bool replaceAll = false,
  }) async {
    final target = await _requireProjectFile(path);
    if (!target.project.write) {
      throw VfsException(
        VfsErrorCode.readOnly,
        'Companion project "${target.project.name}" is read-only.',
        path: path.normalized,
      );
    }
    final file = await _wrapCompanion(
      path.normalized,
      () => target.pc.service.readFile(
        target.project.id,
        target.relPath,
        maxBytes: maxReadBytes,
      ),
    );
    if (file.isBase64) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Cannot text-edit a binary companion file.',
        path: path.normalized,
      );
    }
    if (file.truncated || utf8.encode(file.content).length > maxReadBytes) {
      throw VfsException(
        VfsErrorCode.fileTooLarge,
        'Companion file exceeds max editable size ($maxReadBytes bytes).',
        path: path.normalized,
      );
    }

    final edited = WorkspaceStore.applyTextEdit(
      path: path.normalized,
      original: file.content,
      oldText: oldText,
      newText: newText,
      replaceAll: replaceAll,
    );
    await _wrapCompanion(
      path.normalized,
      () => target.pc.service.writeFile(
        target.project.id,
        target.relPath,
        edited.updated,
      ),
    );
    return edited.result;
  }

  Future<bool> delete(VfsPath path) async {
    throw VfsException(
      VfsErrorCode.readOnly,
      'Companion protocol v1 does not support file deletion.',
      path: path.normalized,
    );
  }

  Future<({MountedCompanion pc, CompanionProject project, String relPath})>
      _requireProjectFile(VfsPath path) async {
    final segs = path.mountSegments;
    if (segs.length < 3) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Companion file path must be /companion/<pc>/<project>/<path>.',
        path: path.normalized,
      );
    }
    final companions = await _companionsProvider();
    final pc = _requireCompanion(companions, segs.first, path.normalized);
    final projects = await _wrapCompanion(
      path.normalized,
      () => pc.service.listProjects(),
    );
    final project = _requireProject(projects, segs[1], path.normalized);
    final relPath = segs.sublist(2).join('/');
    return (pc: pc, project: project, relPath: relPath);
  }

  MountedCompanion _requireCompanion(
    List<MountedCompanion> items,
    String ref,
    String fullPath,
  ) {
    if (items.isEmpty) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'No desktop companion is currently paired or connected.',
        path: fullPath,
      );
    }
    final q = ref.trim().toLowerCase();
    for (final pc in items) {
      if (pc.id.toLowerCase() == q ||
          pc.label.trim().toLowerCase() == q ||
          _pcSegment(pc).toLowerCase() == q ||
          _slug(pc.label) == q) {
        return pc;
      }
    }
    throw VfsException(
      VfsErrorCode.notFound,
      'Companion "$ref" not found or not paired.',
      path: fullPath,
    );
  }

  CompanionProject _requireProject(
    List<CompanionProject> items,
    String ref,
    String fullPath,
  ) {
    final q = ref.trim().toLowerCase();
    for (final proj in items) {
      if (proj.id.toLowerCase() == q ||
          proj.name.trim().toLowerCase() == q ||
          _projectSegment(proj).toLowerCase() == q ||
          _slug(proj.name) == q) {
        return proj;
      }
    }
    throw VfsException(
      VfsErrorCode.notFound,
      'Companion project "$ref" not found.',
      path: fullPath,
    );
  }

  static String _pcSegment(MountedCompanion pc) {
    final s = pc.label.trim().replaceAll('/', '-');
    return s.isEmpty ? pc.id : s;
  }

  static String _projectSegment(CompanionProject p) {
    final s = p.name.trim().replaceAll('/', '-');
    return s.isEmpty ? p.id : s;
  }

  static String _slug(String raw) => raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  Future<T> _wrapCompanion<T>(String path, Future<T> Function() fn) async {
    try {
      return await fn().timeout(timeout);
    } on CompanionException catch (e) {
      if (e.code == 'too_large' || e.statusCode == 413) {
        throw VfsException(VfsErrorCode.fileTooLarge, e.message, path: path);
      }
      final code = switch (e.code) {
        'not_found' => VfsErrorCode.notFound,
        'unauthorized' || 'forbidden' => VfsErrorCode.permissionDenied,
        'network' || 'timeout' => VfsErrorCode.mountDisconnected,
        _ => VfsErrorCode.unavailable,
      };
      throw VfsException(code, e.message, path: path);
    } on TimeoutException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'Companion mount timed out after ${timeout.inSeconds}s: $e',
        path: path,
      );
    } on SocketException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'Companion mount unreachable: ${e.message}',
        path: path,
      );
    }
  }
}
