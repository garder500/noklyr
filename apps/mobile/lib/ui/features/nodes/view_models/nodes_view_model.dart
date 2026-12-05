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
  final Map<String, int?> _latenciesMs = {};

  bool _isLoading = false;
  bool _isPinging = false;
  String _searchQuery = '';
  String _selectedTag = 'All';

  List<SshNode> get allNodes => _nodes;
  List<SshKeyRecord> get keys => _keys;
  bool get isLoading => _isLoading;
  bool get isPinging => _isPinging;
  String get searchQuery => _searchQuery;
  String get selectedTag => _selectedTag;

  int? latencyFor(String nodeId) => _latenciesMs[nodeId];

  List<String> get availableTags {
    final tagSet = <String>{'All'};
    for (final node in _nodes) {
      tagSet.addAll(node.tags);
    }
    return tagSet.toList();
  }

  List<SshNode> get filteredNodes {
    final q = _searchQuery.trim().toLowerCase();
    return _nodes.where((node) {
      final matchesTag =
          _selectedTag == 'All' || node.tags.contains(_selectedTag);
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
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> reload() async {
    _nodes = await _repository.listNodes();
    _keys = await _repository.listKeys();
    notifyListeners();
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
