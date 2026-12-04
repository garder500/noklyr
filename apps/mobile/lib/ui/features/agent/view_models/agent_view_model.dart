import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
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
    HarnessEngine? engine,
  }) : _client = clientService ?? AgentClientService(),
       _mcpClient = mcpClient ?? ExternalMcpClient() {
    _engine =
        engine ??
        HarnessEngine(
          repository: _repository,
          tools: LocalToolsHost(_toolsRegistry),
          models: ClientModelGateway(_client),
        );
  }

  /// Headless agent loop (lib/data/harness); this ViewModel only renders it.
  late final HarnessEngine _engine;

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
  String? _error;

  /// Remote gateway (WS) turn subscription; harness runs go through _engine.
  StreamSubscription<AgentStreamEvent>? _activeSub;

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
    await _repository.updateExternalMcpServer(
      server.copyWith(enabled: enabled),
    );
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
    await _engine.stop();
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

    if (ep.kind == AgentBackendKind.remoteGateway) {
      final userMsg = await _repository.saveMessage(
        endpointId: ep.id,
        conversationId: conv.id,
        role: AgentMessageRole.user,
        content: displayPrompt,
      );
      _messages = [..._messages, userMsg];
      notifyListeners();
      await _runGatewayTurn(ep, conv, displayPrompt);
    } else {
      _activeTools = await _toolsRegistry.buildToolCatalog(ep);
      await _consumeRun(
        _engine.start(
          endpoint: ep,
          conversationId: conv.id,
          prompt: displayPrompt,
          attachments: attachments,
        ),
        conv.id,
      );
    }
  }

  /// Renders a harness run: upserts messages, refreshes token counters.
  Future<void> _consumeRun(Stream<RunEvent> run, String conversationId) async {
    _isStreaming = true;
    notifyListeners();
    await for (final e in run) {
      switch (e) {
        case RunMessage(:final message):
          if (message.conversationId != _selectedConversationId) continue;
          final i = _messages.indexWhere((m) => m.id == message.id);
          _messages = i == -1
              ? [..._messages, message]
              : ([..._messages]..[i] = message);
        case RunConversation(:final conversation):
          _conversations = [
            for (final c in _conversations)
              c.id == conversation.id ? conversation : c,
          ];
        case RunError(:final message):
          _error = message;
        case RunFinished():
          _isStreaming = false;
          if (_selectedEndpointId != null) {
            _conversations = await _repository.listConversations(
              _selectedEndpointId!,
            );
          }
      }
      notifyListeners();
    }
    _isStreaming = false;
    notifyListeners();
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
          case AgentReasoningEvent():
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

    // Harness assistants: the engine records the decision (DB is the source
    // of truth, so this also works for cards left from before a restart).
    if (ep.kind != AgentBackendKind.remoteGateway) {
      await _consumeRun(
        _engine.resume(
          endpoint: ep,
          conversationId: conv.id,
          approvalMessageId: approvalMessage.id,
          approved: approved,
        ),
        conv.id,
      );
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
