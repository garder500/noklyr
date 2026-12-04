import 'dart:io';

import 'package:flutter/services.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Translation engine chosen in Translate Pro.
enum TranslateEngine {
  /// AICore -> ML Kit -> assistant LLM cascade.
  auto,
  mlKit,
  aiCore,

  /// A specific assistant (remote or on-device LLM), see `assistantEndpointId`.
  assistant;

  static TranslateEngine fromName(String? n) => TranslateEngine.values
      .firstWhere((e) => e.name == n, orElse: () => TranslateEngine.auto);
}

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

  /// Translates [text] to [targetLanguage] using:
  /// 1. Android AICore (Gemini Nano) when provisioned on device,
  /// 2. ML Kit On-Device Neural Translation (offline, works on all Android devices),
  /// 3. User's configured AI Assistant LLM as fallback.
  Future<({String output, String engine})> translate({
    required String text,
    required String targetLanguage,
    String sourceLanguage = 'Auto',
    TranslateEngine engine = TranslateEngine.auto,
    String? assistantEndpointId,
  }) async {
    final from = sourceLanguage == 'Auto'
        ? 'the detected source language'
        : sourceLanguage;
    final prompt =
        'Translate the following text from $from to $targetLanguage. '
        'Output ONLY the translation, nothing else.\n\n$text';

    if (engine == TranslateEngine.assistant) {
      final ep = await _pickEndpoint(assistantEndpointId);
      if (ep == null) {
        throw Exception('The selected assistant no longer exists.');
      }
      final out = await _agentClient.completeOnce(
        endpoint: ep,
        system: 'You are a professional translator. '
            'Reply with the translation only, keeping tone and formatting.',
        user: prompt,
      );
      if (out.isEmpty) throw Exception('${ep.label} returned no translation.');
      return (output: out, engine: ep.label);
    }

    // 1. Try Android AICore (Gemini Nano on-device)
    if (engine == TranslateEngine.auto || engine == TranslateEngine.aiCore) {
      final local = await _tryAiCore(prompt);
      if (local != null && local.isNotEmpty) {
        return (output: local, engine: 'AICore (Gemini Nano)');
      }
      if (engine == TranslateEngine.aiCore) {
        throw Exception('AICore (Gemini Nano) is not available on this device.');
      }
    }

    // 2. Try ML Kit On-Device Neural Translation (works on S24 Exynos & all Android)
    String? mlKitError;
    if (Platform.isAndroid) {
      try {
        final mlKit = await _channel.invokeMethod<String>(
          'translate',
          {
            'text': text,
            'sourceLanguage': sourceLanguage,
            'targetLanguage': targetLanguage,
          },
        );
        if (mlKit != null && mlKit.trim().isNotEmpty) {
          return (output: mlKit.trim(), engine: 'ML Kit (On-Device)');
        }
      } catch (e) {
        mlKitError = e.toString();
      }
    }

    if (engine == TranslateEngine.mlKit) {
      throw Exception('ML Kit translation failed${mlKitError != null ? ': $mlKitError' : '.'}');
    }

    // 3. Fallback to configured OpenAI/Anthropic-compatible assistant
    final cloud = await _runFallbackLlm(prompt);
    if (cloud != null && cloud.isNotEmpty) {
      return (output: cloud, engine: 'Assistant LLM');
    }

    throw Exception(
      mlKitError != null
          ? 'On-device translation failed ($mlKitError) and no AI assistant is configured in Agent.'
          : 'On-device AI unavailable and no AI assistant is configured in Agent.',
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

  /// Two transcriptions of the same audio, one forced into each language:
  /// asks the LLM which one is what the person really said. true = A.
  Future<bool?> judgeTranscripts({
    required String? endpointId,
    required String languageA,
    required String languageB,
    required String transcriptA,
    required String transcriptB,
  }) async {
    final ep = await _pickEndpoint(endpointId);
    if (ep == null) return null;
    final out = await _agentClient.completeOnce(
      endpoint: ep,
      system: 'You compare two speech-recognition transcripts of the SAME audio. '
          'One recognizer assumed $languageA, the other $languageB. The wrong one '
          'is usually garbled or meaningless. Answer with a single letter: A or B.',
      user: 'A ($languageA): "$transcriptA"\nB ($languageB): "$transcriptB"\n'
          'Which transcript is what the person actually said?',
    );
    final t = out.trim().toUpperCase();
    if (t.startsWith('A')) return true;
    if (t.startsWith('B')) return false;
    return null;
  }

  /// Assistants usable for one-shot prompts (everything but WS gateways).
  Future<List<AgentEndpoint>> listUsableEndpoints() async =>
      (await agentRepository.listEndpoints())
          .where((e) => e.kind != AgentBackendKind.remoteGateway)
          .toList();

  Future<AgentEndpoint?> _pickEndpoint(String? id) async {
    final all = await listUsableEndpoints();
    if (id == null) return all.firstOrNull;
    return all.where((e) => e.id == id).firstOrNull;
  }

  Future<String?> _runFallbackLlm(String prompt) async {
    final ep = await _pickEndpoint(null);
    if (ep == null) return null;
    // Routed by backend kind (on-device endpoints used to be sent to the
    // OpenAI path and always failed).
    return _agentClient.completeOnce(
      endpoint: ep,
      system: 'Follow the instruction exactly. Output only what is asked.',
      user: prompt,
    );
  }
}
