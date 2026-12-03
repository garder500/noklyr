import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Manages the 256-bit SQLCipher master key stored in Android Keystore.
class VaultKeyService {
  VaultKeyService({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _masterKeyStorageKey = 'noklyr_sqlcipher_master_key_v1';

  final FlutterSecureStorage _storage;

  Future<String> getOrCreateMasterKey() async {
    final existing = await _storage.read(key: _masterKeyStorageKey);
    if (existing != null && existing.length == 64) {
      return existing;
    }

    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final hexKey = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await _storage.write(key: _masterKeyStorageKey, value: hexKey);
    return hexKey;
  }
}
