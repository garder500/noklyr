import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:noklyr/data/companion/companion_peer.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/companion_service.dart';
import 'package:noklyr/data/vfs/mounts/companion_vfs_mount.dart';

/// Persistance et résolution des PC appairés (compagnon v1).
///
/// Le schéma Drift est figé (pas de `build_runner` dans ce dépôt) : la liste
/// vit donc dans le KV chiffré existant, sous une seule clé JSON. Le jeton
/// d'appairage ne sort jamais de la base chiffrée, sauf vers [CompanionService].
class CompanionStore {
  CompanionStore({required this.agentRepository});


  /// Clé du KV chiffré. Valeur vide = liste absente.
  static const String storageKey = 'companion.peers';

  final AgentRepository agentRepository;

  /// PCs appairés, dans l'ordre d'ajout.
  Future<List<CompanionPeer>> peers() async {
    final raw = await agentRepository.getMemory(storageKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final entry in decoded)
          if (entry is Map)
            CompanionPeer.fromJson(Map<String, dynamic>.from(entry)),
      ].where((peer) => peer.isComplete).toList(growable: false);
    } on FormatException {
      // Payload corrompu : on repart d'une liste vide plutôt que de planter.
      return const [];
    }
  }

  /// Appaire un PC depuis un lien `noklyr://pair?h=&p=&t=&n=&os=`.
  ///
  /// Le PC est d'abord joint sur `/health` : sans ça, on stockerait une entrée
  /// qui échouera à chaque écran et l'utilisateur croirait l'appairage réussi.
  Future<CompanionPeer> pair(
    String rawUri, {
    Duration timeout = const Duration(seconds: 3),
    http.Client? httpClient,
  }) async {
    final pairing = CompanionService.pairingFromUri(rawUri);
    final health = await CompanionService.probe(
      base: pairing.base,
      timeout: timeout,
      httpClient: httpClient,
    );
    if (health == null) {
      throw CompanionException(
        code: 'unreachable',
        message:
            'Aucun compagnon joignable sur ${pairing.host}:${pairing.port}. '
            'Vérifie que le PC est allumé, sur le même réseau Wi-Fi, et que '
            '« noklyr-companion » y tourne (sinon, en USB : '
            'adb reverse tcp:8765 tcp:8765 puis un lien avec h=127.0.0.1).',
      );
    }

    final peer = CompanionPeer.fromPairing(
      pairing,
      hostname: health.hostname,
      os: health.os,
      version: health.version,
    );
    await _upsert(peer);
    return peer;
  }

  /// Enregistre un PC déjà validé (rustine d'un test ou d'un import).
  Future<void> add(CompanionPeer peer) => _upsert(peer);

  Future<void> remove(String id) async {
    final kept = [
      for (final peer in await peers())
        if (peer.id != id) peer,
    ];
    await _write(kept);
  }

  /// Provider attendu par [CompanionVfsMount] : `/companion/<label>/<projet>`.
  ///
  /// Deux PC du même nom d'hôte ne peuvent pas partager un segment VFS : le
  /// port est alors ajouté au libellé du second.
  Future<List<MountedCompanion>> mountedCompanions() async {
    final peers = await this.peers();
    final labels = <String>{};
    final mounted = <MountedCompanion>[];
    for (final peer in peers) {
      var label = peer.label;
      if (!labels.add(label)) {
        label = '${peer.label}:${peer.port}';
        labels.add(label);
      }
      mounted.add(
        MountedCompanion(
          id: peer.id,
          label: label,
          service: peer.service(),
        ),
      );
    }
    return mounted;
  }

  /// Version publique de la liste, pour les écrans qui n'ont pas le VFS.
  Future<List<CompanionPeer>> list() => peers();

  Future<void> _upsert(CompanionPeer peer) async {
    final current = await peers();
    final next = [
      for (final existing in current)
        if (existing.id != peer.id) existing,
      peer,
    ];
    await _write(next);
  }

  Future<void> _write(List<CompanionPeer> peers) async {
    if (peers.isEmpty) {
      await agentRepository.setMemory(storageKey, '');
      return;
    }
    await agentRepository.setMemory(
      storageKey,
      jsonEncode([for (final peer in peers) peer.toJson()]),
    );
  }
}