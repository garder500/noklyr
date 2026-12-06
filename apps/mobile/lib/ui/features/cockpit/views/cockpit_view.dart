import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/cockpit/views/panel_editor_sheet.dart';
import 'package:noklyr/ui/features/cockpit/views/panel_widgets.dart';
import 'package:noklyr/ui/features/cockpit/views/translate_view.dart';
import 'package:noklyr/ui/features/minitools/views/mini_tools_hub_view.dart';

enum _CockpitSection { cockpit, miniTools }

/// Business & Ops Cockpit tab with top switcher (`Cockpit` | `Mini-Tools`):
/// - `Cockpit`: Project workspace switcher + AI-generated declarative Panels & Charts
/// - `Mini-Tools`: On-device ML Kit Hub (Translate Pro, Lens, QR, Mini-Map, Dev Utils, Mini-Games)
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
  _CockpitSection _section = _CockpitSection.cockpit;
  late final MlKitToolsService _mlKit;

  CockpitViewModel get viewModel => widget.viewModel;

  @override
  void initState() {
    super.initState();
    _mlKit = widget.mlKitToolsService ?? MlKitToolsService();
  }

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
            title: Text(isRename ? 'Renommer le projet' : 'Nouveau projet'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Nom du projet',
                    hintText: 'Noklyr SaaS',
                  ),
                ),
                // Le renommage ne touche que le nom : la description reste
                // celle saisie à la création.
                if (!isRename) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Description (facultatif)',
                      hintText: 'Infra prod, MRR Stripe, CI GitHub',
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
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
                child: Text(isRename ? 'Renommer' : 'Créer'),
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
            title: const Text('Renommer'),
            onTap: () => Navigator.of(ctx).pop('rename'),
          ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.delete_outline, size: 20),
            title: const Text('Supprimer'),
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
        title: const Text('Supprimer le projet ?'),
        content: Text(
          '« ${project.name} » et ses panneaux seront supprimés.\n\n'
          'Les assistants rattachés à ce projet ne sont pas supprimés : '
          'ils sont simplement détachés du projet.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Supprimer'),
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
            title: const Text('Cockpit'),
            actions: [
              IconButton(
                tooltip: 'Translate Pro (Text / Voice / OCR)',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TranslateView(
                        onDeviceAi: viewModel.onDeviceAi,
                        mlKit: _mlKit,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.translate_outlined, size: 20),
              ),
              if (_section == _CockpitSection.cockpit)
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
                    child: const Text('+ Projet'),
                  ),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                // Top Switcher: Cockpit | Mini-Tools
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<_CockpitSection>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: _CockpitSection.cockpit,
                          label: Text('Cockpit', maxLines: 1),
                        ),
                        ButtonSegment(
                          value: _CockpitSection.miniTools,
                          label: Text('Mini-outils', maxLines: 1),
                        ),
                      ],
                      selected: {_section},
                      onSelectionChanged: (v) =>
                          setState(() => _section = v.first),
                    ),
                  ),
                ),
                Expanded(
                  child:
                      _section == _CockpitSection.miniTools &&
                          widget.dynamicToolsRepository != null
                      ? MiniToolsHubView(
                          onDeviceAi: viewModel.onDeviceAi,
                          mlKit: _mlKit,
                          dynamicToolsRepository: widget.dynamicToolsRepository!,
                          miniGamesRepository: widget.miniGamesRepository,
                          artifactsRepository: widget.artifactsRepository,
                          agentViewModel: widget.agentViewModel,
                          nodesRepository: widget.nodesRepository,
                        )
                      : viewModel.isLoading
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
                                      'Tous',
                                      style:
                                          NoklyrTheme.monoStyle(
                                            context,
                                            fontSize: 11,
                                          ).copyWith(
                                            color:
                                                viewModel.selectedProjectId ==
                                                    null
                                                ? cs.onPrimary
                                                : cs.onSurfaceVariant,
                                          ),
                                    ),
                                    selected: viewModel.selectedProjectId == null,
                                    selectedColor: cs.primary,
                                    onSelected: (_) =>
                                        viewModel.selectProject(null),
                                  ),
                                  for (final proj in projects) ...[
                                    const SizedBox(width: 8),
                                    GestureDetector(
                                      onLongPress: () =>
                                          _showProjectActions(proj),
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
                                            viewModel.selectedProjectId ==
                                            proj.id,
                                        selectedColor: cs.primary,
                                        onSelected: (_) =>
                                            viewModel.selectProject(proj.id),
                                      ),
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
                                leading: const Icon(
                                  Icons.translate_outlined,
                                  size: 20,
                                ),
                                title: const Text('Quick Translate'),
                                subtitle: Text(
                                  viewModel.aiCoreAvailable
                                      ? 'Samsung/Android AICore ready (on-device)'
                                      : 'Hybrid AICore → Assistant LLM fallback',
                                  style: NoklyrTheme.monoStyle(
                                    context,
                                    fontSize: 10,
                                  ),
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right,
                                  size: 18,
                                ),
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
                                  'PANNEAUX & GRAPHIQUES (${panels.length})',
                                  style: NoklyrTheme.monoStyle(
                                    context,
                                    fontSize: 10,
                                  ),
                                ),
                                const Spacer(),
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
                                    '+ Nouveau',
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
                                badge: 'UI GÉNÉRATIVE',
                                title: 'Aucun panneau pour l\'instant',
                                subtitle:
                                    'Crée un panneau (KPI, courbe, états de '
                                    'services, champs, texte) et branche-le sur '
                                    'une URL JSON — ou demande-le à l\'assistant '
                                    'dans l\'onglet Agent.',
                                actionLabel: '+ Nouveau panneau',
                                onAction: () => _openPanelEditor(),
                              )
                            else
                              for (final panel in panels) ...[
                                DashboardPanelCard(
                                  panel: panel,
                                  artifactsRepository: widget.artifactsRepository,
                                  onDelete: () => viewModel.deletePanel(panel.id),
                                  isLive:
                                      CockpitViewModel.sourceOf(panel) != null,
                                  isRefreshing: viewModel.isPanelRefreshing(
                                    panel.id,
                                  ),
                                  lastRefreshed: viewModel.lastRefreshFor(
                                    panel.id,
                                  ),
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
              ],
            ),
          ),
        );
      },
    );
  }
}
