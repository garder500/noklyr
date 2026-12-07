import 'dart:convert';
import 'dart:typed_data';

import 'package:noklyr/data/extensions/extension_models.dart';
import 'package:noklyr/data/sandbox/package_manager_service.dart';
import 'package:noklyr/data/skills/zip_extractor.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';

/// Manages VFS extensions located at `/extensions/<slug>/`.
///
/// Any directory containing a valid `/extensions/<slug>/manifest.json` is active
/// immediately unless its slug is listed in `/extensions/.disabled.json`.
class ExtensionsService {
  ExtensionsService({
    required this.workspace,
    this.packageManager,
  });

  final WorkspaceStore workspace;
  final PackageManagerService? packageManager;

  static const String _disabledFilePath = '/extensions/.disabled.json';

  Future<Set<String>> _readDisabledSlugs() async {
    await workspace.ensureInitialized();
    try {
      final res = await workspace.read(VfsPath.parse(_disabledFilePath));
      final decoded = jsonDecode(res.content);
      if (decoded is List) {
        return {for (final item in decoded) item.toString()};
      }
    } catch (_) {}
    return <String>{};
  }

  Future<void> _writeDisabledSlugs(Set<String> disabled) async {
    await workspace.ensureInitialized();
    final sorted = disabled.toList()..sort();
    await workspace.write(
      VfsPath.parse(_disabledFilePath),
      jsonEncode(sorted),
    );
  }

  Future<List<NoklyrExtension>> listExtensions() async {
    await workspace.ensureInitialized();
    final disabled = await _readDisabledSlugs();
    final entries = await workspace.list(VfsPath.parse('/extensions'), depth: 1);
    final result = <NoklyrExtension>[];

    for (final entry in entries) {
      if (!entry.isDir) continue;
      final ext = await _loadFromDir(
        entry.name,
        enabled: !disabled.contains(entry.name),
      );
      if (ext != null) result.add(ext);
    }

    result.sort(
      (a, b) => a.manifest.slug.toLowerCase().compareTo(
        b.manifest.slug.toLowerCase(),
      ),
    );
    return result;
  }

  Future<List<NoklyrExtension>> listActiveExtensions() async {
    final all = await listExtensions();
    return [for (final ext in all) if (ext.enabled) ext];
  }

  Future<NoklyrExtension?> getExtension(String slug) async {
    await workspace.ensureInitialized();
    final clean = sanitizeExtensionSlug(slug);
    final disabled = await _readDisabledSlugs();
    return _loadFromDir(clean, enabled: !disabled.contains(clean));
  }

  Future<NoklyrExtension?> _loadFromDir(
    String dirName, {
    required bool enabled,
  }) async {
    final manifestPath = VfsPath.parse('/extensions/$dirName/manifest.json');
    final VfsReadResult rawManifest;
    try {
      rawManifest = await workspace.read(manifestPath, maxChars: 256 * 1024);
    } on VfsException catch (e) {
      if (e.code == VfsErrorCode.notFound) return null;
      rethrow;
    }
    if (rawManifest.isBinary) return null;

    final ExtensionManifest manifest;
    try {
      final decoded = jsonDecode(rawManifest.content);
      if (decoded is! Map<String, dynamic>) return null;
      manifest = ExtensionManifest.fromJson(
        decoded,
        fallbackSlug: dirName,
      );
    } catch (_) {
      return null;
    }

    final rootPath = '/extensions/$dirName';
    final listed = await workspace.list(VfsPath.parse(rootPath), depth: 4);
    final relFiles = <String>[
      for (final e in listed)
        if (!e.isDir && e.path.startsWith('$rootPath/'))
          e.path.substring(rootPath.length + 1),
    ];

    final hasSkill = relFiles.any((f) => f == 'SKILL.md');
    final uiEntry = manifest.ui?.entry;
    final hasUi = uiEntry != null && relFiles.contains(uiEntry);

    return NoklyrExtension(
      manifest: ExtensionManifest(
        slug: dirName,
        name: manifest.name,
        version: manifest.version,
        description: manifest.description,
        icon: manifest.icon,
        badge: manifest.badge,
        permissions: manifest.permissions,
        dependencies: manifest.dependencies,
        tools: manifest.tools,
        ui: manifest.ui,
      ),
      enabled: enabled,
      hasSkill: hasSkill,
      hasUi: hasUi,
      rootVfsPath: rootPath,
      files: List.unmodifiable(relFiles),
    );
  }

  Future<void> setEnabled(String slug, bool enabled) async {
    final clean = sanitizeExtensionSlug(slug);
    final disabled = await _readDisabledSlugs();
    if (enabled) {
      disabled.remove(clean);
    } else {
      disabled.add(clean);
    }
    await _writeDisabledSlugs(disabled);
  }

  Future<bool> deleteExtension(String slug) async {
    final clean = sanitizeExtensionSlug(slug);
    final disabled = await _readDisabledSlugs();
    if (disabled.remove(clean)) {
      await _writeDisabledSlugs(disabled);
    }
    return workspace.delete(VfsPath.parse('/extensions/$clean'));
  }

  /// Reads the script source for a tool declared by [ext].
  Future<String> readToolScript(
    NoklyrExtension ext,
    ExtensionToolDef tool,
  ) async {
    final path = VfsPath.parse('${ext.rootVfsPath}/${tool.entry}');
    final read = await workspace.read(path, maxChars: 512 * 1024);
    if (read.isBinary) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Tool script "${tool.entry}" cannot be binary.',
        path: path.normalized,
      );
    }
    return read.content;
  }

  /// Reads an extension's HTML entrypoint file (`ui/index.html` or declared entry).
  Future<String> readUiHtml(NoklyrExtension ext) async {
    final entry = ext.manifest.ui?.entry ?? 'ui/index.html';
    final path = VfsPath.parse('${ext.rootVfsPath}/$entry');
    final read = await workspace.read(path, maxChars: 1024 * 1024);
    if (read.isBinary) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'UI entry "$entry" cannot be binary.',
        path: path.normalized,
      );
    }
    return read.content;
  }

  /// Imports a `.zip` bundle containing `manifest.json` (at root or under `<dir>/manifest.json`).
  Future<NoklyrExtension> importFromZipBytes(
    Uint8List zipBytes, {
    String? slugOverride,
  }) async {
    final entries = ZipExtractor.extract(zipBytes);
    final manifestKey = entries.keys.firstWhere(
      (k) => k == 'manifest.json',
      orElse: () => entries.keys.firstWhere(
        (k) => k.endsWith('/manifest.json') && k.split('/').length == 2,
        orElse: () => throw const FormatException(
          'Aucun fichier manifest.json trouvé dans l’archive ZIP.',
        ),
      ),
    );

    final slash = manifestKey.lastIndexOf('/');
    final rootPrefix = slash == -1 ? '' : manifestKey.substring(0, slash + 1);
    final dirSlug = slash == -1 ? null : manifestKey.substring(0, slash);

    final manifestMap = jsonDecode(utf8.decode(entries[manifestKey]!));
    if (manifestMap is! Map<String, dynamic>) {
      throw const FormatException('manifest.json invalide (objet JSON attendu).');
    }
    final parsed = ExtensionManifest.fromJson(
      manifestMap,
      fallbackSlug: dirSlug,
    );

    final slug = sanitizeExtensionSlug(
      slugOverride?.trim().isNotEmpty == true
          ? slugOverride!
          : (parsed.slug.isNotEmpty ? parsed.slug : (dirSlug ?? parsed.name)),
    );

    final stagedFiles = <String, Uint8List>{};
    for (final entry in entries.entries) {
      if (rootPrefix.isNotEmpty && !entry.key.startsWith(rootPrefix)) {
        continue;
      }
      final rel = rootPrefix.isEmpty
          ? entry.key
          : entry.key.substring(rootPrefix.length);
      if (rel.isEmpty) continue;
      PackageManagerService.validateArchiveEntrySafety(rel);
      stagedFiles[rel] = entry.value;
    }

    // Normalize slug inside stored manifest.json to match directory name.
    final normalizedManifest = ExtensionManifest(
      slug: slug,
      name: parsed.name,
      version: parsed.version,
      description: parsed.description,
      icon: parsed.icon,
      badge: parsed.badge,
      permissions: parsed.permissions,
      dependencies: parsed.dependencies,
      tools: parsed.tools,
      ui: parsed.ui,
    );
    stagedFiles['manifest.json'] = Uint8List.fromList(
      utf8.encode(
        const JsonEncoder.withIndent('  ').convert(normalizedManifest.toJson()),
      ),
    );

    final extRoot = VfsPath.parse('/extensions/$slug');
    await workspace.delete(extRoot);
    for (final item in stagedFiles.entries) {
      final target = VfsPath.parse('/extensions/$slug/${item.key}');
      await workspace.writeBytes(target, item.value);
    }

    await setEnabled(slug, true);
    final loaded = await getExtension(slug);
    if (loaded == null) {
      throw StateError('Impossible de charger l’extension /$slug après import.');
    }
    return loaded;
  }

  /// Exports `/extensions/<slug>/` into a pure-Dart compressed ZIP archive.
  Future<Uint8List> exportToZipBytes(
    String slug, {
    bool includeData = false,
  }) async {
    final ext = await getExtension(slug);
    if (ext == null) {
      throw ArgumentError('Extension « $slug » introuvable.');
    }

    final zipEntries = <String, List<int>>{};
    for (final rel in ext.files) {
      if (!includeData && (rel == 'data' || rel.startsWith('data/'))) {
        continue;
      }
      if (rel.split('/').any((s) => s.startsWith('.'))) continue;
      final bytes = await workspace.readBytes(
        VfsPath.parse('/extensions/${ext.slug}/$rel'),
      );
      zipEntries['${ext.slug}/$rel'] = bytes;
    }
    return ZipExtractor.buildZip(zipEntries);
  }

  /// Checks which declared Python and JS dependencies are not yet installed.
  Future<MissingExtensionDependencies> checkMissingDependencies(
    NoklyrExtension ext,
  ) async {
    final pm = packageManager;
    final deps = ext.manifest.dependencies;
    if (pm == null || deps.isEmpty) {
      return const MissingExtensionDependencies();
    }
    final missingPy = <String>[];
    for (final py in deps.python) {
      if (!await pm.isInstalled(py, PackageEcosystem.python)) {
        missingPy.add(py);
      }
    }
    final missingJs = <String>[];
    for (final js in deps.js) {
      if (!await pm.isInstalled(js, PackageEcosystem.js)) {
        missingJs.add(js);
      }
    }
    return MissingExtensionDependencies(
      python: List.unmodifiable(missingPy),
      js: List.unmodifiable(missingJs),
    );
  }

  /// Installs all missing Python and JS dependencies declared by [slug].
  Future<List<PackageInstallResult>> installDependencies(String slug) async {
    final pm = packageManager;
    if (pm == null) {
      throw StateError('PackageManagerService indisponible.');
    }
    final ext = await getExtension(slug);
    if (ext == null) {
      throw ArgumentError('Extension « $slug » introuvable.');
    }
    final missing = await checkMissingDependencies(ext);
    final results = <PackageInstallResult>[];
    for (final py in missing.python) {
      results.add(await pm.installPython(packageName: py));
    }
    for (final js in missing.js) {
      results.add(await pm.installJs(packageName: js));
    }
    return results;
  }
}
