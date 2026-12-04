import 'dart:io';

import 'package:flutter/services.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Hybrid On-Device AI Router:
/// 1. Tries Android AICore (Gemini Nano on Samsung S24 / Pixel) via `MethodChannel`.
/// 2. Transparently falls back to the user's configured Anthropic/OpenAI assistant
///    when AICore is unavailable or offline.
class OnDeviceAiService {
  OnDeviceAiService({
    required this.agentRepository,
    AgentClientService? agentClient,
    MethodChannel? channel,
  })  : _agentClient = agentClient ?? AgentClientService(),
        _channel = channel ?? const MethodChannel('com.noklyr.app/aicore');

  final AgentRepository agentRepository;
  final AgentClientService _agentClient;
  final MethodChannel _channel;

  Future<bool> isAiCoreAvailable() async {
    if (!Platform.isAndroid) return false;
    try {
      final available = await _channel.invokeMethod<bool>('isAvailable');
      return available ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Translates [text] to [targetLanguage] using AICore first, with cloud LLM fallback.
  Future<({String output, String engine})> translate({
    required String text,
    required String targetLanguage,
    String sourceLanguage = 'Auto',
  }) async {
    final prompt =
        'Translate the following text from $sourceLanguage to $targetLanguage. '
        'Output ONLY the translation, nothing else.\n\n$text';

    // 1. Try Samsung S24 / Android AICore (Gemini Nano on-device)
    final local = await _tryAiCore(prompt);
    if (local != null && local.isNotEmpty) {
      return (output: local, engine: 'AICore (On-Device)');
    }

    // 2. Fallback to configured Anthropic or OpenAI-compatible assistant
    final cloud = await _runFallbackLlm(prompt);
    if (cloud != null && cloud.isNotEmpty) {
      return (output: cloud, engine: 'Assistant LLM');
    }

    throw Exception(
      'AICore unavailable on this device and no Claude/OpenAI assistant is configured in Agent.',
    );
  }

  /// Concise summary (logs, alerts, thread titles) via AICore -> LLM fallback.
  Future<({String output, String engine})> summarize(String text) async {
    final prompt =
        'Summarize concisely in 1-2 sentences:\n\n$text';

    final local = await _tryAiCore(prompt);
    if (local != null && local.isNotEmpty) {
      return (output: local, engine: 'AICore (On-Device)');
    }
    final cloud = await _runFallbackLlm(prompt);
    if (cloud != null && cloud.isNotEmpty) {
      return (output: cloud, engine: 'Assistant LLM');
    }
    throw Exception('No on-device AICore or cloud LLM available.');
  }

  Future<String?> _tryAiCore(String prompt) async {
    if (!Platform.isAndroid) return null;
    try {
      final res = await _channel.invokeMethod<String>(
        'generate',
        {'prompt': prompt},
      );
      return res?.trim();
    } catch (_) {
      return null;
    }
  }

  Future<String?> _runFallbackLlm(String prompt) async {
    final endpoints = await agentRepository.listEndpoints();
    final ep = endpoints
        .where((e) => e.kind != AgentBackendKind.remoteGateway)
        .firstOrNull;
    if (ep == null) return null;

    final msg = AgentMessage(
      id: 'util_${DateTime.now().microsecondsSinceEpoch}',
      endpointId: ep.id,
      conversationId: 'util',
      role: AgentMessageRole.user,
      content: prompt,
      createdAt: DateTime.now(),
    );

    final stream = ep.kind == AgentBackendKind.anthropic
        ? _agentClient.streamAnthropic(endpoint: ep, history: [msg])
        : _agentClient.streamOpenAiCompatible(endpoint: ep, history: [msg]);

    final buf = StringBuffer();
    await for (final ev in stream) {
      if (ev is AgentTextDeltaEvent) buf.write(ev.delta);
      if (ev is AgentErrorEvent) throw Exception(ev.message);
    }
    return buf.toString().trim();
  }
}
