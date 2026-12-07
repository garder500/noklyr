import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/vfs/context_truncation.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:path/path.dart' as p;

/// Real on-disk workspace storing `/SOUL.md`, `/MEMORY.md`, `/skills/`,
/// `/plans/`, `/projects/`, `/minigames/`, and `/artifacts/`.
class WorkspaceStore {
  WorkspaceStore({
    required this.rootDir,
    this.maxReadBytes = VfsLimits.defaultMaxReadBytes,
  });

  final Directory rootDir;
  final int maxReadBytes;
  bool _initialized = false;
  Future<void>? _migrationInFlight;

  static const List<String> standardDirectories = [
    'skills',
    'extensions',
    'plans',
    'projects',
    'minigames',
    'artifacts',
  ];

  static const String _migrationMarker = '.migrated_v1';
  static const int _maxGrepBytes = 512 * 1024;

  static const String defaultSoulTemplate = '''# Noklyr SOUL

Tu es l'assistant personnel Noklyr de l'utilisateur, orienté action, précision technique et sobriété.

## Règles
- Vérifie les fichiers existants avant d'éditer.
- Privilégie des modifications ciblées et vérifiables.
- Ne divulgue jamais de secrets ni de clés privées.
''';

  /// Creates the workspace directory structure and starter `/SOUL.md` + `/MEMORY.md`.
  Future<void> ensureInitialized() async {
    if (_initialized && rootDir.existsSync()) return;
    if (!await rootDir.exists()) {
      await rootDir.create(recursive: true);
    }
    for (final dirName in standardDirectories) {
      final sub = Directory(p.join(rootDir.path, dirName));
      if (!await sub.exists()) {
        await sub.create(recursive: true);
      }
    }
    final soulFile = File(p.join(rootDir.path, 'SOUL.md'));
    if (!await soulFile.exists()) {
      await _atomicWriteFile(soulFile, defaultSoulTemplate);
    }
    final memoryFile = File(p.join(rootDir.path, 'MEMORY.md'));
    if (!await memoryFile.exists()) {
      await _atomicWriteFile(memoryFile, '# Noklyr Memory\n\n');
    }
    _initialized = true;
  }

  /// Idempotently exports legacy Drift records (Memory, text/SVG Artifacts,
  /// Mini-Games) into the on-disk workspace without mutating Drift tables.
  /// Concurrent calls coalesce via [_migrationInFlight], and `.migrated_v1`
  /// is written last so partial failures retry cleanly without duplicating data.
  Future<void> migrateFromDriftOnce({
    AgentRepository? agentRepository,
    ArtifactsRepository? artifactsRepository,
    MiniGamesRepository? miniGamesRepository,
  }) async {
    final existingFlight = _migrationInFlight;
    if (existingFlight != null) {
      await existingFlight;
      return;
    }
    final flight = _runMigration(
      agentRepository: agentRepository,
      artifactsRepository: artifactsRepository,
      miniGamesRepository: miniGamesRepository,
    );
    _migrationInFlight = flight;
    try {
      await flight;
    } finally {
      if (identical(_migrationInFlight, flight)) {
        _migrationInFlight = null;
      }
    }
  }

  Future<void> _runMigration({
    AgentRepository? agentRepository,
    ArtifactsRepository? artifactsRepository,
    MiniGamesRepository? miniGamesRepository,
  }) async {
    await ensureInitialized();
    final marker = File(p.join(rootDir.path, _migrationMarker));
    if (await marker.exists()) return;

    if (agentRepository != null) {
      final entries = await agentRepository.listMemory();
      if (entries.isNotEmpty) {
        final memoryFile = File(p.join(rootDir.path, 'MEMORY.md'));
        final existing = await memoryFile.exists()
            ? await memoryFile.readAsString()
            : '# Noklyr Memory\n\n';
        final buf = StringBuffer(existing.trimRight());
        if (!existing.contains('## Imported Vault Memory')) {
          buf.writeln('\n\n## Imported Vault Memory');
        }
        var changed = false;
        for (final entry in entries) {
          final keyMarker = '- **${entry.key}**:';
          if (!existing.contains(keyMarker) &&
              !existing.contains('- **${entry.key}**')) {
            final cleanVal = entry.value.replaceAll('\n', ' ').trim();
            buf.writeln('- **${entry.key}**: $cleanVal');
            changed = true;
          }
        }
        if (changed) {
          await _atomicWriteFile(memoryFile, '${buf.toString().trimRight()}\n');
        }
      }
    }

    if (artifactsRepository != null) {
      final artifacts = await artifactsRepository.listAll();
      for (final art in artifacts) {
        if (art.isBase64 || art.content.isEmpty) continue;
        final scopeSeg = art.scope == ArtifactScope.global
            ? 'global'
            : '${art.scope.name}/${_safeSlug(art.scopeId.isEmpty ? 'default' : art.scopeId)}';
        final fileName = _safeFilePath(art.name);
        if (fileName.isEmpty) continue;
        final parsed = VfsPath.parse('/artifacts/$scopeSeg/$fileName');
        final target = File(_resolveConfinedPath(parsed));
        if (!await target.exists()) {
          await _atomicWriteFile(target, art.content);
        }
      }
    }

    if (miniGamesRepository != null) {
      final games = await miniGamesRepository.listGames();
      for (final game in games) {
        final baseSlug = _safeSlug(game.title.isEmpty ? game.id : game.title);
        var slug = baseSlug;
        var dir = Directory(p.join(rootDir.path, 'minigames', slug));
        var metaFile = File(p.join(dir.path, 'meta.json'));
        if (await metaFile.exists()) {
          try {
            final decoded = jsonDecode(await metaFile.readAsString());
            if (decoded is Map &&
                decoded['id'] != null &&
                decoded['id'].toString() != game.id) {
              final shortId = _safeSlug(
                game.id.length > 8 ? game.id.substring(0, 8) : game.id,
              );
              slug = '${baseSlug}_$shortId';
              dir = Directory(p.join(rootDir.path, 'minigames', slug));
              metaFile = File(p.join(dir.path, 'meta.json'));
            }
          } catch (_) {
            // Keep existing folder if unreadable; avoid overwriting user files.
          }
        }
        final htmlFile = File(p.join(dir.path, 'index.html'));
        if (!await htmlFile.exists()) {
          await _atomicWriteFile(htmlFile, game.htmlCode);
        }
        if (!await metaFile.exists()) {
          await _atomicWriteFile(
            metaFile,
            const JsonEncoder.withIndent('  ').convert({
              'id': game.id,
              'title': game.title,
              'category': game.category,
              'description': game.description,
              'high_score': game.highScore,
              'created_by': game.createdBy,
            }),
          );
        }
      }
    }

    await _atomicWriteFile(
      marker,
      'migrated_at=${DateTime.now().toUtc().toIso8601String()}\n',
    );
  }

  Future<List<VfsEntry>> list(
    VfsPath path, {
    int depth = 1,
    bool includeHidden = false,
  }) async {
    await ensureInitialized();
    final targetPath = _resolveConfinedPath(path);
    final entityType = await FileSystemEntity.type(targetPath, followLinks: true);
    if (entityType == FileSystemEntityType.notFound) {
      throw VfsException(
        VfsErrorCode.notFound,
        'Directory not found.',
        path: path.normalized,
      );
    }
    if (entityType == FileSystemEntityType.file) {
      final stat = await File(targetPath).stat();
      return [
        VfsEntry(
          path: path.normalized,
          name: path.segments.isEmpty ? '/' : path.segments.last,
          isDir: false,
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
          mountKind: VfsMountKind.workspace,
        ),
      ];
    }

    final maxDepth = depth.clamp(1, 5);
    final out = <VfsEntry>[];
    await _walkList(
      Directory(targetPath),
      currentVfsPrefix: path.normalized,
      remainingDepth: maxDepth,
      includeHidden: includeHidden,
      out: out,
    );
    return out;
  }

  Future<void> _walkList(
    Directory dir, {
    required String currentVfsPrefix,
    required int remainingDepth,
    required bool includeHidden,
    required List<VfsEntry> out,
  }) async {
    final children = await dir.list(followLinks: false).toList();
    final mapped = <({VfsEntry entry, Directory? subdir})>[];

    for (final entity in children) {
      final name = p.basename(entity.path);
      if (!includeHidden && name.startsWith('.')) continue;
      if (entity is Link) continue; // Do not follow symlinks outside confinement.
      final vfsChild =
          currentVfsPrefix == '/' ? '/$name' : '$currentVfsPrefix/$name';
      final stat = await entity.stat();
      final isDir = entity is Directory;
      mapped.add((
        entry: VfsEntry(
          path: vfsChild,
          name: name,
          isDir: isDir,
          sizeBytes: isDir ? 0 : stat.size,
          modifiedAt: stat.modified,
          mountKind: VfsMountKind.workspace,
        ),
        subdir: isDir ? entity : null,
      ));
    }

    mapped.sort((a, b) {
      if (a.entry.isDir != b.entry.isDir) return a.entry.isDir ? -1 : 1;
      return a.entry.name.toLowerCase().compareTo(b.entry.name.toLowerCase());
    });

    for (final item in mapped) {
      out.add(item.entry);
      if (item.subdir != null && remainingDepth > 1) {
        await _walkList(
          item.subdir!,
          currentVfsPrefix: item.entry.path,
          remainingDepth: remainingDepth - 1,
          includeHidden: includeHidden,
          out: out,
        );
      }
    }
  }

  Future<List<VfsEntry>> glob(String pattern, {VfsPath? basePath}) async {
    await ensureInitialized();
    final root = basePath ?? VfsPath.parse('/');
    final entries = await list(root, depth: 5);
    return [
      for (final entry in entries)
        if (!entry.isDir && VfsPath.matchGlob(pattern, entry.path)) entry,
    ];
  }

  Future<VfsReadResult> read(
    VfsPath path, {
    int? startLine,
    int? endLine,
    int maxChars = 32000,
  }) async {
    await ensureInitialized();
    final filePath = _resolveConfinedPath(path);
    final file = File(filePath);
    if (!await file.exists()) {
      throw VfsException(
        VfsErrorCode.notFound,
        'File not found.',
        path: path.normalized,
      );
    }
    final stat = await file.stat();
    if (stat.size > maxReadBytes) {
      throw VfsException(
        VfsErrorCode.fileTooLarge,
        'File exceeds max readable size (${stat.size} bytes > $maxReadBytes bytes).',
        path: path.normalized,
      );
    }
    final bytes = await file.readAsBytes();
    return decodeReadResult(
      path: path.normalized,
      bytes: bytes,
      startLine: startLine,
      endLine: endLine,
      maxChars: maxChars,
    );
  }

  Future<Uint8List> readBytes(VfsPath path) async {
    await ensureInitialized();
    final filePath = _resolveConfinedPath(path);
    final file = File(filePath);
    if (!await file.exists()) {
      throw VfsException(
        VfsErrorCode.notFound,
        'File not found.',
        path: path.normalized,
      );
    }
    final stat = await file.stat();
    if (stat.size > maxReadBytes) {
      throw VfsException(
        VfsErrorCode.fileTooLarge,
        'File exceeds max readable size (${stat.size} bytes > $maxReadBytes bytes).',
        path: path.normalized,
      );
    }
    return file.readAsBytes();
  }

  /// Shared helper to slice UTF-8 text or flag binary payloads across mounts.
  static VfsReadResult decodeReadResult({
    required String path,
    required List<int> bytes,
    int? startLine,
    int? endLine,
    int maxChars = 32000,
  }) {
    late final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      return VfsReadResult(
        path: path,
        content: '[binary file · ${bytes.length} bytes]',
        isBinary: true,
        totalLines: 0,
        startLine: 1,
        endLine: 0,
        totalBytes: bytes.length,
      );
    }

    final lines = const LineSplitter().convert(text);
    final totalLines = lines.length;
    if (totalLines == 0) {
      return VfsReadResult(
        path: path,
        content: '',
        totalLines: 0,
        startLine: 1,
        endLine: 0,
        totalBytes: bytes.length,
      );
    }

    final start = (startLine ?? 1).clamp(1, totalLines);
    final end = (endLine ?? totalLines).clamp(start, totalLines);
    final sliced = lines.sublist(start - 1, end).join('\n');
    final trunc = ContextTruncation.truncateText(
      sliced,
      maxChars: maxChars,
      hint: 'use start_line/end_line to read more',
    );

    return VfsReadResult(
      path: path,
      content: trunc.text,
      totalLines: totalLines,
      startLine: start,
      endLine: end,
      truncated: trunc.truncated,
      omittedLines: trunc.omittedLines,
      omittedBytes: trunc.omittedBytes,
      totalBytes: bytes.length,
    );
  }

  Future<VfsEntry> write(VfsPath path, String content) async {
    await ensureInitialized();
    if (path.isRoot) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Cannot overwrite workspace root.',
        path: path.normalized,
      );
    }
    final targetPath = _resolveConfinedPath(path);
    final file = File(targetPath);
    await _atomicWriteFile(file, content);
    final stat = await file.stat();
    return VfsEntry(
      path: path.normalized,
      name: path.segments.last,
      isDir: false,
      sizeBytes: stat.size,
      modifiedAt: stat.modified,
      mountKind: VfsMountKind.workspace,
    );
  }

  Future<VfsEntry> writeBytes(VfsPath path, List<int> bytes) async {
    await ensureInitialized();
    if (path.isRoot) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Cannot overwrite workspace root.',
        path: path.normalized,
      );
    }
    final targetPath = _resolveConfinedPath(path);
    final file = File(targetPath);
    await _atomicWriteBytes(file, bytes);
    final stat = await file.stat();
    return VfsEntry(
      path: path.normalized,
      name: path.segments.last,
      isDir: false,
      sizeBytes: stat.size,
      modifiedAt: stat.modified,
      mountKind: VfsMountKind.workspace,
    );
  }

  Future<VfsEditResult> edit(
    VfsPath path, {
    required String oldText,
    required String newText,
    bool replaceAll = false,
  }) async {
    if (oldText.isEmpty) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'old_text must be non-empty.',
        path: path.normalized,
      );
    }
    await ensureInitialized();
    final filePath = _resolveConfinedPath(path);
    final file = File(filePath);
    if (!await file.exists()) {
      throw VfsException(
        VfsErrorCode.notFound,
        'File not found.',
        path: path.normalized,
      );
    }
    final stat = await file.stat();
    if (stat.size > maxReadBytes) {
      throw VfsException(
        VfsErrorCode.fileTooLarge,
        'File exceeds max editable size (${stat.size} bytes > $maxReadBytes bytes).',
        path: path.normalized,
      );
    }
    final bytes = await file.readAsBytes();
    late final String original;
    try {
      original = utf8.decode(bytes);
    } on FormatException {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Cannot text-edit a binary file.',
        path: path.normalized,
      );
    }

    final edited = applyTextEdit(
      path: path.normalized,
      original: original,
      oldText: oldText,
      newText: newText,
      replaceAll: replaceAll,
    );
    await write(path, edited.updated);
    return edited.result;
  }

  /// Applies exact text replacement and formats a compact unified diff.
  static ({String updated, VfsEditResult result}) applyTextEdit({
    required String path,
    required String original,
    required String oldText,
    required String newText,
    bool replaceAll = false,
  }) {
    if (oldText.isEmpty) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'old_text must be non-empty.',
        path: path,
      );
    }
    if (!original.contains(oldText)) {
      throw VfsException(
        VfsErrorCode.notFound,
        'old_text not found in $path.',
        path: path,
      );
    }

    int count;
    String updated;
    if (replaceAll) {
      count = oldText.allMatches(original).length;
      updated = original.replaceAll(oldText, newText);
    } else {
      count = 1;
      updated = original.replaceFirst(oldText, newText);
    }

    final diff = buildCompactDiff(path, original, updated);
    return (
      updated: updated,
      result: VfsEditResult(path: path, replacements: count, diff: diff),
    );
  }

  static String buildCompactDiff(String path, String before, String after) {
    final oldLines = const LineSplitter().convert(before);
    final newLines = const LineSplitter().convert(after);
    var prefix = 0;
    while (prefix < oldLines.length &&
        prefix < newLines.length &&
        oldLines[prefix] == newLines[prefix]) {
      prefix++;
    }
    var oldEnd = oldLines.length;
    var newEnd = newLines.length;
    while (oldEnd > prefix &&
        newEnd > prefix &&
        oldLines[oldEnd - 1] == newLines[newEnd - 1]) {
      oldEnd--;
      newEnd--;
    }

    final ctxStart = (prefix - 2).clamp(0, prefix);
    final oldCtxEnd = (oldEnd + 2).clamp(oldEnd, oldLines.length);
    final newCtxEnd = (newEnd + 2).clamp(newEnd, newLines.length);

    final buf = StringBuffer()
      ..writeln('--- a$path')
      ..writeln('+++ b$path')
      ..writeln(
        '@@ -${ctxStart + 1},${oldCtxEnd - ctxStart} '
        '+${ctxStart + 1},${newCtxEnd - ctxStart} @@',
      );
    for (var i = ctxStart; i < prefix; i++) {
      buf.writeln(' ${oldLines[i]}');
    }
    for (var i = prefix; i < oldEnd; i++) {
      buf.writeln('-${oldLines[i]}');
    }
    for (var i = prefix; i < newEnd; i++) {
      buf.writeln('+${newLines[i]}');
    }
    for (var i = oldEnd; i < oldCtxEnd; i++) {
      buf.writeln(' ${oldLines[i]}');
    }
    return buf.toString().trimRight();
  }

  /// Compiles a grep regex, falling back to literal match on invalid patterns.
  static RegExp compileSearchRegex(String pattern) {
    try {
      return RegExp(pattern);
    } on FormatException {
      return RegExp(RegExp.escape(pattern));
    }
  }

  Future<List<VfsSearchMatch>> grep(
    String pattern, {
    VfsPath? basePath,
    String? globPattern,
    int maxMatches = 100,
  }) async {
    final detailed = await grepDetailed(
      pattern,
      basePath: basePath,
      globPattern: globPattern,
      maxMatches: maxMatches,
    );
    return detailed.matches;
  }

  Future<VfsGrepResult> grepDetailed(
    String pattern, {
    VfsPath? basePath,
    String? globPattern,
    int maxMatches = 100,
    int maxOutputChars = VfsLimits.defaultMaxGrepOutputChars,
  }) async {
    await ensureInitialized();
    final root = basePath ?? VfsPath.parse('/');
    final regex = compileSearchRegex(pattern);

    final entries = await list(root, depth: 5);
    final matches = <VfsSearchMatch>[];
    var totalChars = 0;
    var omittedMatches = 0;
    var omittedBytes = 0;
    var truncated = false;
    var filesScanned = 0;
    var skippedLargeFiles = 0;

    for (final entry in entries) {
      if (entry.isDir) continue;
      if (globPattern != null &&
          globPattern.trim().isNotEmpty &&
          !VfsPath.matchGlob(globPattern, entry.path)) {
        continue;
      }
      if (entry.sizeBytes > _maxGrepBytes) {
        skippedLargeFiles++;
        continue;
      }
      final file = File(_resolveConfinedPath(VfsPath.parse(entry.path)));
      if (!await file.exists()) continue;
      filesScanned++;
      final bytes = await file.readAsBytes();
      if (bytes.contains(0)) continue; // Skip binary files.
      final String text;
      try {
        text = utf8.decode(bytes);
      } on FormatException {
        continue;
      }
      final lines = const LineSplitter().convert(text);
      for (var i = 0; i < lines.length; i++) {
        if (!regex.hasMatch(lines[i])) continue;
        final clipped = ContextTruncation.truncateSingleLine(
          lines[i],
          maxChars: VfsLimits.defaultMaxGrepLineChars,
        );
        final estimatedEntryChars = entry.path.length + clipped.length + 32;
        if (matches.length >= maxMatches ||
            (matches.isNotEmpty && totalChars + estimatedEntryChars > maxOutputChars)) {
          truncated = true;
          omittedMatches++;
          omittedBytes += utf8.encode(lines[i]).length;
          continue;
        }
        matches.add(
          VfsSearchMatch(
            path: entry.path,
            lineNumber: i + 1,
            line: clipped,
          ),
        );
        totalChars += estimatedEntryChars;
      }
    }

    return VfsGrepResult(
      matches: matches,
      truncated: truncated,
      omittedMatches: omittedMatches,
      omittedBytes: omittedBytes,
      filesScanned: filesScanned,
      skippedLargeFiles: skippedLargeFiles,
      note: truncated
          ? '$omittedMatches match(es) ($omittedBytes bytes) omitted; narrow base_path or glob.'
          : null,
    );
  }

  Future<bool> delete(VfsPath path) async {
    await ensureInitialized();
    if (path.isRoot) {
      throw VfsException(
        VfsErrorCode.permissionDenied,
        'Cannot delete workspace root.',
        path: path.normalized,
      );
    }
    final targetPath = _resolveConfinedPath(path);
    final type = await FileSystemEntity.type(targetPath, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      return false;
    }
    if (type == FileSystemEntityType.directory) {
      await Directory(targetPath).delete(recursive: true);
    } else {
      await File(targetPath).delete();
    }
    return true;
  }

  String _resolveConfinedPath(VfsPath path) {
    final canonicalRoot = rootDir.resolveSymbolicLinksSync();
    final candidate = path.segments.isEmpty
        ? canonicalRoot
        : p.joinAll([canonicalRoot, ...path.segments]);

    // Walk up to the deepest existing ancestor and verify symlink confinement.
    var probe = candidate;
    while (true) {
      final type = FileSystemEntity.typeSync(probe, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        final resolved = FileSystemEntity.isDirectorySync(probe)
            ? Directory(probe).resolveSymbolicLinksSync()
            : File(probe).resolveSymbolicLinksSync();
        final inside = resolved == canonicalRoot ||
            resolved.startsWith('$canonicalRoot${Platform.pathSeparator}');
        if (!inside) {
          throw VfsException(
            VfsErrorCode.pathTraversal,
            'Target path escapes workspace root via symlink.',
            path: path.normalized,
          );
        }
        break;
      }
      final parent = p.dirname(probe);
      if (parent == probe) break;
      probe = parent;
    }

    return candidate;
  }

  static Future<void> _atomicWriteFile(File target, String content) async {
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

  static Future<void> _atomicWriteBytes(File target, List<int> bytes) async {
    if (!await target.parent.exists()) {
      await target.parent.create(recursive: true);
    }
    final tmp = File(
      '${target.path}.tmp.$pid.${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(target.path);
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      rethrow;
    }
  }

  static String _safeSlug(String raw) {
    final lower = raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]+'), '_');
    final clean = lower.replaceAll(RegExp(r'^_+|_+$'), '');
    return clean.isEmpty ? 'item' : clean;
  }

  static String _safeFilePath(String raw) {
    return raw
        .trim()
        .replaceAll('\\', '/')
        .split('/')
        .where((s) => s.isNotEmpty && s != '.' && s != '..')
        .join('/');
  }
}