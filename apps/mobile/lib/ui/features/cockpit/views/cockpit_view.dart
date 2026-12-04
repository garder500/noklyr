import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/cockpit/views/panel_widgets.dart';
import 'package:noklyr/ui/features/cockpit/views/translate_view.dart';

/// Business & Ops Cockpit tab:
/// - Project workspace switcher (All / custom business projects)
/// - Built-in daily tools (Quick Translate via AICore / LLM)
/// - AI-generated declarative Panels & native Charts (KPI, Line, Bar, Table)
class CockpitView extends StatelessWidget {
  const CockpitView({
    super.key,
    required this.viewModel,
  });

  final CockpitViewModel viewModel;

  Future<void> _showCreateProjectDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Project'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Project name',
                hintText: 'Noklyr SaaS',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
                hintText: 'Prod infra, Stripe MRR, GitHub CI',
              ),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              await viewModel.createProject(
                name: nameCtrl.text.trim(),
                description: descCtrl.text.trim(),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Future<void> _addStarterChartPanel() async {
    await viewModel.createPanel(
      title: 'Weekly Revenue',
      subtitle: 'Sample · Ask Agent to bind live Stripe/API data',
      kind: DashboardPanelKind.lineChart,
      payloadJson: jsonEncode({
        'unit': '€',
        'points': [
          {'label': 'Mon', 'value': 420},
          {'label': 'Tue', 'value': 590},
          {'label': 'Wed', 'value': 510},
          {'label': 'Thu', 'value': 740},
          {'label': 'Fri', 'value': 890},
          {'label': 'Sat', 'value': 960},
        ],
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final projects = viewModel.projects;
        final panels = viewModel.panels;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Cockpit'),
            actions: [
              IconButton(
                tooltip: 'Quick Translate (AICore / LLM)',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          TranslateView(onDeviceAi: viewModel.onDeviceAi),
                    ),
                  );
                },
                icon: const Icon(Icons.translate_outlined, size: 20),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: () => _showCreateProjectDialog(context),
                  style: FilledButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: Size.zero,
                  ),
                  child: const Text('+ Project'),
                ),
              ),
            ],
          ),
          body: viewModel.isLoading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    // Project filter pills
                    SizedBox(
                      height: 34,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          ChoiceChip(
                            label: Text(
                              'All',
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 11)
                                      .copyWith(
                                color: viewModel.selectedProjectId == null
                                    ? cs.onPrimary
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                            selected: viewModel.selectedProjectId == null,
                            selectedColor: cs.primary,
                            onSelected: (_) => viewModel.selectProject(null),
                          ),
                          for (final proj in projects) ...[
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: Text(
                                proj.name,
                                style:
                                    NoklyrTheme.monoStyle(context, fontSize: 11)
                                        .copyWith(
                                  color: viewModel.selectedProjectId == proj.id
                                      ? cs.onPrimary
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                              selected: viewModel.selectedProjectId == proj.id,
                              selectedColor: cs.primary,
                              onSelected: (_) =>
                                  viewModel.selectProject(proj.id),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Built-in Quick Tools bar (Translate + AICore status)
                    Card(
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.translate_outlined, size: 20),
                        title: const Text('Quick Translate'),
                        subtitle: Text(
                          viewModel.aiCoreAvailable
                              ? 'Samsung/Android AICore ready (on-device)'
                              : 'Hybrid AICore → Assistant LLM fallback',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        trailing: const Icon(Icons.chevron_right, size: 18),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => TranslateView(
                                onDeviceAi: viewModel.onDeviceAi,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Panels header
                    Row(
                      children: [
                        Text(
                          'AI PANELS & CHARTS (${panels.length})',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        const Spacer(),
                        OutlinedButton(
                          onPressed: _addStarterChartPanel,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: Text(
                            '+ Sample Chart',
                            style: NoklyrTheme.monoStyle(context, fontSize: 10)
                                .copyWith(color: cs.onSurface),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    if (panels.isEmpty)
                      NoklyrEmptyState(
                        icon: Icons.insights_outlined,
                        badge: 'GENERATIVE UI',
                        title: 'No Cockpit panels yet',
                        subtitle:
                            'Ask your AI Assistant in the Agent tab to build KPI cards, line/bar charts, or status tables for your projects, or tap + Sample Chart.',
                        actionLabel: '+ Sample Chart',
                        onAction: _addStarterChartPanel,
                      )
                    else
                      for (final panel in panels) ...[
                        DashboardPanelCard(
                          panel: panel,
                          onDelete: () => viewModel.deletePanel(panel.id),
                        ),
                        const SizedBox(height: 10),
                      ],
                  ],
                ),
        );
      },
    );
  }
}
