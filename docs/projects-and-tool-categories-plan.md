# Noklyr — catégories d'outils (read/write/exec) & Projets

Base : `main` @ `464ab98`. Contrainte structurante : **le schéma Drift ne bouge pas**
(`dev_dependencies` n'a ni `drift_dev` ni `build_runner`, `noklyr_database.g.dart` est committé et
ne peut pas être régénéré). La persistance Projet s'appuie donc sur les tables existantes :
`ProjectsTable` (identité : id, nom, description) + le KV chiffré `AgentMemoryTable`
(`project.config.<id>`, `app.activeProjectId`, `toolrule.<scope>.<id>`), via `AgentRepository`.
Aucune migration, aucune dépendance ajoutée.

## 1. Catégories d'accès

`lib/data/tools/tool_access.dart`
```dart
enum ToolAccessCategory { read, write, exec }      // labels FR : Lecture / Écriture / Exécution

/// Catégorie d'un outil : règles explicites > table native > défaut sûr.
ToolAccessCategory classifyTool(
  HarnessToolDefinition tool, {
  List<ToolRule> rules = const [],
});

/// Filtre du mode research : lecture seule + politique auto.
bool isResearchAllowed(HarnessToolDefinition tool, List<ToolRule> rules);
```
- **Natifs** : table `nom → catégorie` + préfixes.
  `fs_ls/fs_glob/fs_read/fs_grep`, `noklyr_list_*`, `noklyr_ssh_exec_readonly`, `noklyr_s3_presign_url`,
  `*_list/get/search/read/describe*`, `device_files_read_text`, `device_audit_overview` → **read**.
  `fs_write/fs_edit/fs_delete`, `noklyr_memory_set`, `noklyr_s3_write/patch/delete`, `*_create/update/delete/upsert/set/save/assign*`,
  `noklyr_artifacts` (upsert/patch/delete) → **write**.
  `noklyr_ssh_exec`, `noklyr_run_snippet`, `invoke_script`, `noklyr_create_tool`, `sandbox_exec`,
  `device_set_*`, `device_open_action`, `web_*`, `noklyr_business_api_fetch`, `execute_code` → **exec**.
  Tout natif inconnu → **exec** (jamais read par défaut).
- **MCP (`source == externalMcp`, `mcp__<serveur>__<outil>`) : défaut = `write` (sensible).**
  Jamais `read` sans garantie explicite. Les heuristiques de préfixe (`list_`, `get_`, `search_`,
  `read_`, `fetch_`, `describe_`, `show_`, `find_`, `query_`) ne s'appliquent QUE si un override
  explicite les active (`ToolRule(match: prefix|server|tool, category: read)`).

`lib/data/tools/tool_rules.dart`
```dart
enum RuleScope { global, project }
enum RuleMatch { tool, prefix, server, category }

class ToolRule {          // persistée en JSON
  final String id; final RuleScope scope; final String? projectId;
  final RuleMatch match; final String pattern;     // nom exact, préfixe, id serveur, ou catégorie
  final ToolAccessCategory? category;              // classe forcée
  final ToolPolicy? policy;                        // AUTO / CONFIRM / DENY
}
```
- Résolution : règles **projet** > règles **globales** > classifieur ; `DENY` gagne toujours.
- « Toujours autoriser Lecture sur ce projet » = `ToolRule(match: category, pattern: 'read', policy: auto)`.
- Activer un serveur MCP dans un projet n'ajoute **aucune** permission : les catégories et politiques
  restent évaluées outil par outil.

## 2. Projets

`lib/data/projects/project_config.dart`
```dart
class ProjectConfig {
  final String projectId, slug;
  final String? soul;                       // /projects/<slug>/SOUL.md
  final AgentExecutionMode? executionMode;  // surcharge
  final ToolCallingMode? toolMode;          // surcharge
  final List<String> sshNodeIds;            // accès explicites
  final List<String> s3ProfileIds;
  final List<CompanionScope> companionScopes; // pc + projet + chemins bornés
  final List<String> mcpServerIds;          // serveurs MCP activés pour CE projet
  final Map<String, List<String>> mcpToolAllowlist; // serveur → outils autorisés (vide = tous)
  final Map<ToolAccessCategory, ToolPolicy> categoryPolicies; // défaut read=auto, write=confirm, exec=confirm
  final List<ToolRule> rules;
}
```
`lib/data/projects/project_store.dart` : CRUD (via `CockpitRepository` pour l'identité + `AgentRepository`
pour `project.config.<id>`), `activeProjectId` / `setActiveProject`, `ProjectConfig.forProject`.

## 3. Câblage

- `LocalToolsRegistry.buildToolCatalog` : projet actif ⇒ MCP filtrés aux `mcpServerIds` (+ allowlist),
  SSH/S3 restreints aux accès déclarés.
- `LocalToolsRegistry.evaluatePolicy` : catégorie → politique (règle explicite, sinon politique de
  catégorie du projet, sinon politique de l'outil/serveur) ; `DENY` absolu ; mode `research` =
  catégorie `read` **et** `auto` uniquement.
- `RuntimeContextBuilder` : bloc `## Projet actif` (nom, slug, accès autorisés, MCP activés, règles de
  catégorie) — déterministe, sans secret.
- UI : sélecteur de projet actif (en-tête Agent + Workspace), écran Projets (config, accès SSH/S3/Companion,
  MCP, règles read/write/exec), carte d'approbation enrichie (badge catégorie + « Toujours autoriser
  <catégorie> sur ce projet »).

## Ordre d'exécution

1. **Lot 1 (socle, séquentiel)** : `tool_access.dart`, `tool_rules.dart`, `project_config.dart`,
   `project_store.dart` + tests (classifieur natif/MCP, résolution des règles, round-trip projet).
2. **Lot 2 & 3 (parallèles, après le socle)** : politique + approbations (registre/engine) /
   sélecteur + écran Projets. Fichiers disjoints, contrat = API du lot 1.
