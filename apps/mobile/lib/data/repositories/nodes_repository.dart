import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Resolved credentials and optional Bastion/Relay jump host for connecting
/// to an [SshNode].
class SshResolvedContext {
  const SshResolvedContext({
    required this.node,
    this.key,
    this.jumpNode,
    this.jumpKey,
  });

  final SshNode node;
  final SshKeyRecord? key;
  final SshNode? jumpNode;
  final SshKeyRecord? jumpKey;
}

/// Single source of truth for SSH Nodes, Vault SSH Keys, and Snippets.
class NodesRepository {
  NodesRepository({
    required NoklyrDatabase database,
    Uuid? uuid,
  })  : _db = database,
        _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  // ---------------------------------------------------------------------------
  // Nodes
  // ---------------------------------------------------------------------------

  Future<List<SshNode>> listNodes() async {
    final rows = await (_db.select(_db.sshNodesTable)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows.map(_mapNode).toList();
  }

  Future<SshNode?> getNode(String id) async {
    final row = await (_db.select(_db.sshNodesTable)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _mapNode(row);
  }

  /// Resolves the private key and optional Bastion/Relay jump host (with
  /// cycle detection) needed to connect to [node].
  Future<SshResolvedContext> resolveConnectionContext(SshNode node) async {
    final key =
        node.sshKeyId == null ? null : await getKey(node.sshKeyId!);

    final needsJump = node.accessMode == SshAccessMode.bastion ||
        node.accessMode == SshAccessMode.reverseTunnel;
    if (!needsJump ||
        node.jumpHostNodeId == null ||
        node.jumpHostNodeId!.isEmpty) {
      return SshResolvedContext(node: node, key: key);
    }

    if (node.jumpHostNodeId == node.id) {
      throw StateError('SSH jump host cannot reference the same node.');
    }

    final jumpNode = await getNode(node.jumpHostNodeId!);
    if (jumpNode == null) {
      throw StateError(
        'Configured SSH jump host (${node.jumpHostNodeId}) no longer exists.',
      );
    }
    if (jumpNode.jumpHostNodeId == node.id) {
      throw StateError('Circular SSH jump host configuration detected.');
    }

    final jumpKey =
        jumpNode.sshKeyId == null ? null : await getKey(jumpNode.sshKeyId!);

    return SshResolvedContext(
      node: node,
      key: key,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
    );
  }

  Future<SshNode> createNode({
    required String label,
    required String host,
    int port = 22,
    required String username,
    required SshAuthKind authKind,
    String? sshKeyId,
    String? password,
    List<String> tags = const [],
    SshAccessMode accessMode = SshAccessMode.direct,
    String? jumpHostNodeId,
    int? tunnelRemotePort,
  }) async {
    final node = SshNode(
      id: _uuid.v4(),
      label: label.trim(),
      host: host.trim(),
      port: port,
      username: username.trim(),
      authKind: authKind,
      sshKeyId: sshKeyId,
      password: password,
      tags: tags.where((t) => t.trim().isNotEmpty).map((t) => t.trim()).toList(),
      accessMode: accessMode,
      jumpHostNodeId: jumpHostNodeId,
      tunnelRemotePort: tunnelRemotePort,
      createdAt: DateTime.now(),
    );

    await _db.into(_db.sshNodesTable).insert(_toNodeCompanion(node));
    return node;
  }

  Future<void> updateNode(SshNode node) async {
    await (_db.update(_db.sshNodesTable)..where((t) => t.id.equals(node.id)))
        .write(_toNodeCompanion(node));
  }

  Future<void> deleteNode(String id) async {
    await (_db.delete(_db.sshSnippetsTable)..where((t) => t.nodeId.equals(id)))
        .go();
    await (_db.delete(_db.sshNodesTable)..where((t) => t.id.equals(id))).go();
  }

  // ---------------------------------------------------------------------------
  // Snippets (Global + Per-Node)
  // ---------------------------------------------------------------------------

  Future<List<SshSnippet>> listSnippetsForNode(String nodeId) async {
    final rows = await (_db.select(_db.sshSnippetsTable)
          ..where((t) => t.nodeId.isNull() | t.nodeId.equals(nodeId))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    return rows.map(_mapSnippet).toList();
  }

  Future<SshSnippet> createSnippet({
    String? nodeId,
    required String name,
    required String command,
    bool confirmBeforeRun = false,
  }) async {
    final snippet = SshSnippet(
      id: _uuid.v4(),
      nodeId: nodeId,
      name: name.trim(),
      command: command.trim(),
      confirmBeforeRun: confirmBeforeRun,
      createdAt: DateTime.now(),
    );

    await _db.into(_db.sshSnippetsTable).insert(
          SshSnippetsTableCompanion.insert(
            id: snippet.id,
            nodeId: Value(snippet.nodeId),
            name: snippet.name,
            command: snippet.command,
            confirmBeforeRun: Value(snippet.confirmBeforeRun),
            createdAt: snippet.createdAt,
          ),
        );
    return snippet;
  }

  Future<void> deleteSnippet(String id) async {
    await (_db.delete(_db.sshSnippetsTable)..where((t) => t.id.equals(id)))
        .go();
  }

  /// Seeds a couple of helpful global starter snippets on first launch.
  Future<void> ensureDefaultGlobalSnippets() async {
    final existing = await _db.select(_db.sshSnippetsTable).get();
    if (existing.isNotEmpty) return;

    await createSnippet(
      name: 'Disk usage',
      command: 'df -h /',
    );
    await createSnippet(
      name: 'Memory',
      command: 'free -h',
    );
    await createSnippet(
      name: 'Docker containers',
      command: 'docker ps --format "table {{.Names}}\\t{{.Status}}"',
    );
  }

  // ---------------------------------------------------------------------------
  // SSH Keys (Vault)
  // ---------------------------------------------------------------------------

  Future<List<SshKeyRecord>> listKeys() async {
    final rows = await (_db.select(_db.sshKeysTable)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows.map(_mapKey).toList();
  }

  Future<SshKeyRecord?> getKey(String id) async {
    final row = await (_db.select(_db.sshKeysTable)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _mapKey(row);
  }

  Future<SshKeyRecord> saveKey({
    required String label,
    required String algorithm,
    required String privateKeyPem,
    String? publicKeyOpenSsh,
    String? fingerprint,
    String? passphrase,
  }) async {
    final trimmedPassphrase =
        (passphrase == null || passphrase.isEmpty) ? null : passphrase;
    final record = SshKeyRecord(
      id: _uuid.v4(),
      label: label.trim(),
      algorithm: algorithm,
      privateKeyPem: privateKeyPem.trim(),
      publicKeyOpenSsh: publicKeyOpenSsh?.trim(),
      fingerprint: fingerprint,
      passphrase: trimmedPassphrase,
      createdAt: DateTime.now(),
    );

    await _db.into(_db.sshKeysTable).insert(
          SshKeysTableCompanion.insert(
            id: record.id,
            label: record.label,
            algorithm: record.algorithm,
            privateKeyPem: record.privateKeyPem,
            publicKeyOpenSsh: Value(record.publicKeyOpenSsh),
            fingerprint: Value(record.fingerprint),
            passphrase: Value(record.passphrase),
            createdAt: record.createdAt,
          ),
        );
    return record;
  }

  Future<void> deleteKey(String id) async {
    await (_db.delete(_db.sshKeysTable)..where((t) => t.id.equals(id))).go();
  }

  // ---------------------------------------------------------------------------
  // Mappers
  // ---------------------------------------------------------------------------

  SshNode _mapNode(SshNodesTableData row) {
    List<String> tags = const [];
    try {
      final decoded = jsonDecode(row.tagsJson);
      if (decoded is List) {
        tags = decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {
      tags = const [];
    }

    return SshNode(
      id: row.id,
      label: row.label,
      host: row.host,
      port: row.port,
      username: row.username,
      authKind: SshAuthKind.fromName(row.authKind),
      sshKeyId: row.sshKeyId,
      password: row.password,
      tags: tags,
      hostKeyFingerprint: row.hostKeyFingerprint,
      shareWithMcp: row.shareWithMcp,
      mcpReadonlyPolicy: ToolPolicy.fromName(row.mcpReadonlyPolicy),
      mcpExecPolicy: ToolPolicy.fromName(row.mcpExecPolicy),
      accessMode: SshAccessMode.fromName(row.accessMode),
      jumpHostNodeId: row.jumpHostNodeId,
      tunnelRemotePort: row.tunnelRemotePort,
      createdAt: row.createdAt,
    );
  }

  SshNodesTableCompanion _toNodeCompanion(SshNode node) {
    return SshNodesTableCompanion(
      id: Value(node.id),
      label: Value(node.label),
      host: Value(node.host),
      port: Value(node.port),
      username: Value(node.username),
      authKind: Value(node.authKind.name),
      sshKeyId: Value(node.sshKeyId),
      password: Value(node.password),
      tagsJson: Value(jsonEncode(node.tags)),
      hostKeyFingerprint: Value(node.hostKeyFingerprint),
      shareWithMcp: Value(node.shareWithMcp),
      mcpReadonlyPolicy: Value(node.mcpReadonlyPolicy.name),
      mcpExecPolicy: Value(node.mcpExecPolicy.name),
      accessMode: Value(node.accessMode.name),
      jumpHostNodeId: Value(node.jumpHostNodeId),
      tunnelRemotePort: Value(node.tunnelRemotePort),
      createdAt: Value(node.createdAt),
    );
  }

  SshSnippet _mapSnippet(SshSnippetsTableData row) => SshSnippet(
        id: row.id,
        nodeId: row.nodeId,
        name: row.name,
        command: row.command,
        confirmBeforeRun: row.confirmBeforeRun,
        createdAt: row.createdAt,
      );

  SshKeyRecord _mapKey(SshKeysTableData row) => SshKeyRecord(
        id: row.id,
        label: row.label,
        algorithm: row.algorithm,
        privateKeyPem: row.privateKeyPem,
        publicKeyOpenSsh: row.publicKeyOpenSsh,
        fingerprint: row.fingerprint,
        passphrase: row.passphrase,
        createdAt: row.createdAt,
      );
}
