import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Catégorie d'accès d'un outil exposé au harness.
enum ToolAccessCategory {
  read,
  write,
  exec;

  /// Libellé français affiché dans l'UI.
  String get label => switch (this) {
    ToolAccessCategory.read => 'Lecture',
    ToolAccessCategory.write => 'Écriture',
    ToolAccessCategory.exec => 'Exécution',
  };

  /// Description française du risque associé.
  String get description => switch (this) {
    ToolAccessCategory.read =>
      'Consulte des données sans les modifier (fichiers, listes, métriques).',
    ToolAccessCategory.write =>
      'Modifie ou supprime des données persistantes (fichiers, mémoire, objets distants).',
    ToolAccessCategory.exec =>
      'Exécute du code ou une action sur un système (shell, script, API, appareil).',
  };

  static ToolAccessCategory? fromName(Object? raw) {
    final value = raw?.toString().trim().toLowerCase();
    if (value == null || value.isEmpty) return null;
    for (final category in ToolAccessCategory.values) {
      if (category.name == value) return category;
    }
    return null;
  }
}

/// Catégories natives connues (nom exact). Tout le reste tombe dans un défaut sûr.
const Map<String, ToolAccessCategory> _exactCategories =
    <String, ToolAccessCategory>{
      // Lecture
      'fs_ls': ToolAccessCategory.read,
      'fs_glob': ToolAccessCategory.read,
      'fs_read': ToolAccessCategory.read,
      'fs_grep': ToolAccessCategory.read,
      'noklyr_ssh_exec_readonly': ToolAccessCategory.read,
      'noklyr_s3_presign_url': ToolAccessCategory.read,
      'device_audit_overview': ToolAccessCategory.read,
      'device_files_read_text': ToolAccessCategory.read,
      'web_search': ToolAccessCategory.read,
      'web_scrape': ToolAccessCategory.read,
      'sandbox_list_packages': ToolAccessCategory.read,
      'noklyr_extension_list': ToolAccessCategory.read,
      // Écriture
      'fs_write': ToolAccessCategory.write,
      'fs_edit': ToolAccessCategory.write,
      'fs_delete': ToolAccessCategory.write,
      'sandbox_remove_package': ToolAccessCategory.write,
      'noklyr_memory_set': ToolAccessCategory.write,
      'noklyr_s3_write': ToolAccessCategory.write,
      'noklyr_s3_patch': ToolAccessCategory.write,
      'noklyr_s3_delete': ToolAccessCategory.write,
      // Exécution
      'noklyr_ssh_exec': ToolAccessCategory.exec,
      'noklyr_run_snippet': ToolAccessCategory.exec,
      'invoke_script': ToolAccessCategory.exec,
      'noklyr_create_tool': ToolAccessCategory.exec,
      'sandbox_exec': ToolAccessCategory.exec,
      'sandbox_install_package': ToolAccessCategory.exec,
      'noklyr_extension_install_deps': ToolAccessCategory.exec,
      'device_open_action': ToolAccessCategory.exec,
      'noklyr_business_api_fetch': ToolAccessCategory.exec,
      'execute_code': ToolAccessCategory.exec,
    };

/// Préfixes exécutants testés avant les heuristiques de lecture.
const List<String> _execPrefixes = <String>[
  'web_',
  'device_set_',
  'sandbox_',
  'noklyr_business_api_',
  'noklyr_ssh_exec',
  'noklyr_run_',
];

const List<String> _readPrefixes = <String>[
  'fs_ls',
  'fs_glob',
  'fs_read',
  'fs_grep',
  'noklyr_list_',
  'device_files_read_text',
  'device_audit_overview',
];

const List<String> _writePrefixes = <String>[
  'fs_write',
  'fs_edit',
  'fs_delete',
  'noklyr_s3_write',
  'noklyr_s3_patch',
  'noklyr_s3_delete',
  'noklyr_memory_set',
];

const Set<String> _readTokens = <String>{
  'list',
  'get',
  'search',
  'read',
  'describe',
};

const Set<String> _writeTokens = <String>{
  'create',
  'update',
  'delete',
  'upsert',
  'set',
  'save',
  'assign',
  'rename',
  'write',
  'patch',
  'edit',
};

/// Catégorie d'un outil.
///
/// Ordre : règles explicites > table native > serveur MCP (défaut `write`,
/// jamais `read`) > défaut sûr `exec`.
///
/// [rules] doit contenir les règles applicables ; quand [projectId] est fourni,
/// les règles de ce projet passent avant les règles globales. Sans
/// [projectId], l'ordre de la liste fait foi.
ToolAccessCategory classifyTool(
  HarnessToolDefinition tool, {
  List<ToolRule> rules = const [],
  String? projectId,
}) {
  final ordered = _orderRules(rules, projectId);
  final explicit = _firstCategoryRule(ordered, tool);
  if (explicit != null) return explicit;
  final base = _baseCategory(tool);
  return _categoryRuleFor(ordered, base)?.category ?? base;
}

/// Filtre du mode research : catégorie `read` et politique résolue `auto`.
bool isResearchAllowed(
  HarnessToolDefinition tool,
  List<ToolRule> rules,
) {
  final category = classifyTool(tool, rules: rules);
  if (category != ToolAccessCategory.read) return false;
  final policy = _policyRuleFor(_orderRules(rules, null), tool, category);
  return (policy ?? ToolPolicy.auto) == ToolPolicy.auto;
}

/// Résumé français du catalogue, ex. `Lecture 4 · Écriture 2 · Exécution 1`.
String categorySummary(
  Iterable<HarnessToolDefinition> tools, {
  List<ToolRule> rules = const [],
  String? projectId,
}) {
  final counts = <ToolAccessCategory, int>{
    for (final category in ToolAccessCategory.values) category: 0,
  };
  for (final tool in tools) {
    final category = classifyTool(tool, rules: rules, projectId: projectId);
    counts[category] = counts[category]! + 1;
  }
  return ToolAccessCategory.values
      .map((category) => '${category.label} ${counts[category]}')
      .join(' · ');
}

List<ToolRule> _orderRules(List<ToolRule> rules, String? projectId) {
  if (projectId == null) return rules;
  return <ToolRule>[
    ...rules.where(
      (rule) => rule.scope == RuleScope.project && rule.projectId == projectId,
    ),
    ...rules.where((rule) => rule.scope == RuleScope.global),
  ];
}

/// Première règle explicite (outil / serveur / préfixe) qui reclasse l'outil.
ToolAccessCategory? _firstCategoryRule(
  List<ToolRule> ordered,
  HarnessToolDefinition tool,
) {
  for (final kind in const <RuleMatch>[
    RuleMatch.tool,
    RuleMatch.server,
    RuleMatch.prefix,
  ]) {
    for (final rule in ordered) {
      if (rule.match != kind || rule.category == null) continue;
      if (rule.matches(
        toolName: tool.name,
        serverId: tool.mcpServerId,
      )) {
        return rule.category;
      }
    }
  }
  return null;
}

/// Règle de catégorie qui reclasse [base] (ex. `write` → `read`).
ToolRule? _categoryRuleFor(
  List<ToolRule> ordered,
  ToolAccessCategory base,
) {
  for (final rule in ordered) {
    if (rule.match != RuleMatch.category) continue;
    if (rule.category == null) continue;
    if (rule.pattern.toLowerCase() != base.name) continue;
    return rule;
  }
  return null;
}

/// Première règle portant une politique pour l'outil et sa catégorie.
ToolPolicy? _policyRuleFor(
  List<ToolRule> ordered,
  HarnessToolDefinition tool,
  ToolAccessCategory category,
) {
  for (final kind in const <RuleMatch>[
    RuleMatch.tool,
    RuleMatch.server,
    RuleMatch.prefix,
    RuleMatch.category,
  ]) {
    for (final rule in ordered) {
      if (rule.match != kind || rule.policy == null) continue;
      if (rule.matches(
        toolName: tool.name,
        serverId: tool.mcpServerId,
        category: category,
      )) {
        return rule.policy;
      }
    }
  }
  return null;
}

ToolAccessCategory _baseCategory(HarnessToolDefinition tool) {
  // MCP : jamais `read` par défaut. Une règle explicite a déjà tranché plus haut.
  if (tool.source == HarnessToolSource.externalMcp ||
      tool.name.startsWith('mcp__')) {
    return ToolAccessCategory.write;
  }

  final name = tool.name.toLowerCase();
  final exact = _exactCategories[name];
  if (exact != null) return exact;

  if (_hasPrefix(name, _execPrefixes)) return ToolAccessCategory.exec;
  if (_hasPrefix(name, _readPrefixes)) return ToolAccessCategory.read;
  if (_hasToken(name, _readTokens)) return ToolAccessCategory.read;
  if (_hasPrefix(name, _writePrefixes)) return ToolAccessCategory.write;
  if (_hasToken(name, _writeTokens)) return ToolAccessCategory.write;

  // Natif inconnu : jamais lu par défaut.
  return ToolAccessCategory.exec;
}

bool _hasPrefix(String name, List<String> prefixes) {
  for (final prefix in prefixes) {
    if (name.startsWith(prefix)) return true;
  }
  return false;
}

bool _hasToken(String name, Set<String> tokens) {
  for (final token in name.split('_')) {
    if (tokens.contains(token)) return true;
  }
  return false;
}
