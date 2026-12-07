import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/ai_gateway_urls.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/l10n_labels.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_controller.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_fields.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_local_models.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_providers.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_sections.dart';

/// Assistant form body: one "Fournisseur" dropdown drives which fields and
/// provider blocks are visible.
class AgentEndpointFormFields extends StatelessWidget {
  const AgentEndpointFormFields({
    super.key,
    required this.form,
    required this.fetchedModels,
    required this.fetching,
    required this.fetchError,
    required this.formError,
    required this.saving,
    required this.mcpServers,
    required this.onFetch,
    required this.onDismissFetchError,
    required this.onDismissFormError,
    required this.onSave,
    this.availableVisionEndpoints = const [],
    this.fetchedVisionModels = const [],
    this.fetchingVisionModels = false,
    this.visionFetchError,
    this.onFetchVisionModels,
    this.onDismissVisionFetchError,
  });

  final AgentEndpointFormController form;
  final List<RemoteModelInfo> fetchedModels;
  final bool fetching;
  final String? fetchError;
  final String? formError;
  final bool saving;
  final List<ExternalMcpServer> mcpServers;
  final VoidCallback onFetch;
  final VoidCallback onDismissFetchError;
  final VoidCallback onDismissFormError;
  final VoidCallback onSave;
  final List<AgentEndpoint> availableVisionEndpoints;
  final List<RemoteModelInfo> fetchedVisionModels;
  final bool fetchingVisionModels;
  final String? visionFetchError;
  final VoidCallback? onFetchVisionModels;
  final VoidCallback? onDismissVisionFetchError;

  @override
  Widget build(BuildContext context) {
    final preset = form.provider;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<AgentProviderPreset>(
          key: const Key('provider-dropdown'),
          initialValue: preset,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.tr('Fournisseur', 'Provider'),
          ),
          items: [
            for (final item in AgentProviderPreset.values)
              DropdownMenuItem(
                value: item,
                child: Text(item.localizedLabel(context)),
              ),
          ],
          onChanged: form.switchProvider,
        ),
        const SizedBox(height: 6),
        Text(
          preset.localizedHelper(context),
          style: NoklyrTheme.monoStyle(context, fontSize: 10),
        ),
        if (preset == AgentProviderPreset.custom) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<AgentBackendKind>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: AgentBackendKind.openAiCompatible,
                  label: Text('OpenAI'),
                ),
                ButtonSegment(
                  value: AgentBackendKind.anthropic,
                  label: Text('Anthropic'),
                ),
                ButtonSegment(
                  value: AgentBackendKind.localOnDevice,
                  label: Text('Local'),
                ),
                ButtonSegment(
                  value: AgentBackendKind.remoteGateway,
                  label: Text('WS'),
                ),
              ],
              selected: {form.kind},
              onSelectionChanged: (set) => form.selectKind(set.first),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                providerTextField(
                  context,
                  controller: form.label,
                  label: context.tr('Nom de l’assistant', 'Assistant name'),
                  validator: (v) => requiredField(v, context: context),
                ),
                const SizedBox(height: 12),
                if (form.isLocal) ...[
                  LocalModelsSection(
                    urlCtrl: form.url,
                    modelCtrl: form.model,
                    hfTokenCtrl: form.hfToken,
                    labelCtrl: form.label,
                  ),
                  const SizedBox(height: 12),
                  providerTextField(
                    context,
                    controller: form.model,
                    label: context.tr('Modèle embarqué', 'On-device model'),
                    hint: context.tr(
                      'nom du modèle (ex. gemma-4-E2B-it.litertlm)',
                      'model filename (e.g. gemma-4-E2B-it.litertlm)',
                    ),
                    validator: (v) => requiredModel(v, context: context),
                  ),
                ] else
                  ..._remoteFields(context),
                if (fetchError != null) ...[
                  const SizedBox(height: 10),
                  NoklyrErrorBanner(
                    message: fetchError!,
                    onDismiss: onDismissFetchError,
                  ),
                ],
                if (fetchedModels.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  fetchedModelsChips(
                    context,
                    models: fetchedModels,
                    selected: form.model.text.trim(),
                    onSelected: form.setModel,
                  ),
                ],
                if (!form.isGateway) ...[
                  const SizedBox(height: 12),
                  providerTextField(
                    context,
                    controller: form.systemPrompt,
                    label: context.tr(
                      'Invite système (mise en cache automatique)',
                      'System prompt (auto-cached)',
                    ),
                    hint: context.tr(
                      'Tu es mon assistant d’infrastructure personnel.',
                      'You are my personal infrastructure assistant.',
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 12),
                  providerTextField(
                    context,
                    controller: form.maxSteps,
                    label: context.tr(
                      'Limite d’étapes (0 = illimité)',
                      'Step limit (0 = unlimited)',
                    ),
                    hint: '0',
                    keyboardType: TextInputType.number,
                  ),
                ],
                if (formError != null && !preset.usesCloudflare) ...[
                  const SizedBox(height: 10),
                  NoklyrErrorBanner(
                    message: formError!,
                    onDismiss: onDismissFormError,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!form.isGateway)
          harnessToolsSection(
            context,
            enableTools: form.enableTools,
            isLocal: form.isLocal,
            onEnableToolsChanged: form.setEnableTools,
            executionMode: form.executionMode,
            toolCallingMode: form.toolCallingMode,
            onExecutionModeChanged: (mode) => form.selectExecutionMode(mode),
            onToolCallingChanged: (mode) => form.selectToolCallingMode(mode),
            enableSsh: form.enableSsh,
            enableS3: form.enableS3,
            enableMemory: form.enableMemory,
            onSshChanged: (v) => form.setSsh(v),
            onS3Changed: (v) => form.setS3(v),
            onMemoryChanged: (v) => form.setMemory(v),
            mcpServers: mcpServers,
            selectedMcpIds: form.mcpIds,
            onToggleMcp: form.toggleMcp,
          ),
        if (!form.isGateway && form.enableTools)
          visualPreviewSection(
            context,
            enableVisualPreview: form.enableVisualPreview,
            onVisualPreviewChanged: form.setVisualPreview,
            visionEndpointId: form.visionEndpointId,
            onVisionEndpointChanged: form.selectVisionEndpoint,
            availableVisionEndpoints: availableVisionEndpoints,
            visionModelCtrl: form.visionModel,
            fetchedVisionModels: fetchedVisionModels,
            fetchingVisionModels: fetchingVisionModels,
            visionFetchError: visionFetchError,
            onFetchVisionModels: onFetchVisionModels,
            onDismissVisionFetchError: onDismissVisionFetchError,
            onSelectVisionModel: form.setVisionModel,
          ),
        if (!form.isGateway)
          contextAndStyleSection(
            context,
            isLocal: form.isLocal,
            responseStyle: form.responseStyle,
            onResponseStyleChanged: form.selectResponseStyle,
            contextWindowCtrl: form.contextWindow,
            autoCompactEnabled: form.autoCompactEnabled,
            onAutoCompactChanged: form.setAutoCompact,
            autoCompactThresholdPercent: form.autoCompactThresholdPercent,
            onThresholdChanged: form.setAutoCompactThreshold,
            compactionModelCtrl: form.compactionModel,
          ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: saving ? null : onSave,
            child: Text(
              form.isEditing
                  ? context.tr(
                      'Enregistrer les modifications',
                      'Save changes',
                    )
                  : context.tr('Créer l’assistant', 'Create assistant'),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _remoteFields(BuildContext context) {
    final preset = form.provider;
    return [
      if (preset.usesCloudflare)
        cloudflareFields(
          context,
          accountCtrl: form.cfAccount,
          gatewayCtrl: form.cfGateway,
          tokenCtrl: form.cfToken,
          route: form.route,
          onRouteChanged: form.selectRoute,
          previewUrl: form.cfPreviewUrl,
          error: formError,
          onDismissError: onDismissFormError,
        )
      else if (preset.showsUrl)
        providerTextField(
          context,
          controller: form.url,
          label: form.isGateway
              ? context.tr('URL WebSocket', 'WebSocket URL')
              : context.tr('URL de base', 'Base URL'),
          hint: preset.localizedUrlHint(context),
          validator: (v) => requiredField(v, context: context),
        ),
      if (preset.showsApiKey) ...[
        const SizedBox(height: 12),
        providerTextField(
          context,
          controller: form.apiKey,
          label: form.isEditing
              ? context.tr(
                  'Clé API (laisser vide pour conserver)',
                  'API key (leave blank to keep)',
                )
              : context.tr(
                  'Clé API / jeton Bearer (chiffré)',
                  'API key / Bearer token (encrypted)',
                ),
          hint: form.isEditing && form.initialEndpoint?.apiKey != null
              ? context.tr(
                  'Une clé est déjà enregistrée',
                  'A key is already saved',
                )
              : null,
          obscure: true,
        ),
      ],
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: providerTextField(
              context,
              controller: form.model,
              label: preset.usesCloudflare
                  ? (form.route == CloudflareRoute.compat
                        ? context.tr(
                            'Modèle (provider/modèle)',
                            'Model (provider/model)',
                          )
                        : context.tr('Modèle', 'Model'))
                  : context.tr('Modèle', 'Model'),
              hint: preset.usesCloudflare
                  ? cloudflareModelHint(form.route)
                  : preset.localizedModelHint(context),
              validator: (v) => requiredModel(v, context: context),
            ),
          ),
          if (preset.supportsModelFetch) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: fetching ? null : onFetch,
              child: Text(fetching ? '…' : context.tr('Lister', 'List')),
            ),
          ],
        ],
      ),
      if (preset.usesOpenRouter)
        openRouterFields(
          context,
          appNameCtrl: form.appName,
          siteUrlCtrl: form.siteUrl,
          providerOrderCtrl: form.providerOrder,
        ),
      extraHeadersField(context, controller: form.headers),
    ];
  }
}
