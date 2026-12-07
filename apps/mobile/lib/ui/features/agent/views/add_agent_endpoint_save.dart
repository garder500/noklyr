import 'package:flutter/widgets.dart';
import 'package:noklyr/data/services/ai_gateway_urls.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_controller.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_providers.dart';

/// Raised when the form cannot build a valid endpoint (Cloudflare ids, missing
/// on-device file). The screen shows [message] in an error banner.
class AgentEndpointSaveException implements Exception {
  const AgentEndpointSaveException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Persists the form as a new assistant, or updates the one being edited.
/// Throws [AgentEndpointSaveException] for invalid Cloudflare / on-device
/// setups so the screen can show a localized error banner.
Future<AgentEndpoint?> saveAgentEndpoint({
  required AgentEndpointFormController form,
  required AgentViewModel viewModel,
  int? contextWindow,
  BuildContext? context,
}) async {
  var baseUrl = form.url.text.trim();
  final rawModel = form.model.text.trim();
  String? modelId = rawModel.isEmpty ? null : rawModel;
  if (form.isLocal && baseUrl.isEmpty) {
    throw AgentEndpointSaveException(
      context?.tr(
            'Choisissez un modèle embarqué ou téléchargez-en un.',
            'Choose an on-device model or download one.',
          ) ??
          'Choisissez un modèle embarqué ou téléchargez-en un.',
    );
  }
  if (form.provider.usesCloudflare) {
    try {
      baseUrl = buildCloudflareUrl(
        accountId: form.cfAccount.text,
        gatewayId: form.cfGateway.text,
        route: form.route,
      );
      modelId = cloudflareModelId(form.route, form.model.text);
    } on ArgumentError catch (e) {
      final err = e.message ?? e;
      throw AgentEndpointSaveException(
        context?.tr(
              'Configuration Cloudflare invalide : $err',
              'Invalid Cloudflare configuration: $err',
            ) ??
            'Configuration Cloudflare invalide : $err',
      );
    }
  }
  final initial = form.initialEndpoint;
  final parsedSteps = int.tryParse(form.maxSteps.text.trim()) ?? 0;
  final steps = parsedSteps < 0 ? 0 : parsedSteps;
  final parsedWindow = int.tryParse(form.contextWindow.text.trim());
  final resolvedWindow =
      (parsedWindow != null && parsedWindow >= 512) ? parsedWindow : contextWindow;
  final compactionText = form.compactionModel.text.trim();
  final visionEndpointId = form.visionEndpointId?.trim();
  final visionModelText = form.visionModel.text.trim();
  final order = form.provider.usesOpenRouter
      ? parseProviderOrder(form.providerOrder.text)
      : (initial?.providerOrder ?? const <String>[]);
  if (initial == null) {
    return viewModel.addEndpoint(
      label: form.label.text.trim(),
      baseUrl: baseUrl,
      kind: form.kind,
      model: modelId,
      apiKey: form.apiKey.text.trim(),
      systemPrompt: form.isGateway ? null : form.systemPrompt.text.trim(),
      executionMode: form.executionMode,
      toolCallingMode: form.toolCallingMode,
      maxSteps: steps,
      contextWindow: resolvedWindow,
      autoCompactEnabled: form.autoCompactEnabled,
      autoCompactThresholdPercent: form.autoCompactThresholdPercent,
      responseStyle: form.responseStyle,
      compactionModel: compactionText.isEmpty ? null : compactionText,
      enableLocalSshTools: form.enableSsh,
      enableLocalS3Tools: form.enableS3,
      enableLocalMemoryTools: form.enableMemory,
      enabledMcpServerIds: form.mcpIds.toList(),
      extraHeaders: form.buildHeaders(),
      providerOrder: order,
      visionEndpointId:
          (visionEndpointId == null || visionEndpointId.isEmpty)
          ? null
          : visionEndpointId,
      visionModel: visionModelText.isEmpty ? null : visionModelText,
      enableVisualPreview: form.enableVisualPreview,
      enableTools: form.enableTools,
    );
  }
  final key = form.apiKey.text.trim();
  return viewModel.updateEndpoint(
    id: initial.id,
    label: form.label.text.trim(),
    baseUrl: baseUrl,
    kind: form.kind,
    model: modelId,
    apiKey: key.isEmpty ? null : key,
    systemPrompt: form.isGateway
        ? initial.systemPrompt
        : form.systemPrompt.text.trim(),
    executionMode: form.executionMode,
    toolCallingMode: form.toolCallingMode,
    maxSteps: steps,
    contextWindow: resolvedWindow,
    updateContextWindow: true,
    autoCompactEnabled: form.autoCompactEnabled,
    autoCompactThresholdPercent: form.autoCompactThresholdPercent,
    responseStyle: form.responseStyle,
    compactionModel: compactionText,
    clearCompactionModel: compactionText.isEmpty,
    enableLocalSshTools: form.enableSsh,
    enableLocalS3Tools: form.enableS3,
    enableLocalMemoryTools: form.enableMemory,
    enabledMcpServerIds: form.mcpIds.toList(),
    extraHeaders: form.buildHeaders(),
    providerOrder: order,
    visionEndpointId: visionEndpointId,
    clearVisionEndpointId: visionEndpointId == null || visionEndpointId.isEmpty,
    visionModel: visionModelText,
    clearVisionModel: visionModelText.isEmpty,
    enableVisualPreview: form.enableVisualPreview,
    enableTools: form.enableTools,
  );
}
