import 'package:flutter/foundation.dart';
import 'package:noklyr/data/repositories/mcp_peers_repository.dart';
import 'package:noklyr/data/services/mcp_sync_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Presentation state & commands for paired `noklyr-mcp` nodes and E2E sync in Vault.
class VaultViewModel extends ChangeNotifier {
  VaultViewModel({
    required this._repository,
    McpSyncService? syncService,
  }) : _syncService = syncService ?? McpSyncService();

  final McpPeersRepository _repository;
  final McpSyncService _syncService;

  List<McpPeer> _peers = const [];
  bool _busy = false;
  String? _statusMessage;
  String? _error;

  List<McpPeer> get peers => _peers;
  bool get isBusy => _busy;
  String? get statusMessage => _statusMessage;
  String? get error => _error;

  Future<void> initialize() async {
    _peers = await _repository.listPeers();
    notifyListeners();
  }

  Future<McpPeer> pairFromUri({
    required String rawUri,
    String? customLabel,
  }) async {
    _busy = true;
    _error = null;
    _statusMessage = null;
    notifyListeners();

    try {
      final parsed = ParsedPairingUri.parse(rawUri);
      final paired = await _syncService.pairWithNode(pairing: parsed);
      final epHost = Uri.tryParse(parsed.endpoint)?.host ?? parsed.endpoint;
      final peer = await _repository.savePeer(
        label: (customLabel == null || customLabel.trim().isEmpty)
            ? epHost
            : customLabel.trim(),
        endpoint: parsed.endpoint,
        serverPublicKeyB64: parsed.serverPublicKeyB64,
        publicKeyFingerprint: paired.fingerprint,
        devicePrivateKeyB64: paired.devicePrivateKeyB64,
      );
      _peers = await _repository.listPeers();
      _statusMessage = 'Paired with ${peer.label} (${peer.publicKeyFingerprint})';
      return peer;
    } catch (e) {
      _error = e.toString();
      rethrow;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> syncPeer({
    required McpPeer peer,
    required List<SshNode> sshNodes,
    required List<SshKeyRecord> sshKeys,
    required List<S3Profile> s3Profiles,
  }) async {
    _busy = true;
    _error = null;
    _statusMessage = null;
    notifyListeners();

    try {
      final keysById = {for (final k in sshKeys) k.id: k};
      final counts = await _syncService.syncOptInProfiles(
        peer: peer,
        sshNodes: sshNodes,
        keysById: keysById,
        s3Profiles: s3Profiles,
      );
      await _repository.markSynced(peer.id, DateTime.now());
      _peers = await _repository.listPeers();
      _statusMessage =
          'Synced ${counts.sshCount} SSH & ${counts.s3Count} S3 profile(s) to ${peer.label}';
    } catch (e) {
      _error = e.toString();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> deletePeer(String id) async {
    await _repository.deletePeer(id);
    _peers = await _repository.listPeers();
    notifyListeners();
  }
}
