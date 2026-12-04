import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/harness/runtime_context_builder.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_background_service.dart';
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
    CodeSandbox? codeSandbox,
    HarnessEngine? engine,
    AgentBackgroundService? backgroundService,
  }) : _client = clientService ?? AgentClientService(),
       _mcpClient = mcpClient ?? ExternalMcpClient(),
       _backgroundService =
           backgroundService ??
           AgentBackgroundService(enablePlatformChannel: false) {
    _engine =
        engine ??
        HarnessEngine(
          repository: _repository,
          tools: CodeModeToolHost(
            inner: LocalToolsHost(_toolsRegistry),
            sandbox: codeSandbox ?? WebViewCodeSandbox(),
          ),
          models: ClientModelGateway(_client),
          runtimeContext: RuntimeContextBuilder(registry: _toolsRegistry).build,
        );
  }

  /// Headless agent loop (lib/data/harness); this ViewModel only renders it.
  late final HarnessEngine _engine;

  final AgentRepository _repository;
  final LocalToolsRegistry _toolsRegistry;
  final AgentClientService _client;
  final ExternalMcpClient _mcpClient;
  final AgentBackgroundService _backgroundService;

  List<AgentEndpoint> _endpoints = const [];
  String? _selectedEndpointId;
  List<AgentConversation> _conversations = const [];
  String? _selectedConversationId;
  List<AgentMessage> _messages = const [];
  List<ExternalMcpServer> _mcpServers = const [];
  List<HarnessToolDefinition> _activeTools = const [];

  bool _isLoading = false;
  bool _isStreaming = false;
  String? _streamingStatus;
  String? _liveThinkingText;
  bool _isThinkingLive = false;
  DateTime? _runStartedAt;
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
  bool get isBackgroundSupported => _backgroundService.isPlatformActive;
  String? get streamingStatus => _streamingStatus;
  String? get liveThinkingText => _liveThinkingText;
  bool get isThinkingLive => _isThinkingLive;
  DateTime? get runStartedAt => _runStartedAt;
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

  Future<void> toggleToolCallingMode() async {
    final ep = selectedEndpoint;
    if (ep == null || _isStreaming) return;
    if (ep.kind != AgentBackendKind.anthropic &&
        ep.kind != AgentBackendKind.openAiCompatible) {
      return;
    }
    final updated = ep.copyWith(toolCallingMode: ep.toolCallingMode.toggled);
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

  Future<List<RemoteModelInfo>> fetchAvailableModelsInfo({
    required AgentBackendKind kind,
    required String baseUrl,
    String? apiKey,
  }) {
    return _client.fetchModelsInfo(
      kind: kind,
      baseUrl: baseUrl,
      apiKey: apiKey,
    );
  }

  Future<void> updateSelectedModel(
    String model, {
    int? detectedContextWindow,
  }) async {
    final ep = selectedEndpoint;
    final nextModel = model.trim();
    if (ep == null || nextModel.isEmpty) return;
    final int? nextContextWindow;
    if (detectedContextWindow != null && detectedContextWindow >= 512) {
      nextContextWindow = detectedContextWindow;
    } else if (nextModel != (ep.model ?? '').trim()) {
      // Clear stale manual override so the newly selected model uses its default.
      nextContextWindow = 0;
    } else {
      nextContextWindow = ep.contextWindow;
    }
    final updated = ep.copyWith(
      model: nextModel,
      contextWindow: nextContextWindow,
    );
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
    ToolCallingMode toolCallingMode = ToolCallingMode.code,
    int maxSteps = 0,
    int? contextWindow,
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
      toolCallingMode: toolCallingMode,
      maxSteps: maxSteps,
      contextWindow: contextWindow,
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
        contextPromptTokens: 0,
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

  /// Updates the selected assistant's context window / auto-compaction / output settings.
  Future<void> setContextSettings({
    int? contextWindow,
    bool updateContextWindow = false,
    bool? autoCompactEnabled,
    int? autoCompactThresholdPercent,
    ResponseStyle? responseStyle,
    String? compactionModel,
    bool updateCompactionModel = false,
    int? maxSteps,
  }) async {
    final ep = selectedEndpoint;
    if (ep == null) return;
    // copyWith cannot clear a field: 0 means automatic.
    final nextWindow = updateContextWindow ? (contextWindow ?? 0) : null;
    final nextThreshold = autoCompactThresholdPercent?.clamp(10, 95);
    final trimmedCompactionModel = compactionModel?.trim();
    final clearCompactionModel =
        updateCompactionModel &&
        (trimmedCompactionModel == null || trimmedCompactionModel.isEmpty);
    await _repository.updateEndpoint(
      ep.copyWith(
        contextWindow: nextWindow,
        autoCompactEnabled: autoCompactEnabled,
        autoCompactThresholdPercent: nextThreshold,
        responseStyle: responseStyle,
        compactionModel: clearCompactionModel ? null : trimmedCompactionModel,
        clearCompactionModel: clearCompactionModel,
        maxSteps: maxSteps != null && maxSteps >= 0 ? maxSteps : null,
      ),
    );
    _endpoints = await _repository.listEndpoints();
    notifyListeners();
  }

  /// Sets the selected assistant's context window (null = automatic).
  Future<void> setContextWindow(int? tokens) =>
      setContextSettings(contextWindow: tokens, updateContextWindow: true);

  /// Summarizes older turns with the model (older messages stay visible).
  /// Returns `true` if a compaction summary row was created.
  Future<bool> compactConversation() async {
    final ep = selectedEndpoint;
    final conv = selectedConversation;
    if (ep == null || conv == null || _isStreaming) return false;
    if (ep.kind == AgentBackendKind.remoteGateway) return false;
    return _consumeRun(
      _engine.compactNow(endpoint: ep, conversationId: conv.id),
      conv.id,
    );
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
    await _backgroundService.stopRun();
    if (_isStreaming) {
      _isStreaming = false;
      notifyListeners();
    }
  }

  /// Reloads the selected thread from SQLite so UI stays in sync after
  /// background runs complete while the app was paused.
  Future<void> syncSelectedConversationFromDb() async {
    final convId = _selectedConversationId;
    final epId = _selectedEndpointId;
    if (convId == null) return;
    _messages = await _repository.listMessages(convId);
    if (epId != null) {
      _conversations = await _repository.listConversations(epId);
    }
    notifyListeners();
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

  /// Renders a harness run: upserts messages, refreshes token counters, and
  /// promotes the run to the Android Foreground Service so it finishes cleanly
  /// even if the user leaves the app.
  /// Returns `true` when at least one compaction summary row was emitted.
  Future<bool> _consumeRun(Stream<RunEvent> run, String conversationId) async {
    final assistantLabel = selectedEndpoint?.label ?? 'Agent';
    _isStreaming = true;
    _streamingStatus = null;
    _liveThinkingText = null;
    _isThinkingLive = false;
    _runStartedAt = DateTime.now();
    var compacted = false;
    var finalOutcome = RunOutcome.completed;
    String? lastAssistantText;
    notifyListeners();

    await _backgroundService.startRun(
      assistantLabel: assistantLabel,
      status: 'Réflexion en cours…',
    );

    try {
      await for (final e in run) {
        switch (e) {
          case RunMessage(:final message):
            if (message.role == AgentMessageRole.compaction) {
              compacted = true;
            }
            if (message.role == AgentMessageRole.tool) {
              _backgroundService.updateStatus(
                'Outil : ${message.toolName ?? message.content}',
              );
            } else if (message.role == AgentMessageRole.approval &&
                message.approvalStatus == ApprovalStatus.pending) {
              _backgroundService.updateStatus(
                'Approbation requise : ${message.toolName ?? message.content}',
                force: true,
              );
              _backgroundService.showApprovalPrompt(
                assistantLabel: assistantLabel,
                approvalMessageId: message.id,
                toolName: message.toolName ?? message.content,
                inputPreview: message.toolInput,
              );
            } else if (message.role == AgentMessageRole.assistant &&
                message.content.trim().isNotEmpty) {
              lastAssistantText = message.content;
              _backgroundService.updateStatus('Rédaction de la réponse…');
            }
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
          case RunStatus(:final status):
            _streamingStatus = status;
            if (status != null && status.isNotEmpty) {
              _backgroundService.updateStatus(status, force: true);
            }
          case RunThinking(:final text, :final isStreaming):
            _liveThinkingText = text;
            _isThinkingLive = isStreaming;
            if (isStreaming) {
              _backgroundService.updateStatus('Réflexion en cours…');
            }
          case RunError(:final message):
            _error = message;
            finalOutcome = RunOutcome.error;
          case RunFinished(:final outcome):
            finalOutcome = outcome;
            _isStreaming = false;
            _streamingStatus = null;
            _liveThinkingText = null;
            _isThinkingLive = false;
            _runStartedAt = null;
            if (_selectedEndpointId != null) {
              _conversations = await _repository.listConversations(
                _selectedEndpointId!,
              );
            }
        }
        notifyListeners();
      }
    } finally {
      _isStreaming = false;
      _streamingStatus = null;
      _liveThinkingText = null;
      _isThinkingLive = false;
      _runStartedAt = null;
      await _backgroundService.finishRun(
        assistantLabel: assistantLabel,
        outcome: finalOutcome,
        preview: lastAssistantText,
        errorMessage: _error,
      );
      notifyListeners();
    }
    return compacted;
  }

  Future<void> _runGatewayTurn(
    AgentEndpoint ep,
    AgentConversation conv,
    String prompt,
  ) async {
    _isStreaming = true;
    _liveThinkingText = null;
    _isThinkingLive = false;
    _runStartedAt = DateTime.now();
    notifyListeners();

    await _backgroundService.startRun(
      assistantLabel: ep.label,
      status: 'Connexion à ${ep.label}…',
    );

    AgentMessage? streamingAssistant;
    final gatewayThinking = StringBuffer();
    var bgFinished = false;
    Future<void> finishGatewayBg(RunOutcome outcome) async {
      if (bgFinished) return;
      bgFinished = true;
      await _backgroundService.finishRun(
        assistantLabel: ep.label,
        outcome: outcome,
        preview: streamingAssistant?.content,
        errorMessage: _error,
      );
    }

    final stream = _client.sendGatewayPrompt(endpoint: ep, prompt: prompt);

    _activeSub = stream.listen(
      (event) async {
        switch (event) {
          case AgentTextDeltaEvent(:final delta):
            if (delta.isEmpty) return;
            _isThinkingLive = false;
            _backgroundService.updateStatus('Rédaction de la réponse…');
            if (streamingAssistant == null) {
              streamingAssistant = await _repository.saveMessage(
                endpointId: ep.id,
                conversationId: conv.id,
                role: AgentMessageRole.assistant,
                content: delta,
                reasoningJson: gatewayThinking.isNotEmpty
                    ? jsonEncode({
                        'field': 'thinking',
                        'text': gatewayThinking.toString(),
                      })
                    : null,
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
            _backgroundService.updateStatus('Outil : $name');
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
            _backgroundService.updateStatus(
              'Approbation requise : $toolName',
              force: true,
            );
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
            _backgroundService.showApprovalPrompt(
              assistantLabel: ep.label,
              approvalMessageId: approvalMsg.id,
              toolName: toolName,
              inputPreview: input,
            );
            notifyListeners();

          case AgentReasoningDeltaEvent(:final delta):
            if (delta.isNotEmpty) {
              gatewayThinking.write(delta);
              _liveThinkingText = gatewayThinking.toString();
              _isThinkingLive = true;
              _backgroundService.updateStatus('Réflexion en cours…');
              notifyListeners();
            }

          case AgentReasoningEvent(:final text):
            if (text.isNotEmpty) {
              gatewayThinking
                ..clear()
                ..write(text);
              _liveThinkingText = text;
              _isThinkingLive = false;
              notifyListeners();
            }

          case AgentErrorEvent(:final message):
            _error = message;
            _isStreaming = false;
            _liveThinkingText = null;
            _isThinkingLive = false;
            _runStartedAt = null;
            await finishGatewayBg(RunOutcome.error);
            notifyListeners();

          case AgentDoneEvent():
            _isStreaming = false;
            _liveThinkingText = null;
            _isThinkingLive = false;
            _runStartedAt = null;
            await finishGatewayBg(RunOutcome.completed);
            notifyListeners();

          case AgentUsageEvent():
            break;
        }
      },
      onError: (Object err) async {
        _error = err.toString();
        _isStreaming = false;
        _liveThinkingText = null;
        _isThinkingLive = false;
        _runStartedAt = null;
        await finishGatewayBg(RunOutcome.error);
        notifyListeners();
      },
      onDone: () async {
        _isStreaming = false;
        _liveThinkingText = null;
        _isThinkingLive = false;
        _runStartedAt = null;
        await finishGatewayBg(RunOutcome.completed);
        notifyListeners();
      },
    );
  }

  /// Resolves an approval card directly by DB row ID (used by interactive
  /// Android notification Accept/Deny actions).
  Future<void> respondToApprovalById(
    String approvalMessageId, {
    required bool approved,
  }) async {
    AgentMessage? target =
        _messages.where((m) => m.id == approvalMessageId).firstOrNull;
    if (target == null && _selectedConversationId != null) {
      final rows = await _repository.listMessages(_selectedConversationId!);
      target = rows.where((m) => m.id == approvalMessageId).firstOrNull;
    }
    if (target == null) return;
    await respondToApproval(target, approved: approved);
  }

  Future<void> respondToApproval(
    AgentMessage approvalMessage, {
    required bool approved,
  }) async {
    await _backgroundService.cancelApprovalPrompt();
    final ep = selectedEndpoint;
    final conv = selectedConversation;
    if (ep == null || conv == null || approvalMessage.approvalId == null) {
      return;
    }

    // Harness assistants: resolve in-flight live sub-call approvals first,
    // else record the decision and resume from DB.
    if (ep.kind != AgentBackendKind.remoteGateway) {
      if (await _engine.resolveLiveApproval(
        approvalMessage.id,
        approved: approved,
      )) {
        return;
      }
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
