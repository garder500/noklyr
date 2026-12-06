import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/ssh_service.dart';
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

/// Single source of truth for SSH Nodes, Vault SSH Keys, Snippets and Groups.
class NodesRepository {
  NodesRepository({required NoklyrDatabase database, Uuid? uuid})
    : _db = database,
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
    final key = node.sshKeyId == null ? null : await getKey(node.sshKeyId!);

    final needsJump =
        node.accessMode == SshAccessMode.bastion ||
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

    final jumpKey = jumpNode.sshKeyId == null
        ? null
        : await getKey(jumpNode.sshKeyId!);

    return SshResolvedContext(
      node: node,
      key: key,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
    );
  }

  /// Résout la chaîne de bastions multi-sauts de [node] en [SshJumpHop] prêts
  /// pour `SshService.connect(jumpChain: …)`.
  ///
  /// Lève une [StateError] (message FR) si un bastion manque ou si la chaîne
  /// boucle.
  Future<List<SshJumpHop>> resolveJumpChain(SshNode node) async {
    final hops = <SshJumpHop>[];
    final visited = <String>{node.id};
    for (final id in node.jumpChain) {
      if (!visited.add(id)) {
        throw StateError(
          'Chaîne de bastions cyclique détectée pour « ${node.label} ».',
        );
      }
      final hopNode = await getNode(id);
      if (hopNode == null) {
        throw StateError('Bastion introuvable : $id.');
      }
      final key = hopNode.sshKeyId == null
          ? null
          : await getKey(hopNode.sshKeyId!);
      hops.add(
        SshJumpHop(
          node: hopNode,
          key: key,
          trustFingerprint: hopNode.hostKeyFingerprint,
        ),
      );
    }
    return hops;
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
    String? groupId,
    List<String> jumpChainNodeIds = const [],
    SshProxyConfig? proxy,
    List<SshPortForward> forwards = const [],
    Map<String, String> env = const {},
    String? startCommand,
    String termType = 'xterm-256color',
    int keepAliveSeconds = 30,
    int connectTimeoutSeconds = 15,
    bool agentForwarding = false,
    String? extraPassword,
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
      tags: tags
          .where((t) => t.trim().isNotEmpty)
          .map((t) => t.trim())
          .toList(),
      accessMode: accessMode,
      jumpHostNodeId: jumpHostNodeId,
      tunnelRemotePort: tunnelRemotePort,
      groupId: groupId,
      jumpChainNodeIds: jumpChainNodeIds,
      proxy: proxy,
      forwards: forwards,
      env: env,
      startCommand: startCommand,
      termType: termType,
      keepAliveSeconds: keepAliveSeconds,
      connectTimeoutSeconds: connectTimeoutSeconds,
      agentForwarding: agentForwarding,
      extraPassword: extraPassword,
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
  // Groups (Termius-style folders with inherited defaults)
  // ---------------------------------------------------------------------------

  Future<List<SshGroup>> listGroups() async {
    final rows = await (_db.select(_db.sshGroupsTable)..orderBy([
          (t) => OrderingTerm.asc(t.sortOrder),
          (t) => OrderingTerm.asc(t.name),
        ]))
        .get();
    return rows.map(_mapGroup).toList();
  }

  Future<SshGroup?> getGroup(String id) async {
    final row = await (_db.select(_db.sshGroupsTable)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _mapGroup(row);
  }

  Future<SshGroup> createGroup({
    required String name,
    String? parentId,
    SshGroupDefaults defaults = SshGroupDefaults.empty,
    int sortOrder = 0,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw StateError('Le nom du groupe SSH est obligatoire.');
    }
    if (parentId != null && parentId.isNotEmpty) {
      final parent = await getGroup(parentId);
      if (parent == null) {
        throw StateError('Groupe parent introuvable : $parentId.');
      }
    }
    final group = SshGroup(
      id: _uuid.v4(),
      name: trimmed,
      parentId: (parentId == null || parentId.isEmpty) ? null : parentId,
      sortOrder: sortOrder,
      defaults: defaults,
      createdAt: DateTime.now(),
    );
    await _db.into(_db.sshGroupsTable).insert(_toGroupCompanion(group));
    return group;
  }

  /// Met à jour un groupe. Refuse un déplacement qui créerait un cycle.
  Future<void> updateGroup(SshGroup group) async {
    if (group.name.trim().isEmpty) {
      throw StateError('Le nom du groupe SSH est obligatoire.');
    }
    final parentId = group.parentId;
    if (parentId != null && parentId.isNotEmpty) {
      if (parentId == group.id) {
        throw StateError('Un groupe SSH ne peut pas être son propre parent.');
      }
      final groups = {for (final g in await listGroups()) g.id: g};
      if (!groups.containsKey(parentId)) {
        throw StateError('Groupe parent introuvable : $parentId.');
      }
      final visited = <String>{group.id};
      var cursor = groups[parentId];
      while (cursor != null) {
        if (!visited.add(cursor.id)) {
          throw StateError(
            'Cycle de groupes SSH refusé : « ${group.name} » ne peut pas être '
            'placé sous « $parentId ».',
          );
        }
        final next = cursor.parentId;
        cursor = next == null ? null : groups[next];
      }
    }
    await (_db.update(_db.sshGroupsTable)
          ..where((t) => t.id.equals(group.id)))
        .write(_toGroupCompanion(group));
  }

  /// Supprime un groupe. Les nœuds et les sous-groupes sont réaffectés au
  /// parent (ou à la racine si [moveNodesToParent] est faux ou sans parent).
  Future<void> deleteGroup(String id, {bool moveNodesToParent = true}) async {
    final group = await getGroup(id);
    if (group == null) return;
    final target = moveNodesToParent ? group.parentId : null;

    await (_db.update(_db.sshNodesTable)
          ..where((t) => t.groupId.equals(id)))
        .write(SshNodesTableCompanion(groupId: Value(target)));
    await (_db.update(_db.sshGroupsTable)
          ..where((t) => t.parentId.equals(id)))
        .write(SshGroupsTableCompanion(parentId: Value(target)));
    await (_db.delete(_db.sshGroupsTable)..where((t) => t.id.equals(id))).go();
  }

  /// Défauts effectifs d'un groupe : remonte la chaîne des parents et fusionne
  /// en « plus proche gagne » ([SshGroupDefaults.merge]).
  ///
  /// Lève une [StateError] si la hiérarchie contient un cycle.
  Future<SshGroupDefaults> effectiveDefaults(String? groupId) async {
    if (groupId == null || groupId.isEmpty) return SshGroupDefaults.empty;
    final groups = {for (final g in await listGroups()) g.id: g};
    final chain = <SshGroup>[];
    final visited = <String>{};
    var cursor = groups[groupId];
    while (cursor != null) {
      if (!visited.add(cursor.id)) {
        throw StateError('Cycle de groupes SSH détecté (${cursor.id}).');
      }
      chain.add(cursor);
      final parentId = cursor.parentId;
      cursor = parentId == null ? null : groups[parentId];
    }
    var merged = SshGroupDefaults.empty;
    for (final group in chain.reversed) {
      merged = merged.merge(group.defaults);
    }
    return merged;
  }

  /// Applique les défauts hérités du groupe aux champs laissés vides de
  /// [node]. Une valeur explicite (nom d'utilisateur, port ≠ 22, `TERM`
  /// personnalisé, proxy configuré, …) n'est **jamais** écrasée.
  Future<SshNode> resolveEffectiveNode(SshNode node) async {
    final defaults = await effectiveDefaults(node.groupId);
    if (defaults.isEmpty) return node;

    final username = node.username.trim().isEmpty
        ? (defaults.username ?? node.username)
        : node.username;
    final port = node.port <= 0
        ? (defaults.port ?? 22)
        : (node.port == 22 && defaults.port != null ? defaults.port! : node.port);
    final termType = (node.termType.trim().isEmpty ||
            node.termType == 'xterm-256color')
        ? (defaults.termType ?? node.termType)
        : node.termType;
    final keepAliveSeconds = node.keepAliveSeconds > 0
        ? node.keepAliveSeconds
        : (defaults.keepAliveSeconds ?? node.keepAliveSeconds);
    final connectTimeoutSeconds = node.connectTimeoutSeconds > 0
        ? node.connectTimeoutSeconds
        : (defaults.connectTimeoutSeconds ?? node.connectTimeoutSeconds);
    final inheritAuth =
        node.sshKeyId == null &&
        node.password == null &&
        node.authKind == SshAuthKind.ed25519Key;
    final startCommand = (node.startCommand?.trim().isEmpty ?? true)
        ? (defaults.startCommand ?? node.startCommand)
        : node.startCommand;
    final jumpChain = node.jumpChainNodeIds.isNotEmpty
        ? node.jumpChainNodeIds
        : defaults.jumpChainNodeIds;
    final proxy = (node.proxy?.isConfigured ?? false)
        ? node.proxy
        : (defaults.proxy ?? node.proxy);
    final forwards = node.forwards.isNotEmpty
        ? node.forwards
        : defaults.forwards;

    return node.copyWith(
      username: username,
      port: port,
      termType: termType,
      keepAliveSeconds: keepAliveSeconds,
      connectTimeoutSeconds: connectTimeoutSeconds,
      authKind: inheritAuth ? (defaults.authKind ?? node.authKind) : null,
      sshKeyId: inheritAuth ? (defaults.sshKeyId ?? node.sshKeyId) : null,
      startCommand: startCommand,
      jumpChainNodeIds: jumpChain,
      proxy: proxy,
      forwards: forwards,
      env: {...defaults.env, ...node.env},
    );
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

    await createSnippet(name: 'Disk usage', command: 'df -h /');
    await createSnippet(name: 'Memory', command: 'free -h');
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
    final trimmedPassphrase = (passphrase == null || passphrase.isEmpty)
        ? null
        : passphrase;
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
    return SshNode(
      id: row.id,
      label: row.label,
      host: row.host,
      port: row.port,
      username: row.username,
      authKind: SshAuthKind.fromName(row.authKind),
      sshKeyId: row.sshKeyId,
      password: row.password,
      tags: _decodeStringList(row.tagsJson),
      hostKeyFingerprint: row.hostKeyFingerprint,
      shareWithMcp: row.shareWithMcp,
      mcpReadonlyPolicy: ToolPolicy.fromName(row.mcpReadonlyPolicy),
      mcpExecPolicy: ToolPolicy.fromName(row.mcpExecPolicy),
      accessMode: SshAccessMode.fromName(row.accessMode),
      jumpHostNodeId: row.jumpHostNodeId,
      tunnelRemotePort: row.tunnelRemotePort,
      groupId: row.groupId,
      jumpChainNodeIds: _decodeStringList(row.jumpChainNodeIdsJson),
      proxy: SshProxyConfig.fromJsonOrNull(_decodeJson(row.proxyJson)),
      forwards: SshPortForward.listFromJson(_decodeJson(row.forwardsJson)),
      env: _decodeStringMap(row.envJson),
      startCommand: row.startCommand,
      termType: row.termType,
      keepAliveSeconds: row.keepAliveSeconds,
      connectTimeoutSeconds: row.connectTimeoutSeconds,
      agentForwarding: row.agentForwarding,
      extraPassword: row.extraPassword,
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
      groupId: Value(node.groupId),
      jumpChainNodeIdsJson: Value(jsonEncode(node.jumpChainNodeIds)),
      proxyJson: Value(
        node.proxy == null || !node.proxy!.isConfigured
            ? '{}'
            : jsonEncode(node.proxy!.toJson()),
      ),
      forwardsJson: Value(SshPortForward.encodeList(node.forwards)),
      envJson: Value(jsonEncode(node.env)),
      startCommand: Value(node.startCommand),
      termType: Value(node.termType),
      keepAliveSeconds: Value(node.keepAliveSeconds),
      connectTimeoutSeconds: Value(node.connectTimeoutSeconds),
      agentForwarding: Value(node.agentForwarding),
      extraPassword: Value(node.extraPassword),
      createdAt: Value(node.createdAt),
    );
  }

  SshGroup _mapGroup(SshGroupsTableData row) => SshGroup(
    id: row.id,
    name: row.name,
    parentId: row.parentId,
    sortOrder: row.sortOrder,
    defaults: SshGroupDefaults.fromJson(_decodeJson(row.defaultsJson)),
    createdAt: row.createdAt,
  );

  SshGroupsTableCompanion _toGroupCompanion(SshGroup group) =>
      SshGroupsTableCompanion(
        id: Value(group.id),
        name: Value(group.name),
        parentId: Value(group.parentId),
        sortOrder: Value(group.sortOrder),
        defaultsJson: Value(jsonEncode(group.defaults.toJson())),
        createdAt: Value(group.createdAt),
      );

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

  Object? _decodeJson(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  List<String> _decodeStringList(String raw) {
    final decoded = _decodeJson(raw);
    if (decoded is! List) return const [];
    return decoded.map((e) => e.toString()).toList(growable: false);
  }

  Map<String, String> _decodeStringMap(String raw) {
    final decoded = _decodeJson(raw);
    if (decoded is! Map) return const {};
    return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
  }
}
