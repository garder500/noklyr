import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/pem_clipboard_probe.dart';
import 'package:noklyr/data/services/ssh_key_generator.dart';

String _fixture(String name) =>
    File('test/fixtures/$name').readAsStringSync();

void main() {
  group('PemClipboardProbe.classify', () {
    test('empty / null / whitespace clipboard is reported as empty', () {
      for (final raw in <String?>[null, '', '   \n\t ']) {
        final d = PemClipboardProbe.classify(raw);
        expect(d.state, PemClipboardState.empty);
        expect(d.canImport, isFalse);
        expect(d.pem, isEmpty);
      }
    });

    test('unencrypted OpenSSH key is importable without a passphrase', () {
      final generated = SshKeyGenerator.generateEd25519(comment: 'probe');
      final d = PemClipboardProbe.classify(generated.privateKeyPem);
      expect(d.state, PemClipboardState.openSshPrivateKey);
      expect(d.canImport, isTrue);
      expect(d.needsPassphrase, isFalse);
      expect(d.pem, contains('-----BEGIN OPENSSH PRIVATE KEY-----'));
      expect(d.pem, contains('-----END OPENSSH PRIVATE KEY-----'));
    });

    test('encrypted OpenSSH key requires a passphrase', () {
      final d = PemClipboardProbe.classify(_fixture('encrypted_ed25519.pem'));
      expect(d.state, PemClipboardState.unknownPassphrase);
      expect(d.canImport, isTrue);
      expect(d.needsPassphrase, isTrue);
      expect(d.label, contains('chiffrée'));
    });

    test('unencrypted PKCS#1 RSA key is recognised', () {
      final d = PemClipboardProbe.classify(_fixture('rsa_pkcs1.pem'));
      expect(d.state, PemClipboardState.pemPrivateKey);
      expect(d.canImport, isTrue);
      expect(d.pem, contains('-----BEGIN RSA PRIVATE KEY-----'));
    });

    test('legacy encrypted PEM (Proc-Type / DEK-Info) needs a passphrase', () {
      final d = PemClipboardProbe.classify(_fixture('rsa_pkcs1_encrypted.pem'));
      expect(d.state, PemClipboardState.unknownPassphrase);
      expect(d.needsPassphrase, isTrue);
      expect(d.canImport, isTrue);
    });

    test('a PEM pasted inside surrounding text is extracted verbatim', () {
      final pem = _fixture('rsa_pkcs1.pem').trim();
      final d = PemClipboardProbe.classify(
        'Bitwarden — Serveur perso\nlogin: root\n\n$pem\n\nfin de la note',
      );
      expect(d.state, PemClipboardState.pemPrivateKey);
      expect(d.pem, pem);
      expect(d.pem, isNot(contains('Bitwarden')));
    });

    test('public keys and public-key PEM blocks are not importable', () {
      final inline = PemClipboardProbe.classify(
        'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITest admin@phone',
      );
      expect(inline.state, PemClipboardState.publicKey);
      expect(inline.canImport, isFalse);

      final block = PemClipboardProbe.classify(
        '-----BEGIN PUBLIC KEY-----\nMIIBIjANBgkq\n-----END PUBLIC KEY-----',
      );
      expect(block.state, PemClipboardState.publicKey);
      expect(block.canImport, isFalse);
    });

    test('unrelated text is unusable and never throws', () {
      final d = PemClipboardProbe.classify('https://bitwarden.com/help');
      expect(d.state, PemClipboardState.unusable);
      expect(d.canImport, isFalse);
      expect(d.label, contains('Aucune clé'));
    });

    test('a truncated OpenSSH paste still allows an import attempt', () {
      final d = PemClipboardProbe.classify(
        '-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEA\n',
      );
      // No END marker and an undecodable body: the probe must not guess
      // "unencrypted", it falls back to the passphrase-tolerant state.
      expect(d.state, PemClipboardState.unknownPassphrase);
      expect(d.canImport, isTrue);
    });
  });
}
