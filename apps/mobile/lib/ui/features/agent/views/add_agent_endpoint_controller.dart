import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/ai_gateway_urls.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_providers.dart';

/// Editable state of the assistant form: text controllers, the selected
/// provider and everything derived from it. The widget layer only renders it.
class AgentEndpointFormController {
  AgentEndpointFormController({this.initialEndpoint}) {
    final initial = initialEndpoint;
    if (initial == null) {
      _applyDefaults(AgentProviderPreset.hermes);
    } else {
      _loadEndpoint(initial);
    }
    cfAccount.addListener(_onCloudflareChanged);
    cfGateway.addListener(_onCloudflareChanged);
  }

  /// Assistant being edited; `null` means creation.
  final AgentEndpoint? initialEndpoint;

  final label = TextEditingController();
  final url = TextEditingController();
  final model = TextEditingController();
  final apiKey = TextEditingController();
  final systemPrompt = TextEditingController();
  final appName = TextEditingController();
  final siteUrl = TextEditingController();
  final providerOrder = TextEditingController();
  final cfAccount = TextEditingController();
  final cfGateway = TextEditingController();
  final cfToken = TextEditingController();
  final hfToken = TextEditingController();
  final headers = TextEditingController();
  final maxSteps = TextEditingController();
  final contextWindow = TextEditingController();
  final compactionModel = TextEditingController();
  final visionModel = TextEditingController();
  final mcpIds = <String>{};

  final _drafts = <AgentProviderPreset, AgentProviderDraft>{};

  AgentProviderPreset provider = AgentProviderPreset.hermes;
  AgentBackendKind kind = AgentBackendKind.remoteGateway;
  CloudflareRoute route = CloudflareRoute.compat;
  AgentExecutionMode executionMode = AgentExecutionMode.policy;
  ToolCallingMode toolCallingMode = ToolCallingMode.fileDriven;
  ResponseStyle responseStyle = ResponseStyle.concise;
  bool autoCompactEnabled = true;
  int autoCompactThresholdPercent = 80;
  bool enableTools = true;
  bool _enableToolsTouched = false;
  bool enableSsh = true;
  bool enableS3 = true;
  bool enableMemory = true;
  bool enableVisualPreview = true;
  String? visionEndpointId;

  /// Called whenever the provider/kind changes, so the screen rebuilds.
  VoidCallback? onChanged;

  bool get isEditing => initialEndpoint != null;

  bool get isLocal =>
      provider.usesLocalModels || kind == AgentBackendKind.localOnDevice;

  bool get isGateway =>
      provider.isGateway || kind == AgentBackendKind.remoteGateway;

  bool get supportsFetch => provider.supportsModelFetch;

  String? get cfPreviewUrl {
    if (!provider.usesCloudflare) return null;
    final account = cfAccount.text.trim();
    final gateway = cfGateway.text.trim();
    if (account.isEmpty || gateway.isEmpty) return null;
    try {
      return buildCloudflareUrl(
        accountId: account,
        gatewayId: gateway,
        route: route,
      );
    } on ArgumentError {
      return null;
    }
  }

  void _onCloudflareChanged() => onChanged?.call();

  void _applyDefaults(AgentProviderPreset preset) {
    provider = preset;
    kind = preset.kind;
    route = CloudflareRoute.compat;
    label.text = preset.suggestedLabel;
    url.text = preset.defaultUrl;
    model.text = preset.defaultModel;
    apiKey.clear();
    appName.text = preset.usesOpenRouter ? 'Noklyr' : '';
    siteUrl.clear();
    providerOrder.clear();
    cfAccount.clear();
    cfGateway.clear();
    cfToken.clear();
    if (!_enableToolsTouched) {
      enableTools = !(preset.usesLocalModels ||
          preset.kind == AgentBackendKind.localOnDevice);
    }
  }

  void _loadEndpoint(AgentEndpoint endpoint) {
    final preset = inferProviderPreset(endpoint);
    provider = preset;
    kind = endpoint.kind;
    label.text = endpoint.label;
    url.text = endpoint.baseUrl;
    model.text = endpoint.model ?? '';
    systemPrompt.text = endpoint.systemPrompt ?? '';
    executionMode = endpoint.executionMode;
    toolCallingMode = endpoint.toolCallingMode;
    enableTools = endpoint.enableTools;
    _enableToolsTouched = true;
    enableSsh = endpoint.enableLocalSshTools;
    enableS3 = endpoint.enableLocalS3Tools;
    enableMemory = endpoint.enableLocalMemoryTools;
    mcpIds.addAll(endpoint.enabledMcpServerIds);
    providerOrder.text = endpoint.providerOrder.join(', ');
    appName.text = endpoint.extraHeaders['X-Title'] ?? '';
    siteUrl.text = endpoint.extraHeaders['HTTP-Referer'] ?? '';
    cfToken.text = cloudflareTokenFromHeaders(endpoint.extraHeaders);
    headers.text = formatHeaderLines(endpoint.extraHeaders);
    maxSteps.text = endpoint.maxSteps > 0 ? '${endpoint.maxSteps}' : '';
    contextWindow.text = (endpoint.contextWindow ?? 0) > 0
        ? '${endpoint.contextWindow}'
        : '';
    autoCompactEnabled = endpoint.autoCompactEnabled;
    autoCompactThresholdPercent =
        endpoint.autoCompactThresholdPercent.clamp(10, 95);
    responseStyle = endpoint.responseStyle;
    compactionModel.text = endpoint.compactionModel ?? '';
    visionEndpointId = endpoint.visionEndpointId;
    visionModel.text = endpoint.visionModel ?? '';
    enableVisualPreview = endpoint.enableVisualPreview;
    if (preset.usesCloudflare) {
      final parts = parseCloudflareBaseUrl(endpoint.baseUrl);
      if (parts != null) {
        cfAccount.text = parts.account;
        cfGateway.text = parts.gateway;
        route = parts.route;
      }
    }
  }

  AgentProviderDraft _snapshot() => AgentProviderDraft(
    label: label.text,
    url: url.text,
    model: model.text,
    apiKey: apiKey.text,
    appName: appName.text,
    siteUrl: siteUrl.text,
    providerOrder: providerOrder.text,
    cfAccount: cfAccount.text,
    cfGateway: cfGateway.text,
    cfToken: cfToken.text,
    cfRoute: route,
    kind: kind,
  );

  /// Switches provider, restoring that provider's own draft if it was visited
  /// before — typed input is never lost.
  void switchProvider(AgentProviderPreset? next) {
    if (next == null || next == provider) return;
    _drafts[provider] = _snapshot();
    final saved = _drafts[next];
    provider = next;
    if (saved == null) {
      _applyDefaults(next);
    } else {
      label.text = saved.label;
      url.text = saved.url;
      model.text = saved.model;
      apiKey.text = saved.apiKey;
      appName.text = saved.appName;
      siteUrl.text = saved.siteUrl;
      providerOrder.text = saved.providerOrder;
      cfAccount.text = saved.cfAccount;
      cfGateway.text = saved.cfGateway;
      cfToken.text = saved.cfToken;
      route = saved.cfRoute;
      kind = saved.kind;
    }
    if (!isEditing && !_enableToolsTouched) {
      enableTools = !isLocal;
    }
    onChanged?.call();
  }

  void selectKind(AgentBackendKind next) {
    kind = next;
    if (!isEditing && !_enableToolsTouched) {
      enableTools = !isLocal;
    }
    onChanged?.call();
  }

  void selectRoute(CloudflareRoute next) {
    route = next;
    kind = next.wireKind == CloudflareWireKind.anthropicMessages
        ? AgentBackendKind.anthropic
        : AgentBackendKind.openAiCompatible;
    onChanged?.call();
  }

  void toggleMcp(String id) {
    if (!mcpIds.remove(id)) mcpIds.add(id);
    onChanged?.call();
  }

  void setModel(String value) {
    model.text = value;
    onChanged?.call();
  }

  void selectExecutionMode(AgentExecutionMode mode) {
    executionMode = mode;
    onChanged?.call();
  }

  void selectToolCallingMode(ToolCallingMode mode) {
    toolCallingMode = mode;
    onChanged?.call();
  }

  void setEnableTools(bool value) {
    enableTools = value;
    _enableToolsTouched = true;
    onChanged?.call();
  }

  void setSsh(bool value) {
    enableSsh = value;
    onChanged?.call();
  }

  void setS3(bool value) {
    enableS3 = value;
    onChanged?.call();
  }

  void setMemory(bool value) {
    enableMemory = value;
    onChanged?.call();
  }

  void setVisualPreview(bool value) {
    enableVisualPreview = value;
    onChanged?.call();
  }

  void selectVisionEndpoint(String? endpointId) {
    visionEndpointId = endpointId;
    onChanged?.call();
  }

  void setVisionModel(String value) {
    visionModel.text = value;
    onChanged?.call();
  }

  void selectResponseStyle(ResponseStyle style) {
    responseStyle = style;
    onChanged?.call();
  }

  void setAutoCompact(bool value) {
    autoCompactEnabled = value;
    onChanged?.call();
  }

  void setAutoCompactThreshold(int pct) {
    autoCompactThresholdPercent = pct.clamp(10, 95);
    onChanged?.call();
  }

  /// Generated headers (OpenRouter attribution, Cloudflare gateway token)
  /// merged with the free-form ones.
  Map<String, String> buildHeaders() {
    final result = parseHeaderLines(headers.text);
    if (provider.usesOpenRouter) {
      final name = appName.text.trim();
      if (name.isNotEmpty) result['X-Title'] = name;
      final site = siteUrl.text.trim();
      if (site.isNotEmpty) result['HTTP-Referer'] = site;
    }
    if (provider.usesCloudflare) {
      final raw = cfToken.text.trim();
      if (raw.isNotEmpty) {
        final token = raw.toLowerCase().startsWith('bearer ')
            ? raw.substring(7).trim()
            : raw;
        result['cf-aig-authorization'] = 'Bearer $token';
      }
    }
    return result;
  }

  /// Persists the assistant (create or update) — see
  /// `saveAgentEndpoint` in `add_agent_endpoint_save.dart`.

  void dispose() {
    cfAccount.removeListener(_onCloudflareChanged);
    cfGateway.removeListener(_onCloudflareChanged);
    for (final ctrl in [
      label,
      url,
      model,
      apiKey,
      systemPrompt,
      appName,
      siteUrl,
      providerOrder,
      cfAccount,
      cfGateway,
      cfToken,
      hfToken,
      headers,
      maxSteps,
      contextWindow,
      compactionModel,
      visionModel,
    ]) {
      ctrl.dispose();
    }
  }
}
