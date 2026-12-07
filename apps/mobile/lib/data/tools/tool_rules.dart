import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Portée d'une règle d'accès : globale, ou limitée à un projet.
enum RuleScope {
  global,
  project;

  static RuleScope fromName(Object? raw) => RuleScope.values.firstWhere(
    (value) => value.name == raw?.toString().trim().toLowerCase(),
    orElse: () => RuleScope.global,
  );
}

/// Type de correspondance d'une règle d'accès.
///
/// Ordre de priorité (du plus fort au plus faible) :
/// [tool] > [server] > [prefix] > [category].
enum RuleMatch {
  tool,
  server,
  prefix,
  category;

  static RuleMatch fromName(Object? raw) => RuleMatch.values.firstWhere(
    (value) => value.name == raw?.toString().trim().toLowerCase(),
    orElse: () => RuleMatch.tool,
  );
}

/// Règle persistée (JSON) qui force la catégorie et/ou la politique d'un outil.
class ToolRule {
  const ToolRule({
    required this.id,
    this.scope = RuleScope.global,
    this.projectId,
    required this.match,
    required this.pattern,
    this.category,
    this.policy,
  });

  final String id;
  final RuleScope scope;
  final String? projectId;
  final RuleMatch match;

  /// Nom exact, préfixe de nom, identifiant de serveur MCP ou nom de catégorie.
  final String pattern;

  /// Catégorie forcée ; null = la règle ne reclasse pas l'outil.
  final ToolAccessCategory? category;

  /// Politique forcée ; null = la règle ne fixe pas la politique.
  final ToolPolicy? policy;

  bool get isProjectScoped => scope == RuleScope.project && projectId != null;

  /// Vrai si la règle correspond à l'outil décrit.
  ///
  /// [category] n'est requis que pour [RuleMatch.category] (catégorie résolue
  /// de l'outil, après application des règles explicites).
  bool matches({
    required String toolName,
    String? serverId,
    ToolAccessCategory? category,
  }) {
    return switch (match) {
      RuleMatch.tool => toolName == pattern,
      RuleMatch.server => serverId != null && serverId == pattern,
      RuleMatch.prefix =>
        pattern.isNotEmpty && toolName.startsWith(pattern),
      RuleMatch.category =>
        category != null && pattern.toLowerCase() == category.name,
    };
  }

  /// Règle « toujours autoriser cette catégorie » (ex. Lecture d'un projet).
  static ToolRule alwaysAllowCategory(
    ToolAccessCategory category, {
    String? projectId,
  }) {
    return ToolRule(
      id: 'allow-${category.name}-${projectId ?? 'global'}',
      scope: projectId == null ? RuleScope.global : RuleScope.project,
      projectId: projectId,
      match: RuleMatch.category,
      pattern: category.name,
      policy: ToolPolicy.auto,
    );
  }

  ToolRule copyWith({
    String? id,
    RuleScope? scope,
    String? projectId,
    RuleMatch? match,
    String? pattern,
    ToolAccessCategory? category,
    ToolPolicy? policy,
  }) {
    return ToolRule(
      id: id ?? this.id,
      scope: scope ?? this.scope,
      projectId: projectId ?? this.projectId,
      match: match ?? this.match,
      pattern: pattern ?? this.pattern,
      category: category ?? this.category,
      policy: policy ?? this.policy,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'scope': scope.name,
    if (projectId != null) 'projectId': projectId,
    'match': match.name,
    'pattern': pattern,
    if (category != null) 'category': category!.name,
    if (policy != null) 'policy': policy!.name,
  };

  factory ToolRule.fromJson(Map<String, dynamic> json) {
    return ToolRule(
      id: json['id']?.toString() ?? '',
      scope: RuleScope.fromName(json['scope']),
      projectId: _cleanString(json['projectId']),
      match: RuleMatch.fromName(json['match']),
      pattern: json['pattern']?.toString() ?? '',
      category: _categoryFromName(json['category']),
      policy: _policyFromName(json['policy']),
    );
  }
}

/// Ensemble de règles avec résolution déterministe.
class ToolRuleSet {
  const ToolRuleSet([this.rules = const []]);

  final List<ToolRule> rules;

  static const List<RuleMatch> _matchPriority = <RuleMatch>[
    RuleMatch.tool,
    RuleMatch.server,
    RuleMatch.prefix,
    RuleMatch.category,
  ];

  /// Résout la règle gagnante.
  ///
  /// Priorité : règles du projet [projectId] d'abord, puis règles globales ;
  /// à portée égale : [RuleMatch.tool] > [RuleMatch.server] > [RuleMatch.prefix]
  /// > [RuleMatch.category] ; la première règle correspondante gagne.
  ///
  /// [category] est la catégorie déjà résolue de l'outil, nécessaire pour que
  /// les règles de type [RuleMatch.category] puissent correspondre.
  ToolRule? resolve({
    required String toolName,
    required String? serverId,
    required String? projectId,
    ToolAccessCategory? category,
  }) {
    final projectRules = projectId == null
        ? const <ToolRule>[]
        : rules
              .where(
                (rule) =>
                    rule.scope == RuleScope.project &&
                    rule.projectId == projectId,
              )
              .toList(growable: false);
    final globalRules = rules
        .where((rule) => rule.scope == RuleScope.global)
        .toList(growable: false);

    for (final bucket in <List<ToolRule>>[projectRules, globalRules]) {
      for (final kind in _matchPriority) {
        for (final rule in bucket) {
          if (rule.match != kind) continue;
          if (rule.matches(
            toolName: toolName,
            serverId: serverId,
            category: category,
          )) {
            return rule;
          }
        }
      }
    }
    return null;
  }

  /// Politique portée par la règle gagnante, ou null si aucune règle n'en fixe.
  ToolPolicy? policyFor({
    required String toolName,
    required String? serverId,
    required String? projectId,
    ToolAccessCategory? category,
  }) {
    return resolve(
      toolName: toolName,
      serverId: serverId,
      projectId: projectId,
      category: category,
    )?.policy;
  }
}

/// Décode les noms MCP stables `mcp__<préfixe_serveur>__<outil>`.
class McpNameParser {
  const McpNameParser._();

  static const String _marker = 'mcp__';

  /// Le préfixe serveur peut contenir des `_` simples : la coupure se fait sur
  /// le premier `__` rencontré après le marqueur.
  static ({String server, String tool})? parse(String name) {
    if (!name.startsWith(_marker)) return null;
    final rest = name.substring(_marker.length);
    final separator = rest.indexOf('__');
    if (separator <= 0 || separator + 2 >= rest.length) return null;
    return (
      server: rest.substring(0, separator),
      tool: rest.substring(separator + 2),
    );
  }
}

String? _cleanString(Object? raw) {
  final value = raw?.toString().trim();
  return value == null || value.isEmpty ? null : value;
}

ToolAccessCategory? _categoryFromName(Object? raw) {
  final value = raw?.toString().trim().toLowerCase();
  if (value == null || value.isEmpty) return null;
  for (final category in ToolAccessCategory.values) {
    if (category.name == value) return category;
  }
  return null;
}

ToolPolicy? _policyFromName(Object? raw) {
  final value = raw?.toString().trim().toLowerCase();
  if (value == null || value.isEmpty) return null;
  for (final policy in ToolPolicy.values) {
    if (policy.name == value) return policy;
  }
  return null;
}
