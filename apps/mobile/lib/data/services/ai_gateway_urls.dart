/// Pure helpers for AI gateway endpoints (no Flutter, no I/O).
///
/// Noklyr stores an [AgentEndpoint.baseUrl] verbatim, so a Cloudflare AI
/// Gateway can be configured in two ways: paste the fully-built gateway URL,
/// or build it here from the account id, gateway id and a route. Cloudflare
/// exposes one OpenAI-compatible surface (`/compat`) plus per-provider native
/// routes; both shapes are covered by [CloudflareRoute].
library;

/// Request/response shape spoken by a Cloudflare route.
enum CloudflareWireKind {
  /// OpenAI `chat/completions` JSON + SSE.
  openAiChat,

  /// Anthropic `v1/messages` JSON + SSE.
  anthropicMessages,
}

/// Routes exposed by a Cloudflare AI Gateway.
///
/// [providerSlug] is the Cloudflare path segment (also the model namespace
/// used by the `/compat` endpoint). It is empty for [compat], which is not
/// tied to a single provider.
enum CloudflareRoute {
  compat('Unified (compat)', CloudflareWireKind.openAiChat, ''),
  openai('OpenAI', CloudflareWireKind.openAiChat, 'openai'),
  anthropic('Anthropic', CloudflareWireKind.anthropicMessages, 'anthropic'),
  workersAi('Workers AI', CloudflareWireKind.openAiChat, 'workers-ai'),
  googleAiStudio(
    'Google AI Studio',
    CloudflareWireKind.openAiChat,
    'google-ai-studio',
  ),
  deepseek('DeepSeek', CloudflareWireKind.openAiChat, 'deepseek'),
  grok('Grok (xAI)', CloudflareWireKind.openAiChat, 'grok'),
  groq('Groq', CloudflareWireKind.openAiChat, 'groq');

  const CloudflareRoute(this.label, this.wireKind, this.providerSlug);

  /// Human-readable name for pickers.
  final String label;

  /// Wire format the route expects.
  final CloudflareWireKind wireKind;

  /// Cloudflare provider segment; empty for [compat].
  final String providerSlug;

  /// Full chat URL for this route on the given gateway.
  ///
  /// Throws [ArgumentError] when [accountId] or [gatewayId] is empty or
  /// contains a character that would corrupt the URL.
  String path(String accountId, String gatewayId) {
    final account = _cleanSegment(accountId, 'accountId');
    final gateway = _cleanSegment(gatewayId, 'gatewayId');
    return '$cloudflareGatewayBaseUrl/$account/$gateway/$_suffix';
  }

  String get _suffix => switch (this) {
    CloudflareRoute.compat => 'compat/chat/completions',
    CloudflareRoute.anthropic => 'anthropic/v1/messages',
    _ => '$providerSlug/chat/completions',
  };
}

/// Root of the Cloudflare AI Gateway API.
const String cloudflareGatewayBaseUrl = 'https://gateway.ai.cloudflare.com/v1';

/// Builds the full Cloudflare AI Gateway chat URL, trimming both ids.
///
/// Never returns a malformed URL: an empty id or one containing `/`, `?` or
/// whitespace throws [ArgumentError] instead.
String buildCloudflareUrl({
  required String accountId,
  required String gatewayId,
  required CloudflareRoute route,
}) =>
    route.path(accountId.trim(), gatewayId.trim());

/// Model id to send for [route].
///
/// * Native routes (`/openai/…`, `/anthropic/…`) take the bare model name:
///   the provider is already in the URL, so prefixing would send
///   `openai/…` where OpenAI expects `gpt-4o`.
/// * The unified route (`/compat`) cannot infer a provider, so the model must
///   already be namespaced (`anthropic/claude-sonnet-4-5`,
///   `workers-ai/@cf/meta/llama-3.1-8b-instruct`). A bare model throws
///   [ArgumentError] instead of silently routing to the wrong upstream.
String cloudflareModelId(CloudflareRoute route, String model) {
  final trimmed = model.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError.value(model, 'model', 'must not be empty');
  }
  if (route != CloudflareRoute.compat) return trimmed;
  if (!trimmed.contains('/')) {
    throw ArgumentError.value(
      model,
      'model',
      'la route unifiée (compat) exige un modèle préfixé par le provider '
      "(ex. anthropic/claude-sonnet-4-5)",
    );
  }
  return trimmed;
}

String _cleanSegment(String value, String name) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError.value(value, name, 'must not be empty');
  }
  if (trimmed.contains('/') ||
      trimmed.contains('?') ||
      trimmed.contains(RegExp(r'\s'))) {
    throw ArgumentError.value(
      value,
      name,
      "must not contain '/', '?' or whitespace",
    );
  }
  return trimmed;
}
