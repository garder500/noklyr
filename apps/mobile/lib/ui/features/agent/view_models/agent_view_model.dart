import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/tool_router.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Full Mobile AI Agent Harness ViewModel:
/// - Multi-conversation persistence & resume with deterministic tool snapshots
/// - Anthropic (3-breakpoint Prompt Caching), OpenAI-compatible, & Gateway WS
/// - Autonomous multi-step Agent Loop with 3 execution modes (Policy / Ask / Auto)
/// - Local SSH/S3/Memory tools + External Streamable HTTP MCP servers
/// - Context compaction & token/cache accounting
class AgentViewModel extends ChangeNotifier {
  AgentViewModel({
    required this._repository,
    required this._toolsRegistry,
    AgentClientService? clientService,
    ExternalMcpClient? mcpClient,
  }) : _client = clientService ?? AgentClientService(),
       _mcpClient = mcpClient ?? ExternalMcpClient();

  final AgentRepository _repository;
  final LocalToolsRegistry _toolsRegistry;
  final AgentClientService _client;
  final ExternalMcpClient _mcpClient;

  List<AgentEndpoint> _endpoints = const [];
  String? _selectedEndpointId;
  List<AgentConversation> _conversations = const [];
  String? _selectedConversationId;
  List<AgentMessage> _messages = const [];
  List<ExternalMcpServer> _mcpServers = const [];
  List<HarnessToolDefinition> _activeTools = const [];

  bool _isLoading = false;
  bool _isStreaming = false;
  bool _stopRequested = false;
  String? _error;
  StreamSubscription<AgentStreamEvent>? _activeSub;

  /// Pending local tool call awaiting user Approve/Deny in `Policy` or `Ask` mode.
  ({
    AgentMessage approvalMessage,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
    String toolCallId,
    int remainingSteps,
  })?
  _pendingLocalApproval;

  List<AgentEndpoint> get endpoints => _endpoints;
  List<AgentConversation> get conversations => _conversations;
  List<AgentMessage> get messages => _messages;
  List<ExternalMcpServer> get mcpServers => _mcpServers;
  List<HarnessToolDefinition> get activeTools => _activeTools;
  bool get isLoading => _isLoading;
  bool get isStreaming => _isStreaming;
  String? get error => _error;

  AgentEndpoint? get selectedEndpoint {
    if (_endpoints.isEmpty) return null;
    for (final e in _endpoints) {
      if (e.id == _selectedEndpointId) return e;
    }
    return _endpoints.first;
  }

  AgentConversation? get selectedConversation {
    if (_conversations.isEmpty) return null;
    for (final c in _conversations) {
      if (c.id == _selectedConversationId) return c;
    }
    return _conversations.first;
  }

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();
    try {
      _endpoints = await _repository.listEndpoints();
      _mcpServers = await _repository.listExternalMcpServers();
      if (_endpoints.isNotEmpty) {
        _selectedEndpointId ??= _endpoints.first.id;
        await _loadEndpointState(_selectedEndpointId!);
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadEndpointState(String endpointId) async {
    final ep = _endpoints.where((e) => e.id == endpointId).firstOrNull;
    if (ep == null) return;

    _activeTools = await _toolsRegistry.buildToolCatalog(ep);
    _conversations = await _repository.listConversations(endpointId);

    if (_conversations.isEmpty) {
      final created = await _repository.createConversation(
        endpointId: endpointId,
        title: 'New conversation',
        toolSnapshotJson: _serializeToolNames(_activeTools),
      );
      _conversations = [created];
    }

    _selectedConversationId = _conversations.first.id;
    _messages = await _repository.listMessages(_selectedConversationId!);
  }

  Future<void> selectEndpoint(String endpointId) async {
    await stopStreaming();
    _selectedEndpointId = endpointId;
    _error = null;
    _pendingLocalApproval = null;
    await _loadEndpointState(endpointId);
    notifyListeners();
  }

  Future<void> cycleExecutionMode() async {
    final ep = selectedEndpoint;
    if (ep == null) return;
    final updated = ep.copyWith(executionMode: ep.executionMode.next);
    await _repository.updateEndpoint(updated);
    _endpoints = await _repository.listEndpoints();
    notifyListeners();
  }

  Future<List<String>> fetchAvailableModels({
    required AgentBackendKind kind,
    required String baseUrl,
    String? apiKey,
  }) {
    return _client.fetchModels(kind: kind, baseUrl: baseUrl, apiKey: apiKey);
  }

  Future<void> updateSelectedModel(String model) async {
    final ep = selectedEndpoint;
    if (ep == null || model.trim().isEmpty) return;
    final updated = ep.copyWith(model: model.trim());
    await _repository.updateEndpoint(updated);
    _endpoints = await _repository.listEndpoints();
    notifyListeners();
  }

  Future<AgentEndpoint> addEndpoint({
    required String label,
    required String baseUrl,
    required AgentBackendKind kind,
    String? model,
    String? apiKey,
    String? systemPrompt,
    AgentExecutionMode executionMode = AgentExecutionMode.policy,
    int maxSteps = 8,
    bool enableLocalSshTools = true,
    bool enableLocalS3Tools = true,
    bool enableLocalMemoryTools = true,
    List<String> enabledMcpServerIds = const [],
  }) async {
    final created = await _repository.createEndpoint(
      label: label,
      baseUrl: baseUrl,
      kind: kind,
      model: model,
      apiKey: apiKey,
      systemPrompt: systemPrompt,
      executionMode: executionMode,
      maxSteps: maxSteps,
      enableLocalSshTools: enableLocalSshTools,
      enableLocalS3Tools: enableLocalS3Tools,
      enableLocalMemoryTools: enableLocalMemoryTools,
      enabledMcpServerIds: enabledMcpServerIds,
    );
    _endpoints = await _repository.listEndpoints();
    _selectedEndpointId = created.id;
    _error = null;
    await _loadEndpointState(created.id);
    notifyListeners();
    return created;
  }

  Future<void> deleteSelectedEndpoint() async {
    final ep = selectedEndpoint;
    if (ep == null) return;
    await stopStreaming();
    await _repository.deleteEndpoint(ep.id);
    _endpoints = await _repository.listEndpoints();
    if (_endpoints.isEmpty) {
      _selectedEndpointId = null;
      _conversations = const [];
      _selectedConversationId = null;
      _messages = const [];
      _activeTools = const [];
    } else {
      _selectedEndpointId = _endpoints.first.id;
      await _loadEndpointState(_selectedEndpointId!);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Conversations (Threads) & Compaction
  // ---------------------------------------------------------------------------

  Future<void> newConversation() async {
    final ep = selectedEndpoint;
    if (ep == null) return;
    await stopStreaming();
    _pendingLocalApproval = null;
    _activeTools = await _toolsRegistry.buildToolCatalog(ep);
    final conv = await _repository.createConversation(
      endpointId: ep.id,
      title: 'New conversation',
      toolSnapshotJson: _serializeToolNames(_activeTools),
    );
    _conversations = await _repository.listConversations(ep.id);
    _selectedConversationId = conv.id;
    _messages = const [];
    _error = null;
    notifyListeners();
  }

  Future<void> selectConversation(String conversationId) async {
    await stopStreaming();
    _pendingLocalApproval = null;
    _selectedConversationId = conversationId;
    _messages = await _repository.listMessages(conversationId);
    _error = null;
    notifyListeners();
  }

  Future<void> renameConversation(String conversationId, String title) async {
    final conv = _conversations
        .where((c) => c.id == conversationId)
        .firstOrNull;
    if (conv == null || title.trim().isEmpty) return;
    await _repository.updateConversation(
      conv.copyWith(title: title.trim(), updatedAt: DateTime.now()),
    );
    if (_selectedEndpointId != null) {
      _conversations = await _repository.listConversations(
        _selectedEndpointId!,
      );
    }
    notifyListeners();
  }

  Future<void> deleteConversation(String conversationId) async {
    final ep = selectedEndpoint;
    if (ep == null) return;
    await stopStreaming();
    await _repository.deleteConversation(conversationId);
    await _loadEndpointState(ep.id);
    notifyListeners();
  }

  Future<void> clearChat() async {
    final conv = selectedConversation;
    if (conv == null) return;
    await stopStreaming();
    _pendingLocalApproval = null;
    await _repository.clearConversationMessages(conv.id);
    await _repository.updateConversation(
      conv.copyWith(
        inputTokens: 0,
        outputTokens: 0,
        cacheReadTokens: 0,
        cacheCreationTokens: 0,
        updatedAt: DateTime.now(),
      ),
    );
    _messages = const [];
    _error = null;
    if (_selectedEndpointId != null) {
      _conversations = await _repository.listConversations(
        _selectedEndpointId!,
      );
    }
    notifyListeners();
  }

  /// Compacts older turns in the active conversation into a concise summary block
  /// while keeping the latest 4 messages intact.
  Future<void> compactConversation() async {
    final ep = selectedEndpoint;
    final conv = selectedConversation;
    if (ep == null || conv == null || _messages.length <= 4) return;

    final older = _messages.sublist(0, _messages.length - 4);
    final recent = _messages.sublist(_messages.length - 4);

    final summaryBuf = StringBuffer(
      '[Compacted context — ${older.length} earlier turns]\n',
    );
    for (final m in older) {
      final snippet = m.content.length > 160
          ? '${m.content.substring(0, 160)}...'
          : m.content;
      summaryBuf.writeln('- ${m.role.name}: $snippet');
    }

    await _repository.clearConversationMessages(conv.id);
    final compacted = await _repository.saveMessage(
      endpointId: ep.id,
      conversationId: conv.id,
      role: AgentMessageRole.assistant,
      content: summaryBuf.toString().trim(),
    );

    final rebuilt = <AgentMessage>[compacted];
    for (final m in recent) {
      rebuilt.add(
        await _repository.saveMessage(
          endpointId: ep.id,
          conversationId: conv.id,
          role: m.role,
          content: m.content,
          toolCallId: m.toolCallId,
          toolName: m.toolName,
          toolTarget: m.toolTarget,
          toolInput: m.toolInput,
          toolOutput: m.toolOutput,
          approvalId: m.approvalId,
          approvalStatus: m.approvalStatus,
        ),
      );
    }

    _messages = rebuilt;
    // The real size is known at the next request; until then estimate it
    // (~3.5 chars/token) so the context chip drops right after compacting.
    final chars = rebuilt.fold<int>(
      0,
      (n, m) => n + m.content.length + (m.toolOutput?.length ?? 0),
    );
    await _repository.updateConversation(
      conv.copyWith(contextPromptTokens: (chars / 3.5).ceil()),
    );
    _conversations = await _repository.listConversations(ep.id);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // External MCP Servers
  // ---------------------------------------------------------------------------

  Future<McpProbeResult> probeExternalMcpServer({
    required String url,
    String? authHeader,
  }) {
    return _mcpClient.probeServer(url: url, authHeader: authHeader);
  }

  Future<ExternalMcpServer> addExternalMcpServer({
    required String label,
    required String url,
    String? authHeader,
    ToolPolicy defaultPolicy = ToolPolicy.confirm,
    List<Map<String, dynamic>>? discoveredTools,
  }) async {
    var created = await _repository.createExternalMcpServer(
      label: label,
      url: url,
      authHeader: authHeader,
      defaultPolicy: defaultPolicy,
    );
    if (discoveredTools != null && discoveredTools.isNotEmpty) {
      created = created.copyWith(
        cachedToolsJson: jsonEncode(discoveredTools),
        lastSyncedAt: DateTime.now(),
      );
      await _repository.updateExternalMcpServer(created);
    }
    _mcpServers = await _repository.listExternalMcpServers();
    if (selectedEndpoint != null) {
      _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
    }
    notifyListeners();
    return created;
  }

  /// Globally enable / disable an MCP server (all assistants) and rebuild tools.
  Future<void> setMcpEnabled(ExternalMcpServer server, bool enabled) async {
    await _repository.updateExternalMcpServer(server.copyWith(enabled: enabled));
    _mcpServers = await _repository.listExternalMcpServers();
    if (selectedEndpoint != null) {
      _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
    }
    notifyListeners();
  }

  Future<void> updateExternalMcpServer(ExternalMcpServer server) async {
    await _repository.updateExternalMcpServer(server);
    _mcpServers = await _repository.listExternalMcpServers();
    if (selectedEndpoint != null) {
      _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
    }
    notifyListeners();
  }

  Future<int> syncExternalMcpServerTools(ExternalMcpServer server) async {
    final tools = await _mcpClient.discoverTools(server);
    final updated = server.copyWith(
      cachedToolsJson: jsonEncode(tools),
      lastSyncedAt: DateTime.now(),
    );
    await _repository.updateExternalMcpServer(updated);
    _mcpServers = await _repository.listExternalMcpServers();
    if (selectedEndpoint != null) {
      _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
    }
    notifyListeners();
    return tools.length;
  }

  Future<void> cycleExternalMcpPolicy(ExternalMcpServer server) async {
    await _repository.updateExternalMcpServer(
      server.copyWith(defaultPolicy: server.defaultPolicy.next),
    );
    _mcpServers = await _repository.listExternalMcpServers();
    notifyListeners();
  }

  Future<void> deleteExternalMcpServer(String id) async {
    await _repository.deleteExternalMcpServer(id);
    _mcpServers = await _repository.listExternalMcpServers();
    if (selectedEndpoint != null) {
      _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Streaming & Autonomous Agent Loop
  // ---------------------------------------------------------------------------

  Future<void> stopStreaming() async {
    _stopRequested = true;
    await _activeSub?.cancel();
    _activeSub = null;
    if (_isStreaming) {
      _isStreaming = false;
      notifyListeners();
    }
  }

  Future<void> sendPrompt(
    String rawPrompt, {
    List<AgentAttachment> attachments = const [],
  }) async {
    final ep = selectedEndpoint;
    final conv = selectedConversation;
    final prompt = rawPrompt.trim();
    if (ep == null ||
        conv == null ||
        (prompt.isEmpty && attachments.isEmpty) ||
        _isStreaming) {
      return;
    }

    _error = null;
    _stopRequested = false;
    _pendingLocalApproval = null;

    final displayPrompt = attachments.isEmpty
        ? prompt
        : '${attachments.map((a) => '[${a.isImage ? 'Image' : 'File'}: ${a.name}]').join(' ')}\n$prompt'
              .trim();

    // Auto-title conversation from first user prompt.
    if (_messages.isEmpty && conv.title == 'New conversation') {
      final title = displayPrompt.length > 42
          ? '${displayPrompt.substring(0, 42)}...'
          : displayPrompt;
      await _repository.updateConversation(
        conv.copyWith(title: title, updatedAt: DateTime.now()),
      );
      _conversations = await _repository.listConversations(ep.id);
    }

    final userMsg = await _repository.saveMessage(
      endpointId: ep.id,
      conversationId: conv.id,
      role: AgentMessageRole.user,
      content: displayPrompt,
    );
    _messages = [..._messages, userMsg];
    notifyListeners();

    if (ep.kind == AgentBackendKind.remoteGateway) {
      await _runGatewayTurn(ep, conv, displayPrompt);
    } else {
      _activeTools = await _toolsRegistry.buildToolCatalog(ep);
      await _runHarnessLoop(
        ep,
        conv,
        remainingSteps: ep.maxSteps,
        latestAttachments: attachments,
      );
    }
  }

  /// Runs the local mobile Agent Harness loop (Anthropic or OpenAI-compatible):
  /// streams response -> evaluates tool policies -> runs local/MCP tools -> loops.
  Future<void> _runHarnessLoop(
    AgentEndpoint ep,
    AgentConversation conv, {
    required int remainingSteps,
    List<AgentAttachment> latestAttachments = const [],
  }) async {
    if (remainingSteps <= 0 || _stopRequested) {
      _isStreaming = false;
      notifyListeners();
      return;
    }

    _isStreaming = true;
    notifyListeners();

    final stream = switch (ep.kind) {
      AgentBackendKind.anthropic => _client.streamAnthropic(
        endpoint: ep,
        history: _messages,
        tools: _activeTools,
        latestAttachments: latestAttachments,
      ),
      AgentBackendKind.localOnDevice => _client.streamLocalOnDevice(
        endpoint: ep,
        history: _messages,
        tools: _activeTools,
      ),
      _ => _client.streamOpenAiCompatible(
        endpoint: ep,
        history: _messages,
        tools: _activeTools,
        latestAttachments: latestAttachments,
      ),
    };

    AgentMessage? streamingAssistant;
    final requestedToolCalls = <AgentToolCallEvent>[];

    final completer = Completer<void>();

    var eventChain = Future<void>.value();
    _activeSub = stream.listen(
      (event) {
        eventChain = eventChain.then((_) async {
          switch (event) {
            case AgentTextDeltaEvent(:final delta):
              if (delta.isEmpty) return;
              if (streamingAssistant == null) {
                streamingAssistant = await _repository.saveMessage(
                  endpointId: ep.id,
                  conversationId: conv.id,
                  role: AgentMessageRole.assistant,
                  content: delta,
                );
                _messages = [..._messages, streamingAssistant!];
              } else {
                streamingAssistant = streamingAssistant!.copyWith(
                  content: '${streamingAssistant!.content}$delta',
                );
                await _repository.updateMessage(streamingAssistant!);
                _replaceMessage(streamingAssistant!);
              }
              notifyListeners();

            case AgentToolCallEvent():
              requestedToolCalls.add(event);

            case AgentUsageEvent(
              :final inputTokens,
              :final outputTokens,
              :final cacheReadTokens,
              :final cacheCreationTokens,
            ):
              final current = selectedConversation;
              if (current != null) {
                // Context = size of THIS request's prompt (not a running sum
                // over loop steps). Anthropic sends output in a 2nd event
                // with no input: keep the previous value then.
                final prompt =
                    inputTokens + cacheReadTokens + cacheCreationTokens;
                await _repository.updateConversation(
                  current.copyWith(
                    contextPromptTokens:
                        prompt > 0 ? prompt : current.contextPromptTokens,
                    inputTokens: current.inputTokens + inputTokens,
                    outputTokens: current.outputTokens + outputTokens,
                    cacheReadTokens: current.cacheReadTokens + cacheReadTokens,
                    cacheCreationTokens:
                        current.cacheCreationTokens + cacheCreationTokens,
                    updatedAt: DateTime.now(),
                  ),
                );
                _conversations = await _repository.listConversations(ep.id);
                notifyListeners();
              }

            case AgentErrorEvent(:final message):
              _error = message;
              notifyListeners();

            case AgentDoneEvent():
            case AgentToolResultEvent():
            case AgentApprovalRequestEvent():
              break;
          }
        });
      },
      onError: (Object err) {
        _error = err.toString();
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        eventChain.whenComplete(() {
          if (!completer.isCompleted) completer.complete();
        });
      },
    );

    await completer.future;
    _activeSub = null;

    if (_stopRequested || requestedToolCalls.isEmpty || _error != null) {
      _isStreaming = false;
      notifyListeners();
      return;
    }

    // Option A router: expand `run_tool` into the real tool via BM25 + 1-tool sub-agent.
    final resolvedCalls = <AgentToolCallEvent>[];
    for (final c in requestedToolCalls) {
      if (ep.kind == AgentBackendKind.localOnDevice &&
          c.name == ToolRouter.metaToolName) {
        resolvedCalls.add(await _routeMetaTool(ep, c));
      } else {
        resolvedCalls.add(c);
      }
    }

    // Execute requested tool calls sequentially under the active execution mode.
    for (final call in resolvedCalls) {
      if (_stopRequested) break;
      final toolDef = _activeTools
          .where((t) => t.name == call.name)
          .firstOrNull;

      Map<String, dynamic> args = {};
      try {
        final decoded = jsonDecode(call.input);
        if (decoded is Map<String, dynamic>) args = decoded;
      } catch (_) {
        args = {};
      }

      final callId =
          call.toolCallId ?? 'call_${DateTime.now().microsecondsSinceEpoch}';

      if (toolDef == null) {
        final noMatch = call.name == ToolRouter.noMatchName;
        final msg = await _repository.saveMessage(
          endpointId: ep.id,
          conversationId: conv.id,
          role: AgentMessageRole.tool,
          content: noMatch ? 'run_tool' : call.name,
          toolCallId: callId,
          toolName: noMatch ? 'run_tool' : call.name,
          toolInput: call.input,
          toolOutput: noMatch
              ? 'No matching tool found. ${(jsonDecode(call.input) as Map)['hint']}'
              : 'Error: Tool "${call.name}" is not enabled on this assistant.',
        );
        _messages = [..._messages, msg];
        notifyListeners();
        continue;
      }

      final decision = await _toolsRegistry.evaluatePolicy(
        mode: ep.executionMode,
        tool: toolDef,
        arguments: args,
      );

      if (decision == EffectiveToolDecision.deny) {
        final deniedMsg = await _repository.saveMessage(
          endpointId: ep.id,
          conversationId: conv.id,
          role: AgentMessageRole.tool,
          content: call.name,
          toolCallId: callId,
          toolName: call.name,
          toolInput: call.input,
          toolOutput: 'Permission denied by Noklyr policy (DENY).',
        );
        _messages = [..._messages, deniedMsg];
        notifyListeners();
        continue;
      }

      if (decision == EffectiveToolDecision.confirm) {
        // Pause the autonomous loop and present an interactive Approve/Deny card.
        final approvalMsg = await _repository.saveMessage(
          endpointId: ep.id,
          conversationId: conv.id,
          role: AgentMessageRole.approval,
          content: call.name,
          toolCallId: callId,
          toolName: call.name,
          toolTarget: args['node']?.toString() ?? args['bucket']?.toString(),
          toolInput: call.input,
          approvalId: callId,
          approvalStatus: ApprovalStatus.pending,
        );
        _messages = [..._messages, approvalMsg];
        _pendingLocalApproval = (
          approvalMessage: approvalMsg,
          tool: toolDef,
          arguments: args,
          toolCallId: callId,
          remainingSteps: remainingSteps - 1,
        );
        _isStreaming = false;
        notifyListeners();
        return;
      }

      // Allowed: execute tool directly and feed result into next LLM step.
      final runningMsg = await _repository.saveMessage(
        endpointId: ep.id,
        conversationId: conv.id,
        role: AgentMessageRole.tool,
        content: call.name,
        toolCallId: callId,
        toolName: call.name,
        toolTarget: args['node']?.toString() ?? args['bucket']?.toString(),
        toolInput: call.input,
      );
      _messages = [..._messages, runningMsg];
      notifyListeners();

      final output = await _toolsRegistry.executeTool(toolDef, args);
      final finished = runningMsg.copyWith(toolOutput: output);
      await _repository.updateMessage(finished);
      _replaceMessage(finished);
      notifyListeners();
    }

    // Continue autonomous loop with the new tool_result messages!
    await _runHarnessLoop(ep, conv, remainingSteps: remainingSteps - 1);
  }

  Future<AgentToolCallEvent> _routeMetaTool(
    AgentEndpoint ep,
    AgentToolCallEvent c,
  ) async {
    Map<String, dynamic> meta = {};
    try {
      final d = jsonDecode(c.input);
      if (d is Map<String, dynamic>) meta = d;
    } catch (_) {}
    final query = '${meta['query'] ?? ''} ${meta['task'] ?? ''}';
    final task = (meta['task'] ?? meta['query'] ?? '').toString();
    // If the query names a connected MCP server, only search that server's tools.
    final label = ToolRouter.matchLabel(query, _activeTools);
    HarnessToolDefinition? best;
    if (label != null) {
      final pool = ToolRouter.serverTools(label, _activeTools);
      final rest = ToolRouter.stripLabel(query, label);
      best = rest.isEmpty ? null : ToolRouter.rank(rest, pool).firstOrNull;
      if (best == null) {
        final names = [
          for (final t in pool.take(30))
            t.name.replaceFirst(RegExp(r'^mcp__[^_]+(?:_[^_]+)*?__'), ''),
        ];
        return AgentToolCallEvent(
          toolCallId: c.toolCallId,
          name: ToolRouter.noMatchName,
          input: jsonEncode({
            'query': query.trim(),
            'mcp_servers': [label],
            'hint': 'MCP server "$label" is connected with ${pool.length} tools: '
                '${names.join(', ')}. Call run_tool again with query="$label <tool keywords>".',
          }),
        );
      }
    } else if (ToolRouter.mentionsMcp(query)) {
      // "MCP" without a server name: search only MCP tools, else describe them.
      final pool = ToolRouter.allMcpTools(_activeTools);
      best = ToolRouter.rank(query, pool).firstOrNull;
      if (best == null) {
        final labels = ToolRouter.mcpLabels(_activeTools);
        final issues = _toolsRegistry.mcpIssues;
        final overview = [
          for (final l in labels)
            '"$l" (${ToolRouter.serverTools(l, _activeTools).length} tools)',
        ];
        return AgentToolCallEvent(
          toolCallId: c.toolCallId,
          name: ToolRouter.noMatchName,
          input: jsonEncode({
            'query': query.trim(),
            'mcp_servers': labels,
            'hint': overview.isEmpty
                ? 'No MCP tools are loaded on this assistant.'
                    '${issues.isEmpty ? '' : ' MCP problem: ${issues.join(' | ')}'}'
                : 'Connected MCP servers: ${overview.join(', ')}. '
                    'Tell the user which servers are connected; to use one, call '
                    'run_tool with query="<server name> <tool keywords>".'
                    '${issues.isEmpty ? '' : ' Issues: ${issues.join(' | ')}'}',
          }),
        );
      }
    } else {
      best = ToolRouter.rank(query, _activeTools).firstOrNull;
    }
    if (best == null) {
      final labels = ToolRouter.mcpLabels(_activeTools);
      return AgentToolCallEvent(
        toolCallId: c.toolCallId,
        name: ToolRouter.noMatchName,
        input: jsonEncode({
          'query': query.trim(),
          'mcp_servers': labels,
          'hint': labels.isEmpty
              ? 'No tool matches. No MCP tools are loaded.'
                  '${_toolsRegistry.mcpIssues.isEmpty ? '' : ' MCP problem: ${_toolsRegistry.mcpIssues.join(' | ')}'}'
              : 'No tool matches. Connected MCP servers: ${labels.join(', ')}.',
        }),
      );
    }
    var args = <String, dynamic>{};
    final required = (best.inputSchema['required'] as List?) ?? const [];
    final hasParams =
        ((best.inputSchema['properties'] as Map?)?.isNotEmpty ?? false);
    if (hasParams || required.isNotEmpty) {
      try {
        final reply = await _client.completeLocalOnce(
          endpoint: ep,
          system: ToolRouter.subAgentSystem(best),
          user: task,
        );
        args = ToolRouter.parseArgs(reply);
      } catch (_) {}
    }
    return AgentToolCallEvent(
      toolCallId: c.toolCallId,
      name: best.name,
      input: jsonEncode(args),
    );
  }

  Future<void> _runGatewayTurn(
    AgentEndpoint ep,
    AgentConversation conv,
    String prompt,
  ) async {
    _isStreaming = true;
    notifyListeners();

    AgentMessage? streamingAssistant;
    final stream = _client.sendGatewayPrompt(endpoint: ep, prompt: prompt);

    _activeSub = stream.listen(
      (event) async {
        switch (event) {
          case AgentTextDeltaEvent(:final delta):
            if (delta.isEmpty) return;
            if (streamingAssistant == null) {
              streamingAssistant = await _repository.saveMessage(
                endpointId: ep.id,
                conversationId: conv.id,
                role: AgentMessageRole.assistant,
                content: delta,
              );
              _messages = [..._messages, streamingAssistant!];
            } else {
              streamingAssistant = streamingAssistant!.copyWith(
                content: '${streamingAssistant!.content}$delta',
              );
              await _repository.updateMessage(streamingAssistant!);
              _replaceMessage(streamingAssistant!);
            }
            notifyListeners();

          case AgentToolCallEvent(:final name, :final target, :final input):
            streamingAssistant = null;
            final toolMsg = await _repository.saveMessage(
              endpointId: ep.id,
              conversationId: conv.id,
              role: AgentMessageRole.tool,
              content: name,
              toolName: name,
              toolTarget: target,
              toolInput: input,
            );
            _messages = [..._messages, toolMsg];
            notifyListeners();

          case AgentToolResultEvent(:final output):
            final idx = _messages.lastIndexWhere(
              (m) => m.role == AgentMessageRole.tool && m.toolOutput == null,
            );
            if (idx != -1) {
              final updated = _messages[idx].copyWith(toolOutput: output);
              await _repository.updateMessage(updated);
              _replaceMessage(updated);
              notifyListeners();
            }

          case AgentApprovalRequestEvent(
            :final approvalId,
            :final toolName,
            :final target,
            :final input,
          ):
            streamingAssistant = null;
            final approvalMsg = await _repository.saveMessage(
              endpointId: ep.id,
              conversationId: conv.id,
              role: AgentMessageRole.approval,
              content: toolName,
              toolName: toolName,
              toolTarget: target,
              toolInput: input,
              approvalId: approvalId,
              approvalStatus: ApprovalStatus.pending,
            );
            _messages = [..._messages, approvalMsg];
            notifyListeners();

          case AgentErrorEvent(:final message):
            _error = message;
            _isStreaming = false;
            notifyListeners();

          case AgentDoneEvent():
            _isStreaming = false;
            notifyListeners();

          case AgentUsageEvent():
            break;
        }
      },
      onError: (Object err) {
        _error = err.toString();
        _isStreaming = false;
        notifyListeners();
      },
      onDone: () {
        _isStreaming = false;
        notifyListeners();
      },
    );
  }

  Future<void> respondToApproval(
    AgentMessage approvalMessage, {
    required bool approved,
  }) async {
    final ep = selectedEndpoint;
    final conv = selectedConversation;
    if (ep == null || conv == null || approvalMessage.approvalId == null) {
      return;
    }

    final updated = approvalMessage.copyWith(
      approvalStatus: approved
          ? ApprovalStatus.approved
          : ApprovalStatus.denied,
    );
    await _repository.updateMessage(updated);
    _replaceMessage(updated);
    notifyListeners();

    // Case 1: Local Mobile Harness approval -> execute (or deny) & resume loop!
    final pending = _pendingLocalApproval;
    if (pending != null && pending.approvalMessage.id == approvalMessage.id) {
      _pendingLocalApproval = null;
      final output = approved
          ? await _toolsRegistry.executeTool(pending.tool, pending.arguments)
          : 'User denied execution of ${pending.tool.name}.';

      final toolMsg = await _repository.saveMessage(
        endpointId: ep.id,
        conversationId: conv.id,
        role: AgentMessageRole.tool,
        content: pending.tool.name,
        toolCallId: pending.toolCallId,
        toolName: pending.tool.name,
        toolTarget: approvalMessage.toolTarget,
        toolInput: approvalMessage.toolInput,
        toolOutput: output,
      );
      _messages = [..._messages, toolMsg];
      notifyListeners();

      await _runHarnessLoop(ep, conv, remainingSteps: pending.remainingSteps);
      return;
    }

    // Case 2: Remote Gateway WS approval
    try {
      await _client.sendApprovalDecision(
        endpoint: ep,
        approvalId: approvalMessage.approvalId!,
        approved: approved,
      );
    } catch (e) {
      _error = e.toString();
      notifyListeners();
    }
  }

  void _replaceMessage(AgentMessage updated) {
    final next = [..._messages];
    final idx = next.indexWhere((m) => m.id == updated.id);
    if (idx != -1) {
      next[idx] = updated;
      _messages = next;
    }
  }

  static String _serializeToolNames(List<HarnessToolDefinition> tools) =>
      jsonEncode(tools.map((t) => t.name).toList());

  @override
  void dispose() {
    _activeSub?.cancel();
    _client.closeAll();
    super.dispose();
  }
}
