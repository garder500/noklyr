import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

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
                      value: ToolCallingMode.code,
                      label: Text('Mode code (JS)'),
                    ),
                    ButtonSegment(
                      value: ToolCallingMode.classic,
                      label: Text('Classique'),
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
