import 'package:noklyr/domain/models/noklyr_models.dart';

/// Interim context meter (until the Harness ContextManager lands):
/// context usage = last request's prompt / model context window.
class ContextMeter {
  const ContextMeter._();

  /// Context window: the assistant's setting, else a conservative value per
  /// model family. On-device LiteRT engines run with 2048 tokens on 8 GB
  /// phones (4096 on 10 GB+).
  static int windowFor(AgentEndpoint? ep) {
    if (ep == null) return 128000;
    final set = ep.contextWindow;
    if (set != null && set > 0) return set;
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
    ('deepseek', 128000),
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

  /// "34k" style.
  static String short(int tokens) => tokens >= 1000
      ? '${(tokens / 1000).toStringAsFixed(tokens >= 10000 ? 0 : 1)}k'
      : '$tokens';
}
