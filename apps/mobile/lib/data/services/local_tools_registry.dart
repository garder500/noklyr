import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show Brightness;
import 'package:noklyr/data/extensions/extension_models.dart';
import 'package:noklyr/data/extensions/extensions_service.dart';
import 'package:noklyr/data/minigames/mini_game_artifact_bundler.dart';
import 'package:noklyr/data/minigames/mini_game_validator.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/artifact_blob_store.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/sandbox/package_manager_service.dart';
import 'package:noklyr/data/services/app_docs.dart';
import 'package:noklyr/data/services/business_api_service.dart';
import 'package:noklyr/data/services/device_harness_service.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/mcp_oauth_session.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/data/services/panel_source_service.dart';
import 'package:noklyr/data/services/s3_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/services/visual_preview_service.dart';
import 'package:noklyr/data/services/web_tools_service.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/domain/models/ssh_quick_import.dart';

/// Effective decision for executing a tool in the mobile Agent Harness.
enum EffectiveToolDecision { allow, confirm, deny }

/// Builds deterministic tool catalogs (for Prompt Cache stability), evaluates
/// 3-mode execution policies (`Policy` / `Ask` / `Auto`), and executes built-in
/// local SSH, S3 (+ patch), Memory, Automations/Reminders, Cockpit Panels,
/// GitHub/Business APIs, and External MCP tools.
class LocalToolsRegistry {
  LocalToolsRegistry({
    required this.nodesRepository,
    required this.storageRepository,
    required this.agentRepository,
    this.automationsRepository,
    this.cockpitRepository,
    this.projectStore,
    this.apiConnectorsRepository,
    this.dynamicToolsRepository,
    this.miniGamesRepository,
    this.artifactsRepository,
    this.onDeviceAiService,
    this.scriptRunnerService,
    this.packageManager,
    this.extensionsService,
    this.onAppStateChanged,
    NotificationService? notificationService,
    SshService? sshService,
    S3Service? s3Service,
    BusinessApiService? businessApiService,
    ExternalMcpClient? mcpClient,
    WebToolsService? webToolsService,
    DeviceHarnessService? deviceHarnessService,
    VisualPreviewService? visualPreviewService,
  }) : _notificationService =
           notificationService ?? NotificationService(enabled: false),
       _sshService = sshService ?? const SshService(),
       _s3Service = s3Service ?? S3Service(),
       _businessApi = businessApiService ?? BusinessApiService(),
       _mcpClient =
           mcpClient ??
           ExternalMcpClient(
             oauth: McpOAuthSession(repository: agentRepository),
           ),
       _webTools = webToolsService ?? WebToolsService(),
       _deviceHarness = deviceHarnessService ?? DeviceHarnessService(),
       _visualPreview = visualPreviewService ?? VisualPreviewService();

  final NodesRepository nodesRepository;
  final StorageRepository storageRepository;
  final AgentRepository agentRepository;
  final AutomationsRepository? automationsRepository;
  final CockpitRepository? cockpitRepository;

  /// Persistance des projets ; dérivée de [cockpitRepository] quand absente.
  final ProjectStore? projectStore;

  /// Pulls live panel payloads for Cockpit tools.
  final PanelSourceService _panelSources = PanelSourceService();
  final ApiConnectorsRepository? apiConnectorsRepository;
  final DynamicToolsRepository? dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final ArtifactsRepository? artifactsRepository;
  final OnDeviceAiService? onDeviceAiService;

  ArtifactsRepository? get _artifactsRepo =>
      artifactsRepository ?? miniGamesRepository?.artifacts;
  final ScriptRunnerService? scriptRunnerService;
  final PackageManagerService? packageManager;
  final ExtensionsService? extensionsService;
  Future<void> Function()? onAppStateChanged;
  final NotificationService _notificationService;
  final SshService _sshService;
  final S3Service _s3Service;
  final BusinessApiService _businessApi;
  final ExternalMcpClient _mcpClient;
  final WebToolsService _webTools;
  final DeviceHarnessService _deviceHarness;
  final VisualPreviewService _visualPreview;

  /// Enabled MCP servers that exposed no tools on the last catalog build
  /// ("Label: reason"). Lets the router/UI explain WHY nothing is reachable.
  final List<String> mcpIssues = [];

  ProjectStore? _resolvedProjectStore;
  ProjectConfig? _activeProject;
  bool _activeProjectLoaded = false;
  final List<ToolRule> _sessionGlobalRules = <ToolRule>[];

  ProjectStore? get _store {
    if (projectStore != null) return projectStore;
    final cockpit = cockpitRepository;
    if (cockpit == null) return null;
    return _resolvedProjectStore ??= ProjectStore(
      agentRepository: agentRepository,
      cockpitRepository: cockpit,
    );
  }

  /// Projet actif mis en cache (rafraîchi par [refreshActiveProject]).
  ProjectConfig? get activeProject => _activeProject;

  /// Nom lisible du projet actif, ou null (badge d'approbation).
  String? get activeProjectName => _activeProject?.name;

  /// Recharge le projet actif ; sans store, aucun projet n'est actif.
  Future<void> refreshActiveProject() async {
    final store = _store;
    if (store == null) {
      _activeProject = null;
      _activeProjectLoaded = true;
      return;
    }
    try {
      _activeProject = await store.activeProject();
    } catch (_) {
      _activeProject = null;
    }
    _activeProjectLoaded = true;
  }

  /// Projet actif résolu à la demande (null si aucun projet actif).
  Future<ProjectConfig?> resolveActiveProject() => _ensureActiveProject();

  Future<ProjectConfig?> _ensureActiveProject() async {
    if (!_activeProjectLoaded) await refreshActiveProject();
    return _activeProject;
  }

  /// Règles du projet actif d'abord, puis les règles globales.
  List<ToolRule> get _rules => <ToolRule>[
    ...?_activeProject?.rules,
    ..._sessionGlobalRules,
  ];

  /// Catégorie d'accès de [tool] selon le projet actif et ses règles.
  ToolAccessCategory categoryFor(HarnessToolDefinition tool) => classifyTool(
    tool,
    rules: _rules,
    projectId: _activeProject?.projectId,
  );

  /// Catégorie d'accès d'un outil connu seulement par son nom (UI).
  ToolAccessCategory categoryForName(String toolName) {
    final parsed = McpNameParser.parse(toolName);
    return categoryFor(
      HarnessToolDefinition(
        name: toolName,
        description: '',
        inputSchema: const <String, dynamic>{},
        source: parsed == null
            ? HarnessToolSource.localVfs
            : HarnessToolSource.externalMcp,
        remoteToolName: parsed?.tool,
      ),
    );
  }

  /// « Toujours autoriser [category] » : règle du projet actif, sinon règle
  /// globale de session (aucun store global n'existe encore).
  Future<bool> alwaysAllowCategory(ToolAccessCategory category) async {
    await refreshActiveProject();
    final project = _activeProject;
    final store = _store;
    if (project != null && store != null) {
      final rule = ToolRule.alwaysAllowCategory(
        category,
        projectId: project.projectId,
      );
      final rules = <ToolRule>[
        ...project.rules.where((existing) => existing.id != rule.id),
        rule,
      ];
      final updated = project.copyWith(rules: rules, updatedAt: DateTime.now());
      await store.saveProject(updated);
      _activeProject = updated;
      return true;
    }
    final rule = ToolRule.alwaysAllowCategory(category);
    if (!_sessionGlobalRules.any((existing) => existing.id == rule.id)) {
      _sessionGlobalRules.add(rule);
    }
    return true;
  }

  /// Message FR actionnable quand le projet borne l'accès, sinon null.
  Future<String?> describeDenial({
    required HarnessToolDefinition tool,
    required Map<String, dynamic> arguments,
  }) async {
    final project = await _ensureActiveProject();
    if (project == null) return null;
    return _boundedDenial(project, tool, arguments);
  }

  /// Returns an alphabetically sorted, deterministic tool list for [endpoint].
  Future<List<HarnessToolDefinition>> buildToolCatalog(
    AgentEndpoint endpoint,
  ) async {
    if (!endpoint.enableTools) return const [];
    final tools = <HarnessToolDefinition>[];
    mcpIssues.clear();
    await refreshActiveProject();
    final project = _activeProject;

    if (endpoint.enableLocalSshTools) {
      tools.addAll(_sshToolDefinitions);
    }
    if (endpoint.enableLocalS3Tools) {
      tools.addAll(_s3ToolDefinitions);
    }
    if (endpoint.enableLocalMemoryTools) {
      tools.addAll(_memoryToolDefinitions);
    }
    if (automationsRepository != null) {
      tools.addAll(_automationToolDefinitions);
    }
    if (cockpitRepository != null) {
      tools.addAll(_cockpitToolDefinitions);
    }
    if (apiConnectorsRepository != null) {
      tools.addAll(_businessApiToolDefinitions);
    }
    tools.addAll(_appManagementToolDefinitions);
    final deviceStatus = await _deviceHarness.getPermissionsStatus();
    for (final dt in _deviceToolDefinitions) {
      final domain = _deviceToolDomain[dt.name];
      if (domain == null || deviceStatus.isDomainActive(domain)) {
        tools.add(dt);
      }
    }
    tools.addAll(_webAndScriptToolDefinitions);
    if (_artifactsRepo != null) {
      tools.addAll(_artifactToolDefinitions);
    }
    if (miniGamesRepository != null) {
      tools.addAll(_miniGameToolDefinitions);
    }
    if (endpoint.enableVisualPreview &&
        (_artifactsRepo != null || miniGamesRepository != null)) {
      tools.addAll(_visualPreviewToolDefinitions);
    }
    if (packageManager != null) {
      tools.addAll(_sandboxPackageToolDefinitions);
    }
    if (extensionsService != null) {
      tools.addAll(_extensionToolDefinitions);
      final activeExts = await extensionsService!.listActiveExtensions();
      for (final ext in activeExts) {
        for (final toolDef in ext.manifest.tools) {
          tools.add(
            HarnessToolDefinition(
              name: ext.fullToolName(toolDef),
              description:
                  '[Extension ${ext.manifest.name}] ${toolDef.description}',
              inputSchema: toolDef.inputSchema,
              source: HarnessToolSource.dynamicScript,
            ),
          );
        }
      }
    }

    if (dynamicToolsRepository != null) {
      final savedDynamic = await dynamicToolsRepository!.listTools();
      for (final dt in savedDynamic) {
        Map<String, dynamic> schema;
        try {
          final parsed = jsonDecode(dt.inputSchemaJson);
          schema = parsed is Map<String, dynamic>
              ? parsed
              : const {'type': 'object', 'properties': <String, dynamic>{}};
        } catch (_) {
          schema = const {'type': 'object', 'properties': <String, dynamic>{}};
        }
        tools.add(
          HarnessToolDefinition(
            name: dt.name,
            description: '[Dynamic ${dt.runtime.label} Tool] ${dt.description}',
            inputSchema: schema,
            source: HarnessToolSource.dynamicScript,
          ),
        );
      }
    }

    // MCP servers are enabled GLOBALLY (server.enabled), for every assistant.
    {
      final allServers = await agentRepository.listExternalMcpServers();
      final disabled = [
        for (final s in allServers)
          if (!s.enabled) s.label,
      ];
      if (disabled.isNotEmpty) {
        mcpIssues.add(
          'MCP server(s) ${disabled.join(', ')} are disabled (enable them in the MCP servers list).',
        );
      }
      for (var server in allServers) {
        if (!server.enabled) continue;
        // Un projet actif borne les serveurs MCP : aucun listé ⇒ aucun outil.
        if (project != null && !project.mcpServerIds.contains(server.id)) {
          continue;
        }
        // Empty cache (e.g. server was offline when added): refresh live once.
        var cachedCount = 0;
        try {
          final c = jsonDecode(server.cachedToolsJson);
          if (c is List) cachedCount = c.length;
        } catch (_) {}
        if (cachedCount == 0) {
          try {
            final discovered = await _mcpClient
                .discoverTools(server)
                .timeout(const Duration(seconds: 6));
            if (discovered.isNotEmpty) {
              server = server.copyWith(
                cachedToolsJson: jsonEncode(discovered),
                lastSyncedAt: DateTime.now(),
              );
              await agentRepository.updateExternalMcpServer(server);
            } else {
              mcpIssues.add('${server.label}: server returned 0 tools');
            }
          } catch (e) {
            mcpIssues.add('${server.label}: $e');
          }
        }
        final safePrefix = server.label.toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]+'),
          '_',
        );
        try {
          final rawList = jsonDecode(server.cachedToolsJson);
          if (rawList is List) {
            for (final item in rawList.whereType<Map<String, dynamic>>()) {
              final remoteName = item['name']?.toString() ?? '';
              if (remoteName.isEmpty) continue;
              if (project != null &&
                  !project.allowsMcpTool(server.id, remoteName)) {
                continue;
              }
              final schema = item['inputSchema'];
              tools.add(
                HarnessToolDefinition(
                  name: 'mcp__${safePrefix}__$remoteName',
                  description:
                      '[MCP ${server.label}] ${item['description'] ?? remoteName}',
                  inputSchema: schema is Map<String, dynamic>
                      ? schema
                      : {'type': 'object', 'properties': <String, dynamic>{}},
                  source: HarnessToolSource.externalMcp,
                  mcpServerId: server.id,
                  remoteToolName: remoteName,
                ),
              );
            }
          }
        } catch (_) {
          // Skip malformed cached schema.
        }
      }
    }

    if (project != null && project.disabledNativeToolGroups.isNotEmpty) {
      tools.removeWhere(
        (tool) => !project.allowsNativeTool(tool.name, source: tool.source),
      );
    }

    // Deterministic alphabetical sort preserves Anthropic & OpenAI Prompt Cache prefix.
    tools.sort((a, b) => a.name.compareTo(b.name));
    return tools;
  }

  /// Evaluates whether [toolName] with [arguments] should run automatically,
  /// require user confirmation, or be denied under [mode].
  Future<EffectiveToolDecision> evaluatePolicy({
    required AgentExecutionMode mode,
    required HarnessToolDefinition tool,
    required Map<String, dynamic> arguments,
  }) async {
    final project = await _ensureActiveProject();
    if (project != null &&
        !project.allowsNativeTool(tool.name, source: tool.source)) {
      return EffectiveToolDecision.deny;
    }
    final rules = _rules;
    final category = classifyTool(
      tool,
      rules: rules,
      projectId: project?.projectId,
    );
    final rulePolicy = ToolRuleSet(rules).policyFor(
      toolName: tool.name,
      serverId: tool.mcpServerId,
      projectId: project?.projectId,
      category: category,
    );

    // DENY is absolute : une règle explicite ou le périmètre du projet bloque
    // avant toute autre considération.
    if (rulePolicy == ToolPolicy.deny) return EffectiveToolDecision.deny;
    if (project != null &&
        await _boundedDenial(project, tool, arguments) != null) {
      return EffectiveToolDecision.deny;
    }

    // Puis la politique granulaire de l'outil/serveur/nœud (DENY prioritaire).
    final granular = await _resolveGranularPolicy(tool, arguments);
    if (granular == ToolPolicy.deny) return EffectiveToolDecision.deny;

    final resolved =
        rulePolicy ?? project?.policyForCategory(category) ?? granular;

    return switch (mode) {
      AgentExecutionMode.ask => EffectiveToolDecision.confirm,
      AgentExecutionMode.auto => EffectiveToolDecision.allow,
      AgentExecutionMode.policy => switch (resolved) {
        ToolPolicy.auto => EffectiveToolDecision.allow,
        ToolPolicy.confirm => EffectiveToolDecision.confirm,
        ToolPolicy.deny => EffectiveToolDecision.deny,
      },
    };
  }

  /// Refus explicite quand un nœud SSH ou un profil S3 sort du périmètre du
  /// projet actif. Le périmètre est l'union des accès déclarés SSH et des
  /// compagnons appairés ; vide ⇒ aucun bornage (comportement historique).
  Future<String?> _boundedDenial(
    ProjectConfig project,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async {
    final isSsh =
        tool.source == HarnessToolSource.localSsh ||
        tool.name.startsWith('noklyr_ssh_') ||
        tool.name == 'noklyr_run_snippet';
    if (isSsh) {
      final ref = _argRef(arguments, const <String>['node', 'node_id', 'nodeId']);
      if (ref == null) return null;
      final allowed = <String>{
        ...project.sshNodeIds,
        ...project.companionScopes.map((scope) => scope.peerId),
      };
      if (allowed.isEmpty) return null;
      if (await _refWithin(ref, allowed, ssh: true)) return null;
      return 'Nœud « $ref » hors du périmètre du projet ${project.name} : '
          'ajoute-le aux accès SSH du projet avant de réessayer.';
    }

    final isS3 =
        tool.source == HarnessToolSource.localS3 ||
        tool.name.startsWith('noklyr_s3_') ||
        tool.name.startsWith('noklyr_add_s3_') ||
        tool.name.startsWith('noklyr_update_s3_') ||
        tool.name.startsWith('noklyr_delete_s3_');
    if (isS3) {
      final ref = _argRef(arguments, const <String>['profile', 'profile_id']);
      if (ref == null) return null;
      final allowed = project.s3ProfileIds.toSet();
      if (allowed.isEmpty) return null;
      if (await _refWithin(ref, allowed, ssh: false)) return null;
      return 'Profil S3 « $ref » hors du périmètre du projet ${project.name} : '
          'ajoute-le aux accès du projet avant de réessayer.';
    }
    return null;
  }

  String? _argRef(Map<String, dynamic> arguments, List<String> keys) {
    for (final key in keys) {
      final value = arguments[key]?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  /// Un identifiant, un libellé ou un libellé de nœud/profil résolu.
  Future<bool> _refWithin(
    String ref,
    Set<String> allowed, {
    required bool ssh,
  }) async {
    if (allowed.contains(ref)) return true;
    if (ssh) {
      final node = await _findNode(ref);
      return node != null && allowed.contains(node.id);
    }
    final lower = ref.toLowerCase();
    for (final profile in await storageRepository.listProfiles()) {
      if (profile.id == ref || profile.label.toLowerCase() == lower) {
        return allowed.contains(profile.id);
      }
    }
    return false;
  }

  Future<ToolPolicy> _resolveGranularPolicy(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async {
    switch (tool.source) {
      case HarnessToolSource.localVfs:
      case HarnessToolSource.localMemory:
      case HarnessToolSource.localAutomation:
      case HarnessToolSource.localCockpit:
      case HarnessToolSource.localWeb:
        if (tool.name == 'sandbox_install_package' ||
            tool.name == 'sandbox_remove_package' ||
            tool.name == 'noklyr_extension_install_deps') {
          return ToolPolicy.confirm;
        }
        return ToolPolicy.auto;
      case HarnessToolSource.localDevice:
        return _confirmDeviceTools.contains(tool.name)
            ? ToolPolicy.confirm
            : ToolPolicy.auto;
      case HarnessToolSource.dynamicScript:
        if (tool.name == 'invoke_script' ||
            tool.name == 'noklyr_create_tool' ||
            tool.name == 'noklyr_delete_tool') {
          return ToolPolicy.confirm;
        }
        if (tool.name.startsWith('ext__')) {
          final match = await _resolveExtensionTool(tool.name);
          if (match == null) return ToolPolicy.deny;
          return match.tool.policy ?? ToolPolicy.confirm;
        }
        final saved = await dynamicToolsRepository?.getToolByName(tool.name);
        return saved?.policy ?? ToolPolicy.confirm;
      case HarnessToolSource.localBusinessApi:
        final repo = apiConnectorsRepository;
        if (repo == null) return ToolPolicy.confirm;
        if (tool.name == 'noklyr_github_list_repos' ||
            tool.name == 'noklyr_github_read_file' ||
            tool.name == 'noklyr_github_ci_runs') {
          return ToolPolicy.auto;
        }
        final connector = await repo.findByRefOrPreset(
          arguments['connector']?.toString() ?? '',
          fallbackPreset: tool.name.startsWith('noklyr_github_')
              ? ApiConnectorPreset.github
              : null,
        );
        return connector?.defaultPolicy ?? ToolPolicy.confirm;
      case HarnessToolSource.externalMcp:
        final servers = await agentRepository.listExternalMcpServers();
        final server = servers
            .where((s) => s.id == tool.mcpServerId)
            .firstOrNull;
        return server?.defaultPolicy ?? ToolPolicy.confirm;
      case HarnessToolSource.localSsh:
        if (tool.name == 'noklyr_list_nodes') return ToolPolicy.auto;
        if (tool.name == 'noklyr_add_node' ||
            tool.name == 'noklyr_add_snippet') {
          return ToolPolicy.confirm;
        }
        final node = await _findNode(arguments['node']?.toString() ?? '');
        if (node == null) return ToolPolicy.auto;
        if (tool.name == 'noklyr_ssh_probe_metrics' ||
            tool.name == 'noklyr_ssh_exec_readonly') {
          return node.mcpReadonlyPolicy;
        }
        return node.mcpExecPolicy;
      case HarnessToolSource.localS3:
        if (tool.name == 'noklyr_add_s3_bucket') return ToolPolicy.confirm;
        final target = await _resolveS3Target(arguments);
        final profile = target?.profile;
        if (profile == null) return ToolPolicy.auto;
        // Les doublons list/read/write/patch/delete sont couverts par fs_*, dont
        // la politique vient du routeur VFS (mêmes règles sur /s3).
        return switch (tool.name) {
          'noklyr_s3_presign_url' => profile.mcpGetPolicy,
          _ => ToolPolicy.confirm,
        };
    }
  }

  /// Executes a local or external MCP tool and returns text output for the LLM.
  Future<String> executeTool(
    HarnessToolDefinition tool,
    Map<String, dynamic> args, {
    AgentEndpoint? callerEndpoint,
  }) async {
    try {
      if (tool.source == HarnessToolSource.externalMcp &&
          tool.mcpServerId != null) {
        final servers = await agentRepository.listExternalMcpServers();
        final server = servers
            .where((s) => s.id == tool.mcpServerId)
            .firstOrNull;
        if (server == null) return 'Error: MCP server not found.';
        return await _mcpClient.callTool(
          server,
          toolName: tool.remoteToolName ?? tool.name,
          arguments: args,
        );
      }

      final result = await switch (tool.name) {
        'noklyr_list_nodes' => _execListNodes(),
        'noklyr_add_node' => _execAddNode(args),
        'noklyr_accept_host_key' => _execAcceptHostKey(args),
        'noklyr_update_node' => _execUpdateNode(args),
        'noklyr_delete_node' => _execDeleteNode(args),
        'noklyr_delete_snippet' => _execDeleteSnippet(args),
        'noklyr_save_key' => _execSaveKey(args),
        'noklyr_delete_key' => _execDeleteKey(args),
        'noklyr_list_ssh_groups' => _execListSshGroups(),
        'noklyr_create_ssh_group' => _execCreateSshGroup(args),
        'noklyr_update_ssh_group' => _execUpdateSshGroup(args),
        'noklyr_delete_ssh_group' => _execDeleteSshGroup(args),
        'noklyr_create_assistant' => _execCreateAssistant(args),
        'noklyr_update_assistant' => _execUpdateAssistant(args),
        'noklyr_delete_assistant' => _execDeleteAssistant(args),
        'noklyr_rename_project' => _execRenameProject(args),
        'noklyr_delete_project' => _execDeleteProject(args),
        'noklyr_update_s3_bucket' => _execUpdateS3Bucket(args),
        'noklyr_delete_s3_bucket' => _execDeleteS3Bucket(args),
        'noklyr_update_external_mcp' => _execUpdateExternalMcp(args),
        'noklyr_delete_external_mcp' => _execDeleteExternalMcp(args),
        'noklyr_add_snippet' => _execAddSnippet(args),
        'noklyr_ssh_probe_metrics' => _execSshProbe(args),
        'noklyr_ssh_exec_readonly' ||
        'noklyr_ssh_exec' => _execSshCommand(args),
        'noklyr_run_snippet' => _execRunSnippet(args),
        // Doublons S3 retirés : fs_* les couvre sur /s3 (une seule API fichiers).
        'noklyr_add_s3_bucket' => _execAddS3Bucket(args),
        'noklyr_s3_presign_url' => _execS3Presign(args),
        'noklyr_memory_list' => _execMemoryList(),
        'noklyr_memory_get' => _execMemoryGet(args),
        'noklyr_memory_set' => _execMemorySet(args),
        'noklyr_schedule_reminder' => _execScheduleReminder(args),
        'noklyr_schedule_background_check' => _execScheduleBackgroundCheck(
          args,
        ),
        'noklyr_list_automations' => _execListAutomations(),
        'noklyr_delete_automation' => _execDeleteAutomation(args),
        'noklyr_create_project' => _execCreateProject(args),
        'noklyr_list_projects' => _execListProjects(),
        'noklyr_create_panel' => _execCreatePanel(args),
        'noklyr_update_panel' => _execUpdatePanel(args),
        'noklyr_list_panels' => _execListPanels(),
        'noklyr_delete_panel' => _execDeletePanel(args),
        'noklyr_set_panel_source' => _execSetPanelSource(args),
        'noklyr_refresh_panel' => _execRefreshPanel(args),
        'search_docs' => _execSearchDocs(args),
        'noklyr_add_external_mcp' => _execAddExternalMcp(args),
        'noklyr_add_api_connector' => _execAddApiConnector(args),
        'noklyr_github_list_repos' => _execGithubListRepos(args),
        'noklyr_github_read_file' => _execGithubReadFile(args),
        'noklyr_github_commit_file' => _execGithubCommitFile(args),
        'noklyr_github_patch_file' => _execGithubPatchFile(args),
        'noklyr_github_ci_runs' => _execGithubCiRuns(args),
        'noklyr_business_api_fetch' => _execBusinessApiFetch(args),
        'web_search' => _execWebSearch(args),
        'web_scrape' => _execWebScrape(args),
        'local_translate' => _execLocalTranslate(args),
        'device_audit_overview' => _execDeviceAudit(),
        'device_files_roots' => _execDeviceFilesRoots(),
        'device_files_list' => _execDeviceFilesList(args),
        'device_files_search' => _execDeviceFilesSearch(args),
        'device_files_read_text' => _execDeviceFilesReadText(args),
        'device_files_write_text' => _execDeviceFilesWriteText(args),
        'device_calendar_list' => _execDeviceCalendarList(),
        'device_calendar_events' => _execDeviceCalendarEvents(args),
        'device_calendar_search' => _execDeviceCalendarSearch(args),
        'device_calendar_free_slots' => _execDeviceCalendarFreeSlots(args),
        'device_calendar_create_event' => _execDeviceCalendarCreateEvent(args),
        'device_calendar_update_event' => _execDeviceCalendarUpdateEvent(args),
        'device_calendar_delete_event' => _execDeviceCalendarDeleteEvent(args),
        'device_contacts_search' => _execDeviceContactsSearch(args),
        'device_contacts_upsert' => _execDeviceContactsUpsert(args),
        'device_location_current' => _execDeviceLocationCurrent(),
        'device_clipboard_read' => _execDeviceClipboardRead(),
        'device_clipboard_write' => _execDeviceClipboardWrite(args),
        'device_set_alarm' => _execDeviceSetAlarm(args),
        'device_set_timer' => _execDeviceSetTimer(args),
        'device_set_flashlight' => _execDeviceSetFlashlight(args),
        'device_set_volume' => _execDeviceSetVolume(args),
        'device_open_action' => _execDeviceOpenAction(args),
        'device_vision_ocr' => _execDeviceVisionOcr(args),
        'device_vision_scan_qr' => _execDeviceVisionScanQr(args),
        'device_vision_extract_entities' => _execDeviceVisionExtractEntities(
          args,
        ),
        'device_vision_generate_qr' => _execDeviceVisionGenerateQr(args),
        'invoke_script' => _execInvokeScript(args),
        'noklyr_create_tool' => _execCreateDynamicTool(args),
        'noklyr_delete_tool' => _execDeleteDynamicTool(args),
        'noklyr_list_minigames' => _execListMiniGames(),
        'noklyr_read_minigame' => _execReadMiniGame(args),
        'noklyr_create_minigame' => _execCreateMiniGame(args),
        'noklyr_patch_minigame' => _execPatchMiniGame(args),
        'noklyr_update_minigame' => _execUpdateMiniGame(args),
        'noklyr_delete_minigame' => _execDeleteMiniGame(args),
        'noklyr_minigame_matches' => _execMiniGameMatches(args),
        'noklyr_minigame_artifacts' => _execMiniGameArtifacts(args),
        'noklyr_artifacts' => _execAppArtifacts(args),
        'noklyr_preview_render' => _execPreviewRender(
          args,
          callerEndpoint: callerEndpoint,
        ),
        'sandbox_install_package' => _execSandboxInstallPackage(args),
        'sandbox_list_packages' => _execSandboxListPackages(args),
        'sandbox_remove_package' => _execSandboxRemovePackage(args),
        'noklyr_extension_list' => _execExtensionList(),
        'noklyr_extension_install_deps' => _execExtensionInstallDeps(args),
        _ =>
          tool.name.startsWith('ext__')
              ? _execExtensionTool(tool.name, args)
              : (tool.source == HarnessToolSource.dynamicScript
                  ? _execSavedDynamicTool(tool.name, args)
                  : Future.value('Error: Unknown tool ${tool.name}')),
      };
      await onAppStateChanged?.call();
      return result;
    } catch (e) {
      return 'Tool execution error: $e';
    }
  }

  // ---------------------------------------------------------------------------
  // Local Tool Implementations
  // ---------------------------------------------------------------------------

  Future<SshNode?> _findNode(String ref) async {
    final nodes = await nodesRepository.listNodes();
    final lower = ref.trim().toLowerCase();
    for (final n in nodes) {
      if (n.id == ref || n.label.toLowerCase() == lower) return n;
    }
    return null;
  }

  Future<({S3Profile profile, String bucket})?> _resolveS3Target(
    Map<String, dynamic> args,
  ) async {
    final profiles = await storageRepository.listProfiles();
    final profileRef =
        (args['profile'] ?? args['profile_id'])?.toString().trim() ?? '';
    final bucketRef = args['bucket']?.toString().trim() ?? '';

    S3Profile? matchProfile(String needle) {
      final lower = needle.toLowerCase();
      if (lower.isEmpty) return null;
      for (final p in profiles) {
        if (p.id == needle ||
            p.label.toLowerCase() == lower ||
            (p.hasPinnedBucket && p.bucket.toLowerCase() == lower)) {
          return p;
        }
      }
      return null;
    }

    if (profileRef.isNotEmpty) {
      final prof = matchProfile(profileRef);
      if (prof == null) return null;
      final resolvedBucket =
          bucketRef.isNotEmpty ? bucketRef : prof.bucket.trim();
      return (profile: prof, bucket: resolvedBucket);
    }

    if (bucketRef.isNotEmpty) {
      final prof = matchProfile(bucketRef);
      if (prof != null) {
        final resolvedBucket =
            prof.hasPinnedBucket ? prof.bucket.trim() : bucketRef;
        return (profile: prof, bucket: resolvedBucket);
      }
      final discoveryProfiles =
          profiles.where((p) => p.isDiscoveryMode).toList();
      if (discoveryProfiles.length == 1) {
        return (profile: discoveryProfiles.first, bucket: bucketRef);
      }
    }
    return null;
  }

  Future<String> _execListNodes() async {
    final nodes = await nodesRepository.listNodes();
    return jsonEncode(
      nodes
          .map(
            (n) => {
              'id': n.id,
              'label': n.label,
              'endpoint': n.endpointDisplay,
              'tags': n.tags,
              'readonly_policy': n.mcpReadonlyPolicy.name,
              'exec_policy': n.mcpExecPolicy.name,
            },
          )
          .toList(),
    );
  }

  Future<String> _execSshProbe(Map<String, dynamic> args) async {
    final node = await _findNode(args['node']?.toString() ?? '');
    if (node == null) return 'Error: SSH node not found.';
    final ctx = await nodesRepository.resolveConnectionContext(node);
    final m = await _sshService.fetchAgentlessMetrics(
      ctx.node,
      key: ctx.key,
      jumpNode: ctx.jumpNode,
      jumpKey: ctx.jumpKey,
    );
    return jsonEncode({
      'node': node.label,
      'uptime': m.uptime,
      'load_avg': m.loadAvg,
      'ram': '${m.ramUsedPercent}% (${m.ramSummary})',
      'disk_root': '${m.diskUsedPercent}% (${m.diskSummary})',
    });
  }

  /// Persist the host key observed on a successful connection, exactly like the
  /// interactive terminal does. Without this, the agent path would never pin a
  /// host key and later MITM checks would be blind.
  Future<void> _adoptHostKey(SshNode node, String? fingerprint) async {
    if (fingerprint == null ||
        fingerprint.isEmpty ||
        fingerprint == node.hostKeyFingerprint) {
      return;
    }
    await nodesRepository.updateNode(
      node.copyWith(hostKeyFingerprint: fingerprint),
    );
  }

  /// First contact: the key is unknown, so nothing is trusted yet.
  String _hostKeyFirstSeen(HostKeyFirstSeenException e, SshNode node) =>
      jsonEncode({
        'error': 'host_key_unverified',
        'node': node.label,
        'node_id': node.id,
        'host': e.host,
        'key_type': e.keyType,
        'actual_fingerprint': e.fingerprint,
        'is_jump_host': e.isJumpHost,
        'accept_with': 'noklyr_accept_host_key',
        'message':
            'Clé d\'hôte jamais vue pour ${node.label}. Demande à '
            'l\'utilisateur s\'il l\'accepte, puis appelle '
            'noklyr_accept_host_key.',
      });

  /// Machine-readable refusal so the chat (and the model) can offer to trust the
  /// presented key with `noklyr_accept_host_key` instead of guessing.
  String _hostKeyRefusal(HostKeyMismatchException e, SshNode node) =>
      jsonEncode({
        'error': 'host_key_mismatch',
        'node': node.label,
        'node_id': node.id,
        'host': e.host,
        'expected_fingerprint': e.expectedFingerprint,
        'actual_fingerprint': e.actualFingerprint,
        'is_jump_host': e.isJumpHost,
        'accept_with': 'noklyr_accept_host_key',
        'message':
            'La clé d\'hôte de ${node.label} a changé. Vérifie avec '
            'l\'utilisateur, puis appelle noklyr_accept_host_key.',
      });

  Future<String> _execSshCommand(Map<String, dynamic> args) async {
    final node = await _findNode(args['node']?.toString() ?? '');
    if (node == null) return 'Error: SSH node not found.';
    final command = args['command']?.toString() ?? '';
    if (command.isEmpty) return 'Error: command is required.';
    final ctx = await nodesRepository.resolveConnectionContext(node);
    try {
      final res = await _sshService.execOneShot(
        ctx.node,
        command,
        key: ctx.key,
        jumpNode: ctx.jumpNode,
        jumpKey: ctx.jumpKey,
      );
      await _adoptHostKey(ctx.node, res.verifiedFingerprint);
      return 'exit=${res.exitCode} (${res.durationMs}ms)\n${res.combinedOutput}';
    } on HostKeyFirstSeenException catch (e) {
      return _hostKeyFirstSeen(e, ctx.node);
    } on HostKeyMismatchException catch (e) {
      return _hostKeyRefusal(e, ctx.node);
    }
  }

  /// Trust the key currently presented by a node (the "Accepter" of the chat).
  Future<String> _execAcceptHostKey(Map<String, dynamic> args) async {
    final ref = _argString(args, 'node') ?? '';
    final nodeId = await _resolveNodeRef(ref);
    if (nodeId == null) {
      return 'Error: unknown node "$ref". Nothing accepted.';
    }
    final node = await nodesRepository.getNode(nodeId);
    if (node == null) return 'Error: node $nodeId not found.';
    final fingerprint = _argString(args, 'fingerprint') ?? '';
    if (fingerprint.isEmpty) {
      return 'Error: fingerprint is required (use the actual_fingerprint of the '
          'failure). Nothing accepted.';
    }
    await nodesRepository.updateNode(
      node.copyWith(hostKeyFingerprint: fingerprint),
    );
    return jsonEncode({
      'accepted': fingerprint,
      'node': node.label,
      'node_id': node.id,
    });
  }

  Future<String> _execRunSnippet(Map<String, dynamic> args) async {
    final node = await _findNode(args['node']?.toString() ?? '');
    if (node == null) return 'Error: SSH node not found.';
    final name = args['snippet_name']?.toString().toLowerCase() ?? '';
    final snippets = await nodesRepository.listSnippetsForNode(node.id);
    final snippet = snippets
        .where((s) => s.name.toLowerCase() == name)
        .firstOrNull;
    if (snippet == null) return 'Error: Snippet "$name" not found.';
    final ctx = await nodesRepository.resolveConnectionContext(node);
    try {
      final res = await _sshService.execOneShot(
        ctx.node,
        snippet.command,
        key: ctx.key,
        jumpNode: ctx.jumpNode,
        jumpKey: ctx.jumpKey,
      );
      await _adoptHostKey(ctx.node, res.verifiedFingerprint);
      return 'exit=${res.exitCode}\n${res.combinedOutput}';
    } on HostKeyFirstSeenException catch (e) {
      return _hostKeyFirstSeen(e, ctx.node);
    } on HostKeyMismatchException catch (e) {
      return _hostKeyRefusal(e, ctx.node);
    }
  }

  Future<String> _execS3Presign(Map<String, dynamic> args) async {
    final target = await _resolveS3Target(args);
    if (target == null) return 'Error: S3 profile/bucket not found.';
    if (target.bucket.isEmpty) {
      return 'Error: S3 profile "${target.profile.label}" is in discovery mode; specify "bucket".';
    }
    final key = args['key']?.toString() ?? '';
    final minutes = int.tryParse(args['minutes']?.toString() ?? '15') ?? 15;
    final uri = _s3Service.generatePresignedGetUrl(
      target.profile,
      key,
      bucket: target.bucket,
      expires: Duration(minutes: minutes.clamp(1, 1440)),
    );
    return uri.toString();
  }

  Future<String> _execMemoryList() async {
    final entries = await agentRepository.listMemory();
    return jsonEncode(
      entries.map((e) => {'key': e.key, 'value': e.value}).toList(),
    );
  }

  Future<String> _execMemoryGet(Map<String, dynamic> args) async {
    final key = args['key']?.toString() ?? '';
    final val = await agentRepository.getMemory(key);
    return val ?? '(not found)';
  }

  Future<String> _execMemorySet(Map<String, dynamic> args) async {
    final key = args['key']?.toString() ?? '';
    final value = args['value']?.toString() ?? '';
    if (key.isEmpty) return 'Error: key is required.';
    await agentRepository.setMemory(key, value);
    return 'Saved memory key "$key".';
  }

  Future<String> _execScheduleReminder(Map<String, dynamic> args) async {
    final repo = automationsRepository;
    if (repo == null) return 'Error: Automations repository unavailable.';

    final title = args['title']?.toString().trim() ?? 'Noklyr Reminder';
    final message = args['message']?.toString().trim() ?? title;
    final inMinutes = int.tryParse(args['in_minutes']?.toString() ?? '');
    final atIso = args['at_iso']?.toString();
    final repeatMinutes = int.tryParse(
      args['repeat_minutes']?.toString() ?? '',
    );

    DateTime scheduledAt;
    if (atIso != null && atIso.isNotEmpty) {
      scheduledAt =
          DateTime.tryParse(atIso) ??
          DateTime.now().add(Duration(minutes: inMinutes ?? 15));
    } else {
      scheduledAt = DateTime.now().add(Duration(minutes: inMinutes ?? 15));
    }

    final task = await repo.createTask(
      title: title,
      kind: AutomationKind.reminder,
      intervalMinutes: (repeatMinutes != null && repeatMinutes > 0)
          ? repeatMinutes
          : null,
      nextRunAt: scheduledAt,
      commandOrPrompt: message,
    );

    await _notificationService.scheduleReminder(
      id: task.notificationId,
      title: task.title,
      body: message,
      scheduledAt: scheduledAt,
    );

    return jsonEncode({
      'id': task.id,
      'title': task.title,
      'scheduled_at': scheduledAt.toIso8601String(),
      'repeat_minutes': task.intervalMinutes,
    });
  }

  Future<String> _execScheduleBackgroundCheck(Map<String, dynamic> args) async {
    final repo = automationsRepository;
    if (repo == null) return 'Error: Automations repository unavailable.';

    final title = args['title']?.toString().trim() ?? 'Background Loop';
    final rawKind = args['kind']?.toString() ?? 'ssh_check';
    final kind = rawKind == 'agent_prompt'
        ? AutomationKind.agentPrompt
        : AutomationKind.sshCheck;
    final interval =
        (int.tryParse(args['interval_minutes']?.toString() ?? '60') ?? 60)
            .clamp(15, 10080);
    final commandOrPrompt = args['command_or_prompt']?.toString().trim() ?? '';
    if (commandOrPrompt.isEmpty) {
      return 'Error: command_or_prompt is required.';
    }

    String? nodeId;
    if (kind == AutomationKind.sshCheck) {
      final node = await _findNode(args['node']?.toString() ?? '');
      if (node == null) return 'Error: SSH node not found.';
      nodeId = node.id;
    }

    final notifyCond = args['notify_condition']?.toString() == 'on_failure'
        ? NotifyCondition.onFailure
        : NotifyCondition.always;

    final task = await repo.createTask(
      title: title,
      kind: kind,
      intervalMinutes: interval,
      nextRunAt: DateTime.now().add(Duration(minutes: interval)),
      targetNodeId: nodeId,
      commandOrPrompt: commandOrPrompt,
      notifyCondition: notifyCond,
    );

    return jsonEncode({
      'id': task.id,
      'title': task.title,
      'kind': task.kind.name,
      'interval_minutes': task.intervalMinutes,
      'notify_condition': task.notifyCondition.name,
    });
  }

  Future<String> _execListAutomations() async {
    final repo = automationsRepository;
    if (repo == null) return '[]';
    final tasks = await repo.listTasks();
    return jsonEncode(
      tasks
          .map(
            (t) => {
              'id': t.id,
              'title': t.title,
              'kind': t.kind.name,
              'enabled': t.enabled,
              'interval_minutes': t.intervalMinutes,
              'next_run_at': t.nextRunAt.toIso8601String(),
              'last_status': t.lastStatus,
            },
          )
          .toList(),
    );
  }

  Future<String> _execDeleteAutomation(Map<String, dynamic> args) async {
    final repo = automationsRepository;
    if (repo == null) return 'Error: Automations repository unavailable.';
    final ref = args['id_or_title']?.toString().trim().toLowerCase() ?? '';
    final tasks = await repo.listTasks();
    final match = tasks
        .where((t) => t.id == ref || t.title.toLowerCase() == ref)
        .firstOrNull;
    if (match == null) return 'Error: Automation "$ref" not found.';
    await _notificationService.cancel(match.notificationId);
    await repo.deleteTask(match.id);
    return 'Deleted automation "${match.title}".';
  }

  Future<String> _execCreateProject(Map<String, dynamic> args) async {
    final repo = cockpitRepository;
    if (repo == null) return 'Error: Cockpit repository unavailable.';
    final name = args['name']?.toString().trim() ?? '';
    if (name.isEmpty) return 'Error: name is required.';
    final proj = await repo.createProject(
      name: name,
      description: args['description']?.toString(),
    );
    return jsonEncode({'id': proj.id, 'name': proj.name});
  }

  Future<String> _execListProjects() async {
    final repo = cockpitRepository;
    if (repo == null) return '[]';
    final projects = await repo.listProjects();
    return jsonEncode(
      projects
          .map(
            (p) => {'id': p.id, 'name': p.name, 'description': p.description},
          )
          .toList(),
    );
  }

  Future<String> _execCreatePanel(Map<String, dynamic> args) async {
    final repo = cockpitRepository;
    if (repo == null) return 'Error: Cockpit repository unavailable.';
    final title = args['title']?.toString().trim() ?? 'Panel';
    final kind = DashboardPanelKind.fromName(args['kind']?.toString() ?? 'kpi');
    final rawPayload = args['payload'];
    final payloadJson = rawPayload is String
        ? rawPayload
        : jsonEncode(rawPayload ?? <String, dynamic>{});

    String? projectId = args['project_id']?.toString();
    if (projectId == null && args['project_name'] != null) {
      final name = args['project_name'].toString().trim().toLowerCase();
      final projects = await repo.listProjects();
      projectId = projects
          .where((p) => p.name.toLowerCase() == name)
          .firstOrNull
          ?.id;
    }

    final sourceUrl = args['source_url']?.toString().trim();
    final dataSourceJson = (sourceUrl == null || sourceUrl.isEmpty)
        ? null
        : PanelDataSource.encode(
            url: sourceUrl,
            path: args['source_path']?.toString(),
            refreshSeconds: int.tryParse('${args['refresh_seconds']}') ?? 60,
          );

    final panel = await repo.savePanel(
      id: args['id']?.toString(),
      projectId: projectId,
      title: title,
      subtitle: args['subtitle']?.toString(),
      kind: kind,
      payloadJson: payloadJson,
      dataSourceJson: dataSourceJson,
    );
    // A panel created with a source opens on live data, not on an empty shell.
    final pulled = dataSourceJson == null
        ? null
        : await _pullPanelPayload(
            (await repo.listPanels())
                    .where((p) => p.id == panel.id)
                    .firstOrNull ??
                panel,
          );
    return jsonEncode({
      'id': panel.id,
      'title': panel.title,
      'kind': panel.kind.name,
      'source': ?dataSourceJson,
      'payload': ?pulled,
    });
  }

  Future<String> _execListPanels() async {
    final repo = cockpitRepository;
    if (repo == null) return '[]';
    final panels = await repo.listPanels();
    return jsonEncode(
      panels
          .map(
            (p) => {
              'id': p.id,
              'project_id': p.projectId,
              'title': p.title,
              'subtitle': p.subtitle,
              'kind': p.kind.name,
              'data_source': p.dataSourceJson,
            },
          )
          .toList(),
    );
  }

  Future<String> _execDeletePanel(Map<String, dynamic> args) async {
    final repo = cockpitRepository;
    if (repo == null) return 'Error: Cockpit repository unavailable.';
    final ref = args['id_or_title']?.toString().trim().toLowerCase() ?? '';
    final panels = await repo.listPanels();
    final match = panels
        .where((p) => p.id == ref || p.title.toLowerCase() == ref)
        .firstOrNull;
    if (match == null) return 'Error: Panel "$ref" not found.';
    await repo.deletePanel(match.id);
    return 'Deleted panel "${match.title}".';
  }

  Future<String> _execSearchDocs(Map<String, dynamic> args) async {
    return AppDocs.search(args['query']?.toString() ?? '');
  }

  Future<DashboardPanel?> _findPanel(Map<String, dynamic> args) async {
    final repo = cockpitRepository;
    if (repo == null) return null;
    final ref = args['id_or_title']?.toString().trim().toLowerCase() ?? '';
    if (ref.isEmpty) return null;
    final panels = await repo.listPanels();
    return panels
        .where((p) => p.id == ref || p.title.toLowerCase() == ref)
        .firstOrNull;
  }

  /// Fetches a bound source and stores the payload. Returns null on failure so
  /// the caller decides how to report it.
  Future<String?> _pullPanelPayload(DashboardPanel panel) async {
    final repo = cockpitRepository;
    final source = PanelDataSource.parse(panel.dataSourceJson);
    if (repo == null || source == null) return null;
    try {
      final payload = await _panelSources.fetchPayload(source);
      await repo.updatePanelPayload(panel.id, payload);
      return payload;
    } on PanelSourceException catch (error) {
      return 'Error: ${error.message}';
    } catch (error) {
      return 'Error: source injoignable ($error)';
    }
  }

  Future<String> _execSetPanelSource(Map<String, dynamic> args) async {
    final repo = cockpitRepository;
    if (repo == null) return 'Error: Cockpit repository unavailable.';
    final panel = await _findPanel(args);
    if (panel == null) {
      return 'Error: Panel "${args['id_or_title']}" introuvable.';
    }
    final url = args['source_url']?.toString().trim();
    if (url == null || url.isEmpty) {
      await repo.updatePanelSource(panel.id, null);
      return jsonEncode({'id': panel.id, 'source': null});
    }
    final seconds = int.tryParse('${args['refresh_seconds']}') ?? 60;
    final json = PanelDataSource.encode(
      url: url,
      path: args['source_path']?.toString(),
      refreshSeconds: seconds,
    );
    await repo.updatePanelSource(panel.id, json);
    // Fetch once so the agent can report the real values immediately.
    final updated = (await repo.listPanels())
        .where((p) => p.id == panel.id)
        .firstOrNull;
    final pulled = updated == null ? null : await _pullPanelPayload(updated);
    return jsonEncode({'id': panel.id, 'source': json, 'payload': pulled});
  }

  Future<String> _execRefreshPanel(Map<String, dynamic> args) async {
    final panel = await _findPanel(args);
    if (panel == null) {
      return 'Error: Panel "${args['id_or_title']}" introuvable.';
    }
    if (PanelDataSource.parse(panel.dataSourceJson) == null) {
      return 'Error: ce panneau n\'a pas de source (utilise '
          'noklyr_set_panel_source).';
    }
    final pulled = await _pullPanelPayload(panel);
    return jsonEncode({'id': panel.id, 'payload': pulled});
  }

  /// Edits only the fields supplied; every other property keeps its value.
  Future<String> _execUpdatePanel(Map<String, dynamic> args) async {
    final repo = cockpitRepository;
    if (repo == null) return 'Error: Cockpit repository unavailable.';
    final panel = await _findPanel(args);
    if (panel == null) {
      return 'Error: Panel "${args['id_or_title']}" not found.';
    }

    final rawTitle = args['title']?.toString().trim();
    final title = rawTitle == null || rawTitle.isEmpty ? panel.title : rawTitle;
    final subtitle = args.containsKey('subtitle')
        ? args['subtitle']?.toString().trim()
        : panel.subtitle;

    var kind = panel.kind;
    final rawKind = args['kind']?.toString().trim() ?? '';
    if (rawKind.isNotEmpty) kind = DashboardPanelKind.fromName(rawKind);

    final rawPayload = args['payload'];
    final payloadJson = rawPayload == null
        ? panel.payloadJson
        : rawPayload is String
        ? rawPayload
        : jsonEncode(rawPayload);

    final currentSource = PanelDataSource.parse(panel.dataSourceJson);
    String? dataSourceJson;
    if (args['clear_source'] == true) {
      dataSourceJson = null;
    } else {
      final url = args['source_url']?.toString().trim();
      if (url == null) {
        dataSourceJson = panel.dataSourceJson;
      } else if (url.isEmpty) {
        dataSourceJson = null;
      } else {
        // A new endpoint keeps only what was passed; reusing the same URL
        // keeps its path and polling interval unless they are overridden.
        final sameUrl = currentSource?.url == url;
        dataSourceJson = PanelDataSource.encode(
          url: url,
          path:
              args['source_path']?.toString() ??
              (sameUrl ? currentSource?.path : null),
          refreshSeconds:
              int.tryParse('${args['refresh_seconds']}') ??
              (sameUrl ? currentSource?.refreshSeconds : null) ??
              60,
        );
      }
    }

    await repo.savePanel(
      id: panel.id,
      projectId: panel.projectId,
      title: title,
      subtitle: subtitle,
      kind: kind,
      payloadJson: payloadJson,
      dataSourceJson: dataSourceJson,
    );
    return jsonEncode({
      'id': panel.id,
      'title': title,
      'kind': kind.name,
      'source': dataSourceJson,
      'payload': payloadJson,
    });
  }

  Future<ApiConnector?> _findGithubConnector(Map<String, dynamic> args) async {
    final repo = apiConnectorsRepository;
    if (repo == null) return null;
    return repo.findByRefOrPreset(
      args['connector']?.toString() ?? '',
      fallbackPreset: ApiConnectorPreset.github,
    );
  }

  Future<String> _execGithubListRepos(Map<String, dynamic> args) async {
    final gh = await _findGithubConnector(args);
    if (gh == null) return 'Error: No GitHub connector configured in Vault.';
    return _businessApi.githubListRepos(gh);
  }

  Future<String> _execGithubReadFile(Map<String, dynamic> args) async {
    final gh = await _findGithubConnector(args);
    if (gh == null) return 'Error: No GitHub connector configured in Vault.';
    final file = await _businessApi.githubReadFile(
      gh,
      repo: args['repo']?.toString() ?? '',
      path: args['path']?.toString() ?? '',
      ref: args['branch']?.toString(),
    );
    return file.content;
  }

  Future<String> _execGithubCommitFile(Map<String, dynamic> args) async {
    final gh = await _findGithubConnector(args);
    if (gh == null) return 'Error: No GitHub connector configured in Vault.';
    return _businessApi.githubCommitFile(
      gh,
      repo: args['repo']?.toString() ?? '',
      path: args['path']?.toString() ?? '',
      content: args['content']?.toString() ?? '',
      message: args['message']?.toString() ?? 'Update via Noklyr',
      branch: args['branch']?.toString(),
    );
  }

  Future<String> _execGithubPatchFile(Map<String, dynamic> args) async {
    final gh = await _findGithubConnector(args);
    if (gh == null) return 'Error: No GitHub connector configured in Vault.';
    return _businessApi.githubPatchFile(
      gh,
      repo: args['repo']?.toString() ?? '',
      path: args['path']?.toString() ?? '',
      search: args['search']?.toString() ?? '',
      replace: args['replace']?.toString() ?? '',
      message: args['message']?.toString() ?? 'Patch via Noklyr',
      branch: args['branch']?.toString(),
    );
  }

  Future<String> _execGithubCiRuns(Map<String, dynamic> args) async {
    final gh = await _findGithubConnector(args);
    if (gh == null) return 'Error: No GitHub connector configured in Vault.';
    return _businessApi.githubListCiRuns(
      gh,
      repo: args['repo']?.toString() ?? '',
    );
  }

  Future<String> _execBusinessApiFetch(Map<String, dynamic> args) async {
    final repo = apiConnectorsRepository;
    if (repo == null) return 'Error: API connectors unavailable.';
    final connector = await repo.findByRefOrPreset(
      args['connector']?.toString() ?? '',
    );
    if (connector == null) {
      return 'Error: Connector "${args['connector']}" not found in Vault.';
    }
    return _businessApi.fetch(
      connector: connector,
      path: args['path']?.toString() ?? '/',
      method: args['method']?.toString() ?? 'GET',
      body: args['body']?.toString(),
    );
  }

  // ---------------------------------------------------------------------------
  // Agent-Native App Configuration Tools (Add Nodes, Snippets, S3, MCP, APIs)
  // ---------------------------------------------------------------------------

  List<String> _parseTags(dynamic raw) => raw is List
      ? raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
      : (raw?.toString() ?? '')
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();

  // ---------------------------------------------------------------------------
  // Lot 4.1 SSH parity helpers (proxy, forwards, env, groups, jump chain)
  // ---------------------------------------------------------------------------

  /// Integer argument with an explicit range; throws a [FormatException] whose
  /// message is surfaced verbatim as `Error: …` (never a silent success).
  int _intArg(
    Object? raw,
    String field, {
    required int fallback,
    int min = 0,
    int? max,
  }) {
    if (raw == null || raw.toString().trim().isEmpty) return fallback;
    final value = raw is int ? raw : int.tryParse(raw.toString().trim());
    if (value == null) {
      throw FormatException('$field must be an integer (got "$raw").');
    }
    if (value < min || (max != null && value > max)) {
      throw FormatException(
        max == null
            ? '$field must be ≥ $min (got $value).'
            : '$field must be between $min and $max (got $value).',
      );
    }
    return value;
  }

  /// Optional TCP port: null when absent, 1..65535 when present.
  int? _portArg(Object? raw, String field) =>
      (raw == null || raw.toString().trim().isEmpty)
      ? null
      : _intArg(raw, field, fallback: 1, min: 1, max: 65535);

  bool _boolArg(Object? raw, String field, {required bool fallback}) {
    if (raw == null) return fallback;
    if (raw is bool) return raw;
    final text = raw.toString().trim().toLowerCase();
    if (text == 'true' || text == '1' || text == 'yes') return true;
    if (text == 'false' || text == '0' || text == 'no') return false;
    throw FormatException('$field must be a boolean (got "$raw").');
  }

  /// Proxy object → [SshProxyConfig]; `kind: none` yields null (no proxy).
  SshProxyConfig? _parseProxyArg(Object? raw) {
    if (raw == null) return null;
    if (raw is! Map) {
      throw const FormatException(
        '"proxy" must be an object {kind, host, port, username, password}.',
      );
    }
    final kindRaw = (raw['kind'] ?? 'none').toString().trim().toLowerCase();
    final kind = switch (kindRaw) {
      'none' || '' => SshProxyKind.none,
      'http' || 'https' => SshProxyKind.http,
      'socks5' || 'socks' || 'socks_5' => SshProxyKind.socks5,
      _ => throw FormatException(
        'unknown proxy kind "$kindRaw" (expected none, http or socks5).',
      ),
    };
    if (kind == SshProxyKind.none) return null;
    final host = (raw['host'] ?? '').toString().trim();
    if (host.isEmpty) {
      throw FormatException(
        'proxy kind ${kind.name} requires a non-empty "host".',
      );
    }
    final username = (raw['username'] ?? '').toString().trim();
    return SshProxyConfig(
      kind: kind,
      host: host,
      port: _portArg(raw['port'], 'proxy.port'),
      username: username.isEmpty ? null : username,
      password: raw['password']?.toString(),
    );
  }

  /// Forwards list → [SshPortForward]s. `dynamic` ignores any target.
  List<SshPortForward> _parseForwardsArg(Object? raw) {
    if (raw == null) return const [];
    if (raw is! List) {
      throw const FormatException('"forwards" must be a list of objects.');
    }
    final out = <SshPortForward>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) {
        throw FormatException('forwards[$i] must be an object.');
      }
      final typeRaw = (item['type'] ?? 'local').toString().trim().toLowerCase();
      final type = switch (typeRaw) {
        'local' || 'l' => SshForwardType.local,
        'remote' || 'r' => SshForwardType.remote,
        'dynamic' || 'd' || 'socks' || 'socks5' => SshForwardType.dynamic,
        _ => throw FormatException(
          'forwards[$i].type must be local, remote or dynamic '
          '(got "$typeRaw").',
        ),
      };
      final bindHost = (item['bind_host'] ?? '127.0.0.1').toString().trim();
      if (bindHost.isEmpty) {
        throw FormatException('forwards[$i].bind_host must not be empty.');
      }
      final bindPort = _portArg(item['bind_port'], 'forwards[$i].bind_port');
      if (bindPort == null) {
        throw FormatException('forwards[$i].bind_port is required (1..65535).');
      }
      final enabled = _boolArg(
        item['enabled'],
        'forwards[$i].enabled',
        fallback: true,
      );
      if (type == SshForwardType.dynamic) {
        out.add(
          SshPortForward(
            type: type,
            bindHost: bindHost,
            bindPort: bindPort,
            enabled: enabled,
          ),
        );
        continue;
      }
      final targetHost = (item['target_host'] ?? 'localhost').toString().trim();
      if (targetHost.isEmpty) {
        throw FormatException(
          'forwards[$i].target_host must not be empty for ${type.name} '
          'forwards.',
        );
      }
      final targetPort = _portArg(
        item['target_port'],
        'forwards[$i].target_port',
      );
      out.add(
        SshPortForward(
          type: type,
          bindHost: bindHost,
          bindPort: bindPort,
          targetHost: targetHost,
          targetPort: targetPort ?? bindPort,
          enabled: enabled,
        ),
      );
    }
    return out;
  }

  Map<String, String> _parseEnvArg(Object? raw) {
    if (raw == null) return const {};
    if (raw is! Map) {
      throw const FormatException(
        '"env" must be an object of key → string value.',
      );
    }
    final out = <String, String>{};
    raw.forEach((key, value) {
      final name = key.toString().trim();
      if (name.isEmpty) {
        throw const FormatException('"env" keys must not be empty.');
      }
      if (value == null) {
        throw FormatException('env["$name"] must be a string.');
      }
      out[name] = value.toString();
    });
    return out;
  }

  List<String> _parseRefListArg(Object? raw, String field) {
    if (raw == null) return const [];
    if (raw is! List) {
      throw FormatException('"$field" must be a list of node ids or labels.');
    }
    return raw
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  /// Parse + validate every Lot 4.1 field of an add/update node call.
  _SshNodeExtras _parseNodeExtras(Map<String, dynamic> args) {
    final rawAuth = (_argString(args, 'auth_kind') ?? _argString(args, 'auth'))
        ?.toLowerCase()
        .replaceAll('-', '_');
    String? auth;
    if (rawAuth != null && rawAuth.isNotEmpty) {
      auth = switch (rawAuth) {
        'key' || 'ssh_key' || 'publickey' => 'key',
        'password' || 'pass' => 'password',
        'keyboard_interactive' || 'keyboardinteractive' => 'keyboard_interactive',
        'ed25519' || 'ed25519key' || 'ed25519_key' => 'ed25519_key',
        'rsa' || 'rsakey' || 'rsa_key' => 'rsa_key',
        _ => throw FormatException(
          'unknown auth kind "$rawAuth" (expected key, password, '
          'keyboard_interactive, ed25519 or rsa).',
        ),
      };
    }
    final termType = _argString(args, 'term_type');
    return _SshNodeExtras(
      auth: auth,
      groupRef: _argString(args, 'group'),
      proxy: _parseProxyArg(args['proxy']),
      forwards: _parseForwardsArg(args['forwards']),
      env: _parseEnvArg(args['env']),
      jumpChainRefs: _parseRefListArg(args['jump_chain'], 'jump_chain'),
      startCommand: args.containsKey('start_command')
          ? _argString(args, 'start_command')
          : null,
      hasStartCommand: args.containsKey('start_command'),
      termType: (termType == null || termType.isEmpty) ? null : termType,
      keepAliveSeconds: args.containsKey('keep_alive_seconds')
          ? _intArg(
              args['keep_alive_seconds'],
              'keep_alive_seconds',
              fallback: 30,
              min: 0,
            )
          : null,
      connectTimeoutSeconds: args.containsKey('connect_timeout_seconds')
          ? _intArg(
              args['connect_timeout_seconds'],
              'connect_timeout_seconds',
              fallback: 15,
              min: 1,
              max: 3600,
            )
          : null,
      agentForwarding: args.containsKey('agent_forwarding')
          ? _boolArg(args['agent_forwarding'], 'agent_forwarding', fallback: false)
          : null,
      extraPassword: args.containsKey('extra_password')
          ? _argString(args, 'extra_password')
          : null,
      hasExtraPassword: args.containsKey('extra_password'),
    );
  }

  /// Resolve an SSH key by id, exact label, or unique partial label. An empty
  /// reference keeps the historic behaviour (first key in the vault).
  Future<SshKeyRecord?> _resolveKeyRef(String? ref) async {
    final keys = await nodesRepository.listKeys();
    if (keys.isEmpty) return null;
    final needle = (ref ?? '').trim();
    if (needle.isEmpty) return keys.first;
    for (final k in keys) {
      if (k.id == needle) return k;
    }
    final lower = needle.toLowerCase();
    final exact = keys.where((k) => k.label.toLowerCase() == lower).toList();
    if (exact.length == 1) return exact.first;
    final partial = keys
        .where((k) => k.label.toLowerCase().contains(lower))
        .toList();
    return partial.length == 1 ? partial.first : null;
  }

  /// Resolve a node by id or unique label (jump hosts).
  Future<String?> _resolveNodeRef(String? ref) async {
    final needle = (ref ?? '').trim();
    if (needle.isEmpty) return null;
    final nodes = await nodesRepository.listNodes();
    for (final n in nodes) {
      if (n.id == needle) return n.id;
    }
    final lower = needle.toLowerCase();
    final exact = nodes.where((n) => n.label.toLowerCase() == lower).toList();
    if (exact.length == 1) return exact.first.id;
    final partial = nodes
        .where((n) => n.label.toLowerCase().contains(lower))
        .toList();
    return partial.length == 1 ? partial.first.id : null;
  }

  /// Resolve an SSH group/folder by id, exact name or unique partial name.
  Future<SshGroup?> _resolveGroupRef(String? ref) async {
    final needle = (ref ?? '').trim();
    if (needle.isEmpty) return null;
    final groups = await nodesRepository.listGroups();
    for (final g in groups) {
      if (g.id == needle) return g;
    }
    final lower = needle.toLowerCase();
    final exact = groups.where((g) => g.name.toLowerCase() == lower).toList();
    if (exact.length == 1) return exact.first;
    final partial = groups
        .where((g) => g.name.toLowerCase().contains(lower))
        .toList();
    return partial.length == 1 ? partial.first : null;
  }

  SshAccessMode _parseAccessMode(String? raw) =>
      switch ((raw ?? '').trim().toLowerCase()) {
        'bastion' || 'jump' || 'jump_host' => SshAccessMode.bastion,
        'tunnel' ||
        'reverse_tunnel' ||
        'reversetunnel' => SshAccessMode.reverseTunnel,
        _ => SshAccessMode.direct,
      };

  ToolPolicy? _parseToolPolicy(String? raw) =>
      switch ((raw ?? '').trim().toLowerCase()) {
        'auto' => ToolPolicy.auto,
        'confirm' => ToolPolicy.confirm,
        'deny' => ToolPolicy.deny,
        _ => null,
      };

  SshAuthKind _authKindForKey(SshKeyRecord key) =>
      key.algorithm.toLowerCase().contains('rsa')
      ? SshAuthKind.rsaKey
      : SshAuthKind.ed25519Key;

  String? _argString(Map<String, dynamic> args, String key) {
    final raw = args[key];
    if (raw == null) return null;
    return raw.toString().trim();
  }

  /// Create an SSH node with the same reach as the manual form: key selection,
  /// password, jump host/chain, access mode, tunnel port, group, proxy,
  /// forwards, env, terminal settings and MCP sharing.
  Future<String> _execAddNode(Map<String, dynamic> args) async {
    String label = _argString(args, 'label') ?? '';
    String host = _argString(args, 'host') ?? '';
    String username = _argString(args, 'username') ?? '';
    int port = int.tryParse(args['port']?.toString() ?? '') ?? 22;

    final rawCmd = args['ssh_command']?.toString() ?? '';
    if (rawCmd.isNotEmpty) {
      final parsed = parseSshQuickImport(rawCmd);
      if (host.isEmpty && parsed.host != null) host = parsed.host!;
      if (username.isEmpty && parsed.username != null) {
        username = parsed.username!;
      }
      if (parsed.port != null && args['port'] == null) port = parsed.port!;
      if (label.isEmpty && parsed.label != null) label = parsed.label!;
    }

    if (host.isEmpty) return 'Error: host or ssh_command is required.';
    if (username.isEmpty) username = 'root';
    if (label.isEmpty) label = host;

    final _SshNodeExtras extras;
    try {
      extras = _parseNodeExtras(args);
    } on FormatException catch (e) {
      return 'Error: ${e.message} Nothing was created.';
    }

    final tags = _parseTags(args['tags']);
    final authRaw = extras.auth;
    final passwordArg = _argString(args, 'password') ?? '';
    final keyRef = _argString(args, 'key');
    final key = await _resolveKeyRef(keyRef);

    SshAuthKind authKind;
    String? sshKeyId;
    String? password;
    if (authRaw == 'password' ||
        (authRaw == null && passwordArg.isNotEmpty && key == null)) {
      if (passwordArg.isEmpty) {
        return 'Error: auth=password requires a non-empty "password". '
            'Nothing was created.';
      }
      authKind = SshAuthKind.password;
      password = passwordArg;
    } else if (authRaw == 'keyboard_interactive') {
      authKind = SshAuthKind.keyboardInteractive;
      sshKeyId = null;
      password = passwordArg.isEmpty ? null : passwordArg;
    } else if (authRaw == 'ed25519_key' || authRaw == 'rsa_key') {
      if (key == null) {
        return keyRef == null || keyRef.isEmpty
            ? 'Error: no SSH key in the vault. Import one with '
                  'noklyr_save_key, or pass "auth":"password" + "password". '
                  'Nothing was created.'
            : 'Error: unknown SSH key "$keyRef". Nothing was created.';
      }
      authKind = authRaw == 'rsa_key'
          ? SshAuthKind.rsaKey
          : SshAuthKind.ed25519Key;
      sshKeyId = key.id;
    } else {
      if (key == null) {
        return keyRef == null || keyRef.isEmpty
            ? 'Error: no SSH key in the vault. Import one with '
                  'noklyr_save_key, or pass "auth":"password" + "password". '
                  'Nothing was created.'
            : 'Error: unknown SSH key "$keyRef". Nothing was created.';
      }
      authKind = _authKindForKey(key);
      sshKeyId = key.id;
    }

    // Group/folder (id, exact name or unique partial name).
    String? groupId;
    final groupRef = extras.groupRef;
    if (groupRef != null && groupRef.isNotEmpty) {
      final group = await _resolveGroupRef(groupRef);
      if (group == null) {
        return 'Error: unknown SSH group "$groupRef". Nothing was created.';
      }
      groupId = group.id;
    }

    // Ordered multi-hop bastion chain.
    final jumpChain = <String>[];
    for (final ref in extras.jumpChainRefs) {
      final hopId = await _resolveNodeRef(ref);
      if (hopId == null) {
        return 'Error: unknown jump chain node "$ref". Nothing was created.';
      }
      if (jumpChain.contains(hopId)) {
        return 'Error: jump_chain lists "$ref" twice. Nothing was created.';
      }
      jumpChain.add(hopId);
    }

    final accessMode = _parseAccessMode(_argString(args, 'access_mode'));
    final jumpRef = _argString(args, 'jump_host');
    final jumpHostNodeId = await _resolveNodeRef(jumpRef);
    if (jumpRef != null && jumpRef.isNotEmpty && jumpHostNodeId == null) {
      return 'Error: unknown jump host "$jumpRef". Nothing was created.';
    }
    if (accessMode == SshAccessMode.bastion && jumpHostNodeId == null) {
      return 'Error: access_mode=bastion requires "jump_host". '
          'Nothing was created.';
    }
    final tunnelRemotePort = int.tryParse(
      _argString(args, 'tunnel_remote_port') ?? '',
    );
    if (accessMode == SshAccessMode.reverseTunnel &&
        (tunnelRemotePort == null || tunnelRemotePort <= 0)) {
      return 'Error: access_mode=tunnel requires "tunnel_remote_port". '
          'Nothing was created.';
    }

    final shareRaw = args['share_with_mcp'];
    final readonlyPolicy = _parseToolPolicy(
      _argString(args, 'mcp_readonly_policy'),
    );
    final execPolicy = _parseToolPolicy(_argString(args, 'mcp_exec_policy'));

    final startCommand = extras.startCommand;
    final extraPassword = extras.extraPassword;

    var created = await nodesRepository.createNode(
      label: label,
      host: host,
      port: port,
      username: username,
      authKind: authKind,
      sshKeyId: sshKeyId,
      password: password,
      tags: tags,
      accessMode: accessMode,
      jumpHostNodeId: jumpHostNodeId,
      tunnelRemotePort: tunnelRemotePort,
      groupId: groupId,
      jumpChainNodeIds: jumpChain,
      proxy: extras.proxy,
      forwards: extras.forwards,
      env: extras.env,
      startCommand: (startCommand == null || startCommand.isEmpty)
          ? null
          : startCommand,
      termType: extras.termType ?? 'xterm-256color',
      keepAliveSeconds: extras.keepAliveSeconds ?? 30,
      connectTimeoutSeconds: extras.connectTimeoutSeconds ?? 15,
      agentForwarding: extras.agentForwarding ?? false,
      extraPassword: (extraPassword == null || extraPassword.isEmpty)
          ? null
          : extraPassword,
    );

    if (shareRaw != null || readonlyPolicy != null || execPolicy != null) {
      created = created.copyWith(
        shareWithMcp: shareRaw == null
            ? created.shareWithMcp
            : shareRaw.toString().toLowerCase() == 'true',
        mcpReadonlyPolicy: readonlyPolicy,
        mcpExecPolicy: execPolicy,
      );
      await nodesRepository.updateNode(created);
    }

    return jsonEncode({
      'id': created.id,
      'label': created.label,
      'endpoint': created.endpointDisplay,
      'auth': created.authKind.name,
      'key': created.sshKeyId,
      'access_mode': created.accessMode.name,
      'jump_host': created.jumpHostNodeId,
      'tunnel_remote_port': created.tunnelRemotePort,
      'tags': created.tags,
      'share_with_mcp': created.shareWithMcp,
      'group_id': created.groupId,
      'jump_chain': created.jumpChainNodeIds,
      'proxy': created.hasProxy
          ? {
              'kind': created.proxy!.kind.name,
              'host': created.proxy!.host,
              'port': created.proxy!.port,
              'username': created.proxy!.username,
            }
          : null,
      'forwards': created.forwards.map((f) => f.toJson()).toList(),
      'env': created.env,
      'start_command': created.startCommand,
      'term_type': created.termType,
      'keep_alive_seconds': created.keepAliveSeconds,
      'connect_timeout_seconds': created.connectTimeoutSeconds,
      'agent_forwarding': created.agentForwarding,
      'has_extra_password': (created.extraPassword ?? '').isNotEmpty,
    });
  }

  /// Edit an existing node — same fields as the manual edit screen.
  Future<String> _execUpdateNode(Map<String, dynamic> args) async {
    final ref =
        _argString(args, 'node') ??
        _argString(args, 'id') ??
        _argString(args, 'label') ??
        '';
    final nodeId = await _resolveNodeRef(ref);
    if (nodeId == null) {
      return 'Error: unknown node "$ref" (see noklyr_list_nodes). '
          'Nothing changed.';
    }
    final existing = await nodesRepository.getNode(nodeId);
    if (existing == null) return 'Error: node $nodeId not found.';

    final label = _argString(args, 'label');
    final host = _argString(args, 'host');
    final username = _argString(args, 'username');
    final port = args.containsKey('port')
        ? int.tryParse(_argString(args, 'port') ?? '') ?? existing.port
        : existing.port;
    final tags = args.containsKey('tags')
        ? _parseTags(args['tags'])
        : existing.tags;

    final _SshNodeExtras extras;
    try {
      extras = _parseNodeExtras(args);
    } on FormatException catch (e) {
      return 'Error: ${e.message} Nothing changed.';
    }

    var authKind = existing.authKind;
    String? sshKeyId = existing.sshKeyId;
    String? password = existing.password;

    final authRaw = extras.auth;
    final passwordArg = _argString(args, 'password');
    final keyRef = _argString(args, 'key');

    if (authRaw == 'password') {
      final next = (passwordArg ?? '').isNotEmpty ? passwordArg : password;
      if ((next ?? '').isEmpty) {
        return 'Error: auth=password requires a non-empty "password". '
            'Nothing changed.';
      }
      authKind = SshAuthKind.password;
      sshKeyId = null;
      password = next;
    } else if (authRaw == 'keyboard_interactive') {
      authKind = SshAuthKind.keyboardInteractive;
      sshKeyId = null;
      password = (passwordArg ?? '').isNotEmpty ? passwordArg : null;
    } else if (authRaw == 'ed25519_key' || authRaw == 'rsa_key') {
      final key = await _resolveKeyRef(keyRef);
      if (key == null) {
        return keyRef == null || keyRef.isEmpty
            ? 'Error: no SSH key in the vault. Nothing changed.'
            : 'Error: unknown SSH key "$keyRef". Nothing changed.';
      }
      authKind = authRaw == 'rsa_key'
          ? SshAuthKind.rsaKey
          : SshAuthKind.ed25519Key;
      sshKeyId = key.id;
      password = null;
    } else if (authRaw == 'key' && (keyRef == null || keyRef.isEmpty)) {
      final key = await _resolveKeyRef(null);
      if (key == null) {
        return 'Error: no SSH key in the vault. Nothing changed.';
      }
      authKind = _authKindForKey(key);
      sshKeyId = key.id;
      password = null;
    } else if (keyRef != null && keyRef.isNotEmpty) {
      final key = await _resolveKeyRef(keyRef);
      if (key == null) {
        return 'Error: unknown SSH key "$keyRef". Nothing changed.';
      }
      authKind = _authKindForKey(key);
      sshKeyId = key.id;
      password = null;
    } else if (passwordArg != null && passwordArg.isNotEmpty) {
      authKind = SshAuthKind.password;
      sshKeyId = null;
      password = passwordArg;
    }

    // Group/folder; an explicitly empty "group" detaches the node.
    String? groupId = existing.groupId;
    if (args.containsKey('group')) {
      final groupRef = extras.groupRef;
      if (groupRef == null || groupRef.isEmpty) {
        groupId = null;
      } else {
        final group = await _resolveGroupRef(groupRef);
        if (group == null) {
          return 'Error: unknown SSH group "$groupRef". Nothing changed.';
        }
        groupId = group.id;
      }
    }

    // Ordered multi-hop bastion chain; an empty list clears it.
    var jumpChain = existing.jumpChainNodeIds;
    if (args.containsKey('jump_chain')) {
      final resolved = <String>[];
      for (final ref in extras.jumpChainRefs) {
        final hopId = await _resolveNodeRef(ref);
        if (hopId == null) {
          return 'Error: unknown jump chain node "$ref". Nothing changed.';
        }
        if (resolved.contains(hopId)) {
          return 'Error: jump_chain lists "$ref" twice. Nothing changed.';
        }
        resolved.add(hopId);
      }
      jumpChain = resolved;
    }

    final accessMode = args.containsKey('access_mode')
        ? _parseAccessMode(_argString(args, 'access_mode'))
        : existing.accessMode;

    String? jumpHostNodeId = existing.jumpHostNodeId;
    if (args.containsKey('jump_host')) {
      final jumpRef = _argString(args, 'jump_host');
      if (jumpRef == null || jumpRef.isEmpty) {
        jumpHostNodeId = null;
      } else {
        jumpHostNodeId = await _resolveNodeRef(jumpRef);
        if (jumpHostNodeId == null) {
          return 'Error: unknown jump host "$jumpRef". Nothing changed.';
        }
      }
    }

    int? tunnelRemotePort = existing.tunnelRemotePort;
    if (args.containsKey('tunnel_remote_port')) {
      tunnelRemotePort = int.tryParse(
        _argString(args, 'tunnel_remote_port') ?? '',
      );
    }

    final shareRaw = args['share_with_mcp'];
    final readonlyPolicy = _parseToolPolicy(
      _argString(args, 'mcp_readonly_policy'),
    );
    final execPolicy = _parseToolPolicy(_argString(args, 'mcp_exec_policy'));

    final rawStart = extras.startCommand;
    final rawExtraPassword = extras.extraPassword;

    final updated = SshNode(
      id: existing.id,
      label: (label == null || label.isEmpty) ? existing.label : label,
      host: (host == null || host.isEmpty) ? existing.host : host,
      port: port,
      username: (username == null || username.isEmpty)
          ? existing.username
          : username,
      authKind: authKind,
      sshKeyId: sshKeyId,
      password: password,
      tags: tags,
      hostKeyFingerprint: existing.hostKeyFingerprint,
      shareWithMcp: shareRaw == null
          ? existing.shareWithMcp
          : shareRaw.toString().toLowerCase() == 'true',
      mcpReadonlyPolicy: readonlyPolicy ?? existing.mcpReadonlyPolicy,
      mcpExecPolicy: execPolicy ?? existing.mcpExecPolicy,
      accessMode: accessMode,
      jumpHostNodeId: jumpHostNodeId,
      tunnelRemotePort: tunnelRemotePort,
      groupId: groupId,
      jumpChainNodeIds: jumpChain,
      proxy: args.containsKey('proxy') ? extras.proxy : existing.proxy,
      forwards: args.containsKey('forwards')
          ? extras.forwards
          : existing.forwards,
      env: args.containsKey('env')
          ? {...existing.env, ...extras.env}
          : existing.env,
      startCommand: extras.hasStartCommand
          ? ((rawStart == null || rawStart.isEmpty) ? null : rawStart)
          : existing.startCommand,
      termType: extras.termType ?? existing.termType,
      keepAliveSeconds: extras.keepAliveSeconds ?? existing.keepAliveSeconds,
      connectTimeoutSeconds:
          extras.connectTimeoutSeconds ?? existing.connectTimeoutSeconds,
      agentForwarding: extras.agentForwarding ?? existing.agentForwarding,
      extraPassword: extras.hasExtraPassword
          ? ((rawExtraPassword == null || rawExtraPassword.isEmpty)
                ? null
                : rawExtraPassword)
          : existing.extraPassword,
      createdAt: existing.createdAt,
    );
    await nodesRepository.updateNode(updated);

    return jsonEncode({
      'id': updated.id,
      'label': updated.label,
      'endpoint': updated.endpointDisplay,
      'auth': updated.authKind.name,
      'key': updated.sshKeyId,
      'access_mode': updated.accessMode.name,
      'jump_host': updated.jumpHostNodeId,
      'tunnel_remote_port': updated.tunnelRemotePort,
      'tags': updated.tags,
      'share_with_mcp': updated.shareWithMcp,
      'group_id': updated.groupId,
      'jump_chain': updated.jumpChainNodeIds,
      'proxy': updated.hasProxy
          ? {
              'kind': updated.proxy!.kind.name,
              'host': updated.proxy!.host,
              'port': updated.proxy!.port,
              'username': updated.proxy!.username,
            }
          : null,
      'forwards': updated.forwards.map((f) => f.toJson()).toList(),
      'env': updated.env,
      'start_command': updated.startCommand,
      'term_type': updated.termType,
      'keep_alive_seconds': updated.keepAliveSeconds,
      'connect_timeout_seconds': updated.connectTimeoutSeconds,
      'agent_forwarding': updated.agentForwarding,
      'has_extra_password': (updated.extraPassword ?? '').isNotEmpty,
    });
  }

  Future<String> _execDeleteNode(Map<String, dynamic> args) async {
    final ref =
        _argString(args, 'node') ??
        _argString(args, 'id') ??
        _argString(args, 'label') ??
        '';
    final nodeId = await _resolveNodeRef(ref);
    if (nodeId == null) {
      return 'Error: unknown node "$ref". Nothing deleted.';
    }
    final existing = await nodesRepository.getNode(nodeId);
    await nodesRepository.deleteNode(nodeId);
    return jsonEncode({'deleted': nodeId, 'label': existing?.label});
  }

  Future<String> _execDeleteSnippet(Map<String, dynamic> args) async {
    final id = _argString(args, 'id') ?? '';
    if (id.isEmpty) return 'Error: id is required.';
    await nodesRepository.deleteSnippet(id);
    return jsonEncode({'deleted': id});
  }

  /// Import an SSH private key into the vault.
  Future<String> _execSaveKey(Map<String, dynamic> args) async {
    final label = _argString(args, 'label') ?? '';
    final pem = args['private_key_pem']?.toString() ?? '';
    if (label.isEmpty || pem.isEmpty) {
      return 'Error: label and private_key_pem are required.';
    }
    final algorithm = _argString(args, 'algorithm')?.toLowerCase() ?? '';
    final resolved = algorithm.isNotEmpty
        ? algorithm
        : (pem.contains('RSA ') ? 'rsa' : 'ed25519');
    final key = await nodesRepository.saveKey(
      label: label,
      algorithm: resolved,
      privateKeyPem: pem,
      publicKeyOpenSsh: _argString(args, 'public_key'),
      fingerprint: _argString(args, 'fingerprint'),
      passphrase: _argString(args, 'passphrase'),
    );
    return jsonEncode({
      'id': key.id,
      'label': key.label,
      'algorithm': key.algorithm,
    });
  }

  Future<String> _execDeleteKey(Map<String, dynamic> args) async {
    final ref = _argString(args, 'id') ?? _argString(args, 'label') ?? '';
    final key = await _resolveKeyRef(ref);
    if (key == null) {
      return 'Error: unknown SSH key "$ref". Nothing deleted.';
    }
    await nodesRepository.deleteKey(key.id);
    return jsonEncode({'deleted': key.id, 'label': key.label});
  }

  // ---------------------------------------------------------------------------
  // SSH groups/folders (delegates to NodesRepository; no duplicated logic)
  // ---------------------------------------------------------------------------

  String? _mapString(Map<dynamic, dynamic> raw, String key) {
    final value = raw[key];
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  /// Parse the `defaults` object of a group tool call (same keys as
  /// [SshGroupDefaults.toJson]). Node/key references are resolved eagerly.
  Future<SshGroupDefaults> _parseGroupDefaultsArg(Object? raw) async {
    if (raw == null) return SshGroupDefaults.empty;
    if (raw is! Map) {
      throw const FormatException('"defaults" must be an object.');
    }

    final rawAuth = _mapString(raw, 'auth_kind') ??
        _mapString(raw, 'authKind') ??
        _mapString(raw, 'auth');
    SshAuthKind? authKind;
    if (rawAuth != null) {
      authKind = switch (rawAuth.toLowerCase().replaceAll('-', '_')) {
        'ed25519' || 'ed25519key' || 'ed25519_key' || 'key' =>
          SshAuthKind.ed25519Key,
        'rsa' || 'rsakey' || 'rsa_key' => SshAuthKind.rsaKey,
        'password' => SshAuthKind.password,
        'keyboard_interactive' || 'keyboardinteractive' =>
          SshAuthKind.keyboardInteractive,
        _ => throw FormatException(
          'unknown defaults.auth_kind "$rawAuth" (expected key, password, '
          'keyboard_interactive, ed25519 or rsa).',
        ),
      };
    }

    String? sshKeyId;
    final keyRef = _mapString(raw, 'ssh_key_id');
    if (keyRef != null) {
      final key = await _resolveKeyRef(keyRef);
      if (key == null) {
        throw FormatException('unknown defaults.ssh_key_id "$keyRef".');
      }
      sshKeyId = key.id;
    }

    final jumpChain = <String>[];
    for (final ref in _parseRefListArg(
      raw['jump_chain_node_ids'] ?? raw['jump_chain'],
      'defaults.jump_chain_node_ids',
    )) {
      final id = await _resolveNodeRef(ref);
      if (id == null) {
        throw FormatException('unknown defaults jump chain node "$ref".');
      }
      if (!jumpChain.contains(id)) jumpChain.add(id);
    }

    final port = raw['port'] == null
        ? null
        : _intArg(raw['port'], 'defaults.port', fallback: 22, min: 1, max: 65535);

    return SshGroupDefaults(
      username: _mapString(raw, 'username'),
      authKind: authKind,
      sshKeyId: sshKeyId,
      port: port,
      termType: _mapString(raw, 'term_type'),
      keepAliveSeconds: raw['keep_alive_seconds'] == null
          ? null
          : _intArg(
              raw['keep_alive_seconds'],
              'defaults.keep_alive_seconds',
              fallback: 30,
              min: 0,
            ),
      connectTimeoutSeconds: raw['connect_timeout_seconds'] == null
          ? null
          : _intArg(
              raw['connect_timeout_seconds'],
              'defaults.connect_timeout_seconds',
              fallback: 15,
              min: 1,
              max: 3600,
            ),
      env: _parseEnvArg(raw['env']),
      startCommand: _mapString(raw, 'start_command'),
      jumpChainNodeIds: jumpChain,
      proxy: _parseProxyArg(raw['proxy']),
      forwards: _parseForwardsArg(raw['forwards']),
    );
  }

  Future<String> _execListSshGroups() async {
    final groups = await nodesRepository.listGroups();
    final nodes = await nodesRepository.listNodes();
    final counts = <String, int>{};
    for (final node in nodes) {
      final groupId = node.groupId;
      if (groupId != null && groupId.isNotEmpty) {
        counts[groupId] = (counts[groupId] ?? 0) + 1;
      }
    }
    return jsonEncode(
      groups
          .map(
            (g) => {
              'id': g.id,
              'name': g.name,
              'parent': g.parentId,
              'defaults': g.defaults.toJson(),
              'node_count': counts[g.id] ?? 0,
            },
          )
          .toList(),
    );
  }

  Future<String> _execCreateSshGroup(Map<String, dynamic> args) async {
    final name = _argString(args, 'name') ?? '';
    if (name.isEmpty) {
      return 'Error: name is required. Nothing was created.';
    }
    final parentRef = _argString(args, 'parent');
    String? parentId;
    if (parentRef != null && parentRef.isNotEmpty) {
      final parent = await _resolveGroupRef(parentRef);
      if (parent == null) {
        return 'Error: unknown parent group "$parentRef". Nothing was created.';
      }
      parentId = parent.id;
    }

    final SshGroupDefaults defaults;
    try {
      defaults = await _parseGroupDefaultsArg(args['defaults']);
    } on FormatException catch (e) {
      return 'Error: ${e.message} Nothing was created.';
    }

    try {
      final group = await nodesRepository.createGroup(
        name: name,
        parentId: parentId,
        defaults: defaults,
      );
      return jsonEncode({
        'id': group.id,
        'name': group.name,
        'parent': group.parentId,
        'defaults': group.defaults.toJson(),
        'node_count': 0,
      });
    } on StateError catch (e) {
      return 'Error: ${e.message} Nothing was created.';
    }
  }

  Future<String> _execUpdateSshGroup(Map<String, dynamic> args) async {
    final ref =
        _argString(args, 'id_or_name') ??
        _argString(args, 'group') ??
        _argString(args, 'name') ??
        '';
    final existing = await _resolveGroupRef(ref);
    if (existing == null) {
      return 'Error: unknown SSH group "$ref". Nothing changed.';
    }

    var next = existing;
    if (args.containsKey('name')) {
      final name = _argString(args, 'name') ?? '';
      if (name.isEmpty) {
        return 'Error: name must not be empty. Nothing changed.';
      }
      next = next.copyWith(name: name);
    }

    if (args.containsKey('parent')) {
      final parentRef = _argString(args, 'parent');
      if (parentRef == null || parentRef.isEmpty) {
        next = next.copyWith(clearParent: true);
      } else {
        final parent = await _resolveGroupRef(parentRef);
        if (parent == null) {
          return 'Error: unknown parent group "$parentRef". Nothing changed.';
        }
        if (parent.id == existing.id) {
          return 'Error: a group cannot be its own parent. Nothing changed.';
        }
        next = next.copyWith(parentId: parent.id);
      }
    }

    if (args.containsKey('sort_order')) {
      next = next.copyWith(
        sortOrder: _intArg(
          args['sort_order'],
          'sort_order',
          fallback: existing.sortOrder,
          min: 0,
        ),
      );
    }

    if (args.containsKey('defaults')) {
      try {
        final parsed = await _parseGroupDefaultsArg(args['defaults']);
        next = next.copyWith(defaults: next.defaults.merge(parsed));
      } on FormatException catch (e) {
        return 'Error: ${e.message} Nothing changed.';
      }
    }

    try {
      await nodesRepository.updateGroup(next);
    } on StateError catch (e) {
      return 'Error: ${e.message} Nothing changed.';
    }

    final nodes = await nodesRepository.listNodes();
    final nodeCount = nodes.where((n) => n.groupId == next.id).length;
    return jsonEncode({
      'id': next.id,
      'name': next.name,
      'parent': next.parentId,
      'defaults': next.defaults.toJson(),
      'node_count': nodeCount,
    });
  }

  Future<String> _execDeleteSshGroup(Map<String, dynamic> args) async {
    final ref =
        _argString(args, 'id_or_name') ??
        _argString(args, 'group') ??
        _argString(args, 'name') ??
        '';
    final group = await _resolveGroupRef(ref);
    if (group == null) {
      return 'Error: unknown SSH group "$ref". Nothing deleted.';
    }
    final bool moveNodes;
    try {
      moveNodes = _boolArg(
        args['move_nodes_to_parent'],
        'move_nodes_to_parent',
        fallback: true,
      );
    } on FormatException catch (e) {
      return 'Error: ${e.message} Nothing deleted.';
    }
    await nodesRepository.deleteGroup(group.id, moveNodesToParent: moveNodes);
    return jsonEncode({
      'deleted': group.id,
      'name': group.name,
      'moved_to': moveNodes ? group.parentId : null,
    });
  }

  // ---------------------------------------------------------------------------
  // Assistants, projects, buckets and external MCP servers (full parity)
  // ---------------------------------------------------------------------------

  Future<AgentEndpoint?> _resolveAssistantRef(String? ref) async {
    final needles = (ref ?? '').trim().toLowerCase();
    if (needles.isEmpty) return null;
    final endpoints = await agentRepository.listEndpoints();
    for (final e in endpoints) {
      if (e.id == ref) return e;
    }
    final exact = endpoints
        .where((e) => e.label.toLowerCase() == needles)
        .toList();
    if (exact.length == 1) return exact.first;
    final partial = endpoints
        .where((e) => e.label.toLowerCase().contains(needles))
        .toList();
    return partial.length == 1 ? partial.first : null;
  }

  Future<NoklyrProject?> _resolveProjectRef(String? ref) async {
    final cockpit = cockpitRepository;
    if (cockpit == null) return null;
    final needle = (ref ?? '').trim().toLowerCase();
    if (needle.isEmpty) return null;
    final projects = await cockpit.listProjects();
    for (final p in projects) {
      if (p.id == ref) return p;
    }
    final exact = projects
        .where((p) => p.name.toLowerCase() == needle)
        .toList();
    if (exact.length == 1) return exact.first;
    final partial = projects
        .where((p) => p.name.toLowerCase().contains(needle))
        .toList();
    return partial.length == 1 ? partial.first : null;
  }

  Future<S3Profile?> _resolveProfileRef(String? ref) async {
    final needle = (ref ?? '').trim().toLowerCase();
    if (needle.isEmpty) return null;
    final profiles = await storageRepository.listProfiles();
    for (final p in profiles) {
      if (p.id == ref) return p;
    }
    final exact = profiles
        .where((p) => p.label.toLowerCase() == needle)
        .toList();
    if (exact.length == 1) return exact.first;
    final partial = profiles
        .where((p) => p.label.toLowerCase().contains(needle))
        .toList();
    return partial.length == 1 ? partial.first : null;
  }

  Future<ExternalMcpServer?> _resolveMcpRef(String? ref) async {
    final needle = (ref ?? '').trim().toLowerCase();
    if (needle.isEmpty) return null;
    final servers = await agentRepository.listExternalMcpServers();
    for (final s in servers) {
      if (s.id == ref) return s;
    }
    final exact = servers
        .where((s) => s.label.toLowerCase() == needle)
        .toList();
    if (exact.length == 1) return exact.first;
    final partial = servers
        .where((s) => s.label.toLowerCase().contains(needle))
        .toList();
    return partial.length == 1 ? partial.first : null;
  }

  AgentBackendKind? _parseBackendKind(String? raw) =>
      switch ((raw ?? '').trim().toLowerCase()) {
        'openai' ||
        'openai_compatible' ||
        'openaicompatible' => AgentBackendKind.openAiCompatible,
        'anthropic' || 'anthropic_compatible' => AgentBackendKind.anthropic,
        'local' ||
        'ondevice' ||
        'local_on_device' => AgentBackendKind.localOnDevice,
        'ws' ||
        'gateway' ||
        'remote' ||
        'remote_gateway' => AgentBackendKind.remoteGateway,
        _ => null,
      };

  Future<String> _execCreateAssistant(Map<String, dynamic> args) async {
    final label = _argString(args, 'label') ?? '';
    if (label.isEmpty) return 'Error: label is required. Nothing created.';
    final kind =
        _parseBackendKind(_argString(args, 'kind')) ??
        AgentBackendKind.openAiCompatible;
    final baseUrl = _argString(args, 'base_url') ?? '';
    if (baseUrl.isEmpty && kind != AgentBackendKind.localOnDevice) {
      return 'Error: base_url is required (except for kind=local).';
    }
    final projectRef = _argString(args, 'project');
    String? projectId;
    if (projectRef != null && projectRef.isNotEmpty) {
      final project = await _resolveProjectRef(projectRef);
      if (project == null) {
        return 'Error: unknown project "$projectRef". Nothing created.';
      }
      projectId = project.id;
    }
    final headersRaw = args['extra_headers'];
    final headers = <String, String>{};
    if (headersRaw is Map) {
      headersRaw.forEach((k, v) => headers[k.toString()] = v.toString());
    }
    final endpoint = await agentRepository.createEndpoint(
      label: label,
      baseUrl: baseUrl.isEmpty ? 'local://device' : baseUrl,
      kind: kind,
      model: _argString(args, 'model'),
      apiKey: _argString(args, 'api_key'),
      systemPrompt: _argString(args, 'system_prompt'),
      contextWindow: int.tryParse(_argString(args, 'context_window') ?? ''),
      enableLocalSshTools:
          args['enable_ssh_tools']?.toString().toLowerCase() != 'false',
      enableLocalS3Tools:
          args['enable_s3_tools']?.toString().toLowerCase() != 'false',
      enableLocalMemoryTools:
          args['enable_memory_tools']?.toString().toLowerCase() != 'false',
      extraHeaders: headers,
      providerOrder: _parseTags(args['provider_order']),
      projectId: projectId,
    );
    return jsonEncode({
      'id': endpoint.id,
      'label': endpoint.label,
      'kind': endpoint.kind.name,
      'model': endpoint.model,
      'project': projectId,
    });
  }

  Future<String> _execUpdateAssistant(Map<String, dynamic> args) async {
    final ref = _argString(args, 'assistant') ?? '';
    final endpoint = await _resolveAssistantRef(ref);
    if (endpoint == null) {
      return 'Error: unknown assistant "$ref". Nothing changed.';
    }
    final projectRef = _argString(args, 'project');
    String? projectId = endpoint.projectId;
    if (projectRef != null && projectRef.isNotEmpty) {
      final project = await _resolveProjectRef(projectRef);
      if (project == null) {
        return 'Error: unknown project "$projectRef". Nothing changed.';
      }
      projectId = project.id;
    }
    final headersRaw = args['extra_headers'];
    Map<String, String>? headers;
    if (headersRaw is Map) {
      headers = {};
      headersRaw.forEach((k, v) => headers![k.toString()] = v.toString());
    }
    final updated = endpoint.copyWith(
      label: _argString(args, 'label'),
      baseUrl: _argString(args, 'base_url'),
      kind: _parseBackendKind(_argString(args, 'kind')),
      model: _argString(args, 'model'),
      apiKey: _argString(args, 'api_key'),
      systemPrompt: _argString(args, 'system_prompt'),
      contextWindow: int.tryParse(_argString(args, 'context_window') ?? ''),
      extraHeaders: headers,
      providerOrder: args.containsKey('provider_order')
          ? _parseTags(args['provider_order'])
          : null,
      projectId: projectId,
    );
    await agentRepository.updateEndpoint(updated);
    return jsonEncode({
      'id': updated.id,
      'label': updated.label,
      'kind': updated.kind.name,
      'model': updated.model,
      'project': updated.projectId,
    });
  }

  Future<String> _execDeleteAssistant(Map<String, dynamic> args) async {
    final ref = _argString(args, 'assistant') ?? '';
    final endpoint = await _resolveAssistantRef(ref);
    if (endpoint == null) {
      return 'Error: unknown assistant "$ref". Nothing deleted.';
    }
    await agentRepository.deleteEndpoint(endpoint.id);
    return jsonEncode({'deleted': endpoint.id, 'label': endpoint.label});
  }

  Future<String> _execRenameProject(Map<String, dynamic> args) async {
    final cockpit = cockpitRepository;
    if (cockpit == null) return 'Error: cockpit unavailable.';
    final project = await _resolveProjectRef(_argString(args, 'project') ?? '');
    if (project == null) {
      return 'Error: unknown project. Nothing renamed.';
    }
    final name = _argString(args, 'name') ?? '';
    if (name.isEmpty) return 'Error: name is required. Nothing renamed.';
    await cockpit.renameProject(project.id, name);
    return jsonEncode({'id': project.id, 'name': name});
  }

  Future<String> _execDeleteProject(Map<String, dynamic> args) async {
    final cockpit = cockpitRepository;
    if (cockpit == null) return 'Error: cockpit unavailable.';
    final project = await _resolveProjectRef(_argString(args, 'project') ?? '');
    if (project == null) {
      return 'Error: unknown project. Nothing deleted.';
    }
    await cockpit.deleteProject(project.id);
    return jsonEncode({'deleted': project.id, 'name': project.name});
  }

  Future<String> _execUpdateS3Bucket(Map<String, dynamic> args) async {
    final profile = await _resolveProfileRef(_argString(args, 'bucket') ?? '');
    if (profile == null) {
      return 'Error: unknown bucket profile. Nothing changed.';
    }
    final shareRaw = args['share_with_mcp'];
    final updated = profile.copyWith(
      label: _argString(args, 'label'),
      endpoint: _argString(args, 'endpoint'),
      region: _argString(args, 'region'),
      bucket: _argString(args, 'bucket_name'),
      accessKeyId: _argString(args, 'access_key_id'),
      secretAccessKey: _argString(args, 'secret_access_key'),
      pathStyle: args.containsKey('path_style')
          ? args['path_style'].toString().toLowerCase() == 'true'
          : null,
      shareWithMcp: shareRaw == null
          ? null
          : shareRaw.toString().toLowerCase() == 'true',
      mcpListPolicy: _parseToolPolicy(_argString(args, 'mcp_list_policy')),
      mcpGetPolicy: _parseToolPolicy(_argString(args, 'mcp_get_policy')),
      mcpPutPolicy: _parseToolPolicy(_argString(args, 'mcp_put_policy')),
      mcpDeletePolicy: _parseToolPolicy(_argString(args, 'mcp_delete_policy')),
    );
    await storageRepository.updateProfile(updated);
    return jsonEncode({
      'id': updated.id,
      'label': updated.label,
      'bucket': updated.bucket,
      'region': updated.region,
    });
  }

  Future<String> _execDeleteS3Bucket(Map<String, dynamic> args) async {
    final profile = await _resolveProfileRef(_argString(args, 'bucket') ?? '');
    if (profile == null) {
      return 'Error: unknown bucket profile. Nothing deleted.';
    }
    await storageRepository.deleteProfile(profile.id);
    return jsonEncode({'deleted': profile.id, 'label': profile.label});
  }

  Future<String> _execUpdateExternalMcp(Map<String, dynamic> args) async {
    final server = await _resolveMcpRef(_argString(args, 'server') ?? '');
    if (server == null) {
      return 'Error: unknown MCP server. Nothing changed.';
    }
    final enabledRaw = args['enabled'];
    final updated = server.copyWith(
      label: _argString(args, 'label'),
      url: _argString(args, 'url'),
      authHeader: _argString(args, 'auth_header'),
      defaultPolicy: _parseToolPolicy(_argString(args, 'default_policy')),
      enabled: enabledRaw == null
          ? null
          : enabledRaw.toString().toLowerCase() == 'true',
    );
    await agentRepository.updateExternalMcpServer(updated);
    return jsonEncode({
      'id': updated.id,
      'label': updated.label,
      'url': updated.url,
      'enabled': updated.enabled,
    });
  }

  Future<String> _execDeleteExternalMcp(Map<String, dynamic> args) async {
    final server = await _resolveMcpRef(_argString(args, 'server') ?? '');
    if (server == null) {
      return 'Error: unknown MCP server. Nothing deleted.';
    }
    await agentRepository.deleteExternalMcpServer(server.id);
    return jsonEncode({'deleted': server.id, 'label': server.label});
  }

  Future<String> _execAddSnippet(Map<String, dynamic> args) async {
    final name = args['name']?.toString().trim() ?? '';
    final command = args['command']?.toString().trim() ?? '';
    if (name.isEmpty || command.isEmpty) {
      return 'Error: name and command are required.';
    }
    String? nodeId;
    if (args['node'] != null && args['node'].toString().trim().isNotEmpty) {
      nodeId = (await _findNode(args['node'].toString()))?.id;
    }
    final created = await nodesRepository.createSnippet(
      nodeId: nodeId,
      name: name,
      command: command,
      confirmBeforeRun: args['confirm_before_run'] == true,
    );
    return jsonEncode({
      'id': created.id,
      'name': created.name,
      'scope': created.isGlobal ? 'global' : 'node',
    });
  }

  Future<String> _execAddS3Bucket(Map<String, dynamic> args) async {
    final endpoint = args['endpoint']?.toString().trim() ?? '';
    final bucket = args['bucket']?.toString().trim() ?? '';
    final accessKey = args['access_key_id']?.toString().trim() ?? '';
    final secretKey = args['secret_access_key']?.toString().trim() ?? '';
    if (endpoint.isEmpty) {
      return 'Error: endpoint is required.';
    }
    final provider = S3ProviderPreset.fromName(
      args['provider']?.toString() ?? 'r2',
    );
    final uri = Uri.tryParse(
      endpoint.contains('://') ? endpoint : 'https://$endpoint',
    );
    final defaultLabel = bucket.isNotEmpty
        ? bucket
        : (uri != null && uri.host.isNotEmpty
            ? '${provider.name}-${uri.host}'
            : provider.label);
    final label = (args['label']?.toString().trim().isNotEmpty == true)
        ? args['label'].toString().trim()
        : defaultLabel;
    final created = await storageRepository.createProfile(
      label: label,
      provider: provider,
      endpoint: endpoint,
      region: args['region']?.toString().trim() ?? provider.defaultRegion,
      bucket: bucket,
      accessKeyId: accessKey,
      secretAccessKey: secretKey,
      pathStyle: args['path_style'] as bool? ?? provider.defaultPathStyle,
    );
    return jsonEncode({
      'id': created.id,
      'label': created.label,
      'bucket': created.bucket,
      'mode': created.isDiscoveryMode ? 'discovery' : 'pinned',
    });
  }

  Future<String> _execAddExternalMcp(Map<String, dynamic> args) async {
    final label = args['label']?.toString().trim() ?? '';
    final url = args['url']?.toString().trim() ?? '';
    if (label.isEmpty || url.isEmpty) {
      return 'Error: label and url are required.';
    }
    final policy = ToolPolicy.fromName(
      args['default_policy']?.toString() ?? 'confirm',
    );
    var server = await agentRepository.createExternalMcpServer(
      label: label,
      url: url,
      authHeader: args['auth_header']?.toString(),
      defaultPolicy: policy,
    );

    int discoveredCount = 0;
    if (args['skip_discover'] != true) {
      try {
        final discovered = await _mcpClient.discoverTools(server);
        discoveredCount = discovered.length;
        server = server.copyWith(
          cachedToolsJson: jsonEncode(discovered),
          lastSyncedAt: DateTime.now(),
        );
        await agentRepository.updateExternalMcpServer(server);
      } catch (_) {
        // Server saved even if offline during initial discovery.
      }
    }

    // Automatically attach the new MCP server to all configured assistants.
    final endpoints = await agentRepository.listEndpoints();
    for (final ep in endpoints) {
      if (!ep.enabledMcpServerIds.contains(server.id)) {
        await agentRepository.updateEndpoint(
          ep.copyWith(
            enabledMcpServerIds: [...ep.enabledMcpServerIds, server.id],
          ),
        );
      }
    }

    return jsonEncode({
      'id': server.id,
      'label': server.label,
      'url': server.url,
      'discovered_tools': discoveredCount,
    });
  }

  Future<String> _execAddApiConnector(Map<String, dynamic> args) async {
    final repo = apiConnectorsRepository;
    if (repo == null) return 'Error: API connectors repository unavailable.';
    final preset = ApiConnectorPreset.fromName(
      args['preset']?.toString() ?? 'custom',
    );
    final label = (args['label']?.toString().trim().isNotEmpty == true)
        ? args['label'].toString().trim()
        : preset.label;
    final baseUrl = (args['base_url']?.toString().trim().isNotEmpty == true)
        ? args['base_url'].toString().trim()
        : preset.defaultBaseUrl;
    final created = await repo.createConnector(
      label: label,
      preset: preset,
      baseUrl: baseUrl,
      secretToken: args['secret_token']?.toString() ?? '',
      defaultPolicy: ToolPolicy.fromName(
        args['default_policy']?.toString() ?? 'confirm',
      ),
    );
    return jsonEncode({
      'id': created.id,
      'label': created.label,
      'preset': created.preset.name,
      'base_url': created.baseUrl,
    });
  }

  // ---------------------------------------------------------------------------
  // Static Tool Schemas
  // ---------------------------------------------------------------------------

  static const _sshToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_list_nodes',
      description: 'List all configured SSH server nodes in Noklyr.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_ssh_probe_metrics',
      description: 'Fetch agentless uptime, load average, RAM, and root disk usage from an SSH node.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'node': {'type': 'string', 'description': 'Node label or ID'},
        },
        'required': ['node'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_ssh_exec_readonly',
      description: 'Run a read-only inspection shell command on an SSH node (e.g. df -h, docker ps, journalctl).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'node': {'type': 'string', 'description': 'Node label or ID'},
          'command': {
            'type': 'string',
            'description': 'Read-only shell command',
          },
        },
        'required': ['node', 'command'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_ssh_exec',
      description:
          'Run a mutating or administrative shell command on an SSH node.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'node': {'type': 'string', 'description': 'Node label or ID'},
          'command': {
            'type': 'string',
            'description': 'Shell command to execute',
          },
        },
        'required': ['node', 'command'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_run_snippet',
      description: 'Execute a saved Noklyr SSH snippet by name on a node.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'node': {'type': 'string', 'description': 'Node label or ID'},
          'snippet_name': {'type': 'string', 'description': 'Snippet name'},
        },
        'required': ['node', 'snippet_name'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_list_ssh_groups',
      description:
          'List SSH groups/folders with their inherited defaults and direct '
          'node count.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_create_ssh_group',
      description:
          'Create an SSH group/folder. Its defaults are inherited by the nodes '
          'it contains (nearest-wins through parent groups).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'parent': {
            'type': 'string',
            'description': 'Parent group name or id (optional).',
          },
          'defaults': {
            'type': 'object',
            'description':
                'Inherited defaults: username, auth_kind, ssh_key_id, port, '
                'term_type, keep_alive_seconds, connect_timeout_seconds, env, '
                'start_command, jump_chain_node_ids, proxy, forwards.',
          },
        },
        'required': ['name'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_update_ssh_group',
      description:
          'Edit an SSH group/folder: name, parent (empty detaches), sort_order '
          'or defaults (merged over the existing ones).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_name': {'type': 'string'},
          'name': {'type': 'string'},
          'parent': {
            'type': 'string',
            'description': 'New parent group name or id; empty string detaches.',
          },
          'sort_order': {'type': 'integer'},
          'defaults': {'type': 'object'},
        },
        'required': ['id_or_name'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_ssh_group',
      description:
          'Delete an SSH group/folder. Nodes and subgroups are moved to its '
          'parent unless move_nodes_to_parent is false.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_name': {'type': 'string'},
          'move_nodes_to_parent': {'type': 'boolean'},
        },
        'required': ['id_or_name'],
      },
      source: HarnessToolSource.localSsh,
    ),
  ];

  /// Outils S3 conservés : seuls ceux que le VFS ne sait pas exprimer (URL
  /// présignée, gestion des comptes/buckets).
  /// Supprimés : couverts par fs_* sur /s3 (une seule API fichiers).
  static const _s3ToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_s3_presign_url',
      description: 'Generate a temporary presigned GET URL for an S3 object.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'profile': {'type': 'string'},
          'bucket': {'type': 'string'},
          'key': {'type': 'string'},
          'minutes': {'type': 'integer', 'description': 'Expiry in minutes'},
        },
        'required': ['bucket', 'key'],
      },
      source: HarnessToolSource.localS3,
    ),
  ];

  static const _memoryToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_memory_list',
      description: 'List persistent notes saved in the local encrypted Noklyr Vault memory.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localMemory,
    ),
    HarnessToolDefinition(
      name: 'noklyr_memory_get',
      description: 'Read a persistent note by key from encrypted local memory.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'key': {'type': 'string'},
        },
        'required': ['key'],
      },
      source: HarnessToolSource.localMemory,
    ),
    HarnessToolDefinition(
      name: 'noklyr_memory_set',
      description: 'Save a persistent note (user preferences, infra topology, runbooks) in encrypted local memory.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'key': {'type': 'string'},
          'value': {'type': 'string'},
        },
        'required': ['key', 'value'],
      },
      source: HarnessToolSource.localMemory,
    ),
  ];

  static const _automationToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_schedule_reminder',
      description: 'Schedule a local Android notification reminder (one-shot or recurring).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'title': {'type': 'string', 'description': 'Reminder title'},
          'message': {'type': 'string', 'description': 'Notification body'},
          'in_minutes': {
            'type': 'integer',
            'description': 'Trigger in N minutes from now',
          },
          'at_iso': {
            'type': 'string',
            'description': 'Optional ISO-8601 timestamp',
          },
          'repeat_minutes': {
            'type': 'integer',
            'description': 'Optional recurrence interval in minutes',
          },
        },
        'required': ['title'],
      },
      source: HarnessToolSource.localAutomation,
    ),
    HarnessToolDefinition(
      name: 'noklyr_schedule_background_check',
      description: 'Create a periodic background loop task (SSH health check or scheduled AI prompt) that runs via Android WorkManager and sends local notifications.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'title': {'type': 'string'},
          'kind': {
            'type': 'string',
            'enum': ['ssh_check', 'agent_prompt'],
          },
          'interval_minutes': {
            'type': 'integer',
            'description': 'Interval in minutes (minimum 15 on Android)',
          },
          'node': {
            'type': 'string',
            'description': 'Target SSH node label (required for ssh_check)',
          },
          'command_or_prompt': {
            'type': 'string',
            'description': 'SSH shell command or AI prompt to execute',
          },
          'notify_condition': {
            'type': 'string',
            'enum': ['always', 'on_failure'],
          },
        },
        'required': ['title', 'kind', 'command_or_prompt'],
      },
      source: HarnessToolSource.localAutomation,
    ),
    HarnessToolDefinition(
      name: 'noklyr_list_automations',
      description:
          'List all scheduled reminders and background loop automations.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localAutomation,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_automation',
      description:
          'Cancel and delete a reminder or background loop by ID or title.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.localAutomation,
    ),
  ];

  static const _cockpitToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_create_project',
      description:
          'Create a business/infra Project workspace in Noklyr Cockpit.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'description': {'type': 'string'},
        },
        'required': ['name'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_list_projects',
      description: 'List all Project workspaces in Noklyr Cockpit.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_create_panel',
      description: 'Create a native dashboard panel in Noklyr Cockpit. The payload may be omitted: a panel can start empty and be filled by its live source.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id': {'type': 'string', 'description': 'Optional ID to update'},
          'project_name': {'type': 'string'},
          'title': {'type': 'string'},
          'subtitle': {'type': 'string'},
          'kind': {
            'type': 'string',
            'enum': [
              'kpi',
              'lineChart',
              'barChart',
              'table',
              'statusList',
              'keyValue',
              'markdown',
              'artifact',
            ],
          },
          'payload': {
            'type': 'object',
            'description':
                'KPI: {value, delta, note}; Chart: {unit, points:[{label,value}]}; Table: {columns:[], rows:[[]]}; statusList: {items:[{label,status,detail}]}; keyValue: {items:[{label,value}]}; markdown: {text}; artifact: {artifact_name, scope, scope_id, note}',
          },
          'source_url': {
            'type': 'string',
            'description': 'Optional live source. JSON endpoint polled to refresh the panel instead of keeping a static payload.',
          },
          'source_path': {
            'type': 'string',
            'description': 'Optional dot path into the JSON response (e.g. data.metrics, items.0).',
          },
          'refresh_seconds': {
            'type': 'integer',
            'description': 'Polling interval for source_url (minimum 15).',
          },
        },
        'required': ['title', 'kind'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_update_panel',
      description: 'Edit an existing dashboard panel by ID or title. Only the fields passed are changed; omitted fields keep their current value.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
          'title': {'type': 'string'},
          'subtitle': {'type': 'string'},
          'kind': {
            'type': 'string',
            'enum': [
              'kpi',
              'lineChart',
              'barChart',
              'table',
              'statusList',
              'keyValue',
              'markdown',
              'artifact',
            ],
          },
          'payload': {
            'type': 'object',
            'description': 'Replaces the whole payload (same shapes as noklyr_create_panel).',
          },
          'source_url': {
            'type': 'string',
            'description': 'Rebinds the panel to this JSON endpoint. Omit to keep the current source.',
          },
          'source_path': {
            'type': 'string',
            'description':
                'Dot path into the JSON response when source_url is given.',
          },
          'refresh_seconds': {
            'type': 'integer',
            'description': 'Polling interval for source_url (minimum 15).',
          },
          'clear_source': {
            'type': 'boolean',
            'description':
                'Set true to unbind the live source and keep the last payload.',
          },
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_set_panel_source',
      description: 'Bind an existing dashboard panel to a live JSON endpoint, or clear that binding by omitting source_url.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
          'source_url': {'type': 'string'},
          'source_path': {'type': 'string'},
          'refresh_seconds': {'type': 'integer'},
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_refresh_panel',
      description: 'Fetch the live source of a dashboard panel right now and store the new payload.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_list_panels',
      description: 'List all dashboard panels currently displayed in Cockpit.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_panel',
      description: 'Delete a dashboard panel from Cockpit by ID or title.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.localCockpit,
    ),
  ];

  static const _businessApiToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_github_list_repos',
      description:
          'List GitHub repositories accessible with the saved GitHub PAT.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localBusinessApi,
    ),
    HarnessToolDefinition(
      name: 'noklyr_github_read_file',
      description: 'Read a file from a GitHub repository.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'repo': {'type': 'string', 'description': 'owner/repo'},
          'path': {'type': 'string'},
          'branch': {'type': 'string'},
        },
        'required': ['repo', 'path'],
      },
      source: HarnessToolSource.localBusinessApi,
    ),
    HarnessToolDefinition(
      name: 'noklyr_github_commit_file',
      description: 'Create or overwrite a file and commit it directly to a GitHub repository.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'repo': {'type': 'string', 'description': 'owner/repo'},
          'path': {'type': 'string'},
          'content': {'type': 'string'},
          'message': {'type': 'string'},
          'branch': {'type': 'string'},
        },
        'required': ['repo', 'path', 'content', 'message'],
      },
      source: HarnessToolSource.localBusinessApi,
    ),
    HarnessToolDefinition(
      name: 'noklyr_github_patch_file',
      description: 'Apply a surgical search/replace patch to a file in a GitHub repository and commit it.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'repo': {'type': 'string', 'description': 'owner/repo'},
          'path': {'type': 'string'},
          'search': {'type': 'string'},
          'replace': {'type': 'string'},
          'message': {'type': 'string'},
          'branch': {'type': 'string'},
        },
        'required': ['repo', 'path', 'search', 'replace', 'message'],
      },
      source: HarnessToolSource.localBusinessApi,
    ),
    HarnessToolDefinition(
      name: 'noklyr_github_ci_runs',
      description: 'Inspect latest GitHub Actions CI workflow runs and statuses for a repository.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'repo': {'type': 'string', 'description': 'owner/repo'},
        },
        'required': ['repo'],
      },
      source: HarnessToolSource.localBusinessApi,
    ),
    HarnessToolDefinition(
      name: 'noklyr_business_api_fetch',
      description: 'Query a configured Business API connector (Stripe, PayPal, Custom REST JSON) to ingest live data for Cockpit panels.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'connector': {
            'type': 'string',
            'description': 'Connector label or ID',
          },
          'path': {
            'type': 'string',
            'description': 'Endpoint path e.g. /balance',
          },
          'method': {
            'type': 'string',
            'enum': ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
          },
          'body': {'type': 'string'},
        },
        'required': ['connector', 'path'],
      },
      source: HarnessToolSource.localBusinessApi,
    ),
  ];

  static const _appManagementToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'search_docs',
      description: 'Search the built-in Noklyr documentation: what the app can do, the exact payload of each Cockpit panel kind, the Game API used by Mini-Tools, SSH nodes, storage, automations. Call this BEFORE guessing when the user mentions a feature name you do not recognise.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'query': {
            'type': 'string',
            'description': 'A feature name or question, e.g. "Game API", "panneau status", "clé d\'hôte".',
          },
        },
        'required': ['query'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'noklyr_add_node',
      description:
          'Create an SSH server node with full parity with the app form: '
          'quick-import (ssh_command) or explicit host/user/port, credential '
          '(vault key by label/id, or password), jump host, access mode '
          '(direct/bastion/tunnel) and MCP sharing.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'label': {'type': 'string'},
          'host': {'type': 'string'},
          'port': {'type': 'integer'},
          'username': {'type': 'string'},
          'ssh_command': {
            'type': 'string',
            'description':
                'Optional quick import e.g. ssh deploy@100.64.0.12 -p 2222',
          },
          'auth': {
            'type': 'string',
            'enum': ['key', 'password'],
            'description':
                'Credential kind. Defaults to key when the vault has '
                'a key, otherwise password (which then requires "password").',
          },
          'key': {
            'type': 'string',
            'description': 'Vault key label or id. Defaults to the first key.',
          },
          'password': {
            'type': 'string',
            'description': 'Password for auth=password.',
          },
          'access_mode': {
            'type': 'string',
            'enum': ['direct', 'bastion', 'tunnel'],
            'description':
                'bastion requires jump_host; tunnel requires '
                'tunnel_remote_port.',
          },
          'jump_host': {
            'type': 'string',
            'description': 'Existing node label or id used as jump host.',
          },
          'tunnel_remote_port': {'type': 'integer'},
          'share_with_mcp': {'type': 'boolean'},
          'mcp_readonly_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
          'mcp_exec_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
          'tags': {'type': 'string', 'description': 'Comma-separated tags'},
          'group': {
            'type': 'string',
            'description':
                'SSH group/folder name or id (see noklyr_list_ssh_groups).',
          },
          'proxy': {
            'type': 'object',
            'description':
                'Outbound proxy used before the SSH handshake. '
                'kind=http/socks5 requires "host"; dynamic forwards ignore '
                'their target.',
            'properties': {
              'kind': {
                'type': 'string',
                'enum': ['none', 'http', 'socks5'],
              },
              'host': {'type': 'string'},
              'port': {'type': 'integer', 'minimum': 1, 'maximum': 65535},
              'username': {'type': 'string'},
              'password': {'type': 'string'},
            },
            'required': ['kind'],
          },
          'forwards': {
            'type': 'array',
            'description':
                'Persisted port-forwarding rules opened on connect '
                '(-L local, -R remote, -D dynamic).',
            'items': {
              'type': 'object',
              'properties': {
                'type': {
                  'type': 'string',
                  'enum': ['local', 'remote', 'dynamic'],
                },
                'bind_host': {'type': 'string'},
                'bind_port': {'type': 'integer', 'minimum': 1, 'maximum': 65535},
                'target_host': {'type': 'string'},
                'target_port': {'type': 'integer', 'minimum': 1, 'maximum': 65535},
                'enabled': {'type': 'boolean'},
              },
              'required': ['type', 'bind_port'],
            },
          },
          'env': {
            'type': 'object',
            'description': 'Extra environment variables exported remotely.',
            'additionalProperties': {'type': 'string'},
          },
          'jump_chain': {
            'type': 'array',
            'description':
                'Ordered multi-hop bastion chain (node ids or labels).',
            'items': {'type': 'string'},
          },
          'start_command': {
            'type': 'string',
            'description': 'Command run right after the connection opens.',
          },
          'term_type': {
            'type': 'string',
            'description': 'TERM requested for the pty (default xterm-256color).',
          },
          'keep_alive_seconds': {'type': 'integer', 'minimum': 0},
          'connect_timeout_seconds': {'type': 'integer', 'minimum': 1},
          'agent_forwarding': {
            'type': 'boolean',
            'description': 'Request auth-agent-req@openssh.com forwarding.',
          },
          'extra_password': {
            'type': 'string',
            'description': 'Second secret for keyboard-interactive (OTP/2FA).',
          },
          'auth_kind': {
            'type': 'string',
            'description':
                'Explicit credential kind. Extends "auth" with '
                'keyboard_interactive (password-less 2FA/OTP).',
            'enum': [
              'key',
              'password',
              'keyboard_interactive',
              'ed25519',
              'rsa',
            ],
          },
        },
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_accept_host_key',
      description:
          'Trust the SSH host key currently presented by a node (the app\'s '
          '"Accepter" for an unknown/changed fingerprint). Use the '
          'actual_fingerprint returned by a host_key_mismatch failure, then '
          'retry the command.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'node': {'type': 'string', 'description': 'Node label or id.'},
          'fingerprint': {
            'type': 'string',
            'description':
                'Fingerprint to pin, e.g. SHA256:… (actual_fingerprint).',
          },
        },
        'required': ['node', 'fingerprint'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_update_node',
      description:
          'Edit an existing SSH node (label, host, port, user, tags, credential, '
          'jump host, access mode, tunnel port, MCP sharing). Omitted fields are '
          'left untouched; send an empty jump_host to clear it.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'node': {
            'type': 'string',
            'description': 'Node label or id (see noklyr_list_nodes).',
          },
          'label': {'type': 'string'},
          'host': {'type': 'string'},
          'port': {'type': 'integer'},
          'username': {'type': 'string'},
          'tags': {'type': 'string'},
          'auth': {
            'type': 'string',
            'enum': ['key', 'password'],
          },
          'key': {'type': 'string'},
          'password': {'type': 'string'},
          'access_mode': {
            'type': 'string',
            'enum': ['direct', 'bastion', 'tunnel'],
          },
          'jump_host': {'type': 'string'},
          'tunnel_remote_port': {'type': 'integer'},
          'share_with_mcp': {'type': 'boolean'},
          'mcp_readonly_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
          'mcp_exec_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
          'group': {
            'type': 'string',
            'description':
                'SSH group/folder name or id; empty string detaches the node.',
          },
          'proxy': {
            'type': 'object',
            'description':
                'Replaces the outbound proxy. kind=none removes it.',
            'properties': {
              'kind': {
                'type': 'string',
                'enum': ['none', 'http', 'socks5'],
              },
              'host': {'type': 'string'},
              'port': {'type': 'integer', 'minimum': 1, 'maximum': 65535},
              'username': {'type': 'string'},
              'password': {'type': 'string'},
            },
            'required': ['kind'],
          },
          'forwards': {
            'type': 'array',
            'description': 'Replaces the persisted -L/-R/-D rules.',
            'items': {
              'type': 'object',
              'properties': {
                'type': {
                  'type': 'string',
                  'enum': ['local', 'remote', 'dynamic'],
                },
                'bind_host': {'type': 'string'},
                'bind_port': {'type': 'integer', 'minimum': 1, 'maximum': 65535},
                'target_host': {'type': 'string'},
                'target_port': {'type': 'integer', 'minimum': 1, 'maximum': 65535},
                'enabled': {'type': 'boolean'},
              },
              'required': ['type', 'bind_port'],
            },
          },
          'env': {
            'type': 'object',
            'description': 'Environment variables merged over the existing ones.',
            'additionalProperties': {'type': 'string'},
          },
          'jump_chain': {
            'type': 'array',
            'description':
                'Ordered multi-hop bastion chain (node ids or labels). '
                'An empty list clears it.',
            'items': {'type': 'string'},
          },
          'start_command': {
            'type': 'string',
            'description': 'Empty string clears the start command.',
          },
          'term_type': {'type': 'string'},
          'keep_alive_seconds': {'type': 'integer', 'minimum': 0},
          'connect_timeout_seconds': {'type': 'integer', 'minimum': 1},
          'agent_forwarding': {'type': 'boolean'},
          'extra_password': {
            'type': 'string',
            'description': 'Empty string clears it.',
          },
          'auth_kind': {
            'type': 'string',
            'enum': [
              'key',
              'password',
              'keyboard_interactive',
              'ed25519',
              'rsa',
            ],
          },
        },
        'required': ['node'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_node',
      description: 'Delete an SSH node by label or id.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'node': {'type': 'string', 'description': 'Node label or id.'},
        },
        'required': ['node'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_snippet',
      description: 'Delete an SSH quick snippet by id.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
        },
        'required': ['id'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_save_key',
      description:
          'Import an SSH private key into the vault (same as adding a key in '
          'the app).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'label': {'type': 'string'},
          'private_key_pem': {'type': 'string'},
          'algorithm': {
            'type': 'string',
            'description':
                'ed25519 or rsa. Inferred from the PEM when omitted.',
          },
          'public_key': {'type': 'string'},
          'fingerprint': {'type': 'string'},
          'passphrase': {'type': 'string'},
        },
        'required': ['label', 'private_key_pem'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_key',
      description: 'Delete an SSH key from the vault by label or id.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id': {'type': 'string'},
          'label': {'type': 'string'},
        },
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_create_assistant',
      description:
          'Create an assistant (agent endpoint) with the same fields as the app '
          'form: provider kind, URL, model, API key, system prompt, project, '
          'extra headers and provider order.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'label': {'type': 'string'},
          'kind': {
            'type': 'string',
            'enum': ['openai', 'anthropic', 'local', 'ws'],
          },
          'base_url': {'type': 'string'},
          'model': {'type': 'string'},
          'api_key': {'type': 'string'},
          'system_prompt': {'type': 'string'},
          'context_window': {'type': 'integer'},
          'project': {'type': 'string', 'description': 'Project name or id.'},
          'provider_order': {
            'type': 'string',
            'description': 'Comma-separated.',
          },
          'extra_headers': {'type': 'object'},
          'enable_ssh_tools': {'type': 'boolean'},
          'enable_s3_tools': {'type': 'boolean'},
          'enable_memory_tools': {'type': 'boolean'},
        },
        'required': ['label', 'base_url'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_update_assistant',
      description:
          'Edit an existing assistant. Omitted fields are left untouched.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'assistant': {'type': 'string', 'description': 'Label or id.'},
          'label': {'type': 'string'},
          'kind': {
            'type': 'string',
            'enum': ['openai', 'anthropic', 'local', 'ws'],
          },
          'base_url': {'type': 'string'},
          'model': {'type': 'string'},
          'api_key': {'type': 'string'},
          'system_prompt': {'type': 'string'},
          'context_window': {'type': 'integer'},
          'project': {'type': 'string'},
          'provider_order': {'type': 'string'},
          'extra_headers': {'type': 'object'},
        },
        'required': ['assistant'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_assistant',
      description: 'Delete an assistant by label or id.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'assistant': {'type': 'string'},
        },
        'required': ['assistant'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_rename_project',
      description: 'Rename a project.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'project': {'type': 'string', 'description': 'Current name or id.'},
          'name': {'type': 'string'},
        },
        'required': ['project', 'name'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_project',
      description: 'Delete a project. Its assistants and panels are detached, not deleted.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'project': {'type': 'string'},
        },
        'required': ['project'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_update_s3_bucket',
      description:
          'Edit an S3 bucket profile (label, endpoint, region, '
          'bucket, credentials, path style, MCP sharing).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'bucket': {'type': 'string', 'description': 'Profile label or id.'},
          'label': {'type': 'string'},
          'endpoint': {'type': 'string'},
          'region': {'type': 'string'},
          'bucket_name': {'type': 'string'},
          'access_key_id': {'type': 'string'},
          'secret_access_key': {'type': 'string'},
          'path_style': {'type': 'boolean'},
          'share_with_mcp': {'type': 'boolean'},
          'mcp_list_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
          'mcp_get_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
          'mcp_put_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
          'mcp_delete_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
        },
        'required': ['bucket'],
      },
      source: HarnessToolSource.localS3,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_s3_bucket',
      description: 'Delete an S3 bucket profile.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'bucket': {'type': 'string'},
        },
        'required': ['bucket'],
      },
      source: HarnessToolSource.localS3,
    ),
    HarnessToolDefinition(
      name: 'noklyr_update_external_mcp',
      description:
          'Edit an external MCP server (label, url, auth header, '
          'default policy, enabled).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'server': {'type': 'string', 'description': 'Label or id.'},
          'label': {'type': 'string'},
          'url': {'type': 'string'},
          'auth_header': {'type': 'string'},
          'default_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
          'enabled': {'type': 'boolean'},
        },
        'required': ['server'],
      },
      source: HarnessToolSource.externalMcp,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_external_mcp',
      description: 'Delete an external MCP server.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'server': {'type': 'string'},
        },
        'required': ['server'],
      },
      source: HarnessToolSource.externalMcp,
    ),
    HarnessToolDefinition(
      name: 'noklyr_add_snippet',
      description:
          'Create a global or node-specific SSH quick snippet in Noklyr.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'command': {'type': 'string'},
          'node': {'type': 'string', 'description': 'Omit for global snippet'},
          'confirm_before_run': {'type': 'boolean'},
        },
        'required': ['name', 'command'],
      },
      source: HarnessToolSource.localSsh,
    ),
    HarnessToolDefinition(
      name: 'noklyr_add_s3_bucket',
      description:
          'Add a new S3 / R2 / MinIO account or pinned bucket profile directly into Noklyr Vault (bucket optional for discovery).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'label': {'type': 'string'},
          'provider': {
            'type': 'string',
            'enum': ['r2', 'aws', 'minio', 'ovh', 'scaleway', 'custom'],
          },
          'endpoint': {'type': 'string'},
          'region': {'type': 'string'},
          'bucket': {'type': 'string'},
          'access_key_id': {'type': 'string'},
          'secret_access_key': {'type': 'string'},
          'path_style': {'type': 'boolean'},
        },
        'required': ['endpoint'],
      },
      source: HarnessToolSource.localS3,
    ),
    HarnessToolDefinition(
      name: 'noklyr_add_external_mcp',
      description: 'Add an external Streamable HTTP MCP server to Noklyr, discover its tools, and attach it to your assistants.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'label': {'type': 'string'},
          'url': {'type': 'string'},
          'auth_header': {'type': 'string'},
          'default_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
        },
        'required': ['label', 'url'],
      },
      source: HarnessToolSource.externalMcp,
    ),
    HarnessToolDefinition(
      name: 'noklyr_add_api_connector',
      description: 'Add a GitHub, Stripe, PayPal, or Custom REST API connector into Noklyr Vault.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'label': {'type': 'string'},
          'preset': {
            'type': 'string',
            'enum': ['github', 'stripe', 'paypal', 'custom'],
          },
          'base_url': {'type': 'string'},
          'secret_token': {'type': 'string'},
          'default_policy': {
            'type': 'string',
            'enum': ['auto', 'confirm', 'deny'],
          },
        },
        'required': ['preset', 'secret_token'],
      },
      source: HarnessToolSource.localBusinessApi,
    ),
  ];

  // ---------------------------------------------------------------------------
  // Web Search / WebView Scrape / On-Device Translate / Dynamic Script Tools
  // ---------------------------------------------------------------------------

  Future<String> _execWebSearch(Map<String, dynamic> args) async {
    final query = args['query']?.toString().trim() ?? '';
    if (query.isEmpty) return 'Error: query is required.';
    final limit = int.tryParse(args['limit']?.toString() ?? '6') ?? 6;
    final connectors = apiConnectorsRepository != null
        ? await apiConnectorsRepository!.listConnectors()
        : const <ApiConnector>[];
    final res = await _webTools.webSearch(
      query: query,
      limit: limit,
      apiConnectors: connectors,
    );
    return jsonEncode(res);
  }

  Future<String> _execWebScrape(Map<String, dynamic> args) async {
    final url = args['url']?.toString().trim() ?? '';
    if (url.isEmpty) return 'Error: url is required.';
    final renderJs = args['render_js'] == true;
    final selector = args['selector']?.toString();
    final waitMs = int.tryParse(args['wait_ms']?.toString() ?? '1200') ?? 1200;
    final res = await _webTools.webScrape(
      url: url,
      renderJs: renderJs,
      selector: selector,
      waitMs: waitMs,
    );
    return jsonEncode(res);
  }

  Future<String> _execLocalTranslate(Map<String, dynamic> args) async {
    final ai = onDeviceAiService;
    if (ai == null) return 'Error: On-device translation service unavailable.';
    final text = args['text']?.toString().trim() ?? '';
    final target = args['target_language']?.toString().trim() ?? 'English';
    final source = args['source_language']?.toString().trim() ?? 'Auto';
    if (text.isEmpty) return 'Error: text is required.';
    final res = await ai.translate(
      text: text,
      targetLanguage: target,
      sourceLanguage: source,
    );
    return jsonEncode({'translation': res.output, 'engine': res.engine});
  }

  Future<String> _execInvokeScript(Map<String, dynamic> args) async {
    final runner = scriptRunnerService;
    if (runner == null) return 'Error: Script runner unavailable.';
    final runtime = DynamicToolRuntime.fromName(
      args['runtime']?.toString() ?? 'js',
    );
    final script = args['script']?.toString() ?? '';
    if (script.trim().isEmpty) return 'Error: script is required.';
    final rawScriptArgs = args['args'];
    final scriptArgs = rawScriptArgs is Map<String, dynamic>
        ? rawScriptArgs
        : const <String, dynamic>{};
    final timeout =
        int.tryParse(args['timeout_seconds']?.toString() ?? '15') ?? 15;
    final res = await runner.run(
      runtime: runtime,
      script: script,
      args: scriptArgs,
      nodeIdOrLabel: args['node']?.toString(),
      timeoutSeconds: timeout,
    );
    return jsonEncode(res);
  }

  Future<String> _execCreateDynamicTool(Map<String, dynamic> args) async {
    final repo = dynamicToolsRepository;
    if (repo == null) return 'Error: Dynamic tools repository unavailable.';
    final name = args['name']?.toString().trim() ?? '';
    final description = args['description']?.toString().trim() ?? '';
    final script = args['script']?.toString() ?? '';
    if (name.isEmpty || script.trim().isEmpty) {
      return 'Error: name and script are required.';
    }
    final runtime = DynamicToolRuntime.fromName(
      args['runtime']?.toString() ?? 'js',
    );
    final policy = ToolPolicy.fromName(args['policy']?.toString() ?? 'confirm');
    final rawSchema = args['input_schema'];
    final schemaJson = rawSchema is Map
        ? jsonEncode(rawSchema)
        : (rawSchema is String && rawSchema.trim().isNotEmpty
              ? rawSchema.trim()
              : '{"type":"object","properties":{}}');

    String? nodeId;
    final nodeRef = args['node']?.toString().trim();
    if (nodeRef != null && nodeRef.isNotEmpty) {
      final node = await _findNode(nodeRef);
      nodeId = node?.id ?? nodeRef;
    }

    final created = await repo.upsertTool(
      name: name,
      description: description.isEmpty
          ? 'Dynamic ${runtime.label} tool'
          : description,
      runtime: runtime,
      nodeId: nodeId,
      script: script,
      inputSchemaJson: schemaJson,
      policy: policy,
    );
    return jsonEncode({
      'status': 'created',
      'id': created.id,
      'name': created.name,
      'runtime': created.runtime.name,
      'policy': created.policy.name,
    });
  }

  Future<String> _execDeleteDynamicTool(Map<String, dynamic> args) async {
    final repo = dynamicToolsRepository;
    if (repo == null) return 'Error: Dynamic tools repository unavailable.';
    final ref = args['name_or_id']?.toString().trim() ?? '';
    if (ref.isEmpty) return 'Error: name_or_id is required.';
    await repo.deleteTool(ref);
    return jsonEncode({'status': 'deleted', 'ref': ref});
  }

  Future<String> _execSavedDynamicTool(
    String name,
    Map<String, dynamic> args,
  ) async {
    final repo = dynamicToolsRepository;
    final runner = scriptRunnerService;
    if (repo == null || runner == null) {
      return 'Error: Dynamic tools unavailable.';
    }
    final tool = await repo.getToolByName(name);
    if (tool == null) return 'Error: Dynamic tool "$name" not found.';
    final res = await runner.run(
      runtime: tool.runtime,
      script: tool.script,
      args: args,
      nodeIdOrLabel: tool.nodeId,
    );
    return jsonEncode(res);
  }

  static const _webAndScriptToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'web_search',
      description: 'Search the web directly (uses Vault SearXNG/Brave/Tavily if configured, else zero-config DuckDuckGo). Returns titles, URLs, and snippets.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
          'limit': {'type': 'integer', 'description': 'Max results (1-15)'},
        },
        'required': ['query'],
      },
      source: HarnessToolSource.localWeb,
    ),
    HarnessToolDefinition(
      name: 'web_scrape',
      description: 'Fetch and extract readable Markdown/text from a URL. Automatically falls back to headless Android WebView for JS/SPA pages, or force with render_js=true.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string'},
          'render_js': {
            'type': 'boolean',
            'description':
                'Force headless WebView JS rendering for SPA/JS pages',
          },
          'selector': {
            'type': 'string',
            'description': 'Optional CSS selector to scope extraction',
          },
          'wait_ms': {
            'type': 'integer',
            'description':
                'Optional wait time in ms after page load (default 1200)',
          },
        },
        'required': ['url'],
      },
      source: HarnessToolSource.localWeb,
    ),
    HarnessToolDefinition(
      name: 'local_translate',
      description: 'Translate text locally on-device using ML Kit neural translation (free, offline, zero LLM tokens).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
          'target_language': {
            'type': 'string',
            'description': 'e.g. English, French, Spanish',
          },
          'source_language': {
            'type': 'string',
            'description': 'Auto or language name',
          },
        },
        'required': ['text', 'target_language'],
      },
      source: HarnessToolSource.localWeb,
    ),
    HarnessToolDefinition(
      name: 'invoke_script',
      description:
          'Execute a dynamic one-shot script: runtime="js" (local JavaScriptEngine/WebView sandbox), runtime="python" (on-demand Pyodide WASM), runtime="sh" (workspace shell), or runtime="ssh" (ephemeral script on an SSH node).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'runtime': {
            'type': 'string',
            'enum': ['js', 'python', 'sh', 'ssh'],
          },
          'script': {
            'type': 'string',
            'description': 'Script body. For js: async body receiving `args`, return a value.',
          },
          'args': {
            'type': 'object',
            'description': 'Optional JSON arguments passed to the script',
          },
          'node': {
            'type': 'string',
            'description': 'Target SSH node label or id when runtime="ssh"',
          },
          'timeout_seconds': {'type': 'integer'},
        },
        'required': ['runtime', 'script'],
      },
      source: HarnessToolSource.dynamicScript,
    ),
    HarnessToolDefinition(
      name: 'noklyr_create_tool',
      description: 'Persist a reusable dynamic script (js, sh, or ssh) in the encrypted Vault as a first-class Agent tool for all future conversations.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'name': {'type': 'string', 'description': 'snake_case tool name'},
          'description': {'type': 'string'},
          'runtime': {
            'type': 'string',
            'enum': ['js', 'sh', 'ssh'],
          },
          'script': {'type': 'string'},
          'input_schema': {
            'type': 'object',
            'description': 'JSON Schema for tool arguments',
          },
          'node': {'type': 'string'},
          'policy': {
            'type': 'string',
            'enum': ['confirm', 'auto', 'deny'],
          },
        },
        'required': ['name', 'description', 'runtime', 'script'],
      },
      source: HarnessToolSource.dynamicScript,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_tool',
      description: 'Delete a saved dynamic tool from the Vault by name or id.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'name_or_id': {'type': 'string'},
        },
        'required': ['name_or_id'],
      },
      source: HarnessToolSource.dynamicScript,
    ),
  ];

  // ---------------------------------------------------------------------------
  // Local Phone Harness (Audit, SAF Storage, Calendar & Modular Domains)
  // ---------------------------------------------------------------------------

  Future<String> _execDeviceAudit() async {
    final audit = await _deviceHarness.getDeviceAudit();
    return jsonEncode(audit);
  }

  Future<String> _execDeviceFilesRoots() async {
    final roots = await _deviceHarness.listSafFolders();
    return jsonEncode(roots);
  }

  Future<String> _execDeviceFilesList(Map<String, dynamic> args) async {
    final res = await _deviceHarness.listFiles(
      path: args['path']?.toString() ?? '',
      maxEntries: ((args['max_entries'] as num?)?.toInt() ?? 80).clamp(1, 300),
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceFilesSearch(Map<String, dynamic> args) async {
    final matches = await _deviceHarness.searchFiles(
      rootPath: args['root_path']?.toString() ?? '',
      query: args['query']?.toString() ?? '',
      extension: args['extension']?.toString() ?? '',
      minSizeBytes: (args['min_size_bytes'] as num?)?.toInt() ?? 0,
      limit: ((args['limit'] as num?)?.toInt() ?? 40).clamp(1, 150),
    );
    return jsonEncode(matches);
  }

  Future<String> _execDeviceFilesReadText(Map<String, dynamic> args) async {
    final path = args['path']?.toString().trim() ?? '';
    if (path.isEmpty) return 'Error: path is required.';
    final res = await _deviceHarness.readTextFile(
      path: path,
      maxChars: ((args['max_chars'] as num?)?.toInt() ?? 16000).clamp(
        256,
        64000,
      ),
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceFilesWriteText(Map<String, dynamic> args) async {
    final path = args['path']?.toString().trim() ?? '';
    final content = args['content']?.toString() ?? '';
    if (path.isEmpty) return 'Error: path is required.';
    final res = await _deviceHarness.writeTextFile(
      path: path,
      content: content,
      append: args['append'] == true,
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceCalendarList() async {
    final cals = await _deviceHarness.listCalendars();
    return jsonEncode(cals);
  }

  Future<String> _execDeviceCalendarEvents(Map<String, dynamic> args) async {
    final now = DateTime.now();
    final startMs =
        DeviceHarnessService.parseIsoToEpochMs(
          args['start_iso'] ?? args['start_ms'],
        ) ??
        now.millisecondsSinceEpoch;
    final endMs =
        DeviceHarnessService.parseIsoToEpochMs(
          args['end_iso'] ?? args['end_ms'],
        ) ??
        now.add(const Duration(days: 7)).millisecondsSinceEpoch;
    final events = await _deviceHarness.listCalendarEvents(
      startMs: startMs,
      endMs: endMs,
      limit: ((args['limit'] as num?)?.toInt() ?? 50).clamp(1, 200),
    );
    return jsonEncode(events);
  }

  Future<String> _execDeviceCalendarCreateEvent(
    Map<String, dynamic> args,
  ) async {
    final title = args['title']?.toString().trim() ?? '';
    if (title.isEmpty) return 'Error: title is required.';
    final startMs = DeviceHarnessService.parseIsoToEpochMs(
      args['start_iso'] ?? args['start_ms'],
    );
    if (startMs == null) {
      return 'Error: valid start_iso (ISO-8601) or start_ms is required.';
    }
    final durationMin = (args['duration_minutes'] as num?)?.toInt() ?? 60;
    final endMs =
        DeviceHarnessService.parseIsoToEpochMs(
          args['end_iso'] ?? args['end_ms'],
        ) ??
        (startMs + durationMin * 60 * 1000);
    final created = await _deviceHarness.createCalendarEvent(
      calendarId: (args['calendar_id'] as num?)?.toInt(),
      title: title,
      startMs: startMs,
      endMs: endMs,
      description: args['description']?.toString() ?? '',
      location: args['location']?.toString() ?? '',
      allDay: args['all_day'] == true,
      reminderMinutes: (args['reminder_minutes'] as num?)?.toInt(),
    );
    return jsonEncode(created);
  }

  Future<String> _execDeviceCalendarSearch(Map<String, dynamic> args) async {
    final now = DateTime.now();
    final startMs =
        DeviceHarnessService.parseIsoToEpochMs(
          args['start_iso'] ?? args['start_ms'],
        ) ??
        now.subtract(const Duration(days: 30)).millisecondsSinceEpoch;
    final endMs =
        DeviceHarnessService.parseIsoToEpochMs(
          args['end_iso'] ?? args['end_ms'],
        ) ??
        now.add(const Duration(days: 90)).millisecondsSinceEpoch;
    final events = await _deviceHarness.searchCalendarEvents(
      query: args['query']?.toString() ?? '',
      startMs: startMs,
      endMs: endMs,
      limit: ((args['limit'] as num?)?.toInt() ?? 40).clamp(1, 200),
    );
    return jsonEncode(events);
  }

  Future<String> _execDeviceCalendarFreeSlots(Map<String, dynamic> args) async {
    final now = DateTime.now();
    final startMs =
        DeviceHarnessService.parseIsoToEpochMs(
          args['start_iso'] ?? args['start_ms'],
        ) ??
        now.millisecondsSinceEpoch;
    final endMs =
        DeviceHarnessService.parseIsoToEpochMs(
          args['end_iso'] ?? args['end_ms'],
        ) ??
        now.add(const Duration(days: 5)).millisecondsSinceEpoch;
    final busy = await _deviceHarness.listCalendarEvents(
      startMs: startMs,
      endMs: endMs,
      limit: 200,
    );
    final slots = DeviceHarnessService.computeFreeSlots(
      rangeStart: DateTime.fromMillisecondsSinceEpoch(startMs),
      rangeEnd: DateTime.fromMillisecondsSinceEpoch(endMs),
      busyEvents: busy,
      minDurationMinutes:
          ((args['min_duration_minutes'] as num?)?.toInt() ?? 30).clamp(5, 720),
      dayStartHour: ((args['day_start_hour'] as num?)?.toInt() ?? 8).clamp(
        0,
        23,
      ),
      dayEndHour: ((args['day_end_hour'] as num?)?.toInt() ?? 20).clamp(1, 24),
      limit: ((args['limit'] as num?)?.toInt() ?? 20).clamp(1, 50),
    );
    return jsonEncode(slots);
  }

  Future<String> _execDeviceCalendarUpdateEvent(
    Map<String, dynamic> args,
  ) async {
    final eventId = (args['event_id'] as num?)?.toInt();
    if (eventId == null || eventId <= 0) {
      return 'Error: event_id (integer) is required.';
    }
    final res = await _deviceHarness.updateCalendarEvent(
      eventId: eventId,
      title: args['title']?.toString(),
      startMs: DeviceHarnessService.parseIsoToEpochMs(
        args['start_iso'] ?? args['start_ms'],
      ),
      endMs: DeviceHarnessService.parseIsoToEpochMs(
        args['end_iso'] ?? args['end_ms'],
      ),
      description: args['description']?.toString(),
      location: args['location']?.toString(),
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceCalendarDeleteEvent(
    Map<String, dynamic> args,
  ) async {
    final eventId = (args['event_id'] as num?)?.toInt();
    if (eventId == null || eventId <= 0) {
      return 'Error: event_id (integer) is required.';
    }
    final res = await _deviceHarness.deleteCalendarEvent(eventId: eventId);
    return jsonEncode(res);
  }

  Future<String> _execDeviceContactsSearch(Map<String, dynamic> args) async {
    final contacts = await _deviceHarness.searchContacts(
      query: args['query']?.toString() ?? '',
      limit: ((args['limit'] as num?)?.toInt() ?? 25).clamp(1, 100),
    );
    return jsonEncode(contacts);
  }

  Future<String> _execDeviceContactsUpsert(Map<String, dynamic> args) async {
    final contactId = (args['contact_id'] as num?)?.toInt();
    final displayName = args['display_name']?.toString().trim() ?? '';
    if (contactId == null && displayName.isEmpty) {
      return 'Error: display_name is required when creating a new contact.';
    }
    final res = await _deviceHarness.upsertContact(
      contactId: contactId,
      displayName: displayName,
      phone: args['phone']?.toString(),
      email: args['email']?.toString(),
      organization: args['organization']?.toString(),
      note: args['note']?.toString(),
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceLocationCurrent() async {
    final res = await _deviceHarness.getCurrentLocation();
    return jsonEncode(res);
  }

  Future<String> _execDeviceClipboardRead() async {
    final res = await _deviceHarness.readClipboard();
    return jsonEncode(res);
  }

  Future<String> _execDeviceClipboardWrite(Map<String, dynamic> args) async {
    final text = args['text']?.toString() ?? '';
    if (text.isEmpty) return 'Error: text is required.';
    final res = await _deviceHarness.writeClipboard(text);
    return jsonEncode(res);
  }

  Future<String> _execDeviceSetAlarm(Map<String, dynamic> args) async {
    final hour = (args['hour'] as num?)?.toInt();
    final minutes = (args['minutes'] as num?)?.toInt();
    if (hour == null ||
        hour < 0 ||
        hour > 23 ||
        minutes == null ||
        minutes < 0 ||
        minutes > 59) {
      return 'Error: valid hour (0-23) and minutes (0-59) are required.';
    }
    final rawDays = args['days'];
    final days = rawDays is List
        ? [
            for (final d in rawDays)
              if (d is num) d.toInt(),
          ]
        : null;
    final res = await _deviceHarness.setAlarm(
      hour: hour,
      minutes: minutes,
      message: args['message']?.toString() ?? 'Alarme Noklyr',
      days: days,
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceSetTimer(Map<String, dynamic> args) async {
    final seconds = (args['seconds'] as num?)?.toInt() ?? 0;
    if (seconds <= 0) return 'Error: seconds > 0 is required.';
    final res = await _deviceHarness.setTimer(
      seconds: seconds,
      message: args['message']?.toString() ?? 'Minuteur Noklyr',
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceSetFlashlight(Map<String, dynamic> args) async {
    final enabled = args['enabled'] == true;
    final res = await _deviceHarness.setFlashlight(enabled);
    return jsonEncode(res);
  }

  Future<String> _execDeviceSetVolume(Map<String, dynamic> args) async {
    final stream = args['stream']?.toString().trim().toLowerCase() ?? 'media';
    final percent = ((args['percent'] as num?)?.toInt() ?? 50).clamp(0, 100);
    final res = await _deviceHarness.setVolume(
      stream: stream,
      percent: percent,
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceOpenAction(Map<String, dynamic> args) async {
    final kind = args['kind']?.toString().trim().toLowerCase() ?? '';
    final target = args['target']?.toString().trim() ?? '';
    if (kind.isEmpty || target.isEmpty) {
      return 'Error: kind and target are required.';
    }
    final res = await _deviceHarness.openAction(
      kind: kind,
      target: target,
      subject: args['subject']?.toString() ?? '',
      body: args['body']?.toString() ?? '',
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceVisionOcr(Map<String, dynamic> args) async {
    final path = args['path']?.toString().trim() ?? '';
    if (path.isEmpty) return 'Error: path is required.';
    final res = await _deviceHarness.visionOcr(
      path: path,
      script: args['script']?.toString() ?? 'latin',
    );
    return jsonEncode(res);
  }

  Future<String> _execDeviceVisionScanQr(Map<String, dynamic> args) async {
    final path = args['path']?.toString().trim() ?? '';
    if (path.isEmpty) return 'Error: path is required.';
    final res = await _deviceHarness.visionScanQr(path: path);
    return jsonEncode(res);
  }

  Future<String> _execDeviceVisionExtractEntities(
    Map<String, dynamic> args,
  ) async {
    final text = args['text']?.toString() ?? '';
    if (text.trim().isEmpty) return '[]';
    final res = await _deviceHarness.visionExtractEntities(text: text);
    return jsonEncode(res);
  }

  Future<String> _execDeviceVisionGenerateQr(Map<String, dynamic> args) async {
    final content = args['content']?.toString().trim() ?? '';
    if (content.isEmpty) return 'Error: content is required.';
    final res = await _deviceHarness.visionGenerateQr(
      content: content,
      size: ((args['size'] as num?)?.toInt() ?? 512).clamp(128, 1024),
      outputPath: args['output_path']?.toString(),
    );
    return jsonEncode(res);
  }

  static const _confirmDeviceTools = <String>{
    'device_files_write_text',
    'device_calendar_create_event',
    'device_calendar_update_event',
    'device_calendar_delete_event',
    'device_contacts_upsert',
    'device_clipboard_write',
    'device_set_alarm',
    'device_set_timer',
    'device_set_flashlight',
    'device_set_volume',
    'device_open_action',
    'device_vision_generate_qr',
  };

  static const _deviceToolDomain = <String, DeviceHarnessDomain>{
    'device_audit_overview': DeviceHarnessDomain.audit,
    'device_files_roots': DeviceHarnessDomain.files,
    'device_files_list': DeviceHarnessDomain.files,
    'device_files_search': DeviceHarnessDomain.files,
    'device_files_read_text': DeviceHarnessDomain.files,
    'device_files_write_text': DeviceHarnessDomain.files,
    'device_calendar_list': DeviceHarnessDomain.calendar,
    'device_calendar_events': DeviceHarnessDomain.calendar,
    'device_calendar_search': DeviceHarnessDomain.calendar,
    'device_calendar_free_slots': DeviceHarnessDomain.calendar,
    'device_calendar_create_event': DeviceHarnessDomain.calendar,
    'device_calendar_update_event': DeviceHarnessDomain.calendar,
    'device_calendar_delete_event': DeviceHarnessDomain.calendar,
    'device_contacts_search': DeviceHarnessDomain.contacts,
    'device_contacts_upsert': DeviceHarnessDomain.contacts,
    'device_location_current': DeviceHarnessDomain.location,
    'device_clipboard_read': DeviceHarnessDomain.system,
    'device_clipboard_write': DeviceHarnessDomain.system,
    'device_set_alarm': DeviceHarnessDomain.system,
    'device_set_timer': DeviceHarnessDomain.system,
    'device_set_flashlight': DeviceHarnessDomain.system,
    'device_set_volume': DeviceHarnessDomain.system,
    'device_open_action': DeviceHarnessDomain.system,
    'device_vision_ocr': DeviceHarnessDomain.vision,
    'device_vision_scan_qr': DeviceHarnessDomain.vision,
    'device_vision_extract_entities': DeviceHarnessDomain.vision,
    'device_vision_generate_qr': DeviceHarnessDomain.vision,
  };

  static const _deviceToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'device_audit_overview',
      description: 'Audit this Android phone locally: OS & security patch level, battery, RAM, storage quota + authorized SAF folders, active Wi-Fi/Cellular/VPN network transports, and granted Noklyr permissions.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_files_roots',
      description: 'List user-authorized SAF storage directories (with label, uri, writable flag) available for reading and writing files.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_files_list',
      description: 'List authorized SAF roots (path="") or files and subdirectories inside an authorized SAF directory (e.g. "Documents" or "Download/notes").',
      inputSchema: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'max_entries': {'type': 'integer'},
        },
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_files_search',
      description: 'Search files across authorized SAF folders by filename substring, extension (e.g. "pdf", "md", "log"), or minimum size in bytes.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'root_path': {'type': 'string'},
          'query': {'type': 'string'},
          'extension': {'type': 'string'},
          'min_size_bytes': {'type': 'integer'},
          'limit': {'type': 'integer'},
        },
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_files_read_text',
      description:
          'Read a text/config/log file inside an authorized SAF folder.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'max_chars': {'type': 'integer'},
        },
        'required': ['path'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_files_write_text',
      description: 'Create, overwrite, or append text into a file inside phone user storage (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'content': {'type': 'string'},
          'append': {'type': 'boolean'},
        },
        'required': ['path', 'content'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_calendar_list',
      description: 'List local & synced Android calendars on this phone.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_calendar_events',
      description: 'List Android calendar events between start_iso and end_iso (defaults to next 7 days).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'start_iso': {'type': 'string'},
          'end_iso': {'type': 'string'},
          'limit': {'type': 'integer'},
        },
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_calendar_create_event',
      description: 'Create an event directly in the user Android Calendar via CalendarContract (requires approval). Accepts ISO-8601 start_iso (e.g. "2026-12-05T14:00:00") and optional duration_minutes or end_iso.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'title': {'type': 'string'},
          'start_iso': {'type': 'string'},
          'end_iso': {'type': 'string'},
          'duration_minutes': {'type': 'integer'},
          'description': {'type': 'string'},
          'location': {'type': 'string'},
          'all_day': {'type': 'boolean'},
          'calendar_id': {'type': 'integer'},
          'reminder_minutes': {'type': 'integer'},
        },
        'required': ['title', 'start_iso'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_calendar_search',
      description: 'Search Android calendar events by keyword in title, description, or location over a date range (defaults -30d to +90d).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
          'start_iso': {'type': 'string'},
          'end_iso': {'type': 'string'},
          'limit': {'type': 'integer'},
        },
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_calendar_free_slots',
      description: 'Compute free availability slots between start_iso and end_iso inside daily hours (day_start_hour..day_end_hour) avoiding busy events.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'start_iso': {'type': 'string'},
          'end_iso': {'type': 'string'},
          'min_duration_minutes': {'type': 'integer'},
          'day_start_hour': {'type': 'integer'},
          'day_end_hour': {'type': 'integer'},
          'limit': {'type': 'integer'},
        },
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_calendar_update_event',
      description: 'Update an existing Android Calendar event by event_id (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'event_id': {'type': 'integer'},
          'title': {'type': 'string'},
          'start_iso': {'type': 'string'},
          'end_iso': {'type': 'string'},
          'description': {'type': 'string'},
          'location': {'type': 'string'},
        },
        'required': ['event_id'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_calendar_delete_event',
      description:
          'Delete an Android Calendar event by event_id (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'event_id': {'type': 'integer'},
        },
        'required': ['event_id'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_contacts_search',
      description: 'Search phone contacts via ContactsContract by name, phone number, email, organization, or note.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
          'limit': {'type': 'integer'},
        },
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_contacts_upsert',
      description: 'Create a new phone contact or append phone/email/note details to an existing contact_id (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'contact_id': {'type': 'integer'},
          'display_name': {'type': 'string'},
          'phone': {'type': 'string'},
          'email': {'type': 'string'},
          'organization': {'type': 'string'},
          'note': {'type': 'string'},
        },
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_location_current',
      description: 'Read the current foreground GPS/network phone location plus reverse-geocoded street address, city, postal code, and country.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_clipboard_read',
      description: 'Read the current text in the Android clipboard (works when Noklyr is in the foreground).',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_clipboard_write',
      description: 'Copy text into the Android clipboard (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
        },
        'required': ['text'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_set_alarm',
      description: 'Configure an Android Clock alarm at hour (0-23) and minutes (0-59) via AlarmClock intent (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'hour': {'type': 'integer'},
          'minutes': {'type': 'integer'},
          'message': {'type': 'string'},
          'days': {
            'type': 'array',
            'items': {'type': 'integer'},
          },
        },
        'required': ['hour', 'minutes'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_set_timer',
      description: 'Start an Android Clock countdown timer for seconds > 0 (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'seconds': {'type': 'integer'},
          'message': {'type': 'string'},
        },
        'required': ['seconds'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_set_flashlight',
      description: 'Turn the phone back camera flashlight / torch on or off (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'enabled': {'type': 'boolean'},
        },
        'required': ['enabled'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_set_volume',
      description: 'Set an Android audio stream volume (media, ring, alarm, notification) to percent 0-100 (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'stream': {
            'type': 'string',
            'enum': ['media', 'ring', 'alarm', 'notification'],
          },
          'percent': {'type': 'integer'},
        },
        'required': ['stream', 'percent'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_open_action',
      description: 'Open a user-facing Android system action intent (requires approval): maps ("geo:0,0?q="), dial, sms draft, email draft, whatsapp message link, or http(s) url.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'kind': {
            'type': 'string',
            'enum': ['maps', 'url', 'dial', 'sms', 'email', 'whatsapp'],
          },
          'target': {'type': 'string'},
          'subject': {'type': 'string'},
          'body': {'type': 'string'},
        },
        'required': ['kind', 'target'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_vision_ocr',
      description: 'Extract text on-device using ML Kit OCR from an image inside an authorized SAF folder or app cache (scripts: latin, japanese, chinese, korean).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'script': {
            'type': 'string',
            'enum': ['latin', 'japanese', 'chinese', 'korean'],
          },
        },
        'required': ['path'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_vision_scan_qr',
      description: 'Scan QR codes and barcodes on-device from an image inside an authorized SAF folder or app cache.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
        },
        'required': ['path'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_vision_extract_entities',
      description: 'Extract structured entities (dates/times, URLs, emails, phone numbers, addresses, IBANs, money) on-device using ML Kit NLP.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
        },
        'required': ['text'],
      },
      source: HarnessToolSource.localDevice,
    ),
    HarnessToolDefinition(
      name: 'device_vision_generate_qr',
      description: 'Generate a QR code PNG locally and save it to output_path (SAF path) or app cache (requires approval).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'content': {'type': 'string'},
          'size': {'type': 'integer'},
          'output_path': {'type': 'string'},
        },
        'required': ['content'],
      },
      source: HarnessToolSource.localDevice,
    ),
  ];

  // ---------------------------------------------------------------------------
  // AI Mini-Games & Interactive Mini-Apps Tool Suite
  // ---------------------------------------------------------------------------

  Future<String> _execListMiniGames() async {
    final repo = miniGamesRepository;
    if (repo == null) return '[]';
    await repo.ensureStarterGames();
    final games = await repo.listGames();
    final matchCounts = await repo.countMatchesByGame();
    final artifactStats = await repo.countArtifactsByGame();
    return jsonEncode([
      for (final g in games)
        {
          'id': g.id,
          'title': g.title,
          'category': g.category,
          'description': g.description,
          'high_score': g.highScore,
          'has_config':
              g.configJson.trim().isNotEmpty && g.configJson.trim() != '{}',
          'matches_count': matchCounts[g.id] ?? 0,
          'artifacts_count': artifactStats[g.id]?.count ?? 0,
          'artifacts_bytes': artifactStats[g.id]?.totalBytes ?? 0,
          'created_by': g.createdBy,
        },
    ]);
  }

  String? _normalizeJsonObjectArg(Object? raw, {required String fieldName}) {
    if (raw == null) return null;
    if (raw is Map) return jsonEncode(raw);
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return '{}';
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) return jsonEncode(decoded);
      } catch (_) {}
    }
    throw FormatException('$fieldName must be a valid JSON object.');
  }

  Future<String> _execReadMiniGame(Map<String, dynamic> args) async {
    final repo = miniGamesRepository;
    if (repo == null) return 'Error: MiniGames repository unavailable.';
    final ref = args['id_or_title']?.toString().trim() ?? '';
    if (ref.isEmpty) return 'Error: id_or_title is required.';
    final existing = await repo.findByIdOrTitle(ref);
    if (existing == null) return 'Error: Mini-game "$ref" not found.';

    final allLines = existing.htmlCode.split('\n');
    final totalLines = allLines.length;
    final includeHtml = args['include_html'] != false;
    final includeMatches = args['include_matches'] == true;
    final includeArtifacts = args['include_artifacts'] != false;
    final rawStart = (args['start_line'] as num?)?.toInt();
    final rawEnd = (args['end_line'] as num?)?.toInt();
    final searchQuery = args['search']?.toString() ?? '';

    int startLine = (rawStart ?? 1).clamp(1, totalLines);
    int endLine = (rawEnd ?? totalLines).clamp(startLine, totalLines);
    final htmlSlice = includeHtml
        ? allLines.sublist(startLine - 1, endLine).join('\n')
        : null;

    List<Map<String, dynamic>>? searchHits;
    if (searchQuery.isNotEmpty) {
      final lower = searchQuery.toLowerCase();
      searchHits = [];
      for (var i = 0; i < totalLines && searchHits.length < 30; i++) {
        if (allLines[i].toLowerCase().contains(lower)) {
          final line = allLines[i].trimRight();
          searchHits.add({
            'line': i + 1,
            'text': line.length > 200 ? '${line.substring(0, 200)}…' : line,
          });
        }
      }
    }

    final matches = includeMatches ? await repo.listMatches(existing.id) : null;
    final matchesCount = matches != null
        ? matches.length
        : (await repo.countMatchesByGame())[existing.id] ?? 0;
    final artifacts = await repo.listArtifacts(existing.id);
    final artifactsBytes = artifacts.fold<int>(0, (s, a) => s + a.sizeBytes);

    return jsonEncode({
      'id': existing.id,
      'title': existing.title,
      'description': existing.description,
      'category': existing.category,
      'high_score': existing.highScore,
      'config_json': existing.configJson,
      'state_json': existing.stateJson,
      'matches_count': matchesCount,
      if (matches != null)
        'matches': [for (final m in matches) m.toBridgeMap(includeState: false)],
      'artifacts_count': artifacts.length,
      'artifacts_bytes': artifactsBytes,
      if (includeArtifacts && artifacts.isNotEmpty)
        'artifacts': [for (final a in artifacts) a.toMetaMap()],
      'total_lines': totalLines,
      'total_chars': existing.htmlCode.length,
      if (includeHtml) ...{
        'start_line': startLine,
        'end_line': endLine,
        'html_code': htmlSlice,
        if ((htmlSlice?.length ?? 0) > 3800)
          'hint':
              'HTML slice exceeds 3800 chars; pass start_line/end_line (e.g. 1..80) or search to read large games cleanly without truncation.',
      },
      'search_hits': ?searchHits,
    });
  }

  Future<String> _execCreateMiniGame(Map<String, dynamic> args) async {
    final repo = miniGamesRepository;
    if (repo == null) return 'Error: MiniGames repository unavailable.';
    final title = args['title']?.toString().trim() ?? '';
    final rawHtml = args['html_code']?.toString().trim() ?? '';
    final category = args['category']?.toString().trim() ?? 'game';
    if (title.isEmpty || rawHtml.isEmpty) {
      return 'Error: title and html_code are required.';
    }
    final configJson =
        _normalizeJsonObjectArg(args['config_json'], fieldName: 'config_json') ??
        '{}';
    final stateJson =
        _normalizeJsonObjectArg(args['state_json'], fieldName: 'state_json') ??
        '{}';
    final extracted = MiniGameValidator.extractHtml(rawHtml) ?? rawHtml;
    final report = MiniGameValidator.validateAndRepair(
      extracted,
      category: category,
    );
    final created = await repo.createGame(
      title: title,
      description: args['description']?.toString().trim() ?? 'AI Mini-Game',
      category: category,
      htmlCode: report.repairedHtml,
      configJson: configJson,
      stateJson: stateJson,
      createdBy: 'Agent',
    );

    final rawArtifacts = args['artifacts'];
    final savedArtifacts = <AppArtifact>[];
    if (rawArtifacts is List) {
      for (final item in rawArtifacts) {
        if (item is! Map) continue;
        final aName = item['name']?.toString() ?? '';
        final aContent = item['content']?.toString() ?? '';
        if (aName.trim().isEmpty) continue;
        savedArtifacts.add(
          await repo.upsertArtifact(
            gameId: created.id,
            name: aName,
            content: aContent,
            title: item['title']?.toString(),
            description: item['description']?.toString(),
            mimeType: item['mime_type']?.toString(),
            isBase64: item['is_base64'] is bool
                ? item['is_base64'] as bool
                : null,
          ),
        );
      }
    }

    final globalArtifacts = await repo.listGlobalArtifacts();
    final bundle = MiniGameArtifactBundler.bundle(
      created.htmlCode,
      savedArtifacts,
      globalArtifacts: globalArtifacts,
    );

    return jsonEncode({
      'status': 'created',
      'id': created.id,
      'title': created.title,
      'category': created.category,
      'valid': report.valid,
      'artifacts_count': savedArtifacts.length,
      if (bundle.includedGlobalCount > 0)
        'included_global_artifacts': bundle.includedGlobalCount,
      if (savedArtifacts.isNotEmpty)
        'artifacts': [for (final a in savedArtifacts) a.toMetaMap()],
      'estimated_bundle_bytes': bundle.totalBytes,
      if (bundle.missingReferences.isNotEmpty)
        'missing_artifact_refs': bundle.missingReferences,
      if (report.missingItems.isNotEmpty) 'missing_items': report.missingItems,
      if (report.warnings.isNotEmpty) 'warnings': report.warnings,
      'note': 'Available in Cockpit -> Mini-Tools -> Mini-Games & Apps',
    });
  }

  List<({String search, String replace, bool replaceAll})> _parseSearchReplaceEdits(
    Map<String, dynamic> args,
  ) {
    final edits = <({String search, String replace, bool replaceAll})>[];
    final rawEdits = args['edits'];
    if (rawEdits is List) {
      for (final item in rawEdits) {
        if (item is! Map) continue;
        edits.add((
          search: item['search']?.toString() ?? '',
          replace: item['replace']?.toString() ?? '',
          replaceAll: item['replace_all'] == true,
        ));
      }
    } else if (args['search'] != null || args['replace'] != null) {
      edits.add((
        search: args['search']?.toString() ?? '',
        replace: args['replace']?.toString() ?? '',
        replaceAll: args['replace_all'] == true,
      ));
    }
    return edits;
  }

  ({String? patched, String? error}) _applySearchReplaceEdits({
    required String source,
    required List<({String search, String replace, bool replaceAll})> edits,
    required String targetLabel,
    required String readHintTool,
  }) {
    var working = source;
    for (var i = 0; i < edits.length; i++) {
      final e = edits[i];
      if (e.search.isEmpty) {
        return (
          patched: null,
          error: 'Error: Edit #${i + 1} has empty "search" string.',
        );
      }
      final occurrences = _countOccurrences(working, e.search);
      if (occurrences == 0) {
        return (
          patched: null,
          error:
              'Error: Edit #${i + 1} search text not found in "$targetLabel". Call $readHintTool first to inspect current content.',
        );
      }
      if (occurrences > 1 && !e.replaceAll) {
        return (
          patched: null,
          error:
              'Error: Edit #${i + 1} matched $occurrences occurrences in "$targetLabel". Include more surrounding context or pass replace_all: true.',
        );
      }
      working = e.replaceAll
          ? working.replaceAll(e.search, e.replace)
          : working.replaceFirst(e.search, e.replace);
    }
    return (patched: working, error: null);
  }

  Future<String> _execPatchMiniGame(Map<String, dynamic> args) async {
    final repo = miniGamesRepository;
    if (repo == null) return 'Error: MiniGames repository unavailable.';
    final ref = args['id_or_title']?.toString().trim() ?? '';
    if (ref.isEmpty) return 'Error: id_or_title is required.';
    final existing = await repo.findByIdOrTitle(ref);
    if (existing == null) return 'Error: Mini-game "$ref" not found.';

    final configJson = _normalizeJsonObjectArg(
      args['config_json'],
      fieldName: 'config_json',
    );
    final stateJson = _normalizeJsonObjectArg(
      args['state_json'],
      fieldName: 'state_json',
    );
    final nextTitle = args['title']?.toString().trim();
    final nextDesc = args['description']?.toString().trim();
    final edits = _parseSearchReplaceEdits(args);

    final hasMetadataChange =
        (nextTitle != null && nextTitle.isNotEmpty) ||
        (nextDesc != null && nextDesc.isNotEmpty) ||
        configJson != null ||
        stateJson != null;
    if (edits.isEmpty && !hasMetadataChange) {
      return 'Error: Provide edits ([{search, replace}]), search/replace, metadata, or config_json.';
    }

    var workingHtml = existing.htmlCode;
    if (edits.isNotEmpty) {
      final applied = _applySearchReplaceEdits(
        source: workingHtml,
        edits: edits,
        targetLabel: existing.title,
        readHintTool: 'noklyr_read_minigame',
      );
      if (applied.error != null) return applied.error!;
      workingHtml = applied.patched!;
    }

    MiniGameValidationReport? report;
    if (edits.isNotEmpty) {
      report = MiniGameValidator.validateAndRepair(
        workingHtml,
        category: existing.category,
      );
      workingHtml = report.repairedHtml;
    }

    final updated = await repo.updateGame(
      existing.copyWith(
        title: (nextTitle != null && nextTitle.isNotEmpty) ? nextTitle : null,
        description: (nextDesc != null && nextDesc.isNotEmpty)
            ? nextDesc
            : null,
        htmlCode: workingHtml,
        configJson: configJson,
        stateJson: stateJson,
      ),
    );
    return jsonEncode({
      'status': 'patched',
      'id': updated.id,
      'title': updated.title,
      'applied_edits': edits.length,
      'total_lines': updated.htmlCode.split('\n').length,
      'total_chars': updated.htmlCode.length,
      if (report != null) 'valid': report.valid,
      if (report != null && report.missingItems.isNotEmpty)
        'missing_items': report.missingItems,
      if (report != null && report.warnings.isNotEmpty)
        'warnings': report.warnings,
    });
  }

  static int _countOccurrences(String text, String pattern) {
    var count = 0;
    var index = 0;
    while (true) {
      final found = text.indexOf(pattern, index);
      if (found == -1) return count;
      count++;
      index = found + pattern.length;
    }
  }

  Future<String> _execUpdateMiniGame(Map<String, dynamic> args) async {
    final repo = miniGamesRepository;
    if (repo == null) return 'Error: MiniGames repository unavailable.';
    final ref = args['id_or_title']?.toString().trim() ?? '';
    if (ref.isEmpty) return 'Error: id_or_title is required.';
    final existing = await repo.findByIdOrTitle(ref);
    if (existing == null) return 'Error: Mini-game "$ref" not found.';
    final rawHtml = args['html_code']?.toString();
    MiniGameValidationReport? report;
    String nextHtml = existing.htmlCode;
    if (rawHtml != null && rawHtml.trim().isNotEmpty) {
      final extracted = MiniGameValidator.extractHtml(rawHtml) ?? rawHtml;
      report = MiniGameValidator.validateAndRepair(
        extracted,
        category: existing.category,
      );
      nextHtml = report.repairedHtml;
    }
    final configJson = _normalizeJsonObjectArg(
      args['config_json'],
      fieldName: 'config_json',
    );
    final stateJson = _normalizeJsonObjectArg(
      args['state_json'],
      fieldName: 'state_json',
    );
    final updated = await repo.updateGame(
      existing.copyWith(
        title: args['title']?.toString().trim(),
        description: args['description']?.toString().trim(),
        htmlCode: nextHtml,
        configJson: configJson,
        stateJson: stateJson,
      ),
    );
    return jsonEncode({
      'status': 'updated',
      'id': updated.id,
      'title': updated.title,
      if (report != null) 'valid': report.valid,
      if (report != null && report.missingItems.isNotEmpty)
        'missing_items': report.missingItems,
      if (report != null && report.warnings.isNotEmpty)
        'warnings': report.warnings,
    });
  }

  Future<String> _execDeleteMiniGame(Map<String, dynamic> args) async {
    final repo = miniGamesRepository;
    if (repo == null) return 'Error: MiniGames repository unavailable.';
    final ref = args['id_or_title']?.toString().trim() ?? '';
    if (ref.isEmpty) return 'Error: id_or_title is required.';
    await repo.deleteGame(ref);
    return jsonEncode({'status': 'deleted', 'ref': ref});
  }

  Future<String> _execMiniGameMatches(Map<String, dynamic> args) async {
    final repo = miniGamesRepository;
    if (repo == null) return 'Error: MiniGames repository unavailable.';
    final ref = args['id_or_title']?.toString().trim() ?? '';
    final action = args['action']?.toString().trim().toLowerCase() ?? 'list';
    if (ref.isEmpty) return 'Error: id_or_title is required.';
    final game = await repo.findByIdOrTitle(ref);
    if (game == null) return 'Error: Mini-game "$ref" not found.';

    Future<MiniGameMatch?> resolveMatch() async {
      final matchId = args['match_id']?.toString().trim() ?? '';
      if (matchId.isNotEmpty) {
        final byId = await repo.getMatch(matchId);
        if (byId != null && byId.gameId == game.id) return byId;
      }
      final name = args['name']?.toString().trim().toLowerCase() ?? '';
      if (name.isEmpty) return null;
      final list = await repo.listMatches(game.id);
      return list.where((m) => m.name.toLowerCase() == name).firstOrNull;
    }

    switch (action) {
      case 'list':
        final list = await repo.listMatches(game.id);
        return jsonEncode([
          for (final m in list) m.toBridgeMap(includeState: false),
        ]);
      case 'read':
        final found = await resolveMatch();
        if (found == null) return 'Error: Match not found.';
        return jsonEncode(found.toBridgeMap());
      case 'create':
        final cfg =
            _normalizeJsonObjectArg(
              args['config_json'],
              fieldName: 'config_json',
            ) ??
            game.configJson;
        final state =
            _normalizeJsonObjectArg(
              args['state_json'],
              fieldName: 'state_json',
            ) ??
            '{}';
        final existing = await repo.listMatches(game.id);
        final name = args['name']?.toString().trim() ?? '';
        final created = await repo.createMatch(
          gameId: game.id,
          name: name.isEmpty ? 'Partie ${existing.length + 1}' : name,
          status: args['status']?.toString().trim() ?? 'active',
          configJson: cfg,
          stateJson: state,
          summary: args['summary']?.toString() ?? '',
          score: (args['score'] as num?)?.toInt() ?? 0,
        );
        return jsonEncode({'status': 'created', 'match': created.toBridgeMap()});
      case 'update':
        final found = await resolveMatch();
        if (found == null) return 'Error: Match not found (specify match_id).';
        final cfg = _normalizeJsonObjectArg(
          args['config_json'],
          fieldName: 'config_json',
        );
        final state = _normalizeJsonObjectArg(
          args['state_json'],
          fieldName: 'state_json',
        );
        final nextName = args['name']?.toString().trim();
        final nextStatus = args['status']?.toString().trim();
        final updated = await repo.updateMatch(
          found.copyWith(
            name: (nextName != null && nextName.isNotEmpty) ? nextName : null,
            status: (nextStatus != null && nextStatus.isNotEmpty)
                ? nextStatus
                : null,
            configJson: cfg,
            stateJson: state,
            summary: args['summary']?.toString(),
            score: (args['score'] as num?)?.toInt(),
          ),
        );
        return jsonEncode({'status': 'updated', 'match': updated.toBridgeMap()});
      case 'delete':
        final found = await resolveMatch();
        if (found == null) return 'Error: Match not found (specify match_id).';
        await repo.deleteMatch(found.id);
        return jsonEncode({'status': 'deleted', 'match_id': found.id});
      default:
        return 'Error: Unsupported action "$action". Expected list, read, create, update, or delete.';
    }
  }

  String _formatArtifactReadResponse(
    AppArtifact found,
    Map<String, dynamic> args,
  ) {
    if (found.isBase64) {
      final includeB64 = args['include_content'] == true;
      return jsonEncode({
        ...found.toMetaMap(),
        if (includeB64) 'content': readArtifactBase64Sync(found),
        if (!includeB64)
          'note':
              'Binary file artifact (${found.mimeType}, ${found.sizeBytes} bytes). Pass include_content: true if you need base64.',
      });
    }
    final lines = found.content.split('\n');
    final totalLines = lines.length;
    final rawStart = (args['start_line'] as num?)?.toInt();
    final rawEnd = (args['end_line'] as num?)?.toInt();
    final startLine = (rawStart ?? 1).clamp(1, totalLines);
    final endLine = (rawEnd ?? totalLines).clamp(startLine, totalLines);
    return jsonEncode({
      ...found.toMetaMap(),
      'total_lines': totalLines,
      'start_line': startLine,
      'end_line': endLine,
      'content': lines.sublist(startLine - 1, endLine).join('\n'),
    });
  }

  Future<String> _resolveArtifactScopeId(
    ArtifactScope scope,
    Map<String, dynamic> args,
  ) async {
    if (scope == ArtifactScope.global) return '';
    final rawId =
        (args['scope_id'] ?? args['id_or_title'])?.toString().trim() ?? '';
    if (rawId.isEmpty) return '';
    if (scope == ArtifactScope.game && miniGamesRepository != null) {
      final game = await miniGamesRepository!.findByIdOrTitle(rawId);
      if (game != null) return game.id;
    }
    if (scope == ArtifactScope.project && cockpitRepository != null) {
      final projects = await cockpitRepository!.listProjects();
      final lower = rawId.toLowerCase();
      for (final p in projects) {
        if (p.id == rawId || p.name.toLowerCase() == lower) return p.id;
      }
    }
    return rawId;
  }

  Future<String> _execAppArtifacts(Map<String, dynamic> args) async {
    final repo = _artifactsRepo;
    if (repo == null) return 'Error: Artifacts repository unavailable.';
    final action = args['action']?.toString().trim().toLowerCase() ?? 'list';
    final rawScope = args['scope']?.toString();
    final scope = ArtifactScope.fromName(rawScope);
    final scopeId = await _resolveArtifactScopeId(scope, args);

    switch (action) {
      case 'list':
        final allScopes = args['all_scopes'] == true;
        final query = args['query']?.toString();
        final list = await repo.listAll(
          scope: allScopes ? null : scope,
          scopeId: scopeId.isEmpty ? null : scopeId,
          query: query,
        );
        final totalBytes = list.fold<int>(0, (s, a) => s + a.sizeBytes);
        return jsonEncode({
          'scope': allScopes ? 'all' : scope.name,
          if (scopeId.isNotEmpty) 'scope_id': scopeId,
          'artifacts_count': list.length,
          'total_bytes': totalBytes,
          'artifacts': [for (final a in list) a.toMetaMap()],
        });
      case 'read':
        final rawId = args['id']?.toString().trim() ?? '';
        AppArtifact? found;
        if (rawId.isNotEmpty) {
          found = await repo.getById(rawId);
        } else {
          final rawName = args['name']?.toString() ?? '';
          if (rawName.trim().isEmpty) {
            return 'Error: name or id is required.';
          }
          if (scope != ArtifactScope.global && scopeId.isEmpty) {
            return 'Error: scope_id is required for scope "${scope.name}".';
          }
          found = await repo.getArtifact(
            scope: scope,
            scopeId: scopeId,
            name: rawName,
          );
        }
        if (found == null) return 'Error: Artifact not found.';
        return _formatArtifactReadResponse(found, args);
      case 'upsert':
      case 'write':
        final rawName = args['name']?.toString() ?? '';
        final content = args['content']?.toString() ?? '';
        if (rawName.trim().isEmpty) return 'Error: name is required.';
        if (scope != ArtifactScope.global && scopeId.isEmpty) {
          return 'Error: scope_id is required for scope "${scope.name}".';
        }
        final saved = await repo.upsertArtifact(
          scope: scope,
          scopeId: scopeId,
          name: rawName,
          content: content,
          title: args['title']?.toString(),
          description: args['description']?.toString(),
          mimeType: args['mime_type']?.toString(),
          isBase64: args['is_base64'] is bool ? args['is_base64'] as bool : null,
        );
        return jsonEncode({
          'status': 'upserted',
          'artifact': saved.toMetaMap(),
        });
      case 'patch':
        final rawId = args['id']?.toString().trim() ?? '';
        AppArtifact? found;
        if (rawId.isNotEmpty) {
          found = await repo.getById(rawId);
        } else {
          final rawName = args['name']?.toString() ?? '';
          if (rawName.trim().isEmpty) {
            return 'Error: name or id is required.';
          }
          if (scope != ArtifactScope.global && scopeId.isEmpty) {
            return 'Error: scope_id is required for scope "${scope.name}".';
          }
          found = await repo.getArtifact(
            scope: scope,
            scopeId: scopeId,
            name: rawName,
          );
        }
        if (found == null) return 'Error: Artifact not found.';
        if (found.isBase64) {
          return 'Error: Binary base64 artifact "${found.name}" cannot be text-patched; use upsert.';
        }
        final edits = _parseSearchReplaceEdits(args);
        final nextTitle = args['title']?.toString();
        final nextDescription = args['description']?.toString();
        if (edits.isEmpty && nextTitle == null && nextDescription == null) {
          return 'Error: Provide edits ([{search, replace}]), search/replace, title, or description.';
        }
        var nextContent = found.content;
        if (edits.isNotEmpty) {
          final applied = _applySearchReplaceEdits(
            source: found.content,
            edits: edits,
            targetLabel: found.name,
            readHintTool: 'noklyr_artifacts (action: "read")',
          );
          if (applied.error != null) return applied.error!;
          nextContent = applied.patched!;
        }
        final saved = await repo.upsertArtifact(
          scope: found.scope,
          scopeId: found.scopeId,
          name: found.name,
          content: nextContent,
          title: nextTitle ?? found.title,
          description: nextDescription ?? found.description,
          mimeType: found.mimeType,
          isBase64: false,
        );
        return jsonEncode({
          'status': 'patched',
          'applied_edits': edits.length,
          'artifact': saved.toMetaMap(),
        });
      case 'delete':
        final rawId = args['id']?.toString().trim() ?? '';
        if (rawId.isNotEmpty) {
          final deleted = await repo.deleteById(rawId);
          if (!deleted) return 'Error: Artifact "$rawId" not found.';
          return jsonEncode({'status': 'deleted', 'id': rawId});
        }
        final rawName = args['name']?.toString() ?? '';
        if (rawName.trim().isEmpty) return 'Error: name or id is required.';
        if (scope != ArtifactScope.global && scopeId.isEmpty) {
          return 'Error: scope_id is required for scope "${scope.name}".';
        }
        final deleted = await repo.deleteArtifact(
          scope: scope,
          scopeId: scopeId,
          name: rawName,
        );
        if (!deleted) return 'Error: Artifact "$rawName" not found.';
        return jsonEncode({
          'status': 'deleted',
          'scope': scope.name,
          'name': rawName,
        });
      default:
        return 'Error: Unsupported action "$action". Expected list, read, upsert, patch, or delete.';
    }
  }

  Future<String> _execMiniGameArtifacts(Map<String, dynamic> args) async {
    final repo = miniGamesRepository;
    if (repo == null) return 'Error: MiniGames repository unavailable.';
    final ref = args['id_or_title']?.toString().trim() ?? '';
    final action = args['action']?.toString().trim().toLowerCase() ?? 'list';
    if (ref.isEmpty) return 'Error: id_or_title is required.';
    final game = await repo.findByIdOrTitle(ref);
    if (game == null) return 'Error: Mini-game "$ref" not found.';

    Future<Map<String, dynamic>> bundleStatsJson() async {
      final list = await repo.listArtifacts(game.id);
      final globals = await repo.listGlobalArtifacts();
      final totalArtifactBytes = list.fold<int>(0, (s, a) => s + a.sizeBytes);
      final bundle = MiniGameArtifactBundler.bundle(
        game.htmlCode,
        list,
        globalArtifacts: globals,
      );
      return {
        'artifacts_count': list.length,
        'total_artifacts_bytes': totalArtifactBytes,
        if (bundle.includedGlobalCount > 0)
          'included_global_artifacts': bundle.includedGlobalCount,
        'estimated_bundle_bytes': bundle.totalBytes,
        'bundle_hash': bundle.bundleHash,
        if (bundle.missingReferences.isNotEmpty)
          'missing_artifact_refs': bundle.missingReferences,
      };
    }

    switch (action) {
      case 'list':
        final list = await repo.listArtifacts(game.id);
        final stats = await bundleStatsJson();
        return jsonEncode({
          ...stats,
          'artifacts': [for (final a in list) a.toMetaMap()],
        });
      case 'read':
        final rawName = args['name']?.toString() ?? '';
        if (rawName.trim().isEmpty) return 'Error: name is required.';
        final found = await repo.getArtifact(game.id, rawName);
        if (found == null) return 'Error: Artifact "$rawName" not found.';
        return _formatArtifactReadResponse(found, args);
      case 'upsert':
      case 'write':
        final rawName = args['name']?.toString() ?? '';
        final content = args['content']?.toString() ?? '';
        if (rawName.trim().isEmpty) return 'Error: name is required.';
        final saved = await repo.upsertArtifact(
          gameId: game.id,
          name: rawName,
          content: content,
          title: args['title']?.toString(),
          description: args['description']?.toString(),
          mimeType: args['mime_type']?.toString(),
          isBase64: args['is_base64'] is bool ? args['is_base64'] as bool : null,
        );
        final stats = await bundleStatsJson();
        return jsonEncode({
          'status': 'upserted',
          'artifact': saved.toMetaMap(),
          ...stats,
        });
      case 'patch':
        final rawName = args['name']?.toString() ?? '';
        if (rawName.trim().isEmpty) return 'Error: name is required.';
        final found = await repo.getArtifact(game.id, rawName);
        if (found == null) return 'Error: Artifact "$rawName" not found.';
        if (found.isBase64) {
          return 'Error: Binary base64 artifact "${found.name}" cannot be text-patched; use upsert.';
        }
        final edits = _parseSearchReplaceEdits(args);
        if (edits.isEmpty) {
          return 'Error: Provide edits ([{search, replace}]) or search/replace.';
        }
        final applied = _applySearchReplaceEdits(
          source: found.content,
          edits: edits,
          targetLabel: found.name,
          readHintTool: 'noklyr_minigame_artifacts (action: "read")',
        );
        if (applied.error != null) return applied.error!;
        final saved = await repo.upsertArtifact(
          gameId: game.id,
          name: found.name,
          content: applied.patched!,
          title: found.title,
          description: found.description,
          mimeType: found.mimeType,
          isBase64: false,
        );
        final stats = await bundleStatsJson();
        return jsonEncode({
          'status': 'patched',
          'applied_edits': edits.length,
          'artifact': saved.toMetaMap(),
          ...stats,
        });
      case 'delete':
        final rawName = args['name']?.toString() ?? '';
        if (rawName.trim().isEmpty) return 'Error: name is required.';
        final deleted = await repo.deleteArtifact(game.id, rawName);
        if (!deleted) return 'Error: Artifact "$rawName" not found.';
        final stats = await bundleStatsJson();
        return jsonEncode({
          'status': 'deleted',
          'name': rawName,
          ...stats,
        });
      default:
        return 'Error: Unsupported action "$action". Expected list, read, upsert, patch, or delete.';
    }
  }

  static const _artifactToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_artifacts',
      description:
          'Manage reusable app-wide Vault artifacts (SVG, HTML, Markdown, JSON, CSS, JS, base64 images/audio <= 512 KB) across scopes: "global" (default, reusable in Cockpit panels via kind="artifact", Mini-Tools Viewer, and any Mini-Game via artifact:@global/<name>), "project", "game", or "conversation".',
      inputSchema: {
        'type': 'object',
        'properties': {
          'action': {
            'type': 'string',
            'enum': ['list', 'read', 'upsert', 'patch', 'delete'],
          },
          'scope': {
            'type': 'string',
            'enum': ['global', 'game', 'project', 'conversation'],
            'description': 'Defaults to "global".',
          },
          'scope_id': {
            'type': 'string',
            'description':
                'Target Mini-Game id/title, Project id/name, or conversation ID (ignored for scope="global").',
          },
          'all_scopes': {
            'type': 'boolean',
            'description': 'For action="list", list artifacts across all scopes.',
          },
          'query': {
            'type': 'string',
            'description': 'For action="list", filter by name/title/description/mime.',
          },
          'id': {'type': 'string', 'description': 'Optional artifact UUID for read/patch/delete.'},
          'name': {
            'type': 'string',
            'description': 'Artifact path, e.g. "icons/shield.svg", "reports/audit.md", or "shared/palette.json".',
          },
          'title': {'type': 'string'},
          'description': {'type': 'string'},
          'content': {'type': 'string'},
          'mime_type': {'type': 'string'},
          'is_base64': {'type': 'boolean'},
          'include_content': {'type': 'boolean'},
          'start_line': {'type': 'integer'},
          'end_line': {'type': 'integer'},
          'search': {'type': 'string'},
          'replace': {'type': 'string'},
          'replace_all': {'type': 'boolean'},
          'edits': {
            'type': 'array',
            'items': {
              'type': 'object',
              'properties': {
                'search': {'type': 'string'},
                'replace': {'type': 'string'},
                'replace_all': {'type': 'boolean'},
              },
              'required': ['search', 'replace'],
            },
          },
        },
        'required': ['action'],
      },
      source: HarnessToolSource.localCockpit,
    ),
  ];

  static const _miniGameToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_list_minigames',
      description:
          'List all HTML5 Mini-Games and Mini-Apps saved in Mini-Tools, including high_score, has_config, matches_count, artifacts_count, and artifacts_bytes.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_read_minigame',
      description:
          'Read the HTML5 source code, config_json, state_json, bundled artifacts metadata, and game metadata of an existing Mini-Game or Mini-App (with optional start_line/end_line pagination, search hits, and saved matches). ALWAYS call this before noklyr_patch_minigame.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
          'start_line': {
            'type': 'integer',
            'description': 'Optional 1-based start line for reading a slice.',
          },
          'end_line': {
            'type': 'integer',
            'description': 'Optional inclusive end line for reading a slice.',
          },
          'search': {
            'type': 'string',
            'description': 'Optional case-insensitive substring to locate matching line numbers.',
          },
          'include_html': {
            'type': 'boolean',
            'description': 'Include html_code (default true).',
          },
          'include_matches': {
            'type': 'boolean',
            'description': 'Include summary of saved matches (default false).',
          },
          'include_artifacts': {
            'type': 'boolean',
            'description': 'Include attached artifacts metadata (default true).',
          },
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_create_minigame',
      description:
          'Create a self-contained HTML5/Canvas/JS mobile-first mini-game or mini-app in Mini-Tools (with optional bundled SVG/JSON/CSS/JS artifacts). '
          'Target portrait phones (100dvh, >=48px touch controls, touch-action: none, no hover/keyboard dependency), '
          'use var(--noklyr-bg)/var(--noklyr-surface)/var(--noklyr-text)/var(--noklyr-accent) theme tokens, '
          'reference attached assets via artifact:<name> or window.NoklyrAssets (identically bundled for Host, LAN & Relay guests), '
          'optionally call window.GameAI.ask/askJson (AI), window.NoklyrMultiplayer (real-time LAN/Hotspot/Wi-Fi Direct/Relay multiplayer with solo fallback), '
          'window.NoklyrGame.getConfig/saveConfig + window.NoklyrGame.matches.* (rich configs & multiple saved matches), '
          'and persistent Top Score (window.NOKLYR_HIGH_SCORE, window.NoklyrGame.reportScore/saveScore, noklyr:highscore).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'title': {'type': 'string'},
          'description': {'type': 'string'},
          'category': {
            'type': 'string',
            'enum': ['game', 'app'],
          },
          'html_code': {
            'type': 'string',
            'description':
                'Complete offline HTML5 document starting with <!doctype html>',
          },
          'config_json': {
            'description': 'Optional JSON object (string or map) storing game configuration exposed as window.NOKLYR_GAME_CONFIG / NoklyrGame.getConfig().',
          },
          'state_json': {
            'description': 'Optional initial JSON state object (string or map).',
          },
          'artifacts': {
            'type': 'array',
            'description': 'Optional bundled assets (SVG sprites, JSON levels, CSS/JS modules) attached at creation.',
            'items': {
              'type': 'object',
              'properties': {
                'name': {'type': 'string'},
                'content': {'type': 'string'},
                'mime_type': {'type': 'string'},
                'is_base64': {'type': 'boolean'},
              },
              'required': ['name', 'content'],
            },
          },
        },
        'required': ['title', 'html_code'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_patch_minigame',
      description:
          'Apply surgical search/replace patches (or update config_json / metadata) on an existing Mini-Game or Mini-App without replacing the entire HTML document. '
          'Prefer this over noklyr_update_minigame whenever modifying parts of an existing game after reading it with noklyr_read_minigame.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
          'search': {
            'type': 'string',
            'description': 'Exact substring to replace (must be unique unless replace_all is true).',
          },
          'replace': {'type': 'string'},
          'replace_all': {'type': 'boolean'},
          'edits': {
            'type': 'array',
            'description': 'Optional list of sequential {search, replace, replace_all?} edits applied atomically.',
            'items': {
              'type': 'object',
              'properties': {
                'search': {'type': 'string'},
                'replace': {'type': 'string'},
                'replace_all': {'type': 'boolean'},
              },
              'required': ['search', 'replace'],
            },
          },
          'title': {'type': 'string'},
          'description': {'type': 'string'},
          'config_json': {
            'description': 'Optional JSON object (string or map) updating the game configuration.',
          },
          'state_json': {
            'description': 'Optional JSON object (string or map) updating the default state.',
          },
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_update_minigame',
      description:
          'Full replacement of an existing Mini-Game or Mini-App HTML5 code or metadata by id or title. Prefer noklyr_read_minigame + noklyr_patch_minigame for targeted edits.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
          'title': {'type': 'string'},
          'description': {'type': 'string'},
          'html_code': {'type': 'string'},
          'config_json': {'description': 'Optional JSON config object.'},
          'state_json': {'description': 'Optional JSON state object.'},
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_minigame',
      description: 'Delete a Mini-Game or Mini-App (and its saved matches) by id or title.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.dynamicScript,
    ),
    HarnessToolDefinition(
      name: 'noklyr_minigame_matches',
      description:
          'Manage multiple independent saved matches ("parties") for a Mini-Game (list, read, create, update, delete) including per-match config_json, state_json, summary, score, and status.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
          'action': {
            'type': 'string',
            'enum': ['list', 'read', 'create', 'update', 'delete'],
          },
          'match_id': {'type': 'string'},
          'name': {'type': 'string'},
          'status': {
            'type': 'string',
            'enum': ['active', 'finished', 'archived'],
          },
          'config_json': {'description': 'Per-match JSON config object.'},
          'state_json': {'description': 'Per-match JSON state object.'},
          'summary': {'type': 'string'},
          'score': {'type': 'integer'},
        },
        'required': ['id_or_title', 'action'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_minigame_artifacts',
      description:
          'Manage reusable asset artifacts (SVG sprites/boards, JSON levels/cards, CSS, JS modules, base64 images/audio <= 512 KB each) attached to a Mini-Game. '
          'Bundled identically via artifact:<name> & window.NoklyrAssets for the In-App Host, LAN/Hotspot guests, and Public Relay guests.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
          'action': {
            'type': 'string',
            'enum': ['list', 'read', 'upsert', 'patch', 'delete'],
          },
          'name': {
            'type': 'string',
            'description': 'Artifact path, e.g. "sprites/hero.svg" or "levels/world1.json".',
          },
          'content': {'type': 'string'},
          'mime_type': {'type': 'string'},
          'is_base64': {'type': 'boolean'},
          'start_line': {'type': 'integer'},
          'end_line': {'type': 'integer'},
          'search': {'type': 'string'},
          'replace': {'type': 'string'},
          'replace_all': {'type': 'boolean'},
          'edits': {
            'type': 'array',
            'items': {
              'type': 'object',
              'properties': {
                'search': {'type': 'string'},
                'replace': {'type': 'string'},
                'replace_all': {'type': 'boolean'},
              },
              'required': ['search', 'replace'],
            },
          },
        },
        'required': ['id_or_title', 'action'],
      },
      source: HarnessToolSource.localCockpit,
    ),
  ];

  Future<String> _execPreviewRender(
    Map<String, dynamic> args, {
    AgentEndpoint? callerEndpoint,
  }) async {
    final targetType =
        args['target_type']?.toString().trim().toLowerCase() ?? '';
    final gameRef = (args['game'] ?? args['game_id_or_title'] ?? '')
        .toString()
        .trim();
    final artifactRef = (args['artifact_name'] ?? args['name'] ?? '')
        .toString()
        .trim();
    final artifactId = args['artifact_id']?.toString().trim() ?? '';
    final rawHtml = args['html']?.toString();

    MiniGame? game;
    AppArtifact? artifact;
    List<AppArtifact> localArtifacts = const [];
    final globalArtifacts =
        await _artifactsRepo?.listGlobal() ?? const <AppArtifact>[];
    String? targetLabel;

    final wantsGame = targetType == 'minigame' ||
        targetType == 'game' ||
        (gameRef.isNotEmpty && artifactRef.isEmpty && rawHtml == null);
    final wantsArtifact = targetType == 'artifact' ||
        artifactRef.isNotEmpty ||
        artifactId.isNotEmpty;

    if (wantsGame) {
      if (miniGamesRepository == null) {
        return 'Error: MiniGames repository unavailable.';
      }
      if (gameRef.isEmpty) {
        return 'Error: "game" (ID or title) is required for target_type="minigame".';
      }
      game = await miniGamesRepository!.findByIdOrTitle(gameRef);
      if (game == null) return 'Error: Mini-game "$gameRef" not found.';
      localArtifacts = await miniGamesRepository!.listArtifacts(game.id);
      targetLabel = 'minigame:${game.title}';
    } else if (wantsArtifact) {
      final repo = _artifactsRepo;
      if (repo == null) return 'Error: Artifacts repository unavailable.';
      if (artifactId.isNotEmpty) {
        artifact = await repo.getById(artifactId);
      }
      if (artifact == null && artifactRef.isNotEmpty) {
        final scope = ArtifactScope.fromName(args['scope']?.toString());
        final scopeId = await _resolveArtifactScopeId(scope, args);
        if (scope == ArtifactScope.global || scopeId.isNotEmpty) {
          artifact = await repo.getArtifact(
            scope: scope,
            scopeId: scopeId,
            name: artifactRef,
          );
        }
        artifact ??= await repo.getArtifact(
          scope: ArtifactScope.global,
          name: artifactRef,
        );
      }
      if (artifact == null) {
        return 'Error: Artifact "${artifactRef.isNotEmpty ? artifactRef : artifactId}" not found.';
      }
      if (!artifact.isSvg && !artifact.isHtml) {
        return 'Error: Artifact "${artifact.name}" (${artifact.mimeType}) is not visual HTML/SVG.';
      }
      targetLabel = 'artifact:${artifact.refUri}';
    } else if (rawHtml != null && rawHtml.trim().isNotEmpty) {
      targetLabel = 'html:inline';
    } else {
      return 'Error: Provide "game", "artifact_name", or "html" to preview.';
    }

    final viewport = PreviewViewportPreset.fromName(
      args['viewport']?.toString(),
    );
    final rawTheme = args['theme']?.toString().trim().toLowerCase() ?? 'dark';
    final brightness =
        rawTheme == 'light' ? Brightness.light : Brightness.dark;
    final waitMs = (args['wait_ms'] as num?)?.toInt() ?? 700;
    final evalJs = args['eval_js']?.toString();
    final focus = args['focus']?.toString();
    final saveScreenshot = args['save_screenshot'] == true;
    final rawShotName = args['screenshot_name']?.toString().trim() ?? '';

    final allEndpoints = await agentRepository.listEndpoints();

    Future<AppArtifact> saveShot(String pngBase64) async {
      final repo = _artifactsRepo;
      if (repo == null) {
        throw StateError('Artifacts repository unavailable for save_screenshot.');
      }
      final fallbackBase = game != null
          ? game.title
          : (artifact != null ? artifact.name : 'inline');
      final slug = fallbackBase
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9._\-]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      var shotPath = rawShotName.isNotEmpty
          ? rawShotName
          : 'previews/${slug.isEmpty ? 'render' : slug}.png';
      if (!shotPath.toLowerCase().endsWith('.png')) {
        shotPath = '$shotPath.png';
      }
      return repo.upsertBinaryArtifact(
        scope: game != null ? ArtifactScope.game : ArtifactScope.global,
        scopeId: game?.id ?? '',
        name: shotPath,
        title: 'Capture WebView ($targetLabel)',
        bytes: Uint8List.fromList(
          base64Decode(pngBase64.replaceAll(RegExp(r'\s+'), '')),
        ),
        mimeType: 'image/png',
      );
    }

    final report = await _visualPreview.inspect(
      targetLabel: targetLabel,
      game: game,
      artifact: artifact,
      rawHtml: rawHtml,
      localArtifacts: localArtifacts,
      globalArtifacts: globalArtifacts,
      viewport: viewport,
      brightness: brightness,
      waitMs: waitMs,
      evalJs: evalJs,
      focus: focus,
      saveScreenshotArtifact: saveScreenshot,
      onSaveScreenshot: saveScreenshot && _artifactsRepo != null
          ? saveShot
          : null,
      callerEndpoint: callerEndpoint,
      allEndpoints: allEndpoints,
    );

    return jsonEncode(report.toJson());
  }

  Future<String> _execSandboxInstallPackage(Map<String, dynamic> args) async {
    final pm = packageManager;
    if (pm == null) {
      return jsonEncode({
        'ok': false,
        'error': 'PackageManagerService unavailable.',
      });
    }
    final eco = PackageEcosystem.fromName(args['ecosystem']);
    if (eco == null) {
      return jsonEncode({
        'ok': false,
        'error': 'ecosystem must be "python" or "js".',
      });
    }
    final pkgName =
        args['package']?.toString() ?? args['name']?.toString();
    final url = args['url']?.toString();
    final registry = args['registry']?.toString();
    final version = args['version']?.toString();
    final expectedSha = args['expected_sha256']?.toString();

    final preview = PackageManagerService.describeInstallTarget(
      ecosystem: eco,
      packageName: pkgName,
      url: url,
      registry: registry,
      version: version,
      pyodideCdnBase: pm.runtimeManager.baseCdnUrl,
    );

    final result = await pm.install(
      ecosystem: eco,
      packageName: pkgName,
      url: url,
      registry: registry,
      version: version,
      expectedSha256: expectedSha,
    );
    return jsonEncode({
      ...result.toJson(),
      'target_preview': preview.toSummaryString(),
    });
  }

  Future<String> _execSandboxListPackages(Map<String, dynamic> args) async {
    final pm = packageManager;
    if (pm == null) {
      return jsonEncode({
        'ok': false,
        'error': 'PackageManagerService unavailable.',
      });
    }
    final eco = PackageEcosystem.fromName(args['ecosystem']);
    final packages = await pm.listPackages(ecosystem: eco);
    final total = await pm.totalSizeBytes();
    return jsonEncode({
      'ok': true,
      'count': packages.length,
      'total_bytes': total,
      'packages': [for (final pkg in packages) pkg.toJson()],
    });
  }

  Future<String> _execSandboxRemovePackage(Map<String, dynamic> args) async {
    final pm = packageManager;
    if (pm == null) {
      return jsonEncode({
        'ok': false,
        'error': 'PackageManagerService unavailable.',
      });
    }
    final name =
        (args['package'] ?? args['name'] ?? '').toString().trim();
    if (name.isEmpty) {
      return jsonEncode({
        'ok': false,
        'error': 'package name is required.',
      });
    }
    final eco = PackageEcosystem.fromName(args['ecosystem']);
    final removed = await pm.removePackage(name, ecosystem: eco);
    final total = await pm.totalSizeBytes();
    return jsonEncode({
      'ok': removed,
      'removed': removed,
      'package': name,
      'total_bytes': total,
    });
  }

  static final List<HarnessToolDefinition> _sandboxPackageToolDefinitions = [
    HarnessToolDefinition(
      name: 'sandbox_install_package',
      description:
          'Install an offline sandbox package for Python (Pyodide lockfile, pure-Python PyPI *-none-any.whl, or custom HTTPS .whl/.zip) or JS/WASM ESM (esm.sh?bundle, cdn.jsdelivr.net, or custom HTTPS .js/.mjs/.wasm). Requires user confirmation showing registry/domain/URL.',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'ecosystem': {
            'type': 'string',
            'enum': ['python', 'js'],
            'description': 'Target runtime ecosystem ("python" or "js").',
          },
          'package': {
            'type': 'string',
            'description': 'Package name (or name@version for JS). Optional if url is set.',
          },
          'url': {
            'type': 'string',
            'description': 'Optional custom HTTPS URL (.whl/.zip for Python, .js/.mjs/.wasm for JS).',
          },
          'registry': {
            'type': 'string',
            'enum': ['auto', 'pyodide', 'pypi', 'esm.sh', 'jsdelivr'],
            'description': 'Optional preferred registry.',
          },
          'version': {
            'type': 'string',
            'description': 'Optional package version.',
          },
          'expected_sha256': {
            'type': 'string',
            'description': 'Optional expected lowercase SHA-256 hex digest.',
          },
        },
        'required': ['ecosystem'],
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'sandbox_list_packages',
      description:
          'List installed offline Python (Pyodide/PyPI) and JS/WASM ESM sandbox packages with sizes and origin metadata.',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'ecosystem': {
            'type': 'string',
            'enum': ['python', 'js'],
            'description': 'Optional ecosystem filter.',
          },
        },
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'sandbox_remove_package',
      description:
          'Uninstall a previously installed offline Python or JS/WASM sandbox package.',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'package': {
            'type': 'string',
            'description': 'Installed package name or slug.',
          },
          'ecosystem': {
            'type': 'string',
            'enum': ['python', 'js'],
            'description': 'Optional ecosystem disambiguation.',
          },
        },
        'required': ['package'],
      },
      source: HarnessToolSource.localVfs,
    ),
  ];

  /// Looks up a registered tool definition by exact [toolName] so UI bridges
  /// (e.g. `ExtensionBridge.invokeNoklyrTool`) can route through [evaluatePolicy].
  Future<HarnessToolDefinition?> resolveToolByName(
    String toolName, {
    AgentEndpoint? endpoint,
  }) async {
    final effectiveEndpoint =
        endpoint ??
        AgentEndpoint(
          id: 'bridge',
          label: 'Noklyr',
          baseUrl: '',
          kind: AgentBackendKind.localOnDevice,
          enableTools: true,
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        );
    final list = await buildToolCatalog(effectiveEndpoint);
    for (final t in list) {
      if (t.name == toolName) return t;
    }
    return null;
  }

  Future<({NoklyrExtension ext, ExtensionToolDef tool})?> _resolveExtensionTool(
    String fullName,
  ) async {
    final svc = extensionsService;
    if (svc == null || !fullName.startsWith('ext__')) return null;
    final rest = fullName.substring('ext__'.length);
    final sep = rest.indexOf('__');
    if (sep <= 0 || sep + 2 >= rest.length) return null;
    final slug = rest.substring(0, sep);
    final toolName = rest.substring(sep + 2);
    final active = await svc.listActiveExtensions();
    for (final ext in active) {
      if (ext.slug == slug) {
        for (final t in ext.manifest.tools) {
          if (t.name == toolName) return (ext: ext, tool: t);
        }
      }
    }
    return null;
  }

  Future<String> _execExtensionList() async {
    final svc = extensionsService;
    if (svc == null) {
      return jsonEncode({
        'ok': false,
        'error': 'ExtensionsService unavailable.',
      });
    }
    final all = await svc.listExtensions();
    final items = <Map<String, dynamic>>[];
    for (final ext in all) {
      final missing = await svc.checkMissingDependencies(ext);
      items.add({
        'slug': ext.slug,
        'name': ext.name,
        'version': ext.manifest.version,
        'description': ext.manifest.description,
        'enabled': ext.enabled,
        'has_ui': ext.hasUi,
        'has_skill': ext.hasSkill,
        'tools': [for (final t in ext.manifest.tools) ext.fullToolName(t)],
        'missing_dependencies': {
          'python': missing.python,
          'js': missing.js,
        },
      });
    }
    return jsonEncode({
      'ok': true,
      'count': items.length,
      'extensions': items,
    });
  }

  Future<String> _execExtensionInstallDeps(Map<String, dynamic> args) async {
    final svc = extensionsService;
    if (svc == null) {
      return jsonEncode({
        'ok': false,
        'error': 'ExtensionsService unavailable.',
      });
    }
    final slug = (args['slug'] ?? args['extension'] ?? '').toString().trim();
    if (slug.isEmpty) {
      return jsonEncode({'ok': false, 'error': 'slug is required.'});
    }
    final results = await svc.installDependencies(slug);
    return jsonEncode({
      'ok': true,
      'slug': slug,
      'installed_count': results.length,
      'results': [for (final r in results) r.toJson()],
    });
  }

  Future<String> _execExtensionTool(
    String fullName,
    Map<String, dynamic> args,
  ) async {
    final svc = extensionsService;
    final runner = scriptRunnerService;
    if (svc == null || runner == null) {
      return jsonEncode({
        'ok': false,
        'error': 'ExtensionsService or ScriptRunnerService unavailable.',
      });
    }
    final resolved = await _resolveExtensionTool(fullName);
    if (resolved == null) {
      return jsonEncode({
        'ok': false,
        'error': 'Extension tool "$fullName" is disabled or not found.',
      });
    }
    final script = await svc.readToolScript(resolved.ext, resolved.tool);
    final res = await runner.run(
      runtime: resolved.tool.runtime,
      script: script,
      args: args,
      cwd: resolved.ext.rootVfsPath,
    );
    return jsonEncode(res);
  }

  static final List<HarnessToolDefinition> _extensionToolDefinitions = [
    HarnessToolDefinition(
      name: 'noklyr_extension_list',
      description:
          'List all Noklyr VFS extensions (/extensions/<slug>/), their enabled state, UI/SKILL availability, declared ext__* tools, and missing Python/JS dependencies.',
      inputSchema: const {
        'type': 'object',
        'properties': <String, dynamic>{},
      },
      source: HarnessToolSource.localVfs,
    ),
    HarnessToolDefinition(
      name: 'noklyr_extension_install_deps',
      description:
          'Install all missing offline Python and JS/WASM dependencies declared in /extensions/<slug>/manifest.json.',
      inputSchema: const {
        'type': 'object',
        'properties': {
          'slug': {
            'type': 'string',
            'description': 'Extension directory slug under /extensions/.',
          },
        },
        'required': ['slug'],
      },
      source: HarnessToolSource.localVfs,
    ),
  ];

  static const _visualPreviewToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_preview_render',
      description:
          'Render a Mini-Game, SVG/HTML artifact, or raw HTML inside Android headless WebView at real mobile resolution, '
          'capture JS console errors + DOM overflow telemetry, and send the screenshot to an isolated Vision reviewer '
          'sub-conversation returning visual QA feedback without polluting the main context.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'target_type': {
            'type': 'string',
            'enum': ['minigame', 'artifact', 'html'],
            'description': 'Optional explicit target kind.',
          },
          'game': {
            'type': 'string',
            'description': 'Mini-Game ID or title to render.',
          },
          'artifact_name': {
            'type': 'string',
            'description': 'SVG or HTML artifact path (e.g. "icons/logo.svg").',
          },
          'scope': {
            'type': 'string',
            'enum': ['global', 'game', 'project', 'conversation'],
            'description': 'Scope when previewing an artifact (defaults to "global").',
          },
          'scope_id': {
            'type': 'string',
            'description': 'Optional game/project/conversation id or name for scoped artifacts.',
          },
          'html': {
            'type': 'string',
            'description': 'Raw self-contained HTML snippet to render and inspect.',
          },
          'viewport': {
            'type': 'string',
            'enum': ['mobile_portrait', 'mobile_landscape', 'square'],
            'description': 'Defaults to mobile_portrait (390x844 CSS px).',
          },
          'theme': {
            'type': 'string',
            'enum': ['dark', 'light'],
            'description': 'Defaults to dark.',
          },
          'wait_ms': {
            'type': 'integer',
            'description': 'Milliseconds to wait after page load before capture (100..5000, default 700).',
          },
          'eval_js': {
            'type': 'string',
            'description': 'Optional JS snippet to trigger a state/interaction before taking the screenshot.',
          },
          'focus': {
            'type': 'string',
            'description': 'Specific question or visual aspect for the Vision reviewer to inspect.',
          },
          'save_screenshot': {
            'type': 'boolean',
            'description': 'Set true to persist the rendered PNG screenshot as an artifact.',
          },
          'screenshot_name': {
            'type': 'string',
            'description': 'Optional PNG artifact path when save_screenshot=true.',
          },
        },
      },
      source: HarnessToolSource.localCockpit,
    ),
  ];
}

/// Validated Lot 4.1 SSH fields extracted from a `noklyr_add_node` /
/// `noklyr_update_node` call. Raw references (group/jump chain) stay strings
/// here; the executors resolve them asynchronously.
class _SshNodeExtras {
  const _SshNodeExtras({
    this.auth,
    this.groupRef,
    this.proxy,
    this.forwards = const [],
    this.env = const {},
    this.jumpChainRefs = const [],
    this.startCommand,
    this.hasStartCommand = false,
    this.termType,
    this.keepAliveSeconds,
    this.connectTimeoutSeconds,
    this.agentForwarding,
    this.extraPassword,
    this.hasExtraPassword = false,
  });

  /// Normalised auth keyword: key, password, keyboard_interactive,
  /// ed25519_key or rsa_key (null = historic default resolution).
  final String? auth;
  final String? groupRef;
  final SshProxyConfig? proxy;
  final List<SshPortForward> forwards;
  final Map<String, String> env;
  final List<String> jumpChainRefs;
  final String? startCommand;
  final bool hasStartCommand;
  final String? termType;
  final int? keepAliveSeconds;
  final int? connectTimeoutSeconds;
  final bool? agentForwarding;
  final String? extraPassword;
  final bool hasExtraPassword;
}

