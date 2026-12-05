import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Préférences persistantes du mode multijoueur « À distance (relais) ».
///
/// Stocke l'URL de base du relais public dans le même keystore chiffré que
/// `AgentPreferences`, afin que l'hôte n'ait pas à la ressaisir à chaque
/// partie. Aucun secret n'est écrit sur disque en clair.
class RelayPreferences {
  RelayPreferences({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const relayUrlKey = 'game_net.relay_url';
  static const relayNodeIdKey = 'game_net.relay_node_id';
  static const playerNameKey = 'game_net.player_name';

  final FlutterSecureStorage _storage;

  static const _timeout = Duration(seconds: 2);

  /// Normalise un pseudo de joueur multijoueur (max 40 caractères) ou renvoie
  /// `null` s'il est vide.
  static String? normalizePlayerName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.length <= 40 ? trimmed : trimmed.substring(0, 40);
  }

  /// Valide et normalise une URL de base HTTP(S) sans chemin superflu final,
  /// ou renvoie `null` si l'adresse est invalide.
  static String? normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.contains(RegExp(r'\s'))) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    if (uri.hasQuery || uri.hasFragment) return null;
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  Future<String?> baseUrl() async {
    try {
      final raw = await _storage.read(key: relayUrlKey).timeout(_timeout);
      if (raw == null) return null;
      return normalizeBaseUrl(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> setBaseUrl(String? url) async {
    final trimmed = url?.trim();
    try {
      if (trimmed == null || trimmed.isEmpty) {
        await _storage.delete(key: relayUrlKey).timeout(_timeout);
        return;
      }
      final normalized = normalizeBaseUrl(trimmed);
      if (normalized == null) return;
      await _storage
          .write(key: relayUrlKey, value: normalized)
          .timeout(_timeout);
    } catch (_) {
      // Mémoriser l'URL du relais est un confort : ne jamais bloquer l'hôte.
    }
  }

  Future<String?> selectedNodeId() async {
    try {
      final raw = await _storage.read(key: relayNodeIdKey).timeout(_timeout);
      final trimmed = raw?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  Future<void> setSelectedNodeId(String? nodeId) async {
    final trimmed = nodeId?.trim();
    try {
      if (trimmed == null || trimmed.isEmpty) {
        await _storage.delete(key: relayNodeIdKey).timeout(_timeout);
        return;
      }
      await _storage
          .write(key: relayNodeIdKey, value: trimmed)
          .timeout(_timeout);
    } catch (_) {
      // Ne jamais bloquer l'hôte.
    }
  }

  Future<String?> playerName() async {
    try {
      final raw = await _storage.read(key: playerNameKey).timeout(_timeout);
      if (raw == null) return null;
      return normalizePlayerName(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> setPlayerName(String? name) async {
    final normalized = name == null ? null : normalizePlayerName(name);
    try {
      if (normalized == null) {
        await _storage.delete(key: playerNameKey).timeout(_timeout);
        return;
      }
      await _storage
          .write(key: playerNameKey, value: normalized)
          .timeout(_timeout);
    } catch (_) {
      // Ne jamais bloquer l'hôte.
    }
  }
}
