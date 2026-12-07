import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for AI Agent endpoints, multi-turn conversations,
/// external MCP servers, and encrypted local assistant memory.
class AgentRepository {
  AgentRepository({required NoklyrDatabase database, Uuid? uuid})
    : _db = database,
      _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  // ---------------------------------------------------------------------------
  // Endpoints (Assistants)
  // ---------------------------------------------------------------------------

  Future<List<AgentEndpoint>> listEndpoints() async {
    final rows = await (_db.select(
      _db.agentEndpointsTable,
    )..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).get();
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
    Map<String, String> extraHeaders = const {},
    List<String> providerOrder = const [],
    String? projectId,
    String? visionEndpointId,
    String? visionModel,
    bool enableVisualPreview = true,
    bool enableTools = true,
  }) async {
    final cleanCompactionModel = compactionModel?.trim();
    final cleanVisionEndpointId = visionEndpointId?.trim();
    final cleanVisionModel = visionModel?.trim();
    final endpoint = AgentEndpoint(
      id: _uuid.v4(),
      label: label.trim(),
      baseUrl: baseUrl.trim(),
      kind: kind,
      model: model?.trim().isEmpty == true ? null : model?.trim(),
      apiKey: apiKey?.trim().isEmpty == true ? null : apiKey?.trim(),
      systemPrompt: systemPrompt?.trim().isEmpty == true
          ? null
          : systemPrompt?.trim(),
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
      extraHeaders: extraHeaders,
      providerOrder: providerOrder,
      projectId: _cleanProjectId(projectId),
      visionEndpointId:
          (cleanVisionEndpointId == null || cleanVisionEndpointId.isEmpty)
          ? null
          : cleanVisionEndpointId,
      visionModel:
          (cleanVisionModel == null || cleanVisionModel.isEmpty)
          ? null
          : cleanVisionModel,
      enableVisualPreview: enableVisualPreview,
      enableTools: enableTools,
      createdAt: DateTime.now(),
    );

    await _db
        .into(_db.agentEndpointsTable)
        .insert(_toEndpointCompanion(endpoint));
    return endpoint;
  }

  Future<void> updateEndpoint(AgentEndpoint endpoint) async {
    await (_db.update(_db.agentEndpointsTable)
          ..where((t) => t.id.equals(endpoint.id)))
        .write(_toEndpointCompanion(endpoint));
  }

  Future<void> deleteEndpoint(String id) async {
    await (_db.update(_db.agentEndpointsTable)
          ..where((t) => t.visionEndpointId.equals(id)))
        .write(const AgentEndpointsTableCompanion(visionEndpointId: Value(null)));
    await (_db.delete(
      _db.agentMessagesTable,
    )..where((t) => t.endpointId.equals(id))).go();
    await (_db.delete(
      _db.agentConversationsTable,
    )..where((t) => t.endpointId.equals(id))).go();
    await (_db.delete(
      _db.agentEndpointsTable,
    )..where((t) => t.id.equals(id))).go();
  }

  // ---------------------------------------------------------------------------
  // Conversations (Threads)
  // ---------------------------------------------------------------------------

  Future<List<AgentConversation>> listConversations(String endpointId) async {
    final rows =
        await (_db.select(_db.agentConversationsTable)
              ..where((t) => t.endpointId.equals(endpointId))
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();
    return rows.map(_mapConversation).toList();
  }

  /// Lists every thread across all assistants, newest activity first. Powers
  /// the unified conversations sheet where each fil shows its assistant.
  Future<List<AgentConversation>> listAllConversations() async {
    final rows = await (_db.select(
      _db.agentConversationsTable,
    )..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])).get();
    return rows.map(_mapConversation).toList();
  }

  Future<AgentConversation?> getConversation(String id) async {
    final row = await (_db.select(
      _db.agentConversationsTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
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

  /// Rebinds one thread to another assistant. Only the owning endpoint and
  /// activity date change; messages stay untouched so history survives the
  /// switch.
  Future<void> updateConversationEndpoint(
    String conversationId,
    String endpointId,
  ) async {
    await (_db.update(
      _db.agentConversationsTable,
    )..where((t) => t.id.equals(conversationId))).write(
      AgentConversationsTableCompanion(
        endpointId: Value(endpointId),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteConversation(String conversationId) async {
    await (_db.delete(
      _db.agentMessagesTable,
    )..where((t) => t.conversationId.equals(conversationId))).go();
    await (_db.delete(
      _db.agentConversationsTable,
    )..where((t) => t.id.equals(conversationId))).go();
  }

  // ---------------------------------------------------------------------------
  // Messages
  // ---------------------------------------------------------------------------

  Future<List<AgentMessage>> listMessages(
    String conversationId, {
    int? limit,
  }) async {
    final query = _db.select(_db.agentMessagesTable)
      ..where((t) => t.conversationId.equals(conversationId))
      // createdAt is stored with 1 s resolution: rowid keeps insertion
      // order between rows of the same second (tool calls of one step).
      ..orderBy([
        (t) => OrderingTerm.desc(t.createdAt),
        (t) => OrderingTerm.desc(t.rowId),
      ]);
    if (limit != null) query.limit(limit);
    final rows = await query.get();
    // Descending read for the "last N" page, reversed to chronological order.
    return rows.reversed.map(_mapMessage).toList();
  }

  /// Total messages stored for a thread, used to know if older pages remain.
  Future<int> countMessages(String conversationId) async {
    final count = _db.agentMessagesTable.id.count();
    final query = _db.selectOnly(_db.agentMessagesTable)
      ..addColumns([count])
      ..where(_db.agentMessagesTable.conversationId.equals(conversationId));
    final row = await query.getSingle();
    return row.read(count) ?? 0;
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
    await (_db.delete(
      _db.agentMessagesTable,
    )..where((t) => t.conversationId.equals(conversationId))).go();
  }

  // ---------------------------------------------------------------------------
  // External MCP Servers
  // ---------------------------------------------------------------------------

  Future<List<ExternalMcpServer>> listExternalMcpServers() async {
    final rows = await (_db.select(
      _db.externalMcpServersTable,
    )..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).get();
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
      authHeader: authHeader?.trim().isEmpty == true
          ? null
          : authHeader?.trim(),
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
    await (_db.delete(
      _db.externalMcpServersTable,
    )..where((t) => t.id.equals(id))).go();
  }

  /// Stores the OAuth 2.1 credentials of [serverId] (tokens included).
  Future<void> saveExternalMcpOAuth(
    String serverId,
    McpOAuthCredentials credentials,
  ) async {
    await (_db.update(
      _db.externalMcpServersTable,
    )..where((t) => t.id.equals(serverId))).write(
      ExternalMcpServersTableCompanion(
        oauthClientId: Value(credentials.clientId),
        oauthClientSecret: Value(credentials.clientSecret),
        oauthTokenEndpoint: Value(credentials.tokenEndpoint),
        oauthResource: Value(credentials.resource),
        oauthScopes: Value(_encodeScopes(credentials.scopes)),
        oauthAccessToken: Value(credentials.accessToken),
        oauthRefreshToken: Value(credentials.refreshToken),
        oauthExpiresAt: Value(credentials.expiresAt),
        oauthConnectedAt: Value(credentials.connectedAt),
      ),
    );
  }

  /// Forgets the OAuth connection: every OAuth column goes back to null.
  Future<void> clearExternalMcpOAuth(String serverId) async {
    await (_db.update(
      _db.externalMcpServersTable,
    )..where((t) => t.id.equals(serverId))).write(
      const ExternalMcpServersTableCompanion(
        oauthClientId: Value(null),
        oauthClientSecret: Value(null),
        oauthTokenEndpoint: Value(null),
        oauthResource: Value(null),
        oauthScopes: Value(null),
        oauthAccessToken: Value(null),
        oauthRefreshToken: Value(null),
        oauthExpiresAt: Value(null),
        oauthConnectedAt: Value(null),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Persistent Local Assistant Memory (Encrypted in Vault)
  // ---------------------------------------------------------------------------

  Future<List<AgentMemoryEntry>> listMemory() async {
    final rows = await (_db.select(
      _db.agentMemoryTable,
    )..orderBy([(t) => OrderingTerm.asc(t.key)])).get();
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
    final row = await (_db.select(
      _db.agentMemoryTable,
    )..where((t) => t.key.equals(key.trim()))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setMemory(String key, String value) async {
    await _db
        .into(_db.agentMemoryTable)
        .insertOnConflictUpdate(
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

  /// Decodes a JSON object column into headers, tolerating NULL, legacy rows
  /// and malformed payloads (falls back to no extra headers).
  static Map<String, String> _decodeHeaders(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.value != null)
              entry.key.toString(): entry.value.toString(),
        };
      }
    } catch (_) {
      // Corrupt/legacy JSON: behave as if no extra headers were configured.
    }
    return const {};
  }

  /// Decodes a JSON array column into strings, tolerating NULL and malformed
  /// payloads (falls back to an empty list).
  static List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return [
          for (final value in decoded)
            if (value != null) value.toString(),
        ];
      }
    } catch (_) {
      // Corrupt/legacy JSON: behave as if the list were empty.
    }
    return const [];
  }

  /// Normalises an optional project id: blank means "no project" so an empty
  /// picker value never stores a dangling reference.
  static String? _cleanProjectId(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Encodes headers as JSON, dropping blank names/values so an empty settings
  /// field never sends a stray header.
  static String _encodeHeaders(Map<String, String> headers) => jsonEncode({
    for (final entry in headers.entries)
      if (entry.key.trim().isNotEmpty && entry.value.trim().isNotEmpty)
        entry.key.trim(): entry.value.trim(),
  });

  AgentEndpoint _mapEndpoint(AgentEndpointsTableData row) {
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
      enabledMcpServerIds: _decodeStringList(row.enabledMcpServerIdsJson),
      contextWindow: row.contextWindow,
      autoCompactEnabled: row.autoCompactEnabled,
      autoCompactThresholdPercent: row.autoCompactThresholdPercent,
      responseStyle: ResponseStyle.fromName(row.responseStyle),
      compactionModel: row.compactionModel,
      extraHeaders: _decodeHeaders(row.extraHeadersJson),
      providerOrder: _decodeStringList(row.providerOrderJson),
      projectId: row.projectId,
      visionEndpointId: row.visionEndpointId,
      visionModel: row.visionModel,
      enableVisualPreview: row.enableVisualPreview,
      enableTools: row.enableTools,
      createdAt: row.createdAt,
    );
  }

  AgentEndpointsTableCompanion _toEndpointCompanion(AgentEndpoint ep) {
    final cleanCompactionModel = ep.compactionModel?.trim();
    final cleanVisionEndpointId = ep.visionEndpointId?.trim();
    final cleanVisionModel = ep.visionModel?.trim();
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
      extraHeadersJson: Value(_encodeHeaders(ep.extraHeaders)),
      providerOrderJson: Value(
        jsonEncode([
          for (final p in ep.providerOrder)
            if (p.trim().isNotEmpty) p.trim(),
        ]),
      ),
      projectId: Value(_cleanProjectId(ep.projectId)),
      visionEndpointId: Value(
        (cleanVisionEndpointId == null ||
                cleanVisionEndpointId.isEmpty ||
                cleanVisionEndpointId == ep.id)
            ? null
            : cleanVisionEndpointId,
      ),
      visionModel: Value(
        (cleanVisionModel == null || cleanVisionModel.isEmpty)
            ? null
            : cleanVisionModel,
      ),
      enableVisualPreview: Value(ep.enableVisualPreview),
      enableTools: Value(ep.enableTools),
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
  ) => AgentConversationsTableCompanion(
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
        oauth: _mapOAuth(row),
      );

  /// Null until both the client id and a token are stored: a client without a
  /// token has started the flow but is not connected.
  static McpOAuthCredentials? _mapOAuth(ExternalMcpServersTableData row) {
    final clientId = row.oauthClientId;
    final accessToken = row.oauthAccessToken;
    if (clientId == null || accessToken == null) return null;
    return McpOAuthCredentials(
      clientId: clientId,
      clientSecret: row.oauthClientSecret,
      tokenEndpoint: row.oauthTokenEndpoint ?? '',
      resource: row.oauthResource ?? row.url,
      scopes: _decodeScopes(row.oauthScopes),
      accessToken: accessToken,
      refreshToken: row.oauthRefreshToken,
      expiresAt: row.oauthExpiresAt,
      connectedAt: row.oauthConnectedAt ?? row.createdAt,
    );
  }

  /// Scopes travel as one space-separated string, matching the OAuth wire form.
  static String? _encodeScopes(List<String> scopes) {
    final clean = scopes.map((scope) => scope.trim()).where(
      (scope) => scope.isNotEmpty,
    );
    return clean.isEmpty ? null : clean.join(' ');
  }

  static List<String> _decodeScopes(String? raw) => raw == null
      ? const <String>[]
      : raw
            .split(RegExp(r'\s+'))
            .where((scope) => scope.isNotEmpty)
            .toList();

  ExternalMcpServersTableCompanion _toMcpServerCompanion(ExternalMcpServer s) {
    final oauth = s.oauth;
    return ExternalMcpServersTableCompanion(
      id: Value(s.id),
      label: Value(s.label),
      url: Value(s.url),
      authHeader: Value(s.authHeader),
      defaultPolicy: Value(s.defaultPolicy.name),
      cachedToolsJson: Value(s.cachedToolsJson),
      lastSyncedAt: Value(s.lastSyncedAt),
      createdAt: Value(s.createdAt),
      enabled: Value(s.enabled),
      oauthClientId: Value(oauth?.clientId),
      oauthClientSecret: Value(oauth?.clientSecret),
      oauthTokenEndpoint: Value(oauth?.tokenEndpoint),
      oauthResource: Value(oauth?.resource),
      oauthScopes: Value(oauth == null ? null : _encodeScopes(oauth.scopes)),
      oauthAccessToken: Value(oauth?.accessToken),
      oauthRefreshToken: Value(oauth?.refreshToken),
      oauthExpiresAt: Value(oauth?.expiresAt),
      oauthConnectedAt: Value(oauth?.connectedAt),
    );
  }
}
