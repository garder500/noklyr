import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Groupes fonctionnels d'outils natifs activables/désactivables par projet.
enum NativeToolGroup {
  web,
  ssh,
  s3,
  memory,
  workspace,
  sandbox,
  companion,
  minigames,
  artifacts,
  dynamicTools,
  extensions,
  automations,
  cockpit;

  String get label => switch (this) {
    NativeToolGroup.web => 'Web & recherche',
    NativeToolGroup.ssh => 'SSH & nœuds',
    NativeToolGroup.s3 => 'Stockage S3',
    NativeToolGroup.memory => 'Mémoire chiffrée',
    NativeToolGroup.workspace => 'Workspace & fichiers (fs_*)',
    NativeToolGroup.sandbox => 'Sandbox & prévisualisation',
    NativeToolGroup.companion => 'Companion PC',
    NativeToolGroup.minigames => 'Mini-jeux & Apps',
    NativeToolGroup.artifacts => 'Artifacts globaux',
    NativeToolGroup.dynamicTools => 'Outils dynamiques',
    NativeToolGroup.extensions => 'Extensions',
    NativeToolGroup.automations => 'Automatisations & rappels',
    NativeToolGroup.cockpit => 'Cockpit, projets & assistants',
  };

  String get description => switch (this) {
    NativeToolGroup.web => 'web_search, web_scrape',
    NativeToolGroup.ssh => 'noklyr_list_nodes, noklyr_ssh_*, snippets, clés',
    NativeToolGroup.s3 => 'noklyr_s3_*, buckets S3 (/s3)',
    NativeToolGroup.memory => 'noklyr_memory_list / get / set',
    NativeToolGroup.workspace => 'fs_ls, fs_read, fs_write, fs_edit, fs_delete…',
    NativeToolGroup.sandbox => 'sandbox_exec, sandbox_test_ui, noklyr_preview_render',
    NativeToolGroup.companion => 'Accès /companion et runtime companion',
    NativeToolGroup.minigames => 'noklyr_*_minigame*',
    NativeToolGroup.artifacts => 'noklyr_artifacts',
    NativeToolGroup.dynamicTools => 'noklyr_create_tool, outils dynamiques',
    NativeToolGroup.extensions => 'ext__*, noklyr_extension_list / install_deps',
    NativeToolGroup.automations => 'noklyr_schedule_*, noklyr_*_automation*',
    NativeToolGroup.cockpit => 'Projets, panneaux, assistants, serveurs MCP',
  };
}

/// Noms d'outils natifs & motifs connus pour l'autocomplétion des règles.
const List<String> kKnownToolRuleSuggestions = <String>[
  'web_search',
  'web_scrape',
  'fs_*',
  'fs_read',
  'fs_write',
  'fs_edit',
  'fs_delete',
  'fs_ls',
  'fs_glob',
  'fs_grep',
  'sandbox_exec',
  'sandbox_test_ui',
  'sandbox_install_package',
  'sandbox_list_packages',
  'sandbox_remove_package',
  'noklyr_preview_render',
  'noklyr_ssh_*',
  'noklyr_ssh_exec',
  'noklyr_ssh_exec_readonly',
  'noklyr_ssh_probe_metrics',
  'noklyr_list_nodes',
  'noklyr_s3_presign_url',
  'noklyr_memory_list',
  'noklyr_memory_get',
  'noklyr_memory_set',
  'noklyr_artifacts',
  'noklyr_list_minigames',
  'noklyr_create_minigame',
  'noklyr_patch_minigame',
  'noklyr_create_tool',
  'noklyr_schedule_reminder',
  'noklyr_schedule_background_check',
  'noklyr_create_panel',
  'noklyr_create_project',
  'noklyr_extension_list',
  'noklyr_extension_install_deps',
  'ext__*',
  'mcp__*',
];

/// Classifie un outil natif dans son [NativeToolGroup] (null pour MCP externe ou inconnu).
NativeToolGroup? nativeToolGroupFor(
  String name, {
  HarnessToolSource? source,
}) {
  if (source == HarnessToolSource.externalMcp || name.startsWith('mcp__')) {
    return null;
  }
  if (name.startsWith('ext__') || name.startsWith('noklyr_extension_')) {
    return NativeToolGroup.extensions;
  }
  if (source == HarnessToolSource.dynamicScript ||
      name == 'noklyr_create_tool' ||
      name == 'noklyr_delete_tool') {
    return NativeToolGroup.dynamicTools;
  }
  if (name == 'web_search' || name == 'web_scrape') {
    return NativeToolGroup.web;
  }
  if (name.startsWith('fs_')) {
    return NativeToolGroup.workspace;
  }
  if (name.startsWith('sandbox_') ||
      name == 'invoke_script' ||
      name == 'noklyr_preview_render') {
    return NativeToolGroup.sandbox;
  }
  if (name.startsWith('companion_') || name.startsWith('noklyr_companion_')) {
    return NativeToolGroup.companion;
  }
  if (name.startsWith('noklyr_ssh_') ||
      name == 'noklyr_list_nodes' ||
      name == 'noklyr_run_snippet' ||
      name.contains('_ssh_group') ||
      name == 'noklyr_add_node' ||
      name == 'noklyr_accept_host_key' ||
      name == 'noklyr_update_node' ||
      name == 'noklyr_delete_node' ||
      name == 'noklyr_add_snippet' ||
      name == 'noklyr_delete_snippet' ||
      name == 'noklyr_save_key' ||
      name == 'noklyr_delete_key') {
    return NativeToolGroup.ssh;
  }
  if (name.startsWith('noklyr_s3_') || name.contains('_s3_bucket')) {
    return NativeToolGroup.s3;
  }
  if (name.startsWith('noklyr_memory_') || name.startsWith('memory_')) {
    return NativeToolGroup.memory;
  }
  if (name.contains('minigame')) {
    return NativeToolGroup.minigames;
  }
  if (name == 'noklyr_artifacts') {
    return NativeToolGroup.artifacts;
  }
  if (name.startsWith('noklyr_schedule_') || name.contains('automation')) {
    return NativeToolGroup.automations;
  }
  if (name.endsWith('_project') ||
      name.endsWith('_projects') ||
      name.contains('_panel') ||
      name.endsWith('_panels') ||
      name.endsWith('_assistant') ||
      name.endsWith('_external_mcp')) {
    return NativeToolGroup.cockpit;
  }
  return null;
}

/// Périmètre d'un compagnon (PC appairé) borné à un projet et à des chemins.
class CompanionScope {
  const CompanionScope({
    required this.peerId,
    required this.project,
    this.paths = const [],
  });

  final String peerId;
  final String project;
  final List<String> paths;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'peerId': peerId,
    'project': project,
    'paths': paths,
  };

  factory CompanionScope.fromJson(Map<String, dynamic> json) {
    return CompanionScope(
      peerId: json['peerId']?.toString() ?? '',
      project: json['project']?.toString() ?? '',
      paths: _stringList(json['paths']),
    );
  }
}

/// Configuration persistante d'un projet, stockée hors schéma Drift dans le KV
/// chiffré (`project.config.<id>`). L'identité (nom, description) fait foi dans
/// `ProjectsTable` ; ce document porte les accès et les règles.
class ProjectConfig {
  ProjectConfig({
    required this.projectId,
    required this.slug,
    required this.name,
    this.description,
    this.soul,
    this.executionMode,
    this.toolMode,
    List<String> sshNodeIds = const [],
    List<String> s3ProfileIds = const [],
    List<CompanionScope> companionScopes = const [],
    List<String> mcpServerIds = const [],
    Map<String, List<String>> mcpToolAllowlist = const {},
    Map<ToolAccessCategory, ToolPolicy> categoryPolicies =
        defaultCategoryPolicies,
    List<ToolRule> rules = const [],
    Set<NativeToolGroup> disabledNativeToolGroups = const {},
    DateTime? updatedAt,
  }) : sshNodeIds = List.unmodifiable(sshNodeIds),
       s3ProfileIds = List.unmodifiable(s3ProfileIds),
       companionScopes = List.unmodifiable(companionScopes),
       mcpServerIds = List.unmodifiable(mcpServerIds),
       mcpToolAllowlist = Map.unmodifiable(mcpToolAllowlist),
       categoryPolicies = Map.unmodifiable(categoryPolicies),
       rules = List.unmodifiable(rules),
       disabledNativeToolGroups = Set.unmodifiable(disabledNativeToolGroups),
       updatedAt = updatedAt ?? DateTime.now();

  final String projectId;
  final String slug;
  final String name;
  final String? description;

  /// Contenu de `/projects/<slug>/SOUL.md`.
  final String? soul;
  final AgentExecutionMode? executionMode;
  final ToolCallingMode? toolMode;

  /// Nœuds SSH explicitement autorisés pour ce projet.
  final List<String> sshNodeIds;
  final List<String> s3ProfileIds;

  /// Compagnons (PC appairés) autorisés, bornés par projet et chemins.
  final List<CompanionScope> companionScopes;

  /// Serveurs MCP activés pour ce projet.
  final List<String> mcpServerIds;

  /// Serveur → outils autorisés ; liste absente ou vide = tous autorisés.
  final Map<String, List<String>> mcpToolAllowlist;

  /// Politique par catégorie (Lecture auto, Écriture/Exécution confirm).
  final Map<ToolAccessCategory, ToolPolicy> categoryPolicies;
  final List<ToolRule> rules;
  final Set<NativeToolGroup> disabledNativeToolGroups;
  final DateTime updatedAt;

  static const Map<ToolAccessCategory, ToolPolicy> defaultCategoryPolicies =
      <ToolAccessCategory, ToolPolicy>{
        ToolAccessCategory.read: ToolPolicy.auto,
        ToolAccessCategory.write: ToolPolicy.confirm,
        ToolAccessCategory.exec: ToolPolicy.confirm,
      };

  /// Config par défaut d'un projet Cockpit (créée à la volée si absente).
  factory ProjectConfig.forProject(NoklyrProject project, {String? slug}) {
    return ProjectConfig(
      projectId: project.id,
      slug: slug == null || slug.trim().isEmpty
          ? slugify(project.name)
          : slug.trim(),
      name: project.name,
      description: project.description,
      updatedAt: project.createdAt,
    );
  }

  ToolPolicy policyForCategory(ToolAccessCategory category) {
    return categoryPolicies[category] ??
        defaultCategoryPolicies[category] ??
        ToolPolicy.confirm;
  }

  /// Vrai si le serveur MCP est activé pour ce projet et si l'outil distant est
  /// dans l'allowlist (allowlist absente ou vide = tout autorisé).
  bool allowsMcpTool(String serverId, String toolRemoteName) {
    if (!mcpServerIds.contains(serverId)) return false;
    final allowed = mcpToolAllowlist[serverId];
    if (allowed == null || allowed.isEmpty) return true;
    return allowed.contains(toolRemoteName);
  }

  /// Vrai si le groupe d'outils natifs correspondant n'est pas désactivé.
  bool allowsNativeTool(String toolName, {HarnessToolSource? source}) {
    if (disabledNativeToolGroups.isEmpty) return true;
    final group = nativeToolGroupFor(toolName, source: source);
    if (group == null) return true;
    return !disabledNativeToolGroups.contains(group);
  }

  ToolRuleSet get ruleSet => ToolRuleSet(rules);

  ProjectConfig copyWith({
    String? projectId,
    String? slug,
    String? name,
    String? description,
    String? soul,
    AgentExecutionMode? executionMode,
    ToolCallingMode? toolMode,
    List<String>? sshNodeIds,
    List<String>? s3ProfileIds,
    List<CompanionScope>? companionScopes,
    List<String>? mcpServerIds,
    Map<String, List<String>>? mcpToolAllowlist,
    Map<ToolAccessCategory, ToolPolicy>? categoryPolicies,
    List<ToolRule>? rules,
    Set<NativeToolGroup>? disabledNativeToolGroups,
    DateTime? updatedAt,
  }) {
    return ProjectConfig(
      projectId: projectId ?? this.projectId,
      slug: slug ?? this.slug,
      name: name ?? this.name,
      description: description ?? this.description,
      soul: soul ?? this.soul,
      executionMode: executionMode ?? this.executionMode,
      toolMode: toolMode ?? this.toolMode,
      sshNodeIds: sshNodeIds ?? this.sshNodeIds,
      s3ProfileIds: s3ProfileIds ?? this.s3ProfileIds,
      companionScopes: companionScopes ?? this.companionScopes,
      mcpServerIds: mcpServerIds ?? this.mcpServerIds,
      mcpToolAllowlist: mcpToolAllowlist ?? this.mcpToolAllowlist,
      categoryPolicies: categoryPolicies ?? this.categoryPolicies,
      rules: rules ?? this.rules,
      disabledNativeToolGroups:
          disabledNativeToolGroups ?? this.disabledNativeToolGroups,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'projectId': projectId,
    'slug': slug,
    'name': name,
    if (description != null) 'description': description,
    if (soul != null) 'soul': soul,
    if (executionMode != null) 'executionMode': executionMode!.name,
    if (toolMode != null) 'toolMode': toolMode!.name,
    'sshNodeIds': sshNodeIds,
    's3ProfileIds': s3ProfileIds,
    'companionScopes': companionScopes.map((scope) => scope.toJson()).toList(),
    'mcpServerIds': mcpServerIds,
    'mcpToolAllowlist': mcpToolAllowlist,
    'categoryPolicies': <String, dynamic>{
      for (final entry in categoryPolicies.entries) entry.key.name: entry.value.name,
    },
    'rules': rules.map((rule) => rule.toJson()).toList(),
    'disabledNativeToolGroups': [
      for (final group in disabledNativeToolGroups) group.name,
    ],
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  factory ProjectConfig.fromJson(Map<String, dynamic> json) {
    return ProjectConfig(
      projectId: json['projectId']?.toString() ?? '',
      slug: json['slug']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      description: _cleanString(json['description']),
      soul: _cleanString(json['soul']),
      executionMode: _enumByName(
        AgentExecutionMode.values,
        json['executionMode'],
      ),
      toolMode: _enumByName(ToolCallingMode.values, json['toolMode']),
      sshNodeIds: _stringList(json['sshNodeIds']),
      s3ProfileIds: _stringList(json['s3ProfileIds']),
      companionScopes: _companionScopes(json['companionScopes']),
      mcpServerIds: _stringList(json['mcpServerIds']),
      mcpToolAllowlist: _allowlist(json['mcpToolAllowlist']),
      categoryPolicies: _categoryPolicies(json['categoryPolicies']),
      rules: _rules(json['rules']),
      disabledNativeToolGroups: _disabledGroups(
        json['disabledNativeToolGroups'],
      ),
      updatedAt:
          DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  /// Slug stable : minuscules sans accents, séparateurs `-`.
  static String slugify(String name) {
    var value = name.toLowerCase();
    const replacements = <String, String>{
      'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ç': 'c',
      'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i', 'í': 'i', 'î': 'i',
      'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
      'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y', 'œ': 'oe',
      'æ': 'ae', 'ß': 'ss',
    };
    replacements.forEach((from, to) => value = value.replaceAll(from, to));
    value = value.replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    value = value.replaceAll(RegExp(r'^-+|-+$'), '');
    return value.isEmpty ? 'projet' : value;
  }
}

String? _cleanString(Object? raw) {
  final value = raw?.toString().trim();
  return value == null || value.isEmpty ? null : value;
}

List<String> _stringList(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .map((item) => item?.toString().trim() ?? '')
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
}

Map<String, dynamic> _asMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) {
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }
  return const {};
}

List<CompanionScope> _companionScopes(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((item) => CompanionScope.fromJson(_asMap(item)))
      .where((scope) => scope.peerId.isNotEmpty)
      .toList(growable: false);
}

Map<String, List<String>> _allowlist(Object? raw) {
  final map = _asMap(raw);
  if (map.isEmpty) return const {};
  return <String, List<String>>{
    for (final entry in map.entries)
      entry.key: _stringList(entry.value),
  };
}

Map<ToolAccessCategory, ToolPolicy> _categoryPolicies(Object? raw) {
  final result = Map<ToolAccessCategory, ToolPolicy>.from(
    ProjectConfig.defaultCategoryPolicies,
  );
  for (final entry in _asMap(raw).entries) {
    final category = ToolAccessCategory.fromName(entry.key);
    final policy = _enumByName(ToolPolicy.values, entry.value);
    if (category != null && policy != null) result[category] = policy;
  }
  return result;
}

List<ToolRule> _rules(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((item) => ToolRule.fromJson(_asMap(item)))
      .where((rule) => rule.pattern.isNotEmpty)
      .toList(growable: false);
}

T? _enumByName<T extends Enum>(List<T> values, Object? raw) {
  final value = raw?.toString().trim();
  if (value == null || value.isEmpty) return null;
  for (final item in values) {
    if (item.name == value) return item;
  }
  return null;
}

Set<NativeToolGroup> _disabledGroups(Object? raw) {
  if (raw is! List) return const {};
  final groups = <NativeToolGroup>{};
  for (final item in raw) {
    final g = _enumByName(NativeToolGroup.values, item);
    if (g != null) groups.add(g);
  }
  return groups;
}
