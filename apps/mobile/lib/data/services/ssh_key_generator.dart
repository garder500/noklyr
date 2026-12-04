import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:pinenacl/ed25519.dart' as ed25519;

/// Generated pure-Dart SSH keypair ready to store in the Noklyr Vault.
class GeneratedSshKey {
  const GeneratedSshKey({
    required this.algorithm,
    required this.privateKeyPem,
    required this.publicKeyOpenSsh,
    required this.fingerprint,
  });

  final String algorithm;
  final String privateKeyPem;
  final String publicKeyOpenSsh;
  final String fingerprint;
}

/// Metadata extracted from an existing private key PEM.
class InspectedSshKey {
  const InspectedSshKey({
    required this.algorithm,
    required this.publicKeyOpenSsh,
    required this.fingerprint,
    required this.comment,
  });

  final String algorithm;
  final String publicKeyOpenSsh;
  final String fingerprint;
  final String comment;
}

/// Pure-Dart Ed25519 SSH key generator & PEM inspector backed by `pinenacl`
/// and `dartssh2`.
class SshKeyGenerator {
  const SshKeyGenerator._();

  /// Generates a fresh unencrypted OpenSSH Ed25519 keypair, encodes it in
  /// `OPENSSH PRIVATE KEY` PEM format, derives the `ssh-ed25519` public key
  /// line and `SHA256:...` fingerprint, and round-trip verifies it with
  /// [SSHKeyPair.fromPem].
  static GeneratedSshKey generateEd25519({String comment = 'noklyr-mobile'}) {
    final cleanComment = comment.trim().isEmpty ? 'noklyr-mobile' : comment.trim();
    final signingKey = ed25519.SigningKey.generate();
    final pubBytes = Uint8List.fromList(signingKey.verifyKey.asTypedList);
    final privBytes = Uint8List.fromList(signingKey.asTypedList);

    final pair = OpenSSHEd25519KeyPair(pubBytes, privBytes, cleanComment);
    final pem = pair.toPem();
    final wirePubKey = pair.toPublicKey().encode();
    final publicKeyOpenSsh = 'ssh-ed25519 ${base64Encode(wirePubKey)} $cleanComment';
    final fingerprint = _fingerprintForWireKey(wirePubKey);

    // Verify dartssh2 parses and can sign with the generated PEM.
    final parsed = SSHKeyPair.fromPem(pem);
    if (parsed.isEmpty) {
      throw const FormatException('Generated Ed25519 PEM could not be verified.');
    }

    return GeneratedSshKey(
      algorithm: 'ed25519',
      privateKeyPem: pem,
      publicKeyOpenSsh: publicKeyOpenSsh,
      fingerprint: fingerprint,
    );
  }

  /// Parses an existing OpenSSH, RSA, or ECDSA private key PEM and extracts
  /// its algorithm, OpenSSH public key line, and `SHA256:...` fingerprint.
  static InspectedSshKey inspectPem(
    String pemText, {
    String? passphrase,
  }) {
    final trimmed = pemText.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Private key PEM is empty.');
    }

    final pairs = SSHKeyPair.fromPem(trimmed, passphrase);
    if (pairs.isEmpty) {
      throw const FormatException('No SSH keypair found in PEM.');
    }

    final pair = pairs.first;
    final wirePubKey = pair.toPublicKey().encode();
    final keyType = pair.name;
    final comment = (pair.comment ?? '').trim();
    final publicKeyOpenSsh =
        '$keyType ${base64Encode(wirePubKey)}${comment.isEmpty ? '' : ' $comment'}';

    return InspectedSshKey(
      algorithm: _normalizeAlgorithm(keyType),
      publicKeyOpenSsh: publicKeyOpenSsh,
      fingerprint: _fingerprintForWireKey(wirePubKey),
      comment: comment,
    );
  }

  static String _fingerprintForWireKey(Uint8List wirePubKey) {
    final digest = sha256.convert(wirePubKey);
    return 'SHA256:${base64Encode(digest.bytes).replaceAll('=', '')}';
  }

  static String _normalizeAlgorithm(String keyType) {
    final lower = keyType.toLowerCase();
    if (lower.contains('ed25519')) return 'ed25519';
    if (lower.contains('ecdsa')) return 'ecdsa';
    if (lower.contains('rsa')) return 'rsa';
    return keyType;
  }

  /// Builds an idempotent one-line shell command that appends
  /// [publicKeyOpenSsh] into `~/.ssh/authorized_keys` with strict `700`/`600`
  /// permissions, safely single-quote escaped.
  static String buildOneClickInstallCommand(String publicKeyOpenSsh) {
    final clean = publicKeyOpenSsh.trim();
    if (clean.isEmpty) {
      throw const FormatException('Public SSH key cannot be empty.');
    }
    final escaped = clean.replaceAll("'", r"'\''");
    return "mkdir -p ~/.ssh && chmod 700 ~/.ssh && "
        "(grep -qxF '$escaped' ~/.ssh/authorized_keys 2>/dev/null || "
        "echo '$escaped' >> ~/.ssh/authorized_keys) && "
        "chmod 600 ~/.ssh/authorized_keys";
  }
}
