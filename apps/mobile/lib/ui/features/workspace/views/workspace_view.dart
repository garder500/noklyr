import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/companion/companion_store.dart';
import 'package:noklyr/data/extensions/extension_models.dart';
import 'package:noklyr/data/extensions/extensions_service.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/sandbox/sandbox_service.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/cockpit/view_models/cockpit_view_model.dart';
import 'package:noklyr/ui/features/cockpit/views/cockpit_view.dart';
import 'package:noklyr/ui/features/extensions/views/extension_player_view.dart';
import 'package:noklyr/ui/features/extensions/views/extensions_view.dart';
import 'package:noklyr/ui/features/minitools/views/mini_tools_hub_view.dart';
import 'package:noklyr/ui/features/projects/views/projects_view.dart';
import 'package:noklyr/ui/features/skills/views/skills_view.dart';
import 'package:noklyr/ui/features/soul/views/soul_editor_view.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_files_view.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_plans_view.dart';

/// Onglet Workspace : Espace de travail, Identité & compétences, et tous les Mini-outils.
class WorkspaceView extends StatefulWidget {
  const WorkspaceView({
    super.key,
    required this.cockpitViewModel,
    this.vfs,
    this.soulService,
    this.skillsService,
    this.cockpitRepository,
    this.nodesRepository,
    this.storageRepository,
    this.companionStore,
    this.projectStore,
    this.dynamicToolsRepository,
    this.miniGamesRepository,
    this.artifactsRepository,
    this.agentViewModel,
    this.mlKitToolsService,
    this.scriptRunnerService,
    this.extensionsService,
    this.sandboxRuntimeManager,
    this.sandboxService,
  });

  final CockpitViewModel cockpitViewModel;
  final NoklyrVfs? vfs;
  final SoulService? soulService;
  final SkillsService? skillsService;
  final CockpitRepository? cockpitRepository;
  final NodesRepository? nodesRepository;
  final StorageRepository? storageRepository;
  final CompanionStore? companionStore;
  final ProjectStore? projectStore;
  final DynamicToolsRepository? dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final ArtifactsRepository? artifactsRepository;
  final AgentViewModel? agentViewModel;
  final MlKitToolsService? mlKitToolsService;
  final ScriptRunnerService? scriptRunnerService;
  final ExtensionsService? extensionsService;
  final SandboxRuntimeManager? sandboxRuntimeManager;
  final SandboxService? sandboxService;

  @override
  State<WorkspaceView> createState() => _WorkspaceViewState();
}

class _WorkspaceViewState extends State<WorkspaceView> {
  ProjectConfig? _activeProject;
  List<NoklyrExtension> _activeExtensions = const [];

  ExtensionsService? _resolveExtensionsService() =>
      widget.extensionsService ??
      widget.agentViewModel?.toolsRegistry.extensionsService;

  ProjectStore? _resolveProjectStore() {
    if (widget.projectStore != null) return widget.projectStore;
    final registry = widget.agentViewModel?.toolsRegistry;
    if (registry?.projectStore != null) return registry!.projectStore;
    final cockpit = widget.cockpitRepository;
    if (cockpit != null && registry != null) {
      return ProjectStore(
        agentRepository: registry.agentRepository,
        cockpitRepository: cockpit,
      );
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadActiveProject();
    _loadActiveExtensions();
  }

  @override
  void didUpdateWidget(covariant WorkspaceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectStore != widget.projectStore ||
        oldWidget.cockpitRepository != widget.cockpitRepository ||
        oldWidget.agentViewModel != widget.agentViewModel) {
      _loadActiveProject();
    }
    if (oldWidget.extensionsService != widget.extensionsService ||
        oldWidget.agentViewModel != widget.agentViewModel) {
      _loadActiveExtensions();
    }
  }

  Future<void> _loadActiveExtensions() async {
    final svc = _resolveExtensionsService();
    if (svc == null) {
      if (_activeExtensions.isNotEmpty && mounted) {
        setState(() => _activeExtensions = const []);
      }
      return;
    }
    try {
      final list = await svc.listActiveExtensions();
      if (!mounted) return;
      setState(() => _activeExtensions = list);
    } catch (_) {}
  }

  Future<void> _showExtensionCardActions(
    BuildContext context,
    NoklyrExtension ext,
    ExtensionsService extService,
  ) async {
    final mount = widget.vfs;
    final choice = await showNoklyrSheet<String>(
      context: context,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      builder: (ctx) {
        final l10n = ctx.l10n;
        final sem = NoklyrTheme.semantic(ctx);
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(iconDataForExtension(ext.manifest.icon)),
                title: Text(ext.name),
                subtitle: Text(ext.rootVfsPath),
              ),
              const Divider(height: 1),
              if (mount != null)
                ListTile(
                  leading: const Icon(Icons.code_rounded),
                  title: Text(l10n.extensionsOpenCode),
                  onTap: () => Navigator.of(ctx).pop('code'),
                ),
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: Text(l10n.actionDisable),
                onTap: () => Navigator.of(ctx).pop('disable'),
              ),
              ListTile(
                leading: Icon(Icons.delete_outline, color: sem.danger),
                title: Text(
                  l10n.actionDelete,
                  style: TextStyle(color: sem.danger),
                ),
                onTap: () => Navigator.of(ctx).pop('delete'),
              ),
            ],
          ),
        );
      },
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case 'code':
        if (mount != null) {
          await _push(
            context,
            WorkspaceFilesView(vfs: mount, initialPath: ext.rootVfsPath),
          );
          await _loadActiveExtensions();
        }
      case 'disable':
        await extService.setEnabled(ext.slug, false);
        await _loadActiveExtensions();
      case 'delete':
        final l10n = context.l10n;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.extensionsDeleteTitle),
            content: Text(l10n.extensionsDeleteConfirm(ext.slug)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(l10n.actionCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(l10n.actionDelete),
              ),
            ],
          ),
        );
        if (ok == true) {
          await extService.deleteExtension(ext.slug);
          await _loadActiveExtensions();
        }
    }
  }

  Future<void> _loadActiveProject() async {
    final store = _resolveProjectStore();
    if (store == null) {
      if (_activeProject != null && mounted) {
        setState(() => _activeProject = null);
      }
      return;
    }
    final active = await store.activeProject();
    if (!mounted) return;
    setState(() => _activeProject = active);
  }

  Future<void> _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mount = widget.vfs;
    final registry = widget.agentViewModel?.toolsRegistry;
    final projectStore = _resolveProjectStore();
    final nodesRepo = widget.nodesRepository ?? registry?.nodesRepository;
    final storageRepo =
        widget.storageRepository ?? registry?.storageRepository;
    final AgentRepository? agentRepo = registry?.agentRepository;
    final canOpenProjects =
        projectStore != null &&
        nodesRepo != null &&
        storageRepo != null &&
        agentRepo != null;

    final extService = _resolveExtensionsService();
    final runtimeManager =
        widget.sandboxRuntimeManager ??
        widget.agentViewModel?.sandboxRuntimeManager;
    final sandboxService =
        widget.sandboxService ?? widget.agentViewModel?.sandboxService;
    final scriptRunner =
        widget.scriptRunnerService ?? sandboxService?.scriptRunner;

    final miniTools = [
      ...buildBuiltinMiniTools(
        context,
        onDeviceAi: widget.cockpitViewModel.onDeviceAi,
        mlKit: widget.mlKitToolsService ?? MlKitToolsService(),
        dynamicToolsRepository: widget.dynamicToolsRepository,
        miniGamesRepository: widget.miniGamesRepository,
        artifactsRepository: widget.artifactsRepository,
        agentViewModel: widget.agentViewModel,
        nodesRepository: nodesRepo,
        scriptRunnerService: widget.scriptRunnerService,
      ),
      if (extService != null)
        for (final ext in _activeExtensions)
          if (ext.hasUi)
            MiniToolTileData(
              icon: iconDataForExtension(ext.manifest.icon),
              badge: (ext.manifest.badge ?? 'EXT').toUpperCase(),
              trailingBadge: 'EXT',
              title: ext.manifest.ui?.title ?? ext.name,
              subtitle: ext.manifest.description.isNotEmpty
                  ? ext.manifest.description
                  : ext.rootVfsPath,
              onTap: () async {
                await _push(
                  context,
                  ExtensionPlayerView(
                    extension: ext,
                    extensionsService: extService,
                    vfs: mount,
                    scriptRunner: scriptRunner,
                    agentViewModel: widget.agentViewModel,
                    toolsRegistry: registry,
                    sandboxService: sandboxService,
                    runtimeManager: runtimeManager,
                  ),
                );
                await _loadActiveExtensions();
              },
              onLongPress: () => _showExtensionCardActions(
                context,
                ext,
                extService,
              ),
            ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.workspaceTitle)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            NoklyrSectionHeader(title: context.l10n.workspaceSectionWork),
            _WorkspaceTile(
              icon: Icons.folder_open_outlined,
              title: context.l10n.workspaceFilesTitle,
              subtitle: mount == null
                  ? context.l10n.workspaceVfsUnavailable
                  : context.l10n.workspaceFilesSubtitle,
              badge: mount == null ? context.l10n.statusOffline : null,
              onTap: mount == null
                  ? null
                  : () => _push(context, WorkspaceFilesView(vfs: mount)),
            ),
            const SizedBox(height: 8),
            _WorkspaceTile(
              icon: Icons.workspaces_outlined,
              title: context.l10n.workspaceProjectsTitle,
              subtitle: context.l10n.workspaceProjectsSubtitle,
              badge: _activeProject?.name ??
                  (!canOpenProjects ? context.l10n.statusOffline : null),
              badgeTone: _activeProject != null
                  ? NoklyrTone.accent
                  : NoklyrTone.warning,
              onTap: !canOpenProjects
                  ? null
                  : () async {
                      await _push(
                        context,
                        ProjectsView(
                          store: projectStore,
                          nodesRepository: nodesRepo,
                          storageRepository: storageRepo,
                          agentRepository: agentRepo,
                          companionStore: widget.companionStore,
                        ),
                      );
                      await _loadActiveProject();
                      await widget.agentViewModel?.refreshActiveProjectScope();
                    },
            ),
            const SizedBox(height: 8),
            _WorkspaceTile(
              icon: Icons.insights_outlined,
              title: context.l10n.workspaceCockpitTitle,
              subtitle: context.l10n.workspaceCockpitSubtitle,
              onTap: () => _push(
                context,
                CockpitView(
                  viewModel: widget.cockpitViewModel,
                  nodesRepository: nodesRepo,
                  dynamicToolsRepository: widget.dynamicToolsRepository,
                  miniGamesRepository: widget.miniGamesRepository,
                  artifactsRepository: widget.artifactsRepository,
                  agentViewModel: widget.agentViewModel,
                  mlKitToolsService: widget.mlKitToolsService,
                ),
              ),
            ),
            const SizedBox(height: 8),
            _WorkspaceTile(
              icon: Icons.article_outlined,
              title: context.l10n.workspacePlansTitle,
              subtitle: context.l10n.workspacePlansSubtitle,
              badge: mount == null ? context.l10n.statusOffline : null,
              onTap: mount == null
                  ? null
                  : () => _push(context, WorkspacePlansView(vfs: mount)),
            ),
            const SizedBox(height: 18),
            NoklyrSectionHeader(title: context.l10n.workspaceSectionIdentity),
            _WorkspaceTile(
              icon: Icons.psychology_outlined,
              title: context.l10n.workspaceSoulTitle,
              subtitle: context.l10n.workspaceSoulSubtitle,
              onTap: widget.soulService == null
                  ? null
                  : () => _push(
                      context,
                      SoulEditorView(
                        soulService: widget.soulService!,
                        skillsService: widget.skillsService,
                        cockpitRepository: widget.cockpitRepository,
                        agentViewModel: widget.agentViewModel,
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            _WorkspaceTile(
              icon: Icons.extension_outlined,
              title: context.l10n.workspaceSkillsTitle,
              subtitle: context.l10n.workspaceSkillsSubtitle,
              onTap: widget.skillsService == null
                  ? null
                  : () => _push(
                      context,
                      SkillsView(skillsService: widget.skillsService!),
                    ),
            ),
            const SizedBox(height: 8),
            _WorkspaceTile(
              icon: Icons.widgets_outlined,
              title: context.l10n.workspaceExtensionsTitle,
              subtitle: context.l10n.workspaceExtensionsSubtitle,
              badge: _activeExtensions.isNotEmpty
                  ? '${_activeExtensions.length}'
                  : null,
              onTap: extService == null
                  ? null
                  : () async {
                      await _push(
                        context,
                        ExtensionsView(
                          extensionsService: extService,
                          vfs: mount,
                          scriptRunner: scriptRunner,
                          agentViewModel: widget.agentViewModel,
                          toolsRegistry: registry,
                          sandboxService: sandboxService,
                          runtimeManager: runtimeManager,
                        ),
                      );
                      await _loadActiveExtensions();
                    },
            ),
            const SizedBox(height: 18),
            NoklyrSectionHeader(title: context.l10n.workspaceSectionMiniTools),
            MiniToolsGrid(items: miniTools),
            const SizedBox(height: 18),
            Text(
              context.l10n.workspaceFooterNote,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceTile extends StatelessWidget {
  const _WorkspaceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badge,
    this.badgeTone = NoklyrTone.warning,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final NoklyrTone badgeTone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final enabled = onTap != null;

    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: NoklyrSurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: onTap,
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: enabled ? sem.accent : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              NoklyrStatusPill(label: badge!, tone: badgeTone),
            ],
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
