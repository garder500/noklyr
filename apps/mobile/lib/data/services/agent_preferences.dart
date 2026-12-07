import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Choix persistants de l'onglet Agent.
///
/// L'assistant sélectionné pilotait jusqu'ici la dictée et les nouveaux chats
/// sans être mémorisé : au redémarrage on retombait sur `endpoints.first`, donc
/// « l'assistant par défaut » changeait tout seul. Stocké dans le même magasin
/// chiffré que le reste de l'app (cf. `translate_view`), sans toucher au schéma
/// Drift.
class AgentPreferences {
  AgentPreferences({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const defaultEndpointKey = 'agent.default_endpoint_id';
  static const localeCodeKey = 'app.locale_code';

  final FlutterSecureStorage _storage;

  /// A keychain that never answers (locked keystore, missing plugin in tests)
  /// must not freeze the caller: this preference is a nicety, not a blocker.
  static const _timeout = Duration(seconds: 2);

  Future<String?> localeCode() async {
    try {
      final raw = await _storage.read(key: localeCodeKey).timeout(_timeout);
      final trimmed = raw?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  Future<void> setLocaleCode(String? code) async {
    final trimmed = code?.trim();
    try {
      if (trimmed == null || trimmed.isEmpty) {
        await _storage.delete(key: localeCodeKey).timeout(_timeout);
        return;
      }
      await _storage
          .write(key: localeCodeKey, value: trimmed)
          .timeout(_timeout);
    } catch (_) {
      // Losing a locale preference is recoverable; blocking is not.
    }
  }

  Future<String?> defaultEndpointId() async {
    try {
      final raw = await _storage.read(key: defaultEndpointKey).timeout(_timeout);
      final trimmed = raw?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  Future<void> setDefaultEndpointId(String? endpointId) async {
    final trimmed = endpointId?.trim();
    try {
      if (trimmed == null || trimmed.isEmpty) {
        await _storage.delete(key: defaultEndpointKey).timeout(_timeout);
        return;
      }
      await _storage
          .write(key: defaultEndpointKey, value: trimmed)
          .timeout(_timeout);
    } catch (_) {
      // Losing the default endpoint is recoverable; blocking is not.
    }
  }
}
