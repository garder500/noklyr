import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Progress snapshot emitted while downloading the Pyodide WASM runtime.
class PyodideDownloadProgress {
  const PyodideDownloadProgress({
    required this.completedFiles,
    required this.totalFiles,
    required this.currentFile,
    required this.receivedBytes,
  });

  final int completedFiles;
  final int totalFiles;
  final String currentFile;
  final int receivedBytes;
}

/// Snapshot of available offline/native sandbox runtimes on this device.
class SandboxRuntimeStatus {
  const SandboxRuntimeStatus({
    required this.pyodideInstalled,
    required this.pyodideVersion,
    required this.pyodideSizeBytes,
    required this.pyodideDir,
    required this.jsIsolateSupported,
    required this.webViewAvailable,
  });

  final bool pyodideInstalled;
  final String pyodideVersion;
  final int pyodideSizeBytes;
  final String pyodideDir;
  final bool jsIsolateSupported;
  final bool webViewAvailable;
}

/// Manages on-demand local sandbox runtimes (notably Pyodide WASM stored in
/// app support storage so the Play Store AAB stays 0 MB heavier).
class SandboxRuntimeManager {
  SandboxRuntimeManager({
    required this.runtimesRoot,
    http.Client? httpClient,
    MethodChannel? webViewChannel,
    this.pyodideVersion = defaultPyodideVersion,
    String? baseCdnUrl,
    this.requestTimeout = const Duration(seconds: 30),
    this.chunkTimeout = const Duration(seconds: 30),
  })  : _http = httpClient ?? http.Client(),
        _webViewChannel =
            webViewChannel ?? const MethodChannel('com.noklyr.app/webview'),
        _baseCdnUrl = baseCdnUrl ??
            'https://cdn.jsdelivr.net/npm/pyodide@$pyodideVersion/';

  static const String defaultPyodideVersion = '0.26.4';

  static const List<String> pyodideCoreFiles = [
    'pyodide.js',
    'pyodide.asm.js',
    'pyodide.asm.wasm',
    'python_stdlib.zip',
    'pyodide-lock.json',
  ];

  final Directory runtimesRoot;
  final http.Client _http;
  final MethodChannel _webViewChannel;
  final String pyodideVersion;
  final String _baseCdnUrl;
  final Duration requestTimeout;
  final Duration chunkTimeout;

  Directory get pyodideDirectory =>
      Directory(p.join(runtimesRoot.path, 'pyodide-$pyodideVersion'));

  String get baseCdnUrl =>
      _baseCdnUrl.endsWith('/') ? _baseCdnUrl : '$_baseCdnUrl/';

  Directory get packagesRootDirectory =>
      Directory(p.join(runtimesRoot.path, 'packages'));

  Directory get jsPackagesDirectory =>
      Directory(p.join(runtimesRoot.path, 'packages', 'js'));

  File get _manifestFile =>
      File(p.join(pyodideDirectory.path, '.ready.json'));

  /// Validates that [file] exists, is non-empty, matches optional expected
  /// size/digest, and has valid magic bytes or syntax for [fileName].
  static Future<bool> validateCoreFile(
    String fileName,
    File file, {
    int? expectedSize,
    String? expectedSha256,
  }) async {
    if (!await file.exists()) return false;
    final len = await file.length();
    if (len <= 0) return false;
    if (expectedSize != null && len != expectedSize) return false;

    List<int>? fullBytes;
    Future<List<int>> readAll() async =>
        fullBytes ??= await file.readAsBytes();

    if (fileName.endsWith('.wasm')) {
      if (len < 8) return false;
      final header = (await file.openRead(0, 4).toList()).expand((c) => c).toList();
      if (header.length < 4 ||
          header[0] != 0x00 ||
          header[1] != 0x61 ||
          header[2] != 0x73 ||
          header[3] != 0x6D) {
        return false;
      }
    } else if (fileName.endsWith('.zip')) {
      if (len < 4) return false;
      final header = (await file.openRead(0, 2).toList()).expand((c) => c).toList();
      if (header.length < 2 || header[0] != 0x50 || header[1] != 0x4B) {
        return false;
      }
    } else if (fileName.endsWith('.json')) {
      try {
        jsonDecode(utf8.decode(await readAll()));
      } catch (_) {
        return false;
      }
    } else if (fileName.endsWith('.js')) {
      try {
        final headLen = len < 256 ? len : 256;
        final headBytes =
            (await file.openRead(0, headLen).toList()).expand((c) => c).toList();
        final sample = utf8.decode(headBytes, allowMalformed: false).trimLeft().toLowerCase();
        if (sample.isEmpty ||
            sample.startsWith('<html') ||
            sample.startsWith('<!doctype')) {
          return false;
        }
      } catch (_) {
        return false;
      }
    }

    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      final digest = sha256.convert(await readAll()).toString();
      if (digest != expectedSha256) return false;
    }

    return true;
  }

  Future<bool> isPyodideInstalled() async {
    if (!await _manifestFile.exists()) return false;
    final Map<String, dynamic> manifest;
    try {
      final decoded = jsonDecode(await _manifestFile.readAsString());
      if (decoded is! Map<String, dynamic>) return false;
      manifest = decoded;
    } catch (_) {
      return false;
    }
    if (manifest['version']?.toString() != pyodideVersion) return false;
    final filesMeta = manifest['files'] is Map ? manifest['files'] as Map : const {};
    final shaMeta = manifest['sha256'] is Map ? manifest['sha256'] as Map : const {};

    for (final fileName in pyodideCoreFiles) {
      final file = File(p.join(pyodideDirectory.path, fileName));
      final expectedSize = (filesMeta[fileName] as num?)?.toInt();
      final expectedHash = shaMeta[fileName]?.toString();
      final valid = await validateCoreFile(
        fileName,
        file,
        expectedSize: expectedSize,
        expectedSha256: expectedHash,
      );
      if (!valid) return false;
    }
    return true;
  }

  Future<void> _cleanupStaleTempFiles() async {
    if (!await pyodideDirectory.exists()) return;
    await for (final entity in pyodideDirectory.list(followLinks: false)) {
      if (entity is File && p.basename(entity.path).contains('.tmp.')) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  Future<({bool jsIsolateSupported, bool webViewAvailable})>
      queryCapabilities() async {
    if (!Platform.isAndroid) {
      return (jsIsolateSupported: false, webViewAvailable: false);
    }
    try {
      final raw = await _webViewChannel
          .invokeMethod<Map<Object?, Object?>>('sandboxCapabilities');
      return (
        jsIsolateSupported: raw?['jsIsolateSupported'] == true,
        webViewAvailable: raw?['webViewAvailable'] == true,
      );
    } catch (_) {
      return (jsIsolateSupported: false, webViewAvailable: true);
    }
  }

  Future<SandboxRuntimeStatus> status() async {
    final installed = await isPyodideInstalled();
    var totalBytes = 0;
    if (installed && await pyodideDirectory.exists()) {
      for (final fileName in pyodideCoreFiles) {
        final f = File(p.join(pyodideDirectory.path, fileName));
        if (await f.exists()) {
          totalBytes += await f.length();
        }
      }
    }
    final caps = await queryCapabilities();
    return SandboxRuntimeStatus(
      pyodideInstalled: installed,
      pyodideVersion: pyodideVersion,
      pyodideSizeBytes: totalBytes,
      pyodideDir: pyodideDirectory.path,
      jsIsolateSupported: caps.jsIsolateSupported,
      webViewAvailable: caps.webViewAvailable,
    );
  }

  /// Downloads the core Pyodide WASM distribution atomically for offline use.
  /// Resumes cleanly by keeping already-validated files, cleans partial `.tmp`
  /// files on failure/interruption, and verifies integrity before committing.
  Future<SandboxRuntimeStatus> downloadPyodide({
    void Function(PyodideDownloadProgress progress)? onProgress,
    bool forceRedownload = false,
  }) async {
    if (!await pyodideDirectory.exists()) {
      await pyodideDirectory.create(recursive: true);
    }
    if (await _manifestFile.exists()) {
      await _manifestFile.delete();
    }
    await _cleanupStaleTempFiles();

    var receivedBytes = 0;
    final sizes = <String, int>{};
    final digests = <String, String>{};
    final baseNormalized =
        _baseCdnUrl.endsWith('/') ? _baseCdnUrl : '$_baseCdnUrl/';

    for (var i = 0; i < pyodideCoreFiles.length; i++) {
      final fileName = pyodideCoreFiles[i];
      final target = File(p.join(pyodideDirectory.path, fileName));

      if (!forceRedownload && await validateCoreFile(fileName, target)) {
        final existingBytes = await target.readAsBytes();
        sizes[fileName] = existingBytes.length;
        digests[fileName] = sha256.convert(existingBytes).toString();
        receivedBytes += existingBytes.length;
        onProgress?.call(
          PyodideDownloadProgress(
            completedFiles: i + 1,
            totalFiles: pyodideCoreFiles.length,
            currentFile: fileName,
            receivedBytes: receivedBytes,
          ),
        );
        continue;
      }

      final uri = Uri.parse('$baseNormalized$fileName');
      onProgress?.call(
        PyodideDownloadProgress(
          completedFiles: i,
          totalFiles: pyodideCoreFiles.length,
          currentFile: fileName,
          receivedBytes: receivedBytes,
        ),
      );

      final request = http.Request('GET', uri);
      // jsDelivr (et les autres CDN) renvoient `content-length` = taille
      // COMPRESSÉE d'un corps `br`/`gzip` que dart:io décompresse : comparer les
      // octets écrits à cet en-tête déclarait « téléchargement incomplet » sur
      // un fichier parfaitement valide. On demande donc le corps tel quel.
      request.headers['Accept-Encoding'] = 'identity';
      final streamed = await _http.send(request).timeout(requestTimeout);
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        await streamed.stream.drain<void>().catchError((_) {});
        throw HttpException(
          'Échec téléchargement $fileName (HTTP ${streamed.statusCode})',
          uri: uri,
        );
      }

      final tmp = File(
        '${target.path}.tmp.${DateTime.now().microsecondsSinceEpoch}',
      );
      final sink = tmp.openWrite();
      var sinkClosed = false;
      var fileBytes = 0;
      try {
        await for (final chunk
            in streamed.stream.timeout(chunkTimeout)) {
          sink.add(chunk);
          fileBytes += chunk.length;
          receivedBytes += chunk.length;
        }
        await sink.flush();
        await sink.close();
        sinkClosed = true;

        final expectedLen = streamed.contentLength;
        // Un corps encodé (br/gzip) porte une longueur COMPRESSÉE : la
        // comparaison n'a de sens que sur un corps en clair.
        final contentEncoding =
            streamed.headers['content-encoding']?.toLowerCase();
        final lengthIsComparable =
            contentEncoding == null || contentEncoding == 'identity';
        if (lengthIsComparable &&
            expectedLen != null &&
            expectedLen > 0 &&
            fileBytes != expectedLen) {
          throw HttpException(
            'Téléchargement incomplet pour $fileName ($fileBytes / $expectedLen octets).',
            uri: uri,
          );
        }
        if (!await validateCoreFile(fileName, tmp)) {
          throw FormatException(
            'Fichier Pyodide corrompu ou invalide : $fileName',
          );
        }
        await tmp.rename(target.path);
        final writtenBytes = await target.readAsBytes();
        sizes[fileName] = writtenBytes.length;
        digests[fileName] = sha256.convert(writtenBytes).toString();
      } catch (_) {
        if (!sinkClosed) {
          try {
            await sink.close();
          } catch (_) {}
        }
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
        rethrow;
      }

      onProgress?.call(
        PyodideDownloadProgress(
          completedFiles: i + 1,
          totalFiles: pyodideCoreFiles.length,
          currentFile: fileName,
          receivedBytes: receivedBytes,
        ),
      );
    }

    final manifestTmp = File(
      '${_manifestFile.path}.tmp.${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      await manifestTmp.writeAsString(
        jsonEncode({
          'version': pyodideVersion,
          'installed_at': DateTime.now().toUtc().toIso8601String(),
          'total_bytes': receivedBytes,
          'files': sizes,
          'sha256': digests,
        }),
        flush: true,
      );
      await manifestTmp.rename(_manifestFile.path);
    } catch (_) {
      try {
        if (await manifestTmp.exists()) await manifestTmp.delete();
      } catch (_) {}
      rethrow;
    }
    return status();
  }

  Future<void> deletePyodide() async {
    if (await pyodideDirectory.exists()) {
      await pyodideDirectory.delete(recursive: true);
    }
  }
}