import 'dart:convert';

import 'package:noklyr/data/harness/transcript.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Estimated token savings across prompt cache hits, JSON/log compression,
/// and zero-LLM observation masking.
class TokenSavingsReport {
  const TokenSavingsReport({
    required this.cacheReadTokens,
    required this.compressionSavedTokens,
    required this.prunedSavedTokens,
  });

  final int cacheReadTokens;
  final int compressionSavedTokens;
  final int prunedSavedTokens;

  int get totalSavedTokens =>
      cacheReadTokens + compressionSavedTokens + prunedSavedTokens;
}

/// Interim context meter (until the Harness ContextManager lands):
/// context usage = last request's prompt / model context window.
class ContextMeter {
  const ContextMeter._();

  static TokenSavingsReport estimateSavings(
    AgentConversation? conv,
    List<AgentMessage> messages,
    String Function(String) compactToolOutput,
  ) {
    var compressionSavedChars = 0;
    for (final m in rowsSinceCompaction(messages)) {
      final raw = m.toolOutput;
      if (m.role == AgentMessageRole.tool && raw != null && raw.isNotEmpty) {
        final compacted = compactToolOutput(raw);
        if (raw.length > compacted.length) {
          compressionSavedChars += raw.length - compacted.length;
        }
      }
    }

    final fullIdx = messages.lastIndexWhere(
      (m) => m.role == AgentMessageRole.compaction && !isMaskCompaction(m),
    );
    var prunedSavedChars = 0;
    for (var i = fullIdx + 1; i < messages.length; i++) {
      final m = messages[i];
      if (isMaskCompaction(m)) {
        try {
          final d = jsonDecode(m.toolInput ?? '');
          if (d is Map && d['savedChars'] is num) {
            prunedSavedChars += (d['savedChars'] as num).toInt();
          }
        } catch (_) {}
      }
    }

    return TokenSavingsReport(
      cacheReadTokens: conv?.cacheReadTokens ?? 0,
      compressionSavedTokens: (compressionSavedChars / 3.5).round(),
      prunedSavedTokens: (prunedSavedChars / 3.5).round(),
    );
  }

  /// Context window: the assistant's setting, else the model family default.
  /// On-device LiteRT engines run with 2048 tokens on 8 GB phones (4096 on 10 GB+).
  static int windowFor(AgentEndpoint? ep) {
    if (ep == null) return 128000;
    final set = ep.contextWindow;
    if (set != null && set > 0) return set;
    return defaultWindowFor(ep);
  }

  /// Automatic context window per model family (ignoring any manual override).
  static int defaultWindowFor(AgentEndpoint? ep) {
    if (ep == null) return 128000;
    if (ep.kind == AgentBackendKind.localOnDevice) return 2048;
    final m = (ep.model ?? '').toLowerCase();
    for (final (prefix, window) in _known) {
      if (m.contains(prefix)) return window;
    }
    return 128000;
  }

  /// Conservative windows of common model families (first match wins).
  static const _known = [
    ('claude', 200000),
    ('gemini', 1000000),
    ('gpt-4.1', 1000000),
    ('gpt-5', 400000),
    ('gpt-4o', 128000),
    ('o3', 200000),
    ('o4', 200000),
    ('deepseek', 1000000),
    ('kimi', 128000),
    ('qwen', 128000),
    ('glm', 128000),
    ('mistral', 128000),
    ('llama', 128000),
  ];

  static int percent(AgentConversation? conv, AgentEndpoint? ep) {
    final used = conv?.contextPromptTokens ?? 0;
    if (used <= 0) return 0;
    return ((used / windowFor(ep)) * 100).round().clamp(0, 100);
  }

  /// "34k" / "1M" style.
  static String short(int tokens) {
    if (tokens >= 1000000) {
      final m = tokens / 1000000;
      final rounded = (m * 10).round() / 10;
      return rounded == rounded.truncateToDouble()
          ? '${rounded.toInt()}M'
          : '${rounded.toStringAsFixed(1)}M';
    }
    if (tokens >= 1000) {
      return '${(tokens / 1000).toStringAsFixed(tokens >= 10000 ? 0 : 1)}k';
    }
    return '$tokens';
  }
}
