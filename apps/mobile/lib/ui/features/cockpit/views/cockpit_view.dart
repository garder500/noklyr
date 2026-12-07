import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/cockpit/views/panel_editor_sheet.dart';
import 'package:noklyr/ui/features/cockpit/views/panel_widgets.dart';

/// Business & Ops Cockpit view: Project boards + AI-generated declarative Panels & Charts.
class CockpitView extends StatefulWidget {
  const CockpitView({
    super.key,
    required this.viewModel,
    this.nodesRepository,
    this.dynamicToolsRepository,
    this.miniGamesRepository,
    this.artifactsRepository,
    this.agentViewModel,
    this.mlKitToolsService,
  });

  final CockpitViewModel viewModel;
  final NodesRepository? nodesRepository;
  final DynamicToolsRepository? dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final ArtifactsRepository? artifactsRepository;
  final AgentViewModel? agentViewModel;
  final MlKitToolsService? mlKitToolsService;

  @override
  State<CockpitView> createState() => _CockpitViewState();
}

class _CockpitViewState extends State<CockpitView> {
  CockpitViewModel get viewModel => widget.viewModel;

  Future<void> _showProjectDialog({NoklyrProject? project}) async {
    final isRename = project != null;
    final nameCtrl = TextEditingController(text: project?.name ?? '');
    final descCtrl = TextEditingController(text: project?.description ?? '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final canSubmit = nameCtrl.text.trim().isNotEmpty;
          return AlertDialog(
            title: Text(
              isRename
                  ? ctx.tr('Renommer le projet', 'Rename project')
                  : ctx.tr('Nouveau projet', 'New project'),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(
                    labelText: ctx.tr('Nom du projet', 'Project name'),
                    hintText: 'Noklyr SaaS',
                  ),
                ),
                // Le renommage ne touche que le nom : la description reste
                // celle saisie à la création.
                if (!isRename) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: InputDecoration(
                      labelText: ctx.tr(
                        'Description (facultatif)',
                        'Description (optional)',
                      ),
                      hintText: 'Infra prod, MRR Stripe, CI GitHub',
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(ctx.l10n.actionCancel),
              ),
              FilledButton(
                onPressed: !canSubmit
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) return;
                        if (isRename) {
                          await viewModel.renameProject(project.id, name);
                        } else {
                          await viewModel.createProject(
                            name: name,
                            description: descCtrl.text.trim(),
                          );
                        }
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                child: Text(
                  isRename ? ctx.l10n.actionRename : ctx.l10n.actionCreate,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Appui long sur une puce projet : renommer ou supprimer.
  Future<void> _showProjectActions(NoklyrProject project) async {
    final action = await showNoklyrSheet<String>(
      context: context,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Text(
              project.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NoklyrTheme.monoStyle(
                ctx,
                fontSize: 11,
              ).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.drive_file_rename_outline, size: 20),
            title: Text(ctx.l10n.actionRename),
            onTap: () => Navigator.of(ctx).pop('rename'),
          ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.delete_outline, size: 20),
            title: Text(ctx.l10n.actionDelete),
            onTap: () => Navigator.of(ctx).pop('delete'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (action == 'rename') {
      await _showProjectDialog(project: project);
    } else if (action == 'delete') {
      await _confirmDeleteProject(project);
    }
  }

  Future<void> _confirmDeleteProject(NoklyrProject project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.projectsDeleteTitle),
        content: Text(
          ctx.tr(
            '« ${project.name} » et ses panneaux seront supprimés.\n\n'
            'Les assistants rattachés à ce projet ne sont pas supprimés : '
            'ils sont simplement détachés du projet.',
            '"${project.name}" and its panels will be deleted.\n\n'
            'Assistants linked to this project are not deleted — they are '
            'simply detached.',
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.actionDelete),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await viewModel.deleteProject(project.id);
    }
  }

  /// Create a panel from scratch, or edit every field of an existing one
  /// (kind, payload, live source) through a single sheet.
  Future<void> _openPanelEditor({DashboardPanel? panel}) async {
    final draft = await showPanelEditorSheet(context, initial: panel);
    if (draft == null) return;
    await viewModel.savePanelDraft(
      id: panel?.id,
      title: draft.title,
      subtitle: draft.subtitle,
      kind: draft.kind,
      payloadJson: draft.payloadJson,
      dataSourceJson: draft.dataSourceJson,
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
            title: Text(context.l10n.workspaceCockpitTitle),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: () => _showProjectDialog(),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                  ),
                  child: Text(context.tr('+ Projet', '+ Project')),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: viewModel.isLoading
                ? const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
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
                                context.tr('Tous', 'All'),
                                style:
                                    NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 11,
                                    ).copyWith(
                                      color:
                                          viewModel.selectedProjectId == null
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
                              GestureDetector(
                                onLongPress: () => _showProjectActions(proj),
                                child: ChoiceChip(
                                  label: Text(
                                    proj.name,
                                    style:
                                        NoklyrTheme.monoStyle(
                                          context,
                                          fontSize: 11,
                                        ).copyWith(
                                          color:
                                              viewModel.selectedProjectId ==
                                                  proj.id
                                              ? cs.onPrimary
                                              : cs.onSurfaceVariant,
                                        ),
                                  ),
                                  selected:
                                      viewModel.selectedProjectId == proj.id,
                                  selectedColor: cs.primary,
                                  onSelected: (_) =>
                                      viewModel.selectProject(proj.id),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Panels header
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              context.tr(
                                'PANNEAUX & GRAPHIQUES (${panels.length})',
                                'PANELS & CHARTS (${panels.length})',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 10,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () => _openPanelEditor(),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                            ),
                            child: Text(
                              context.tr('+ Nouveau', '+ New'),
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 10,
                              ).copyWith(color: cs.onSurface),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      if (panels.isEmpty)
                        NoklyrEmptyState(
                          icon: Icons.insights_outlined,
                          badge: context.tr(
                            'UI GÉNÉRATIVE',
                            'GENERATIVE UI',
                          ),
                          title: context.tr(
                            'Aucun panneau pour l\'instant',
                            'No panels yet',
                          ),
                          subtitle: context.tr(
                            'Crée un panneau (KPI, courbe, états de '
                            'services, champs, texte) et branche-le sur '
                            'une URL JSON — ou demande-le à l\'assistant '
                            'dans l\'onglet Agent.',
                            'Create a panel (KPI, chart, service status, '
                            'fields, text) backed by a JSON URL — or ask '
                            'the assistant in the Agent tab.',
                          ),
                          actionLabel: context.tr(
                            '+ Nouveau panneau',
                            '+ New panel',
                          ),
                          onAction: () => _openPanelEditor(),
                        )
                      else
                        for (final panel in panels) ...[
                          DashboardPanelCard(
                            panel: panel,
                            artifactsRepository: widget.artifactsRepository,
                            onDelete: () => viewModel.deletePanel(panel.id),
                            isLive: CockpitViewModel.sourceOf(panel) != null,
                            isRefreshing: viewModel.isPanelRefreshing(panel.id),
                            lastRefreshed: viewModel.lastRefreshFor(panel.id),
                            error: viewModel.panelErrorFor(panel.id),
                            onRefresh:
                                CockpitViewModel.sourceOf(panel) == null
                                ? null
                                : () => viewModel.refreshPanel(panel.id),
                            onEdit: () => _openPanelEditor(panel: panel),
                          ),
                          const SizedBox(height: 10),
                        ],
                    ],
                  ),
          ),
        );
      },
    );
  }
}
