import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/l10n_labels.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_fields.dart';

/// Execution mode, tool architecture, local harness tools and the MCP
/// servers this assistant may call.
Widget harnessToolsSection(
  BuildContext context, {
  required bool enableTools,
  required bool isLocal,
  required ValueChanged<bool> onEnableToolsChanged,
  required AgentExecutionMode executionMode,
  required ToolCallingMode toolCallingMode,
  required ValueChanged<AgentExecutionMode> onExecutionModeChanged,
  required ValueChanged<ToolCallingMode> onToolCallingChanged,
  required bool enableSsh,
  required bool enableS3,
  required bool enableMemory,
  required ValueChanged<bool> onSshChanged,
  required ValueChanged<bool> onS3Changed,
  required ValueChanged<bool> onMemoryChanged,
  required List<ExternalMcpServer> mcpServers,
  required Set<String> selectedMcpIds,
  required ValueChanged<String> onToggleMcp,
}) {
  final l10n = context.l10n;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 16),
      Text(
        context.tr(
          'OUTILS LOCAUX ET MODE D’EXÉCUTION',
          'LOCAL TOOLS & EXECUTION MODE',
        ),
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                key: const Key('endpoint-enable-tools'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.endpointEnableToolsTitle),
                subtitle: Text(
                  isLocal
                      ? l10n.endpointEnableToolsLocalSub
                      : l10n.endpointEnableToolsRemoteSub,
                  style: NoklyrTheme.monoStyle(context, fontSize: 10),
                ),
                value: enableTools,
                onChanged: onEnableToolsChanged,
              ),
              if (enableTools) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<AgentExecutionMode>(
                    showSelectedIcon: false,
                    segments: [
                      for (final mode in AgentExecutionMode.values)
                        ButtonSegment(
                          value: mode,
                          label: Text(mode.localizedLabel(context)),
                        ),
                    ],
                    selected: {executionMode},
                    onSelectionChanged: (set) =>
                        onExecutionModeChanged(set.first),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr('ARCHITECTURE DES OUTILS', 'TOOL ARCHITECTURE'),
                  style: NoklyrTheme.monoStyle(context, fontSize: 10),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ToolCallingMode>(
                    showSelectedIcon: false,
                    segments: [
                      for (final mode in ToolCallingMode.values)
                        ButtonSegment(
                          value: mode,
                          label: Text(mode.localizedLabel(context)),
                        ),
                    ],
                    selected: {toolCallingMode},
                    onSelectionChanged: (set) =>
                        onToolCallingChanged(set.first),
                  ),
                ),
                const SizedBox(height: 8),
                _toolSwitch(
                  context,
                  title: context.tr('Outils SSH locaux', 'Local SSH tools'),
                  subtitle: context.tr(
                    'Nœuds, sonde de métriques, exec, extraits',
                    'Nodes, metrics probe, exec, snippets',
                  ),
                  value: enableSsh,
                  onChanged: onSshChanged,
                ),
                _toolSwitch(
                  context,
                  title: context.tr('Outils S3 locaux', 'Local S3 tools'),
                  subtitle: context.tr(
                    'Buckets, listage, lecture/écriture, presign',
                    'Buckets, listing, read/write, presign',
                  ),
                  value: enableS3,
                  onChanged: onS3Changed,
                ),
                _toolSwitch(
                  context,
                  title: context.tr(
                    'Mémoire locale chiffrée',
                    'Encrypted local memory',
                  ),
                  subtitle: context.tr(
                    'Notes persistantes entre les conversations',
                    'Persistent notes across conversations',
                  ),
                  value: enableMemory,
                  onChanged: onMemoryChanged,
                ),
                if (mcpServers.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    context.tr(
                      'SERVEURS MCP DE CET ASSISTANT',
                      'MCP SERVERS FOR THIS ASSISTANT',
                    ),
                    style: NoklyrTheme.monoStyle(context, fontSize: 10),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final server in mcpServers)
                        FilterChip(
                          label: Text(
                            server.label,
                            style: NoklyrTheme.monoStyle(
                              context,
                              fontSize: 11,
                            ),
                          ),
                          selected: selectedMcpIds.contains(server.id),
                          onSelected: (_) => onToggleMcp(server.id),
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

Widget _toolSwitch(
  BuildContext context, {
  required String title,
  required String subtitle,
  required bool value,
  required ValueChanged<bool> onChanged,
}) {
  return SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: Text(
      subtitle,
      style: NoklyrTheme.monoStyle(context, fontSize: 10),
    ),
    value: value,
    onChanged: onChanged,
  );
}

/// Visual preview (headless WebView screenshot) + dedicated Vision sub-agent
/// reviewer settings for any assistant (including text-only models).
Widget visualPreviewSection(
  BuildContext context, {
  required bool enableVisualPreview,
  required ValueChanged<bool> onVisualPreviewChanged,
  required String? visionEndpointId,
  required ValueChanged<String?> onVisionEndpointChanged,
  required List<AgentEndpoint> availableVisionEndpoints,
  required TextEditingController visionModelCtrl,
  List<RemoteModelInfo> fetchedVisionModels = const [],
  bool fetchingVisionModels = false,
  String? visionFetchError,
  VoidCallback? onFetchVisionModels,
  VoidCallback? onDismissVisionFetchError,
  required ValueChanged<String> onSelectVisionModel,
}) {
  final validSelectedId = availableVisionEndpoints.any((e) => e.id == visionEndpointId)
      ? visionEndpointId
      : null;

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 16),
      Text(
        context.tr(
          'RENDU VISUEL & VISION (SUB-AGENT)',
          'VISUAL PREVIEW & VISION (SUB-AGENT)',
        ),
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _toolSwitch(
                context,
                title: context.tr(
                  'Aperçu visuel WebView (noklyr_preview_render)',
                  'WebView Visual Preview (noklyr_preview_render)',
                ),
                subtitle: context.tr(
                  'Capture l’écran rendu + erreurs console/DOM et résume via un modèle Vision isolé',
                  'Captures rendered screen + console/DOM logs and summarizes via an isolated Vision model',
                ),
                value: enableVisualPreview,
                onChanged: onVisualPreviewChanged,
              ),
              if (enableVisualPreview) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  key: const Key('vision-endpoint-dropdown'),
                  initialValue: validSelectedId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'Assistant Vision',
                      'Vision Assistant',
                    ),
                    helperText: context.tr(
                      'Sub-conversation éphémère : n’encombre pas le contexte principal',
                      'Ephemeral sub-conversation: keeps main context clean',
                    ),
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        context.tr(
                          'Même assistant (par défaut)',
                          'Same assistant (default)',
                        ),
                      ),
                    ),
                    for (final ep in availableVisionEndpoints)
                      DropdownMenuItem<String?>(
                        value: ep.id,
                        child: Text(
                          '${ep.label} (${ep.model ?? ep.kind.shortTag})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: onVisionEndpointChanged,
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: providerTextField(
                        context,
                        controller: visionModelCtrl,
                        label: context.tr(
                          'Modèle Vision (optionnel)',
                          'Vision model (optional)',
                        ),
                        hint: context.tr(
                          'ex. gpt-4o, claude-sonnet-4-5, qwen2.5-vl',
                          'e.g. gpt-4o, claude-sonnet-4-5, qwen2.5-vl',
                        ),
                        helper: context.tr(
                          'Laisser vide pour utiliser le modèle par défaut de l’assistant Vision',
                          'Leave blank to use the Vision assistant’s default model',
                        ),
                      ),
                    ),
                    if (onFetchVisionModels != null) ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: fetchingVisionModels
                            ? null
                            : onFetchVisionModels,
                        child: Text(
                          fetchingVisionModels
                              ? '…'
                              : context.tr('Lister', 'List'),
                        ),
                      ),
                    ],
                  ],
                ),
                if (visionFetchError != null) ...[
                  const SizedBox(height: 10),
                  NoklyrErrorBanner(
                    message: visionFetchError,
                    onDismiss: onDismissVisionFetchError,
                  ),
                ],
                if (fetchedVisionModels.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  fetchedModelsChips(
                    context,
                    models: fetchedVisionModels,
                    selected: visionModelCtrl.text.trim(),
                    onSelected: onSelectVisionModel,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

/// Advanced context window, auto-compaction & response style controls inside
/// assistant settings.
Widget contextAndStyleSection(
  BuildContext context, {
  required bool isLocal,
  required ResponseStyle responseStyle,
  required ValueChanged<ResponseStyle> onResponseStyleChanged,
  required TextEditingController contextWindowCtrl,
  required bool autoCompactEnabled,
  required ValueChanged<bool> onAutoCompactChanged,
  required int autoCompactThresholdPercent,
  required ValueChanged<int> onThresholdChanged,
  required TextEditingController compactionModelCtrl,
}) {
  final cs = Theme.of(context).colorScheme;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 16),
      Text(
        context.tr(
          'CONTEXTE, COMPACTION & STYLE',
          'CONTEXT, COMPACTION & STYLE',
        ),
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      const SizedBox(height: 8),
      Card(
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          title: Text(context.tr('Réglages avancés', 'Advanced settings')),
          subtitle: Text(
            '${responseStyle.localizedLabel(context)} · compaction ${autoCompactEnabled ? '$autoCompactThresholdPercent%' : 'off'}',
            style: NoklyrTheme.monoStyle(context, fontSize: 10),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          children: [
            if (!isLocal) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  context.tr('STYLE DE RÉPONSE', 'RESPONSE STYLE'),
                  style: NoklyrTheme.monoStyle(context, fontSize: 10),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ResponseStyle>(
                  showSelectedIcon: false,
                  segments: [
                    for (final style in ResponseStyle.values)
                      ButtonSegment(
                        value: style,
                        label: Text(style.localizedLabel(context)),
                      ),
                  ],
                  selected: {responseStyle},
                  onSelectionChanged: (set) =>
                      onResponseStyleChanged(set.first),
                ),
              ),
              const SizedBox(height: 12),
            ],
            providerTextField(
              context,
              controller: contextWindowCtrl,
              label: context.tr(
                'Fenêtre de contexte (tokens)',
                'Context window (tokens)',
              ),
              hint: 'Auto',
              keyboardType: TextInputType.number,
            ),
            if (!isLocal) ...[
              const SizedBox(height: 8),
              _toolSwitch(
                context,
                title: context.tr('Compaction automatique', 'Auto compaction'),
                subtitle: context.tr(
                  'Résume les anciens échanges au seuil choisi ou sur dépassement',
                  'Summarizes older turns at the selected threshold or on overflow',
                ),
                value: autoCompactEnabled,
                onChanged: onAutoCompactChanged,
              ),
              if (autoCompactEnabled) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final pct in const [20, 50, 75, 80, 90])
                      ChoiceChip(
                        label: Text(
                          '$pct%',
                          style: NoklyrTheme.monoStyle(context, fontSize: 11)
                              .copyWith(
                                color: autoCompactThresholdPercent == pct
                                    ? cs.onPrimary
                                    : cs.onSurfaceVariant,
                              ),
                        ),
                        selected: autoCompactThresholdPercent == pct,
                        selectedColor: cs.primary,
                        onSelected: (_) => onThresholdChanged(pct),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                providerTextField(
                  context,
                  controller: compactionModelCtrl,
                  label: context.tr(
                    'Modèle de compaction (optionnel)',
                    'Compaction model (optional)',
                  ),
                  hint: context.tr(
                    'même que l’assistant',
                    'same as assistant',
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    ],
  );
}
