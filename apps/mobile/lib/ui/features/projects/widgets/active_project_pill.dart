import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Pastille compacte du projet actif, posée dans l'en-tête de l'Agent.
///
/// Tap ⇒ feuille listant les projets (recherche au-delà de 8), l'option
/// « Aucun projet » et l'accès à l'écran de gestion.
class ActiveProjectPill extends StatefulWidget {
  const ActiveProjectPill({
    super.key,
    required this.store,
    required this.onManage,
    this.onChanged,
    this.maxWidth,
  });

  final ProjectStore store;
  final VoidCallback onManage;
  final VoidCallback? onChanged;
  final double? maxWidth;

  @override
  ActiveProjectPillState createState() => ActiveProjectPillState();
}

class ActiveProjectPillState extends State<ActiveProjectPill> {
  ProjectConfig? _active;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void didUpdateWidget(covariant ActiveProjectPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) refresh();
  }

  /// Recharge le projet actif depuis le store.
  Future<void> refresh() async {
    ProjectConfig? active;
    try {
      active = await widget.store.activeProject();
    } catch (_) {
      active = null;
    }
    if (!mounted) return;
    setState(() {
      _active = active;
      _loaded = true;
    });
  }

  Future<void> _openPicker() async {
    List<ProjectConfig> projects;
    try {
      projects = await widget.store.listProjects();
    } catch (_) {
      projects = const [];
    }
    if (!mounted) return;
    final choice = await showNoklyrSheet<String>(
      context: context,
      builder: (ctx) => _ProjectPickerSheet(
        projects: projects,
        activeId: _active?.projectId,
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'manage') {
      widget.onManage();
      return;
    }
    await widget.store.setActiveProject(choice == 'none' ? null : choice);
    await refresh();
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final name = _active?.name ?? context.l10n.projectsEmptyTitle;
    final hasProject = _active != null;
    final effectiveMaxWidth = widget.maxWidth ?? (hasProject ? 92.0 : 44.0);
    return ConstrainedBox(
      // Compacte : l'en-tête doit garder le nom de l'assistant et la jauge.
      constraints: BoxConstraints(
        maxWidth: hasProject ? effectiveMaxWidth : 44.0,
      ),
      child: Tooltip(
        message: context.tr(
          'Projet actif : borner les accès et les outils',
          'Active project: scope access and tools',
        ),
        child: InkWell(
          key: const Key('project-pill'),
          borderRadius: BorderRadius.circular(7),
          onTap: _loaded ? _openPicker : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: hasProject ? sem.accent.withValues(alpha: 0.5) : cs.outline,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.folder_outlined,
                  size: 13,
                  color: hasProject ? sem.accent : cs.onSurfaceVariant,
                ),
                if (hasProject) ...<Widget>[
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                          .copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                  ),
                ],
                const SizedBox(width: 2),
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 13,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProjectPickerSheet extends StatefulWidget {
  const _ProjectPickerSheet({required this.projects, required this.activeId});

  final List<ProjectConfig> projects;
  final String? activeId;

  @override
  State<_ProjectPickerSheet> createState() => _ProjectPickerSheetState();
}

class _ProjectPickerSheetState extends State<_ProjectPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final visible = _query.trim().isEmpty
        ? widget.projects
        : widget.projects.where((p) {
            final needle = _query.trim().toLowerCase();
            return p.name.toLowerCase().contains(needle) ||
                p.slug.toLowerCase().contains(needle);
          }).toList(growable: false);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('Projet actif', 'Active project'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          if (widget.projects.length > 8) ...[
            TextField(
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: context.tr(
                  'Rechercher un projet',
                  'Search project',
                ),
                prefixIcon: const Icon(Icons.search, size: 18),
              ),
            ),
            const SizedBox(height: 6),
          ],
          if (widget.projects.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                context.tr(
                  'Aucun projet. Crée-en un depuis « Gérer les projets… ».',
                  'No projects. Create one from "Manage projects…".',
                ),
                style: NoklyrTheme.monoStyle(context, fontSize: 11),
              ),
            ),
          for (final project in visible)
            ListTile(
              key: Key('project-option-${project.projectId}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              selected: project.projectId == widget.activeId,
              leading: Icon(
                project.projectId == widget.activeId
                    ? Icons.folder
                    : Icons.folder_outlined,
                size: 19,
                color: project.projectId == widget.activeId
                    ? cs.primary
                    : cs.onSurfaceVariant,
              ),
              title: Text(
                project.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                project.slug,
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              onTap: () => Navigator.of(context).pop(project.projectId),
            ),
          const Divider(),
          ListTile(
            key: const Key('project-none'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.block, size: 19),
            title: Text(context.l10n.projectsEmptyTitle),
            onTap: () => Navigator.of(context).pop('none'),
          ),
          ListTile(
            key: const Key('project-manage'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.settings_outlined, size: 19),
            title: Text(
              context.tr('Gérer les projets…', 'Manage projects…'),
            ),
            onTap: () => Navigator.of(context).pop('manage'),
          ),
        ],
      ),
    );
  }
}
