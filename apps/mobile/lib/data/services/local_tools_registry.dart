import 'dart:convert';
import 'dart:typed_data';

import 'package:noklyr/data/minigames/mini_game_validator.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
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
import 'package:noklyr/data/services/web_tools_service.dart';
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
    this.apiConnectorsRepository,
    this.dynamicToolsRepository,
    this.miniGamesRepository,
    this.onDeviceAiService,
    this.scriptRunnerService,
    this.onAppStateChanged,
    NotificationService? notificationService,
    SshService? sshService,
    S3Service? s3Service,
    BusinessApiService? businessApiService,
    ExternalMcpClient? mcpClient,
    WebToolsService? webToolsService,
    DeviceHarnessService? deviceHarnessService,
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
       _deviceHarness = deviceHarnessService ?? DeviceHarnessService();

  final NodesRepository nodesRepository;
  final StorageRepository storageRepository;
  final AgentRepository agentRepository;
  final AutomationsRepository? automationsRepository;
  final CockpitRepository? cockpitRepository;

  /// Pulls live panel payloads for Cockpit tools.
  final PanelSourceService _panelSources = PanelSourceService();
  final ApiConnectorsRepository? apiConnectorsRepository;
  final DynamicToolsRepository? dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final OnDeviceAiService? onDeviceAiService;
  final ScriptRunnerService? scriptRunnerService;
  Future<void> Function()? onAppStateChanged;
  final NotificationService _notificationService;
  final SshService _sshService;
  final S3Service _s3Service;
  final BusinessApiService _businessApi;
  final ExternalMcpClient _mcpClient;
  final WebToolsService _webTools;
  final DeviceHarnessService _deviceHarness;

  /// Enabled MCP servers that exposed no tools on the last catalog build
  /// ("Label: reason"). Lets the router/UI explain WHY nothing is reachable.
  final List<String> mcpIssues = [];

  /// Returns an alphabetically sorted, deterministic tool list for [endpoint].
  Future<List<HarnessToolDefinition>> buildToolCatalog(
    AgentEndpoint endpoint,
  ) async {
    final tools = <HarnessToolDefinition>[];
    mcpIssues.clear();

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
    if (miniGamesRepository != null) {
      tools.addAll(_miniGameToolDefinitions);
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
    // Resolve underlying granular policy first (so explicit DENY is always respected).
    final granular = await _resolveGranularPolicy(tool, arguments);
    if (granular == ToolPolicy.deny) {
      return EffectiveToolDecision.deny;
    }

    return switch (mode) {
      AgentExecutionMode.ask => EffectiveToolDecision.confirm,
      AgentExecutionMode.auto => EffectiveToolDecision.allow,
      AgentExecutionMode.policy => switch (granular) {
        ToolPolicy.auto => EffectiveToolDecision.allow,
        ToolPolicy.confirm => EffectiveToolDecision.confirm,
        ToolPolicy.deny => EffectiveToolDecision.deny,
      },
    };
  }

  Future<ToolPolicy> _resolveGranularPolicy(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async {
    switch (tool.source) {
      case HarnessToolSource.localMemory:
      case HarnessToolSource.localAutomation:
      case HarnessToolSource.localCockpit:
      case HarnessToolSource.localWeb:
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
        if (tool.name == 'noklyr_list_buckets') return ToolPolicy.auto;
        if (tool.name == 'noklyr_add_s3_bucket') return ToolPolicy.confirm;
        final profile = await _findBucket(
          arguments['bucket']?.toString() ?? '',
        );
        if (profile == null) return ToolPolicy.auto;
        return switch (tool.name) {
          'noklyr_s3_list' => profile.mcpListPolicy,
          'noklyr_s3_read_text' ||
          'noklyr_s3_presign_url' => profile.mcpGetPolicy,
          'noklyr_s3_write_text' ||
          'noklyr_s3_patch_text' => profile.mcpPutPolicy,
          'noklyr_s3_delete' => profile.mcpDeletePolicy,
          _ => ToolPolicy.confirm,
        };
    }
  }

  /// Executes a local or external MCP tool and returns text output for the LLM.
  Future<String> executeTool(
    HarnessToolDefinition tool,
    Map<String, dynamic> args,
  ) async {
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
        'noklyr_list_buckets' => _execListBuckets(),
        'noklyr_add_s3_bucket' => _execAddS3Bucket(args),
        'noklyr_s3_list' => _execS3List(args),
        'noklyr_s3_read_text' => _execS3ReadText(args),
        'noklyr_s3_write_text' => _execS3WriteText(args),
        'noklyr_s3_patch_text' => _execS3PatchText(args),
        'noklyr_s3_delete' => _execS3Delete(args),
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
        'noklyr_create_minigame' => _execCreateMiniGame(args),
        'noklyr_update_minigame' => _execUpdateMiniGame(args),
        'noklyr_delete_minigame' => _execDeleteMiniGame(args),
        _ =>
          tool.source == HarnessToolSource.dynamicScript
              ? _execSavedDynamicTool(tool.name, args)
              : Future.value('Error: Unknown tool ${tool.name}'),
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

  Future<S3Profile?> _findBucket(String ref) async {
    final profiles = await storageRepository.listProfiles();
    final lower = ref.trim().toLowerCase();
    for (final p in profiles) {
      if (p.id == ref ||
          p.label.toLowerCase() == lower ||
          p.bucket.toLowerCase() == lower) {
        return p;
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

  Future<String> _execListBuckets() async {
    final profiles = await storageRepository.listProfiles();
    return jsonEncode(
      profiles
          .map(
            (p) => {
              'id': p.id,
              'label': p.label,
              'bucket': p.bucket,
              'region': p.region,
              'provider': p.provider.name,
            },
          )
          .toList(),
    );
  }

  Future<String> _execS3List(Map<String, dynamic> args) async {
    final profile = await _findBucket(args['bucket']?.toString() ?? '');
    if (profile == null) return 'Error: S3 bucket profile not found.';
    final prefix = args['prefix']?.toString() ?? '';
    final entries = await _s3Service.listObjects(profile, prefix: prefix);
    return jsonEncode(
      entries
          .map(
            (e) => {
              'key': e.key,
              'is_prefix': e.isPrefix,
              'size': e.formattedSize,
            },
          )
          .toList(),
    );
  }

  Future<String> _execS3ReadText(Map<String, dynamic> args) async {
    final profile = await _findBucket(args['bucket']?.toString() ?? '');
    if (profile == null) return 'Error: S3 bucket profile not found.';
    final key = args['key']?.toString() ?? '';
    final bytes = await _s3Service.getObjectBytes(profile, key);
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<String> _execS3WriteText(Map<String, dynamic> args) async {
    final profile = await _findBucket(args['bucket']?.toString() ?? '');
    if (profile == null) return 'Error: S3 bucket profile not found.';
    final key = args['key']?.toString() ?? '';
    final content = args['content']?.toString() ?? '';
    await _s3Service.putObjectBytes(
      profile,
      key,
      Uint8List.fromList(utf8.encode(content)),
      contentType: 'text/plain; charset=utf-8',
    );
    return 'Saved $key (${content.length} bytes) to ${profile.bucket}.';
  }

  /// Surgical search/replace patch on an S3 text/YAML/JSON file.
  Future<String> _execS3PatchText(Map<String, dynamic> args) async {
    final profile = await _findBucket(args['bucket']?.toString() ?? '');
    if (profile == null) return 'Error: S3 bucket profile not found.';
    final key = args['key']?.toString() ?? '';
    final search = args['search']?.toString() ?? '';
    final replace = args['replace']?.toString() ?? '';
    if (key.isEmpty || search.isEmpty) {
      return 'Error: key and search are required.';
    }

    final bytes = await _s3Service.getObjectBytes(profile, key);
    final original = utf8.decode(bytes, allowMalformed: true);
    if (!original.contains(search)) {
      return 'Error: search snippet not found in $key.';
    }
    final patched = original.replaceFirst(search, replace);
    await _s3Service.putObjectBytes(
      profile,
      key,
      Uint8List.fromList(utf8.encode(patched)),
      contentType: 'text/plain; charset=utf-8',
    );
    return 'Patched $key in ${profile.bucket} (${patched.length} bytes).';
  }

  Future<String> _execS3Delete(Map<String, dynamic> args) async {
    final profile = await _findBucket(args['bucket']?.toString() ?? '');
    if (profile == null) return 'Error: S3 bucket profile not found.';
    final key = args['key']?.toString() ?? '';
    await _s3Service.deleteObject(profile, key);
    return 'Deleted $key from ${profile.bucket}.';
  }

  Future<String> _execS3Presign(Map<String, dynamic> args) async {
    final profile = await _findBucket(args['bucket']?.toString() ?? '');
    if (profile == null) return 'Error: S3 bucket profile not found.';
    final key = args['key']?.toString() ?? '';
    final minutes = int.tryParse(args['minutes']?.toString() ?? '15') ?? 15;
    final uri = _s3Service.generatePresignedGetUrl(
      profile,
      key,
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
  /// password, jump host, access mode, tunnel port and MCP sharing.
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

    final tags = _parseTags(args['tags']);
    final authRaw = _argString(args, 'auth')?.toLowerCase();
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

    var authKind = existing.authKind;
    String? sshKeyId = existing.sshKeyId;
    String? password = existing.password;

    final authRaw = _argString(args, 'auth')?.toLowerCase();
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
    if (endpoint.isEmpty || bucket.isEmpty) {
      return 'Error: endpoint and bucket are required.';
    }
    final provider = S3ProviderPreset.fromName(
      args['provider']?.toString() ?? 'r2',
    );
    final created = await storageRepository.createProfile(
      label: (args['label']?.toString().trim().isNotEmpty == true)
          ? args['label'].toString().trim()
          : bucket,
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
  ];

  static const _s3ToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_list_buckets',
      description: 'List all configured S3 / R2 / MinIO bucket profiles.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localS3,
    ),
    HarnessToolDefinition(
      name: 'noklyr_s3_list',
      description: 'List objects and prefixes inside an S3 bucket.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'bucket': {
            'type': 'string',
            'description': 'Bucket label, name, or ID',
          },
          'prefix': {'type': 'string', 'description': 'Optional folder prefix'},
        },
        'required': ['bucket'],
      },
      source: HarnessToolSource.localS3,
    ),
    HarnessToolDefinition(
      name: 'noklyr_s3_read_text',
      description: 'Read a text/YAML/JSON/log file from an S3 bucket.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'bucket': {'type': 'string'},
          'key': {'type': 'string', 'description': 'Object key'},
        },
        'required': ['bucket', 'key'],
      },
      source: HarnessToolSource.localS3,
    ),
    HarnessToolDefinition(
      name: 'noklyr_s3_write_text',
      description: 'Write or overwrite a text/YAML/JSON file in an S3 bucket.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'bucket': {'type': 'string'},
          'key': {'type': 'string'},
          'content': {'type': 'string'},
        },
        'required': ['bucket', 'key', 'content'],
      },
      source: HarnessToolSource.localS3,
    ),
    HarnessToolDefinition(
      name: 'noklyr_s3_patch_text',
      description: 'Apply a surgical search/replace patch to an existing text/YAML/JSON file in an S3 bucket.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'bucket': {'type': 'string'},
          'key': {'type': 'string'},
          'search': {
            'type': 'string',
            'description': 'Exact substring to replace',
          },
          'replace': {'type': 'string', 'description': 'Replacement text'},
        },
        'required': ['bucket', 'key', 'search', 'replace'],
      },
      source: HarnessToolSource.localS3,
    ),
    HarnessToolDefinition(
      name: 'noklyr_s3_delete',
      description: 'Delete an object from an S3 bucket.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'bucket': {'type': 'string'},
          'key': {'type': 'string'},
        },
        'required': ['bucket', 'key'],
      },
      source: HarnessToolSource.localS3,
    ),
    HarnessToolDefinition(
      name: 'noklyr_s3_presign_url',
      description: 'Generate a temporary presigned GET URL for an S3 object.',
      inputSchema: {
        'type': 'object',
        'properties': {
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
            ],
          },
          'payload': {
            'type': 'object',
            'description': 'KPI: {value, delta, note}; Chart: {unit, points:[{label,value}]}; Table: {columns:[], rows:[[]]}; statusList: {items:[{label,status,detail}]}; keyValue: {items:[{label,value}]}; markdown: {text}',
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
      description: 'Add a new S3 / R2 / MinIO bucket profile directly into Noklyr Vault.',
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
        'required': ['endpoint', 'bucket'],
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
      description: 'Execute a dynamic one-shot script: runtime="js" (local V8/WebView sandbox with fetch/JSON/async), runtime="sh" (local Android /system/bin/sh sandbox), or runtime="ssh" (ephemeral Bash/Python on an SSH node).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'runtime': {
            'type': 'string',
            'enum': ['js', 'sh', 'ssh'],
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
    return jsonEncode(
      games
          .map(
            (g) => {
              'id': g.id,
              'title': g.title,
              'category': g.category,
              'description': g.description,
              'high_score': g.highScore,
              'created_by': g.createdBy,
            },
          )
          .toList(),
    );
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
      createdBy: 'Agent',
    );
    return jsonEncode({
      'status': 'created',
      'id': created.id,
      'title': created.title,
      'category': created.category,
      'valid': report.valid,
      if (report.missingItems.isNotEmpty) 'missing_items': report.missingItems,
      if (report.warnings.isNotEmpty) 'warnings': report.warnings,
      'note': 'Available in Cockpit -> Mini-Tools -> Mini-Games & Apps',
    });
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
    final updated = await repo.updateGame(
      existing.copyWith(
        title: args['title']?.toString().trim(),
        description: args['description']?.toString().trim(),
        htmlCode: nextHtml,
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

  static const _miniGameToolDefinitions = <HarnessToolDefinition>[
    HarnessToolDefinition(
      name: 'noklyr_list_minigames',
      description: 'List all HTML5 Mini-Games and interactive Mini-Apps saved in Mini-Tools.',
      inputSchema: {'type': 'object', 'properties': <String, dynamic>{}},
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_create_minigame',
      description:
          'Create a self-contained single-file HTML5/Canvas/JS mobile-first mini-game or interactive mini-app in Mini-Tools. '
          'Target portrait phones (100dvh, >=48px touch controls, touch-action: none, no hover/keyboard dependency), '
          'use var(--noklyr-bg)/var(--noklyr-surface)/var(--noklyr-text)/var(--noklyr-accent) theme tokens, '
          'optionally call window.GameAI.ask(...) / window.GameAI.askJson(...) with offline fallbacks, '
          'and ALWAYS implement persistent Top Score: initialize from window.NOKLYR_HIGH_SCORE || 0, '
          'call window.NoklyrGame.reportScore(score), persist records via window.NoklyrGame.saveScore(best), '
          'and listen to noklyr:highscore.',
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
        },
        'required': ['title', 'html_code'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_update_minigame',
      description:
          'Update/remix an existing Mini-Game or Mini-App by id or title with new HTML5 code or metadata, '
          'preserving mobile-first touch controls, theme tokens, window.GameAI, and persistent Top Score (window.NoklyrGame.saveScore).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
          'title': {'type': 'string'},
          'description': {'type': 'string'},
          'html_code': {'type': 'string'},
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.localCockpit,
    ),
    HarnessToolDefinition(
      name: 'noklyr_delete_minigame',
      description: 'Delete a Mini-Game or Mini-App by id or title.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id_or_title': {'type': 'string'},
        },
        'required': ['id_or_title'],
      },
      source: HarnessToolSource.dynamicScript,
    ),
  ];
}
