import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Unified streaming event emitted by both Agent backends
/// (Remote Gateway WebSocket & OpenAI-compatible SSE).
sealed class AgentStreamEvent {
  const AgentStreamEvent();
}

final class AgentTextDeltaEvent extends AgentStreamEvent {
  const AgentTextDeltaEvent(this.delta);
  final String delta;
}

final class AgentToolCallEvent extends AgentStreamEvent {
  const AgentToolCallEvent({
    required this.name,
    this.target,
    required this.input,
  });
  final String name;
  final String? target;
  final String input;
}

final class AgentToolResultEvent extends AgentStreamEvent {
  const AgentToolResultEvent({
    this.name,
    required this.output,
  });
  final String? name;
  final String output;
}

final class AgentApprovalRequestEvent extends AgentStreamEvent {
  const AgentApprovalRequestEvent({
    required this.approvalId,
    required this.toolName,
    this.target,
    required this.input,
  });
  final String approvalId;
  final String toolName;
  final String? target;
  final String input;
}

final class AgentDoneEvent extends AgentStreamEvent {
  const AgentDoneEvent();
}

final class AgentErrorEvent extends AgentStreamEvent {
  const AgentErrorEvent(this.message);
  final String message;
}

/// Modular AI Agent transport service supporting:
/// 1. OpenAI-compatible HTTP SSE (`/v1/chat/completions`, `stream: true`)
/// 2. Remote Agent Gateway WebSocket (ZeroClaw / custom harness JSON events)
class AgentClientService {
  AgentClientService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Map<String, WebSocket> _sockets = {};

  /// Streams completion events from an OpenAI-compatible HTTP endpoint.
  Stream<AgentStreamEvent> streamOpenAiCompatible({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
  }) async* {
    final uri = _resolveOpenAiUri(endpoint.baseUrl);
    final messages = <Map<String, String>>[
      if (endpoint.systemPrompt != null &&
          endpoint.systemPrompt!.trim().isNotEmpty)
        {'role': 'system', 'content': endpoint.systemPrompt!.trim()},
      for (final msg in history)
        if (msg.role == AgentMessageRole.user ||
            msg.role == AgentMessageRole.assistant)
          {
            'role': msg.role == AgentMessageRole.user ? 'user' : 'assistant',
            'content': msg.content,
          },
    ];

    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json'
      ..headers['Accept'] = 'text/event-stream';

    if (endpoint.apiKey != null && endpoint.apiKey!.trim().isNotEmpty) {
      request.headers['Authorization'] = 'Bearer ${endpoint.apiKey!.trim()}';
    }

    request.body = jsonEncode({
      'model': (endpoint.model == null || endpoint.model!.trim().isEmpty)
          ? 'gpt-4o-mini'
          : endpoint.model!.trim(),
      'stream': true,
      'messages': messages,
    });

    final response = await _http.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      yield AgentErrorEvent('HTTP ${response.statusCode}: $body');
      return;
    }

    final lineStream = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lineStream) {
      final event = parseOpenAiSseLine(line);
      if (event != null) {
        yield event;
        if (event is AgentDoneEvent) return;
      }
    }
    yield const AgentDoneEvent();
  }

  /// Connects (or reuses) a WebSocket to a Remote Agent Gateway and sends a prompt.
  Stream<AgentStreamEvent> sendGatewayPrompt({
    required AgentEndpoint endpoint,
    required String prompt,
  }) async* {
    final ws = await _getOrConnectGateway(endpoint);
    ws.add(
      jsonEncode({
        'type': 'prompt',
        'content': prompt,
        if (endpoint.model != null && endpoint.model!.trim().isNotEmpty)
          'model': endpoint.model!.trim(),
      }),
    );

    final controller = StreamController<AgentStreamEvent>();
    late StreamSubscription<dynamic> sub;
    sub = ws.listen(
      (raw) {
        if (raw is! String) return;
        final event = parseGatewayEvent(raw);
        if (event != null) {
          controller.add(event);
          if (event is AgentDoneEvent || event is AgentErrorEvent) {
            sub.cancel();
            controller.close();
          }
        }
      },
      onError: (Object err) {
        _sockets.remove(endpoint.id);
        controller.add(AgentErrorEvent(err.toString()));
        controller.close();
      },
      onDone: () {
        _sockets.remove(endpoint.id);
        if (!controller.isClosed) {
          controller.add(const AgentDoneEvent());
          controller.close();
        }
      },
    );

    yield* controller.stream;
  }

  /// Sends an explicit user approval or denial back to the Remote Agent Gateway.
  Future<void> sendApprovalDecision({
    required AgentEndpoint endpoint,
    required String approvalId,
    required bool approved,
  }) async {
    final ws = await _getOrConnectGateway(endpoint);
    ws.add(
      jsonEncode({
        'type': 'approval_response',
        'id': approvalId,
        'decision': approved ? 'approve' : 'deny',
      }),
    );
  }

  Future<WebSocket> _getOrConnectGateway(AgentEndpoint endpoint) async {
    final existing = _sockets[endpoint.id];
    if (existing != null && existing.readyState == WebSocket.open) {
      return existing;
    }

    final rawUrl = endpoint.baseUrl.trim();
    final wsUrl = rawUrl.startsWith('http://')
        ? rawUrl.replaceFirst('http://', 'ws://')
        : rawUrl.startsWith('https://')
            ? rawUrl.replaceFirst('https://', 'wss://')
            : rawUrl;

    final headers = <String, dynamic>{
      if (endpoint.apiKey != null && endpoint.apiKey!.trim().isNotEmpty)
        'Authorization': 'Bearer ${endpoint.apiKey!.trim()}',
    };

    final socket = await WebSocket.connect(wsUrl, headers: headers);
    _sockets[endpoint.id] = socket;
    return socket;
  }

  Future<void> closeAll() async {
    for (final s in _sockets.values) {
      await s.close();
    }
    _sockets.clear();
  }

  static Uri _resolveOpenAiUri(String baseUrl) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions')) {
      return Uri.parse(trimmed);
    }
    if (trimmed.endsWith('/v1')) {
      return Uri.parse('$trimmed/chat/completions');
    }
    return Uri.parse('$trimmed/v1/chat/completions');
  }

  /// Pure parser for a single OpenAI SSE `data: ...` line.
  static AgentStreamEvent? parseOpenAiSseLine(String rawLine) {
    final line = rawLine.trim();
    if (!line.startsWith('data:')) return null;
    final payload = line.substring(5).trim();
    if (payload.isEmpty) return null;
    if (payload == '[DONE]') return const AgentDoneEvent();

    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) return null;
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) return null;
      final first = choices.first;
      if (first is! Map<String, dynamic>) return null;
      final delta = first['delta'];
      if (delta is! Map<String, dynamic>) return null;

      final content = delta['content'];
      if (content is String && content.isNotEmpty) {
        return AgentTextDeltaEvent(content);
      }

      final toolCalls = delta['tool_calls'];
      if (toolCalls is List && toolCalls.isNotEmpty) {
        final tc = toolCalls.first;
        if (tc is Map<String, dynamic>) {
          final fn = tc['function'];
          if (fn is Map<String, dynamic> && fn['name'] is String) {
            return AgentToolCallEvent(
              name: fn['name'] as String,
              input: (fn['arguments'] as String?) ?? '',
            );
          }
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Pure parser for a Remote Agent Gateway JSON message.
  static AgentStreamEvent? parseGatewayEvent(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final type = decoded['type'] as String?;

      return switch (type) {
        'text_delta' || 'text' => AgentTextDeltaEvent(
            (decoded['delta'] ?? decoded['content'] ?? '').toString(),
          ),
        'tool_call' => AgentToolCallEvent(
            name: (decoded['tool'] ?? decoded['name'] ?? 'tool').toString(),
            target: decoded['target']?.toString(),
            input: (decoded['input'] ?? decoded['command'] ?? '').toString(),
          ),
        'tool_result' => AgentToolResultEvent(
            name: decoded['tool']?.toString(),
            output: (decoded['output'] ?? decoded['result'] ?? '').toString(),
          ),
        'approval_request' => AgentApprovalRequestEvent(
            approvalId: (decoded['id'] ?? '').toString(),
            toolName: (decoded['tool'] ?? 'tool').toString(),
            target: decoded['target']?.toString(),
            input: (decoded['input'] ?? decoded['command'] ?? '').toString(),
          ),
        'done' => const AgentDoneEvent(),
        'error' => AgentErrorEvent(
            (decoded['message'] ?? 'Agent error').toString(),
          ),
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }
}
