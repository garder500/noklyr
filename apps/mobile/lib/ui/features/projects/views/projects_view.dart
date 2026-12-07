import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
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
  });

  final ProjectStore store;
  final NodesRepository nodesRepository;
  final StorageRepository storageRepository;
  final AgentRepository agentRepository;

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
        _error = 'Projets illisibles : $e';
        _loading = false;
      });
    }
  }

  Future<void> _createProject() async {
    try {
      final project = await widget.store.cockpitRepository.createProject(
        name: 'Nouveau projet',
      );
      final config =
          await widget.store.getProject(project.id) ??
          ProjectConfig.forProject(project);
      if (!mounted) return;
      await _openEditor(config);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Création impossible : $e')),
      );
    }
  }

  Future<void> _openEditor(ProjectConfig config) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProjectEditorView(
          store: widget.store,
          config: config,
          nodesRepository: widget.nodesRepository,
          storageRepository: widget.storageRepository,
          agentRepository: widget.agentRepository,
        ),
      ),
    );
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    if (changed == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Projet « ${config.name} » enregistré')),
      );
    }
  }

  Future<void> _confirmDelete(ProjectConfig config) async {
    final confirmed = await showNoklyrDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer le projet ?'),
        content: Text(
          '« ${config.name} » sera supprimé avec sa configuration. '
          'Cette action est irréversible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            key: const Key('project-delete-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Supprimer'),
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
        SnackBar(content: Text('Suppression impossible : $e')),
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
        title: const Text('Projets'),
        actions: [
          IconButton(
            key: const Key('project-new'),
            tooltip: 'Nouveau projet',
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
                badge: 'Accès · MCP · Politiques',
                title: 'Aucun projet',
                subtitle:
                    'Crée un projet pour borner les nœuds SSH, les profils S3, '
                    'les serveurs MCP et les politiques Lecture / Écriture / '
                    'Exécution de l’assistant.',
                actionLabel: '+ Nouveau projet',
                onAction: _createProject,
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                children: [
                  NoklyrSectionHeader(
                    title: '${_projects.length} projet'
                        '${_projects.length > 1 ? 's' : ''}',
                    trailing: TextButton.icon(
                      onPressed: _createProject,
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('+ Nouveau projet'),
                    ),
                  ),
                  for (final project in _projects) ...[
                    _ProjectTile(
                      config: project,
                      active: project.projectId == _activeId,
                      onTap: () => _openEditor(project),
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
    required this.onDelete,
  });

  final ProjectConfig config;
  final bool active;
  final VoidCallback onTap;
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
              if (active)
                const NoklyrStatusPill(
                  label: 'Actif',
                  tone: NoklyrTone.accent,
                ),
              IconButton(
                key: Key('project-delete-${config.projectId}'),
                tooltip: 'Supprimer le projet',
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
