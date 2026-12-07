import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_host.dart';
import 'package:noklyr/data/harness/code_mode/code_sandbox.dart';
import 'package:noklyr/data/harness/file_driven_host.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/harness/runtime_context_builder.dart';
import 'package:noklyr/data/plan/plan_service.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/plan_question_repository.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/sandbox/sandbox_service.dart';
import 'package:noklyr/data/services/agent_background_service.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/agent_preferences.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/mcp_oauth_session.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/skills/skill_models.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Title given to a thread before the model names it. French to match the app
/// locale; older rows still carry the English 'New conversation' and count as
/// untitled too.
const defaultConversationTitle = 'Nouvelle conversation';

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
    McpOAuthSession? oauthSession,
    CodeSandbox? codeSandbox,
    NoklyrVfs? vfs,
    this.sandboxService,
    this.sandboxRuntimeManager,
    this.soulService,
    this.skillsService,
    HarnessEngine? engine,
    AgentBackgroundService? backgroundService,
    AgentPreferences? preferences,
    PlanQuestionRepository? planQuestions,
    PlanService? planService,
    NoklyrDatabase? database,
  }) : _mcpOAuth = oauthSession ?? McpOAuthSession(repository: _repository),
       _client = clientService ?? AgentClientService(),
       _preferences = preferences ?? AgentPreferences(),
       _injectedPlanQuestions = planQuestions,
       _planDatabase = database,
       _planService =
           planService ??
           (vfs == null ? null : PlanService(workspace: vfs.workspace)),
       _backgroundService =
           backgroundService ??
           AgentBackgroundService(enablePlatformChannel: false) {
    _mcpClient = mcpClient ?? ExternalMcpClient(oauth: _mcpOAuth);
    final codeModeHost = CodeModeToolHost(
      inner: LocalToolsHost(_toolsRegistry),
      sandbox: codeSandbox ?? WebViewCodeSandbox(),
    );
    final ContextualToolHost toolHost = vfs != null
        ? FileDrivenToolHost(
            vfs: vfs,
            inner: codeModeHost,
            sandboxService: sandboxService,
            // The sink follows the thread that is active when the tool runs.
            questionSink:
                ({
                  required String prompt,
                  required PlanQuestionKind kind,
                  required List<String> options,
                  required bool allowOther,
                }) async {
                  final conversationId = _selectedConversationId;
                  if (conversationId == null) {
                    throw StateError('Aucune conversation active.');
                  }
                  final question = await _questions.createPending(
                    conversationId: conversationId,
                    prompt: prompt,
                    kind: kind,
                    options: options,
                    allowOther: allowOther,
                  );
                  return question.id;
                },
          )
        : codeModeHost;
    _engine =
        engine ??
        HarnessEngine(
          repository: _repository,
          tools: toolHost,
          models: ClientModelGateway(_client),
          soulContext: soulService?.buildSystemPromptSection,
          skillsContext: skillsService?.buildPromptIndex,
          runtimeContext: RuntimeContextBuilder(registry: _toolsRegistry).build,
        );
    _oauthListener = (_, _) {
      unawaited(_reloadMcpServers());
    };
    _mcpOAuth.addCredentialsListener(_oauthListener!);
  }

  /// Headless agent loop (lib/data/harness); this ViewModel only renders it.
  late final HarnessEngine _engine;
  final SandboxService? sandboxService;
  final SandboxRuntimeManager? sandboxRuntimeManager;
  final SoulService? soulService;
  final SkillsService? skillsService;

  Future<List<SkillDocument>> listEnabledSkills() async {
    final svc = skillsService;
    if (svc == null) return const [];
    final all = await svc.listSkills();
    return [for (final s in all) if (s.meta.enabled) s];
  }
  McpOAuthCredentialsListener? _oauthListener;
  bool _disposed = false;

  final AgentRepository _repository;
  final LocalToolsRegistry _toolsRegistry;
  final AgentClientService _client;
  final McpOAuthSession _mcpOAuth;

  /// Registre d'outils exposé à l'UI (catégories d'accès, projet actif).
  LocalToolsRegistry get toolsRegistry => _toolsRegistry;

  /// Recharge le projet actif puis reconstruit le catalogue d'outils : le
  /// périmètre (accès, MCP, politiques) dépend du projet.
  Future<void> refreshActiveProjectScope() async {
    await _toolsRegistry.refreshActiveProject();
    final endpoint = selectedEndpoint;
    if (endpoint != null) {
      _activeTools = await _toolsRegistry.buildToolCatalog(endpoint);
    }
    if (!_disposed) notifyListeners();
  }

  /// Built in the constructor body so the client shares the exact session the
  /// OAuth UI drives (one credential cache, one refresh path).
  late final ExternalMcpClient _mcpClient;
  final AgentBackgroundService _backgroundService;
  final AgentPreferences _preferences;

  /// Plan Mode collaborators. `planQuestions` / `database` are injectable so
  /// tests and the shell can share the app database; without one the questions
  /// live in an in-memory Drift database owned by this ViewModel.
  final PlanQuestionRepository? _injectedPlanQuestions;
  NoklyrDatabase? _planDatabase;
  PlanQuestionRepository? _planQuestions;
  final PlanService? _planService;

  PlanQuestionRepository get _questions =>
      _planQuestions ??=
          _injectedPlanQuestions ??
          PlanQuestionRepository(
            database: _planDatabase ??= NoklyrDatabase.memory(),
          );

  /// Avoids opening a Drift database for assistants that never use Plan Mode.
  bool get _planQuestionsEnabled =>
      _injectedPlanQuestions != null ||
      _planDatabase != null ||
      selectedEndpoint?.toolCallingMode == ToolCallingMode.plan;

  /// The only write the Plan Mode run may perform is `/plans/<slug>.md`.
  static VfsAccessLock planAccessLock() => VfsAccessLock.readOnlyExcept(
    allowedWritePaths: const [],
    allowedWritePrefixes: const ['/plans/'],
  );

  /// Read-only lock for plan assistants, `null` (unrestricted) otherwise.
  /// During an approved-plan run the lock is lifted so the agent can finally
  /// write where the plan says.
  VfsAccessLock? accessLockFor(AgentEndpoint ep) {
    if (_executingApprovedPlan) return null;
    return ep.toolCallingMode == ToolCallingMode.plan
        ? planAccessLock()
        : null;
  }

  /// True only while `approvePlan()` drives the run.
  bool _executingApprovedPlan = false;

  List<AgentEndpoint> _endpoints = const [];
  String? _selectedEndpointId;

  /// Assistant mémorisé (alimente la dictée et la conversation au démarrage).
  String? _defaultEndpointId;
  List<AgentConversation> _conversations = const [];
  String? _selectedConversationId;
  List<AgentMessage> _messages = const [];

  /// Two independent layers:
  /// - [_messages] is the agent's working memory, paged by [_contextPageSize]
  ///   so the model keeps a long history;
  /// - [visibleMessages] is the rendered tail, capped by [_uiPageSize] so a huge
  ///   thread never rebuilds hundreds of cards on every streaming token.
  /// Scrolling up first reveals already-loaded messages (instant), and only hits
  /// the database once that buffer is exhausted.
  static const _contextPageSize = 400;
  static const _uiPageSize = 60;
  int _contextLimit = _contextPageSize;
  int _uiLimit = _uiPageSize;
  int _totalMessages = 0;

  /// Window of messages the chat renders (the newest [_uiLimit]).
  List<AgentMessage> get visibleMessages {
    if (_messages.length <= _uiLimit) return _messages;
    return _messages.sublist(_messages.length - _uiLimit);
  }

  /// Loaded but not yet rendered messages above the window.
  bool get hasHiddenLoaded => _uiLimit < _messages.length;

  /// Messages still in the database, older than the loaded page.
  bool get hasOlderInDb => _messages.length < _totalMessages;

  /// True while anything remains above the rendered window.
  bool get hasOlderMessages => hasHiddenLoaded || hasOlderInDb;

  /// Grow the rendered window, pulling another database page when the loaded
  /// buffer runs out.
  Future<void> loadOlderMessages() async {
    final id = _selectedConversationId;
    if (id == null || !hasOlderMessages) return;
    _uiLimit += _uiPageSize;
    if (!hasHiddenLoaded && hasOlderInDb) {
      _contextLimit += _contextPageSize;
      await _reloadMessages(id);
    }
    notifyListeners();
  }

  Future<void> _reloadMessages(
    String conversationId, {
    bool reset = false,
  }) async {
    if (reset) {
      _contextLimit = _contextPageSize;
      _uiLimit = _uiPageSize;
    }
    _messages = await _repository.listMessages(
      conversationId,
      limit: _contextLimit,
    );
    _totalMessages = await _repository.countMessages(conversationId);
  }

  void _resetVisibleWindow() {
    _contextLimit = _contextPageSize;
    _uiLimit = _uiPageSize;
    _totalMessages = 0;
  }

  /// Plan tracking is per thread: switching thread forgets the written plan and
  /// the question that was on screen.
  void _resetPlanTracking() {
    _lastPlanPath = null;
    _pendingPlanQuestion = null;
    _toolExecutions.clear();
  }

  Future<void> _reloadPendingPlanQuestion() async {
    final conversationId = _selectedConversationId;
    if (conversationId == null || !_planQuestionsEnabled) {
      _pendingPlanQuestion = null;
      return;
    }
    _pendingPlanQuestion = await _questions.pendingForConversation(
      conversationId,
    );
  }

  List<ExternalMcpServer> _mcpServers = const [];
  List<HarnessToolDefinition> _activeTools = const [];

  bool _isLoading = false;
  bool _isStreaming = false;
  String? _streamingStatus;
  String? _liveThinkingText;
  bool _isThinkingLive = false;
  DateTime? _runStartedAt;
  String? _error;

  /// Path of the last plan file written during this thread (`/plans/<slug>.md`),
  /// used by the "Approuver & Exécuter" bar.
  String? _lastPlanPath;
  PlanQuestion? _pendingPlanQuestion;

  /// Latest `RunToolExecution` metadata per tool call, for the chronological
  /// timeline cards. In-memory only: after a restart the cards fall back to
  /// what the persisted [AgentMessage] rows carry.
  final Map<String, ToolExecutionMetadata> _toolExecutions = {};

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

  /// Question the Plan Mode agent is waiting for (most recent pending one).
  PlanQuestion? get pendingPlanQuestion => _pendingPlanQuestion;

  /// Written plan file awaiting approval, or `null` when there is none.
  String? get lastPlanPath => _lastPlanPath;

  /// Structured execution metadata of a tool call, or `null` when unknown.
  ToolExecutionMetadata? toolExecution(String? toolCallId) =>
      toolCallId == null ? null : _toolExecutions[toolCallId];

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

  /// Assistant défini par défaut par l'utilisateur, ou `null` s'il n'y en a pas.
  AgentEndpoint? get defaultEndpoint {
    if (_endpoints.isEmpty) return null;
    for (final e in _endpoints) {
      if (e.id == _defaultEndpointId) return e;
    }
    return null;
  }

  bool isDefaultEndpoint(String endpointId) => endpointId == _defaultEndpointId;

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();
    try {
      _endpoints = await _repository.listEndpoints();
      _mcpServers = await _repository.listExternalMcpServers();
      unawaited(refreshExpiringMcpTokens());
      if (_defaultEndpointId == null) {
        try {
          _defaultEndpointId = await _preferences.defaultEndpointId();
        } catch (e) {
          debugPrint('AgentPreferences: lecture du défaut impossible ($e)');
        }
      }
      if (_endpoints.isNotEmpty) {
        // Restaure l'assistant mémorisé ; à défaut, le premier de la liste.
        final persisted = _endpoints
            .where((e) => e.id == _defaultEndpointId)
            .firstOrNull;
        _selectedEndpointId ??= persisted?.id ?? _endpoints.first.id;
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
        title: defaultConversationTitle,
        toolSnapshotJson: _serializeToolNames(_activeTools),
      );
      _conversations = [created];
    }

    _selectedConversationId = _conversations.first.id;
    _resetPlanTracking();
    await _reloadMessages(_selectedConversationId!, reset: true);
    await _reloadPendingPlanQuestion();
  }

  Future<void> selectEndpoint(String endpointId) async {
    await stopStreaming();
    _selectedEndpointId = endpointId;
    _error = null;
    await _rememberDefault(endpointId);
    await _loadEndpointState(endpointId);
    notifyListeners();
  }

  /// Définit l'assistant par défaut : c'est lui que la dictée, l'overlay
  /// assistant et tout nouveau chat utilisent, y compris après redémarrage.
  Future<void> setDefaultEndpoint(String endpointId) async {
    if (_selectedEndpointId == endpointId) {
      await _rememberDefault(endpointId);
      notifyListeners();
      return;
    }
    await selectEndpoint(endpointId);
  }

  Future<void> _rememberDefault(String endpointId) async {
    _defaultEndpointId = endpointId;
    try {
      await _preferences.setDefaultEndpointId(endpointId);
    } catch (e) {
      debugPrint('AgentPreferences: écriture du défaut impossible ($e)');
    }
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

  /// Active ou désactive globalement l'accès aux outils pour l'assistant courant.
  Future<void> setToolsEnabled(bool enabled) async {
    final ep = selectedEndpoint;
    if (ep == null ||
        _isStreaming ||
        ep.kind == AgentBackendKind.remoteGateway ||
        ep.enableTools == enabled) {
      return;
    }
    final updated = ep.copyWith(enableTools: enabled);
    await _repository.updateEndpoint(updated);
    _endpoints = await _repository.listEndpoints();
    _activeTools = await _toolsRegistry.buildToolCatalog(updated);
    notifyListeners();
  }

  /// Démarre (ou reprend) un tour en Mode Plan pour [goal] : force le mode Plan
  /// sur l'assistant, amorce `/plans/<slug>.md` depuis le gabarit s'il manque,
  /// puis demande à l'agent d'y écrire le plan. Rien n'est exécuté.
  Future<void> startPlan(String goal) async {
    final objective = goal.trim();
    final planService = _planService;
    if (selectedEndpoint == null || objective.isEmpty) return;
    if (planService == null) {
      _error = 'Mode Plan indisponible : aucun workspace local.';
      notifyListeners();
      return;
    }
    var ep = selectedEndpoint!;
    if (ep.toolCallingMode != ToolCallingMode.plan) {
      await _repository.updateEndpoint(
        ep.copyWith(toolCallingMode: ToolCallingMode.plan),
      );
      _endpoints = await _repository.listEndpoints();
      ep = selectedEndpoint ?? ep;
      _activeTools = await _toolsRegistry.buildToolCatalog(ep);
    }

    final slug = PlanService.slugify(objective);
    final path = '/plans/$slug.md';
    try {
      await planService.readPlan(slug);
    } on VfsException catch (e) {
      if (e.code != VfsErrorCode.notFound) {
        _error = 'Lecture du plan impossible : ${e.message}';
        notifyListeners();
        return;
      }
      await planService.writePlan(
        slug,
        planService.buildPlanTemplate(goal: objective, now: DateTime.now()),
      );
    }

    _lastPlanPath = path;
    notifyListeners();
    await sendPrompt(
      'Mode Plan — objectif : $objective\n'
      'Écris le plan complet dans `$path` (étapes ordonnées, fichiers concernés, '
      'risques, critères de vérification). Explore d\'abord en lecture seule ; si une '
      'décision te manque, pose UNE question avec `ask_user`. Ne modifie aucun autre '
      'fichier et n\'exécute rien avant approbation.',
    );
  }

  /// Enregistre la réponse de l'utilisateur à une question `ask_user` persistée,
  /// puis relance la conversation avec cette réponse.
  Future<void> answerPlanQuestion(
    PlanQuestion question, {
    List<String> options = const [],
    String? text,
  }) async {
    final answer = (text ?? '').trim();
    if (options.isEmpty && answer.isEmpty) return;
    final answered = await _questions.answer(
      question.id,
      options: options,
      text: answer.isEmpty ? null : answer,
    );
    _pendingPlanQuestion = null;
    notifyListeners();
    await sendPrompt(
      'Réponse à ta question « ${question.prompt} » : ${answered.answerSummary}',
    );
  }

  /// Exécute le dernier plan écrit : le verrou lecture seule est levé POUR CE
  /// TOUR uniquement, et le mode persisté de l'assistant n'est pas modifié.
  Future<void> approvePlan() async {
    final path = _lastPlanPath;
    final planService = _planService;
    if (path == null || planService == null || _isStreaming) return;
    final slug = path.split('/').last.replaceAll(RegExp(r'\.md$'), '');
    final String content;
    try {
      content = await planService.readPlan(slug);
    } on VfsException catch (e) {
      _error = 'Plan introuvable : ${e.message}';
      notifyListeners();
      return;
    }
    _executingApprovedPlan = true;
    try {
      await sendPrompt(
        'PLAN APPROUVÉ — exécute maintenant le plan `$path`, étape par étape, et '
        'adapte-toi si le code ne correspond plus. Vérifie ton travail (tests/build) '
        'avant de conclure.\n\n$content',
      );
    } finally {
      _executingApprovedPlan = false;
      _lastPlanPath = null;
      notifyListeners();
    }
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
    bool autoCompactEnabled = true,
    int autoCompactThresholdPercent = 80,
    ResponseStyle responseStyle = ResponseStyle.concise,
    String? compactionModel,
    bool enableLocalSshTools = true,
    bool enableLocalS3Tools = true,
    bool enableLocalMemoryTools = true,
    List<String> enabledMcpServerIds = const [],
    Map<String, String> extraHeaders = const {},
    List<String> providerOrder = const [],
    String? visionEndpointId,
    String? visionModel,
    bool enableVisualPreview = true,
    bool enableTools = true,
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
      autoCompactEnabled: autoCompactEnabled,
      autoCompactThresholdPercent: autoCompactThresholdPercent,
      responseStyle: responseStyle,
      compactionModel: compactionModel,
      enableLocalSshTools: enableLocalSshTools,
      enableLocalS3Tools: enableLocalS3Tools,
      enableLocalMemoryTools: enableLocalMemoryTools,
      enabledMcpServerIds: enabledMcpServerIds,
      extraHeaders: extraHeaders,
      providerOrder: providerOrder,
      visionEndpointId: visionEndpointId,
      visionModel: visionModel,
      enableVisualPreview: enableVisualPreview,
      enableTools: enableTools,
    );
    _endpoints = await _repository.listEndpoints();
    _selectedEndpointId = created.id;
    _error = null;
    await _rememberDefault(created.id);
    await _loadEndpointState(created.id);
    notifyListeners();
    return created;
  }

  /// Persists every editable field of an existing assistant and refreshes the
  /// cached list. A `null` [apiKey] keeps the stored key (edit form shows an
  /// empty, obscured field meaning "laisser vide pour conserver").
  Future<AgentEndpoint?> updateEndpoint({
    required String id,
    required String label,
    required String baseUrl,
    required AgentBackendKind kind,
    required AgentExecutionMode executionMode,
    required ToolCallingMode toolCallingMode,
    String? model,
    String? apiKey,
    String? systemPrompt,
    int? maxSteps,
    int? contextWindow,
    bool updateContextWindow = false,
    bool? autoCompactEnabled,
    int? autoCompactThresholdPercent,
    ResponseStyle? responseStyle,
    String? compactionModel,
    bool clearCompactionModel = false,
    bool? enableLocalSshTools,
    bool? enableLocalS3Tools,
    bool? enableLocalMemoryTools,
    List<String>? enabledMcpServerIds,
    Map<String, String>? extraHeaders,
    List<String>? providerOrder,
    String? visionEndpointId,
    bool clearVisionEndpointId = false,
    String? visionModel,
    bool clearVisionModel = false,
    bool? enableVisualPreview,
    bool? enableTools,
  }) async {
    final current = _endpoints.where((e) => e.id == id).firstOrNull;
    if (current == null) return null;
    String? clean(String? value) {
      final trimmed = value?.trim() ?? '';
      return trimmed.isEmpty ? null : trimmed;
    }

    final resolvedVisionId = clearVisionEndpointId
        ? null
        : (clean(visionEndpointId) ?? current.visionEndpointId);
    final resolvedVisionModel = clearVisionModel
        ? null
        : (clean(visionModel) ?? current.visionModel);
    final resolvedCompactionModel = clearCompactionModel
        ? null
        : (clean(compactionModel) ?? current.compactionModel);

    final updated = AgentEndpoint(
      id: current.id,
      createdAt: current.createdAt,
      label: label.trim(),
      baseUrl: baseUrl.trim(),
      kind: kind,
      model: clean(model),
      apiKey: apiKey == null ? current.apiKey : clean(apiKey),
      systemPrompt: clean(systemPrompt),
      executionMode: executionMode,
      toolCallingMode: toolCallingMode,
      maxSteps: maxSteps ?? current.maxSteps,
      contextWindow: updateContextWindow
          ? (contextWindow != null && contextWindow >= 512
                ? contextWindow
                : null)
          : (contextWindow ?? current.contextWindow),
      autoCompactEnabled: autoCompactEnabled ?? current.autoCompactEnabled,
      autoCompactThresholdPercent:
          (autoCompactThresholdPercent ?? current.autoCompactThresholdPercent)
              .clamp(10, 95),
      responseStyle: responseStyle ?? current.responseStyle,
      compactionModel: resolvedCompactionModel,
      enableLocalSshTools: enableLocalSshTools ?? current.enableLocalSshTools,
      enableLocalS3Tools: enableLocalS3Tools ?? current.enableLocalS3Tools,
      enableLocalMemoryTools:
          enableLocalMemoryTools ?? current.enableLocalMemoryTools,
      enabledMcpServerIds: enabledMcpServerIds ?? current.enabledMcpServerIds,
      extraHeaders: extraHeaders ?? current.extraHeaders,
      providerOrder: providerOrder ?? current.providerOrder,
      projectId: current.projectId,
      visionEndpointId: resolvedVisionId,
      visionModel: resolvedVisionModel,
      enableVisualPreview: enableVisualPreview ?? current.enableVisualPreview,
      enableTools: enableTools ?? current.enableTools,
    );
    await _repository.updateEndpoint(updated);
    _endpoints = await _repository.listEndpoints();
    if (_selectedEndpointId == id) {
      _activeTools = await _toolsRegistry.buildToolCatalog(updated);
    }
    notifyListeners();
    return updated;
  }

  Future<void> deleteSelectedEndpoint() async {
    final ep = selectedEndpoint;
    if (ep == null) return;
    await deleteEndpointById(ep.id);
  }

  /// Deletes one assistant. Deleting the active one falls back to the first
  /// remaining assistant; deleting it also clears the persisted default.
  Future<void> deleteEndpointById(String id) async {
    final target = _endpoints.where((e) => e.id == id).firstOrNull;
    if (target == null) return;
    if (_selectedEndpointId == id) await stopStreaming();
    await _repository.deleteEndpoint(id);
    _endpoints = await _repository.listEndpoints();
    if (_defaultEndpointId == id) {
      _defaultEndpointId = null;
      try {
        await _preferences.setDefaultEndpointId(null);
      } catch (e) {
        debugPrint('AgentPreferences: purge du défaut impossible ($e)');
      }
    }
    if (_endpoints.isEmpty) {
      _selectedEndpointId = null;
      _conversations = const [];
      _selectedConversationId = null;
      _messages = const [];
      _resetVisibleWindow();
      _activeTools = const [];
    } else if (_selectedEndpointId == id) {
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
      title: defaultConversationTitle,
      toolSnapshotJson: _serializeToolNames(_activeTools),
    );
    _conversations = await _repository.listConversations(ep.id);
    _selectedConversationId = conv.id;
    _messages = const [];
    _resetVisibleWindow();
    _resetPlanTracking();
    _error = null;
    notifyListeners();
  }

  Future<void> selectConversation(String conversationId) async {
    await stopStreaming();
    _selectedConversationId = conversationId;
    _resetPlanTracking();
    await _reloadMessages(conversationId);
    await _reloadPendingPlanQuestion();
    _error = null;
    notifyListeners();
  }

  /// Resolves the assistant a thread is bound to from the cached endpoint list.
  AgentEndpoint? endpointForConversation(AgentConversation? conversation) {
    if (conversation == null) return null;
    for (final endpoint in _endpoints) {
      if (endpoint.id == conversation.endpointId) return endpoint;
    }
    return null;
  }

  /// Every thread across all assistants, newest activity first.
  Future<List<AgentConversation>> listAllConversations() =>
      _repository.listAllConversations();

  /// Opens a thread whatever assistant owns it: switches the selected
  /// assistant first so the composer, tools and header stay coherent.
  Future<void> openConversation(AgentConversation conversation) async {
    if (_endpoints.every((e) => e.id != conversation.endpointId)) return;
    await stopStreaming();
    if (_selectedEndpointId != conversation.endpointId) {
      _selectedEndpointId = conversation.endpointId;
      if (selectedEndpoint != null) {
        _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
      }
      _conversations = await _repository.listConversations(
        conversation.endpointId,
      );
    }
    _selectedConversationId = conversation.id;
    _resetVisibleWindow();
    _resetPlanTracking();
    await _reloadMessages(conversation.id);
    await _reloadPendingPlanQuestion();
    _error = null;
    notifyListeners();
  }

  /// Rebinds a thread to another assistant and persists it. The open thread
  /// follows the new assistant; its message history is preserved.
  Future<void> reassignConversationEndpoint(
    String conversationId,
    String endpointId,
  ) async {
    if (_endpoints.every((e) => e.id != endpointId)) return;
    await stopStreaming();
    await _repository.updateConversationEndpoint(conversationId, endpointId);
    if (_selectedConversationId == conversationId) {
      _selectedEndpointId = endpointId;
      if (selectedEndpoint != null) {
        _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
      }
      _conversations = await _repository.listConversations(endpointId);
      _selectedConversationId = conversationId;
      await _reloadMessages(conversationId);
    } else if (_selectedEndpointId != null) {
      _conversations = await _repository.listConversations(
        _selectedEndpointId!,
      );
    }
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
    _resetVisibleWindow();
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
    String? visionEndpointId,
    bool updateVisionEndpoint = false,
    String? visionModel,
    bool updateVisionModel = false,
    bool? enableVisualPreview,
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
    final trimmedVisionEndpointId = visionEndpointId?.trim();
    final clearVisionEndpointId =
        updateVisionEndpoint &&
        (trimmedVisionEndpointId == null || trimmedVisionEndpointId.isEmpty);
    final trimmedVisionModel = visionModel?.trim();
    final clearVisionModel =
        updateVisionModel &&
        (trimmedVisionModel == null || trimmedVisionModel.isEmpty);
    final updated = ep.copyWith(
      contextWindow: nextWindow,
      autoCompactEnabled: autoCompactEnabled,
      autoCompactThresholdPercent: nextThreshold,
      responseStyle: responseStyle,
      compactionModel: clearCompactionModel ? null : trimmedCompactionModel,
      clearCompactionModel: clearCompactionModel,
      maxSteps: maxSteps != null && maxSteps >= 0 ? maxSteps : null,
      visionEndpointId: clearVisionEndpointId
          ? null
          : trimmedVisionEndpointId,
      clearVisionEndpointId: clearVisionEndpointId,
      visionModel: clearVisionModel ? null : trimmedVisionModel,
      clearVisionModel: clearVisionModel,
      enableVisualPreview: enableVisualPreview,
    );
    await _repository.updateEndpoint(updated);
    _endpoints = await _repository.listEndpoints();
    if (enableVisualPreview != null) {
      _activeTools = await _toolsRegistry.buildToolCatalog(updated);
    }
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
    ExternalMcpServer? existingServer,
  }) {
    return _mcpClient.probeServer(
      url: url,
      authHeader: authHeader,
      existingServer: existingServer,
    );
  }

  /// Runs the OAuth 2.1 discovery + client registration and returns the
  /// authorize URL the login web view must open for [server].
  Future<McpOAuthAuthorizeRequest> beginMcpOAuth(
    ExternalMcpServer server, {
    String? manualClientId,
    String? manualClientSecret,
    List<String>? manualScopes,
    String? wwwAuthenticate,
  }) => _mcpOAuth.begin(
    server,
    manualClientId: manualClientId,
    manualClientSecret: manualClientSecret,
    manualScopes: manualScopes,
    wwwAuthenticate: wwwAuthenticate,
  );

  /// True when the last silent refresh for [serverId] hit a transient network error.
  bool isMcpOAuthTransientlyFailed(String serverId) =>
      _mcpOAuth.hasTransientRefreshFailure(serverId);

  /// Silently refreshes all connected OAuth MCP servers whose access token is
  /// expired or close to expiry and that hold a refresh token.
  Future<int> refreshExpiringMcpTokens() async {
    if (_disposed) return 0;
    try {
      final count = await _mcpOAuth.refreshExpiringServers(_mcpServers);
      if (count > 0 && !_disposed) {
        await _reloadMcpServers();
      }
      return count;
    } catch (_) {
      return 0;
    }
  }

  /// Refreshes the OAuth access token for [server] using its stored refresh token.
  Future<bool> refreshMcpOAuth(ExternalMcpServer server) async {
    final refreshed = await _mcpOAuth.ensureFresh(server);
    if (refreshed && !_disposed) {
      await _reloadMcpServers();
    }
    return refreshed;
  }

  Future<void> _reloadMcpServers() async {
    if (_disposed) return;
    try {
      _mcpServers = await _repository.listExternalMcpServers();
      if (_disposed) return;
      if (selectedEndpoint != null) {
        _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
      }
      if (!_disposed) notifyListeners();
    } catch (_) {
      // Ignore races when disposing in tests.
    }
  }

  /// Exchanges the loopback [redirect] for tokens, reloads the server rows and
  /// returns the refreshed one (null when it disappeared meanwhile).
  Future<ExternalMcpServer?> completeMcpOAuth(
    ExternalMcpServer server,
    McpOAuthAuthorizeRequest request,
    Uri redirect,
  ) async {
    await _mcpOAuth.complete(server, request, redirect);
    _mcpServers = await _repository.listExternalMcpServers();
    if (selectedEndpoint != null) {
      _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
    }
    notifyListeners();
    return _mcpServers.where((s) => s.id == server.id).firstOrNull;
  }

  /// Forgets the OAuth tokens stored for [serverId] and reloads the rows.
  Future<void> disconnectMcpOAuth(String serverId) async {
    await _mcpOAuth.disconnect(serverId);
    _mcpServers = await _repository.listExternalMcpServers();
    if (selectedEndpoint != null) {
      _activeTools = await _toolsRegistry.buildToolCatalog(selectedEndpoint!);
    }
    notifyListeners();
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
    await _reloadMessages(convId);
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

    var effectivePrompt = prompt;
    String? turnSkillSuffix;
    if (skillsService != null && prompt.startsWith('/')) {
      final resolved = await skillsService!.resolveSlashInvocation(prompt);
      if (resolved != null) {
        effectivePrompt = resolved.cleanedPrompt;
        turnSkillSuffix = resolved.turnSuffix;
      }
    }

    final displayPrompt = attachments.isEmpty
        ? effectivePrompt
        : '${attachments.map((a) => '[${a.isImage ? 'Image' : 'File'}: ${a.name}]').join(' ')}\n$effectivePrompt'
              .trim();

    // Auto-title conversation from first user prompt.
    if (_messages.isEmpty &&
        (conv.title == defaultConversationTitle ||
            conv.title == 'New conversation')) {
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
          turnSystemSuffix: turnSkillSuffix,
          accessLock: accessLockFor(ep),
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

    try {
      await _backgroundService.startRun(
        assistantLabel: assistantLabel,
        status: 'Réflexion en cours…',
      );
      await for (final e in run) {
        switch (e) {
          case RunMessage(:final message):
            if (message.role == AgentMessageRole.compaction) {
              compacted = true;
            }
            if (message.role == AgentMessageRole.tool) {
              _liveThinkingText = null;
              _isThinkingLive = false;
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
          case RunToolExecution(:final metadata):
            _toolExecutions[metadata.toolCallId] = metadata;
            // Plan Mode: remember the plan file the agent just wrote so the
            // "Approuver & Exécuter" bar can target it.
            final path = metadata.path;
            if (metadata.status == ToolExecutionStatus.ok &&
                path != null &&
                path.startsWith('/plans/') &&
                path.endsWith('.md')) {
              _lastPlanPath = path;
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
            if (outcome == RunOutcome.awaitingUserInput) {
              // The turn ended on an `ask_user`: surface the persisted question.
              await _reloadPendingPlanQuestion();
            }
            if (_selectedEndpointId != null) {
              _conversations = await _repository.listConversations(
                _selectedEndpointId!,
              );
            }
        }
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      finalOutcome = RunOutcome.error;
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

          case AgentActivityEvent(:final status):
            if (status.isNotEmpty) {
              _streamingStatus = status;
              _backgroundService.updateStatus(status);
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
    AgentMessage? target = _messages
        .where((m) => m.id == approvalMessageId)
        .firstOrNull;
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
          accessLock: accessLockFor(ep),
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
    _disposed = true;
    final listener = _oauthListener;
    if (listener != null) {
      _mcpOAuth.removeCredentialsListener(listener);
    }
    _activeSub?.cancel();
    _client.closeAll();
    super.dispose();
  }
}