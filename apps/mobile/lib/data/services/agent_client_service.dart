import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:noklyr/data/harness/thinking_parser.dart';
import 'package:noklyr/data/harness/transcript.dart';
import 'package:noklyr/data/services/local_llm_gate.dart';
import 'package:noklyr/data/services/tool_result_formatter.dart';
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
  const AgentToolResultEvent({this.name, required this.output});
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

/// Streaming chunk of reasoning ("thinking") emitted in real time while the model thinks.
final class AgentReasoningDeltaEvent extends AgentStreamEvent {
  const AgentReasoningDeltaEvent({required this.field, required this.delta});
  final String field;
  final String delta;
}

/// Reasoning ("thinking") of the response, to persist with its tool calls
/// so it can be replayed after a restart (DeepSeek, Kimi, Qwen, GLM, Anthropic...).
final class AgentReasoningEvent extends AgentStreamEvent {
  const AgentReasoningEvent({
    required this.field,
    required this.text,
    this.blocks,
  });
  final String field;
  final String text;
  final List<Map<String, dynamic>>? blocks;
}

/// Non-text streaming activity (tool argument streaming, SSE keepalives) used
/// to update live progress status and keep the inactivity watchdog alive.
final class AgentActivityEvent extends AgentStreamEvent {
  const AgentActivityEvent(this.status);
  final String status;
}

class AgentUsageEvent extends AgentStreamEvent {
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
  const AgentDoneEvent({this.stopReason});
  final String? stopReason;
}

final class AgentErrorEvent extends AgentStreamEvent {
  const AgentErrorEvent(this.message);
  final String message;
}

/// Metadata parsed from an OpenAI/Anthropic/Ollama `/models` entry.
class RemoteModelInfo {
  const RemoteModelInfo({required this.id, this.contextWindow});

  final String id;
  final int? contextWindow;
}

/// Modular AI Agent transport service supporting:
/// 1. Anthropic Messages API (`/v1/messages`, streaming SSE, `tool_use`, 3-breakpoint Prompt Caching)
/// 2. OpenAI-compatible HTTP SSE (`/v1/chat/completions`, `stream: true`, `tool_calls`)
/// 3. Remote Agent Gateway WebSocket (ZeroClaw / custom harness JSON events)
class AgentClientService {
  AgentClientService({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  @visibleForTesting
  static bool forceAndroidForTest = false;

  final http.Client _http;
  final Map<String, WebSocket> _sockets = {};

  /// Dynamically fetches available model IDs and optional context window lengths
  /// from an OpenAI-compatible, Anthropic-compatible, or Ollama `/models` endpoint.
  Future<List<RemoteModelInfo>> fetchModelsInfo({
    required AgentBackendKind kind,
    required String baseUrl,
    String? apiKey,
    Map<String, String> extraHeaders = const {},
  }) async {
    if (kind == AgentBackendKind.remoteGateway ||
        kind == AgentBackendKind.localOnDevice) {
      return const [];
    }

    final uri = _resolveModelsUri(baseUrl);
    final headers = <String, String>{'Accept': 'application/json'};

    final key = apiKey?.trim();
    if (kind == AgentBackendKind.anthropic) {
      headers['anthropic-version'] = '2023-06-01';
      if (key != null && key.isNotEmpty) {
        headers['x-api-key'] = key;
      }
    } else if (key != null && key.isNotEmpty) {
      headers['Authorization'] = 'Bearer $key';
    }

    final response = await _http.get(
      uri,
      headers: mergeExtraHeaders(headers, extraHeaders),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}: ${response.body}');
    }

    return parseModelsInfoResponse(response.body);
  }

  /// Dynamically fetches available model IDs from an OpenAI-compatible or
  /// Anthropic-compatible `/v1/models` endpoint.
  Future<List<String>> fetchModels({
    required AgentBackendKind kind,
    required String baseUrl,
    String? apiKey,
  }) async {
    final infos = await fetchModelsInfo(
      kind: kind,
      baseUrl: baseUrl,
      apiKey: apiKey,
    );
    return infos.map((m) => m.id).toList();
  }

  /// Merges endpoint-defined [extra] headers into [base] without letting them
  /// override the transport headers the client owns (case-insensitive), and
  /// drops blank names/values so an empty settings field sends nothing.
  static Map<String, String> mergeExtraHeaders(
    Map<String, String> base,
    Map<String, String> extra,
  ) {
    if (extra.isEmpty) return base;
    const reserved = {'content-type', 'accept', 'anthropic-version'};
    final merged = Map<String, String>.of(base);
    extra.forEach((key, value) {
      final name = key.trim();
      final trimmed = value.trim();
      if (name.isEmpty || trimmed.isEmpty) return;
      if (reserved.contains(name.toLowerCase())) return;
      merged[name] = trimmed;
    });
    return merged;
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

  /// Parses model IDs and optional context window sizes from OpenAI/Anthropic
  /// `{"data": [{"id": ...}]}` or Ollama `{"models": [{"name": ...}]}` JSON.
  static List<RemoteModelInfo> parseModelsInfoResponse(String rawJson) {
    final decoded = jsonDecode(rawJson);
    final byId = <String, RemoteModelInfo>{};

    void addItem(String? id, Map<String, dynamic> item) {
      final clean = id?.trim();
      if (clean == null || clean.isEmpty) return;
      final ctx = _extractContextWindow(item);
      final existing = byId[clean];
      if (existing == null || (existing.contextWindow == null && ctx != null)) {
        byId[clean] = RemoteModelInfo(id: clean, contextWindow: ctx);
      }
    }

    if (decoded is Map<String, dynamic>) {
      final data = decoded['data'];
      if (data is List) {
        for (final item in data.whereType<Map<String, dynamic>>()) {
          addItem(item['id']?.toString(), item);
        }
      }
      final models = decoded['models'];
      if (byId.isEmpty && models is List) {
        for (final item in models.whereType<Map<String, dynamic>>()) {
          addItem((item['id'] ?? item['name'])?.toString(), item);
        }
      }
    }

    final list = byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return list;
  }

  static int? _extractContextWindow(Map<String, dynamic> item) {
    int? asValidInt(Object? raw) {
      if (raw is int) return raw >= 512 ? raw : null;
      if (raw is num) {
        final v = raw.toInt();
        return v >= 512 ? v : null;
      }
      if (raw is String) {
        final v = int.tryParse(raw.trim());
        return (v != null && v >= 512) ? v : null;
      }
      return null;
    }

    const keys = [
      'context_length',
      'context_window',
      'max_context_length',
      'max_model_len',
      'max_input_tokens',
      'input_token_limit',
      'n_ctx_train',
    ];
    for (final k in keys) {
      final v = asValidInt(item[k]);
      if (v != null) return v;
    }

    final topProvider = item['top_provider'];
    if (topProvider is Map) {
      final v = asValidInt(topProvider['context_length']);
      if (v != null) return v;
    }

    final architecture = item['architecture'];
    if (architecture is Map) {
      final v = asValidInt(architecture['context_length']);
      if (v != null) return v;
    }

    final limits = item['limits'];
    if (limits is Map) {
      for (final k in const ['context', 'context_window']) {
        final v = asValidInt(limits[k]);
        if (v != null) return v;
      }
    }
    return null;
  }

  /// Parses model IDs from OpenAI/Anthropic `{"data": [{"id": ...}]}` or
  /// Ollama `{"models": [{"name": ...}]}` JSON responses.
  static List<String> parseModelsListResponse(String rawJson) {
    return parseModelsInfoResponse(rawJson).map((m) => m.id).toList();
  }

  // ---------------------------------------------------------------------------
  // 1. Anthropic Messages API (with 3-breakpoint Prompt Caching)
  // ---------------------------------------------------------------------------

  static const int anthropicMaxOutputTokens = 128000;
  static final Map<String, int> _learnedAnthropicMaxTokens = <String, int>{};
  static final Map<String, _AnthropicThinkingMode>
      _learnedAnthropicThinkingMode = <String, _AnthropicThinkingMode>{};

  @visibleForTesting
  static void clearLearnedAnthropicMaxTokens() {
    _learnedAnthropicMaxTokens.clear();
    _learnedAnthropicThinkingMode.clear();
  }

  static Map<String, dynamic>? _thinkingPayloadFor(
    _AnthropicThinkingMode mode,
  ) => switch (mode) {
    _AnthropicThinkingMode.adaptiveSummarized => const <String, dynamic>{
      'type': 'adaptive',
      'display': 'summarized',
    },
    _AnthropicThinkingMode.adaptivePlain => const <String, dynamic>{
      'type': 'adaptive',
    },
    _AnthropicThinkingMode.disabled => null,
  };

  static _AnthropicThinkingMode? _stepDownAnthropicThinking(
    _AnthropicThinkingMode current,
    String errorBody,
  ) {
    if (current == _AnthropicThinkingMode.disabled) return null;
    final lower = errorBody.toLowerCase();
    final mentionsThinking = lower.contains('thinking') ||
        lower.contains('display') ||
        lower.contains('adaptive') ||
        lower.contains('budget_tokens') ||
        lower.contains('extra inputs are not permitted');
    if (!mentionsThinking) return null;
    if (current == _AnthropicThinkingMode.adaptiveSummarized) {
      return (lower.contains('display') && !lower.contains('adaptive'))
          ? _AnthropicThinkingMode.adaptivePlain
          : _AnthropicThinkingMode.disabled;
    }
    return _AnthropicThinkingMode.disabled;
  }

  static String _effectiveAnthropicModel(AgentEndpoint endpoint) {
    final raw = endpoint.model?.trim() ?? '';
    return (raw.isEmpty ? 'claude-sonnet-4-6' : raw).toLowerCase();
  }

  static String _anthropicCapKey(AgentEndpoint endpoint) =>
      '${endpoint.baseUrl.trim()}|${_effectiveAnthropicModel(endpoint)}';

  /// Output token ceiling sent to Anthropic `/v1/messages`: always starts at
  /// [anthropicMaxOutputTokens] (`128000`) and remembers any lower server/proxy
  /// ceiling learned from HTTP 400 `max_tokens` step-downs.
  static int defaultAnthropicMaxTokens(AgentEndpoint endpoint) =>
      _learnedAnthropicMaxTokens[_anthropicCapKey(endpoint)] ??
      anthropicMaxOutputTokens;

  /// Alias kept for harness recovery callers; returns the effective ceiling.
  static int maxAnthropicMaxTokens(AgentEndpoint endpoint) =>
      defaultAnthropicMaxTokens(endpoint);

  static int? _stepDownAnthropicMaxTokens(int attempted, String errorBody) {
    if (!errorBody.toLowerCase().contains('max_tokens')) return null;
    final patterns = <RegExp>[
      RegExp(
        r'(?:>|<=|at most|maximum|max(?:imum)?(?:\s+output)?|limit(?:ed to)?|of|to|and)\D{0,16}(\d{3,6})',
        caseSensitive: false,
      ),
    ];
    for (final re in patterns) {
      for (final match in re.allMatches(errorBody)) {
        final cap = int.tryParse(match.group(1) ?? '');
        if (cap != null && cap >= 256 && cap < attempted) {
          return cap;
        }
      }
    }
    for (final fallback in const [64000, 32000, 16384, 8192, 4096]) {
      if (fallback < attempted) return fallback;
    }
    return null;
  }

  /// Builds the Anthropic `/v1/messages` request payload with deterministic
  /// `cache_control: {"type": "ephemeral"}` breakpoints on:
  /// (1) the last tool definition, (2) the system prompt, (3) the penultimate message.
  static Map<String, dynamic> buildAnthropicRequestBody({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    List<HarnessToolDefinition> tools = const [],
    List<AgentAttachment> latestAttachments = const [],
    String? systemPromptSuffix,
    int maxTokens = 4096,
    Map<String, dynamic>? thinking,
  }) {
    final baseSystem =
        (endpoint.systemPrompt != null &&
            endpoint.systemPrompt!.trim().isNotEmpty)
        ? endpoint.systemPrompt!.trim()
        : 'You are Noklyr, a concise local-first infrastructure & personal AI assistant.';
    final suffix = systemPromptSuffix?.trim() ?? '';
    final systemText = suffix.isEmpty ? baseSystem : '$baseSystem\n\n$suffix';

    final anthropicTools = <Map<String, dynamic>>[];
    for (var i = 0; i < tools.length; i++) {
      anthropicTools.add(
        tools[i].toAnthropicJson(withCacheControl: i == tools.length - 1),
      );
    }

    Map<String, dynamic> toolUse(TCall c) {
      Map<String, dynamic> inputObj = {};
      try {
        final decoded = jsonDecode(c.input);
        if (decoded is Map<String, dynamic>) inputObj = decoded;
      } catch (_) {
        inputObj = {'raw': c.input};
      }
      return {
        'type': 'tool_use',
        'id': c.id,
        'name': c.name,
        'input': inputObj,
      };
    }

    Map<String, dynamic> toolResult(TCall c) => {
      'type': 'tool_result',
      'tool_use_id': c.id,
      'content': _compactForRemote(c.output),
      if (c.isError) 'is_error': true,
    };

    final messages = <Map<String, dynamic>>[];
    for (final e in buildTranscript(history)) {
      switch (e) {
        case TUser(:final text):
          messages.add({
            'role': 'user',
            'content': <Map<String, dynamic>>[
              if (text.trim().isNotEmpty)
                <String, dynamic>{'type': 'text', 'text': text},
            ],
          });
        case TAssistant():
          // One assistant turn: thinking blocks (when captured) + text + every
          // tool call of the step, then ONE user turn with all their results.
          final blocks = <Map<String, dynamic>>[
            if (e.anthropicThinkingBlocks != null)
              for (final tb in e.anthropicThinkingBlocks!) tb,
            if (e.text.isNotEmpty)
              <String, dynamic>{'type': 'text', 'text': e.text},
            for (final c in e.calls) toolUse(c),
          ];
          if (blocks.isNotEmpty) {
            messages.add({'role': 'assistant', 'content': blocks});
          }
          if (e.calls.isNotEmpty) {
            messages.add({
              'role': 'user',
              'content': [for (final c in e.calls) toolResult(c)],
            });
          }
      }
    }

    // Attach multimodal images/files to the latest user message if provided.
    if (latestAttachments.isNotEmpty && messages.isNotEmpty) {
      final lastUserIdx = messages.lastIndexWhere((m) => m['role'] == 'user');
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

    // Anthropic rejects empty `text` blocks and empty `user` message content.
    for (final m in messages) {
      if (m['role'] == 'user') {
        final blocks = m['content'] as List<dynamic>;
        if (blocks.isEmpty) {
          blocks.add(<String, dynamic>{'type': 'text', 'text': '(empty)'});
        }
      }
    }

    // Breakpoint #3: mark the last non-thinking block of the penultimate message.
    if (messages.length >= 2) {
      final targetMsg = messages[messages.length - 2];
      final blocks = targetMsg['content'] as List<dynamic>;
      for (var idx = blocks.length - 1; idx >= 0; idx--) {
        final blk = blocks[idx];
        if (blk is Map<String, dynamic>) {
          final blockType = blk['type']?.toString();
          if (blockType != 'thinking' && blockType != 'redacted_thinking') {
            blk['cache_control'] = {'type': 'ephemeral'};
            break;
          }
        }
      }
    }

    return {
      'model': (endpoint.model == null || endpoint.model!.trim().isEmpty)
          ? 'claude-sonnet-4-6'
          : endpoint.model!.trim(),
      'max_tokens': maxTokens,
      'thinking': ?thinking,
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
    String? systemPromptSuffix,
    int? maxTokens,
    bool enableAdaptiveThinking = true,
  }) async* {
    final uri = _resolveAnthropicUri(endpoint.baseUrl);
    final capKey = _anthropicCapKey(endpoint);
    final initialMaxTokens = maxTokens ?? defaultAnthropicMaxTokens(endpoint);
    var effectiveMaxTokens = initialMaxTokens;
    final initialThinkingMode = enableAdaptiveThinking
        ? (_learnedAnthropicThinkingMode[capKey] ??
            _AnthropicThinkingMode.adaptiveSummarized)
        : _AnthropicThinkingMode.disabled;
    var effectiveThinkingMode = initialThinkingMode;
    late http.StreamedResponse response;
    for (var attempt = 0; attempt < 8; attempt++) {
      final request = http.Request('POST', uri)
        ..headers['Content-Type'] = 'application/json'
        ..headers['Accept'] = 'text/event-stream'
        ..headers['anthropic-version'] = '2023-06-01';

      if (endpoint.apiKey != null && endpoint.apiKey!.trim().isNotEmpty) {
        request.headers['x-api-key'] = endpoint.apiKey!.trim();
      }

      request.headers.addAll(mergeExtraHeaders(const {}, endpoint.extraHeaders));

      request.body = jsonEncode(
        buildAnthropicRequestBody(
          endpoint: endpoint,
          history: history,
          tools: tools,
          latestAttachments: latestAttachments,
          systemPromptSuffix: systemPromptSuffix,
          maxTokens: effectiveMaxTokens,
          thinking: _thinkingPayloadFor(effectiveThinkingMode),
        ),
      );

      response = await _http.send(request);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (effectiveMaxTokens < initialMaxTokens) {
          _learnedAnthropicMaxTokens[capKey] = effectiveMaxTokens;
        }
        if (effectiveThinkingMode != initialThinkingMode) {
          _learnedAnthropicThinkingMode[capKey] = effectiveThinkingMode;
        }
        break;
      }
      final body = await response.stream.bytesToString();
      if (response.statusCode == 400 && attempt < 7) {
        final nextThinking = _stepDownAnthropicThinking(
          effectiveThinkingMode,
          body,
        );
        if (nextThinking != null) {
          effectiveThinkingMode = nextThinking;
          continue;
        }
        final stepped = _stepDownAnthropicMaxTokens(effectiveMaxTokens, body);
        if (stepped != null) {
          effectiveMaxTokens = stepped;
          continue;
        }
      }
      yield AgentErrorEvent('Anthropic HTTP ${response.statusCode}: $body');
      return;
    }

    final blocks = <int, _AnthropicStreamBlock>{};
    final completedThinkingBlocks = <Map<String, dynamic>>[];
    final thinkingBuf = StringBuffer();
    final thinkParser = ThinkTagStreamParser();
    final rawBodyBuf = StringBuffer();
    var activeBlockIdx = 0;
    var sawSseData = false;
    String? lastEventName;
    String? stopReason;
    var lastActivityAt = DateTime.fromMillisecondsSinceEpoch(0);

    AgentActivityEvent? throttledActivity(String label) {
      final now = DateTime.now();
      if (now.difference(lastActivityAt) < const Duration(milliseconds: 500)) {
        return null;
      }
      lastActivityAt = now;
      return AgentActivityEvent(label);
    }

    List<AgentStreamEvent> emitTextThroughParser(String chunk) {
      if (chunk.isEmpty) return const [];
      final out = <AgentStreamEvent>[];
      for (final seg in thinkParser.addChunk(chunk)) {
        if (seg.text.isEmpty) continue;
        if (seg.isThinking) {
          thinkingBuf.write(seg.text);
          out.add(AgentReasoningDeltaEvent(field: 'thinking', delta: seg.text));
        } else {
          out.add(AgentTextDeltaEvent(seg.text));
        }
      }
      return out;
    }

    List<AgentStreamEvent> flushParserTail() {
      final out = <AgentStreamEvent>[];
      for (final seg in thinkParser.flush()) {
        if (seg.text.isEmpty) continue;
        if (seg.isThinking) {
          thinkingBuf.write(seg.text);
          out.add(AgentReasoningDeltaEvent(field: 'thinking', delta: seg.text));
        } else {
          out.add(AgentTextDeltaEvent(seg.text));
        }
      }
      return out;
    }

    void recordThinkingBlock(_AnthropicStreamBlock block) {
      if (block.recordedThinking) return;
      if (block.type == 'thinking') {
        final sig = block.signatureBuf.toString();
        if (sig.isNotEmpty) {
          block.recordedThinking = true;
          completedThinkingBlocks.add({
            'type': 'thinking',
            'thinking': block.thinkingBuf.toString(),
            'signature': sig,
          });
        }
      } else if (block.type == 'redacted_thinking') {
        final data = block.redactedData ?? '';
        if (data.isNotEmpty) {
          block.recordedThinking = true;
          completedThinkingBlocks.add({
            'type': 'redacted_thinking',
            'data': data,
          });
        }
      }
    }

    AgentToolCallEvent? finishToolBlock(_AnthropicStreamBlock block) {
      if (block.emittedTool ||
          block.type != 'tool_use' ||
          block.name == null ||
          block.name!.isEmpty) {
        return null;
      }
      block.emittedTool = true;
      final inputStr = block.inputBuf.isNotEmpty
          ? block.inputBuf.toString()
          : (block.initialInput != null && block.initialInput!.isNotEmpty
                ? jsonEncode(block.initialInput)
                : '{}');
      return AgentToolCallEvent(
        toolCallId: block.id,
        name: block.name!,
        input: inputStr,
      );
    }

    final lineStream = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final rawLine in lineStream) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        lastEventName = null;
        continue;
      }
      if (line.startsWith('event:')) {
        lastEventName = line.substring(6).trim();
        continue;
      }
      if (!line.startsWith('data:')) {
        if (!sawSseData && rawBodyBuf.length < 65536) {
          rawBodyBuf.writeln(rawLine);
        }
        continue;
      }
      sawSseData = true;
      final payload = line.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;

      try {
        final decoded = jsonDecode(payload);
        if (decoded is! Map<String, dynamic>) continue;
        final type = (decoded['type'] as String?) ?? lastEventName;

        if (type == 'error' ||
            (decoded['error'] != null && type == null)) {
          yield AgentErrorEvent(_formatApiError(decoded['error'] ?? decoded));
          return;
        }

        switch (type) {
          case 'message_start':
            final msg = decoded['message'];
            if (msg is Map<String, dynamic> &&
                msg['usage'] is Map<String, dynamic>) {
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
            final idx = (decoded['index'] as num?)?.toInt() ?? activeBlockIdx;
            activeBlockIdx = idx;
            final rawBlock = decoded['content_block'];
            if (rawBlock is! Map<String, dynamic>) break;
            final blockType = rawBlock['type']?.toString() ?? 'unknown';
            final sb = _AnthropicStreamBlock(type: blockType);
            blocks[idx] = sb;
            if (blockType == 'tool_use') {
              sb.id = rawBlock['id']?.toString();
              sb.name = rawBlock['name']?.toString();
              final initIn = rawBlock['input'];
              if (initIn is Map<String, dynamic> && initIn.isNotEmpty) {
                sb.initialInput = initIn;
              }
              yield AgentActivityEvent('Préparation de ${sb.name ?? 'outil'}…');
            } else if (blockType == 'text') {
              final initial = rawBlock['text']?.toString() ?? '';
              for (final ev in emitTextThroughParser(initial)) {
                yield ev;
              }
            } else if (blockType == 'thinking') {
              final initial = rawBlock['thinking']?.toString() ?? '';
              final sig = rawBlock['signature']?.toString() ?? '';
              if (sig.isNotEmpty) sb.signatureBuf.write(sig);
              if (initial.isNotEmpty) {
                sb.thinkingBuf.write(initial);
                thinkingBuf.write(initial);
                yield AgentReasoningDeltaEvent(
                  field: 'thinking',
                  delta: initial,
                );
              } else {
                lastActivityAt = DateTime.now();
                yield const AgentActivityEvent('Réflexion en cours…');
              }
            } else if (blockType == 'redacted_thinking') {
              sb.redactedData = rawBlock['data']?.toString();
              final act = throttledActivity('Réflexion (protégée)…');
              if (act != null) yield act;
            } else {
              final act = throttledActivity('Traitement…');
              if (act != null) yield act;
            }

          case 'content_block_delta':
            final idx = (decoded['index'] as num?)?.toInt() ?? activeBlockIdx;
            final sb = blocks.putIfAbsent(
              idx,
              () => _AnthropicStreamBlock(type: 'unknown'),
            );
            final delta = decoded['delta'];
            if (delta is! Map<String, dynamic>) break;
            final deltaType = delta['type']?.toString();
            if (deltaType == 'text_delta') {
              final text = delta['text']?.toString() ?? '';
              for (final ev in emitTextThroughParser(text)) {
                yield ev;
              }
            } else if (deltaType == 'thinking_delta' ||
                (sb.type == 'thinking' && deltaType == 'thinking')) {
              final text =
                  (delta['thinking'] ?? delta['text'])?.toString() ?? '';
              if (text.isNotEmpty) {
                sb.type = 'thinking';
                sb.thinkingBuf.write(text);
                thinkingBuf.write(text);
                yield AgentReasoningDeltaEvent(
                  field: 'thinking',
                  delta: text,
                );
              }
            } else if (deltaType == 'signature_delta') {
              final sig = delta['signature']?.toString() ?? '';
              if (sig.isNotEmpty) {
                sb.signatureBuf.write(sig);
                final act = throttledActivity('Réflexion…');
                if (act != null) yield act;
              }
            } else if (deltaType == 'input_json_delta') {
              sb.inputBuf.write(delta['partial_json']?.toString() ?? '');
              final act = throttledActivity(
                'Préparation de ${sb.name ?? 'outil'}…',
              );
              if (act != null) yield act;
            }

          case 'content_block_stop':
            final idx = (decoded['index'] as num?)?.toInt() ?? activeBlockIdx;
            final sb = blocks[idx];
            if (sb != null) {
              recordThinkingBlock(sb);
              final toolEv = finishToolBlock(sb);
              if (toolEv != null) yield toolEv;
            }

          case 'message_delta':
            final delta = decoded['delta'];
            if (delta is Map<String, dynamic>) {
              final sr = delta['stop_reason']?.toString();
              if (sr != null && sr.isNotEmpty) stopReason = sr;
            }
            final u = decoded['usage'];
            if (u is Map<String, dynamic>) {
              yield AgentUsageEvent(
                outputTokens: (u['output_tokens'] as num?)?.toInt() ?? 0,
              );
            }

          case 'ping':
            final hasOpenThinking = blocks.values.any(
              (b) =>
                  (b.type == 'thinking' || b.type == 'redacted_thinking') &&
                  !b.recordedThinking,
            );
            final act = throttledActivity(
              hasOpenThinking ? 'Réflexion…' : 'En attente de la réponse…',
            );
            if (act != null) yield act;

          case 'message_stop':
            for (final ev in flushParserTail()) {
              yield ev;
            }
            for (final sb in blocks.values) {
              recordThinkingBlock(sb);
              final toolEv = finishToolBlock(sb);
              if (toolEv != null) yield toolEv;
            }
            if (thinkingBuf.isNotEmpty || completedThinkingBlocks.isNotEmpty) {
              yield AgentReasoningEvent(
                field: 'thinking',
                text: thinkingBuf.toString(),
                blocks: completedThinkingBlocks.isEmpty
                    ? null
                    : List<Map<String, dynamic>>.unmodifiable(
                        completedThinkingBlocks,
                      ),
              );
            }
            yield AgentDoneEvent(stopReason: stopReason);
            return;
        }
      } catch (_) {
        // Ignore non-JSON SSE keepalives.
      }
    }

    // Fallback: some Anthropic-compatible proxies return HTTP 200 with a single
    // JSON message/error object instead of text/event-stream SSE frames.
    if (!sawSseData && rawBodyBuf.isNotEmpty) {
      final rawText = rawBodyBuf.toString().trim();
      try {
        final decoded = jsonDecode(rawText);
        if (decoded is Map<String, dynamic>) {
          if (decoded['error'] != null || decoded['type'] == 'error') {
            yield AgentErrorEvent(_formatApiError(decoded['error'] ?? decoded));
            return;
          }
          if (decoded['usage'] is Map<String, dynamic>) {
            final u = decoded['usage'] as Map<String, dynamic>;
            yield AgentUsageEvent(
              inputTokens: (u['input_tokens'] as num?)?.toInt() ?? 0,
              outputTokens: (u['output_tokens'] as num?)?.toInt() ?? 0,
              cacheReadTokens:
                  (u['cache_read_input_tokens'] as num?)?.toInt() ?? 0,
              cacheCreationTokens:
                  (u['cache_creation_input_tokens'] as num?)?.toInt() ?? 0,
            );
          }
          final content = decoded['content'];
          if (content is List) {
            for (final item in content.whereType<Map<String, dynamic>>()) {
              final bType = item['type']?.toString();
              if (bType == 'thinking') {
                final t = item['thinking']?.toString() ?? '';
                final sig = item['signature']?.toString() ?? '';
                if (t.isNotEmpty) thinkingBuf.write(t);
                if (sig.isNotEmpty) {
                  completedThinkingBlocks.add({
                    'type': 'thinking',
                    'thinking': t,
                    'signature': sig,
                  });
                }
              } else if (bType == 'redacted_thinking') {
                final data = item['data']?.toString() ?? '';
                if (data.isNotEmpty) {
                  completedThinkingBlocks.add({
                    'type': 'redacted_thinking',
                    'data': data,
                  });
                }
              } else if (bType == 'text') {
                final t = item['text']?.toString() ?? '';
                for (final ev in emitTextThroughParser(t)) {
                  yield ev;
                }
              } else if (bType == 'tool_use') {
                final name = item['name']?.toString() ?? '';
                if (name.isNotEmpty) {
                  yield AgentToolCallEvent(
                    toolCallId: item['id']?.toString(),
                    name: name,
                    input: jsonEncode(item['input'] ?? const <String, dynamic>{}),
                  );
                }
              }
            }
          }
          stopReason ??= decoded['stop_reason']?.toString();
        }
      } catch (_) {}
    }

    for (final ev in flushParserTail()) {
      yield ev;
    }
    for (final sb in blocks.values) {
      recordThinkingBlock(sb);
      final toolEv = finishToolBlock(sb);
      if (toolEv != null) yield toolEv;
    }
    if (thinkingBuf.isNotEmpty || completedThinkingBlocks.isNotEmpty) {
      yield AgentReasoningEvent(
        field: 'thinking',
        text: thinkingBuf.toString(),
        blocks: completedThinkingBlocks.isEmpty
            ? null
            : List<Map<String, dynamic>>.unmodifiable(completedThinkingBlocks),
      );
    }
    yield AgentDoneEvent(stopReason: stopReason);
  }

  // ---------------------------------------------------------------------------
  // 2. OpenAI-Compatible HTTP SSE (with tool calling & usage)
  // ---------------------------------------------------------------------------

  /// Token saver for remote models: JSON tool results are re-written as compact
  /// text (tables for 4+ flat rows, `key: value`, nulls dropped), plain logs are
  /// ANSI/dedup cleaned, and oversized results use head+tail truncation.
  /// Deterministic, so the provider's prompt cache still hits on later turns.
  static String compactToolOutputForRemote(String output) =>
      ToolResultFormatter.format(
        output,
        maxString: 4000,
        collapseWhitespace: false,
        maxChars: 12000,
        cleanText: true,
      );

  static String _compactForRemote(String output) =>
      compactToolOutputForRemote(output);

  /// Reasoning ("thinking") of the response that issued each tool call, with
  /// the field name the provider used (`reasoning_content`: DeepSeek, Kimi,
  /// Qwen, GLM, vLLM/SGLang; `reasoning`: OpenRouter & co). Thinking models
  /// reject follow-up tool turns (HTTP 400) unless it is passed back.
  final Map<String, ({String field, String text})> _reasoningByCallId = {};

  /// Builds the OpenAI-compatible `/chat/completions` payload. Pure (tested).
  /// [reasoningFor] returns the reasoning field to replay on the assistant
  /// tool-call message of [callId] (thinking models), or an empty map.
  static Map<String, dynamic> buildOpenAiRequestBody({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    List<HarnessToolDefinition> tools = const [],
    List<AgentAttachment> latestAttachments = const [],
    String? systemPromptSuffix,
    Map<String, String> Function(String callId)? reasoningFor,
  }) {
    reasoningFor ??= (_) => const {};
    Map<String, dynamic> toolCall(TCall c) => {
      'id': c.id,
      'type': 'function',
      'function': {'name': c.name, 'arguments': c.input},
    };

    final baseSystem = endpoint.systemPrompt?.trim() ?? '';
    final suffix = systemPromptSuffix?.trim() ?? '';
    final systemContent = switch ((baseSystem.isNotEmpty, suffix.isNotEmpty)) {
      (true, true) => '$baseSystem\n\n$suffix',
      (true, false) => baseSystem,
      (false, true) => suffix,
      (false, false) => '',
    };

    final transcript = buildTranscript(history);
    final lastUserIdx = transcript.lastIndexWhere((e) => e is TUser);

    final messages = <Map<String, dynamic>>[
      if (systemContent.isNotEmpty)
        {'role': 'system', 'content': systemContent},
      for (var i = 0; i < transcript.length; i++)
        ...switch (transcript[i]) {
          TUser(:final text) => [
            {'role': 'user', 'content': text},
          ],
          TAssistant(calls: final cs) when cs.isEmpty => [
            {'role': 'assistant', 'content': (transcript[i] as TAssistant).text},
          ],
          final TAssistant a => [
            {
              'role': 'assistant',
              'content': a.text.isEmpty ? null : a.text,
              // Thinking models (DeepSeek, Kimi...) require reasoning_content
              // while finishing the current turn's tool-call loop; omit it
              // on completed prior turns to save context tokens.
              if (a.legacy || i > lastUserIdx)
                ...(a.reasoning ?? reasoningFor(a.calls.first.id)),
              'tool_calls': [for (final c in a.calls) toolCall(c)],
            },
            for (final c in a.calls)
              {
                'role': 'tool',
                'tool_call_id': c.id,
                'content': _compactForRemote(c.output),
              },
          ],
        },
    ];

    if (latestAttachments.isNotEmpty && messages.isNotEmpty) {
      final attachmentParts = <Map<String, dynamic>>[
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
      ];
      if (messages.last['role'] == 'tool') {
        messages.add({
          'role': 'user',
          'content': <Map<String, dynamic>>[
            {'type': 'text', 'text': '[Visual output attached by tool]'},
            ...attachmentParts,
          ],
        });
      } else {
        final lastUserIdx = messages.lastIndexWhere((m) => m['role'] == 'user');
        if (lastUserIdx != -1) {
          final textContent = messages[lastUserIdx]['content']?.toString() ?? '';
          messages[lastUserIdx] = {
            'role': 'user',
            'content': <Map<String, dynamic>>[
              ...attachmentParts,
              {'type': 'text', 'text': textContent},
            ],
          };
        }
      }
    }

    final providerOrder = endpoint.providerOrder
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);

    return {
      'model': (endpoint.model == null || endpoint.model!.trim().isEmpty)
          ? 'gpt-4o-mini'
          : endpoint.model!.trim(),
      'stream': true,
      'stream_options': {'include_usage': true},
      // OpenRouter-style provider routing; opt-in so other OpenAI-compatible
      // providers never receive an unexpected `provider` field.
      if (providerOrder.isNotEmpty)
        'provider': {'order': providerOrder, 'allow_fallbacks': false},
      'messages': messages,
      if (tools.isNotEmpty)
        'tools': tools.map((t) => t.toOpenAiJson()).toList(),
    };
  }

  Stream<AgentStreamEvent> streamOpenAiCompatible({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    List<HarnessToolDefinition> tools = const [],
    List<AgentAttachment> latestAttachments = const [],
    String? systemPromptSuffix,
  }) async* {
    final uri = _resolveOpenAiUri(endpoint.baseUrl);
    final isDeepSeek = '${endpoint.baseUrl} ${endpoint.model ?? ''}'
        .toLowerCase()
        .contains('deepseek');
    // Only send the field to providers that use it (strict APIs may reject it).
    // Unknown call (e.g. after an app restart): DeepSeek still requires the field.
    Map<String, String> reasoningFor(String callId) {
      final r = _reasoningByCallId[callId];
      if (r != null) return {r.field: r.text};
      return isDeepSeek ? {'reasoning_content': ''} : const {};
    }

    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json'
      ..headers['Accept'] = 'text/event-stream';

    if (endpoint.apiKey != null && endpoint.apiKey!.trim().isNotEmpty) {
      request.headers['Authorization'] = 'Bearer ${endpoint.apiKey!.trim()}';
    }

    request.headers.addAll(mergeExtraHeaders(const {}, endpoint.extraHeaders));

    request.body = jsonEncode(
      buildOpenAiRequestBody(
        endpoint: endpoint,
        history: history,
        tools: tools,
        latestAttachments: latestAttachments,
        systemPromptSuffix: systemPromptSuffix,
        reasoningFor: reasoningFor,
      ),
    );

    final response = await _http.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      yield AgentErrorEvent('HTTP ${response.statusCode}: $body');
      return;
    }

    // Accumulate streamed OpenAI tool_calls by index before emitting complete calls.
    final pendingCalls = <int, ({String id, String name, StringBuffer args})>{};
    final reasoning = StringBuffer();
    final thinkParser = ThinkTagStreamParser();
    final rawBodyBuf = StringBuffer();
    var reasoningField = 'reasoning_content';
    var sawSseData = false;
    String? finishReason;
    var lastActivityAt = DateTime.fromMillisecondsSinceEpoch(0);

    AgentActivityEvent? throttledActivity(String label) {
      final now = DateTime.now();
      if (now.difference(lastActivityAt) < const Duration(milliseconds: 500)) {
        return null;
      }
      lastActivityAt = now;
      return AgentActivityEvent(label);
    }

    List<AgentStreamEvent> emitOpenAiText(String chunk) {
      if (chunk.isEmpty) return const [];
      final out = <AgentStreamEvent>[];
      for (final seg in thinkParser.addChunk(chunk)) {
        if (seg.text.isEmpty) continue;
        if (seg.isThinking) {
          reasoning.write(seg.text);
          out.add(AgentReasoningDeltaEvent(field: reasoningField, delta: seg.text));
        } else {
          out.add(AgentTextDeltaEvent(seg.text));
        }
      }
      return out;
    }

    final lineStream = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lineStream) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('data:')) {
        if (!sawSseData && rawBodyBuf.length < 65536) {
          rawBodyBuf.writeln(line);
        }
        continue;
      }
      sawSseData = true;
      final payload = trimmed.substring(5).trim();
      if (payload.isEmpty) continue;
      if (payload == '[DONE]') break;

      try {
        final decoded = jsonDecode(payload);
        if (decoded is! Map<String, dynamic>) continue;

        if (decoded['error'] != null) {
          yield AgentErrorEvent(_formatApiError(decoded['error']));
          return;
        }

        final usage = decoded['usage'];
        if (usage is Map<String, dynamic>) {
          final details = usage['prompt_tokens_details'];
          final openAiCached = details is Map<String, dynamic>
              ? (details['cached_tokens'] as num?)?.toInt() ?? 0
              : 0;
          // DeepSeek reports cache hits via `prompt_cache_hit_tokens`.
          final deepSeekCached =
              (usage['prompt_cache_hit_tokens'] as num?)?.toInt() ?? 0;
          final cached = openAiCached > 0 ? openAiCached : deepSeekCached;
          // OpenAI-style prompt_tokens INCLUDES cached tokens: normalise to the
          // Anthropic convention (inputTokens = uncached part only) so
          // input + cacheRead = full prompt and cache % is not double counted.
          final prompt = (usage['prompt_tokens'] as num?)?.toInt() ?? 0;
          yield AgentUsageEvent(
            inputTokens: (prompt - cached).clamp(0, prompt),
            outputTokens: (usage['completion_tokens'] as num?)?.toInt() ?? 0,
            cacheReadTokens: cached,
          );
        }

        final choices = decoded['choices'];
        if (choices is! List || choices.isEmpty) continue;
        final firstChoice = choices.first as Map<String, dynamic>;
        final fr = firstChoice['finish_reason']?.toString();
        if (fr != null && fr.isNotEmpty) finishReason = fr;
        final delta = firstChoice['delta'];
        if (delta is! Map<String, dynamic>) continue;

        final content = delta['content'];
        if (content is String && content.isNotEmpty) {
          for (final ev in emitOpenAiText(content)) {
            yield ev;
          }
        }

        for (final field in const ['reasoning_content', 'reasoning']) {
          final r = delta[field];
          if (r is String && r.isNotEmpty) {
            reasoning.write(r);
            reasoningField = field;
            yield AgentReasoningDeltaEvent(field: field, delta: r);
          }
        }

        final details = delta['reasoning_details'];
        if (details is List) {
          for (final item in details.whereType<Map<String, dynamic>>()) {
            final text = (item['text'] ?? item['summary'])?.toString() ?? '';
            if (text.isNotEmpty) {
              reasoning.write(text);
              reasoningField = 'reasoning';
              yield AgentReasoningDeltaEvent(field: 'reasoning', delta: text);
            }
          }
        }

        final toolCalls = delta['tool_calls'];
        if (toolCalls is List) {
          for (final tc in toolCalls.whereType<Map<String, dynamic>>()) {
            final idx = (tc['index'] as num?)?.toInt() ?? 0;
            final fn = tc['function'] as Map<String, dynamic>?;
            final existing = pendingCalls[idx];
            if (existing == null) {
              final name = fn?['name']?.toString() ?? 'tool';
              pendingCalls[idx] = (
                id: tc['id']?.toString() ?? 'call_$idx',
                name: name,
                args: StringBuffer(fn?['arguments']?.toString() ?? ''),
              );
              final act = throttledActivity('Préparation de $name…');
              if (act != null) yield act;
            } else {
              if (fn?['arguments'] != null) {
                existing.args.write(fn!['arguments'].toString());
                final act = throttledActivity(
                  'Préparation de ${existing.name}…',
                );
                if (act != null) yield act;
              }
            }
          }
        }
      } catch (_) {
        continue;
      }
    }

    if (!sawSseData && rawBodyBuf.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawBodyBuf.toString().trim());
        if (decoded is Map<String, dynamic>) {
          if (decoded['error'] != null) {
            yield AgentErrorEvent(_formatApiError(decoded['error']));
            return;
          }
          final choices = decoded['choices'];
          if (choices is List && choices.isNotEmpty) {
            final first = choices.first as Map<String, dynamic>;
            finishReason ??= first['finish_reason']?.toString();
            final msg = first['message'];
            if (msg is Map<String, dynamic>) {
              for (final field in const ['reasoning_content', 'reasoning']) {
                final r = msg[field];
                if (r is String && r.isNotEmpty) {
                  reasoning.write(r);
                  reasoningField = field;
                  yield AgentReasoningDeltaEvent(field: field, delta: r);
                }
              }
              final text = msg['content'];
              if (text is String && text.isNotEmpty) {
                for (final ev in emitOpenAiText(text)) {
                  yield ev;
                }
              }
              final tcs = msg['tool_calls'];
              if (tcs is List) {
                for (final tc in tcs.whereType<Map<String, dynamic>>()) {
                  final fn = tc['function'] as Map<String, dynamic>?;
                  final name = fn?['name']?.toString() ?? 'tool';
                  final idx = pendingCalls.length;
                  pendingCalls[idx] = (
                    id: tc['id']?.toString() ?? 'call_$idx',
                    name: name,
                    args: StringBuffer(fn?['arguments']?.toString() ?? ''),
                  );
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    for (final seg in thinkParser.flush()) {
      if (seg.text.isEmpty) continue;
      if (seg.isThinking) {
        reasoning.write(seg.text);
        yield AgentReasoningDeltaEvent(field: reasoningField, delta: seg.text);
      } else {
        yield AgentTextDeltaEvent(seg.text);
      }
    }

    if (reasoning.isNotEmpty) {
      yield AgentReasoningEvent(field: reasoningField, text: reasoning.toString());
    }
    for (final entry in pendingCalls.values) {
      if (reasoning.isNotEmpty) {
        _reasoningByCallId[entry.id] = (
          field: reasoningField,
          text: reasoning.toString(),
        );
      }
      yield AgentToolCallEvent(
        toolCallId: entry.id,
        name: entry.name,
        input: entry.args.isEmpty ? '{}' : entry.args.toString(),
      );
    }
    yield AgentDoneEvent(stopReason: finishReason);
  }

  // ---------------------------------------------------------------------------
  // 2b. On-Device Local LLM (Google AI Edge MediaPipe `tasks-genai` / AICore)
  // ---------------------------------------------------------------------------

  static const _digestThreshold = 1500;
  static const _digestChunk = 2400; // ~800 tokens of JSON per call
  static const _digestMaxChunks = 8;

  /// Digest of long tool outputs, keyed by tool message id (computed once).
  final Map<String, String> _toolDigests = {};

  /// Splits [output] into chunks, asks the local model to extract what is
  /// useful for [question] from each one, and joins the notes.
  Future<String> _digestToolOutput({
    required AgentEndpoint endpoint,
    required String toolName,
    required String output,
    required String question,
  }) async {
    // Cut on line boundaries so a "key: value" line is never split.
    final chunks = <String>[];
    var cur = StringBuffer();
    for (final line in const LineSplitter().convert(output)) {
      if (cur.length + line.length + 1 > _digestChunk && cur.isNotEmpty) {
        chunks.add(cur.toString());
        cur = StringBuffer();
      }
      cur.writeln(
        line.length > _digestChunk ? line.substring(0, _digestChunk) : line,
      );
    }
    if (cur.isNotEmpty) chunks.add(cur.toString());
    final notes = <String>[];
    for (var i = 0; i < chunks.length && i < _digestMaxChunks; i++) {
      try {
        final r = await completeLocalOnce(
          endpoint: endpoint,
          system:
              'You read part ${i + 1}/${chunks.length} of the result of tool "$toolName". '
              'Extract ONLY the facts useful to answer the user\'s request: "$question". '
              'Keep names, numbers and states exactly. At most 6 short lines. '
              'If nothing is useful, reply "-".',
          user: chunks[i],
        );
        final t = r.trim();
        if (t.isNotEmpty && t != '-') notes.add(t);
      } catch (_) {}
    }
    if (chunks.length > _digestMaxChunks) {
      notes.add('[${chunks.length - _digestMaxChunks} more parts not read]');
    }
    return 'Summary of $toolName result (${output.length} chars, '
        '${chunks.length} parts):\n${notes.isEmpty ? '(nothing relevant)' : notes.join('\n')}';
  }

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
      prompt =
          '<start_of_turn>user\n$system\n\n$user<end_of_turn>\n<start_of_turn>model\n';
    } else {
      prompt =
          '<|im_start|>system\n$system<|im_end|>\n<|im_start|>user\n$user<|im_end|>\n<|im_start|>assistant\n';
    }
    return LocalLlmGate.instance.run(() async {
      final buf = StringBuffer();
      const ch = EventChannel('com.noklyr.app/local_llm_stream');
      // Breaking out of the loop cancels the subscription, which cancels the
      // native generation (EventChannel onCancel).
      await for (final chunk in ch.receiveBroadcastStream({
        'modelPath': path,
        'prompt': prompt,
      })) {
        final t = chunk?.toString() ?? '';
        if (t.contains('<|im_end|>') || t.contains('<end_of_turn>')) {
          buf.write(
            t.replaceAll('<|im_end|>', '').replaceAll('<end_of_turn>', ''),
          );
          break;
        }
        buf.write(t);
        if (buf.length > 2000) break;
      }
      return buf.toString();
    });
  }

  /// One-shot completion on any non-gateway endpoint, routed by backend kind
  /// (on-device endpoints no longer fall into the OpenAI path).
  Future<String> completeOnce({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
    List<AgentAttachment> attachments = const [],
  }) async {
    switch (endpoint.kind) {
      case AgentBackendKind.localOnDevice:
        return (await completeLocalOnce(
          endpoint: endpoint,
          system: system,
          user: user,
        )).trim();
      case AgentBackendKind.remoteGateway:
        throw UnsupportedError(
          'Gateway assistants cannot run one-shot prompts.',
        );
      case AgentBackendKind.anthropic:
      case AgentBackendKind.openAiCompatible:
        final ep = endpoint.copyWith(systemPrompt: system);
        final msg = AgentMessage(
          id: 'once_${DateTime.now().microsecondsSinceEpoch}',
          endpointId: endpoint.id,
          conversationId: 'once',
          role: AgentMessageRole.user,
          content: user,
          createdAt: DateTime.now(),
        );
        final stream = endpoint.kind == AgentBackendKind.anthropic
            ? streamAnthropic(
                endpoint: ep,
                history: [msg],
                latestAttachments: attachments,
                enableAdaptiveThinking: false,
              )
            : streamOpenAiCompatible(
                endpoint: ep,
                history: [msg],
                latestAttachments: attachments,
              );
        final buf = StringBuffer();
        await for (final ev in stream) {
          if (ev is AgentTextDeltaEvent) buf.write(ev.delta);
          if (ev is AgentErrorEvent) throw Exception(ev.message);
        }
        return buf.toString().trim();
    }
  }

  /// Rows from the last compaction, its summary turned into a user turn.
  static List<AgentMessage> _localSinceCompaction(List<AgentMessage> rows) => [
    for (final m in rowsSinceCompaction(rows))
      if (m.role == AgentMessageRole.compaction)
        AgentMessage(
          id: m.id,
          endpointId: m.endpointId,
          conversationId: m.conversationId,
          role: AgentMessageRole.user,
          content: compactionPreamble(m.content),
          createdAt: m.createdAt,
        )
      else
        m,
  ];

  /// Builds the on-device prompt (LiteRT plain text, Gemma turns or Qwen
  /// ChatML), fitted to the small context. Pure (tested); [digests] are the
  /// condensed tool outputs keyed by message id.
  static String buildLocalPrompt({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    List<HarnessToolDefinition> tools = const [],
    Map<String, String> digests = const {},
  }) {
    history = _localSinceCompaction(history);
    final lowerModel = '${endpoint.baseUrl} ${endpoint.model ?? ''}'
        .toLowerCase();
    final isLiteRtLm =
        lowerModel.endsWith('.litertlm') ||
        endpoint.baseUrl.toLowerCase().endsWith('.litertlm');
    final isGemma = lowerModel.contains('gemma');

    // Compact Noklyr system prompt + key tool schemas for small on-device models
    final sysBuf = StringBuffer(
      endpoint.systemPrompt?.trim().isNotEmpty == true
          ? endpoint.systemPrompt!.trim()
          : 'You are Noklyr, a concise local-first mobile assistant running on-device. '
                'Answer clearly in the user\'s language without inventing fake facts.',
    );

    final toolsActive = endpoint.enableTools && tools.isNotEmpty;
    if (toolsActive) {
      // Option A: a single meta-tool keeps the small-model context tiny.
      sysBuf.write(
        '\n\nTo use any Noklyr tool (ssh, storage, web, memory, reminders, games...), output ONLY:\n'
        '<tool_call>{"name":"run_tool","arguments":{"query":"keywords","task":"what to do"}}</tool_call>\n'
        '${ToolRouter.mcpLabels(tools).isEmpty ? '' : 'You ARE connected to these MCP servers (their tools are reachable through run_tool): ${ToolRouter.mcpLabels(tools).join(', ')}. '}'
        'For an MCP tool, put the MCP server name + tool keywords in "query". '
        'If the user asks about MCP or what you can do, call run_tool instead of saying you do not know.\n'
        'Example:\nUser: liste mes bots\n'
        'Assistant: <tool_call>{"name":"run_tool","arguments":{"query":"list bots","task":"list my bots"}}</tool_call>\n'
        'Otherwise answer normally.',
      );
    }

    // Small context window (2048 tokens on 8 GB phones): clip long contents
    // (MCP JSON results...) and keep only the most recent turns that fit.
    String clip(String t, int max) => t.length <= max
        ? t
        : '${t.substring(0, max)}\n...[truncated ${t.length - max} chars]';
    final question = history
        .lastWhere(
          (m) => m.role == AgentMessageRole.user,
          orElse: () => history.last,
        )
        .content;
    String stripCalls(String t) => t
        .replaceAll(
          RegExp(r'<tool_call>[\s\S]*?</tool_call>'),
          '(called a tool)',
        )
        .trim();
    String text(AgentMessage m) => switch (m.role) {
      AgentMessageRole.tool => clip(digests[m.id] ?? m.toolOutput ?? '', 1500),
      AgentMessageRole.assistant => clip(stripCalls(m.content), 800),
      _ => clip(m.content, 1000),
    };
    bool keep(AgentMessage m) =>
        m.role == AgentMessageRole.user ||
        (m.role == AgentMessageRole.assistant && m.content.trim().isNotEmpty) ||
        (m.role == AgentMessageRole.tool && m.toolOutput != null);
    const promptCharBudget = 4200; // ~1300 tokens, leaves room for the reply
    var used = sysBuf.length;
    final fitted = <AgentMessage>[];
    for (final m in history.reversed.where(keep)) {
      final cost = text(m).length + 40;
      if (fitted.isNotEmpty && used + cost > promptCharBudget) break;
      used += cost;
      fitted.insert(0, m);
    }

    final answerCue =
        fitted.isNotEmpty && fitted.last.role == AgentMessageRole.tool
        ? '\nUsing the tool result above, answer the user\'s request "$question" '
              'directly and concisely, in the user\'s language. Do not greet, do not call a tool again.'
        : '';

    final promptBuf = StringBuffer();
    if (isLiteRtLm) {
      // LiteRT-LM applies Gemma 4's native chat template automatically.
      promptBuf.writeln('${sysBuf.toString()}\n');
      for (final m in fitted) {
        if (m.role == AgentMessageRole.user) {
          promptBuf.writeln('User: ${text(m)}');
        } else if (m.role == AgentMessageRole.assistant &&
            m.content.trim().isNotEmpty) {
          promptBuf.writeln('Assistant: ${text(m)}');
        } else if (m.role == AgentMessageRole.tool && m.toolOutput != null) {
          promptBuf.writeln('Tool ${m.toolName} result:\n${text(m)}');
        }
      }
      if (answerCue.isNotEmpty) promptBuf.writeln(answerCue);
      promptBuf.write('Assistant:');
    } else if (isGemma) {
      promptBuf.writeln('<start_of_turn>user');
      promptBuf.writeln('${sysBuf.toString()}\n');
      for (var i = 0; i < fitted.length; i++) {
        final m = fitted[i];
        if (m.role == AgentMessageRole.user) {
          if (i > 0) promptBuf.writeln('<start_of_turn>user');
          promptBuf.writeln('${text(m)}<end_of_turn>');
        } else if (m.role == AgentMessageRole.assistant &&
            m.content.trim().isNotEmpty) {
          promptBuf.writeln('<start_of_turn>model');
          promptBuf.writeln('${text(m)}<end_of_turn>');
        } else if (m.role == AgentMessageRole.tool && m.toolOutput != null) {
          promptBuf.writeln('<start_of_turn>user');
          promptBuf.writeln(
            'Tool ${m.toolName} result:\n${text(m)}${i == fitted.length - 1 ? answerCue : ''}<end_of_turn>',
          );
        }
      }
      promptBuf.write('<start_of_turn>model\n');
    } else {
      // Qwen ChatML format
      promptBuf.writeln('<|im_start|>system');
      promptBuf.writeln('$sysBuf<|im_end|>');
      for (final m in fitted) {
        if (m.role == AgentMessageRole.user) {
          promptBuf.writeln('<|im_start|>user');
          promptBuf.writeln('${text(m)}<|im_end|>');
        } else if (m.role == AgentMessageRole.assistant &&
            m.content.trim().isNotEmpty) {
          promptBuf.writeln('<|im_start|>assistant');
          promptBuf.writeln('${text(m)}<|im_end|>');
        } else if (m.role == AgentMessageRole.tool && m.toolOutput != null) {
          promptBuf.writeln('<|im_start|>user');
          promptBuf.writeln(
            'Tool ${m.toolName} result:\n${text(m)}${identical(m, fitted.last) ? answerCue : ''}<|im_end|>',
          );
        }
      }
      promptBuf.write('<|im_start|>assistant\n');
    }

    return promptBuf.toString();
  }

  Stream<AgentStreamEvent> streamLocalOnDevice({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    List<HarnessToolDefinition> tools = const [],
  }) async* {
    if (!Platform.isAndroid && !forceAndroidForTest) {
      yield const AgentErrorEvent(
        'On-device Gemma / LiteRT inference is only available on Android.',
      );
      return;
    }
    // Compacted conversations: only the summary + later rows are used.
    history = _localSinceCompaction(history);

    // Small on-device models (Gemma E2B...) rarely decide to call a tool on
    // their own. When the user explicitly names MCP / a connected server,
    // skip the model's decision and route deterministically via run_tool.
    final toolsActive = endpoint.enableTools && tools.isNotEmpty;
    final last = history.isEmpty ? null : history.last;
    if (toolsActive &&
        last != null &&
        last.role == AgentMessageRole.user &&
        ToolRouter.shouldForceRoute(last.content, tools)) {
      yield AgentToolCallEvent(
        toolCallId: 'local_forced_0',
        name: ToolRouter.metaToolName,
        input: jsonEncode({'query': last.content, 'task': last.content}),
      );
      yield const AgentDoneEvent();
      return;
    }

    // Long tool results: map-reduce them through several small calls
    // (one per chunk) instead of truncating, so nothing is silently dropped.
    final question = history
        .lastWhere(
          (m) => m.role == AgentMessageRole.user,
          orElse: () => history.last,
        )
        .content;
    for (final m in history) {
      final out = m.toolOutput;
      if (m.role != AgentMessageRole.tool || out == null) continue;
      if (_toolDigests.containsKey(m.id)) continue;
      // 1) Deterministic JSON -> readable text (no model call, lossless).
      final pretty = ToolResultFormatter.format(out);
      if (pretty.length <= _digestThreshold) {
        if (pretty != out) _toolDigests[m.id] = pretty;
        continue;
      }
      // 2) Still too long: map-reduce it through several small model calls.
      _toolDigests[m.id] = await _digestToolOutput(
        endpoint: endpoint,
        toolName: m.toolName ?? 'tool',
        output: pretty,
        question: question,
      );
    }
    final prompt = buildLocalPrompt(
      endpoint: endpoint,
      history: history,
      tools: tools,
      digests: _toolDigests,
    );

    try {
      final path = endpoint.baseUrl.trim();
      final fullBuf = StringBuffer();
      final held = StringBuffer(); // withheld deltas (possible tool call)
      final thinkParser = ThinkTagStreamParser();

      List<AgentStreamEvent> handleSegments(
        List<({bool isThinking, String text})> segments,
      ) {
        final out = <AgentStreamEvent>[];
        for (final seg in segments) {
          if (seg.text.isEmpty) continue;
          if (seg.isThinking) {
            out.add(AgentReasoningDeltaEvent(field: 'thinking', delta: seg.text));
            continue;
          }
          fullBuf.write(seg.text);
          if (toolsActive) {
            // Hold the text back while it looks like a tool call (it is parsed
            // below and shown as a tool card, not as chat text).
            final head = fullBuf.toString().trimLeft();
            if (head.startsWith('<tool_call') ||
                '<tool_call>'.startsWith(head) ||
                head.startsWith('```') ||
                head.startsWith('{"name"')) {
              held.write(seg.text);
              continue;
            }
          }
          if (held.isNotEmpty) {
            out.add(AgentTextDeltaEvent(held.toString()));
            held.clear();
          }
          out.add(AgentTextDeltaEvent(seg.text));
        }
        return out;
      }

      if (path.toLowerCase() == 'aicore') {
        const ch = MethodChannel('com.noklyr.app/aicore');
        final reply = await ch.invokeMethod<String>('generate', {
          'prompt': prompt,
        });
        if (reply != null && reply.isNotEmpty) {
          for (final ev in handleSegments(thinkParser.addChunk(reply.trim()))) {
            yield ev;
          }
          for (final ev in handleSegments(thinkParser.flush())) {
            yield ev;
          }
        }
      } else {
        const streamChannel = EventChannel('com.noklyr.app/local_llm_stream');
        // One local generation at a time (shared engine, single listener).
        final release = await LocalLlmGate.instance.acquire();
        try {
          await for (final chunk in streamChannel.receiveBroadcastStream({
            'modelPath': path,
            'prompt': prompt,
          })) {
            var text = chunk?.toString() ?? '';
            if (text.isEmpty) continue;
            // Stop cleanly if model emits end-of-turn token
            if (text.contains('<|im_end|>') || text.contains('<end_of_turn>')) {
              text = text
                  .replaceAll('<|im_end|>', '')
                  .replaceAll('<end_of_turn>', '');
              if (text.isNotEmpty) {
                for (final ev in handleSegments(thinkParser.addChunk(text))) {
                  yield ev;
                }
              }
              break;
            }
            for (final ev in handleSegments(thinkParser.addChunk(text))) {
              yield ev;
            }
          }
          for (final ev in handleSegments(thinkParser.flush())) {
            yield ev;
          }
        } finally {
          release();
        }
      }
      if (thinkParser.accumulatedThinking.isNotEmpty) {
        yield AgentReasoningEvent(
          field: 'thinking',
          text: thinkParser.accumulatedThinking,
        );
      }

      // Parse any <tool_call>{...}</tool_call> emitted by the local model
      final rawOut = fullBuf.toString();
      var bodies = const <String>[];
      if (toolsActive) {
        final callRegex = RegExp(
          r'<tool_call>\s*(\{[\s\S]*?\})\s*</tool_call>',
        );
        bodies = [for (final m in callRegex.allMatches(rawOut)) m.group(1)!];
        if (bodies.isEmpty) {
          // Lenient fallback: Gemma's native `call:run_tool{...}`, a ```json
          // block or a bare {"name":"run_tool",...} object.
          final native = RegExp(r'call:\s*run_tool\s*(\{[\s\S]*\})')
              .firstMatch(rawOut);
          if (native != null) {
            // Gemma 4 native syntax: {query:<|"|>x<|"|>} -> {"query":"x"}
            final norm = native
                .group(1)!
                .replaceAll('<|"|>', '"')
                .replaceAllMapped(
                  RegExp(r'([{,]\s*)([A-Za-z_]\w*)\s*:'),
                  (m) => '${m[1]}"${m[2]}":',
                );
            final args = ToolRouter.parseArgs(norm);
            if (args.isNotEmpty) {
              bodies = [
                jsonEncode({'name': ToolRouter.metaToolName, 'arguments': args}),
              ];
            }
          } else if (rawOut.contains('"${ToolRouter.metaToolName}"')) {
            final obj = ToolRouter.parseArgs(rawOut);
            if (obj['name'] == ToolRouter.metaToolName) {
              bodies = [jsonEncode(obj)];
            }
          }
        }
      }
      // Withheld text that turned out not to be a tool call: show it after all.
      if (bodies.isEmpty && held.isNotEmpty) {
        yield AgentTextDeltaEvent(held.toString());
      }
      var idx = 0;
      for (final body in bodies) {
        try {
          final obj = jsonDecode(body) as Map<String, dynamic>;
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

      // The on-device runtime reports no token counts: estimate (~4 chars/token).
      yield AgentUsageEvent(
        inputTokens: (prompt.length / 4).ceil(),
        outputTokens: (rawOut.length / 4).ceil(),
      );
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

  static String _formatApiError(Object? raw) {
    if (raw is Map) {
      final msg = raw['message']?.toString().trim();
      final type = raw['type']?.toString().trim();
      final code = raw['code']?.toString().trim();
      final head = [
        if (type != null && type.isNotEmpty) type,
        if (code != null && code.isNotEmpty) code,
      ].join('/');
      if (msg != null && msg.isNotEmpty) {
        return head.isEmpty ? msg : '$head: $msg';
      }
      return jsonEncode(raw);
    }
    final text = raw?.toString().trim() ?? '';
    return text.isEmpty ? 'Provider stream error' : text;
  }
}

enum _AnthropicThinkingMode { adaptiveSummarized, adaptivePlain, disabled }

class _AnthropicStreamBlock {
  _AnthropicStreamBlock({required this.type});

  String type;
  String? id;
  String? name;
  Map<String, dynamic>? initialInput;
  final StringBuffer inputBuf = StringBuffer();
  final StringBuffer thinkingBuf = StringBuffer();
  final StringBuffer signatureBuf = StringBuffer();
  String? redactedData;
  bool emittedTool = false;
  bool recordedThinking = false;
}
