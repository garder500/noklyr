import 'package:flutter/foundation.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_key_generator.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Presentation state & commands for the Nodes feature (list, filters, pings, Vault keys).
class NodesViewModel extends ChangeNotifier {
  NodesViewModel({
    required this._repository,
    SshService? sshService,
  }) : _sshService = sshService ?? const SshService();

  final NodesRepository _repository;
  final SshService _sshService;

  List<SshNode> _nodes = const [];
  List<SshKeyRecord> _keys = const [];
  List<SshGroup> _groups = const [];
  final Map<String, int?> _latenciesMs = {};

  bool _isLoading = false;
  bool _isPinging = false;
  String _searchQuery = '';
  String _selectedTag = 'Tous';

  List<SshNode> get allNodes => _nodes;
  List<SshKeyRecord> get keys => _keys;
  List<SshGroup> get groups => _groups;
  bool get isLoading => _isLoading;
  bool get isPinging => _isPinging;
  String get searchQuery => _searchQuery;
  String get selectedTag => _selectedTag;

  int? latencyFor(String nodeId) => _latenciesMs[nodeId];

  List<String> get availableTags {
    final tagSet = <String>{'Tous'};
    for (final node in _nodes) {
      tagSet.addAll(node.tags);
    }
    return tagSet.toList();
  }

  List<SshNode> get filteredNodes {
    final q = _searchQuery.trim().toLowerCase();
    return _nodes.where((node) {
      final matchesTag =
          _selectedTag == 'Tous' || node.tags.contains(_selectedTag);
      final matchesQuery = q.isEmpty ||
          node.label.toLowerCase().contains(q) ||
          node.host.toLowerCase().contains(q) ||
          node.username.toLowerCase().contains(q);
      return matchesTag && matchesQuery;
    }).toList();
  }

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();
    try {
      await _repository.ensureDefaultGlobalSnippets();
      _nodes = await _repository.listNodes();
      _keys = await _repository.listKeys();
      _groups = await _repository.listGroups();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> reload() async {
    _nodes = await _repository.listNodes();
    _keys = await _repository.listKeys();
    _groups = await _repository.listGroups();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Groupes SSH (dossiers Termius) — CRUD & affectation
  // ---------------------------------------------------------------------------

  /// Nœuds indexés par groupe (`null` = sans groupe). Chaque liste est triée
  /// par libellé pour un rendu stable de l'arbre.
  Map<String?, List<SshNode>> get nodesByGroup {
    final map = <String?, List<SshNode>>{};
    for (final node in _nodes) {
      map.putIfAbsent(node.groupId, () => <SshNode>[]).add(node);
    }
    for (final list in map.values) {
      list.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    }
    return map;
  }

  List<SshNode> nodesInGroup(String? groupId, {bool directOnly = true}) {
    if (directOnly) return nodesByGroup[groupId] ?? const [];
    return _nodes.where((n) {
      var cursor = n.groupId;
      final visited = <String>{};
      while (cursor != null && visited.add(cursor)) {
        if (cursor == groupId) return true;
        cursor = groupById(cursor)?.parentId;
      }
      return false;
    }).toList();
  }

  SshGroup? groupById(String id) =>
      _groups.where((g) => g.id == id).firstOrNull;

  String? groupNameFor(String? groupId) =>
      groupId == null ? null : groupById(groupId)?.name;

  List<SshGroup> childrenOf(String? parentId) => _groups
      .where((g) => g.parentId == parentId)
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Nombre de nœuds contenus dans [groupId] et ses sous-groupes.
  int nodeCountFor(String groupId) =>
      nodesInGroup(groupId, directOnly: false).length;

  Future<SshGroup> createGroup(String name, {String? parentId}) async {
    final created = await _repository.createGroup(
      name: name,
      parentId: parentId,
    );
    await reload();
    return created;
  }

  Future<void> renameGroup(String id, String name) async {
    final group = groupById(id);
    if (group == null) throw StateError('Groupe SSH introuvable : $id.');
    await _repository.updateGroup(group.copyWith(name: name.trim()));
    await reload();
  }

  /// Met à jour un groupe complet (nom, parent, défauts hérités).
  Future<void> updateGroup(SshGroup group) async {
    await _repository.updateGroup(group);
    await reload();
  }

  /// Supprime un groupe ; ses nœuds remontent au parent (ou à la racine).
  Future<void> deleteGroup(String id, {bool moveNodesToParent = true}) async {
    await _repository.deleteGroup(id, moveNodesToParent: moveNodesToParent);
    await reload();
  }

  /// Affecte [nodeId] au groupe [groupId] (`null` = « Aucun »).
  Future<void> assignNodeToGroup(String nodeId, String? groupId) async {
    final node = _nodes.where((n) => n.id == nodeId).firstOrNull;
    if (node == null) throw StateError('Nœud SSH introuvable : $nodeId.');
    await _repository.updateNode(node.copyWith(
      groupId: groupId,
      clearGroup: groupId == null,
    ));
    await reload();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setSelectedTag(String tag) {
    _selectedTag = tag;
    notifyListeners();
  }

  /// Runs a lightweight parallel TCP ping on each node's reachable entry port.
  Future<void> pingAllNodes() async {
    if (_nodes.isEmpty || _isPinging) return;
    _isPinging = true;
    notifyListeners();
    try {
      final byId = {for (final n in _nodes) n.id: n};
      await Future.wait(
        _nodes.map((node) async {
          var host = node.host;
          var port = node.accessMode == SshAccessMode.reverseTunnel
              ? (node.tunnelRemotePort ?? node.port)
              : node.port;
          if ((node.accessMode == SshAccessMode.bastion ||
                  node.accessMode == SshAccessMode.reverseTunnel) &&
              node.jumpHostNodeId != null) {
            final jump = byId[node.jumpHostNodeId];
            if (jump != null) {
              host = jump.host;
              port = jump.port;
            }
          }
          final ms = await _sshService.pingTcp(host, port);
          _latenciesMs[node.id] = ms;
        }),
      );
    } finally {
      _isPinging = false;
      notifyListeners();
    }
  }

  /// Runs a full step-by-step connection diagnostic without saving changes.
  Future<SshConnectionDiagnosticResult> testNodeConnection(
    SshNode node, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) {
    return _sshService.testConnection(
      node,
      key: key,
      trustFingerprint: trustFingerprint,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
      jumpTrustFingerprint: jumpTrustFingerprint,
    );
  }

  /// Installs [publicKeyOpenSsh] into `~/.ssh/authorized_keys` on [node] in
  /// one idempotent SSH command.
  Future<void> installPublicKeyOnServer(
    SshNode node, {
    required String publicKeyOpenSsh,
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) {
    return _sshService.installPublicKey(
      node,
      publicKeyOpenSsh: publicKeyOpenSsh,
      key: key,
      trustFingerprint: trustFingerprint,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
      jumpTrustFingerprint: jumpTrustFingerprint,
    );
  }

  Future<SshNode> addNode({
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
    final created = await _repository.createNode(
      label: label,
      host: host,
      port: port,
      username: username,
      authKind: authKind,
      sshKeyId: sshKeyId,
      password: password,
      tags: tags,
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
    );
    await reload();
    return created;
  }

  /// Generates an Ed25519 keypair inline and saves it to the Vault.
  Future<SshKeyRecord> generateEd25519Key({
    required String label,
    String comment = 'noklyr-mobile',
  }) async {
    final generated = SshKeyGenerator.generateEd25519(comment: comment);
    return addKey(
      label: label,
      algorithm: generated.algorithm,
      privateKeyPem: generated.privateKeyPem,
      publicKeyOpenSsh: generated.publicKeyOpenSsh,
      fingerprint: generated.fingerprint,
    );
  }

  /// Validates and imports a pasted private key PEM into the Vault.
  Future<SshKeyRecord> importPrivateKey({
    required String label,
    required String privateKeyPem,
    String? passphrase,
  }) async {
    final inspected = SshKeyGenerator.inspectPem(
      privateKeyPem,
      passphrase: passphrase,
    );
    return addKey(
      label: label,
      algorithm: inspected.algorithm,
      privateKeyPem: privateKeyPem.trim(),
      publicKeyOpenSsh: inspected.publicKeyOpenSsh,
      fingerprint: inspected.fingerprint,
      passphrase: passphrase,
    );
  }

  Future<void> updateNode(SshNode node) async {
    await _repository.updateNode(node);
    await reload();
  }

  Future<void> deleteNode(String id) async {
    await _repository.deleteNode(id);
    _latenciesMs.remove(id);
    await reload();
  }

  Future<SshKeyRecord> addKey({
    required String label,
    required String algorithm,
    required String privateKeyPem,
    String? publicKeyOpenSsh,
    String? fingerprint,
    String? passphrase,
  }) async {
    final created = await _repository.saveKey(
      label: label,
      algorithm: algorithm,
      privateKeyPem: privateKeyPem,
      publicKeyOpenSsh: publicKeyOpenSsh,
      fingerprint: fingerprint,
      passphrase: passphrase,
    );
    await reload();
    return created;
  }

  Future<void> deleteKey(String id) async {
    await _repository.deleteKey(id);
    await reload();
  }

  Future<SshKeyRecord?> getKeyForNode(SshNode node) async {
    if (node.sshKeyId == null) return null;
    return _repository.getKey(node.sshKeyId!);
  }
}
