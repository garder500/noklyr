import 'dart:convert';
import 'dart:typed_data';

import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/business_api_service.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/data/services/s3_service.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Effective decision for executing a tool in the mobile Agent Harness.
enum EffectiveToolDecision {
  allow,
  confirm,
  deny,
}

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
    NotificationService? notificationService,
    SshService? sshService,
    S3Service? s3Service,
    BusinessApiService? businessApiService,
    ExternalMcpClient? mcpClient,
  })  : _notificationService = notificationService ?? NotificationService(enabled: false),
        _sshService = sshService ?? const SshService(),
        _s3Service = s3Service ?? S3Service(),
        _businessApi = businessApiService ?? BusinessApiService(),
        _mcpClient = mcpClient ?? ExternalMcpClient();

  final NodesRepository nodesRepository;
  final StorageRepository storageRepository;
  final AgentRepository agentRepository;
  final AutomationsRepository? automationsRepository;
  final CockpitRepository? cockpitRepository;
  final ApiConnectorsRepository? apiConnectorsRepository;
  final NotificationService _notificationService;
  final SshService _sshService;
  final S3Service _s3Service;
  final BusinessApiService _businessApi;
  final ExternalMcpClient _mcpClient;

  /// Returns an alphabetically sorted, deterministic tool list for [endpoint].
  Future<List<HarnessToolDefinition>> buildToolCatalog(
    AgentEndpoint endpoint,
  ) async {
    final tools = <HarnessToolDefinition>[];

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

    if (endpoint.enabledMcpServerIds.isNotEmpty) {
      final allServers = await agentRepository.listExternalMcpServers();
      for (final server in allServers) {
        if (!endpoint.enabledMcpServerIds.contains(server.id)) continue;
        final safePrefix =
            server.label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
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
        return ToolPolicy.auto;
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
        final node = await _findNode(arguments['node']?.toString() ?? '');
        if (node == null) return ToolPolicy.auto;
        if (tool.name == 'noklyr_ssh_probe_metrics' ||
            tool.name == 'noklyr_ssh_exec_readonly') {
          return node.mcpReadonlyPolicy;
        }
        return node.mcpExecPolicy;
      case HarnessToolSource.localS3:
        if (tool.name == 'noklyr_list_buckets') return ToolPolicy.auto;
        final profile =
            await _findBucket(arguments['bucket']?.toString() ?? '');
        if (profile == null) return ToolPolicy.auto;
        return switch (tool.name) {
          'noklyr_s3_list' => profile.mcpListPolicy,
          'noklyr_s3_read_text' || 'noklyr_s3_presign_url' =>
            profile.mcpGetPolicy,
          'noklyr_s3_write_text' || 'noklyr_s3_patch_text' =>
            profile.mcpPutPolicy,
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
      if (tool.source == HarnessToolSource.externalMcp) {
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

      return switch (tool.name) {
        'noklyr_list_nodes' => await _execListNodes(),
        'noklyr_ssh_probe_metrics' => await _execSshProbe(args),
        'noklyr_ssh_exec_readonly' || 'noklyr_ssh_exec' =>
          await _execSshCommand(args),
        'noklyr_run_snippet' => await _execRunSnippet(args),
        'noklyr_list_buckets' => await _execListBuckets(),
        'noklyr_s3_list' => await _execS3List(args),
        'noklyr_s3_read_text' => await _execS3ReadText(args),
        'noklyr_s3_write_text' => await _execS3WriteText(args),
        'noklyr_s3_patch_text' => await _execS3PatchText(args),
        'noklyr_s3_delete' => await _execS3Delete(args),
        'noklyr_s3_presign_url' => await _execS3Presign(args),
        'noklyr_memory_list' => await _execMemoryList(),
        'noklyr_memory_get' => await _execMemoryGet(args),
        'noklyr_memory_set' => await _execMemorySet(args),
        'noklyr_schedule_reminder' => await _execScheduleReminder(args),
        'noklyr_schedule_background_check' =>
          await _execScheduleBackgroundCheck(args),
        'noklyr_list_automations' => await _execListAutomations(),
        'noklyr_delete_automation' => await _execDeleteAutomation(args),
        'noklyr_create_project' => await _execCreateProject(args),
        'noklyr_list_projects' => await _execListProjects(),
        'noklyr_create_panel' => await _execCreatePanel(args),
        'noklyr_list_panels' => await _execListPanels(),
        'noklyr_delete_panel' => await _execDeletePanel(args),
        'noklyr_github_list_repos' => await _execGithubListRepos(args),
        'noklyr_github_read_file' => await _execGithubReadFile(args),
        'noklyr_github_commit_file' => await _execGithubCommitFile(args),
        'noklyr_github_patch_file' => await _execGithubPatchFile(args),
        'noklyr_github_ci_runs' => await _execGithubCiRuns(args),
        'noklyr_business_api_fetch' => await _execBusinessApiFetch(args),
        _ => 'Error: Unknown tool ${tool.name}',
      };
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
    final key =
        node.sshKeyId == null ? null : await nodesRepository.getKey(node.sshKeyId!);
    final m = await _sshService.fetchAgentlessMetrics(node, key: key);
    return jsonEncode({
      'node': node.label,
      'uptime': m.uptime,
      'load_avg': m.loadAvg,
      'ram': '${m.ramUsedPercent}% (${m.ramSummary})',
      'disk_root': '${m.diskUsedPercent}% (${m.diskSummary})',
    });
  }

  Future<String> _execSshCommand(Map<String, dynamic> args) async {
    final node = await _findNode(args['node']?.toString() ?? '');
    if (node == null) return 'Error: SSH node not found.';
    final command = args['command']?.toString() ?? '';
    if (command.isEmpty) return 'Error: command is required.';
    final key =
        node.sshKeyId == null ? null : await nodesRepository.getKey(node.sshKeyId!);
    final res = await _sshService.execOneShot(node, command, key: key);
    return 'exit=${res.exitCode} (${res.durationMs}ms)\n${res.combinedOutput}';
  }

  Future<String> _execRunSnippet(Map<String, dynamic> args) async {
    final node = await _findNode(args['node']?.toString() ?? '');
    if (node == null) return 'Error: SSH node not found.';
    final name = args['snippet_name']?.toString().toLowerCase() ?? '';
    final snippets = await nodesRepository.listSnippetsForNode(node.id);
    final snippet =
        snippets.where((s) => s.name.toLowerCase() == name).firstOrNull;
    if (snippet == null) return 'Error: Snippet "$name" not found.';
    final key =
        node.sshKeyId == null ? null : await nodesRepository.getKey(node.sshKeyId!);
    final res = await _sshService.execOneShot(node, snippet.command, key: key);
    return 'exit=${res.exitCode}\n${res.combinedOutput}';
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
    final repeatMinutes =
        int.tryParse(args['repeat_minutes']?.toString() ?? '');

    DateTime scheduledAt;
    if (atIso != null && atIso.isNotEmpty) {
      scheduledAt = DateTime.tryParse(atIso) ??
          DateTime.now().add(Duration(minutes: inMinutes ?? 15));
    } else {
      scheduledAt = DateTime.now().add(Duration(minutes: inMinutes ?? 15));
    }

    final task = await repo.createTask(
      title: title,
      kind: AutomationKind.reminder,
      intervalMinutes:
          (repeatMinutes != null && repeatMinutes > 0) ? repeatMinutes : null,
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
          .map((p) => {'id': p.id, 'name': p.name, 'description': p.description})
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

    final panel = await repo.savePanel(
      id: args['id']?.toString(),
      projectId: projectId,
      title: title,
      subtitle: args['subtitle']?.toString(),
      kind: kind,
      payloadJson: payloadJson,
    );
    return jsonEncode({
      'id': panel.id,
      'title': panel.title,
      'kind': panel.kind.name,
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
              'kind': p.kind.name,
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
      description:
          'Fetch agentless uptime, load average, RAM, and root disk usage from an SSH node.',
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
      description:
          'Run a read-only inspection shell command on an SSH node (e.g. df -h, docker ps, journalctl).',
      inputSchema: {
        'type': 'object',
        'properties': {
          'node': {'type': 'string', 'description': 'Node label or ID'},
          'command': {'type': 'string', 'description': 'Read-only shell command'},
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
          'command': {'type': 'string', 'description': 'Shell command to execute'},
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
          'bucket': {'type': 'string', 'description': 'Bucket label, name, or ID'},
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
      description:
          'Apply a surgical search/replace patch to an existing text/YAML/JSON file in an S3 bucket.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'bucket': {'type': 'string'},
          'key': {'type': 'string'},
          'search': {'type': 'string', 'description': 'Exact substring to replace'},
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
      description:
          'List persistent notes saved in the local encrypted Noklyr Vault memory.',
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
      description:
          'Save a persistent note (user preferences, infra topology, runbooks) in encrypted local memory.',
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
      description:
          'Schedule a local Android notification reminder (one-shot or recurring).',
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
      description:
          'Create a periodic background loop task (SSH health check or scheduled AI prompt) that runs via Android WorkManager and sends local notifications.',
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
      description: 'Cancel and delete a reminder or background loop by ID or title.',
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
      description: 'Create a business/infra Project workspace in Noklyr Cockpit.',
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
      description:
          'Create or update a native dashboard panel (kpi, lineChart, barChart, or table) directly in Noklyr Cockpit.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'id': {'type': 'string', 'description': 'Optional ID to update'},
          'project_name': {'type': 'string'},
          'title': {'type': 'string'},
          'subtitle': {'type': 'string'},
          'kind': {
            'type': 'string',
            'enum': ['kpi', 'lineChart', 'barChart', 'table'],
          },
          'payload': {
            'type': 'object',
            'description':
                'KPI: {value, delta, note}; Chart: {unit, points:[{label,value}]}; Table: {columns:[], rows:[[]]}',
          },
        },
        'required': ['title', 'kind', 'payload'],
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
      description: 'List GitHub repositories accessible with the saved GitHub PAT.',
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
      description:
          'Apply a surgical search/replace patch to a file in a GitHub repository and commit it.',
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
      description:
          'Query a configured Business API connector (Stripe, PayPal, Custom REST JSON) to ingest live data for Cockpit panels.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'connector': {'type': 'string', 'description': 'Connector label or ID'},
          'path': {'type': 'string', 'description': 'Endpoint path e.g. /balance'},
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
}
