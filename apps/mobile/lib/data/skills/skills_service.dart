import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:noklyr/data/extensions/extensions_service.dart';
import 'package:noklyr/data/skills/skill_models.dart';
import 'package:noklyr/data/skills/zip_extractor.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Manages Claude Code Skills stored in `/skills/<slug>/SKILL.md`, plus
/// starter installation, URL/GitHub import, ZIP import, progressive prompt
/// indexing, and `/<slug>` slash-command resolution.
class SkillsService {
  SkillsService({
    required this.workspace,
    ExtensionsService? extensionsService,
    http.Client? httpClient,
  }) : _extensions = extensionsService ?? ExtensionsService(workspace: workspace),
       _http = httpClient ?? http.Client();

  final WorkspaceStore workspace;
  final ExtensionsService _extensions;
  final http.Client _http;

  static const String _disabledFilePath = '/skills/.disabled.json';
  static const int maxFrontmatterReadChars = 4096;
  static const int maxPromptIndexChars = 6000;

  static const List<SkillStarterTemplate> starterCatalog = [
    SkillStarterTemplate(
      slug: 'code-review',
      name: 'Code Review',
      description: 'Audit ciblé de qualité, sécurité, bugs et tests sur fichiers workspace.',
      tags: ['dev', 'quality'],
      rawMarkdown: '''---
name: Code Review
description: Audit ciblé de qualité, sécurité, régression et couverture de tests.
allowed-tools: [fs_ls, fs_glob, fs_read, fs_grep, sandbox_exec]
tags: [dev, quality]
---
# Workflow Code Review

1. Liste et lis les fichiers modifiés avec `fs_ls`, `fs_grep` et `fs_read`.
2. Vérifie en priorité :
   - bugs logiques et cas limites (`null`, bornes, accès concurrents),
   - sécurité (path traversal, secrets, échappement),
   - duplication de logique inutile et lisibilité,
   - couverture de tests réels via `sandbox_exec`.
3. Classe tes retours en **Bloquant**, **À améliorer** et **Vérifié**, avec chemins et numéros de lignes exacts.
''',
    ),
    SkillStarterTemplate(
      slug: 'ssh-audit',
      name: 'SSH Infra Audit',
      description: 'Diagnostic système lecture seule d’un nœud Linux (/nodes + SSH).',
      tags: ['infra', 'ssh'],
      rawMarkdown: '''---
name: SSH Infra Audit
description: Diagnostic lecture seule CPU, RAM, disque, services systemd et journaux récents.
allowed-tools: [fs_ls, fs_read, noklyr_list_nodes, noklyr_ssh_probe_metrics, noklyr_ssh_exec_readonly]
tags: [infra, ssh]
---
# Audit Infrastructure SSH

1. Liste les nœuds avec `noklyr_list_nodes` ou `fs_ls /nodes`.
2. Relève les métriques (`noklyr_ssh_probe_metrics`) et inspecte `/nodes/<node>/etc/...` ou les journaux (`journalctl -n 50 --no-pager`).
3. N'exécute aucune modification destructive sans validation explicite ; livre un résumé concis des anomalies et remédiations proposées.
''',
    ),
    SkillStarterTemplate(
      slug: 'minigame-qa',
      name: 'Mini-Game & UI QA',
      description: 'Validation visuelle et scénarios interactifs WebView headless.',
      tags: ['ui', 'sandbox'],
      rawMarkdown: '''---
name: Mini-Game & UI QA
description: Vérifie rendu, console navigateur, overflow horizontal et interactions DOM en WebView headless.
allowed-tools: [fs_read, fs_edit, sandbox_test_ui]
tags: [ui, sandbox]
---
# Boucle QA WebView Headless

1. Lance `sandbox_test_ui` sur le fichier HTML (`/projects/.../index.html`) ou Mini-Game cible avec `viewport: "mobile_portrait"` et des étapes `steps` (`wait_for`, `click`, `assert_exists`).
2. Vérifie `horizontal_overflow_px == 0`, `console_errors == []`, `non_blank_percent > 5` et inspecte visuellement la capture PNG retournée.
3. Si un défaut visuel ou JS apparaît, corrige avec `fs_edit` puis relance `sandbox_test_ui` jusqu'au vert complet.
''',
    ),
    SkillStarterTemplate(
      slug: 's3-organizer',
      name: 'S3 Discovery & Audit',
      description: 'Exploration multi-buckets /s3/, inventaire taille/fichiers et rangement.',
      tags: ['s3', 'storage'],
      rawMarkdown: '''---
name: S3 Discovery & Audit
description: Explore les comptes /s3/<compte> (mode discovery), recense objets/préfixes et vérifie les conventions.
allowed-tools: [fs_ls, fs_glob, fs_read, noklyr_s3_presign_url]
tags: [s3, storage]
---
# Workflow S3 File-Driven

1. Appelle `fs_ls /s3` puis `fs_ls /s3/<compte>` pour découvrir les buckets disponibles.
2. Parcourt les préfixes avec `fs_ls` (`depth: 2`) ou `fs_glob`, sans télécharger de gros binaires inutilement.
3. Ne propose d'écriture ou de suppression S3 qu'après avoir confirmé le bucket et la clé exacte.
''',
    ),
    SkillStarterTemplate(
      slug: 'python-data-analysis',
      name: 'Python Workspace Analysis',
      description: 'Analyse CSV/JSON/logs en Python Pyodide WASM monté sur le workspace.',
      tags: ['python', 'data'],
      rawMarkdown: '''---
name: Python Workspace Analysis
description: Exécute des scripts Python hors-ligne dans Pyodide WASM sur les fichiers du workspace.
allowed-tools: [fs_ls, fs_read, sandbox_exec]
tags: [python, data]
---
# Analyse Python (Pyodide WASM)

1. Localise les données dans `/artifacts/` ou `/projects/` via `fs_ls` / `fs_glob`.
2. Exécute `sandbox_exec` avec `runtime: "python"` : le workspace est monté sous `/workspace`, utilise `open(...)` relatif à `cwd` ou `import noklyr_fs`.
3. Si Pyodide n'est pas installé, informe l'utilisateur qu'il peut le télécharger dans *Réglages → Runtimes Sandbox*.
''',
    ),
  ];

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

  Future<List<SkillDocument>> listSkills() async {
    await workspace.ensureInitialized();
    final disabled = await _readDisabledSlugs();
    final skillRoot = VfsPath.parse('/skills');
    final entries = await workspace.list(skillRoot, depth: 1);
    final docs = <SkillDocument>[];
    final seenSlugs = <String>{};

    for (final entry in entries) {
      if (!entry.isDir) continue;
      final slug = entry.name;
      final doc = await _loadSkillFromDir(
        slug,
        enabled: !disabled.contains(slug),
      );
      if (doc != null) {
        docs.add(doc);
        seenSlugs.add(slug.toLowerCase());
      }
    }

    final activeExtensions = await _extensions.listActiveExtensions();
    for (final ext in activeExtensions) {
      if (!ext.hasSkill || seenSlugs.contains(ext.slug.toLowerCase())) continue;
      final doc = await _loadExtensionSkill(ext.slug);
      if (doc != null) {
        docs.add(doc);
        seenSlugs.add(ext.slug.toLowerCase());
      }
    }

    docs.sort(
      (a, b) => a.meta.slug.toLowerCase().compareTo(b.meta.slug.toLowerCase()),
    );
    return docs;
  }

  Future<SkillDocument?> getSkill(String slug) async {
    await workspace.ensureInitialized();
    final clean = sanitizeSlug(slug);
    final disabled = await _readDisabledSlugs();
    final direct = await _loadSkillFromDir(clean, enabled: !disabled.contains(clean));
    if (direct != null) return direct;
    final activeExtensions = await _extensions.listActiveExtensions();
    for (final ext in activeExtensions) {
      if (ext.hasSkill && ext.slug.toLowerCase() == clean.toLowerCase()) {
        return _loadExtensionSkill(ext.slug);
      }
    }
    return null;
  }

  Future<SkillDocument?> _loadExtensionSkill(String extSlug) async {
    final skillVfs = '/extensions/$extSlug/SKILL.md';
    try {
      final mainFile = await workspace.read(
        VfsPath.parse(skillVfs),
        maxChars: 256 * 1024,
      );
      if (mainFile.isBinary) return null;
      return parseSkillMarkdown(
        extSlug,
        mainFile.content,
        enabled: true,
        sourcePath: skillVfs,
      );
    } on VfsException catch (e) {
      if (e.code == VfsErrorCode.notFound) return null;
      rethrow;
    }
  }

  Future<SkillDocument?> _loadSkillFromDir(
    String slug, {
    required bool enabled,
  }) async {
    final skillPath = VfsPath.parse('/skills/$slug/SKILL.md');
    final VfsReadResult mainFile;
    try {
      mainFile = await workspace.read(skillPath, maxChars: 256 * 1024);
    } on VfsException catch (e) {
      if (e.code == VfsErrorCode.notFound) return null;
      rethrow;
    }

    final dirEntries = await workspace.list(VfsPath.parse('/skills/$slug'), depth: 3);
    final aux = [
      for (final e in dirEntries)
        if (!e.isDir && !e.path.endsWith('/SKILL.md'))
          e.path.substring('/skills/$slug/'.length),
    ];

    return parseSkillMarkdown(
      slug,
      mainFile.content,
      enabled: enabled,
      auxiliaryFiles: aux,
    );
  }

  Future<SkillDocument> saveSkill(
    String slug,
    String rawMarkdown, {
    Map<String, List<int>> auxiliaryFiles = const {},
  }) async {
    await workspace.ensureInitialized();
    final cleanSlug = sanitizeSlug(slug);
    await workspace.write(
      VfsPath.parse('/skills/$cleanSlug/SKILL.md'),
      rawMarkdown,
    );
    for (final aux in auxiliaryFiles.entries) {
      final rel = _sanitizeAuxRel(aux.key);
      await workspace.writeBytes(
        VfsPath.parse('/skills/$cleanSlug/$rel'),
        aux.value,
      );
    }
    return (await getSkill(cleanSlug))!;
  }

  Future<bool> deleteSkill(String slug) async {
    final clean = sanitizeSlug(slug);
    final disabled = await _readDisabledSlugs();
    if (disabled.remove(clean)) {
      await _writeDisabledSlugs(disabled);
    }
    return workspace.delete(VfsPath.parse('/skills/$clean'));
  }

  Future<void> setEnabled(String slug, bool enabled) async {
    final clean = sanitizeSlug(slug);
    final disabled = await _readDisabledSlugs();
    if (enabled) {
      disabled.remove(clean);
    } else {
      disabled.add(clean);
    }
    await _writeDisabledSlugs(disabled);
  }

  Future<SkillDocument> installStarter(String slug) async {
    final tpl = starterCatalog.firstWhere(
      (t) => t.slug == slug,
      orElse: () => throw ArgumentError('Starter skill not found: $slug'),
    );
    return saveSkill(tpl.slug, tpl.rawMarkdown);
  }

  /// Progressive-loading metadata list: reads only the leading YAML
  /// frontmatter window of each `/skills/<slug>/SKILL.md` without loading
  /// the full instruction body or auxiliary directories.
  Future<List<SkillMeta>> listSkillMetas() async {
    await workspace.ensureInitialized();
    final disabled = await _readDisabledSlugs();
    final entries = await workspace.list(VfsPath.parse('/skills'), depth: 1);
    final metas = <SkillMeta>[];
    final seenSlugs = <String>{};

    for (final entry in entries) {
      if (!entry.isDir) continue;
      final slug = entry.name;
      final skillPath = VfsPath.parse('/skills/$slug/SKILL.md');
      try {
        final head = await workspace.read(
          skillPath,
          maxChars: maxFrontmatterReadChars,
        );
        if (head.isBinary) continue;
        metas.add(
          parseSkillFrontmatterOnly(
            slug,
            head.content,
            enabled: !disabled.contains(slug),
          ),
        );
        seenSlugs.add(slug.toLowerCase());
      } on VfsException catch (e) {
        if (e.code == VfsErrorCode.notFound) continue;
        rethrow;
      }
    }

    final activeExtensions = await _extensions.listActiveExtensions();
    for (final ext in activeExtensions) {
      if (!ext.hasSkill || seenSlugs.contains(ext.slug.toLowerCase())) continue;
      final skillVfs = '/extensions/${ext.slug}/SKILL.md';
      try {
        final head = await workspace.read(
          VfsPath.parse(skillVfs),
          maxChars: maxFrontmatterReadChars,
        );
        if (head.isBinary) continue;
        metas.add(
          parseSkillFrontmatterOnly(
            ext.slug,
            head.content,
            enabled: true,
            sourcePath: skillVfs,
          ),
        );
        seenSlugs.add(ext.slug.toLowerCase());
      } on VfsException catch (e) {
        if (e.code == VfsErrorCode.notFound) continue;
        rethrow;
      }
    }

    metas.sort(
      (a, b) => a.slug.toLowerCase().compareTo(b.slug.toLowerCase()),
    );
    return metas;
  }

  /// Progressive-loading compact index injected into assistant prompts.
  /// Contains ONLY YAML frontmatter metadata (`slug`, `name`, `description`),
  /// never the body of `SKILL.md`, bounded by [maxPromptIndexChars].
  Future<String?> buildPromptIndex([AgentEndpoint? _]) async {
    final metas = await listSkillMetas();
    final enabled = [for (final m in metas) if (m.enabled) m];
    if (enabled.isEmpty) return null;

    final buf = StringBuffer()
      ..writeln('## Available Skills')
      ..writeln(
        'Load `<path>` (e.g. `/skills/<slug>/SKILL.md` or `/extensions/<slug>/SKILL.md`) with `fs_read` when a task matches a skill below:',
      );
    var omitted = 0;
    for (var i = 0; i < enabled.length; i++) {
      final m = enabled[i];
      final line = '- `${m.vfsPath}` (**${m.name}**): ${m.description}';
      if (i > 0 && buf.length + line.length + 80 > maxPromptIndexChars) {
        omitted = enabled.length - i;
        break;
      }
      buf.writeln(line);
    }
    if (omitted > 0) {
      buf.writeln(
        '... [+$omitted more skill(s) omitted due to context budget — use `fs_ls` on `/skills`]',
      );
    }
    return buf.toString().trimRight();
  }

  /// Resolves a leading `/<slug> [args]` slash command against enabled skills.
  Future<ResolvedSlashSkill?> resolveSlashInvocation(String prompt) async {
    final trimmed = prompt.trim();
    final match = RegExp(r'^/([a-zA-Z0-9_-]+)(?:\s+([\s\S]*))?$').firstMatch(trimmed);
    if (match == null) return null;

    final slug = match.group(1)!.toLowerCase();
    final rest = (match.group(2) ?? '').trim();
    final skills = await listSkills();
    final target = skills
        .where((s) => s.meta.enabled && s.meta.slug.toLowerCase() == slug)
        .firstOrNull;
    if (target == null) return null;

    final cleanedPrompt = rest.isNotEmpty
        ? '[Skill /${target.meta.slug}] $rest'
        : 'Applique le skill /${target.meta.slug} (${target.meta.name}).';
    final turnSuffix =
        '## Active Skill Invocation: /${target.meta.slug} (${target.meta.name})\n'
        'Path: ${target.meta.vfsPath}\n'
        '${target.meta.allowedTools.isNotEmpty ? 'Recommended tools: ${target.meta.allowedTools.join(', ')}\n' : ''}\n'
        '${target.body}';

    return ResolvedSlashSkill(
      skill: target,
      cleanedPrompt: cleanedPrompt,
      rawArgs: rest,
      turnSuffix: turnSuffix,
    );
  }

  /// Imports raw Markdown (`SKILL.md`) under [slug].
  Future<SkillDocument> importMarkdown({
    required String slug,
    required String rawMarkdown,
  }) =>
      saveSkill(slug, rawMarkdown);

  /// Imports a skill from a raw `.md` URL, a GitHub `blob/` file URL, or a
  /// GitHub `tree/` folder URL containing `SKILL.md` (+ optional scripts/refs).
  Future<SkillDocument> importFromUrl(
    String rawUrl, {
    String? slugOverride,
  }) async {
    final uri = Uri.parse(rawUrl.trim());
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      throw ArgumentError('URL HTTP/HTTPS requise.');
    }

    // 1. GitHub folder URL: https://github.com/owner/repo/tree/branch/path/to/skill
    if (uri.host == 'github.com') {
      final segs = uri.pathSegments;
      if (segs.length >= 5 && segs[2] == 'tree') {
        return _importGitHubDirectory(
          owner: segs[0],
          repo: segs[1],
          ref: segs[3],
          dirPath: segs.sublist(4).join('/'),
          slugOverride: slugOverride,
        );
      }
      if (segs.length >= 5 && segs[2] == 'blob') {
        final rawGh = Uri.https(
          'raw.githubusercontent.com',
          '/${segs[0]}/${segs[1]}/${segs[3]}/${segs.sublist(4).join('/')}',
        );
        final md = await _fetchText(rawGh);
        final inferredSlug = slugOverride ??
            _inferSlugFromFilePath(segs.sublist(4));
        return saveSkill(inferredSlug, md);
      }
    }

    // 2. Direct `.md` or `.zip` URL
    final res = await _http.get(uri);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ArgumentError('Téléchargement échoué (HTTP ${res.statusCode}).');
    }
    if (uri.path.toLowerCase().endsWith('.zip')) {
      return importFromZipBytes(res.bodyBytes, slugOverride: slugOverride);
    }
    final content = utf8.decode(res.bodyBytes);
    final inferredSlug = slugOverride ?? _inferSlugFromFilePath(uri.pathSegments);
    return saveSkill(inferredSlug, content);
  }

  /// Imports a `.zip` bundle containing `SKILL.md` (at root or under `<dir>/SKILL.md`)
  /// plus optional auxiliary scripts/references.
  Future<SkillDocument> importFromZipBytes(
    Uint8List zipBytes, {
    String? slugOverride,
  }) async {
    final entries = ZipExtractor.extract(zipBytes);
    final skillKey = entries.keys.firstWhere(
      (k) => k == 'SKILL.md' || k.toLowerCase() == 'skill.md',
      orElse: () => entries.keys.firstWhere(
        (k) => k.endsWith('/SKILL.md') || k.toLowerCase().endsWith('/skill.md'),
        orElse: () => throw const FormatException(
          'Aucun fichier SKILL.md trouvé dans l\'archive ZIP.',
        ),
      ),
    );

    final slash = skillKey.lastIndexOf('/');
    final rootPrefix = slash == -1 ? '' : skillKey.substring(0, slash + 1);
    final inferredDirName = slash == -1
        ? null
        : skillKey.substring(0, slash).split('/').last;

    final skillMd = utf8.decode(entries[skillKey]!);
    final parsed = parseSkillMarkdown(
      inferredDirName ?? 'skill',
      skillMd,
    );
    final slug = sanitizeSlug(
      slugOverride?.trim().isNotEmpty == true
          ? slugOverride!
          : (inferredDirName ?? parsed.meta.name),
    );

    final aux = <String, List<int>>{};
    for (final e in entries.entries) {
      if (e.key == skillKey) continue;
      if (rootPrefix.isNotEmpty && !e.key.startsWith(rootPrefix)) continue;
      final rel = rootPrefix.isEmpty ? e.key : e.key.substring(rootPrefix.length);
      if (rel.isEmpty) continue;
      aux[rel] = e.value;
    }

    return saveSkill(slug, skillMd, auxiliaryFiles: aux);
  }

  Future<SkillDocument> _importGitHubDirectory({
    required String owner,
    required String repo,
    required String ref,
    required String dirPath,
    String? slugOverride,
  }) async {
    final apiUri = Uri.https(
      'api.github.com',
      '/repos/$owner/$repo/contents/$dirPath',
      {'ref': ref},
    );
    final res = await _http.get(
      apiUri,
      headers: const {'Accept': 'application/vnd.github+json'},
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ArgumentError('GitHub API HTTP ${res.statusCode} sur $apiUri');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! List) {
      throw ArgumentError('URL GitHub ne pointe pas vers un dossier.');
    }

    final aux = <String, List<int>>{};
    String? mainSkillMd;

    Future<void> collectItems(List<dynamic> items, String prefix) async {
      for (final rawItem in items.whereType<Map<String, dynamic>>()) {
        if (aux.length >= 25) break;
        final type = rawItem['type']?.toString() ?? '';
        final name = rawItem['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final rel = prefix.isEmpty ? name : '$prefix/$name';

        if (type == 'file') {
          final dlUrl = rawItem['download_url']?.toString();
          if (dlUrl == null || dlUrl.isEmpty) continue;
          final fileRes = await _http.get(Uri.parse(dlUrl));
          if (fileRes.statusCode < 200 || fileRes.statusCode >= 300) continue;
          if (prefix.isEmpty && name.toUpperCase() == 'SKILL.MD') {
            mainSkillMd = utf8.decode(fileRes.bodyBytes);
          } else {
            aux[rel] = fileRes.bodyBytes;
          }
        } else if (type == 'dir') {
          final url = rawItem['url']?.toString();
          if (url == null || url.isEmpty) continue;
          final subRes = await _http.get(
            Uri.parse(url),
            headers: const {'Accept': 'application/vnd.github+json'},
          );
          if (subRes.statusCode >= 200 && subRes.statusCode < 300) {
            final subList = jsonDecode(subRes.body);
            if (subList is List) {
              await collectItems(subList, rel);
            }
          }
        }
      }
    }

    await collectItems(decoded, '');
    if (mainSkillMd == null) {
      throw ArgumentError('Aucun SKILL.md trouvé dans le dossier GitHub.');
    }

    final fallbackFolder = dirPath
        .split('/')
        .where((s) => s.isNotEmpty)
        .lastOrNull;
    final slug = sanitizeSlug(slugOverride ?? fallbackFolder ?? 'skill');
    return saveSkill(slug, mainSkillMd!, auxiliaryFiles: aux);
  }

  Future<String> _fetchText(Uri uri) async {
    final res = await _http.get(uri);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ArgumentError('Téléchargement échoué (HTTP ${res.statusCode}).');
    }
    return utf8.decode(res.bodyBytes);
  }

  static String sanitizeSlug(String raw) {
    final lower = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return lower.isEmpty ? 'custom-skill' : lower;
  }

  static String _inferSlugFromFilePath(List<String> segments) {
    if (segments.length >= 2 &&
        segments.last.toUpperCase() == 'SKILL.MD') {
      return sanitizeSlug(segments[segments.length - 2]);
    }
    if (segments.isNotEmpty) {
      final base = segments.last.replaceAll(RegExp(r'\.md$', caseSensitive: false), '');
      if (base.isNotEmpty) return sanitizeSlug(base);
    }
    return 'imported-skill';
  }

  static String _sanitizeAuxRel(String rel) {
    final clean = VfsPath.parse('/$rel').normalized.substring(1);
    return clean.isEmpty ? 'asset.txt' : clean;
  }
}
