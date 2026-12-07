/// Lightweight metadata parsed from a Claude Code `SKILL.md` YAML frontmatter.
class SkillMeta {
  const SkillMeta({
    required this.slug,
    required this.name,
    required this.description,
    this.allowedTools = const [],
    this.tags = const [],
    this.version,
    this.enabled = true,
    this.sourcePath,
  });

  final String slug;
  final String name;
  final String description;
  final List<String> allowedTools;
  final List<String> tags;
  final String? version;
  final bool enabled;
  final String? sourcePath;

  bool get isFromExtension => sourcePath?.startsWith('/extensions/') == true;
  String get vfsPath => sourcePath ?? '/skills/$slug/SKILL.md';

  SkillMeta copyWith({bool? enabled, String? sourcePath}) => SkillMeta(
        slug: slug,
        name: name,
        description: description,
        allowedTools: allowedTools,
        tags: tags,
        version: version,
        enabled: enabled ?? this.enabled,
        sourcePath: sourcePath ?? this.sourcePath,
      );
}

/// Complete loaded Claude Code Skill document (`/skills/<slug>/SKILL.md`).
class SkillDocument {
  const SkillDocument({
    required this.meta,
    required this.body,
    required this.rawMarkdown,
    this.auxiliaryFiles = const [],
  });

  final SkillMeta meta;
  final String body;
  final String rawMarkdown;
  final List<String> auxiliaryFiles;
}

/// Built-in one-tap starter template shown in `SkillsView`.
class SkillStarterTemplate {
  const SkillStarterTemplate({
    required this.slug,
    required this.name,
    required this.description,
    required this.tags,
    required this.rawMarkdown,
  });

  final String slug;
  final String name;
  final String description;
  final List<String> tags;
  final String rawMarkdown;
}

/// Result of resolving a leading `/<slug>` invocation inside user composer text.
class ResolvedSlashSkill {
  const ResolvedSlashSkill({
    required this.skill,
    required this.cleanedPrompt,
    required this.rawArgs,
    required this.turnSuffix,
  });

  final SkillDocument skill;
  final String cleanedPrompt;
  final String rawArgs;
  final String turnSuffix;
}

/// Parses ONLY the compact YAML frontmatter metadata of a `SKILL.md` header
/// (progressive loading: never returns or injects the full instruction body).
SkillMeta parseSkillFrontmatterOnly(
  String slug,
  String headerSample, {
  bool enabled = true,
  int maxDescriptionChars = 180,
  String? sourcePath,
}) {
  final doc = parseSkillMarkdown(
    slug,
    headerSample,
    enabled: enabled,
    sourcePath: sourcePath,
  );
  final desc = doc.meta.description.trim();
  final clippedDesc = desc.length <= maxDescriptionChars
      ? desc
      : '${desc.substring(0, maxDescriptionChars - 1).trimRight()}…';
  return SkillMeta(
    slug: doc.meta.slug,
    name: doc.meta.name,
    description: clippedDesc,
    allowedTools: doc.meta.allowedTools,
    tags: doc.meta.tags,
    version: doc.meta.version,
    enabled: doc.meta.enabled,
    sourcePath: doc.meta.sourcePath,
  );
}

/// Parses Claude Code `SKILL.md` with optional YAML frontmatter (`--- ... ---`).
SkillDocument parseSkillMarkdown(
  String slug,
  String rawMarkdown, {
  bool enabled = true,
  List<String> auxiliaryFiles = const [],
  String? sourcePath,
}) {
  final normalized = rawMarkdown.replaceAll('\r\n', '\n');
  String? name;
  String? description;
  String? version;
  var allowedTools = <String>[];
  var tags = <String>[];
  var body = normalized.trim();

  if (normalized.startsWith('---\n')) {
    final endMarker = normalized.indexOf('\n---', 4);
    if (endMarker != -1) {
      final header = normalized.substring(4, endMarker);
      final afterClose = endMarker + 4;
      body = (afterClose < normalized.length
              ? normalized.substring(afterClose)
              : '')
          .trim();

      final parsed = _parseYamlHeader(header);
      name = parsed.scalars['name'];
      description = parsed.scalars['description'];
      version = parsed.scalars['version'];
      allowedTools = _resolveList(parsed, 'allowed-tools', 'allowed_tools');
      tags = _resolveList(parsed, 'tags');
    }
  }

  final fallbackLines = body
      .split('\n')
      .map((l) => l.trim().replaceFirst(RegExp(r'^#+\s*'), ''))
      .where((l) => l.isNotEmpty);

  final resolvedName = (name == null || name.trim().isEmpty) ? slug : name.trim();
  final resolvedDescription =
      (description != null && description.trim().isNotEmpty)
          ? description.trim()
          : (fallbackLines.isNotEmpty
                ? fallbackLines.first
                : 'Skill $resolvedName');

  return SkillDocument(
    meta: SkillMeta(
      slug: slug,
      name: resolvedName,
      description: resolvedDescription,
      allowedTools: List.unmodifiable(allowedTools),
      tags: List.unmodifiable(tags),
      version: version?.trim().isEmpty == true ? null : version?.trim(),
      enabled: enabled,
      sourcePath: sourcePath,
    ),
    body: body,
    rawMarkdown: rawMarkdown,
    auxiliaryFiles: List.unmodifiable(auxiliaryFiles),
  );
}

({Map<String, String> scalars, Map<String, List<String>> lists}) _parseYamlHeader(
  String header,
) {
  final scalars = <String, String>{};
  final lists = <String, List<String>>{};
  String? activeListKey;

  for (final rawLine in header.split('\n')) {
    final line = rawLine.trimRight();
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;

    final listItemMatch = RegExp(r'^\s+-\s+(.+)$').firstMatch(line);
    if (listItemMatch != null && activeListKey != null) {
      lists
          .putIfAbsent(activeListKey, () => <String>[])
          .add(_unquote(listItemMatch.group(1)!.trim()));
      continue;
    }

    final kvMatch = RegExp(r'^([A-Za-z0-9_-]+)\s*:\s*(.*)$').firstMatch(line);
    if (kvMatch == null) {
      activeListKey = null;
      continue;
    }

    final key = kvMatch.group(1)!.trim().toLowerCase();
    final value = kvMatch.group(2)!.trim();
    if (value.isEmpty) {
      activeListKey = key;
      lists.putIfAbsent(key, () => <String>[]);
    } else if (value.startsWith('[') && value.endsWith(']')) {
      activeListKey = null;
      final inner = value.substring(1, value.length - 1);
      lists[key] = [
        for (final part in inner.split(','))
          if (part.trim().isNotEmpty) _unquote(part.trim()),
      ];
    } else {
      activeListKey = null;
      scalars[key] = _unquote(value);
    }
  }

  return (scalars: scalars, lists: lists);
}

List<String> _resolveList(
  ({Map<String, String> scalars, Map<String, List<String>> lists}) parsed,
  String primaryKey, [
  String? secondaryKey,
]) {
  final direct = parsed.lists[primaryKey] ??
      (secondaryKey != null ? parsed.lists[secondaryKey] : null);
  if (direct != null) return direct;
  final scalar = parsed.scalars[primaryKey] ??
      (secondaryKey != null ? parsed.scalars[secondaryKey] : null);
  if (scalar == null || scalar.trim().isEmpty) return const [];
  return [
    for (final part in scalar.split(','))
      if (part.trim().isNotEmpty) _unquote(part.trim()),
  ];
}

String _unquote(String raw) {
  if (raw.length >= 2 &&
      ((raw.startsWith('"') && raw.endsWith('"')) ||
          (raw.startsWith("'") && raw.endsWith("'")))) {
    return raw.substring(1, raw.length - 1);
  }
  return raw;
}
