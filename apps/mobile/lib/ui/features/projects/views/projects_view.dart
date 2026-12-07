import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/companion/companion_store.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/projects/views/project_editor_view.dart';

/// Écran de gestion des projets : identité, accès et politiques d'outils.
class ProjectsView extends StatefulWidget {
  const ProjectsView({
    super.key,
    required this.store,
    required this.nodesRepository,
    required this.storageRepository,
    required this.agentRepository,
    this.companionStore,
    this.onDiscoverMcpTools,
  });

  final ProjectStore store;
  final NodesRepository nodesRepository;
  final StorageRepository storageRepository;
  final AgentRepository agentRepository;
  final CompanionStore? companionStore;
  final Future<List<Map<String, dynamic>>> Function(ExternalMcpServer server)?
  onDiscoverMcpTools;

  @override
  State<ProjectsView> createState() => _ProjectsViewState();
}

class _ProjectsViewState extends State<ProjectsView> {
  List<ProjectConfig> _projects = const [];
  String? _activeId;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final projects = await widget.store.listProjects();
      final activeId = await widget.store.activeProjectId();
      if (!mounted) return;
      setState(() {
        _projects = projects;
        _activeId = activeId;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = context.tr(
          'Projets illisibles : $e',
          'Unable to load projects: $e',
        );
        _loading = false;
      });
    }
  }

  Future<void> _createProject() async {
    final defaultName = context.tr('Nouveau projet', 'New project');
    final draft = ProjectConfig(
      projectId: '',
      slug: ProjectConfig.slugify(defaultName),
      name: defaultName,
    );
    await _openEditor(draft, isNew: true);
  }

  Future<void> _openEditor(ProjectConfig config, {bool isNew = false}) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProjectEditorView(
          store: widget.store,
          config: config,
          nodesRepository: widget.nodesRepository,
          storageRepository: widget.storageRepository,
          agentRepository: widget.agentRepository,
          isNew: isNew,
          companionStore: widget.companionStore,
          onDiscoverMcpTools: widget.onDiscoverMcpTools,
        ),
      ),
    );
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    if (changed == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Projet « ${config.name} » enregistré',
              'Project "${config.name}" saved',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _toggleActive(ProjectConfig config) async {
    final nextId = config.projectId == _activeId ? null : config.projectId;
    await widget.store.setActiveProject(nextId);
    if (!mounted) return;
    await _load();
  }

  Future<void> _confirmDelete(ProjectConfig config) async {
    final confirmed = await showNoklyrDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.projectsDeleteTitle),
        content: Text(
          ctx.tr(
            '« ${config.name} » sera supprimé avec sa configuration. '
            'Cette action est irréversible.',
            '"${config.name}" and its configuration will be deleted. '
            'This cannot be undone.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            key: const Key('project-delete-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.actionDelete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.store.deleteProject(config.projectId);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Suppression impossible : $e',
              'Delete failed: $e',
            ),
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.projectsTitle),
        actions: [
          IconButton(
            key: const Key('project-new'),
            tooltip: context.tr('Nouveau projet', 'New project'),
            onPressed: _createProject,
            icon: const Icon(Icons.add, size: 22),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center),
                ),
              )
            : _projects.isEmpty
            ? NoklyrEmptyState(
                icon: Icons.folder_outlined,
                badge: context.l10n.projectsEmptyBadge,
                title: context.l10n.projectsEmptyTitle,
                subtitle: context.l10n.projectsEmptySubtitle,
                actionLabel: context.l10n.projectsNewButton,
                onAction: _createProject,
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                children: [
                  NoklyrSectionHeader(
                    title: context.tr(
                      '${_projects.length} projet'
                      '${_projects.length > 1 ? 's' : ''}',
                      '${_projects.length} project'
                      '${_projects.length > 1 ? 's' : ''}',
                    ),
                    trailing: TextButton.icon(
                      onPressed: _createProject,
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(context.l10n.projectsNewButton),
                    ),
                  ),
                  for (final project in _projects) ...[
                    _ProjectTile(
                      config: project,
                      active: project.projectId == _activeId,
                      onTap: () => _openEditor(project),
                      onToggleActive: () => _toggleActive(project),
                      onDelete: () => _confirmDelete(project),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
      ),
    );
  }
}

class _ProjectTile extends StatelessWidget {
  const _ProjectTile({
    required this.config,
    required this.active,
    required this.onTap,
    required this.onToggleActive,
    required this.onDelete,
  });

  final ProjectConfig config;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onToggleActive;
  final VoidCallback onDelete;

  String _policy(ToolAccessCategory category) {
    return switch (config.policyForCategory(category)) {
      ToolPolicy.auto => 'auto',
      ToolPolicy.confirm => 'confirm',
      ToolPolicy.deny => 'deny',
    };
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final badges = <String>[
      'SSH ${config.sshNodeIds.length}',
      'S3 ${config.s3ProfileIds.length}',
      'Companion ${config.companionScopes.length}',
      'MCP ${config.mcpServerIds.length}',
      'R ${_policy(ToolAccessCategory.read)}',
      'W ${_policy(ToolAccessCategory.write)}',
      'X ${_policy(ToolAccessCategory.exec)}',
    ];
    return NoklyrSurfaceCard(
      key: Key('project-tile-${config.projectId}'),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.folder_outlined,
                size: 20,
                color: active ? sem.accent : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      config.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      config.slug,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              InkWell(
                key: Key('project-activate-${config.projectId}'),
                borderRadius: BorderRadius.circular(12),
                onTap: onToggleActive,
                child: NoklyrStatusPill(
                  label: active
                      ? context.l10n.statusActive
                      : context.l10n.statusActivate,
                  tone: active ? NoklyrTone.accent : NoklyrTone.neutral,
                ),
              ),
              IconButton(
                key: Key('project-delete-${config.projectId}'),
                tooltip: context.tr('Supprimer le projet', 'Delete project'),
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final badge in badges)
                NoklyrStatusPill(label: badge),
            ],
          ),
        ],
      ),
    );
  }
}
