import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/sftp_browser_service.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/ssh/ssh_connection_pool.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Cible résolue d'un chemin `/nodes/<node>/<remote-path>`.
typedef _NodeTarget = ({SshResolvedContext ctx, String remotePath});

/// Une entrée de répertoire distante, indépendante du transport (SFTP/exec).
typedef _RemoteEntry = ({
  String name,
  bool isDir,
  int sizeBytes,
  DateTime? modifiedAt,
});

/// Liste un répertoire distant (SFTP en priorité, `ls` en repli).
typedef _DirLister =
    Future<List<_RemoteEntry>> Function(String remoteDir, String vfsDirPath);

/// Signal interne : le sous-système SFTP est inutilisable pour cette session.
class _SftpUnavailable implements Exception {
  const _SftpUnavailable();
}

class _NodeListBudget {
  _NodeListBudget({required this.maxEntries, required this.maxCalls});
  final int maxEntries;
  final int maxCalls;
  int entries = 0;
  int calls = 0;
  bool truncated = false;
}

/// Virtual `/nodes` mount exposing remote SSH node filesystems.
///
/// Le transport privilégié est SFTP (une connexion mise en pool, un seul
/// aller-retour par répertoire, lecture/écriture binaires). Le shell one-shot
/// (`ls -1pA`, `head -c`, `base64`) ne sert plus que de repli quand le serveur
/// refuse le sous-système SFTP.
class NodesVfsMount {
  NodesVfsMount({
    required this.nodesRepository,
    SshService? sshService,
    SshConnectionPool? connectionPool,
    this.sftpBackend,
    this.maxReadBytes = 524288,
    this.maxListEntries = VfsLimits.defaultMaxRemoteListEntries,
    this.maxSshListCalls = 15,
    this.timeout = VfsLimits.defaultRemoteTimeout,
  })  : _ssh = sshService ?? const SshService(),
        // Sans service injecté (production) : pool partagé. Un [sshService]
        // injecté sans pool garde le transport one-shot des tests/outils.
        _pool = connectionPool ??
            (sshService == null ? SshService.sharedPool : null);

  final NodesRepository nodesRepository;
  final int maxReadBytes;
  final int maxListEntries;
  final int maxSshListCalls;
  final Duration timeout;

  /// Doublure SFTP injectée (tests) : court-circuite le pool.
  final SftpBackend? sftpBackend;

  final SshService _ssh;
  final SshConnectionPool? _pool;
  final Set<String> _sftpDown = <String>{};

  Future<ToolPolicy> resolvePolicy(VfsPath path, VfsOperation op) async {
    final segs = path.mountSegments;
    if (segs.isEmpty) {
      return op == VfsOperation.list ? ToolPolicy.auto : ToolPolicy.confirm;
    }
    final nodes = await nodesRepository.listNodes();
    final node = _findNode(nodes, segs.first);
    if (node == null) {
      return op == VfsOperation.list || op == VfsOperation.read
          ? ToolPolicy.auto
          : ToolPolicy.confirm;
    }
    return switch (op) {
      VfsOperation.list || VfsOperation.read => node.mcpReadonlyPolicy,
      VfsOperation.write ||
      VfsOperation.edit ||
      VfsOperation.delete => node.mcpExecPolicy,
    };
  }

  Future<List<VfsEntry>> list(VfsPath path, {int depth = 1}) async {
    final detailed = await listDetailed(path, depth: depth);
    return detailed.entries;
  }

  Future<VfsListResult> listDetailed(VfsPath path, {int depth = 1}) async {
    final segs = path.mountSegments;
    final nodes = await nodesRepository.listNodes();
    if (segs.isEmpty) {
      return VfsListResult(
        entries: [
          for (final node in nodes)
            VfsEntry(
              path: '/nodes/${_nodeSegment(node)}',
              name: _nodeSegment(node),
              isDir: true,
              mountKind: VfsMountKind.node,
            ),
        ],
        scannedEntries: nodes.length,
      );
    }

    final node = _requireNode(nodes, segs.first, path.normalized);
    final nodeSeg = _nodeSegment(node);
    final remotePath = segs.length <= 1 ? '/' : '/${segs.sublist(1).join('/')}';
    final ctx = await _resolveContext(node, path.normalized);
    final target = (ctx: ctx, remotePath: remotePath);
    final remoteDepth = depth.clamp(1, 3);
    try {
      return await _runListing(
        maxDepth: remoteDepth,
        nodeSeg: nodeSeg,
        remotePath: remotePath,
        lister: (dir, vfsDir) => _sftpListDir(target, dir, vfsDir),
      );
    } on _SftpUnavailable {
      return _runListing(
        maxDepth: remoteDepth,
        nodeSeg: nodeSeg,
        remotePath: remotePath,
        lister: (dir, vfsDir) => _execListDir(ctx, dir, vfsDir),
      );
    }
  }

  Future<VfsReadResult> read(
    VfsPath path, {
    int? startLine,
    int? endLine,
    int maxChars = 32000,
  }) async {
    final target = await _requireNodeTarget(path);
    final bytes = await _readLimited(target, path.normalized, 'readable');
    return WorkspaceStore.decodeReadResult(
      path: path.normalized,
      bytes: bytes,
      startLine: startLine,
      endLine: endLine,
      maxChars: maxChars,
    );
  }

  Future<VfsEntry> write(VfsPath path, String content) =>
      writeBytes(path, utf8.encode(content));

  /// Téléverse [bytes] tel quel (SFTP, ou base64 en repli exécuté à distance).
  Future<VfsEntry> writeBytes(VfsPath path, List<int> bytes) async {
    final target = await _requireNodeTarget(path);
    try {
      await _sftpCall(
        target,
        path.normalized,
        (backend) async {
          await _ensureRemoteDir(backend, _parentOf(target.remotePath));
          await backend.writeFile(target.remotePath, bytes);
        },
        timed: false,
      );
    } on _SftpUnavailable {
      final parent = _parentOf(target.remotePath);
      final b64 = base64Encode(bytes);
      final cmd =
          'mkdir -p -- ${_posixQuote(parent)} && '
          "printf '%s' ${_posixQuote(b64)} | base64 -d > "
          '${_posixQuote(target.remotePath)}';
      await _exec(target.ctx, cmd, path.normalized);
    }
    return VfsEntry(
      path: path.normalized,
      name: path.segments.last,
      isDir: false,
      sizeBytes: bytes.length,
      modifiedAt: DateTime.now().toUtc(),
      mountKind: VfsMountKind.node,
    );
  }

  Future<VfsEditResult> edit(
    VfsPath path, {
    required String oldText,
    required String newText,
    bool replaceAll = false,
  }) async {
    final target = await _requireNodeTarget(path);
    final bytes = await _readLimited(target, path.normalized, 'editable');
    final edited = WorkspaceStore.applyTextEdit(
      path: path.normalized,
      original: utf8.decode(bytes, allowMalformed: true),
      oldText: oldText,
      newText: newText,
      replaceAll: replaceAll,
    );
    await write(path, edited.updated);
    return edited.result;
  }

  Future<bool> delete(VfsPath path) async {
    final target = await _requireNodeTarget(path);
    if (target.remotePath == '/') {
      throw VfsException(
        VfsErrorCode.permissionDenied,
        'Cannot delete remote root filesystem.',
        path: path.normalized,
      );
    }
    try {
      await _sftpCall(target, path.normalized, (backend) async {
        final entry = await backend.stat(target.remotePath);
        if (entry.isDirectory) {
          await backend.removeDirectory(target.remotePath);
        } else {
          await backend.removeFile(target.remotePath);
        }
      });
    } on VfsException catch (e) {
      // `rm -f` était idempotent : conserver ce contrat.
      if (e.code == VfsErrorCode.notFound) return true;
      rethrow;
    } on _SftpUnavailable {
      await _exec(
        target.ctx,
        'rm -f -- ${_posixQuote(target.remotePath)}',
        path.normalized,
      );
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Lecture / écriture
  // ---------------------------------------------------------------------------

  Future<List<int>> _readLimited(
    _NodeTarget target,
    String vfsPath,
    String kind,
  ) async {
    List<int> bytes;
    try {
      bytes = await _sftpCall(target, vfsPath, (backend) async {
        if (backend is SftpLimitedReader) {
          return backend.readFileUpTo(
            target.remotePath,
            maxReadBytes,
            chunkSize: sftpTransferChunkSize,
          );
        }
        final entry = await backend.stat(target.remotePath);
        if (entry.isDirectory) {
          throw VfsException(
            VfsErrorCode.notFound,
            'Remote path is a directory.',
            path: vfsPath,
          );
        }
        final all = await backend.readFile(target.remotePath);
        return all.length > maxReadBytes
            ? all.sublist(0, maxReadBytes + 1)
            : all;
      });
    } on _SftpUnavailable {
      final res = await _exec(
        target.ctx,
        'head -c ${maxReadBytes + 1} -- ${_posixQuote(target.remotePath)}',
        vfsPath,
      );
      bytes = utf8.encode(res.stdout);
    }
    if (bytes.length > maxReadBytes) {
      throw VfsException(
        VfsErrorCode.fileTooLarge,
        'Remote file exceeds max $kind size ($maxReadBytes bytes).',
        path: vfsPath,
      );
    }
    return bytes;
  }

  Future<void> _ensureRemoteDir(SftpBackend backend, String dir) async {
    if (dir.isEmpty || dir == '/') return;
    try {
      final entry = await backend.stat(dir);
      if (entry.isDirectory) return;
    } on SftpStatusError catch (e) {
      if (e.code != SftpStatusCode.noSuchFile) rethrow;
    } on SftpBrowserException catch (e) {
      if (e.kind != SftpErrorKind.notFound) rethrow;
    }
    var current = '';
    for (final segment in dir.split('/').where((s) => s.isNotEmpty)) {
      current = '$current/$segment';
      try {
        await backend.mkdir(current);
      } on SftpStatusError catch (e) {
        // Le dossier existe déjà : `mkdir -p` reste idempotent.
        if (e.code != SftpStatusCode.failure) rethrow;
      } on SftpBrowserException catch (e) {
        if (e.kind != SftpErrorKind.other) rethrow;
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Listing
  // ---------------------------------------------------------------------------

  Future<VfsListResult> _runListing({
    required int maxDepth,
    required String nodeSeg,
    required String remotePath,
    required _DirLister lister,
  }) async {
    final budget = _NodeListBudget(
      maxEntries: maxListEntries,
      maxCalls: maxSshListCalls,
    );
    final entries = await _listRemoteDir(
      lister: lister,
      nodeSeg: nodeSeg,
      remoteDir: remotePath,
      remainingDepth: maxDepth,
      budget: budget,
    );
    return VfsListResult(
      entries: entries,
      truncated: budget.truncated,
      scannedEntries: entries.length,
      note: budget.truncated
          ? 'SSH node listing capped at $maxListEntries entries / '
              '$maxSshListCalls directory calls.'
          : null,
    );
  }

  Future<List<VfsEntry>> _listRemoteDir({
    required _DirLister lister,
    required String nodeSeg,
    required String remoteDir,
    required int remainingDepth,
    required _NodeListBudget budget,
  }) async {
    if (budget.calls >= budget.maxCalls || budget.entries >= budget.maxEntries) {
      budget.truncated = true;
      return const [];
    }
    budget.calls++;
    final baseRemote = remoteDir == '/' ? '' : remoteDir;
    final children = await lister(
      remoteDir,
      '/nodes/$nodeSeg$baseRemote',
    );
    final out = <VfsEntry>[];
    for (final child in children) {
      if (budget.entries >= budget.maxEntries) {
        budget.truncated = true;
        break;
      }
      final name = child.name;
      if (name.isEmpty || name == '.' || name == '..') continue;
      final childVfsPath = '/nodes/$nodeSeg$baseRemote/$name';
      out.add(
        VfsEntry(
          path: childVfsPath,
          name: name,
          isDir: child.isDir,
          sizeBytes: child.isDir ? 0 : child.sizeBytes,
          modifiedAt: child.modifiedAt,
          mountKind: VfsMountKind.node,
        ),
      );
      budget.entries++;
      if (child.isDir &&
          remainingDepth > 1 &&
          budget.entries < budget.maxEntries &&
          budget.calls < budget.maxCalls) {
        out.addAll(
          await _listRemoteDir(
            lister: lister,
            nodeSeg: nodeSeg,
            remoteDir: '$baseRemote/$name',
            remainingDepth: remainingDepth - 1,
            budget: budget,
          ),
        );
      } else if (child.isDir &&
          remainingDepth > 1 &&
          (budget.entries >= budget.maxEntries ||
              budget.calls >= budget.maxCalls)) {
        budget.truncated = true;
      }
    }
    return out;
  }

  Future<List<_RemoteEntry>> _sftpListDir(
    _NodeTarget target,
    String remoteDir,
    String vfsDirPath,
  ) async {
    final entries = await _sftpCall(
      target,
      vfsDirPath,
      (backend) => backend.list(remoteDir),
    );
    return [
      for (final entry in entries)
        if (entry.name != '.' && entry.name != '..')
          (
            name: entry.name,
            isDir: entry.isDirectory,
            sizeBytes: entry.sizeBytes,
            modifiedAt: entry.modifiedAt,
          ),
    ];
  }

  Future<List<_RemoteEntry>> _execListDir(
    SshResolvedContext ctx,
    String remoteDir,
    String vfsDirPath,
  ) async {
    final res = await _exec(
      ctx,
      'ls -1pA -- ${_posixQuote(remoteDir)}',
      vfsDirPath,
    );
    return [
      for (final rawLine in const LineSplitter().convert(res.stdout))
        if (rawLine.isNotEmpty)
          (
            name: rawLine.endsWith('/')
                ? rawLine.substring(0, rawLine.length - 1)
                : rawLine,
            isDir: rawLine.endsWith('/'),
            sizeBytes: 0,
            modifiedAt: null,
          ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Transport SFTP / exec
  // ---------------------------------------------------------------------------

  Future<T> _sftpCall<T>(
    _NodeTarget target,
    String vfsPath,
    Future<T> Function(SftpBackend backend) action, {
    bool timed = true,
  }) async {
    final node = target.ctx.node;
    if (_sftpDown.contains(node.id)) throw const _SftpUnavailable();

    Future<T> run() {
      final injected = sftpBackend;
      if (injected != null) return action(injected);
      final pool = _pool;
      if (pool == null) throw const _SftpUnavailable();
      return pool.withSftp(
        node,
        (client) => action(DartSshSftpBackend(client)),
        key: target.ctx.key,
        trustFingerprint: node.hostKeyFingerprint,
        jumpNode: target.ctx.jumpNode,
        jumpKey: target.ctx.jumpKey,
        jumpTrustFingerprint: target.ctx.jumpNode?.hostKeyFingerprint,
      );
    }

    try {
      final future = run();
      return await (timed ? future.timeout(timeout) : future);
    } on _SftpUnavailable {
      rethrow;
    } on VfsException {
      rethrow;
    } on SftpStatusError catch (e) {
      if (_marksSftpDown(e)) {
        _sftpDown.add(node.id);
        throw const _SftpUnavailable();
      }
      throw _sftpStatusToVfs(e, vfsPath);
    } on SftpBrowserException catch (e) {
      if (e.kind == SftpErrorKind.unsupported) {
        _sftpDown.add(node.id);
        throw const _SftpUnavailable();
      }
      throw VfsException(_sftpKindToCode(e.kind), e.message, path: vfsPath);
    } on TimeoutException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'SSH node timed out after ${timeout.inSeconds}s: $e',
        path: vfsPath,
      );
    } on SocketException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'SSH node unreachable: ${e.message}',
        path: vfsPath,
      );
    } catch (e) {
      throw VfsException(
        _transportErrorCode(e),
        '$e',
        path: vfsPath,
      );
    }
  }

  /// Serveur sans sous-système SFTP : bascule définitive sur le shell.
  static bool _marksSftpDown(SftpStatusError error) =>
      error.code == SftpStatusCode.opUnsupported ||
      error.code == SftpStatusCode.failure;

  static VfsException _sftpStatusToVfs(
    SftpStatusError error,
    String vfsPath,
  ) {
    final code = switch (error.code) {
      SftpStatusCode.permissionDenied => VfsErrorCode.permissionDenied,
      SftpStatusCode.noSuchFile => VfsErrorCode.notFound,
      SftpStatusCode.noConnection ||
      SftpStatusCode.connectionLost => VfsErrorCode.mountDisconnected,
      _ => VfsErrorCode.unavailable,
    };
    return VfsException(code, 'SFTP: ${error.message}', path: vfsPath);
  }

  static VfsErrorCode _sftpKindToCode(SftpErrorKind kind) => switch (kind) {
        SftpErrorKind.permissionDenied => VfsErrorCode.permissionDenied,
        SftpErrorKind.notFound => VfsErrorCode.notFound,
        SftpErrorKind.connectionLost => VfsErrorCode.mountDisconnected,
        _ => VfsErrorCode.unavailable,
      };

  static VfsErrorCode _transportErrorCode(Object error) {
    final lower = error.toString().toLowerCase();
    return (lower.contains('socket') ||
            lower.contains('connection') ||
            lower.contains('timed out') ||
            lower.contains('timeout') ||
            lower.contains('refused') ||
            lower.contains('unreachable'))
        ? VfsErrorCode.mountDisconnected
        : VfsErrorCode.unavailable;
  }

  Future<_NodeTarget> _requireNodeTarget(VfsPath path) async {
    final segs = path.mountSegments;
    if (segs.length < 2) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Node file path must be /nodes/<node>/<remote-path>.',
        path: path.normalized,
      );
    }
    final nodes = await nodesRepository.listNodes();
    final node = _requireNode(nodes, segs.first, path.normalized);
    final ctx = await _resolveContext(node, path.normalized);
    return (ctx: ctx, remotePath: '/${segs.sublist(1).join('/')}');
  }

  Future<SshResolvedContext> _resolveContext(SshNode node, String vfsPath) async {
    try {
      return await nodesRepository
          .resolveConnectionContext(node)
          .timeout(timeout);
    } on TimeoutException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'Timed out resolving SSH credentials/bastion for ${node.label}: $e',
        path: vfsPath,
      );
    }
  }

  Future<SnippetExecutionResult> _exec(
    SshResolvedContext ctx,
    String command,
    String vfsPath,
  ) async {
    try {
      final pool = _pool;
      final run = pool == null
          ? _ssh.execOneShot(
              ctx.node,
              command,
              key: ctx.key,
              trustFingerprint: ctx.node.hostKeyFingerprint,
              jumpNode: ctx.jumpNode,
              jumpKey: ctx.jumpKey,
              jumpTrustFingerprint: ctx.jumpNode?.hostKeyFingerprint,
            )
          : pool.exec(
              ctx.node,
              command,
              key: ctx.key,
              trustFingerprint: ctx.node.hostKeyFingerprint,
              jumpNode: ctx.jumpNode,
              jumpKey: ctx.jumpKey,
              jumpTrustFingerprint: ctx.jumpNode?.hostKeyFingerprint,
            );
      final res = await run.timeout(timeout);
      if (res.exitCode != 0) {
        final msg = res.stderr.trim().isNotEmpty
            ? res.stderr.trim()
            : 'Remote command exited with code ${res.exitCode}.';
        final lower = msg.toLowerCase();
        if (lower.contains('no such file') || lower.contains('not found')) {
          throw VfsException(VfsErrorCode.notFound, msg, path: vfsPath);
        }
        if (lower.contains('permission denied') ||
            lower.contains('operation not permitted')) {
          throw VfsException(VfsErrorCode.permissionDenied, msg, path: vfsPath);
        }
        throw VfsException(VfsErrorCode.unavailable, msg, path: vfsPath);
      }
      return res;
    } on VfsException {
      rethrow;
    } on TimeoutException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'SSH node timed out after ${timeout.inSeconds}s: $e',
        path: vfsPath,
      );
    } on SocketException catch (e) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        'SSH node unreachable: ${e.message}',
        path: vfsPath,
      );
    } catch (e) {
      throw VfsException(_transportErrorCode(e), '$e', path: vfsPath);
    }
  }

  SshNode _requireNode(List<SshNode> nodes, String ref, String fullPath) {
    final match = _findNode(nodes, ref);
    if (match == null) {
      throw VfsException(
        VfsErrorCode.notFound,
        'SSH node "$ref" not found.',
        path: fullPath,
      );
    }
    return match;
  }

  static SshNode? _findNode(List<SshNode> nodes, String ref) {
    final q = ref.trim().toLowerCase();
    for (final n in nodes) {
      if (n.id.toLowerCase() == q ||
          n.label.trim().toLowerCase() == q ||
          n.host.trim().toLowerCase() == q ||
          _nodeSegment(n).toLowerCase() == q ||
          _slug(n.label) == q) {
        return n;
      }
    }
    return null;
  }

  static String _nodeSegment(SshNode node) {
    final s = node.label.trim().replaceAll('/', '-');
    return s.isEmpty ? node.id : s;
  }

  static String _slug(String raw) => raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  static String _parentOf(String remotePath) {
    final slash = remotePath.lastIndexOf('/');
    return slash <= 0 ? '/' : remotePath.substring(0, slash);
  }

  static String _posixQuote(String value) =>
      "'${value.replaceAll("'", "'\\''")}'";
}
