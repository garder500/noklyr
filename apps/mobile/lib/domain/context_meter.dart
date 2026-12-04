import 'package:noklyr/domain/models/noklyr_models.dart';

/// Interim context meter (until the Harness ContextManager lands):
/// context usage = last request's prompt / model context window.
class ContextMeter {
  const ContextMeter._();

  /// Conservative window per backend. On-device LiteRT engines run with
  /// 2048 tokens on 8 GB phones (4096 on 10 GB+).
  static int windowFor(AgentEndpoint? ep) {
    if (ep == null) return 128000;
    if (ep.kind == AgentBackendKind.localOnDevice) return 2048;
    final model = (ep.model ?? '').toLowerCase();
    if (model.startsWith('claude')) return 200000;
    return 128000;
  }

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
