import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_fields.dart';

/// Execution mode, tool architecture, local harness tools and the MCP
/// servers this assistant may call.
Widget harnessToolsSection(
  BuildContext context, {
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
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 16),
      Text(
        'OUTILS LOCAUX ET MODE D’EXÉCUTION',
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<AgentExecutionMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: AgentExecutionMode.policy,
                      label: Text('Politique'),
                    ),
                    ButtonSegment(
                      value: AgentExecutionMode.ask,
                      label: Text('Demander'),
                    ),
                    ButtonSegment(
                      value: AgentExecutionMode.auto,
                      label: Text('Auto'),
                    ),
                  ],
                  selected: {executionMode},
                  onSelectionChanged: (set) =>
                      onExecutionModeChanged(set.first),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'ARCHITECTURE DES OUTILS',
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ToolCallingMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: ToolCallingMode.fileDriven,
                      label: Text('File'),
                    ),
                    ButtonSegment(
                      value: ToolCallingMode.code,
                      label: Text('Code'),
                    ),
                    ButtonSegment(
                      value: ToolCallingMode.classic,
                      label: Text('Classique'),
                    ),
                    ButtonSegment(
                      value: ToolCallingMode.plan,
                      label: Text('Plan'),
                    ),
                  ],
                  selected: {toolCallingMode},
                  onSelectionChanged: (set) => onToolCallingChanged(set.first),
                ),
              ),
              const SizedBox(height: 8),
              _toolSwitch(
                context,
                title: 'Outils SSH locaux',
                subtitle: 'Nœuds, sonde de métriques, exec, extraits',
                value: enableSsh,
                onChanged: onSshChanged,
              ),
              _toolSwitch(
                context,
                title: 'Outils S3 locaux',
                subtitle: 'Buckets, listage, lecture/écriture, presign',
                value: enableS3,
                onChanged: onS3Changed,
              ),
              _toolSwitch(
                context,
                title: 'Mémoire locale chiffrée',
                subtitle: 'Notes persistantes entre les conversations',
                value: enableMemory,
                onChanged: onMemoryChanged,
              ),
              if (mcpServers.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'SERVEURS MCP DE CET ASSISTANT',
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
        'RENDU VISUEL & VISION (SUB-AGENT)',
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
                title: 'Aperçu visuel WebView (noklyr_preview_render)',
                subtitle:
                    'Capture l’écran rendu + erreurs console/DOM et résume via un modèle Vision isolé',
                value: enableVisualPreview,
                onChanged: onVisualPreviewChanged,
              ),
              if (enableVisualPreview) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  key: const Key('vision-endpoint-dropdown'),
                  initialValue: validSelectedId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Assistant Vision',
                    helperText:
                        'Sub-conversation éphémère : n’encombre pas le contexte principal',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Même assistant (par défaut)'),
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
                        label: 'Modèle Vision (optionnel)',
                        hint: 'ex. gpt-4o, claude-sonnet-4-5, qwen2.5-vl',
                        helper:
                            'Laisser vide pour utiliser le modèle par défaut de l’assistant Vision',
                      ),
                    ),
                    if (onFetchVisionModels != null) ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: fetchingVisionModels
                            ? null
                            : onFetchVisionModels,
                        child: Text(fetchingVisionModels ? '…' : 'Lister'),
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
        'CONTEXTE, COMPACTION & STYLE',
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      const SizedBox(height: 8),
      Card(
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          title: const Text('Réglages avancés'),
          subtitle: Text(
            '${responseStyle.name} · compaction ${autoCompactEnabled ? '$autoCompactThresholdPercent%' : 'off'}',
            style: NoklyrTheme.monoStyle(context, fontSize: 10),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          children: [
            if (!isLocal) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'STYLE DE RÉPONSE',
                  style: NoklyrTheme.monoStyle(context, fontSize: 10),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ResponseStyle>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: ResponseStyle.concise,
                      label: Text('Concis'),
                    ),
                    ButtonSegment(
                      value: ResponseStyle.normal,
                      label: Text('Normal'),
                    ),
                    ButtonSegment(
                      value: ResponseStyle.detailed,
                      label: Text('Détaillé'),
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
              label: 'Fenêtre de contexte (tokens)',
              hint: 'Auto',
              keyboardType: TextInputType.number,
            ),
            if (!isLocal) ...[
              const SizedBox(height: 8),
              _toolSwitch(
                context,
                title: 'Compaction automatique',
                subtitle:
                    'Résume les anciens échanges au seuil choisi ou sur dépassement',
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
                  label: 'Modèle de compaction (optionnel)',
                  hint: 'même que l’assistant',
                ),
              ],
            ],
          ],
        ),
      ),
    ],
  );
}
