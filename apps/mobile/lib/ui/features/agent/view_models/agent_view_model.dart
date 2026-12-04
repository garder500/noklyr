import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Presentation state & streaming chat orchestration for the Agent tab.
class AgentViewModel extends ChangeNotifier {
  AgentViewModel({
    required this._repository,
    AgentClientService? clientService,
  }) : _client = clientService ?? AgentClientService();

  final AgentRepository _repository;
  final AgentClientService _client;

  List<AgentEndpoint> _endpoints = const [];
  String? _selectedEndpointId;
  List<AgentMessage> _messages = const [];
  bool _isLoading = false;
  bool _isStreaming = false;
  String? _error;
  StreamSubscription<AgentStreamEvent>? _activeSub;

  List<AgentEndpoint> get endpoints => _endpoints;
  List<AgentMessage> get messages => _messages;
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

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();
    try {
      _endpoints = await _repository.listEndpoints();
      if (_endpoints.isNotEmpty) {
        _selectedEndpointId ??= _endpoints.first.id;
        _messages = await _repository.listMessages(_selectedEndpointId!);
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> selectEndpoint(String endpointId) async {
    await stopStreaming();
    _selectedEndpointId = endpointId;
    _error = null;
    _messages = await _repository.listMessages(endpointId);
    notifyListeners();
  }

  Future<AgentEndpoint> addEndpoint({
    required String label,
    required String baseUrl,
    required AgentBackendKind kind,
    String? model,
    String? apiKey,
    String? systemPrompt,
  }) async {
    final created = await _repository.createEndpoint(
      label: label,
      baseUrl: baseUrl,
      kind: kind,
      model: model,
      apiKey: apiKey,
      systemPrompt: systemPrompt,
    );
    _endpoints = await _repository.listEndpoints();
    _selectedEndpointId = created.id;
    _messages = const [];
    _error = null;
    notifyListeners();
    return created;
  }

  Future<void> deleteSelectedEndpoint() async {
    final endpoint = selectedEndpoint;
    if (endpoint == null) return;
    await stopStreaming();
    await _repository.deleteEndpoint(endpoint.id);
    _endpoints = await _repository.listEndpoints();
    _selectedEndpointId = _endpoints.isEmpty ? null : _endpoints.first.id;
    _messages = _selectedEndpointId == null
        ? const []
        : await _repository.listMessages(_selectedEndpointId!);
    notifyListeners();
  }

  Future<void> clearChat() async {
    final endpoint = selectedEndpoint;
    if (endpoint == null) return;
    await stopStreaming();
    await _repository.clearMessages(endpoint.id);
    _messages = const [];
    _error = null;
    notifyListeners();
  }

  Future<void> stopStreaming() async {
    await _activeSub?.cancel();
    _activeSub = null;
    if (_isStreaming) {
      _isStreaming = false;
      notifyListeners();
    }
  }

  Future<void> sendPrompt(String rawPrompt) async {
    final endpoint = selectedEndpoint;
    final prompt = rawPrompt.trim();
    if (endpoint == null || prompt.isEmpty || _isStreaming) return;

    _error = null;
    final userMsg = await _repository.saveMessage(
      endpointId: endpoint.id,
      role: AgentMessageRole.user,
      content: prompt,
    );
    _messages = [..._messages, userMsg];
    _isStreaming = true;
    notifyListeners();

    final stream = endpoint.kind == AgentBackendKind.remoteGateway
        ? _client.sendGatewayPrompt(endpoint: endpoint, prompt: prompt)
        : _client.streamOpenAiCompatible(
            endpoint: endpoint,
            history: _messages,
          );

    AgentMessage? streamingAssistant;

    _activeSub = stream.listen(
      (event) async {
        switch (event) {
          case AgentTextDeltaEvent(:final delta):
            if (delta.isEmpty) return;
            if (streamingAssistant == null) {
              streamingAssistant = await _repository.saveMessage(
                endpointId: endpoint.id,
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
              endpointId: endpoint.id,
              role: AgentMessageRole.tool,
              content: name,
              toolName: name,
              toolTarget: target,
              toolInput: input,
            );
            _messages = [..._messages, toolMsg];
            notifyListeners();

          case AgentToolResultEvent(:final output):
            final lastToolIdx = _messages.lastIndexWhere(
              (m) => m.role == AgentMessageRole.tool && m.toolOutput == null,
            );
            if (lastToolIdx != -1) {
              final updated = _messages[lastToolIdx].copyWith(
                toolOutput: output,
              );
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
              endpointId: endpoint.id,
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
    final endpoint = selectedEndpoint;
    if (endpoint == null || approvalMessage.approvalId == null) return;

    final updated = approvalMessage.copyWith(
      approvalStatus: approved ? ApprovalStatus.approved : ApprovalStatus.denied,
    );
    await _repository.updateMessage(updated);
    _replaceMessage(updated);
    notifyListeners();

    try {
      await _client.sendApprovalDecision(
        endpoint: endpoint,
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

  @override
  void dispose() {
    _activeSub?.cancel();
    _client.closeAll();
    super.dispose();
  }
}
