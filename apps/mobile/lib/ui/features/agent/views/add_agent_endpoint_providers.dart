import 'package:noklyr/data/services/ai_gateway_urls.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Providers offered by the single "Fournisseur" dropdown.
///
/// Each value carries everything the form needs to prefill itself: the wire
/// protocol ([kind]), the default URL, a relevant model placeholder, a
/// suggested label, and which blocks must be shown. Provider-specific logic
/// (Cloudflare gateway, OpenRouter metadata, on-device models) is exposed as
/// booleans so the form never hard-codes names.
enum AgentProviderPreset {
  hermes,
  gemini,
  anthropic,
  openai,
  cloudflare,
  openRouter,
  openAiCompatible,
  anthropicCompatible,
  local,
  ws,
  custom;

  String get label => switch (this) {
    AgentProviderPreset.hermes => 'Hermes',
    AgentProviderPreset.gemini => 'Gemini',
    AgentProviderPreset.anthropic => 'Anthropic',
    AgentProviderPreset.openai => 'OpenAI',
    AgentProviderPreset.cloudflare => 'Cloudflare AI Gateway',
    AgentProviderPreset.openRouter => 'OpenRouter',
    AgentProviderPreset.openAiCompatible => 'OpenAI Compatible',
    AgentProviderPreset.anthropicCompatible => 'Anthropic Compatible',
    AgentProviderPreset.local => 'Local',
    AgentProviderPreset.ws => 'WS',
    AgentProviderPreset.custom => 'Autre',
  };

  String get helper => switch (this) {
    AgentProviderPreset.hermes =>
      'Gateway Hermes en WebSocket · JSON-RPC sur /api/ws, jeton facultatif.',
    AgentProviderPreset.gemini =>
      'Google AI Studio · surface compatible OpenAI.',
    AgentProviderPreset.anthropic => 'API Messages d’Anthropic.',
    AgentProviderPreset.openai => 'API OpenAI standard.',
    AgentProviderPreset.cloudflare =>
      'Passerelle AI Gateway : compte, gateway et route.',
    AgentProviderPreset.openRouter =>
      'OpenRouter · métadonnées d’application et ordre des fournisseurs.',
    AgentProviderPreset.openAiCompatible =>
      'Tout serveur compatible OpenAI (Ollama, vLLM, DeepSeek…).',
    AgentProviderPreset.anthropicCompatible =>
      'Tout serveur compatible Anthropic Messages.',
    AgentProviderPreset.local =>
      'Modèle embarqué sur l’appareil · LiteRT-LM, aucune clé requise.',
    AgentProviderPreset.ws => 'Gateway WebSocket générique.',
    AgentProviderPreset.custom =>
      'Configuration libre : tous les champs sont modifiables.',
  };

  AgentBackendKind get kind => switch (this) {
    AgentProviderPreset.hermes => AgentBackendKind.remoteGateway,
    AgentProviderPreset.gemini => AgentBackendKind.openAiCompatible,
    AgentProviderPreset.anthropic => AgentBackendKind.anthropic,
    AgentProviderPreset.openai => AgentBackendKind.openAiCompatible,
    AgentProviderPreset.cloudflare => AgentBackendKind.openAiCompatible,
    AgentProviderPreset.openRouter => AgentBackendKind.openAiCompatible,
    AgentProviderPreset.openAiCompatible => AgentBackendKind.openAiCompatible,
    AgentProviderPreset.anthropicCompatible => AgentBackendKind.anthropic,
    AgentProviderPreset.local => AgentBackendKind.localOnDevice,
    AgentProviderPreset.ws => AgentBackendKind.remoteGateway,
    AgentProviderPreset.custom => AgentBackendKind.openAiCompatible,
  };

  String get defaultUrl => switch (this) {
    AgentProviderPreset.hermes => 'ws://192.168.1.10:8080/api/ws',
    AgentProviderPreset.gemini =>
      'https://generativelanguage.googleapis.com/v1beta/openai/',
    AgentProviderPreset.anthropic => 'https://api.anthropic.com',
    AgentProviderPreset.openai => 'https://api.openai.com/v1',
    AgentProviderPreset.cloudflare => '',
    AgentProviderPreset.openRouter => 'https://openrouter.ai/api/v1',
    AgentProviderPreset.ws => 'ws://192.168.1.10:8765/ws',
    AgentProviderPreset.openAiCompatible ||
    AgentProviderPreset.anthropicCompatible ||
    AgentProviderPreset.local ||
    AgentProviderPreset.custom => '',
  };

  String get urlHint => switch (this) {
    AgentProviderPreset.hermes => 'ws://… ou http://… · JSON-RPC /api/ws',
    AgentProviderPreset.openAiCompatible => 'https://api.exemple.com/v1',
    AgentProviderPreset.anthropicCompatible => 'https://api.exemple.com',
    AgentProviderPreset.ws => 'ws://…',
    AgentProviderPreset.custom => 'https://…',
    _ => '',
  };

  String get defaultModel => switch (this) {
    AgentProviderPreset.gemini => 'gemini-2.5-flash',
    AgentProviderPreset.anthropic => 'claude-sonnet-4-5',
    AgentProviderPreset.openai => 'gpt-4o-mini',
    AgentProviderPreset.cloudflare => 'anthropic/claude-sonnet-4-5',
    AgentProviderPreset.openRouter => 'deepseek/deepseek-chat',
    AgentProviderPreset.anthropicCompatible => 'claude-sonnet-4-5',
    AgentProviderPreset.local => 'local-llm',
    AgentProviderPreset.custom => '',
    _ => '',
  };

  String get modelHint => switch (this) {
    AgentProviderPreset.gemini => 'gemini-2.5-flash',
    AgentProviderPreset.anthropic => 'claude-sonnet-4-5',
    AgentProviderPreset.openai => 'gpt-4o-mini',
    AgentProviderPreset.openRouter => 'deepseek/deepseek-chat',
    AgentProviderPreset.openAiCompatible => 'nom-du-modèle (ex. deepseek-chat)',
    AgentProviderPreset.anthropicCompatible => 'claude-sonnet-4-5',
    AgentProviderPreset.local => 'nom du modèle embarqué',
    AgentProviderPreset.custom => 'nom-du-modèle',
    _ => '',
  };

  String get suggestedLabel => switch (this) {
    AgentProviderPreset.hermes => 'Hermes',
    AgentProviderPreset.gemini => 'Gemini',
    AgentProviderPreset.anthropic => 'Anthropic',
    AgentProviderPreset.openai => 'OpenAI',
    AgentProviderPreset.cloudflare => 'Cloudflare AI Gateway',
    AgentProviderPreset.openRouter => 'OpenRouter',
    AgentProviderPreset.openAiCompatible => 'OpenAI Compatible',
    AgentProviderPreset.anthropicCompatible => 'Anthropic Compatible',
    AgentProviderPreset.local => 'Local',
    AgentProviderPreset.ws => 'WS',
    AgentProviderPreset.custom => '',
  };

  /// WebSocket assistant: no model, system prompt or local harness tools.
  bool get isGateway =>
      this == AgentProviderPreset.hermes || this == AgentProviderPreset.ws;
  bool get showsUrl => this != AgentProviderPreset.local;
  bool get showsModel => !isGateway;
  bool get showsApiKey => this != AgentProviderPreset.local;
  bool get usesLocalModels => this == AgentProviderPreset.local;
  bool get usesCloudflare => this == AgentProviderPreset.cloudflare;
  bool get usesOpenRouter => this == AgentProviderPreset.openRouter;

  bool get supportsModelFetch => switch (this) {
    AgentProviderPreset.gemini ||
    AgentProviderPreset.anthropic ||
    AgentProviderPreset.openai ||
    AgentProviderPreset.openRouter ||
    AgentProviderPreset.openAiCompatible ||
    AgentProviderPreset.anthropicCompatible ||
    AgentProviderPreset.custom => true,
    _ => false,
  };
}

/// Free-text values of one provider, so switching never discards typed input.
class AgentProviderDraft {
  const AgentProviderDraft({
    required this.label,
    required this.url,
    required this.model,
    required this.apiKey,
    required this.appName,
    required this.siteUrl,
    required this.providerOrder,
    required this.cfAccount,
    required this.cfGateway,
    required this.cfToken,
    required this.cfRoute,
    required this.kind,
  });

  final String label;
  final String url;
  final String model;
  final String apiKey;
  final String appName;
  final String siteUrl;
  final String providerOrder;
  final String cfAccount;
  final String cfGateway;
  final String cfToken;
  final CloudflareRoute cfRoute;
  final AgentBackendKind kind;
}

/// Best-effort provider match for an existing assistant being edited.
AgentProviderPreset inferProviderPreset(AgentEndpoint endpoint) {
  final url = endpoint.baseUrl.toLowerCase();
  if (endpoint.kind == AgentBackendKind.localOnDevice) {
    return AgentProviderPreset.local;
  }
  if (url.contains('gateway.ai.cloudflare.com')) {
    return AgentProviderPreset.cloudflare;
  }
  if (url.contains('openrouter.ai')) return AgentProviderPreset.openRouter;
  if (url.contains('generativelanguage.googleapis.com')) {
    return AgentProviderPreset.gemini;
  }
  if (url.contains('api.anthropic.com')) return AgentProviderPreset.anthropic;
  if (url.contains('api.openai.com')) return AgentProviderPreset.openai;
  if (endpoint.kind == AgentBackendKind.remoteGateway) {
    return url.contains('/api/ws')
        ? AgentProviderPreset.hermes
        : AgentProviderPreset.ws;
  }
  if (endpoint.kind == AgentBackendKind.anthropic) {
    return AgentProviderPreset.anthropicCompatible;
  }
  return AgentProviderPreset.openAiCompatible;
}

/// Splits a stored Cloudflare gateway URL back into its form parts, so the
/// edit screen can show the account, gateway and route it was built from.
({String account, String gateway, CloudflareRoute route})?
parseCloudflareBaseUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return null;
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  final root = segments.indexOf('v1');
  if (root < 0 || segments.length < root + 3) return null;
  final tail = segments.skip(root + 3).join('/');
  final route = switch (tail) {
    'compat/chat/completions' => CloudflareRoute.compat,
    'anthropic/v1/messages' => CloudflareRoute.anthropic,
    'workers-ai/chat/completions' => CloudflareRoute.workersAi,
    'google-ai-studio/chat/completions' =>
      CloudflareRoute.googleAiStudio,
    'openai/chat/completions' => CloudflareRoute.openai,
    'deepseek/chat/completions' => CloudflareRoute.deepseek,
    'grok/chat/completions' => CloudflareRoute.grok,
    'groq/chat/completions' => CloudflareRoute.groq,
    _ => null,
  };
  if (route == null) return null;
  return (account: segments[root + 1], gateway: segments[root + 2], route: route);
}

/// Model placeholder for a Cloudflare route (native routes take a bare name,
/// the unified `/compat` route requires a provider prefix).
String cloudflareModelHint(CloudflareRoute route) => switch (route) {
  CloudflareRoute.compat =>
    'préfixé provider/modèle — anthropic/claude-sonnet-4-5',
  CloudflareRoute.anthropic => 'nom du modèle — claude-sonnet-4-5',
  CloudflareRoute.openai => 'nom du modèle — gpt-4o-mini',
  CloudflareRoute.workersAi => 'nom du modèle — @cf/meta/llama-3.3-70b',
  CloudflareRoute.googleAiStudio => 'nom du modèle — gemini-2.5-flash',
  CloudflareRoute.deepseek => 'nom du modèle — deepseek-chat',
  CloudflareRoute.grok => 'nom du modèle — grok-2-latest',
  CloudflareRoute.groq => 'nom du modèle — llama-3.3-70b-versatile',
};

/// Headers the form generates itself; they are hidden from the free-form
/// "en-têtes supplémentaires" editor to avoid duplicates.
const Set<String> managedHeaderKeys = {
  'cf-aig-authorization',
  'x-title',
  'http-referer',
};

/// `Clé: valeur` per line -> headers map (managed keys ignored, blanks skipped).
Map<String, String> parseHeaderLines(String raw) {
  final headers = <String, String>{};
  for (final line in raw.split('\n')) {
    final index = line.indexOf(':');
    if (index <= 0) continue;
    final key = line.substring(0, index).trim();
    final value = line.substring(index + 1).trim();
    if (key.isEmpty || value.isEmpty) continue;
    if (managedHeaderKeys.contains(key.toLowerCase())) continue;
    headers[key] = value;
  }
  return headers;
}

/// Headers map -> `Clé: valeur` lines, minus the managed ones.
String formatHeaderLines(Map<String, String> headers) => [
  for (final entry in headers.entries)
    if (!managedHeaderKeys.contains(entry.key.toLowerCase()))
      '${entry.key}: ${entry.value}',
].join('\n');

/// Comma-separated OpenRouter provider slugs -> trimmed, empty-free list.
List<String> parseProviderOrder(String raw) => raw
    .split(',')
    .map((slug) => slug.trim())
    .where((slug) => slug.isNotEmpty)
    .toList();

/// Token shown in the Cloudflare field: the stored header value without its
/// `Bearer ` prefix.
String cloudflareTokenFromHeaders(Map<String, String> headers) {
  final raw = headers['cf-aig-authorization']?.trim() ?? '';
  if (raw.toLowerCase().startsWith('bearer ')) {
    return raw.substring(7).trim();
  }
  return raw;
}
