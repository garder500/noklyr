import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:noklyr/data/services/tool_router.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Unified streaming event emitted by Anthropic, OpenAI-compatible, and Gateway WS backends.
sealed class AgentStreamEvent {
  const AgentStreamEvent();
}

final class AgentTextDeltaEvent extends AgentStreamEvent {
  const AgentTextDeltaEvent(this.delta);
  final String delta;
}

final class AgentToolCallEvent extends AgentStreamEvent {
  const AgentToolCallEvent({
    this.toolCallId,
    required this.name,
    this.target,
    required this.input,
  });
  final String? toolCallId;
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

final class AgentUsageEvent extends AgentStreamEvent {
  const AgentUsageEvent({
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cacheReadTokens = 0,
    this.cacheCreationTokens = 0,
  });
  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheCreationTokens;
}

final class AgentDoneEvent extends AgentStreamEvent {
  const AgentDoneEvent();
}

final class AgentErrorEvent extends AgentStreamEvent {
  const AgentErrorEvent(this.message);
  final String message;
}

/// Modular AI Agent transport service supporting:
/// 1. Anthropic Messages API (`/v1/messages`, streaming SSE, `tool_use`, 3-breakpoint Prompt Caching)
/// 2. OpenAI-compatible HTTP SSE (`/v1/chat/completions`, `stream: true`, `tool_calls`)
/// 3. Remote Agent Gateway WebSocket (ZeroClaw / custom harness JSON events)
class AgentClientService {
  AgentClientService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Map<String, WebSocket> _sockets = {};

  /// Dynamically fetches available model IDs from an OpenAI-compatible or
  /// Anthropic-compatible `/v1/models` endpoint.
  Future<List<String>> fetchModels({
    required AgentBackendKind kind,
    required String baseUrl,
    String? apiKey,
  }) async {
    if (kind == AgentBackendKind.remoteGateway ||
        kind == AgentBackendKind.localOnDevice) {
      return const [];
    }

    final uri = _resolveModelsUri(baseUrl);
    final headers = <String, String>{
      'Accept': 'application/json',
    };

    final key = apiKey?.trim();
    if (kind == AgentBackendKind.anthropic) {
      headers['anthropic-version'] = '2023-06-01';
      if (key != null && key.isNotEmpty) {
        headers['x-api-key'] = key;
      }
    } else if (key != null && key.isNotEmpty) {
      headers['Authorization'] = 'Bearer $key';
    }

    final response = await _http.get(uri, headers: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.body}');
    }

    return parseModelsListResponse(response.body);
  }

  static Uri _resolveModelsUri(String baseUrl) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/models')) return Uri.parse(trimmed);
    if (trimmed.endsWith('/chat/completions')) {
      return Uri.parse(
        trimmed.replaceFirst(RegExp(r'/chat/completions$'), '/models'),
      );
    }
    if (trimmed.endsWith('/messages')) {
      return Uri.parse(trimmed.replaceFirst(RegExp(r'/messages$'), '/models'));
    }
    if (trimmed.endsWith('/v1')) return Uri.parse('$trimmed/models');
    return Uri.parse('$trimmed/v1/models');
  }

  /// Parses model IDs from OpenAI/Anthropic `{"data": [{"id": ...}]}` or
  /// Ollama `{"models": [{"name": ...}]}` JSON responses.
  static List<String> parseModelsListResponse(String rawJson) {
    final decoded = jsonDecode(rawJson);
    final ids = <String>[];
    if (decoded is Map<String, dynamic>) {
      final data = decoded['data'];
      if (data is List) {
        for (final item in data.whereType<Map<String, dynamic>>()) {
          final id = item['id']?.toString();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
      }
      final models = decoded['models'];
      if (ids.isEmpty && models is List) {
        for (final item in models.whereType<Map<String, dynamic>>()) {
          final name = (item['id'] ?? item['name'])?.toString();
          if (name != null && name.isNotEmpty) ids.add(name);
        }
      }
    }
    ids.sort();
    return ids;
  }

  // ---------------------------------------------------------------------------
  // 1. Anthropic Messages API (with 3-breakpoint Prompt Caching)
  // ---------------------------------------------------------------------------

  /// Builds the Anthropic `/v1/messages` request payload with deterministic
  /// `cache_control: {"type": "ephemeral"}` breakpoints on:
  /// (1) the last tool definition, (2) the system prompt, (3) the penultimate message.
  static Map<String, dynamic> buildAnthropicRequestBody({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    List<HarnessToolDefinition> tools = const [],
    List<AgentAttachment> latestAttachments = const [],
    int maxTokens = 4096,
  }) {
    final systemText = (endpoint.systemPrompt != null &&
            endpoint.systemPrompt!.trim().isNotEmpty)
        ? endpoint.systemPrompt!.trim()
        : 'You are Noklyr, a concise local-first infrastructure & personal AI assistant.';

    final anthropicTools = <Map<String, dynamic>>[];
    for (var i = 0; i < tools.length; i++) {
      anthropicTools.add(
        tools[i].toAnthropicJson(withCacheControl: i == tools.length - 1),
      );
    }

    final messages = <Map<String, dynamic>>[];
    for (final msg in history) {
      switch (msg.role) {
        case AgentMessageRole.user:
          messages.add({
            'role': 'user',
            'content': <Map<String, dynamic>>[
              <String, dynamic>{'type': 'text', 'text': msg.content},
            ],
          });
        case AgentMessageRole.assistant:
          if (msg.content.isNotEmpty) {
            messages.add({
              'role': 'assistant',
              'content': <Map<String, dynamic>>[
                <String, dynamic>{'type': 'text', 'text': msg.content},
              ],
            });
          }
        case AgentMessageRole.tool:
          final callId = msg.toolCallId ?? msg.id;
          Map<String, dynamic> inputObj = {};
          try {
            final decoded = jsonDecode(msg.toolInput ?? '{}');
            if (decoded is Map<String, dynamic>) inputObj = decoded;
          } catch (_) {
            inputObj = {'raw': msg.toolInput ?? ''};
          }
          messages.add({
            'role': 'assistant',
            'content': [
              {
                'type': 'tool_use',
                'id': callId,
                'name': msg.toolName ?? 'tool',
                'input': inputObj,
              },
            ],
          });
          if (msg.toolOutput != null) {
            messages.add({
              'role': 'user',
              'content': [
                {
                  'type': 'tool_result',
                  'tool_use_id': callId,
                  'content': msg.toolOutput!,
                },
              ],
            });
          }
        case AgentMessageRole.approval:
          break;
      }
    }

    // Attach multimodal images/files to the latest user message if provided.
    if (latestAttachments.isNotEmpty && messages.isNotEmpty) {
      final lastUserIdx =
          messages.lastIndexWhere((m) => m['role'] == 'user');
      if (lastUserIdx != -1) {
        final blocks = messages[lastUserIdx]['content'] as List<dynamic>;
        for (final att in latestAttachments) {
          if (att.isImage) {
            blocks.insert(0, <String, dynamic>{
              'type': 'image',
              'source': {
                'type': 'base64',
                'media_type': att.mimeType,
                'data': att.base64Data,
              },
            });
          } else {
            final decoded = utf8.decode(
              base64Decode(att.base64Data),
              allowMalformed: true,
            );
            blocks.insert(0, <String, dynamic>{
              'type': 'text',
              'text': '[Attached file: ${att.name}]\n$decoded',
            });
          }
        }
      }
    }

    // Breakpoint #3: mark the penultimate message block for ephemeral prefix caching.
    if (messages.length >= 2) {
      final targetMsg = messages[messages.length - 2];
      final blocks = targetMsg['content'] as List<dynamic>;
      if (blocks.isNotEmpty && blocks.last is Map<String, dynamic>) {
        (blocks.last as Map<String, dynamic>)['cache_control'] = {
          'type': 'ephemeral',
        };
      }
    }

    return {
      'model': (endpoint.model == null || endpoint.model!.trim().isEmpty)
          ? 'claude-sonnet-4-6'
          : endpoint.model!.trim(),
      'max_tokens': maxTokens,
      'stream': true,
      'system': [
        {
          'type': 'text',
          'text': systemText,
          'cache_control': {'type': 'ephemeral'},
        },
      ],
      if (anthropicTools.isNotEmpty) 'tools': anthropicTools,
      'messages': messages,
    };
  }

  Stream<AgentStreamEvent> streamAnthropic({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    List<HarnessToolDefinition> tools = const [],
    List<AgentAttachment> latestAttachments = const [],
  }) async* {
    final uri = _resolveAnthropicUri(endpoint.baseUrl);
    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json'
      ..headers['Accept'] = 'text/event-stream'
      ..headers['anthropic-version'] = '2023-06-01';

    if (endpoint.apiKey != null && endpoint.apiKey!.trim().isNotEmpty) {
      request.headers['x-api-key'] = endpoint.apiKey!.trim();
    }

    request.body = jsonEncode(
      buildAnthropicRequestBody(
        endpoint: endpoint,
        history: history,
        tools: tools,
        latestAttachments: latestAttachments,
      ),
    );

    final response = await _http.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      yield AgentErrorEvent('Anthropic HTTP ${response.statusCode}: $body');
      return;
    }

    String? activeToolId;
    String? activeToolName;
    final activeToolInputBuf = StringBuffer();

    final lineStream = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final rawLine in lineStream) {
      final line = rawLine.trim();
      if (!line.startsWith('data:')) continue;
      final payload = line.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;

      try {
        final decoded = jsonDecode(payload);
        if (decoded is! Map<String, dynamic>) continue;
        final type = decoded['type'] as String?;

        switch (type) {
          case 'message_start':
            final msg = decoded['message'];
            if (msg is Map<String, dynamic> && msg['usage'] is Map<String, dynamic>) {
              final u = msg['usage'] as Map<String, dynamic>;
              yield AgentUsageEvent(
                inputTokens: (u['input_tokens'] as num?)?.toInt() ?? 0,
                outputTokens: (u['output_tokens'] as num?)?.toInt() ?? 0,
                cacheReadTokens:
                    (u['cache_read_input_tokens'] as num?)?.toInt() ?? 0,
                cacheCreationTokens:
                    (u['cache_creation_input_tokens'] as num?)?.toInt() ?? 0,
              );
            }

          case 'content_block_start':
            final block = decoded['content_block'];
            if (block is Map<String, dynamic> && block['type'] == 'tool_use') {
              activeToolId = block['id']?.toString();
              activeToolName = block['name']?.toString();
              activeToolInputBuf.clear();
            }

          case 'content_block_delta':
            final delta = decoded['delta'];
            if (delta is Map<String, dynamic>) {
              if (delta['type'] == 'text_delta') {
                final text = delta['text']?.toString() ?? '';
                if (text.isNotEmpty) yield AgentTextDeltaEvent(text);
              } else if (delta['type'] == 'input_json_delta') {
                activeToolInputBuf.write(delta['partial_json']?.toString() ?? '');
              }
            }

          case 'content_block_stop':
            if (activeToolName != null) {
              yield AgentToolCallEvent(
                toolCallId: activeToolId,
                name: activeToolName,
                input: activeToolInputBuf.isEmpty
                    ? '{}'
                    : activeToolInputBuf.toString(),
              );
              activeToolId = null;
              activeToolName = null;
              activeToolInputBuf.clear();
            }

          case 'message_delta':
            final u = decoded['usage'];
            if (u is Map<String, dynamic>) {
              yield AgentUsageEvent(
                outputTokens: (u['output_tokens'] as num?)?.toInt() ?? 0,
              );
            }

          case 'message_stop':
            yield const AgentDoneEvent();
            return;

          case 'error':
            final err = decoded['error'];
            yield AgentErrorEvent(err?.toString() ?? 'Anthropic stream error');
            return;
        }
      } catch (_) {
        // Ignore non-JSON SSE keepalives.
      }
    }
    yield const AgentDoneEvent();
  }

  // ---------------------------------------------------------------------------
  // 2. OpenAI-Compatible HTTP SSE (with tool calling & usage)
  // ---------------------------------------------------------------------------

  Stream<AgentStreamEvent> streamOpenAiCompatible({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    List<HarnessToolDefinition> tools = const [],
    List<AgentAttachment> latestAttachments = const [],
  }) async* {
    final uri = _resolveOpenAiUri(endpoint.baseUrl);
    final messages = <Map<String, dynamic>>[
      if (endpoint.systemPrompt != null &&
          endpoint.systemPrompt!.trim().isNotEmpty)
        {'role': 'system', 'content': endpoint.systemPrompt!.trim()},
      for (final msg in history)
        if (msg.role == AgentMessageRole.user)
          {'role': 'user', 'content': msg.content}
        else if (msg.role == AgentMessageRole.assistant)
          {'role': 'assistant', 'content': msg.content}
        else if (msg.role == AgentMessageRole.tool) ...[
          {
            'role': 'assistant',
            'content': null,
            'tool_calls': [
              {
                'id': msg.toolCallId ?? msg.id,
                'type': 'function',
                'function': {
                  'name': msg.toolName ?? 'tool',
                  'arguments': msg.toolInput ?? '{}',
                },
              },
            ],
          },
          if (msg.toolOutput != null)
            {
              'role': 'tool',
              'tool_call_id': msg.toolCallId ?? msg.id,
              'content': msg.toolOutput!,
            },
        ],
    ];

    if (latestAttachments.isNotEmpty) {
      final lastUserIdx = messages.lastIndexWhere((m) => m['role'] == 'user');
      if (lastUserIdx != -1) {
        final textContent = messages[lastUserIdx]['content']?.toString() ?? '';
        final parts = <Map<String, dynamic>>[
          for (final att in latestAttachments)
            if (att.isImage)
              {
                'type': 'image_url',
                'image_url': {
                  'url': 'data:${att.mimeType};base64,${att.base64Data}',
                },
              }
            else
              {
                'type': 'text',
                'text':
                    '[Attached file: ${att.name}]\n${utf8.decode(base64Decode(att.base64Data), allowMalformed: true)}',
              },
          {'type': 'text', 'text': textContent},
        ];
        messages[lastUserIdx] = {'role': 'user', 'content': parts};
      }
    }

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
      'stream_options': {'include_usage': true},
      'messages': messages,
      if (tools.isNotEmpty)
        'tools': tools.map((t) => t.toOpenAiJson()).toList(),
    });

    final response = await _http.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      yield AgentErrorEvent('HTTP ${response.statusCode}: $body');
      return;
    }

    // Accumulate streamed OpenAI tool_calls by index before emitting complete calls.
    final pendingCalls = <int, ({String id, String name, StringBuffer args})>{};

    final lineStream = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lineStream) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('data:')) continue;
      final payload = trimmed.substring(5).trim();
      if (payload.isEmpty) continue;
      if (payload == '[DONE]') break;

      try {
        final decoded = jsonDecode(payload);
        if (decoded is! Map<String, dynamic>) continue;

        final usage = decoded['usage'];
        if (usage is Map<String, dynamic>) {
          final details = usage['prompt_tokens_details'];
          final openAiCached = details is Map<String, dynamic>
              ? (details['cached_tokens'] as num?)?.toInt() ?? 0
              : 0;
          // DeepSeek reports cache hits via `prompt_cache_hit_tokens`.
          final deepSeekCached =
              (usage['prompt_cache_hit_tokens'] as num?)?.toInt() ?? 0;
          final cached =
              openAiCached > 0 ? openAiCached : deepSeekCached;
          yield AgentUsageEvent(
            inputTokens: (usage['prompt_tokens'] as num?)?.toInt() ?? 0,
            outputTokens: (usage['completion_tokens'] as num?)?.toInt() ?? 0,
            cacheReadTokens: cached,
          );
        }

        final choices = decoded['choices'];
        if (choices is! List || choices.isEmpty) continue;
        final delta = (choices.first as Map<String, dynamic>)['delta'];
        if (delta is! Map<String, dynamic>) continue;

        final content = delta['content'];
        if (content is String && content.isNotEmpty) {
          yield AgentTextDeltaEvent(content);
        }

        final toolCalls = delta['tool_calls'];
        if (toolCalls is List) {
          for (final tc in toolCalls.whereType<Map<String, dynamic>>()) {
            final idx = (tc['index'] as num?)?.toInt() ?? 0;
            final fn = tc['function'] as Map<String, dynamic>?;
            final existing = pendingCalls[idx];
            if (existing == null) {
              pendingCalls[idx] = (
                id: tc['id']?.toString() ?? 'call_$idx',
                name: fn?['name']?.toString() ?? 'tool',
                args: StringBuffer(fn?['arguments']?.toString() ?? ''),
              );
            } else {
              if (fn?['arguments'] != null) {
                existing.args.write(fn!['arguments'].toString());
              }
            }
          }
        }
      } catch (_) {
        continue;
      }
    }

    for (final entry in pendingCalls.values) {
      yield AgentToolCallEvent(
        toolCallId: entry.id,
        name: entry.name,
        input: entry.args.isEmpty ? '{}' : entry.args.toString(),
      );
    }
    yield const AgentDoneEvent();
  }

  // ---------------------------------------------------------------------------
  // 2b. On-Device Local LLM (Google AI Edge MediaPipe `tasks-genai` / AICore)
  // ---------------------------------------------------------------------------

  /// One-shot local generation (used by the 1-tool sub-agent).
  Future<String> completeLocalOnce({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async {
    final path = endpoint.baseUrl.trim();
    final lower = '$path ${endpoint.model ?? ''}'.toLowerCase();
    final String prompt;
    if (lower.endsWith('.litertlm')) {
      prompt = '$system\n\nUser: $user\nAssistant:';
    } else if (lower.contains('gemma')) {
      prompt = '<start_of_turn>user\n$system\n\n$user<end_of_turn>\n<start_of_turn>model\n';
    } else {
      prompt = '<|im_start|>system\n$system<|im_end|>\n<|im_start|>user\n$user<|im_end|>\n<|im_start|>assistant\n';
    }
    final buf = StringBuffer();
    const ch = EventChannel('com.noklyr.app/local_llm_stream');
    await for (final chunk
        in ch.receiveBroadcastStream({'modelPath': path, 'prompt': prompt})) {
      final t = chunk?.toString() ?? '';
      if (t.contains('<|im_end|>') || t.contains('<end_of_turn>')) {
        buf.write(t.replaceAll('<|im_end|>', '').replaceAll('<end_of_turn>', ''));
        break;
      }
      buf.write(t);
      if (buf.length > 2000) break;
    }
    return buf.toString();
  }

  Stream<AgentStreamEvent> streamLocalOnDevice({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    List<HarnessToolDefinition> tools = const [],
  }) async* {
    if (!Platform.isAndroid) {
      yield const AgentErrorEvent(
        'On-device Gemma / LiteRT inference is only available on Android.',
      );
      return;
    }

    final lowerModel = '${endpoint.baseUrl} ${endpoint.model ?? ''}'.toLowerCase();
    final isLiteRtLm = lowerModel.endsWith('.litertlm') ||
        endpoint.baseUrl.toLowerCase().endsWith('.litertlm');
    final isGemma = lowerModel.contains('gemma');

    // Compact Noklyr system prompt + key tool schemas for small on-device models
    final sysBuf = StringBuffer(
      endpoint.systemPrompt?.trim().isNotEmpty == true
          ? endpoint.systemPrompt!.trim()
          : 'You are Noklyr, a concise local-first mobile assistant running on-device. '
              'Answer clearly in the user\'s language without inventing fake facts.',
    );

    if (tools.isNotEmpty) {
      // Option A: a single meta-tool keeps the small-model context tiny.
      sysBuf.write(
        '\n\nTo use any Noklyr tool (ssh, storage, web, memory, reminders, games...), output ONLY:\n'
        '<tool_call>{"name":"run_tool","arguments":{"query":"keywords","task":"what to do"}}</tool_call>\n'
        '${ToolRouter.mcpLabels(tools).isEmpty ? '' : 'You ARE connected to these MCP servers (their tools are reachable through run_tool): ${ToolRouter.mcpLabels(tools).join(', ')}. '}'
        'For an MCP tool, put the MCP server name + tool keywords in "query". '
        'If the user asks about MCP or what you can do, call run_tool instead of saying you do not know.\n'
        'Otherwise answer normally.',
      );
    }

    final promptBuf = StringBuffer();
    if (isLiteRtLm) {
      // LiteRT-LM applies Gemma 4's native chat template automatically.
      promptBuf.writeln('${sysBuf.toString()}\n');
      for (final m in history) {
        if (m.role == AgentMessageRole.user) {
          promptBuf.writeln('User: ${m.content}');
        } else if (m.role == AgentMessageRole.assistant &&
            m.content.trim().isNotEmpty) {
          promptBuf.writeln('Assistant: ${m.content}');
        } else if (m.role == AgentMessageRole.tool && m.toolOutput != null) {
          promptBuf.writeln('Tool ${m.toolName} result: ${m.toolOutput}');
        }
      }
    } else if (isGemma) {
      promptBuf.writeln('<start_of_turn>user');
      promptBuf.writeln('${sysBuf.toString()}\n');
      for (var i = 0; i < history.length; i++) {
        final m = history[i];
        if (m.role == AgentMessageRole.user) {
          if (i > 0) promptBuf.writeln('<start_of_turn>user');
          promptBuf.writeln('${m.content}<end_of_turn>');
        } else if (m.role == AgentMessageRole.assistant &&
            m.content.trim().isNotEmpty) {
          promptBuf.writeln('<start_of_turn>model');
          promptBuf.writeln('${m.content}<end_of_turn>');
        } else if (m.role == AgentMessageRole.tool && m.toolOutput != null) {
          promptBuf.writeln('<start_of_turn>user');
          promptBuf.writeln(
            'Tool ${m.toolName} result: ${m.toolOutput}<end_of_turn>',
          );
        }
      }
      promptBuf.write('<start_of_turn>model\n');
    } else {
      // Qwen ChatML format
      promptBuf.writeln('<|im_start|>system');
      promptBuf.writeln('$sysBuf<|im_end|>');
      for (final m in history) {
        if (m.role == AgentMessageRole.user) {
          promptBuf.writeln('<|im_start|>user');
          promptBuf.writeln('${m.content}<|im_end|>');
        } else if (m.role == AgentMessageRole.assistant &&
            m.content.trim().isNotEmpty) {
          promptBuf.writeln('<|im_start|>assistant');
          promptBuf.writeln('${m.content}<|im_end|>');
        } else if (m.role == AgentMessageRole.tool && m.toolOutput != null) {
          promptBuf.writeln('<|im_start|>user');
          promptBuf.writeln(
            'Tool ${m.toolName} result: ${m.toolOutput}<|im_end|>',
          );
        }
      }
      promptBuf.write('<|im_start|>assistant\n');
    }

    try {
      final path = endpoint.baseUrl.trim();
      final fullBuf = StringBuffer();

      if (path.toLowerCase() == 'aicore') {
        const ch = MethodChannel('com.noklyr.app/aicore');
        final reply = await ch.invokeMethod<String>(
          'generate',
          {'prompt': promptBuf.toString()},
        );
        if (reply != null && reply.isNotEmpty) {
          fullBuf.write(reply.trim());
          yield AgentTextDeltaEvent(reply.trim());
        }
      } else {
        const streamChannel = EventChannel('com.noklyr.app/local_llm_stream');
        await for (final chunk in streamChannel.receiveBroadcastStream({
          'modelPath': path,
          'prompt': promptBuf.toString(),
        })) {
          var text = chunk?.toString() ?? '';
          if (text.isEmpty) continue;
          // Stop cleanly if model emits end-of-turn token
          if (text.contains('<|im_end|>') || text.contains('<end_of_turn>')) {
            text = text
                .replaceAll('<|im_end|>', '')
                .replaceAll('<end_of_turn>', '');
            if (text.isNotEmpty) {
              fullBuf.write(text);
              yield AgentTextDeltaEvent(text);
            }
            break;
          }
          fullBuf.write(text);
          yield AgentTextDeltaEvent(text);
        }
      }

      // Parse any <tool_call>{...}</tool_call> emitted by the local model
      final rawOut = fullBuf.toString();
      final callRegex = RegExp(r'<tool_call>\s*(\{[\s\S]*?\})\s*</tool_call>');
      var idx = 0;
      for (final match in callRegex.allMatches(rawOut)) {
        try {
          final obj = jsonDecode(match.group(1)!) as Map<String, dynamic>;
          final name = obj['name']?.toString() ?? '';
          final args = obj['arguments'] is Map
              ? jsonEncode(obj['arguments'])
              : (obj['arguments']?.toString() ?? '{}');
          if (name.isNotEmpty) {
            yield AgentToolCallEvent(
              toolCallId: 'local_call_${idx++}',
              name: name,
              input: args,
            );
          }
        } catch (_) {}
      }

      yield const AgentDoneEvent();
    } catch (e) {
      yield AgentErrorEvent(e.toString());
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Remote Agent Gateway WebSocket
  // ---------------------------------------------------------------------------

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

  static Uri _resolveAnthropicUri(String baseUrl) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/messages')) return Uri.parse(trimmed);
    if (trimmed.endsWith('/v1')) return Uri.parse('$trimmed/messages');
    return Uri.parse('$trimmed/v1/messages');
  }

  static Uri _resolveOpenAiUri(String baseUrl) {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/chat/completions')) return Uri.parse(trimmed);
    if (trimmed.endsWith('/v1')) return Uri.parse('$trimmed/chat/completions');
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
              toolCallId: tc['id']?.toString(),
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
            toolCallId: decoded['id']?.toString(),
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
