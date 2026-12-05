import 'dart:convert';
import 'dart:typed_data';

/// What the clipboard currently holds, as far as SSH key import is concerned.
enum PemClipboardState {
  /// Nothing (or only whitespace) in the clipboard.
  empty,

  /// `-----BEGIN OPENSSH PRIVATE KEY-----` with an unencrypted body.
  openSshPrivateKey,

  /// Legacy / PKCS#8 private key PEM (RSA, EC, DSA) without a cipher header.
  pemPrivateKey,

  /// A private key that is encrypted, or whose encryption cannot be proven
  /// (unknown OpenSSH cipher header, unparsable body). Import is still allowed:
  /// the actual import attempt decides, and the passphrase field is offered.
  unknownPassphrase,

  /// A public key (or a public-key PEM block) — cannot be imported.
  publicKey,

  /// Some text, but nothing that looks like an SSH key.
  unusable,
}

/// Result of [PemClipboardProbe.classify].
class PemClipboardDetection {
  const PemClipboardDetection({
    required this.state,
    required this.label,
    required this.detail,
    this.pem = '',
  });

  final PemClipboardState state;

  /// Short French status label shown in the import sheet.
  final String label;

  /// One-line French explanation of what to do next.
  final String detail;

  /// The PEM block extracted from the clipboard (empty when nothing usable).
  final String pem;

  /// Whether the text can be handed to the key importer.
  bool get canImport =>
      state == PemClipboardState.openSshPrivateKey ||
      state == PemClipboardState.pemPrivateKey ||
      state == PemClipboardState.unknownPassphrase;

  /// Whether the user most likely needs to fill the passphrase field.
  bool get needsPassphrase => state == PemClipboardState.unknownPassphrase;
}

/// Pure, testable classification of clipboard text for the Bitwarden key import
/// flow. No Flutter / platform dependency: callers read the clipboard, this
/// class only reasons about the string.
class PemClipboardProbe {
  const PemClipboardProbe._();

  static const _publicKeyPrefixes = <String>[
    'ssh-ed25519 AAAA',
    'ssh-rsa AAAA',
    'ecdsa-sha2-',
    'sk-ssh-ed25519',
    'sk-ecdsa-sha2-',
  ];

  /// Classifies [raw] clipboard text. Never throws.
  static PemClipboardDetection classify(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) {
      return const PemClipboardDetection(
        state: PemClipboardState.empty,
        label: 'Presse-papiers vide',
        detail:
            'Copiez la clé privée depuis Bitwarden, puis revenez ici pour la coller.',
      );
    }

    if (_hasBlock(text, 'OPENSSH PRIVATE KEY')) {
      return _classifyOpenSsh(text);
    }
    if (_hasBlock(text, 'ENCRYPTED PRIVATE KEY')) {
      return PemClipboardDetection(
        state: PemClipboardState.unknownPassphrase,
        label: 'Clé privée chiffrée détectée',
        detail: 'PKCS#8 chiffré : saisissez la passphrase pour importer.',
        pem: _block(text, 'ENCRYPTED PRIVATE KEY') ?? text,
      );
    }
    for (final header in const ['RSA PRIVATE KEY', 'EC PRIVATE KEY', 'DSA PRIVATE KEY']) {
      if (_hasBlock(text, header)) {
        final encrypted = _hasLegacyCipherHeaders(text);
        return PemClipboardDetection(
          state: encrypted
              ? PemClipboardState.unknownPassphrase
              : PemClipboardState.pemPrivateKey,
          label: encrypted
              ? 'Clé $header chiffrée détectée'
              : 'Clé privée PEM ($header) détectée',
          detail: encrypted
              ? 'Clé PEM protégée par passphrase : saisissez-la pour importer.'
              : 'Clé PEM non chiffrée : le champ passphrase peut rester vide.',
          pem: _block(text, header) ?? text,
        );
      }
    }
    if (_hasBlock(text, 'PRIVATE KEY')) {
      return PemClipboardDetection(
        state: PemClipboardState.pemPrivateKey,
        label: 'Clé privée PEM détectée',
        detail: 'Clé PKCS#8 non chiffrée : le champ passphrase peut rester vide.',
        pem: _block(text, 'PRIVATE KEY') ?? text,
      );
    }

    if (_looksLikePublicKey(text)) {
      return const PemClipboardDetection(
        state: PemClipboardState.publicKey,
        label: 'Clé publique détectée',
        detail:
            'Une clé publique ne permet pas de se connecter : copiez la clé privée depuis Bitwarden.',
      );
    }

    return const PemClipboardDetection(
      state: PemClipboardState.unusable,
      label: 'Aucune clé SSH dans le presse-papiers',
      detail:
          'Le texte copié n’est pas une clé privée. Ouvrez Bitwarden, copiez la clé (⋯ → Copier), puis collez-la ci-dessous.',
    );
  }

  static PemClipboardDetection _classifyOpenSsh(String text) {
    final block = _block(text, 'OPENSSH PRIVATE KEY') ?? text;
    final cipher = _openSshCipherName(block);
    if (cipher == null) {
      return PemClipboardDetection(
        state: PemClipboardState.unknownPassphrase,
        label: 'Clé privée OpenSSH détectée',
        detail:
            'Chiffrement indéterminé : essayez l’import, puis renseignez la passphrase si elle est demandée.',
        pem: block,
      );
    }
    if (cipher == 'none') {
      return PemClipboardDetection(
        state: PemClipboardState.openSshPrivateKey,
        label: 'Clé privée OpenSSH détectée',
        detail: 'Clé OpenSSH non chiffrée : le champ passphrase peut rester vide.',
        pem: block,
      );
    }
    return PemClipboardDetection(
      state: PemClipboardState.unknownPassphrase,
      label: 'Clé privée OpenSSH chiffrée détectée',
      detail:
          'Chiffrement « $cipher » : l’import échouera sans la passphrase, saisissez-la ci-dessous.',
      pem: block,
    );
  }

  static bool _hasBlock(String text, String header) =>
      text.contains('-----BEGIN $header-----');

  /// Extracts `-----BEGIN <header>----- … -----END <header>-----`, keeping the
  /// armouring intact. Returns null when the block is not terminated.
  static String? _block(String text, String header) {
    final begin = text.indexOf('-----BEGIN $header-----');
    if (begin < 0) return null;
    final end = text.indexOf('-----END $header-----', begin);
    if (end < 0) return null;
    return text.substring(begin, end + '-----END $header-----'.length).trim();
  }

  static bool _hasLegacyCipherHeaders(String text) =>
      text.contains('Proc-Type: 4,ENCRYPTED') ||
      text.contains('DEK-Info:');

  static bool _looksLikePublicKey(String text) {
    if (_hasBlock(text, 'PUBLIC KEY') ||
        _hasBlock(text, 'RSA PUBLIC KEY') ||
        _hasBlock(text, 'OPENSSH PUBLIC KEY')) {
      return true;
    }
    return _publicKeyPrefixes.any(text.contains);
  }

  /// Reads the OpenSSH key-format header:
  /// `"openssh-key-v1\0" <uint32 len> <ciphername> …`. Returns `'none'` for
  /// unencrypted keys, the cipher name for encrypted ones, and null when the
  /// body cannot be decoded (for instance a truncated paste).
  static String? _openSshCipherName(String pem) {
    final body = pem
        .split('\n')
        .where((line) => !line.trim().startsWith('-----'))
        .join()
        .replaceAll(RegExp(r'\s'), '');
    if (body.isEmpty) return null;
    try {
      final bytes = Uint8List.fromList(base64.decode(body));
      final magic = ascii.encode('openssh-key-v1\u0000');
      if (bytes.length < magic.length + 4) return null;
      for (var i = 0; i < magic.length; i++) {
        if (bytes[i] != magic[i]) return null;
      }
      final cipherLength = ByteData.sublistView(
        bytes,
        magic.length,
        magic.length + 4,
      ).getUint32(0, Endian.big);
      if (cipherLength == 0 || cipherLength > 64) return null;
      final start = magic.length + 4;
      if (start + cipherLength > bytes.length) return null;
      return ascii.decode(bytes.sublist(start, start + cipherLength));
    } catch (_) {
      return null;
    }
  }
}
