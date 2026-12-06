import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Model side of the harness: streams one model response for a history, or
/// runs a one-shot completion (summaries, local tool-argument filling).
abstract interface class ModelGateway {
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  });

  Future<String> complete({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  });

  /// One-shot generation on an on-device endpoint (raw local prompt).
  Future<String> completeLocal({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  });
}

typedef LiveApprovalRequester = Future<bool> Function({
  required String toolName,
  required String inputJson,
  String? target,
});

/// Runtime hooks passed to a [ContextualToolHost] during a single tool call.
class ToolExecutionContext {
  const ToolExecutionContext({
    required this.onProgressUpdate,
    required this.requestApproval,
    required this.isCancelled,
    required this.onCancel,
    this.onAttachImage,
    this.alreadyApprovedByUser = false,
  });

  final Future<void> Function(String content) onProgressUpdate;
  final LiveApprovalRequester requestApproval;
  final bool Function() isCancelled;
  final void Function(void Function() cancel) onCancel;
  final void Function(AgentAttachment attachment)? onAttachImage;
  final bool alreadyApprovedByUser;
}

/// Tool side of the harness: catalog, policy decision, execution.
abstract interface class ToolHost {
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint);

  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  );

  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  );

  /// Human-readable MCP problems (disabled servers, discovery failures).
  List<String> get issues;
}

/// Optional extension of [ToolHost] for hosts that augment the system prompt
/// and handle interactive live execution (e.g. Code Mode).
abstract interface class ContextualToolHost implements ToolHost {
  Future<String?> systemPromptSuffix(AgentEndpoint endpoint);

  Future<String> executeWithContext(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
    ToolExecutionContext context,
  );
}

/// [ModelGateway] over the existing [AgentClientService] stream functions.
class ClientModelGateway implements ModelGateway {
  ClientModelGateway(this.client);

  final AgentClientService client;

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) => switch (endpoint.kind) {
    AgentBackendKind.anthropic => client.streamAnthropic(
      endpoint: endpoint,
      history: history,
      tools: tools,
      latestAttachments: attachments,
      systemPromptSuffix: systemPromptSuffix,
      maxTokens: maxTokensOverride,
    ),
    AgentBackendKind.localOnDevice => client.streamLocalOnDevice(
      endpoint: endpoint,
      history: history,
      tools: tools,
    ),
    AgentBackendKind.openAiCompatible => client.streamOpenAiCompatible(
      endpoint: endpoint,
      history: history,
      tools: tools,
      latestAttachments: attachments,
      systemPromptSuffix: systemPromptSuffix,
    ),
    AgentBackendKind.remoteGateway => Stream.value(
      const AgentErrorEvent('Gateway assistants are not run by the harness.'),
    ),
  };

  @override
  Future<String> complete({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) => client.completeOnce(endpoint: endpoint, system: system, user: user);

  @override
  Future<String> completeLocal({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) =>
      client.completeLocalOnce(endpoint: endpoint, system: system, user: user);
}

/// [ToolHost] over [LocalToolsRegistry] (unchanged).
class LocalToolsHost implements ToolHost {
  LocalToolsHost(this.registry);

  final LocalToolsRegistry registry;

  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) =>
      registry.buildToolCatalog(endpoint);

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) => registry.evaluatePolicy(
    mode: endpoint.executionMode,
    tool: tool,
    arguments: arguments,
  );

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) => registry.executeTool(tool, arguments);

  Future<String> executeForEndpoint(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) => registry.executeTool(tool, arguments, callerEndpoint: endpoint);

  @override
  List<String> get issues => registry.mcpIssues;
}
