import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for AI Agent endpoints, multi-turn conversations,
/// external MCP servers, and encrypted local assistant memory.
class AgentRepository {
  AgentRepository({
    required NoklyrDatabase database,
    Uuid? uuid,
  })  : _db = database,
        _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  // ---------------------------------------------------------------------------
  // Endpoints (Assistants)
  // ---------------------------------------------------------------------------

  Future<List<AgentEndpoint>> listEndpoints() async {
    final rows = await (_db.select(_db.agentEndpointsTable)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows.map(_mapEndpoint).toList();
  }

  Future<AgentEndpoint> createEndpoint({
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
  }) async {
    final cleanCompactionModel = compactionModel?.trim();
    final endpoint = AgentEndpoint(
      id: _uuid.v4(),
      label: label.trim(),
      baseUrl: baseUrl.trim(),
      kind: kind,
      model: model?.trim().isEmpty == true ? null : model?.trim(),
      apiKey: apiKey?.trim().isEmpty == true ? null : apiKey?.trim(),
      systemPrompt:
          systemPrompt?.trim().isEmpty == true ? null : systemPrompt?.trim(),
      executionMode: executionMode,
      toolCallingMode: toolCallingMode,
      maxSteps: maxSteps,
      contextWindow: contextWindow,
      autoCompactEnabled: autoCompactEnabled,
      autoCompactThresholdPercent: autoCompactThresholdPercent,
      responseStyle: responseStyle,
      compactionModel:
          (cleanCompactionModel == null || cleanCompactionModel.isEmpty)
          ? null
          : cleanCompactionModel,
      enableLocalSshTools: enableLocalSshTools,
      enableLocalS3Tools: enableLocalS3Tools,
      enableLocalMemoryTools: enableLocalMemoryTools,
      enabledMcpServerIds: enabledMcpServerIds,
      createdAt: DateTime.now(),
    );

    await _db.into(_db.agentEndpointsTable).insert(_toEndpointCompanion(endpoint));
    return endpoint;
  }

  Future<void> updateEndpoint(AgentEndpoint endpoint) async {
    await (_db.update(_db.agentEndpointsTable)
          ..where((t) => t.id.equals(endpoint.id)))
        .write(_toEndpointCompanion(endpoint));
  }

  Future<void> deleteEndpoint(String id) async {
    await (_db.delete(_db.agentMessagesTable)
          ..where((t) => t.endpointId.equals(id)))
        .go();
    await (_db.delete(_db.agentConversationsTable)
          ..where((t) => t.endpointId.equals(id)))
        .go();
    await (_db.delete(_db.agentEndpointsTable)..where((t) => t.id.equals(id)))
        .go();
  }

  // ---------------------------------------------------------------------------
  // Conversations (Threads)
  // ---------------------------------------------------------------------------

  Future<List<AgentConversation>> listConversations(String endpointId) async {
    final rows = await (_db.select(_db.agentConversationsTable)
          ..where((t) => t.endpointId.equals(endpointId))
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
        .get();
    return rows.map(_mapConversation).toList();
  }

  Future<AgentConversation?> getConversation(String id) async {
    final row = await (_db.select(_db.agentConversationsTable)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _mapConversation(row);
  }

  Future<AgentConversation> createConversation({
    required String endpointId,
    String title = 'New conversation',
    String? toolSnapshotJson,
  }) async {
    final now = DateTime.now();
    final conv = AgentConversation(
      id: _uuid.v4(),
      endpointId: endpointId,
      title: title.trim().isEmpty ? 'New conversation' : title.trim(),
      toolSnapshotJson: toolSnapshotJson,
      createdAt: now,
      updatedAt: now,
    );

    await _db
        .into(_db.agentConversationsTable)
        .insert(_toConversationCompanion(conv));
    return conv;
  }

  Future<void> updateConversation(AgentConversation conversation) async {
    await (_db.update(_db.agentConversationsTable)
          ..where((t) => t.id.equals(conversation.id)))
        .write(_toConversationCompanion(conversation));
  }

  Future<void> deleteConversation(String conversationId) async {
    await (_db.delete(_db.agentMessagesTable)
          ..where((t) => t.conversationId.equals(conversationId)))
        .go();
    await (_db.delete(_db.agentConversationsTable)
          ..where((t) => t.id.equals(conversationId)))
        .go();
  }

  // ---------------------------------------------------------------------------
  // Messages
  // ---------------------------------------------------------------------------

  Future<List<AgentMessage>> listMessages(String conversationId) async {
    final rows = await (_db.select(_db.agentMessagesTable)
          ..where((t) => t.conversationId.equals(conversationId))
          // createdAt is stored with 1 s resolution: rowid keeps insertion
          // order between rows of the same second (tool calls of one step).
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.rowId),
          ]))
        .get();
    return rows.map(_mapMessage).toList();
  }

  Future<AgentMessage> saveMessage({
    required String endpointId,
    required String conversationId,
    required AgentMessageRole role,
    required String content,
    String? toolCallId,
    String? toolName,
    String? toolTarget,
    String? toolInput,
    String? toolOutput,
    String? approvalId,
    ApprovalStatus? approvalStatus,
    String? stepId,
    String? reasoningJson,
  }) async {
    final msg = AgentMessage(
      stepId: stepId,
      reasoningJson: reasoningJson,
      id: _uuid.v4(),
      endpointId: endpointId,
      conversationId: conversationId,
      role: role,
      content: content,
      toolCallId: toolCallId,
      toolName: toolName,
      toolTarget: toolTarget,
      toolInput: toolInput,
      toolOutput: toolOutput,
      approvalId: approvalId,
      approvalStatus: approvalStatus,
      createdAt: DateTime.now(),
    );

    await _db.into(_db.agentMessagesTable).insert(_toMessageCompanion(msg));
    return msg;
  }

  Future<void> updateMessage(AgentMessage message) async {
    await (_db.update(_db.agentMessagesTable)
          ..where((t) => t.id.equals(message.id)))
        .write(_toMessageCompanion(message));
  }

  Future<void> clearConversationMessages(String conversationId) async {
    await (_db.delete(_db.agentMessagesTable)
          ..where((t) => t.conversationId.equals(conversationId)))
        .go();
  }

  // ---------------------------------------------------------------------------
  // External MCP Servers
  // ---------------------------------------------------------------------------

  Future<List<ExternalMcpServer>> listExternalMcpServers() async {
    final rows = await (_db.select(_db.externalMcpServersTable)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows.map(_mapMcpServer).toList();
  }

  Future<ExternalMcpServer> createExternalMcpServer({
    required String label,
    required String url,
    String? authHeader,
    ToolPolicy defaultPolicy = ToolPolicy.confirm,
  }) async {
    final server = ExternalMcpServer(
      id: _uuid.v4(),
      label: label.trim(),
      url: url.trim(),
      authHeader: authHeader?.trim().isEmpty == true ? null : authHeader?.trim(),
      defaultPolicy: defaultPolicy,
      createdAt: DateTime.now(),
    );

    await _db
        .into(_db.externalMcpServersTable)
        .insert(_toMcpServerCompanion(server));
    return server;
  }

  Future<void> updateExternalMcpServer(ExternalMcpServer server) async {
    await (_db.update(_db.externalMcpServersTable)
          ..where((t) => t.id.equals(server.id)))
        .write(_toMcpServerCompanion(server));
  }

  Future<void> deleteExternalMcpServer(String id) async {
    await (_db.delete(_db.externalMcpServersTable)
          ..where((t) => t.id.equals(id)))
        .go();
  }

  // ---------------------------------------------------------------------------
  // Persistent Local Assistant Memory (Encrypted in Vault)
  // ---------------------------------------------------------------------------

  Future<List<AgentMemoryEntry>> listMemory() async {
    final rows = await (_db.select(_db.agentMemoryTable)
          ..orderBy([(t) => OrderingTerm.asc(t.key)]))
        .get();
    return rows
        .map(
          (r) => AgentMemoryEntry(
            key: r.key,
            value: r.value,
            updatedAt: r.updatedAt,
          ),
        )
        .toList();
  }

  Future<String?> getMemory(String key) async {
    final row = await (_db.select(_db.agentMemoryTable)
          ..where((t) => t.key.equals(key.trim())))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setMemory(String key, String value) async {
    await _db.into(_db.agentMemoryTable).insertOnConflictUpdate(
          AgentMemoryTableCompanion.insert(
            key: key.trim(),
            value: value,
            updatedAt: DateTime.now(),
          ),
        );
  }

  // ---------------------------------------------------------------------------
  // Mappers
  // ---------------------------------------------------------------------------

  AgentEndpoint _mapEndpoint(AgentEndpointsTableData row) {
    List<String> mcpIds = const [];
    try {
      final decoded = jsonDecode(row.enabledMcpServerIdsJson);
      if (decoded is List) {
        mcpIds = decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {
      mcpIds = const [];
    }

    return AgentEndpoint(
      id: row.id,
      label: row.label,
      baseUrl: row.baseUrl,
      kind: AgentBackendKind.fromName(row.kind),
      model: row.model,
      apiKey: row.apiKey,
      systemPrompt: row.systemPrompt,
      executionMode: AgentExecutionMode.fromName(row.executionMode),
      toolCallingMode: ToolCallingMode.fromName(row.toolCallingMode),
      maxSteps: row.maxSteps,
      enableLocalSshTools: row.enableLocalSshTools,
      enableLocalS3Tools: row.enableLocalS3Tools,
      enableLocalMemoryTools: row.enableLocalMemoryTools,
      enabledMcpServerIds: mcpIds,
      contextWindow: row.contextWindow,
      autoCompactEnabled: row.autoCompactEnabled,
      autoCompactThresholdPercent: row.autoCompactThresholdPercent,
      responseStyle: ResponseStyle.fromName(row.responseStyle),
      compactionModel: row.compactionModel,
      createdAt: row.createdAt,
    );
  }

  AgentEndpointsTableCompanion _toEndpointCompanion(AgentEndpoint ep) {
    final cleanCompactionModel = ep.compactionModel?.trim();
    return AgentEndpointsTableCompanion(
      id: Value(ep.id),
      label: Value(ep.label),
      baseUrl: Value(ep.baseUrl),
      kind: Value(ep.kind.name),
      model: Value(ep.model),
      apiKey: Value(ep.apiKey),
      systemPrompt: Value(ep.systemPrompt),
      executionMode: Value(ep.executionMode.name),
      toolCallingMode: Value(ep.toolCallingMode.name),
      maxSteps: Value(ep.maxSteps),
      contextWindow: Value(ep.contextWindow),
      autoCompactEnabled: Value(ep.autoCompactEnabled),
      autoCompactThresholdPercent: Value(ep.autoCompactThresholdPercent),
      responseStyle: Value(ep.responseStyle.name),
      compactionModel: Value(
        (cleanCompactionModel == null || cleanCompactionModel.isEmpty)
            ? null
            : cleanCompactionModel,
      ),
      enableLocalSshTools: Value(ep.enableLocalSshTools),
      enableLocalS3Tools: Value(ep.enableLocalS3Tools),
      enableLocalMemoryTools: Value(ep.enableLocalMemoryTools),
      enabledMcpServerIdsJson: Value(jsonEncode(ep.enabledMcpServerIds)),
      createdAt: Value(ep.createdAt),
    );
  }

  AgentConversation _mapConversation(AgentConversationsTableData row) =>
      AgentConversation(
        id: row.id,
        endpointId: row.endpointId,
        title: row.title,
        toolSnapshotJson: row.toolSnapshotJson,
        inputTokens: row.inputTokens,
        outputTokens: row.outputTokens,
        cacheReadTokens: row.cacheReadTokens,
        cacheCreationTokens: row.cacheCreationTokens,
        contextPromptTokens: row.contextPromptTokens,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      );

  AgentConversationsTableCompanion _toConversationCompanion(
    AgentConversation c,
  ) =>
      AgentConversationsTableCompanion(
        id: Value(c.id),
        endpointId: Value(c.endpointId),
        title: Value(c.title),
        toolSnapshotJson: Value(c.toolSnapshotJson),
        inputTokens: Value(c.inputTokens),
        outputTokens: Value(c.outputTokens),
        cacheReadTokens: Value(c.cacheReadTokens),
        cacheCreationTokens: Value(c.cacheCreationTokens),
        contextPromptTokens: Value(c.contextPromptTokens),
        createdAt: Value(c.createdAt),
        updatedAt: Value(c.updatedAt),
      );

  AgentMessage _mapMessage(AgentMessagesTableData row) => AgentMessage(
        id: row.id,
        endpointId: row.endpointId,
        conversationId: row.conversationId,
        role: AgentMessageRole.fromName(row.role),
        content: row.content,
        toolCallId: row.toolCallId,
        toolName: row.toolName,
        toolTarget: row.toolTarget,
        toolInput: row.toolInput,
        toolOutput: row.toolOutput,
        approvalId: row.approvalId,
        approvalStatus: row.approvalStatus == null
            ? null
            : ApprovalStatus.fromName(row.approvalStatus!),
        stepId: row.stepId,
        reasoningJson: row.reasoningJson,
        createdAt: row.createdAt,
      );

  AgentMessagesTableCompanion _toMessageCompanion(AgentMessage msg) =>
      AgentMessagesTableCompanion(
        id: Value(msg.id),
        endpointId: Value(msg.endpointId),
        conversationId: Value(msg.conversationId),
        role: Value(msg.role.name),
        content: Value(msg.content),
        toolCallId: Value(msg.toolCallId),
        toolName: Value(msg.toolName),
        toolTarget: Value(msg.toolTarget),
        toolInput: Value(msg.toolInput),
        toolOutput: Value(msg.toolOutput),
        approvalId: Value(msg.approvalId),
        approvalStatus: Value(msg.approvalStatus?.name),
        stepId: Value(msg.stepId),
        reasoningJson: Value(msg.reasoningJson),
        createdAt: Value(msg.createdAt),
      );

  ExternalMcpServer _mapMcpServer(ExternalMcpServersTableData row) =>
      ExternalMcpServer(
        id: row.id,
        label: row.label,
        url: row.url,
        authHeader: row.authHeader,
        defaultPolicy: ToolPolicy.fromName(row.defaultPolicy),
        cachedToolsJson: row.cachedToolsJson,
        lastSyncedAt: row.lastSyncedAt,
        createdAt: row.createdAt,
        enabled: row.enabled,
      );

  ExternalMcpServersTableCompanion _toMcpServerCompanion(
    ExternalMcpServer s,
  ) =>
      ExternalMcpServersTableCompanion(
        id: Value(s.id),
        label: Value(s.label),
        url: Value(s.url),
        authHeader: Value(s.authHeader),
        defaultPolicy: Value(s.defaultPolicy.name),
        cachedToolsJson: Value(s.cachedToolsJson),
        lastSyncedAt: Value(s.lastSyncedAt),
        createdAt: Value(s.createdAt),
        enabled: Value(s.enabled),
      );
}
