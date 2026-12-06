import 'dart:async';
import 'dart:convert';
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
    this.timeout = const Duration(seconds: 20),
  })  : _http = httpClient ?? http.Client(),
        _signer = signer ?? const S3SigV4Signer();

  final http.Client _http;
  final S3SigV4Signer _signer;
  final Duration timeout;

  /// Discovers all buckets accessible by [profile]'s credentials via `ListAllMyBuckets`.
  Future<List<S3BucketInfo>> listBuckets(S3Profile profile) async {
    final uri = _signer.buildServiceUri(profile);
    final headers = _signer.signHeaders(
      profile: profile,
      method: 'GET',
      uri: uri,
    );

    final response = await _http.get(uri, headers: headers).timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw S3Exception(response.statusCode, _extractXmlError(response.body));
    }

    return parseListBucketsXml(response.body);
  }

  /// Creates a new bucket via `PUT /{bucket}`.
  Future<void> createBucket(S3Profile profile, String bucketName) async {
    final cleanBucket = bucketName.trim();
    if (cleanBucket.isEmpty) {
      throw ArgumentError('Bucket name cannot be empty');
    }
    final uri = _signer.buildObjectUri(profile, bucketOverride: cleanBucket);
    final region = profile.region.trim();
    final needsLocation =
        region.isNotEmpty &&
        region != 'us-east-1' &&
        region.toLowerCase() != 'auto' &&
        profile.provider != S3ProviderPreset.r2 &&
        profile.provider != S3ProviderPreset.minio;
    final escapedRegion = region
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    final body = needsLocation
        ? Uint8List.fromList(
            utf8.encode(
              '<CreateBucketConfiguration xmlns="http://s3.amazonaws.com/doc/2006-03-01/">'
              '<LocationConstraint>$escapedRegion</LocationConstraint>'
              '</CreateBucketConfiguration>',
            ),
          )
        : Uint8List(0);

    final headers = _signer.signHeaders(
      profile: profile,
      method: 'PUT',
      uri: uri,
      body: body,
      contentType: needsLocation ? 'application/xml' : null,
    );

    final response = await _http
        .put(uri, headers: headers, body: body)
        .timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw S3Exception(response.statusCode, _extractXmlError(response.body));
    }
  }

  /// Creates an empty folder marker (`folderPrefix/`) inside [bucket] (or `profile.bucket`).
  Future<void> createFolder(
    S3Profile profile,
    String folderPrefix, {
    String? bucket,
  }) {
    final clean = folderPrefix.trim().replaceAll(RegExp(r'^/+'), '');
    final key = clean.endsWith('/') ? clean : '$clean/';
    return putObjectBytes(
      profile,
      key,
      Uint8List(0),
      bucket: bucket,
      contentType: 'application/x-directory',
    );
  }

  /// Lists prefixes (folders) and objects under [prefix] with continuation support.
  Future<S3ListObjectsPage> listObjectsPage(
    S3Profile profile, {
    String? bucket,
    String prefix = '',
    String? continuationToken,
    int maxKeys = 200,
  }) async {
    final uri = _signer.buildObjectUri(
      profile,
      bucketOverride: bucket,
      queryParameters: {
        'delimiter': '/',
        'list-type': '2',
        'max-keys': maxKeys.clamp(1, 1000).toString(),
        if (prefix.isNotEmpty) 'prefix': prefix,
        if (continuationToken != null && continuationToken.isNotEmpty)
          'continuation-token': continuationToken,
      },
    );

    final headers = _signer.signHeaders(
      profile: profile,
      method: 'GET',
      uri: uri,
    );

    final response = await _http.get(uri, headers: headers).timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw S3Exception(response.statusCode, _extractXmlError(response.body));
    }

    return parseListObjectsV2PageXml(response.body, currentPrefix: prefix);
  }

  /// Lists prefixes (folders) and objects under [prefix] using `ListObjectsV2`.
  Future<List<S3ObjectEntry>> listObjects(
    S3Profile profile, {
    String? bucket,
    String prefix = '',
  }) async {
    final page = await listObjectsPage(profile, bucket: bucket, prefix: prefix);
    return page.entries;
  }

  /// Downloads raw object bytes via signed `GET Object`, enforcing [maxBytes]
  /// incrementally when set so multi-MB binaries never exhaust memory.
  Future<Uint8List> getObjectBytes(
    S3Profile profile,
    String key, {
    String? bucket,
    int? maxBytes,
  }) async {
    final uri = _signer.buildObjectUri(
      profile,
      bucketOverride: bucket,
      objectKey: key,
    );
    final headers = _signer.signHeaders(
      profile: profile,
      method: 'GET',
      uri: uri,
    );

    if (maxBytes == null) {
      final response = await _http.get(uri, headers: headers).timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw S3Exception(response.statusCode, _extractXmlError(response.body));
      }
      return response.bodyBytes;
    }

    final req = http.Request('GET', uri)..headers.addAll(headers);
    final streamed = await _http.send(req).timeout(timeout);
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      final errResp = await http.Response.fromStream(streamed).timeout(timeout);
      throw S3Exception(errResp.statusCode, _extractXmlError(errResp.body));
    }

    final contentLength = streamed.contentLength;
    if (contentLength != null && contentLength > maxBytes) {
      final sub = streamed.stream.listen((_) {});
      await sub.cancel();
      throw S3Exception(
        413,
        'S3 object exceeds max readable size ($contentLength bytes > $maxBytes bytes).',
      );
    }

    final builder = BytesBuilder(copy: false);
    final deadline = DateTime.now().add(timeout);
    final completer = Completer<Uint8List>();
    late StreamSubscription<List<int>> sub;
    sub = streamed.stream.listen(
      (chunk) {
        if (builder.length + chunk.length > maxBytes) {
          unawaited(sub.cancel());
          if (!completer.isCompleted) {
            completer.completeError(
              S3Exception(
                413,
                'S3 object exceeds max readable size (> $maxBytes bytes).',
              ),
            );
          }
          return;
        }
        builder.add(chunk);
        if (DateTime.now().isAfter(deadline)) {
          unawaited(sub.cancel());
          if (!completer.isCompleted) {
            completer.completeError(
              TimeoutException('S3 stream timed out after ${timeout.inSeconds}s'),
            );
          }
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!completer.isCompleted) completer.completeError(error, stack);
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete(builder.takeBytes());
      },
      cancelOnError: true,
    );

    return completer.future.timeout(
      timeout,
      onTimeout: () async {
        await sub.cancel();
        throw TimeoutException('S3 stream timed out after ${timeout.inSeconds}s');
      },
    );
  }

  /// Uploads raw bytes via signed `PUT Object`.
  Future<void> putObjectBytes(
    S3Profile profile,
    String key,
    Uint8List bytes, {
    String? bucket,
    String contentType = 'application/octet-stream',
  }) async {
    final uri = _signer.buildObjectUri(
      profile,
      bucketOverride: bucket,
      objectKey: key,
    );
    final headers = _signer.signHeaders(
      profile: profile,
      method: 'PUT',
      uri: uri,
      body: bytes,
      contentType: contentType,
    );

    final response = await _http
        .put(uri, headers: headers, body: bytes)
        .timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw S3Exception(response.statusCode, _extractXmlError(response.body));
    }
  }

  /// Deletes an object via signed `DELETE Object`.
  Future<void> deleteObject(
    S3Profile profile,
    String key, {
    String? bucket,
  }) async {
    final uri = _signer.buildObjectUri(
      profile,
      bucketOverride: bucket,
      objectKey: key,
    );
    final headers = _signer.signHeaders(
      profile: profile,
      method: 'DELETE',
      uri: uri,
    );

    final response = await _http.delete(uri, headers: headers).timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw S3Exception(response.statusCode, _extractXmlError(response.body));
    }
  }

  /// Generates a SigV4 presigned GET URL valid for [expires].
  Uri generatePresignedGetUrl(
    S3Profile profile,
    String key, {
    String? bucket,
    Duration expires = const Duration(minutes: 15),
  }) {
    return _signer.presignGetUrl(
      profile: profile,
      bucketOverride: bucket,
      objectKey: key,
      expires: expires,
    );
  }

  /// Parses an S3 `ListAllMyBuckets` XML response sorted alphabetically.
  static List<S3BucketInfo> parseListBucketsXml(String xmlBody) {
    final doc = XmlDocument.parse(xmlBody);
    final buckets = <S3BucketInfo>[];
    for (final b in doc.findAllElements('Bucket')) {
      final name = b.getElement('Name')?.innerText.trim() ?? '';
      if (name.isEmpty) continue;
      final createdRaw = b.getElement('CreationDate')?.innerText.trim() ?? '';
      buckets.add(
        S3BucketInfo(
          name: name,
          creationDate: createdRaw.isEmpty ? null : DateTime.tryParse(createdRaw),
        ),
      );
    }
    buckets.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return buckets;
  }

  /// Parses an S3 `ListObjectsV2` XML response including pagination metadata.
  static S3ListObjectsPage parseListObjectsV2PageXml(
    String xmlBody, {
    String currentPrefix = '',
  }) {
    final doc = XmlDocument.parse(xmlBody);
    final isTruncatedText = doc
        .findAllElements('IsTruncated')
        .firstOrNull
        ?.innerText
        .trim()
        .toLowerCase();
    final isTruncated = isTruncatedText == 'true';
    final rawNextToken = doc
        .findAllElements('NextContinuationToken')
        .firstOrNull
        ?.innerText
        .trim();
    final nextToken = (rawNextToken == null || rawNextToken.isEmpty)
        ? null
        : rawNextToken;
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

    return S3ListObjectsPage(
      entries: entries,
      isTruncated: isTruncated,
      nextContinuationToken: isTruncated ? nextToken : null,
    );
  }

  /// Parses an S3 `ListObjectsV2` XML response into sorted folders + files.
  static List<S3ObjectEntry> parseListObjectsV2Xml(
    String xmlBody, {
    String currentPrefix = '',
  }) =>
      parseListObjectsV2PageXml(xmlBody, currentPrefix: currentPrefix).entries;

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
