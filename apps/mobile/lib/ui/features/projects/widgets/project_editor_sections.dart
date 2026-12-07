import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/companion/companion_peer.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/l10n_labels.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Section repliable du formulaire projet (carte + en-tête monospace).
class ProjectEditorSection extends StatelessWidget {
  const ProjectEditorSection({
    super.key,
    required this.title,
    required this.children,
    this.initiallyExpanded = true,
    this.summary,
    this.trailing,
  });

  final String title;
  final List<Widget> children;
  final bool initiallyExpanded;
  final String? summary;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: initiallyExpanded,
            maintainState: true,
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            childrenPadding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
            title: Row(
              children: [
                Text(
                  title.toUpperCase(),
                  style: NoklyrTheme.monoStyle(
                    context,
                    fontSize: 10.5,
                  ).copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.7),
                ),
                if (summary != null && summary!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      summary!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 9.5,
                      ).copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ],
              ],
            ),
            trailing: trailing,
            children: children,
          ),
        ),
      ),
    );
  }
}

class ProjectIdentitySection extends StatelessWidget {
  const ProjectIdentitySection({
    super.key,
    required this.nameController,
    required this.descriptionController,
    required this.slugController,
    required this.soulController,
    required this.nameError,
    required this.slugError,
    required this.onNameChanged,
    required this.onSlugChanged,
    required this.onChanged,
  });

  final TextEditingController nameController;
  final TextEditingController descriptionController;
  final TextEditingController slugController;
  final TextEditingController soulController;
  final String? nameError;
  final String? slugError;
  final ValueChanged<String> onNameChanged;
  final ValueChanged<String> onSlugChanged;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return ProjectEditorSection(
      title: context.l10n.projectsIdentity,
      children: [
        TextField(
          key: const Key('project-name-field'),
          controller: nameController,
          onChanged: onNameChanged,
          decoration: InputDecoration(
            labelText: context.tr('Nom du projet', 'Project name'),
            errorText: nameError,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('project-slug-field'),
          controller: slugController,
          onChanged: onSlugChanged,
          style: NoklyrTheme.monoStyle(context, fontSize: 12),
          decoration: InputDecoration(
            labelText: 'Slug',
            hintText: context.tr('mon-projet', 'my-project'),
            helperText: context.tr(
              'Minuscules, chiffres et tirets : [a-z0-9-]+',
              'Lowercase letters, digits, and hyphens: [a-z0-9-]+',
            ),
            errorText: slugError,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('project-description-field'),
          controller: descriptionController,
          onChanged: (_) => onChanged(),
          maxLines: 2,
          decoration: InputDecoration(
            labelText: context.tr('Description', 'Description'),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          context.tr('SOUL du projet', 'Project SOUL'),
          style: NoklyrTheme.monoStyle(context, fontSize: 11),
        ),
        const SizedBox(height: 6),
        TextField(
          key: const Key('project-soul-field'),
          controller: soulController,
          onChanged: (_) => onChanged(),
          minLines: 4,
          maxLines: 10,
          style: NoklyrTheme.monoStyle(context, fontSize: 12),
          decoration: InputDecoration(
            hintText: context.tr(
              'Instructions permanentes propres à ce projet…',
              'Permanent instructions scoped to this project…',
            ),
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }
}

class ProjectExecutionSection extends StatelessWidget {
  const ProjectExecutionSection({
    super.key,
    required this.executionMode,
    required this.toolMode,
    required this.onExecutionModeChanged,
    required this.onToolModeChanged,
  });

  final AgentExecutionMode? executionMode;
  final ToolCallingMode? toolMode;
  final ValueChanged<AgentExecutionMode?> onExecutionModeChanged;
  final ValueChanged<ToolCallingMode?> onToolModeChanged;

  @override
  Widget build(BuildContext context) {
    final execLabel =
        executionMode?.localizedLabel(context) ?? context.tr('Défaut', 'Default');
    final toolLabel =
        toolMode?.localizedLabel(context) ?? context.tr('Défaut', 'Default');
    return ProjectEditorSection(
      title: context.l10n.projectsExecution,
      summary: '$execLabel · $toolLabel',
      children: [
        DropdownButtonFormField<String>(
          initialValue: executionMode?.name ?? '',
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.l10n.composerSectionExecutionMode,
            helperText: context.tr(
              'Par défaut : le mode de l’assistant s’applique.',
              'Default: inherits the assistant setting.',
            ),
          ),
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(context.tr('Par défaut', 'Default')),
            ),
            for (final mode in AgentExecutionMode.values)
              DropdownMenuItem(
                value: mode.name,
                child: Text(mode.localizedLabel(context)),
              ),
          ],
          onChanged: (value) => onExecutionModeChanged(_modeFrom(value)),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: toolMode?.name ?? '',
          isExpanded: true,
          decoration: InputDecoration(
            labelText: context.l10n.composerSectionToolMode,
            helperText: context.tr(
              'Par défaut : le mode de l’assistant s’applique.',
              'Default: inherits the assistant setting.',
            ),
          ),
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(context.tr('Par défaut', 'Default')),
            ),
            for (final mode in ToolCallingMode.values)
              DropdownMenuItem(
                value: mode.name,
                child: Text(mode.localizedLabel(context)),
              ),
          ],
          onChanged: (value) => onToolModeChanged(_toolModeFrom(value)),
        ),
      ],
    );
  }
}

AgentExecutionMode? _modeFrom(String? raw) {
  for (final mode in AgentExecutionMode.values) {
    if (mode.name == raw) return mode;
  }
  return null;
}

ToolCallingMode? _toolModeFrom(String? raw) {
  for (final mode in ToolCallingMode.values) {
    if (mode.name == raw) return mode;
  }
  return null;
}

class ProjectAccessSection extends StatelessWidget {
  const ProjectAccessSection({
    super.key,
    required this.nodes,
    required this.profiles,
    this.pairedPeers = const [],
    required this.selectedNodeIds,
    required this.selectedProfileIds,
    required this.companions,
    required this.onToggleNode,
    required this.onToggleProfile,
    this.onTogglePeer,
    required this.onCompanionChanged,
    required this.onAddCompanion,
    required this.onRemoveCompanion,
  });

  final List<SshNode> nodes;
  final List<S3Profile> profiles;
  final List<CompanionPeer> pairedPeers;
  final Set<String> selectedNodeIds;
  final Set<String> selectedProfileIds;
  final List<CompanionScope> companions;
  final ValueChanged<String> onToggleNode;
  final ValueChanged<String> onToggleProfile;
  final ValueChanged<CompanionPeer>? onTogglePeer;
  final void Function(int index, CompanionScope scope) onCompanionChanged;
  final VoidCallback onAddCompanion;
  final ValueChanged<int> onRemoveCompanion;

  @override
  Widget build(BuildContext context) {
    final summary =
        '${selectedNodeIds.length} SSH · ${selectedProfileIds.length} S3 · ${companions.length} Comp.';
    return ProjectEditorSection(
      title: context.l10n.projectsAccess,
      summary: summary,
      initiallyExpanded: false,
      children: [
        Text(
          context.tr('Nœuds SSH', 'SSH Nodes'),
          style: NoklyrTheme.monoStyle(context, fontSize: 11),
        ),
        if (nodes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              context.tr(
                'Aucun nœud SSH configuré.',
                'No SSH nodes configured.',
              ),
            ),
          )
        else
          for (final node in nodes)
            CheckboxListTile(
              key: Key('project-ssh-${node.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: selectedNodeIds.contains(node.id),
              title: Text(node.label),
              subtitle: Text(node.host),
              onChanged: (_) => onToggleNode(node.id),
            ),
        const SizedBox(height: 10),
        Text(
          context.tr('Profils S3', 'S3 Profiles'),
          style: NoklyrTheme.monoStyle(context, fontSize: 11),
        ),
        if (profiles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              context.tr(
                'Aucun profil S3 configuré.',
                'No S3 profiles configured.',
              ),
            ),
          )
        else
          for (final profile in profiles)
            CheckboxListTile(
              key: Key('project-s3-${profile.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: selectedProfileIds.contains(profile.id),
              title: Text(profile.label),
              subtitle: Text(
                profile.bucket.isEmpty
                    ? context.tr('Découverte', 'Discovery')
                    : profile.bucket,
              ),
              onChanged: (_) => onToggleProfile(profile.id),
            ),
        const SizedBox(height: 10),
        if (pairedPeers.isNotEmpty && onTogglePeer != null) ...[
          Text(
            context.tr(
              'PCs Companion appairés',
              'Paired Desktop Companions',
            ),
            style: NoklyrTheme.monoStyle(context, fontSize: 11),
          ),
          for (final peer in pairedPeers)
            CheckboxListTile(
              key: Key('project-companion-peer-${peer.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: companions.any((c) => c.peerId == peer.id),
              title: Text(peer.label),
              subtitle: Text('${peer.host}:${peer.port}'),
              onChanged: (_) => onTogglePeer!(peer),
            ),
          const SizedBox(height: 6),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('Périmètre Companion', 'Companion Scopes'),
                style: NoklyrTheme.monoStyle(context, fontSize: 11),
              ),
            ),
            TextButton.icon(
              key: const Key('project-companion-add'),
              onPressed: onAddCompanion,
              icon: const Icon(Icons.add, size: 15),
              label: Text(context.l10n.actionAdd),
            ),
          ],
        ),
        for (var index = 0; index < companions.length; index++)
          _CompanionRow(
            key: ValueKey('companion-$index'),
            scope: companions[index],
            onChanged: (scope) => onCompanionChanged(index, scope),
            onRemove: () => onRemoveCompanion(index),
          ),
      ],
    );
  }
}

class _CompanionRow extends StatefulWidget {
  const _CompanionRow({
    super.key,
    required this.scope,
    required this.onChanged,
    required this.onRemove,
  });

  final CompanionScope scope;
  final ValueChanged<CompanionScope> onChanged;
  final VoidCallback onRemove;

  @override
  State<_CompanionRow> createState() => _CompanionRowState();
}

class _CompanionRowState extends State<_CompanionRow> {
  late final TextEditingController _peer = TextEditingController(
    text: widget.scope.peerId,
  );
  late final TextEditingController _project = TextEditingController(
    text: widget.scope.project,
  );
  late final TextEditingController _paths = TextEditingController(
    text: widget.scope.paths.join(', '),
  );

  @override
  void dispose() {
    _peer.dispose();
    _project.dispose();
    _paths.dispose();
    super.dispose();
  }

  void _emit() {
    widget.onChanged(
      CompanionScope(
        peerId: _peer.text.trim(),
        project: _project.text.trim(),
        paths: _paths.text
            .split(',')
            .map((path) => path.trim())
            .where((path) => path.isNotEmpty)
            .toList(growable: false),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: NoklyrSurfaceCard(
        padding: const EdgeInsets.all(10),
        child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _peer,
                  onChanged: (_) => _emit(),
                  style: NoklyrTheme.monoStyle(context, fontSize: 11),
                  decoration: InputDecoration(
                    labelText: context.tr('Peer ID', 'Peer ID'),
                    isDense: true,
                  ),
                ),
              ),
              IconButton(
                tooltip: context.tr(
                  'Retirer ce compagnon',
                  'Remove companion',
                ),
                onPressed: widget.onRemove,
                icon: const Icon(Icons.close, size: 16),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _project,
            onChanged: (_) => _emit(),
            style: NoklyrTheme.monoStyle(context, fontSize: 11),
            decoration: InputDecoration(
              labelText: context.tr('Projet', 'Project'),
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _paths,
            onChanged: (_) => _emit(),
            style: NoklyrTheme.monoStyle(context, fontSize: 11),
            decoration: InputDecoration(
              labelText: context.tr(
                'Chemins (séparés par des virgules)',
                'Paths (comma-separated)',
              ),
              isDense: true,
            ),
          ),
          ],
        ),
      ),
    );
  }
}

class ProjectMcpSection extends StatelessWidget {
  const ProjectMcpSection({
    super.key,
    required this.servers,
    required this.selectedIds,
    required this.selectedToolsByServer,
    required this.onToggle,
    required this.onSelectedToolsChanged,
    this.onDiscoverTools,
    this.discoveringServerIds = const {},
  });

  final List<ExternalMcpServer> servers;
  final Set<String> selectedIds;
  final Map<String, Set<String>> selectedToolsByServer;
  final ValueChanged<String> onToggle;
  final void Function(String serverId, Set<String> tools)
  onSelectedToolsChanged;
  final Future<void> Function(ExternalMcpServer server)? onDiscoverTools;
  final Set<String> discoveringServerIds;

  @override
  Widget build(BuildContext context) {
    final activeCount = selectedIds.length;
    return ProjectEditorSection(
      title: context.l10n.projectsMcp,
      summary: context.tr(
        '$activeCount/${servers.length} actif${activeCount > 1 ? 's' : ''}',
        '$activeCount/${servers.length} active',
      ),
      initiallyExpanded: false,
      children: [
        if (servers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              context.tr(
                'Aucun serveur MCP externe configuré.',
                'No external MCP servers configured.',
              ),
            ),
          )
        else
          for (final server in servers)
            ProjectMcpToolsSelector(
              server: server,
              enabled: selectedIds.contains(server.id),
              selectedTools: selectedToolsByServer[server.id] ?? const {},
              discovering: discoveringServerIds.contains(server.id),
              onToggleEnabled: () => onToggle(server.id),
              onSelectedToolsChanged: (next) =>
                  onSelectedToolsChanged(server.id, next),
              onDiscover: onDiscoverTools == null
                  ? null
                  : () => onDiscoverTools!(server),
            ),
      ],
    );
  }
}

/// Visual per-server MCP tool allowlist selector (cached tools + search + manual fallback).
class ProjectMcpToolsSelector extends StatefulWidget {
  const ProjectMcpToolsSelector({
    super.key,
    required this.server,
    required this.enabled,
    required this.selectedTools,
    required this.onToggleEnabled,
    required this.onSelectedToolsChanged,
    this.onDiscover,
    this.discovering = false,
  });

  final ExternalMcpServer server;
  final bool enabled;
  final Set<String> selectedTools;
  final VoidCallback onToggleEnabled;
  final ValueChanged<Set<String>> onSelectedToolsChanged;
  final VoidCallback? onDiscover;
  final bool discovering;

  @override
  State<ProjectMcpToolsSelector> createState() =>
      _ProjectMcpToolsSelectorState();
}

class _ProjectMcpToolsSelectorState extends State<ProjectMcpToolsSelector> {
  final _searchCtrl = TextEditingController();
  final _manualCtrl = TextEditingController();
  bool _customMode = false;

  @override
  void initState() {
    super.initState();
    _customMode = widget.selectedTools.isNotEmpty;
  }

  @override
  void didUpdateWidget(covariant ProjectMcpToolsSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedTools.isNotEmpty && !_customMode) {
      _customMode = true;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _manualCtrl.dispose();
    super.dispose();
  }

  List<({String name, String description})> _parsedCachedTools() {
    try {
      final decoded = jsonDecode(widget.server.cachedToolsJson);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded.whereType<Map>())
          if ((item['name']?.toString().trim() ?? '').isNotEmpty)
            (
              name: item['name'].toString().trim(),
              description: item['description']?.toString().trim() ?? '',
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  void _addManualTool() {
    final name = _manualCtrl.text.trim();
    if (name.isEmpty) return;
    final next = {...widget.selectedTools, name};
    _customMode = true;
    _manualCtrl.clear();
    widget.onSelectedToolsChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cached = _parsedCachedTools();
    final cachedNames = {for (final t in cached) t.name};
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = [
      for (final t in cached)
        if (query.isEmpty ||
            t.name.toLowerCase().contains(query) ||
            t.description.toLowerCase().contains(query))
          t,
    ];
    final extraManual = [
      for (final t in widget.selectedTools)
        if (!cachedNames.contains(t)) t,
    ];
    final summaryLabel = !_customMode || widget.selectedTools.isEmpty
        ? context.tr('Tous', 'All')
        : '${widget.selectedTools.length}/${cached.isEmpty ? widget.selectedTools.length : cached.length}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          key: Key('project-mcp-${widget.server.id}'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: widget.enabled,
          title: Row(
            children: [
              Expanded(
                child: Text(
                  widget.server.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (widget.enabled) ...[
                const SizedBox(width: 6),
                NoklyrStatusPill(label: summaryLabel),
              ],
            ],
          ),
          subtitle: Text(
            widget.server.url,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onChanged: (_) => widget.onToggleEnabled(),
        ),
        if (widget.enabled)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 10),
            child: Material(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: cs.outline.withValues(alpha: 0.7)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      key: Key('project-mcp-all-${widget.server.id}'),
                      label: Text(context.tr('Tous les outils', 'All tools')),
                      selected: !_customMode,
                      onSelected: (_) {
                        setState(() => _customMode = false);
                        widget.onSelectedToolsChanged(const {});
                      },
                    ),
                    ChoiceChip(
                      key: Key('project-mcp-custom-${widget.server.id}'),
                      label: Text(context.tr('Sélection', 'Selected')),
                      selected: _customMode,
                      onSelected: (_) {
                        setState(() => _customMode = true);
                        if (widget.selectedTools.isEmpty && cached.isNotEmpty) {
                          widget.onSelectedToolsChanged({
                            for (final t in cached) t.name,
                          });
                        }
                      },
                    ),
                    if (widget.onDiscover != null)
                      OutlinedButton.icon(
                        key: Key('project-mcp-discover-${widget.server.id}'),
                        onPressed: widget.discovering ? null : widget.onDiscover,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                        ),
                        icon: widget.discovering
                            ? const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync, size: 14),
                        label: Text(
                          cached.isEmpty
                              ? context.tr('Découvrir', 'Discover')
                              : context.tr(
                                  'Rafraîchir (${cached.length})',
                                  'Refresh (${cached.length})',
                                ),
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                      ),
                  ],
                ),
                if (_customMode) ...[
                  const SizedBox(height: 8),
                  if (cached.isNotEmpty) ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            style: NoklyrTheme.monoStyle(context, fontSize: 11),
                            decoration: InputDecoration(
                              hintText: context.tr(
                                'Filtrer les outils…',
                                'Filter tools…',
                              ),
                              isDense: true,
                              prefixIcon: const Icon(Icons.search, size: 16),
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => widget.onSelectedToolsChanged({
                            for (final t in cached) t.name,
                          }),
                          child: Text(context.tr('Tout', 'All')),
                        ),
                        TextButton(
                          onPressed: () =>
                              widget.onSelectedToolsChanged(const {}),
                          child: Text(context.tr('Aucun', 'None')),
                        ),
                      ],
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final tool in filtered)
                            CheckboxListTile(
                              key: Key(
                                'project-mcp-tool-${widget.server.id}-${tool.name}',
                              ),
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              value: widget.selectedTools.contains(tool.name),
                              title: Text(
                                tool.name,
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 11,
                                ),
                              ),
                              subtitle: tool.description.isEmpty
                                  ? null
                                  : Text(
                                      tool.description,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              onChanged: (checked) {
                                final next = {...widget.selectedTools};
                                if (checked == true) {
                                  next.add(tool.name);
                                } else {
                                  next.remove(tool.name);
                                }
                                widget.onSelectedToolsChanged(next);
                              },
                            ),
                        ],
                      ),
                    ),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        context.tr(
                          'Aucun outil en cache — appuyez sur « Découvrir » ou ajoutez un nom manuellement.',
                          'No cached tools — tap "Discover" or add a tool name manually.',
                        ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (extraManual.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final name in extraManual)
                          InputChip(
                            label: Text(
                              name,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 10.5,
                              ),
                            ),
                            onDeleted: () {
                              final next = {...widget.selectedTools}
                                ..remove(name);
                              widget.onSelectedToolsChanged(next);
                            },
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _manualCtrl,
                          onSubmitted: (_) => _addManualTool(),
                          style: NoklyrTheme.monoStyle(context, fontSize: 11),
                          decoration: InputDecoration(
                            labelText: context.tr(
                              'Ajouter un nom d’outil',
                              'Add a tool name',
                            ),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: context.l10n.actionAdd,
                        onPressed: _addManualTool,
                        icon: const Icon(Icons.add_circle_outline, size: 20),
                      ),
                    ],
                  ),
                ],
              ],
            ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Toggleable native Noklyr tool families (`web`, `ssh`, `s3`, `workspace`, etc.).
class ProjectNativeToolsSection extends StatelessWidget {
  const ProjectNativeToolsSection({
    super.key,
    required this.disabledGroups,
    required this.onToggleGroup,
  });

  final Set<NativeToolGroup> disabledGroups;
  final void Function(NativeToolGroup group, bool enabled) onToggleGroup;

  @override
  Widget build(BuildContext context) {
    final total = NativeToolGroup.values.length;
    final enabledCount = total - disabledGroups.length;
    return ProjectEditorSection(
      title: context.l10n.projectsNativeTools,
      summary: context.tr(
        '$enabledCount/$total actifs',
        '$enabledCount/$total enabled',
      ),
      initiallyExpanded: false,
      children: [
        for (final group in NativeToolGroup.values)
          SwitchListTile(
            key: Key('project-native-${group.name}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(group.localizedLabel(context)),
            subtitle: Text(
              group.localizedDescription(context),
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
            value: !disabledGroups.contains(group),
            onChanged: (enabled) => onToggleGroup(group, enabled),
          ),
      ],
    );
  }
}

class ProjectCategoriesSection extends StatelessWidget {
  const ProjectCategoriesSection({
    super.key,
    required this.policies,
    required this.onPolicyChanged,
  });

  final Map<ToolAccessCategory, ToolPolicy> policies;
  final void Function(ToolAccessCategory category, ToolPolicy policy)
  onPolicyChanged;

  @override
  Widget build(BuildContext context) {
    return ProjectEditorSection(
      title: context.l10n.projectsCategories,
      children: [
        for (final category in ToolAccessCategory.values) ...[
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.localizedLabel(context),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      category.localizedDescription(context),
                      style: NoklyrTheme.monoStyle(context, fontSize: 10),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<ToolPolicy>(
                key: Key('project-policy-${category.name}'),
                value: policies[category] ?? ToolPolicy.confirm,
                items: [
                  const DropdownMenuItem(
                    value: ToolPolicy.auto,
                    child: Text('Auto'),
                  ),
                  DropdownMenuItem(
                    value: ToolPolicy.confirm,
                    child: Text(context.l10n.actionConfirm),
                  ),
                  DropdownMenuItem(
                    value: ToolPolicy.deny,
                    child: Text(context.l10n.actionDeny),
                  ),
                ],
                onChanged: (policy) {
                  if (policy != null) onPolicyChanged(category, policy);
                },
              ),
            ],
          ),
          if (category != ToolAccessCategory.values.last)
            const Divider(height: 18),
        ],
      ],
    );
  }
}

class ProjectRulesEditor extends StatefulWidget {
  const ProjectRulesEditor({
    super.key,
    required this.rules,
    required this.projectId,
    required this.onAdd,
    required this.onRemove,
    this.suggestions = kKnownToolRuleSuggestions,
  });

  final List<ToolRule> rules;
  final String projectId;
  final ValueChanged<ToolRule> onAdd;
  final ValueChanged<String> onRemove;
  final List<String> suggestions;

  @override
  State<ProjectRulesEditor> createState() => _ProjectRulesEditorState();
}

class _ProjectRulesEditorState extends State<ProjectRulesEditor> {
  final _pattern = TextEditingController();
  TextEditingController? _ruleFieldCtrl;
  RuleScope _scope = RuleScope.project;
  RuleMatch _match = RuleMatch.tool;
  ToolAccessCategory? _category;
  ToolPolicy? _policy;
  String? _error;

  @override
  void dispose() {
    _pattern.dispose();
    super.dispose();
  }

  void _add() {
    final pattern = _pattern.text.trim();
    if (pattern.isEmpty) {
      setState(
        () => _error = context.tr(
          'Le motif est obligatoire.',
          'Pattern is required.',
        ),
      );
      return;
    }
    final rule = ToolRule(
      id: 'rule-${DateTime.now().microsecondsSinceEpoch}',
      scope: _scope,
      projectId: _scope == RuleScope.project ? widget.projectId : null,
      match: _match,
      pattern: pattern,
      category: _category,
      policy: _policy,
    );
    widget.onAdd(rule);
    _pattern.clear();
    _ruleFieldCtrl?.clear();
    setState(() {
      _category = null;
      _policy = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ProjectEditorSection(
      title: context.l10n.projectsRules,
      summary: context.tr(
        '${widget.rules.length} règle${widget.rules.length > 1 ? 's' : ''}',
        '${widget.rules.length} rule${widget.rules.length == 1 ? '' : 's'}',
      ),
      initiallyExpanded: false,
      children: [
        for (final rule in widget.rules)
          ListTile(
            key: Key('project-rule-${rule.id}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              rule.pattern,
              style: NoklyrTheme.monoStyle(context, fontSize: 11),
            ),
            subtitle: Text(_ruleSummary(context, rule), maxLines: 2),
            trailing: IconButton(
              tooltip: context.tr('Supprimer la règle', 'Delete rule'),
              onPressed: () => widget.onRemove(rule.id),
              icon: const Icon(Icons.delete_outline, size: 17),
            ),
          ),
        const Divider(height: 18),
        Text(
          context.tr('Nouvelle règle', 'New rule'),
          style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<RuleScope>(
                key: const Key('project-rule-scope'),
                initialValue: _scope,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Portée', 'Scope'),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem(
                    value: RuleScope.project,
                    child: Text(context.tr('Projet', 'Project')),
                  ),
                  DropdownMenuItem(
                    value: RuleScope.global,
                    child: Text(context.tr('Globale', 'Global')),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _scope = value ?? RuleScope.project),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<RuleMatch>(
                key: const Key('project-rule-match'),
                initialValue: _match,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Correspond à', 'Match on'),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem(
                    value: RuleMatch.tool,
                    child: Text(context.tr('Outil', 'Tool')),
                  ),
                  DropdownMenuItem(
                    value: RuleMatch.server,
                    child: Text(context.tr('Serveur', 'Server')),
                  ),
                  DropdownMenuItem(
                    value: RuleMatch.prefix,
                    child: Text(context.tr('Préfixe', 'Prefix')),
                  ),
                  DropdownMenuItem(
                    value: RuleMatch.category,
                    child: Text(context.tr('Catégorie', 'Category')),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _match = value ?? RuleMatch.tool),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Autocomplete<String>(
          optionsBuilder: (textEditingValue) {
            final q = textEditingValue.text.trim().toLowerCase();
            if (q.isEmpty) return widget.suggestions.take(10);
            return widget.suggestions.where(
              (s) => s.toLowerCase().contains(q),
            );
          },
          onSelected: (selection) {
            _pattern.text = selection;
            if (_error != null) setState(() => _error = null);
          },
          fieldViewBuilder:
              (context, fieldController, focusNode, onFieldSubmitted) {
                _ruleFieldCtrl = fieldController;
                return TextField(
                  key: const Key('project-rule-pattern'),
                  controller: fieldController,
                  focusNode: focusNode,
                  onChanged: (val) {
                    _pattern.text = val;
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => onFieldSubmitted(),
                  style: NoklyrTheme.monoStyle(context, fontSize: 11),
                  decoration: InputDecoration(
                    labelText: context.tr('Motif', 'Pattern'),
                    hintText: 'noklyr_ssh_exec, fs_, read…',
                    isDense: true,
                    errorText: _error,
                  ),
                );
              },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: const Key('project-rule-category'),
                initialValue: _category?.name ?? '',
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Catégorie forcée', 'Force category'),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(context.tr('Aucune', 'None')),
                  ),
                  for (final category in ToolAccessCategory.values)
                    DropdownMenuItem(
                      value: category.name,
                      child: Text(category.localizedLabel(context)),
                    ),
                ],
                onChanged: (value) => setState(
                  () => _category = ToolAccessCategory.fromName(value),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: const Key('project-rule-policy'),
                initialValue: _policy?.name ?? '',
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Politique', 'Policy'),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(context.tr('Aucune', 'None')),
                  ),
                  const DropdownMenuItem(value: 'auto', child: Text('Auto')),
                  DropdownMenuItem(
                    value: 'confirm',
                    child: Text(context.l10n.actionConfirm),
                  ),
                  DropdownMenuItem(
                    value: 'deny',
                    child: Text(context.l10n.actionDeny),
                  ),
                ],
                onChanged: (value) => setState(() => _policy = _policyFrom(value)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            key: const Key('project-rule-add'),
            onPressed: _add,
            icon: const Icon(Icons.add, size: 15),
            label: Text(context.tr('Ajouter la règle', 'Add rule')),
          ),
        ),
      ],
    );
  }
}

ToolPolicy? _policyFrom(String? raw) {
  for (final policy in ToolPolicy.values) {
    if (policy.name == raw) return policy;
  }
  return null;
}

String _ruleSummary(BuildContext context, ToolRule rule) {
  final scope = rule.scope == RuleScope.project
      ? context.tr('Projet', 'Project')
      : context.tr('Globale', 'Global');
  final match = switch (rule.match) {
    RuleMatch.tool => context.tr('outil', 'tool'),
    RuleMatch.server => context.tr('serveur', 'server'),
    RuleMatch.prefix => context.tr('préfixe', 'prefix'),
    RuleMatch.category => context.tr('catégorie', 'category'),
  };
  final outcome = [
    if (rule.category != null) '→ ${rule.category!.localizedLabel(context)}',
    if (rule.policy != null) '⇒ ${rule.policy!.name}',
  ].join(' ');
  return '$scope · $match « ${rule.pattern} » $outcome';
}
