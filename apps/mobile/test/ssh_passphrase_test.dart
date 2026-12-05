import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';

/// Passphrase baked into `test/fixtures/encrypted_ed25519.pem`.
/// The fixture was generated once with:
///   ssh-keygen -t ed25519 -N 'noklyr-test' -C test -f fixture
const String _fixturePassphrase = 'noklyr-test';
const String _fixturePath = 'test/fixtures/encrypted_ed25519.pem';

String _encryptedPem() => File(_fixturePath).readAsStringSync();

SshNode _keyNode() => SshNode(
      id: 'node-enc',
      label: 'encrypted-vps',
      host: '10.0.0.5',
      username: 'deploy',
      authKind: SshAuthKind.ed25519Key,
      sshKeyId: 'key-enc',
      createdAt: DateTime.utc(2026, 1, 1),
    );

SshNode _passwordNode() => SshNode(
      id: 'node-pw',
      label: 'password-vps',
      host: '10.0.0.6',
      username: 'deploy',
      authKind: SshAuthKind.password,
      password: 'hunter2',
      createdAt: DateTime.utc(2026, 1, 1),
    );

SshKeyRecord _key({required String? passphrase}) => SshKeyRecord(
      id: 'key-enc',
      label: 'encrypted',
      algorithm: 'ed25519',
      privateKeyPem: _encryptedPem(),
      passphrase: passphrase,
      createdAt: DateTime.utc(2026, 1, 1),
    );

void main() {
  group('resolveIdentities (encrypted SSH key)', () {
    test('decrypts the key when the stored passphrase is forwarded', () {
      final identities = resolveIdentities(
        _keyNode(),
        _key(passphrase: _fixturePassphrase),
      );

      expect(identities, isNotNull);
      expect(identities, hasLength(1));
      expect(identities!.single.name, 'ssh-ed25519');
    });

    test('throws when the stored passphrase is null (key is really encrypted)',
        () {
      expect(
        () => resolveIdentities(_keyNode(), _key(passphrase: null)),
        throwsA(isA<SSHKeyDecryptError>()),
      );
    });

    test('throws when the stored passphrase is wrong', () {
      expect(
        () => resolveIdentities(_keyNode(), _key(passphrase: 'not-the-one')),
        throwsA(isA<SSHKeyDecryptError>()),
      );
    });

    test('password auth and null keys keep the old null-identity behaviour',
        () {
      expect(
        resolveIdentities(_passwordNode(), _key(passphrase: _fixturePassphrase)),
        isNull,
      );
      expect(resolveIdentities(_keyNode(), null), isNull);
    });
  });

  group('SSH key passphrase persistence (Drift v18)', () {
    late NoklyrDatabase db;
    late NodesRepository repo;

    setUp(() {
      db = NoklyrDatabase.memory();
      repo = NodesRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('saveKey -> getKey/listKeys round-trip preserves the passphrase',
        () async {
      final saved = await repo.saveKey(
        label: 'encrypted',
        algorithm: 'ed25519',
        privateKeyPem: _encryptedPem(),
        passphrase: _fixturePassphrase,
      );
      expect(saved.passphrase, _fixturePassphrase);

      final reloaded = await repo.getKey(saved.id);
      expect(reloaded, isNotNull);
      expect(reloaded!.passphrase, _fixturePassphrase);

      final listed = (await repo.listKeys()).single;
      expect(listed.passphrase, _fixturePassphrase);

      // The reloaded record must still decrypt at connect time.
      final identities = resolveIdentities(_keyNode(), reloaded);
      expect(identities, hasLength(1));
    });

    test('unencrypted keys round-trip with a null passphrase', () async {
      final saved = await repo.saveKey(
        label: 'plain',
        algorithm: 'ed25519',
        privateKeyPem: '-----BEGIN OPENSSH PRIVATE KEY-----\nx\n-----END OPENSSH PRIVATE KEY-----',
        passphrase: '',
      );
      expect(saved.passphrase, isNull);
      expect((await repo.getKey(saved.id))!.passphrase, isNull);
    });

    test('NodesViewModel.importPrivateKey forwards the passphrase to storage',
        () async {
      // Regression: the UI boundary used to validate the passphrase and then
      // drop it, so an encrypted key was stored without a way to open it.
      final vm = NodesViewModel(repository: repo);
      final imported = await vm.importPrivateKey(
        label: 'bw-import',
        privateKeyPem: _encryptedPem(),
        passphrase: _fixturePassphrase,
      );

      expect(imported.passphrase, _fixturePassphrase);
      final stored = await repo.getKey(imported.id);
      expect(stored?.passphrase, _fixturePassphrase);
      expect(resolveIdentities(_keyNode(), stored), hasLength(1));
    });
  });
}
