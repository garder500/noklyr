import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Pure AWS Signature Version 4 (SigV4) signer for S3-compatible object storage
/// (AWS S3, Cloudflare R2, MinIO, OVH, Scaleway).
class S3SigV4Signer {
  const S3SigV4Signer();

  static const _service = 's3';
  static const _algorithm = 'AWS4-HMAC-SHA256';

  /// Builds the root service [Uri] (no bucket path/subdomain), used for
  /// account-level calls such as `ListAllMyBuckets` (`GET /`).
  Uri buildServiceUri(
    S3Profile profile, {
    Map<String, String> queryParameters = const {},
  }) {
    final rawEndpoint = profile.endpoint.trim().replaceAll(RegExp(r'/+$'), '');
    final base = Uri.parse(
      rawEndpoint.contains('://') ? rawEndpoint : 'https://$rawEndpoint',
    );
    final canonicalQuery = _buildCanonicalQueryString(queryParameters);
    final portPart = base.hasPort ? ':${base.port}' : '';
    final queryPart = canonicalQuery.isEmpty ? '' : '?$canonicalQuery';
    return Uri.parse('${base.scheme}://${base.host}$portPart/$queryPart');
  }

  /// Builds the target request [Uri] using either path-style or virtual-host style.
  Uri buildObjectUri(
    S3Profile profile, {
    String? bucketOverride,
    String? objectKey,
    Map<String, String> queryParameters = const {},
  }) {
    final effectiveBucket = (bucketOverride ?? profile.bucket).trim();
    if (effectiveBucket.isEmpty) {
      throw ArgumentError('S3 bucket name is required for object operations');
    }

    final rawEndpoint = profile.endpoint.trim().replaceAll(RegExp(r'/+$'), '');
    final base = Uri.parse(
      rawEndpoint.contains('://') ? rawEndpoint : 'https://$rawEndpoint',
    );

    final encodedKey = (objectKey == null || objectKey.isEmpty)
        ? ''
        : objectKey.split('/').map(_awsUriEncode).join('/');

    late final String host;
    late final String path;
    if (profile.pathStyle) {
      host = base.host;
      final bucketSeg = _awsUriEncode(effectiveBucket);
      path = encodedKey.isEmpty ? '/$bucketSeg' : '/$bucketSeg/$encodedKey';
    } else {
      host = '$effectiveBucket.${base.host}';
      path = encodedKey.isEmpty ? '/' : '/$encodedKey';
    }

    final canonicalQuery = _buildCanonicalQueryString(queryParameters);
    final portPart = base.hasPort ? ':${base.port}' : '';
    final queryPart = canonicalQuery.isEmpty ? '' : '?$canonicalQuery';
    return Uri.parse('${base.scheme}://$host$portPart$path$queryPart');
  }

  /// Returns the signed HTTP headers (`Host`, `x-amz-date`, `x-amz-content-sha256`,
  /// `Authorization`, and optional `Content-Type`).
  Map<String, String> signHeaders({
    required S3Profile profile,
    required String method,
    required Uri uri,
    Uint8List? body,
    String? contentType,
    DateTime? nowUtc,
  }) {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final amzDate = _formatAmzDate(now);
    final dateStamp = amzDate.substring(0, 8);

    final payloadHash = sha256.convert(body ?? const <int>[]).toString();
    final hostHeader = _hostHeader(uri);

    final headersToSign = <String, String>{
      'host': hostHeader,
      'x-amz-content-sha256': payloadHash,
      'x-amz-date': amzDate,
      if (contentType != null && contentType.isNotEmpty)
        'content-type': contentType,
    };

    final sortedKeys = headersToSign.keys.toList()..sort();
    final canonicalHeaders =
        sortedKeys.map((k) => '$k:${headersToSign[k]!.trim()}\n').join();
    final signedHeaders = sortedKeys.join(';');

    final canonicalUri = uri.path.isEmpty ? '/' : uri.path;
    final canonicalQuery = _buildCanonicalQueryString(uri.queryParameters);

    final canonicalRequest = [
      method.toUpperCase(),
      canonicalUri,
      canonicalQuery,
      canonicalHeaders,
      signedHeaders,
      payloadHash,
    ].join('\n');

    final credentialScope =
        '$dateStamp/${profile.region}/$_service/aws4_request';
    final stringToSign = [
      _algorithm,
      amzDate,
      credentialScope,
      sha256.convert(utf8.encode(canonicalRequest)).toString(),
    ].join('\n');

    final signingKey = _deriveSigningKey(
      profile.secretAccessKey,
      dateStamp,
      profile.region,
    );
    final signature =
        Hmac(sha256, signingKey).convert(utf8.encode(stringToSign)).toString();

    final authorization =
        '$_algorithm Credential=${profile.accessKeyId}/$credentialScope, '
        'SignedHeaders=$signedHeaders, Signature=$signature';

    return {
      'Host': hostHeader,
      'x-amz-date': amzDate,
      'x-amz-content-sha256': payloadHash,
      if (contentType != null && contentType.isNotEmpty)
        'Content-Type': contentType,
      'Authorization': authorization,
    };
  }

  /// Generates a SigV4 query-string presigned GET URL valid for [expires].
  Uri presignGetUrl({
    required S3Profile profile,
    String? bucketOverride,
    required String objectKey,
    Duration expires = const Duration(minutes: 15),
    DateTime? nowUtc,
  }) {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final amzDate = _formatAmzDate(now);
    final dateStamp = amzDate.substring(0, 8);
    final credentialScope =
        '$dateStamp/${profile.region}/$_service/aws4_request';

    final baseUri = buildObjectUri(
      profile,
      bucketOverride: bucketOverride,
      objectKey: objectKey,
    );
    final hostHeader = _hostHeader(baseUri);

    final queryParams = <String, String>{
      'X-Amz-Algorithm': _algorithm,
      'X-Amz-Credential': '${profile.accessKeyId}/$credentialScope',
      'X-Amz-Date': amzDate,
      'X-Amz-Expires': expires.inSeconds.clamp(1, 604800).toString(),
      'X-Amz-SignedHeaders': 'host',
    };

    final canonicalQuery = _buildCanonicalQueryString(queryParams);
    final canonicalUri = baseUri.path.isEmpty ? '/' : baseUri.path;

    final canonicalRequest = [
      'GET',
      canonicalUri,
      canonicalQuery,
      'host:$hostHeader\n',
      'host',
      'UNSIGNED-PAYLOAD',
    ].join('\n');

    final stringToSign = [
      _algorithm,
      amzDate,
      credentialScope,
      sha256.convert(utf8.encode(canonicalRequest)).toString(),
    ].join('\n');

    final signingKey = _deriveSigningKey(
      profile.secretAccessKey,
      dateStamp,
      profile.region,
    );
    final signature =
        Hmac(sha256, signingKey).convert(utf8.encode(stringToSign)).toString();

    final portPart = baseUri.hasPort ? ':${baseUri.port}' : '';
    return Uri.parse(
      '${baseUri.scheme}://${baseUri.host}$portPart$canonicalUri?$canonicalQuery&X-Amz-Signature=$signature',
    );
  }

  static List<int> _deriveSigningKey(
    String secretKey,
    String dateStamp,
    String region,
  ) {
    final kDate = Hmac(sha256, utf8.encode('AWS4$secretKey'))
        .convert(utf8.encode(dateStamp))
        .bytes;
    final kRegion = Hmac(sha256, kDate).convert(utf8.encode(region)).bytes;
    final kService = Hmac(sha256, kRegion).convert(utf8.encode(_service)).bytes;
    return Hmac(sha256, kService).convert(utf8.encode('aws4_request')).bytes;
  }

  static String _hostHeader(Uri uri) {
    if (!uri.hasPort) return uri.host;
    if ((uri.scheme == 'https' && uri.port == 443) ||
        (uri.scheme == 'http' && uri.port == 80)) {
      return uri.host;
    }
    return '${uri.host}:${uri.port}';
  }

  static String _formatAmzDate(DateTime utc) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${utc.year}${two(utc.month)}${two(utc.day)}'
        'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
  }

  static String _buildCanonicalQueryString(Map<String, String> params) {
    if (params.isEmpty) return '';
    final encoded = params.entries
        .map((e) => MapEntry(_awsUriEncode(e.key), _awsUriEncode(e.value)))
        .toList()
      ..sort((a, b) {
        final cmp = a.key.compareTo(b.key);
        return cmp != 0 ? cmp : a.value.compareTo(b.value);
      });
    return encoded.map((e) => '${e.key}=${e.value}').join('&');
  }

  /// RFC 3986 URI encoding required by AWS SigV4 (unreserved: A-Z a-z 0-9 - _ . ~).
  static String _awsUriEncode(String input) {
    final bytes = utf8.encode(input);
    final buf = StringBuffer();
    for (final b in bytes) {
      final isUnreserved = (b >= 0x41 && b <= 0x5A) ||
          (b >= 0x61 && b <= 0x7A) ||
          (b >= 0x30 && b <= 0x39) ||
          b == 0x2D || // -
          b == 0x5F || // _
          b == 0x2E || // .
          b == 0x7E; // ~
      if (isUnreserved) {
        buf.writeCharCode(b);
      } else {
        buf.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return buf.toString();
  }
}
