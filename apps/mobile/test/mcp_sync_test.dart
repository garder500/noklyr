import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/mcp_peers_repository.dart';
import 'package:noklyr/data/services/mcp_sync_service.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:pinenacl/x25519.dart';

void main() {
  group('McpSyncService', () {
    test('parses noklyr://pair URI cleanly', () {
      final parsed = ParsedPairingUri.parse(
        'noklyr://pair?v=1&ep=http://100.64.0.12:8787/&pk=SERVER_PK&tok=TOKEN123',
      );
      expect(parsed.version, 1);
      expect(parsed.endpoint, 'http://100.64.0.12:8787');
      expect(parsed.serverPublicKeyB64, 'SERVER_PK');
      expect(parsed.tokenB64, 'TOKEN123');
    });

    test('encrypts SyncEnvelope with NaCl crypto_box decryptable by peer', () {
      final syncService = McpSyncService();
      final mobileSkB64 = syncService.generateDevicePrivateKeyB64();
      final serverSk = PrivateKey.generate();
      final serverPkB64 =
          base64UrlEncode(serverSk.publicKey.asTypedList).replaceAll('=', '');

      final envelope = syncService.encryptEnvelope(
        senderPrivateKeyB64: mobileSkB64,
        recipientPublicKeyB64: serverPkB64,
        plaintext: utf8.encode('{"hello":"noklyr-mcp"}'),
      );

      expect(envelope['version'], 1);

      // Server-side decryption verification
      final senderPkBytes = base64Url.decode(
        base64Url.normalize(envelope['sender_pk'] as String),
      );
      final nonceBytes = base64Url.decode(
        base64Url.normalize(envelope['nonce'] as String),
      );
      final ctBytes = base64Url.decode(
        base64Url.normalize(envelope['ciphertext'] as String),
      );

      final serverBox = Box(
        myPrivateKey: serverSk,
        theirPublicKey: PublicKey(Uint8List.fromList(senderPkBytes)),
      );
      final decrypted = serverBox.decrypt(
        ByteList(ctBytes),
        nonce: Uint8List.fromList(nonceBytes),
      );
      expect(utf8.decode(decrypted), '{"hello":"noklyr-mcp"}');
    });
  });

  group('McpPeersRepository (Drift in-memory)', () {
    late NoklyrDatabase db;
    late McpPeersRepository repo;

    setUp(() {
      db = NoklyrDatabase.memory();
      repo = McpPeersRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('saves, marks synced, and deletes MCP peers', () async {
      final peer = await repo.savePeer(
        label: 'vps-prod-mcp',
        endpoint: 'http://100.64.0.12:8787',
        serverPublicKeyB64: 'pk123',
        publicKeyFingerprint: 'SHA256:abcdef1234567890',
        devicePrivateKeyB64: 'sk123',
      );

      expect((await repo.listPeers()).length, 1);
      expect(peer.lastSyncedAt, isNull);

      final now = DateTime.now();
      await repo.markSynced(peer.id, now);
      final reloaded = (await repo.listPeers()).single;
      expect(reloaded.lastSyncedAt, isNotNull);

      await repo.deletePeer(peer.id);
      expect(await repo.listPeers(), isEmpty);
    });
  });
}
