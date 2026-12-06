import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

class _NodeListBudget {
  _NodeListBudget({required this.maxEntries, required this.maxCalls});
  final int maxEntries;
  final int maxCalls;
  int entries = 0;
  int calls = 0;
  bool truncated = false;
}

/// Virtual `/nodes` mount exposing remote SSH node filesystems via one-shot exec.
class NodesVfsMount {
  NodesVfsMount({
    required this.nodesRepository,
    SshService? sshService,
    this.maxReadBytes = 524288,
    this.maxListEntries = VfsLimits.defaultMaxRemoteListEntries,
    this.maxSshListCalls = 15,
    this.timeout = VfsLimits.defaultRemoteTimeout,
  }) : _ssh = sshService ?? const SshService();

  final NodesRepository nodesRepository;
  final SshService _ssh;
  final int maxReadBytes;
  final int maxListEntries;
  final int maxSshListCalls;
  final Duration timeout;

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
    final budget = _NodeListBudget(
      maxEntries: maxListEntries,
      maxCalls: maxSshListCalls,
    );
    final entries = await _listRemoteDir(
      ctx,
      nodeSeg: nodeSeg,
      remoteDir: remotePath,
      remainingDepth: depth.clamp(1, 3),
      fullVfsPath: path.normalized,
      budget: budget,
    );
    return VfsListResult(
      entries: entries,
      truncated: budget.truncated,
      scannedEntries: entries.length,
      note: budget.truncated
          ? 'SSH node listing capped at $maxListEntries entries / $maxSshListCalls directory calls.'
          : null,
    );
  }

  Future<VfsReadResult> read(
    VfsPath path, {
    int? startLine,
    int? endLine,
    int maxChars = 32000,
  }) async {
    final target = await _requireNodeTarget(path);
    final escaped = _posixQuote(target.remotePath);
    final res = await _exec(
      target.ctx,
      'head -c ${maxReadBytes + 1} -- $escaped',
      path.normalized,
    );
    final bytes = utf8.encode(res.stdout);
    if (bytes.length > maxReadBytes) {
      throw VfsException(
        VfsErrorCode.fileTooLarge,
        'Remote file exceeds max readable size ($maxReadBytes bytes).',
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
    final target = await _requireNodeTarget(path);
    final slash = target.remotePath.lastIndexOf('/');
    final parent = slash <= 0 ? '/' : target.remotePath.substring(0, slash);
    final b64 = base64Encode(utf8.encode(content));
    final cmd =
        'mkdir -p -- ${_posixQuote(parent)} && '
        "printf '%s' ${_posixQuote(b64)} | base64 -d > ${_posixQuote(target.remotePath)}";
    await _exec(target.ctx, cmd, path.normalized);
    return VfsEntry(
      path: path.normalized,
      name: path.segments.last,
      isDir: false,
      sizeBytes: utf8.encode(content).length,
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
    final res = await _exec(
      target.ctx,
      'head -c ${maxReadBytes + 1} -- ${_posixQuote(target.remotePath)}',
      path.normalized,
    );
    final bytes = utf8.encode(res.stdout);
    if (bytes.length > maxReadBytes) {
      throw VfsException(
        VfsErrorCode.fileTooLarge,
        'Remote file exceeds max editable size ($maxReadBytes bytes).',
        path: path.normalized,
      );
    }
    final edited = WorkspaceStore.applyTextEdit(
      path: path.normalized,
      original: res.stdout,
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
    await _exec(
      target.ctx,
      'rm -f -- ${_posixQuote(target.remotePath)}',
      path.normalized,
    );
    return true;
  }

  Future<List<VfsEntry>> _listRemoteDir(
    SshResolvedContext ctx, {
    required String nodeSeg,
    required String remoteDir,
    required int remainingDepth,
    required String fullVfsPath,
    required _NodeListBudget budget,
  }) async {
    if (budget.calls >= budget.maxCalls || budget.entries >= budget.maxEntries) {
      budget.truncated = true;
      return const [];
    }
    budget.calls++;
    final res = await _exec(
      ctx,
      'ls -1pA -- ${_posixQuote(remoteDir)}',
      fullVfsPath,
    );
    final baseRemote = remoteDir == '/' ? '' : remoteDir;
    final lines = const LineSplitter().convert(res.stdout);
    final out = <VfsEntry>[];
    for (final rawLine in lines) {
      if (budget.entries >= budget.maxEntries) {
        budget.truncated = true;
        break;
      }
      if (rawLine.isEmpty) continue;
      final isDir = rawLine.endsWith('/');
      final name = isDir ? rawLine.substring(0, rawLine.length - 1) : rawLine;
      if (name.isEmpty || name == '.' || name == '..') continue;
      final childVfsPath = '/nodes/$nodeSeg$baseRemote/$name';
      out.add(
        VfsEntry(
          path: childVfsPath,
          name: name,
          isDir: isDir,
          mountKind: VfsMountKind.node,
        ),
      );
      budget.entries++;
      if (isDir &&
          remainingDepth > 1 &&
          budget.entries < budget.maxEntries &&
          budget.calls < budget.maxCalls) {
        out.addAll(
          await _listRemoteDir(
            ctx,
            nodeSeg: nodeSeg,
            remoteDir: '$baseRemote/$name',
            remainingDepth: remainingDepth - 1,
            fullVfsPath: childVfsPath,
            budget: budget,
          ),
        );
      } else if (isDir &&
          remainingDepth > 1 &&
          (budget.entries >= budget.maxEntries || budget.calls >= budget.maxCalls)) {
        budget.truncated = true;
      }
    }
    return out;
  }

  Future<({SshResolvedContext ctx, String remotePath})> _requireNodeTarget(
    VfsPath path,
  ) async {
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
    final remotePath = '/${segs.sublist(1).join('/')}';
    return (ctx: ctx, remotePath: remotePath);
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
      final res = await _ssh
          .execOneShot(
            ctx.node,
            command,
            key: ctx.key,
            trustFingerprint: ctx.node.hostKeyFingerprint,
            jumpNode: ctx.jumpNode,
            jumpKey: ctx.jumpKey,
            jumpTrustFingerprint: ctx.jumpNode?.hostKeyFingerprint,
          )
          .timeout(timeout);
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
      final lower = e.toString().toLowerCase();
      final code = (lower.contains('socket') ||
              lower.contains('connection') ||
              lower.contains('timed out') ||
              lower.contains('timeout') ||
              lower.contains('refused') ||
              lower.contains('unreachable'))
          ? VfsErrorCode.mountDisconnected
          : VfsErrorCode.unavailable;
      throw VfsException(code, '$e', path: vfsPath);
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

  static String _posixQuote(String value) =>
      "'${value.replaceAll("'", "'\\''")}'";
}
