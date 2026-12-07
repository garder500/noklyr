import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:pinenacl/x25519.dart';
import 'package:uuid/uuid.dart';

/// Parsed components of a `noklyr://pair?v=1&ep=...&pk=...&tok=...` URI.
class ParsedPairingUri {
  const ParsedPairingUri({
    required this.version,
    required this.endpoint,
    required this.serverPublicKeyB64,
    required this.tokenB64,
  });

  final int version;
  final String endpoint;
  final String serverPublicKeyB64;
  final String tokenB64;

  static ParsedPairingUri parse(String raw) {
    final uri = Uri.parse(raw.trim());
    if (uri.scheme != 'noklyr' || uri.host != 'pair') {
      throw const FormatException('Expected noklyr://pair?... URI');
    }
    final params = uri.queryParameters;
    final ep = params['ep'];
    final pk = params['pk'];
    final tok = params['tok'];
    final v = int.tryParse(params['v'] ?? '1') ?? 1;

    if (ep == null || ep.isEmpty || pk == null || pk.isEmpty || tok == null || tok.isEmpty) {
      // Le schéma `noklyr://pair` sert à DEUX appairages : nœud MCP chiffré
      // (`v/ep/pk/tok`) et compagnon PC (`h/p/t`). Un lien de compagnon collé
      // ici ne doit pas produire un FormatException anglais incompréhensible.
      final isCompanion =
          (params['h'] ?? '').isNotEmpty && (params['t'] ?? '').isNotEmpty;
      throw FormatException(
        isCompanion
            ? "C'est un lien de compagnon PC (noklyr://pair?h=…&p=…&t=…) : "
                  'utilise Infra › Companion › « Appairer ». Cet écran-ci '
                  'attend un lien de nœud MCP (noklyr://pair?v=1&ep=…&pk=…&tok=…).'
            : 'Lien d’appairage incomplet : il doit contenir ep, pk et tok '
                  '(lien fourni par le relais MCP).',
      );
    }

    return ParsedPairingUri(
      version: v,
      endpoint: ep.replaceAll(RegExp(r'/+$'), ''),
      serverPublicKeyB64: pk,
      tokenB64: tok,
    );
  }
}

/// Wire-compatible E2E encrypted Pairing & Sync client for `server/noklyr-mcp`
/// using NaCl `crypto_box` (`X25519` + `XSalsa20-Poly1305`, 24-byte nonce).
class McpSyncService {
  McpSyncService({
    http.Client? httpClient,
    Uuid? uuid,
  })  : _http = httpClient ?? http.Client(),
        _uuid = uuid ?? const Uuid();

  final http.Client _http;
  final Uuid _uuid;

  /// Generates a fresh 32-byte X25519 device private key encoded as base64url (no padding).
  String generateDevicePrivateKeyB64() {
    final sk = PrivateKey.generate();
    return _b64UrlEncode(sk.asTypedList);
  }

  /// Computes the short SHA-256 fingerprint matching Rust `public_key_fingerprint`.
  static String fingerprintForPublicKeyB64(String publicKeyB64) {
    final bytes = _b64UrlDecode(publicKeyB64);
    final digest = sha256.convert(bytes);
    final b64 = _b64UrlEncode(digest.bytes);
    return 'SHA256:${b64.substring(0, 16)}';
  }

  /// Encrypts [plaintext] into a `SyncEnvelope` JSON map compatible with Rust `crypto_box::SalsaBox`.
  Map<String, dynamic> encryptEnvelope({
    required String senderPrivateKeyB64,
    required String recipientPublicKeyB64,
    required List<int> plaintext,
  }) {
    final senderSk = PrivateKey(Uint8List.fromList(_b64UrlDecode(senderPrivateKeyB64)));
    final recipientPk = PublicKey(Uint8List.fromList(_b64UrlDecode(recipientPublicKeyB64)));
    final box = Box(myPrivateKey: senderSk, theirPublicKey: recipientPk);

    final encrypted = box.encrypt(Uint8List.fromList(plaintext));
    return {
      'version': 1,
      'sender_pk': _b64UrlEncode(senderSk.publicKey.asTypedList),
      'nonce': _b64UrlEncode(encrypted.nonce.asTypedList),
      'ciphertext': _b64UrlEncode(encrypted.cipherText.asTypedList),
    };
  }

  /// Completes QR/URI pairing against `POST /pair` on `noklyr-mcp`.
  Future<({String devicePrivateKeyB64, String fingerprint})> pairWithNode({
    required ParsedPairingUri pairing,
    String deviceName = 'Noklyr Android',
  }) async {
    final deviceSkB64 = generateDevicePrivateKeyB64();
    final payload = utf8.encode(
      jsonEncode({
        'pairing_token': pairing.tokenB64,
        'device_name': deviceName,
      }),
    );

    final envelope = encryptEnvelope(
      senderPrivateKeyB64: deviceSkB64,
      recipientPublicKeyB64: pairing.serverPublicKeyB64,
      plaintext: payload,
    );

    final uri = Uri.parse('${pairing.endpoint}/pair');
    final resp = await _http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(envelope),
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Pairing failed (HTTP ${resp.statusCode}): ${resp.body}');
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final fp = (decoded['fingerprint'] as String?) ??
        fingerprintForPublicKeyB64(pairing.serverPublicKeyB64);

    return (devicePrivateKeyB64: deviceSkB64, fingerprint: fp);
  }

  /// Pushes all opt-in (`shareWithMcp == true`) SSH & S3 profiles E2E-encrypted to `POST /sync`.
  Future<({int sshCount, int s3Count})> syncOptInProfiles({
    required McpPeer peer,
    required List<SshNode> sshNodes,
    required Map<String, SshKeyRecord> keysById,
    required List<S3Profile> s3Profiles,
  }) async {
    final sharedSsh = sshNodes.where((n) => n.shareWithMcp).toList();
    final sharedS3 = s3Profiles.where((p) => p.shareWithMcp).toList();

    final payloadMap = {
      'sync_id': _uuid.v4(),
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'ssh_profiles': sharedSsh
          .map(
            (n) => {
              'id': n.id,
              'label': n.label,
              'host': n.host,
              'port': n.port,
              'username': n.username,
              'auth_kind': n.authKind.name,
              'private_key_pem':
                  n.sshKeyId == null ? null : keysById[n.sshKeyId]?.privateKeyPem,
              'policies': {
                'ssh.exec_readonly': n.mcpReadonlyPolicy.name,
                'ssh.exec': n.mcpExecPolicy.name,
              },
            },
          )
          .toList(),
      's3_profiles': sharedS3
          .map(
            (p) => {
              'id': p.id,
              'label': p.label,
              'endpoint': p.endpoint,
              'region': p.region,
              'bucket': p.bucket,
              'access_key_id': p.accessKeyId,
              'secret_access_key': p.secretAccessKey,
              'path_style': p.pathStyle,
              'policies': {
                's3.list': p.mcpListPolicy.name,
                's3.get': p.mcpGetPolicy.name,
                's3.put': p.mcpPutPolicy.name,
                's3.delete': p.mcpDeletePolicy.name,
              },
            },
          )
          .toList(),
    };

    final envelope = encryptEnvelope(
      senderPrivateKeyB64: peer.devicePrivateKeyB64,
      recipientPublicKeyB64: peer.serverPublicKeyB64,
      plaintext: utf8.encode(jsonEncode(payloadMap)),
    );

    final uri = Uri.parse('${peer.endpoint}/sync');
    final resp = await _http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(envelope),
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Sync failed (HTTP ${resp.statusCode}): ${resp.body}');
    }

    return (sshCount: sharedSsh.length, s3Count: sharedS3.length);
  }

  static String _b64UrlEncode(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');

  static List<int> _b64UrlDecode(String raw) {
    final normalized = base64Url.normalize(raw);
    return base64Url.decode(normalized);
  }
}
