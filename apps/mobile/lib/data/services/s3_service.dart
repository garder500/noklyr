import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:noklyr/data/services/s3_sigv4.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:xml/xml.dart';

class S3Exception implements Exception {
  S3Exception(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'S3 HTTP $statusCode: $message';
}

/// Generic S3-compatible client powered by [http.Client] and [S3SigV4Signer].
class S3Service {
  S3Service({
    http.Client? httpClient,
    S3SigV4Signer? signer,
  })  : _http = httpClient ?? http.Client(),
        _signer = signer ?? const S3SigV4Signer();

  final http.Client _http;
  final S3SigV4Signer _signer;

  /// Lists prefixes (folders) and objects under [prefix] using `ListObjectsV2`.
  Future<List<S3ObjectEntry>> listObjects(
    S3Profile profile, {
    String prefix = '',
  }) async {
    final uri = _signer.buildObjectUri(
      profile,
      queryParameters: {
        'delimiter': '/',
        'list-type': '2',
        if (prefix.isNotEmpty) 'prefix': prefix,
      },
    );

    final headers = _signer.signHeaders(
      profile: profile,
      method: 'GET',
      uri: uri,
    );

    final response = await _http.get(uri, headers: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw S3Exception(response.statusCode, _extractXmlError(response.body));
    }

    return parseListObjectsV2Xml(response.body, currentPrefix: prefix);
  }

  /// Downloads raw object bytes via signed `GET Object`.
  Future<Uint8List> getObjectBytes(S3Profile profile, String key) async {
    final uri = _signer.buildObjectUri(profile, objectKey: key);
    final headers = _signer.signHeaders(
      profile: profile,
      method: 'GET',
      uri: uri,
    );

    final response = await _http.get(uri, headers: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw S3Exception(response.statusCode, _extractXmlError(response.body));
    }

    return response.bodyBytes;
  }

  /// Uploads raw bytes via signed `PUT Object`.
  Future<void> putObjectBytes(
    S3Profile profile,
    String key,
    Uint8List bytes, {
    String contentType = 'application/octet-stream',
  }) async {
    final uri = _signer.buildObjectUri(profile, objectKey: key);
    final headers = _signer.signHeaders(
      profile: profile,
      method: 'PUT',
      uri: uri,
      body: bytes,
      contentType: contentType,
    );

    final response = await _http.put(uri, headers: headers, body: bytes);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw S3Exception(response.statusCode, _extractXmlError(response.body));
    }
  }

  /// Deletes an object via signed `DELETE Object`.
  Future<void> deleteObject(S3Profile profile, String key) async {
    final uri = _signer.buildObjectUri(profile, objectKey: key);
    final headers = _signer.signHeaders(
      profile: profile,
      method: 'DELETE',
      uri: uri,
    );

    final response = await _http.delete(uri, headers: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw S3Exception(response.statusCode, _extractXmlError(response.body));
    }
  }

  /// Generates a SigV4 presigned GET URL valid for [expires].
  Uri generatePresignedGetUrl(
    S3Profile profile,
    String key, {
    Duration expires = const Duration(minutes: 15),
  }) {
    return _signer.presignGetUrl(
      profile: profile,
      objectKey: key,
      expires: expires,
    );
  }

  /// Parses an S3 `ListObjectsV2` XML response into sorted folders + files.
  static List<S3ObjectEntry> parseListObjectsV2Xml(
    String xmlBody, {
    String currentPrefix = '',
  }) {
    final doc = XmlDocument.parse(xmlBody);
    final entries = <S3ObjectEntry>[];

    // 1. CommonPrefixes (folders)
    for (final cp in doc.findAllElements('CommonPrefixes')) {
      final rawPrefix = cp.getElement('Prefix')?.innerText ?? '';
      if (rawPrefix.isEmpty || rawPrefix == currentPrefix) continue;
      final displayName = rawPrefix.startsWith(currentPrefix)
          ? rawPrefix.substring(currentPrefix.length)
          : rawPrefix;
      entries.add(
        S3ObjectEntry(
          key: rawPrefix,
          name: displayName,
          isPrefix: true,
        ),
      );
    }

    // 2. Contents (objects)
    for (final item in doc.findAllElements('Contents')) {
      final key = item.getElement('Key')?.innerText ?? '';
      if (key.isEmpty || key == currentPrefix) continue;
      final displayName = key.startsWith(currentPrefix)
          ? key.substring(currentPrefix.length)
          : key;
      if (displayName.isEmpty) continue;

      final size =
          int.tryParse(item.getElement('Size')?.innerText ?? '0') ?? 0;
      final lastMod = DateTime.tryParse(
        item.getElement('LastModified')?.innerText ?? '',
      );
      final etag = item.getElement('ETag')?.innerText.replaceAll('"', '');

      entries.add(
        S3ObjectEntry(
          key: key,
          name: displayName,
          isPrefix: false,
          sizeBytes: size,
          lastModified: lastMod,
          etag: etag,
        ),
      );
    }

    entries.sort((a, b) {
      if (a.isPrefix != b.isPrefix) return a.isPrefix ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return entries;
  }

  static String _extractXmlError(String body) {
    try {
      final doc = XmlDocument.parse(body);
      final code = doc.findAllElements('Code').firstOrNull?.innerText;
      final msg = doc.findAllElements('Message').firstOrNull?.innerText;
      if (code != null && msg != null) return '$code: $msg';
      if (msg != null) return msg;
    } catch (_) {
      // Fallback to raw response snippet.
    }
    final trimmed = body.trim();
    if (trimmed.isEmpty) return 'Request failed';
    return trimmed.length > 160 ? '${trimmed.substring(0, 160)}...' : trimmed;
  }
}
