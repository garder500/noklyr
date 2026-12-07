import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:path/path.dart' as p;

/// Supported offline sandbox package ecosystems.
enum PackageEcosystem {
  python,
  js;

  static PackageEcosystem? fromName(Object? raw) {
    final v = raw?.toString().trim().toLowerCase();
    return switch (v) {
      'python' || 'py' || 'pyodide' || 'pypi' => PackageEcosystem.python,
      'js' || 'javascript' || 'wasm' || 'esm' || 'npm' => PackageEcosystem.js,
      _ => null,
    };
  }
}

/// Registry or custom origin used to install a sandbox package.
enum PackageSourceKind {
  pyodideLock,
  pypi,
  esmSh,
  jsdelivr,
  customUrl;

  static PackageSourceKind fromName(Object? raw) {
    final v = raw?.toString().trim();
    for (final kind in PackageSourceKind.values) {
      if (kind.name == v) return kind;
    }
    return PackageSourceKind.customUrl;
  }

  String get displayLabel => switch (this) {
    PackageSourceKind.pyodideLock => 'Pyodide lockfile',
    PackageSourceKind.pypi => 'PyPI',
    PackageSourceKind.esmSh => 'esm.sh',
    PackageSourceKind.jsdelivr => 'jsDelivr',
    PackageSourceKind.customUrl => 'HTTPS URL',
  };
}

/// Preview of the resolved registry, domain, and URL shown before installation.
class PackageTargetPreview {
  const PackageTargetPreview({
    required this.ecosystem,
    required this.registry,
    required this.host,
    required this.resolvedUrl,
    required this.isCustomUrl,
  });

  final PackageEcosystem ecosystem;
  final String registry;
  final String host;
  final String resolvedUrl;
  final bool isCustomUrl;

  String toSummaryString() => '${ecosystem.name} · $registry ($host) · $resolvedUrl';
}

/// Metadata record persisted for each installed offline package.
class InstalledPackage {
  const InstalledPackage({
    required this.name,
    required this.slug,
    required this.ecosystem,
    required this.version,
    required this.source,
    required this.originUrl,
    required this.sha256,
    required this.sizeBytes,
    required this.files,
    required this.entryFile,
    this.importName,
    this.dependencies = const [],
    this.isDependencyOnly = false,
    required this.installedAt,
  });

  final String name;
  final String slug;
  final PackageEcosystem ecosystem;
  final String version;
  final PackageSourceKind source;
  final String originUrl;
  final String sha256;
  final int sizeBytes;
  final List<String> files;
  final String entryFile;
  final String? importName;
  final List<String> dependencies;
  final bool isDependencyOnly;
  final DateTime installedAt;

  String get originHost {
    final uri = Uri.tryParse(originUrl);
    return (uri != null && uri.host.isNotEmpty) ? uri.host : source.displayLabel;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'slug': slug,
    'ecosystem': ecosystem.name,
    'version': version,
    'source': source.name,
    'origin_url': originUrl,
    'sha256': sha256,
    'size_bytes': sizeBytes,
    'files': files,
    'entry_file': entryFile,
    if (importName != null) 'import_name': importName,
    'dependencies': dependencies,
    'is_dependency_only': isDependencyOnly,
    'installed_at': installedAt.toUtc().toIso8601String(),
  };

  factory InstalledPackage.fromJson(Map<String, dynamic> json) {
    final eco =
        PackageEcosystem.fromName(json['ecosystem']) ?? PackageEcosystem.python;
    return InstalledPackage(
      name: json['name']?.toString() ?? '',
      slug: json['slug']?.toString() ?? '',
      ecosystem: eco,
      version: json['version']?.toString() ?? '',
      source: PackageSourceKind.fromName(json['source']),
      originUrl: json['origin_url']?.toString() ?? '',
      sha256: json['sha256']?.toString() ?? '',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      files: [
        if (json['files'] is List)
          for (final f in json['files'] as List)
            if (f != null && f.toString().isNotEmpty) f.toString(),
      ],
      entryFile: json['entry_file']?.toString() ?? '',
      importName: json['import_name']?.toString(),
      dependencies: [
        if (json['dependencies'] is List)
          for (final d in json['dependencies'] as List)
            if (d != null && d.toString().isNotEmpty) d.toString(),
      ],
      isDependencyOnly: json['is_dependency_only'] == true,
      installedAt:
          DateTime.tryParse(json['installed_at']?.toString() ?? '') ??
          DateTime.now().toUtc(),
    );
  }
}

/// Structured result returned after installing a package and its dependencies.
class PackageInstallResult {
  const PackageInstallResult({
    required this.package,
    this.installedDependencies = const [],
    required this.totalBytes,
    this.warnings = const [],
  });

  final InstalledPackage package;
  final List<InstalledPackage> installedDependencies;
  final int totalBytes;
  final List<String> warnings;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'ok': true,
    'package': package.toJson(),
    'installed_dependencies': [
      for (final dep in installedDependencies) dep.toJson(),
    ],
    'total_bytes': totalBytes,
    if (warnings.isNotEmpty) 'warnings': warnings,
  };
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

/// Offline package manager for Noklyr's local Python (Pyodide WASM) and
/// JS/WASM (ESM) sandboxes.
///
/// Guardrails:
/// - 50 MB hard cap per package (header + streaming byte check)
/// - Strict SHA-256 verification (lockfile / PyPI digest / optional expected_sha256)
/// - Play Store compliance: rejects `.so`, `.apk`, `.dex` inside Python archives
/// - Anti-HTML & WASM magic-byte validation for JS/WASM assets
/// - Atomic `.tmp.<ts>` -> `rename` writes
class PackageManagerService {
  PackageManagerService({
    required this.runtimeManager,
    http.Client? httpClient,
    this.requestTimeout = const Duration(seconds: 30),
    this.chunkTimeout = const Duration(seconds: 30),
    this.maxPackageBytes = defaultMaxPackageBytes,
  }) : _http = httpClient ?? http.Client();

  static const int defaultMaxPackageBytes = 50 * 1024 * 1024;
  static const String defaultPypiBaseUrl = 'https://pypi.org/pypi';
  static const String defaultEsmShBaseUrl = 'https://esm.sh';
  static const String defaultJsdelivrBaseUrl = 'https://cdn.jsdelivr.net/npm';

  final SandboxRuntimeManager runtimeManager;
  final http.Client _http;
  final Duration requestTimeout;
  final Duration chunkTimeout;
  final int maxPackageBytes;

  Directory get packagesRoot => runtimeManager.packagesRootDirectory;
  Directory get jsPackagesDir => runtimeManager.jsPackagesDirectory;
  Directory get wheelsDir =>
      Directory(p.join(runtimeManager.pyodideDirectory.path, 'wheels'));
  File get metadataFile => File(p.join(packagesRoot.path, '.packages.json'));
  File get jsIndexFile => File(p.join(jsPackagesDir.path, '.index.json'));

  /// Produces a human-readable registry, host, and URL preview for approval UIs.
  static PackageTargetPreview describeInstallTarget({
    required PackageEcosystem ecosystem,
    String? packageName,
    String? url,
    String? registry,
    String? version,
    String? pyodideCdnBase,
  }) {
    final trimmedUrl = url?.trim() ?? '';
    final trimmedPkg = packageName?.trim() ?? '';
    final rawCustom = trimmedUrl.isNotEmpty
        ? trimmedUrl
        : (trimmedPkg.startsWith('https://') || trimmedPkg.startsWith('http://')
              ? trimmedPkg
              : '');

    if (rawCustom.isNotEmpty) {
      final parsed = Uri.tryParse(rawCustom);
      final host = (parsed != null && parsed.host.isNotEmpty)
          ? parsed.host
          : 'invalid-url';
      return PackageTargetPreview(
        ecosystem: ecosystem,
        registry: 'Custom HTTPS URL',
        host: host,
        resolvedUrl: rawCustom,
        isCustomUrl: true,
      );
    }

    final cleanVer = version?.trim() ?? '';
    if (ecosystem == PackageEcosystem.python) {
      final reg = registry?.trim().toLowerCase() ?? 'auto';
      final norm = normalizePythonName(trimmedPkg);
      if (reg == 'pypi') {
        final resolved = cleanVer.isNotEmpty
            ? '$defaultPypiBaseUrl/$norm/$cleanVer/json'
            : '$defaultPypiBaseUrl/$norm/json';
        return PackageTargetPreview(
          ecosystem: ecosystem,
          registry: 'PyPI',
          host: 'pypi.org',
          resolvedUrl: resolved,
          isCustomUrl: false,
        );
      }
      final cdnBase = pyodideCdnBase ?? 'https://cdn.jsdelivr.net/npm/pyodide/';
      final cdnUri = Uri.tryParse(cdnBase);
      final resolved = reg == 'pyodide'
          ? '${cdnBase}pyodide-lock.json ($norm)'
          : '$defaultPypiBaseUrl/$norm/json (or Pyodide lockfile)';
      return PackageTargetPreview(
        ecosystem: ecosystem,
        registry: reg == 'pyodide' ? 'Pyodide Lockfile' : 'Pyodide / PyPI',
        host: reg == 'pyodide' ? (cdnUri?.host ?? 'cdn.jsdelivr.net') : 'pypi.org',
        resolvedUrl: resolved,
        isCustomUrl: false,
      );
    }

    final spec = _buildJsSpec(trimmedPkg, cleanVer);
    final reg = registry?.trim().toLowerCase() ?? 'esm.sh';
    if (reg == 'jsdelivr') {
      return PackageTargetPreview(
        ecosystem: ecosystem,
        registry: 'jsDelivr ESM',
        host: 'cdn.jsdelivr.net',
        resolvedUrl: '$defaultJsdelivrBaseUrl/$spec/+esm',
        isCustomUrl: false,
      );
    }
    return PackageTargetPreview(
      ecosystem: ecosystem,
      registry: 'esm.sh ESM',
      host: 'esm.sh',
      resolvedUrl: '$defaultEsmShBaseUrl/$spec?bundle',
      isCustomUrl: false,
    );
  }

  /// PEP-503 package name normalization (`[-_.]+` -> `-`, lowercase).
  static String normalizePythonName(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp(r'[-_.]+'), '-');
  }

  /// Safe directory/identifier slug for JS packages or wheel names.
  static String sanitizeSlug(String raw) {
    final cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll('@', '')
        .replaceAll('/', '__')
        .replaceAll(RegExp(r'[^a-z0-9._-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return cleaned.isEmpty ? 'package' : cleaned;
  }

  static String _buildJsSpec(String name, String version) {
    final cleanName = name.trim();
    if (version.isEmpty) return cleanName;
    if (cleanName.startsWith('@')) {
      final slash = cleanName.indexOf('/');
      if (slash != -1 && cleanName.indexOf('@', slash) != -1) {
        return cleanName;
      }
      return '$cleanName@$version';
    }
    if (cleanName.contains('@')) return cleanName;
    return '$cleanName@$version';
  }

  static ({String baseName, String? embeddedVersion}) _splitJsSpec(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return (baseName: '', embeddedVersion: null);
    if (trimmed.startsWith('@')) {
      final slash = trimmed.indexOf('/');
      if (slash == -1) return (baseName: trimmed, embeddedVersion: null);
      final at = trimmed.indexOf('@', slash + 1);
      if (at == -1) return (baseName: trimmed, embeddedVersion: null);
      return (
        baseName: trimmed.substring(0, at),
        embeddedVersion: trimmed.substring(at + 1),
      );
    }
    final at = trimmed.indexOf('@');
    if (at == -1) return (baseName: trimmed, embeddedVersion: null);
    return (
      baseName: trimmed.substring(0, at),
      embeddedVersion: trimmed.substring(at + 1),
    );
  }

  Future<List<InstalledPackage>> listPackages({
    PackageEcosystem? ecosystem,
  }) async {
    final all = await _readMetadata();
    final verified = <InstalledPackage>[];
    for (final pkg in all) {
      if (ecosystem != null && pkg.ecosystem != ecosystem) continue;
      if (await _entryFileExists(pkg)) {
        verified.add(pkg);
      }
    }
    verified.sort((a, b) {
      final ecoCmp = a.ecosystem.name.compareTo(b.ecosystem.name);
      if (ecoCmp != 0) return ecoCmp;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return verified;
  }

  Future<int> totalSizeBytes() async {
    final list = await listPackages();
    return list.fold<int>(0, (sum, item) => sum + item.sizeBytes);
  }

  Future<bool> isInstalled(String name, PackageEcosystem ecosystem) async {
    final list = await listPackages(ecosystem: ecosystem);
    if (ecosystem == PackageEcosystem.python) {
      final norm = normalizePythonName(name);
      return list.any(
        (pkg) =>
            normalizePythonName(pkg.name) == norm ||
            normalizePythonName(pkg.slug) == norm,
      );
    }
    final split = _splitJsSpec(name);
    final baseLower = split.baseName.toLowerCase();
    final slug = sanitizeSlug(split.baseName);
    return list.any(
      (pkg) =>
          pkg.name.toLowerCase() == baseLower ||
          pkg.slug == slug ||
          pkg.importName?.toLowerCase() == baseLower,
    );
  }

  /// Unified entrypoint for agent tools & UI.
  Future<PackageInstallResult> install({
    required PackageEcosystem ecosystem,
    String? packageName,
    String? url,
    String? registry,
    String? version,
    String? expectedSha256,
  }) {
    return switch (ecosystem) {
      PackageEcosystem.python => installPython(
        packageName: packageName,
        url: url,
        registry: registry,
        version: version,
        expectedSha256: expectedSha256,
      ),
      PackageEcosystem.js => installJs(
        packageName: packageName,
        url: url,
        registry: registry,
        version: version,
        expectedSha256: expectedSha256,
      ),
    };
  }

  /// Installs a Python package from `pyodide-lock.json`, PyPI pure-Python
  /// (`*-none-any.whl`), or a custom HTTPS `.whl` / `.zip` URL.
  Future<PackageInstallResult> installPython({
    String? packageName,
    String? url,
    String? registry,
    String? version,
    String? expectedSha256,
  }) async {
    final cleanUrl = _extractExplicitUrl(packageName: packageName, url: url);
    final cleanExpectedSha = _normalizeOptionalSha256(expectedSha256);

    if (cleanUrl != null) {
      return _installPythonCustomUrl(
        cleanUrl,
        packageNameHint: packageName?.startsWith('https://') == true
            ? null
            : packageName,
        versionHint: version,
        expectedSha256: cleanExpectedSha,
      );
    }

    final cleanPkg = packageName?.trim() ?? '';
    if (cleanPkg.isEmpty) {
      throw ArgumentError('Nom du package Python ou URL HTTPS requis.');
    }

    final reg = registry?.trim().toLowerCase() ?? 'auto';
    if (reg != 'pypi') {
      final lockResult = await _tryInstallFromPyodideLock(
        cleanPkg,
        requestedVersion: version?.trim(),
        expectedSha256: cleanExpectedSha,
      );
      if (lockResult != null) return lockResult;
      if (reg == 'pyodide') {
        throw StateError(
          'Package « $cleanPkg » introuvable dans pyodide-lock.json '
          '(ou Pyodide non installé).',
        );
      }
    }

    return _installPythonFromPypi(
      cleanPkg,
      requestedVersion: version?.trim(),
      expectedSha256: cleanExpectedSha,
    );
  }

  /// Installs a JS / WASM ESM package from `esm.sh`, `cdn.jsdelivr.net`, or a
  /// custom HTTPS `.js` / `.mjs` / `.wasm` URL.
  Future<PackageInstallResult> installJs({
    String? packageName,
    String? url,
    String? registry,
    String? version,
    String? expectedSha256,
  }) async {
    final cleanUrl = _extractExplicitUrl(packageName: packageName, url: url);
    final cleanExpectedSha = _normalizeOptionalSha256(expectedSha256);

    late final Uri targetUri;
    late final PackageSourceKind sourceKind;
    late final String rawDisplayName;
    late final String resolvedVersion;

    if (cleanUrl != null) {
      targetUri = _requireHttpsUri(cleanUrl);
      final lowerPath = targetUri.path.toLowerCase();
      final isAllowedExt =
          lowerPath.endsWith('.js') ||
          lowerPath.endsWith('.mjs') ||
          lowerPath.endsWith('.wasm');
      final isTrustedEsmHost =
          targetUri.host == 'esm.sh' ||
          (targetUri.host == 'cdn.jsdelivr.net' &&
              (isAllowedExt || lowerPath.endsWith('/+esm')));
      if (!isAllowedExt && !isTrustedEsmHost) {
        throw ArgumentError(
          'URL JS/WASM personnalisée refusée : seuls .js, .mjs et .wasm sont acceptés ($cleanUrl).',
        );
      }
      sourceKind = targetUri.host == 'cdn.jsdelivr.net'
          ? PackageSourceKind.jsdelivr
          : (targetUri.host == 'esm.sh'
                ? PackageSourceKind.esmSh
                : PackageSourceKind.customUrl);
      final baseName = packageName?.trim().isNotEmpty == true &&
              !packageName!.trim().startsWith('http')
          ? packageName.trim()
          : _inferJsNameFromUri(targetUri);
      rawDisplayName = baseName;
      resolvedVersion = version?.trim().isNotEmpty == true
          ? version!.trim()
          : 'url';
    } else {
      final cleanPkg = packageName?.trim() ?? '';
      if (cleanPkg.isEmpty) {
        throw ArgumentError('Nom du package JS/WASM ou URL HTTPS requis.');
      }
      final split = _splitJsSpec(cleanPkg);
      final cleanVer = version?.trim().isNotEmpty == true
          ? version!.trim()
          : (split.embeddedVersion ?? '');
      final spec = _buildJsSpec(split.baseName, cleanVer);
      rawDisplayName = split.baseName;
      resolvedVersion = cleanVer.isEmpty ? 'latest' : cleanVer;

      final reg = registry?.trim().toLowerCase() ?? 'esm.sh';
      if (reg == 'jsdelivr') {
        sourceKind = PackageSourceKind.jsdelivr;
        targetUri = Uri.parse('$defaultJsdelivrBaseUrl/$spec/+esm');
      } else {
        sourceKind = PackageSourceKind.esmSh;
        targetUri = Uri.parse('$defaultEsmShBaseUrl/$spec?bundle');
      }
    }

    await jsPackagesDir.create(recursive: true);
    final slug = sanitizeSlug(rawDisplayName);
    final pkgDir = Directory(p.join(jsPackagesDir.path, slug));
    await pkgDir.create(recursive: true);

    final isWasmUrl = targetUri.path.toLowerCase().endsWith('.wasm');
    final fileName = isWasmUrl ? 'module.wasm' : 'index.mjs';
    final targetFile = File(p.join(pkgDir.path, fileName));

    var downloaded = await _downloadWithLimits(
      targetUri,
      targetFile,
      validator: (tmp, headers) async {
        final contentType = headers['content-type']?.toLowerCase() ?? '';
        final treatsAsWasm =
            isWasmUrl || contentType.contains('application/wasm');
        if (treatsAsWasm) {
          await _validateWasmFile(tmp);
        } else {
          await _validateJsFile(tmp);
        }
      },
      expectedSha256: null,
    );

    // Follow thin same-origin ESM re-export stubs (`export * from "/..."`)
    // returned by esm.sh / jsDelivr so the cached file works 100% offline.
    var effectiveUri = targetUri;
    if (!isWasmUrl &&
        (sourceKind == PackageSourceKind.esmSh ||
            sourceKind == PackageSourceKind.jsdelivr)) {
      for (var hop = 0; hop < 2; hop++) {
        final stubTarget = await _extractSingleReexportTarget(
          targetFile,
          effectiveUri,
        );
        if (stubTarget == null) break;
        effectiveUri = stubTarget;
        downloaded = await _downloadWithLimits(
          effectiveUri,
          targetFile,
          validator: (tmp, _) => _validateJsFile(tmp),
          expectedSha256: null,
        );
      }
    }

    if (cleanExpectedSha != null && downloaded.sha256 != cleanExpectedSha) {
      try {
        if (await targetFile.exists()) await targetFile.delete();
      } catch (_) {}
      throw FormatException(
        'Empreinte SHA-256 invalide pour $rawDisplayName : '
        'attendue $cleanExpectedSha, obtenue ${downloaded.sha256}.',
      );
    }

    final relEntry = '$slug/$fileName';
    final pkgRecord = InstalledPackage(
      name: rawDisplayName,
      slug: slug,
      ecosystem: PackageEcosystem.js,
      version: resolvedVersion,
      source: sourceKind,
      originUrl: effectiveUri.toString(),
      sha256: downloaded.sha256,
      sizeBytes: downloaded.sizeBytes,
      files: <String>[relEntry],
      entryFile: relEntry,
      importName: rawDisplayName,
      installedAt: DateTime.now().toUtc(),
    );

    await _upsertMetadata([pkgRecord]);
    await _rebuildJsIndex();

    final total = await totalSizeBytes();
    return PackageInstallResult(package: pkgRecord, totalBytes: total);
  }

  /// Removes an installed package and deletes any unshared files cleanly.
  Future<bool> removePackage(
    String name, {
    PackageEcosystem? ecosystem,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    final all = await _readMetadata();
    final normPy = normalizePythonName(trimmed);
    final slugJs = sanitizeSlug(_splitJsSpec(trimmed).baseName);
    final lowerName = trimmed.toLowerCase();

    final toRemove = <InstalledPackage>[];
    final kept = <InstalledPackage>[];

    for (final pkg in all) {
      if (ecosystem != null && pkg.ecosystem != ecosystem) {
        kept.add(pkg);
        continue;
      }
      final match = pkg.ecosystem == PackageEcosystem.python
          ? (normalizePythonName(pkg.name) == normPy ||
                normalizePythonName(pkg.slug) == normPy)
          : (pkg.name.toLowerCase() == lowerName ||
                pkg.slug == slugJs ||
                pkg.importName?.toLowerCase() == lowerName);
      if (match) {
        toRemove.add(pkg);
      } else {
        kept.add(pkg);
      }
    }

    if (toRemove.isEmpty) return false;

    final referencedPyFiles = <String>{
      for (final pkg in kept)
        if (pkg.ecosystem == PackageEcosystem.python) ...pkg.files,
    };
    final referencedJsFiles = <String>{
      for (final pkg in kept)
        if (pkg.ecosystem == PackageEcosystem.js) ...pkg.files,
    };

    for (final pkg in toRemove) {
      if (pkg.ecosystem == PackageEcosystem.python) {
        for (final rel in pkg.files) {
          if (referencedPyFiles.contains(rel)) continue;
          final f = _resolveUnderDir(runtimeManager.pyodideDirectory, rel);
          if (f != null && await f.exists()) {
            await f.delete();
          }
        }
      } else {
        for (final rel in pkg.files) {
          if (referencedJsFiles.contains(rel)) continue;
          final f = _resolveUnderDir(jsPackagesDir, rel);
          if (f != null && await f.exists()) {
            await f.delete();
          }
        }
        final pkgDir = Directory(p.join(jsPackagesDir.path, pkg.slug));
        if (await pkgDir.exists()) {
          final remaining = await pkgDir.list(followLinks: false).toList();
          if (remaining.isEmpty) {
            await pkgDir.delete();
          }
        }
      }
    }

    await _writeMetadata(kept);
    await _rebuildJsIndex(kept);
    return true;
  }

  // ---------------------------------------------------------------------------
  // Python resolution strategies
  // ---------------------------------------------------------------------------

  Future<PackageInstallResult> _installPythonCustomUrl(
    String rawUrl, {
    String? packageNameHint,
    String? versionHint,
    String? expectedSha256,
  }) async {
    final uri = _requireHttpsUri(rawUrl);
    final rawFileName = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    final lowerName = rawFileName.toLowerCase();
    if (!lowerName.endsWith('.whl') && !lowerName.endsWith('.zip')) {
      throw ArgumentError(
        'URL Python personnalisée refusée : seuls les fichiers .whl ou .zip pure-Python sont acceptés ($rawUrl).',
      );
    }
    final safeName = _sanitizeWheelFileName(rawFileName);
    await wheelsDir.create(recursive: true);
    final targetFile = File(p.join(wheelsDir.path, safeName));

    final downloaded = await _downloadWithLimits(
      uri,
      targetFile,
      validator: (tmp, _) => validatePurePythonArchiveFile(tmp),
      expectedSha256: expectedSha256,
    );

    final inferredName = packageNameHint?.trim().isNotEmpty == true
        ? packageNameHint!.trim()
        : _inferPythonNameFromWheel(safeName);
    final inferredVersion = versionHint?.trim().isNotEmpty == true
        ? versionHint!.trim()
        : _inferPythonVersionFromWheel(safeName);

    final relEntry = 'wheels/$safeName';
    final pkgRecord = InstalledPackage(
      name: inferredName,
      slug: normalizePythonName(inferredName),
      ecosystem: PackageEcosystem.python,
      version: inferredVersion,
      source: PackageSourceKind.customUrl,
      originUrl: uri.toString(),
      sha256: downloaded.sha256,
      sizeBytes: downloaded.sizeBytes,
      files: <String>[relEntry],
      entryFile: relEntry,
      installedAt: DateTime.now().toUtc(),
    );

    await _upsertMetadata([pkgRecord]);
    final total = await totalSizeBytes();
    return PackageInstallResult(package: pkgRecord, totalBytes: total);
  }

  Future<PackageInstallResult?> _tryInstallFromPyodideLock(
    String packageName, {
    String? requestedVersion,
    String? expectedSha256,
  }) async {
    final lockFile = File(
      p.join(runtimeManager.pyodideDirectory.path, 'pyodide-lock.json'),
    );
    if (!await lockFile.exists()) return null;

    final Map<String, dynamic> lockJson;
    try {
      final decoded = jsonDecode(await lockFile.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      lockJson = decoded;
    } catch (_) {
      return null;
    }

    final rawPackages = lockJson['packages'];
    if (rawPackages is! Map) return null;

    final byNorm = <String, ({String key, Map<String, dynamic> data})>{};
    for (final entry in rawPackages.entries) {
      if (entry.value is! Map) continue;
      final data = Map<String, dynamic>.from(entry.value as Map);
      final k = entry.key.toString();
      final name = data['name']?.toString() ?? k;
      byNorm[normalizePythonName(k)] = (key: k, data: data);
      byNorm[normalizePythonName(name)] = (key: k, data: data);
    }

    final targetNorm = normalizePythonName(packageName);
    final rootEntry = byNorm[targetNorm];
    if (rootEntry == null) return null;

    final rootVersion = rootEntry.data['version']?.toString() ?? '';
    if (requestedVersion != null &&
        requestedVersion.isNotEmpty &&
        rootVersion != requestedVersion) {
      return null;
    }

    // Topological BFS/DFS order so dependencies come before the requested root.
    final ordered = <({String key, Map<String, dynamic> data})>[];
    final visiting = <String>{};
    final visited = <String>{};

    void collect(String normName) {
      if (visited.contains(normName) || visiting.contains(normName)) return;
      final found = byNorm[normName];
      if (found == null) return;
      visiting.add(normName);
      final deps = found.data['depends'];
      if (deps is List) {
        for (final dep in deps) {
          final depStr = dep?.toString().trim() ?? '';
          if (depStr.isEmpty) continue;
          collect(normalizePythonName(depStr));
        }
      }
      visiting.remove(normName);
      visited.add(normName);
      ordered.add(found);
    }

    collect(targetNorm);

    final installedList = <InstalledPackage>[];
    final baseCdn = runtimeManager.baseCdnUrl;
    await runtimeManager.pyodideDirectory.create(recursive: true);

    for (final item in ordered) {
      final pkgName = item.data['name']?.toString() ?? item.key;
      final pkgVersion = item.data['version']?.toString() ?? '';
      final fileName = item.data['file_name']?.toString().trim() ?? '';
      final lockSha = item.data['sha256']?.toString().trim().toLowerCase() ?? '';
      if (fileName.isEmpty ||
          fileName.contains('/') ||
          fileName.contains('\\') ||
          fileName == '..' ||
          fileName.contains('..')) {
        throw FormatException(
          'Nom de fichier invalide dans pyodide-lock.json pour $pkgName : $fileName',
        );
      }
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(lockSha)) {
        throw FormatException(
          'SHA-256 manquant ou invalide dans pyodide-lock.json pour $pkgName.',
        );
      }

      final isRoot = normalizePythonName(pkgName) == targetNorm ||
          normalizePythonName(item.key) == targetNorm;
      if (isRoot &&
          expectedSha256 != null &&
          expectedSha256 != lockSha) {
        throw FormatException(
          'SHA-256 attendu ($expectedSha256) incompatible avec pyodide-lock.json ($lockSha).',
        );
      }

      final dest = File(p.join(runtimeManager.pyodideDirectory.path, fileName));
      final originUri = Uri.parse('$baseCdn$fileName');
      late final int fileSize;
      if (await dest.exists() && await _fileSha256(dest) == lockSha) {
        fileSize = await dest.length();
      } else {
        final dl = await _downloadWithLimits(
          originUri,
          dest,
          validator: (tmp, _) async {
            final lower = fileName.toLowerCase();
            if (lower.endsWith('.whl') || lower.endsWith('.zip')) {
              await _validateZipMagicBytes(tmp);
            }
          },
          expectedSha256: lockSha,
        );
        fileSize = dl.sizeBytes;
      }

      final deps = [
        if (item.data['depends'] is List)
          for (final d in item.data['depends'] as List)
            if (d != null && d.toString().trim().isNotEmpty) d.toString().trim(),
      ];

      installedList.add(
        InstalledPackage(
          name: pkgName,
          slug: normalizePythonName(pkgName),
          ecosystem: PackageEcosystem.python,
          version: pkgVersion,
          source: PackageSourceKind.pyodideLock,
          originUrl: originUri.toString(),
          sha256: lockSha,
          sizeBytes: fileSize,
          files: <String>[fileName],
          entryFile: fileName,
          dependencies: deps,
          isDependencyOnly: !isRoot,
          installedAt: DateTime.now().toUtc(),
        ),
      );
    }

    await _upsertMetadata(installedList);
    final rootRecord = installedList.last;
    final depsRecords = installedList.sublist(0, installedList.length - 1);
    final total = await totalSizeBytes();
    return PackageInstallResult(
      package: rootRecord,
      installedDependencies: depsRecords,
      totalBytes: total,
    );
  }

  Future<PackageInstallResult> _installPythonFromPypi(
    String packageName, {
    String? requestedVersion,
    String? expectedSha256,
  }) async {
    final norm = normalizePythonName(packageName);
    final metaUri = (requestedVersion != null && requestedVersion.isNotEmpty)
        ? Uri.parse('$defaultPypiBaseUrl/$norm/$requestedVersion/json')
        : Uri.parse('$defaultPypiBaseUrl/$norm/json');

    final res = await _http.get(metaUri).timeout(requestTimeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException(
        'Package Python « $packageName » introuvable sur PyPI (HTTP ${res.statusCode}).',
        uri: metaUri,
      );
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Réponse JSON PyPI invalide.');
    }

    final info = decoded['info'] is Map
        ? Map<String, dynamic>.from(decoded['info'] as Map)
        : const <String, dynamic>{};
    final resolvedName = info['name']?.toString().trim().isNotEmpty == true
        ? info['name'].toString().trim()
        : packageName;
    final resolvedVersion = info['version']?.toString().trim() ??
        (requestedVersion ?? 'unknown');

    final rawUrls = decoded['urls'];
    if (rawUrls is! List) {
      throw FormatException('Aucun artefact PyPI disponible pour $resolvedName.');
    }

    Map<String, dynamic>? chosenWheel;
    for (final rawItem in rawUrls.whereType<Map>()) {
      final item = Map<String, dynamic>.from(rawItem);
      if (item['packagetype']?.toString() != 'bdist_wheel') continue;
      final fname = item['filename']?.toString() ?? '';
      if (!fname.toLowerCase().endsWith('-none-any.whl')) continue;
      if (fname.toLowerCase().endsWith('-py3-none-any.whl')) {
        chosenWheel = item;
        break;
      }
      chosenWheel ??= item;
    }

    if (chosenWheel == null) {
      throw FormatException(
        'Aucun wheel pure-Python (*-none-any.whl) disponible sur PyPI pour $resolvedName '
        '($resolvedVersion). Les extensions natives C sont refusées.',
      );
    }

    final wheelUrl = chosenWheel['url']?.toString().trim() ?? '';
    final wheelUri = _requireHttpsUri(wheelUrl);
    final wheelFileName = _sanitizeWheelFileName(
      chosenWheel['filename']?.toString() ?? wheelUri.pathSegments.last,
    );
    final digests = chosenWheel['digests'] is Map
        ? Map<String, dynamic>.from(chosenWheel['digests'] as Map)
        : const <String, dynamic>{};
    final pypiSha = digests['sha256']?.toString().trim().toLowerCase() ?? '';
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(pypiSha)) {
      throw FormatException(
        'Empreinte digests.sha256 absente sur PyPI pour $wheelFileName.',
      );
    }
    if (expectedSha256 != null && expectedSha256 != pypiSha) {
      throw FormatException(
        'SHA-256 attendu ($expectedSha256) différent du digest PyPI ($pypiSha).',
      );
    }

    await wheelsDir.create(recursive: true);
    final targetFile = File(p.join(wheelsDir.path, wheelFileName));
    final downloaded = await _downloadWithLimits(
      wheelUri,
      targetFile,
      validator: (tmp, _) => validatePurePythonArchiveFile(tmp),
      expectedSha256: pypiSha,
    );

    final warnings = <String>[];
    final requiresDist = info['requires_dist'];
    if (requiresDist is List && requiresDist.isNotEmpty) {
      final missingDeps = <String>[];
      for (final req in requiresDist) {
        final rawReq = req?.toString().trim() ?? '';
        if (rawReq.isEmpty || rawReq.contains('extra ==')) continue;
        final depName = rawReq
            .split(RegExp(r'[\s;<>=!~(\[]'))
            .first
            .trim();
        if (depName.isEmpty) continue;
        if (!await isInstalled(depName, PackageEcosystem.python)) {
          missingDeps.add(depName);
        }
      }
      if (missingDeps.isNotEmpty) {
        warnings.add(
          'Dépendances PyPI optionnelles/transitives à vérifier : ${missingDeps.join(', ')}.',
        );
      }
    }

    final relEntry = 'wheels/$wheelFileName';
    final pkgRecord = InstalledPackage(
      name: resolvedName,
      slug: normalizePythonName(resolvedName),
      ecosystem: PackageEcosystem.python,
      version: resolvedVersion,
      source: PackageSourceKind.pypi,
      originUrl: wheelUri.toString(),
      sha256: downloaded.sha256,
      sizeBytes: downloaded.sizeBytes,
      files: <String>[relEntry],
      entryFile: relEntry,
      installedAt: DateTime.now().toUtc(),
    );

    await _upsertMetadata([pkgRecord]);
    final total = await totalSizeBytes();
    return PackageInstallResult(
      package: pkgRecord,
      totalBytes: total,
      warnings: warnings,
    );
  }

  // ---------------------------------------------------------------------------
  // Download, ZIP / WASM / JS validation & atomic persistence
  // ---------------------------------------------------------------------------

  Future<({String sha256, int sizeBytes})> _downloadWithLimits(
    Uri uri,
    File targetFile, {
    required Future<void> Function(File tmpFile, Map<String, String> headers)
    validator,
    String? expectedSha256,
  }) async {
    _requireHttpsUri(uri.toString());
    if (!await targetFile.parent.exists()) {
      await targetFile.parent.create(recursive: true);
    }

    final request = http.Request('GET', uri);
    request.headers['Accept-Encoding'] = 'identity';
    final streamed = await _http.send(request).timeout(requestTimeout);
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      await streamed.stream.drain<void>().catchError((_) {});
      throw HttpException(
        'Téléchargement échoué (HTTP ${streamed.statusCode}) sur $uri',
        uri: uri,
      );
    }

    final headerLen = streamed.contentLength;
    if (headerLen != null && headerLen > maxPackageBytes) {
      await streamed.stream.drain<void>().catchError((_) {});
      throw FormatException(
        'Package refusé : taille ($headerLen octets) > plafond ${maxPackageBytes ~/ (1024 * 1024)} Mo.',
      );
    }

    final tmp = File(
      '${targetFile.path}.tmp.${DateTime.now().microsecondsSinceEpoch}',
    );
    final sink = tmp.openWrite();
    final digestSink = _DigestSink();
    final hashConverter = sha256.startChunkedConversion(digestSink);
    var sinkClosed = false;
    var received = 0;

    try {
      await for (final chunk in streamed.stream.timeout(chunkTimeout)) {
        received += chunk.length;
        if (received > maxPackageBytes) {
          throw FormatException(
            'Package refusé : taille reçue > plafond ${maxPackageBytes ~/ (1024 * 1024)} Mo.',
          );
        }
        sink.add(chunk);
        hashConverter.add(chunk);
      }
      await sink.flush();
      await sink.close();
      sinkClosed = true;
      hashConverter.close();

      if (received <= 0) {
        throw FormatException('Fichier téléchargé vide : $uri');
      }

      final contentEncoding =
          streamed.headers['content-encoding']?.toLowerCase();
      final lengthIsComparable =
          contentEncoding == null || contentEncoding == 'identity';
      if (lengthIsComparable &&
          headerLen != null &&
          headerLen > 0 &&
          received != headerLen) {
        throw HttpException(
          'Téléchargement incomplet ($received / $headerLen octets) pour $uri.',
          uri: uri,
        );
      }

      final computedSha = digestSink.value!.toString().toLowerCase();
      if (expectedSha256 != null &&
          expectedSha256.isNotEmpty &&
          computedSha != expectedSha256.toLowerCase()) {
        throw FormatException(
          'Vérification SHA-256 échouée pour ${p.basename(targetFile.path)} : '
          'attendu $expectedSha256, obtenu $computedSha.',
        );
      }

      await validator(tmp, streamed.headers);
      await tmp.rename(targetFile.path);
      return (sha256: computedSha, sizeBytes: received);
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
  }

  /// Validates ZIP magic bytes AND inspects the ZIP Central Directory without
  /// inflating large files, rejecting `.so`, `.apk`, `.dex` and Zip-Slip paths.
  static Future<void> validatePurePythonArchiveFile(File file) async {
    await _validateZipMagicBytes(file);
    final length = await file.length();
    if (length < 22) {
      throw const FormatException('Archive Python ZIP/WHL invalide (trop courte).');
    }

    final raf = await file.open();
    try {
      final tailLen = length < 65557 ? length : 65557;
      final tailOffset = length - tailLen;
      await raf.setPosition(tailOffset);
      final tailBytes = await raf.read(tailLen);

      var eocdRel = -1;
      for (var i = tailBytes.length - 22; i >= 0; i--) {
        if (tailBytes[i] == 0x50 &&
            tailBytes[i + 1] == 0x4B &&
            tailBytes[i + 2] == 0x05 &&
            tailBytes[i + 3] == 0x06) {
          eocdRel = i;
          break;
        }
      }
      if (eocdRel < 0) {
        throw const FormatException(
          'Archive Python ZIP/WHL invalide (EOCD introuvable).',
        );
      }

      final eocdBd = ByteData.sublistView(tailBytes, eocdRel);
      final totalEntries = eocdBd.getUint16(10, Endian.little);
      final cdSize = eocdBd.getUint32(12, Endian.little);
      final cdOffset = eocdBd.getUint32(16, Endian.little);
      if (cdOffset + cdSize > length) {
        throw const FormatException('Répertoire central ZIP hors limites.');
      }
      if (cdSize > 16 * 1024 * 1024) {
        throw const FormatException('Répertoire central ZIP anormalement volumineux.');
      }

      await raf.setPosition(cdOffset);
      final cdBytes = await raf.read(cdSize);
      final cdBd = ByteData.sublistView(cdBytes);
      var cursor = 0;

      for (var i = 0; i < totalEntries; i++) {
        if (cursor + 46 > cdBytes.length ||
            cdBd.getUint32(cursor, Endian.little) != 0x02014B50) {
          throw const FormatException(
            'Entrée de répertoire central ZIP/WHL corrompue.',
          );
        }
        final nameLen = cdBd.getUint16(cursor + 28, Endian.little);
        final extraLen = cdBd.getUint16(cursor + 30, Endian.little);
        final commentLen = cdBd.getUint16(cursor + 32, Endian.little);
        final nameStart = cursor + 46;
        if (nameStart + nameLen > cdBytes.length) {
          throw const FormatException('Nom de fichier ZIP/WHL tronqué.');
        }
        final entryName = utf8.decode(
          cdBytes.sublist(nameStart, nameStart + nameLen),
          allowMalformed: true,
        );
        cursor = nameStart + nameLen + extraLen + commentLen;

        validateArchiveEntrySafety(entryName);
      }
    } finally {
      await raf.close();
    }
  }

  /// Checks a single archive entry path for Zip-Slip and forbidden native
  /// binaries (`.so`, `.apk`, `.dex`) so Play Store compliance is guaranteed.
  static void validateArchiveEntrySafety(String rawEntryName) {
    if (rawEntryName.contains('\x00')) {
      throw const FormatException('Chemin d’archive invalide (octet nul).');
    }
    final normalized = rawEntryName.replaceAll('\\', '/');
    if (normalized.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
      throw FormatException('Chemin absolu interdit dans archive : $rawEntryName');
    }
    for (final seg in normalized.split('/')) {
      if (seg == '..') {
        throw FormatException('Traversée de chemin ("..") interdite : $rawEntryName');
      }
    }
    final lower = normalized.toLowerCase();
    if (lower.endsWith('.apk') ||
        lower.endsWith('.dex') ||
        lower.endsWith('.so') ||
        RegExp(r'\.so\.[0-9]+(?:\.[0-9]+)*$').hasMatch(lower)) {
      throw FormatException(
        'Binaire natif/Android interdit dans un package pure-Python : $rawEntryName',
      );
    }
  }

  static Future<void> _validateZipMagicBytes(File file) async {
    final len = await file.length();
    if (len < 4) {
      throw const FormatException('Fichier ZIP/WHL trop petit.');
    }
    final raf = await file.open();
    try {
      final header = await raf.read(4);
      final isPk = header.length >= 4 && header[0] == 0x50 && header[1] == 0x4B;
      final isLocalOrEmpty = isPk &&
          ((header[2] == 0x03 && header[3] == 0x04) ||
              (header[2] == 0x05 && header[3] == 0x06));
      if (!isLocalOrEmpty) {
        throw const FormatException(
          'Magic bytes ZIP invalides (fichier non ZIP/WHL).',
        );
      }
    } finally {
      await raf.close();
    }
  }

  static Future<void> _validateWasmFile(File file) async {
    final len = await file.length();
    if (len < 8) {
      throw const FormatException('Module WASM trop petit (< 8 octets).');
    }
    final raf = await file.open();
    try {
      final header = await raf.read(4);
      if (header.length < 4 ||
          header[0] != 0x00 ||
          header[1] != 0x61 ||
          header[2] != 0x73 ||
          header[3] != 0x6D) {
        throw const FormatException(
          'Magic bytes WASM invalides (attendu 00 61 73 6D).',
        );
      }
    } finally {
      await raf.close();
    }
  }

  static Future<void> _validateJsFile(File file) async {
    final len = await file.length();
    if (len <= 0) {
      throw const FormatException('Fichier JS/ESM vide.');
    }
    final headLen = len < 512 ? len : 512;
    final raf = await file.open();
    final List<int> headBytes;
    try {
      headBytes = await raf.read(headLen);
    } finally {
      await raf.close();
    }
    if (headBytes.contains(0)) {
      throw const FormatException('Fichier JS invalide (octets binaires NUL).');
    }
    final head = utf8.decode(headBytes, allowMalformed: true).trimLeft().toLowerCase();
    if (head.isEmpty ||
        head.startsWith('<!doctype') ||
        head.startsWith('<html') ||
        head.startsWith('<head') ||
        head.startsWith('<body') ||
        head.startsWith('<?xml') ||
        head.startsWith('<svg')) {
      throw const FormatException(
        'Réponse HTML/XML reçue à la place d’un module JS/ESM.',
      );
    }
  }

  static Future<Uri?> _extractSingleReexportTarget(
    File file,
    Uri currentUri,
  ) async {
    final len = await file.length();
    if (len > 4096) return null;
    final raw = await file.readAsString();
    final nonCommentLines = raw
        .split('\n')
        .map((l) => l.trim())
        .where(
          (l) =>
              l.isNotEmpty &&
              !l.startsWith('/*') &&
              !l.startsWith('*') &&
              !l.startsWith('//'),
        )
        .toList();
    if (nonCommentLines.isEmpty || nonCommentLines.length > 3) return null;

    String? targetPath;
    for (final line in nonCommentLines) {
      final exportMatch = RegExp(
        r'''^export\s+(?:\*|\{[^}]*\})\s+from\s+["']([^"']+)["']\s*;?$''',
      ).firstMatch(line);
      if (exportMatch != null) {
        targetPath = exportMatch.group(1);
        break;
      }
    }
    if (targetPath == null || !targetPath.startsWith('/')) return null;
    final resolved = currentUri.resolve(targetPath);
    if (resolved.scheme != 'https' || resolved.host != currentUri.host) {
      return null;
    }
    return resolved;
  }

  // ---------------------------------------------------------------------------
  // Metadata helpers
  // ---------------------------------------------------------------------------

  Future<List<InstalledPackage>> _readMetadata() async {
    if (!await metadataFile.exists()) return const [];
    try {
      final raw = jsonDecode(await metadataFile.readAsString());
      if (raw is! Map) return const [];
      final list = raw['packages'];
      if (list is! List) return const [];
      return [
        for (final item in list.whereType<Map>())
          InstalledPackage.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _upsertMetadata(List<InstalledPackage> additions) async {
    final existing = await _readMetadata();
    final map = <String, InstalledPackage>{
      for (final pkg in existing) '${pkg.ecosystem.name}:${pkg.slug}': pkg,
    };
    for (final pkg in additions) {
      final key = '${pkg.ecosystem.name}:${pkg.slug}';
      final prev = map[key];
      // Preserve explicit root install status if already installed directly.
      if (prev != null && !prev.isDependencyOnly && pkg.isDependencyOnly) {
        map[key] = InstalledPackage(
          name: pkg.name,
          slug: pkg.slug,
          ecosystem: pkg.ecosystem,
          version: pkg.version,
          source: pkg.source,
          originUrl: pkg.originUrl,
          sha256: pkg.sha256,
          sizeBytes: pkg.sizeBytes,
          files: pkg.files,
          entryFile: pkg.entryFile,
          importName: pkg.importName,
          dependencies: pkg.dependencies,
          isDependencyOnly: false,
          installedAt: pkg.installedAt,
        );
      } else {
        map[key] = pkg;
      }
    }
    await _writeMetadata(map.values.toList());
  }

  Future<void> _writeMetadata(List<InstalledPackage> packages) async {
    await packagesRoot.create(recursive: true);
    await _atomicWriteString(
      metadataFile,
      const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'packages': [for (final p in packages) p.toJson()],
      }),
    );
  }

  Future<void> _rebuildJsIndex([List<InstalledPackage>? override]) async {
    final list = override ?? await _readMetadata();
    final index = <String, String>{};
    for (final pkg in list) {
      if (pkg.ecosystem != PackageEcosystem.js) continue;
      if (pkg.entryFile.isEmpty) continue;
      index[pkg.slug] = pkg.entryFile;
      index[pkg.name] = pkg.entryFile;
      index[pkg.name.toLowerCase()] = pkg.entryFile;
      if (pkg.importName != null && pkg.importName!.isNotEmpty) {
        index[pkg.importName!] = pkg.entryFile;
      }
    }
    await jsPackagesDir.create(recursive: true);
    await _atomicWriteString(jsIndexFile, jsonEncode(index));
  }

  Future<bool> _entryFileExists(InstalledPackage pkg) async {
    if (pkg.entryFile.isEmpty) return false;
    final base = pkg.ecosystem == PackageEcosystem.python
        ? runtimeManager.pyodideDirectory
        : jsPackagesDir;
    final resolved = _resolveUnderDir(base, pkg.entryFile);
    return resolved != null && await resolved.exists();
  }

  static File? _resolveUnderDir(Directory base, String rel) {
    final cleanRel = rel.replaceAll('\\', '/');
    final parts = cleanRel.split('/').where((s) => s.isNotEmpty && s != '.').toList();
    if (parts.isEmpty || parts.any((s) => s == '..')) return null;
    return File(p.joinAll([base.path, ...parts]));
  }

  static Future<String> _fileSha256(File file) async {
    final sink = _DigestSink();
    final conv = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      conv.add(chunk);
    }
    conv.close();
    return sink.value!.toString().toLowerCase();
  }

  static Future<void> _atomicWriteString(File target, String content) async {
    if (!await target.parent.exists()) {
      await target.parent.create(recursive: true);
    }
    final tmp = File(
      '${target.path}.tmp.$pid.${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      await tmp.writeAsString(content, flush: true);
      await tmp.rename(target.path);
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      rethrow;
    }
  }

  static String? _extractExplicitUrl({String? packageName, String? url}) {
    final u = url?.trim() ?? '';
    if (u.isNotEmpty) return u;
    final pkg = packageName?.trim() ?? '';
    if (pkg.startsWith('https://') || pkg.startsWith('http://')) return pkg;
    return null;
  }

  static Uri _requireHttpsUri(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
      throw ArgumentError(
        'URL HTTPS stricte requise (reçu : "$rawUrl").',
      );
    }
    return uri;
  }

  static String? _normalizeOptionalSha256(String? raw) {
    final trimmed = raw?.trim().toLowerCase() ?? '';
    if (trimmed.isEmpty) return null;
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(trimmed)) {
      throw ArgumentError(
        'expected_sha256 invalide : 64 caractères hexadécimaux attendus.',
      );
    }
    return trimmed;
  }

  static String _sanitizeWheelFileName(String raw) {
    final base = p.basename(raw.trim()).replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_');
    if (base.isEmpty || base == '.' || base == '..') {
      return 'package.whl';
    }
    return base;
  }

  static String _inferPythonNameFromWheel(String fileName) {
    final stem = fileName.replaceAll(RegExp(r'\.(whl|zip)$', caseSensitive: false), '');
    final parts = stem.split('-');
    return parts.isNotEmpty && parts.first.isNotEmpty ? parts.first : stem;
  }

  static String _inferPythonVersionFromWheel(String fileName) {
    final stem = fileName.replaceAll(RegExp(r'\.(whl|zip)$', caseSensitive: false), '');
    final parts = stem.split('-');
    return parts.length >= 2 && parts[1].isNotEmpty ? parts[1] : 'custom';
  }

  static String _inferJsNameFromUri(Uri uri) {
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.isEmpty) return 'module';
    if (uri.host == 'cdn.jsdelivr.net' && segs.last == '+esm' && segs.length >= 2) {
      final candidate = segs[segs.length - 2];
      return _splitJsSpec(candidate).baseName;
    }
    if (uri.host == 'esm.sh') {
      final raw = segs.first.startsWith('@') && segs.length >= 2
          ? '${segs[0]}/${segs[1]}'
          : segs.last;
      final noExt = raw.replaceAll(
        RegExp(r'\.(mjs|js|wasm)$', caseSensitive: false),
        '',
      );
      final base = _splitJsSpec(noExt).baseName;
      if (base.isNotEmpty) return base;
    }
    final clean = segs.last
        .replaceAll(RegExp(r'\.(mjs|js|wasm)$', caseSensitive: false), '')
        .trim();
    return clean.isEmpty ? 'module' : clean;
  }
}
