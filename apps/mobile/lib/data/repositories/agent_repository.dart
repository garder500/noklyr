import 'package:drift/drift.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for AI Agent endpoints and encrypted local chat history.
class AgentRepository {
  AgentRepository({
    required NoklyrDatabase database,
    Uuid? uuid,
  })  : _db = database,
        _uuid = uuid ?? const Uuid();

  final NoklyrDatabase _db;
  final Uuid _uuid;

  // ---------------------------------------------------------------------------
  // Endpoints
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
  }) async {
    final endpoint = AgentEndpoint(
      id: _uuid.v4(),
      label: label.trim(),
      baseUrl: baseUrl.trim(),
      kind: kind,
      model: model?.trim().isEmpty == true ? null : model?.trim(),
      apiKey: apiKey?.trim().isEmpty == true ? null : apiKey?.trim(),
      systemPrompt:
          systemPrompt?.trim().isEmpty == true ? null : systemPrompt?.trim(),
      createdAt: DateTime.now(),
    );

    await _db.into(_db.agentEndpointsTable).insert(
          AgentEndpointsTableCompanion.insert(
            id: endpoint.id,
            label: endpoint.label,
            baseUrl: endpoint.baseUrl,
            kind: endpoint.kind.name,
            model: Value(endpoint.model),
            apiKey: Value(endpoint.apiKey),
            systemPrompt: Value(endpoint.systemPrompt),
            createdAt: endpoint.createdAt,
          ),
        );
    return endpoint;
  }

  Future<void> deleteEndpoint(String id) async {
    await (_db.delete(_db.agentMessagesTable)
          ..where((t) => t.endpointId.equals(id)))
        .go();
    await (_db.delete(_db.agentEndpointsTable)..where((t) => t.id.equals(id)))
        .go();
  }

  // ---------------------------------------------------------------------------
  // Messages
  // ---------------------------------------------------------------------------

  Future<List<AgentMessage>> listMessages(String endpointId) async {
    final rows = await (_db.select(_db.agentMessagesTable)
          ..where((t) => t.endpointId.equals(endpointId))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    return rows.map(_mapMessage).toList();
  }

  Future<AgentMessage> saveMessage({
    required String endpointId,
    required AgentMessageRole role,
    required String content,
    String? toolName,
    String? toolTarget,
    String? toolInput,
    String? toolOutput,
    String? approvalId,
    ApprovalStatus? approvalStatus,
  }) async {
    final msg = AgentMessage(
      id: _uuid.v4(),
      endpointId: endpointId,
      role: role,
      content: content,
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

  Future<void> clearMessages(String endpointId) async {
    await (_db.delete(_db.agentMessagesTable)
          ..where((t) => t.endpointId.equals(endpointId)))
        .go();
  }

  // ---------------------------------------------------------------------------
  // Mappers
  // ---------------------------------------------------------------------------

  AgentEndpoint _mapEndpoint(AgentEndpointsTableData row) => AgentEndpoint(
        id: row.id,
        label: row.label,
        baseUrl: row.baseUrl,
        kind: AgentBackendKind.fromName(row.kind),
        model: row.model,
        apiKey: row.apiKey,
        systemPrompt: row.systemPrompt,
        createdAt: row.createdAt,
      );

  AgentMessage _mapMessage(AgentMessagesTableData row) => AgentMessage(
        id: row.id,
        endpointId: row.endpointId,
        role: AgentMessageRole.fromName(row.role),
        content: row.content,
        toolName: row.toolName,
        toolTarget: row.toolTarget,
        toolInput: row.toolInput,
        toolOutput: row.toolOutput,
        approvalId: row.approvalId,
        approvalStatus: row.approvalStatus == null
            ? null
            : ApprovalStatus.fromName(row.approvalStatus!),
        createdAt: row.createdAt,
      );

  AgentMessagesTableCompanion _toMessageCompanion(AgentMessage msg) =>
      AgentMessagesTableCompanion(
        id: Value(msg.id),
        endpointId: Value(msg.endpointId),
        role: Value(msg.role.name),
        content: Value(msg.content),
        toolName: Value(msg.toolName),
        toolTarget: Value(msg.toolTarget),
        toolInput: Value(msg.toolInput),
        toolOutput: Value(msg.toolOutput),
        approvalId: Value(msg.approvalId),
        approvalStatus: Value(msg.approvalStatus?.name),
        createdAt: Value(msg.createdAt),
      );
}
