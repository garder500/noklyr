import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/sftp_browser_service.dart';
import 'package:noklyr/data/services/ssh_config_io.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/add_node_view.dart';
import 'package:noklyr/ui/features/nodes/views/node_detail_view.dart';
import 'package:noklyr/ui/features/nodes/views/sftp_browser_view.dart';
import 'package:noklyr/ui/features/nodes/views/ssh_terminal_view.dart';
import 'package:noklyr/ui/features/nodes/widgets/ssh_group_sheet.dart';

/// SSH Nodes tab: search, tag pills, pinned active sessions, TCP ping refresh,
/// Termius-style group tree (folders with counters, collapse/expand, CRUD and
/// per-node assignment), tap card -> Node Cockpit, tap `>_` -> 1-tap Terminal.
class NodesView extends StatefulWidget {
  const NodesView({
    super.key,
    required this.viewModel,
    required this.repository,
    required this.sessionManager,
  });

  final NodesViewModel viewModel;
  final NodesRepository repository;
  final SshSessionManager sessionManager;

  @override
  State<NodesView> createState() => _NodesViewState();
}

enum _GroupMenuAction { rename, addChild, delete }

class _NodesViewState extends State<NodesView> {
  /// Groupes repliés (dépliés par défaut, état gardé le temps de la vue).
  final Set<String> _collapsedGroups = <String>{};

  NodesViewModel get _vm => widget.viewModel;

  void _openAddNode() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddNodeView(viewModel: _vm),
      ),
    );
  }

  void _openNodeDetail(SshNode node) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NodeDetailView(
          nodeId: node.id,
          nodesViewModel: _vm,
          repository: widget.repository,
          sessionManager: widget.sessionManager,
        ),
      ),
    );
  }

  void _openTerminal(SshNode node) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SshTerminalView(
          initialNode: node,
          nodesViewModel: _vm,
          repository: widget.repository,
          sessionManager: widget.sessionManager,
        ),
      ),
    );
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString().replaceFirst('Bad state: ', ''))),
    );
  }

  Future<void> _createGroup({String? parentId}) async {
    final result = await showSshGroupEditorSheet(
      context: context,
      groups: _vm.groups,
      initialParentId: parentId,
    );
    if (result == null || !mounted) return;
    try {
      final created = await _vm.createGroup(
        result.name,
        parentId: result.parentId,
      );
      if (created.parentId != null) {
        _collapsedGroups.remove(created.parentId);
      }
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _renameGroup(SshGroup group) async {
    final result = await showSshGroupEditorSheet(
      context: context,
      groups: _vm.groups,
      group: group,
    );
    if (result == null || !mounted) return;
    try {
      await _vm.updateGroup(
        group.copyWith(
          name: result.name,
          parentId: result.parentId,
          clearParent: result.parentId == null,
        ),
      );
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _deleteGroup(SshGroup group) async {
    final confirmed = await confirmDeleteSshGroup(
      context: context,
      group: group,
      nodeCount: _vm.nodeCountFor(group.id),
      childGroupCount: _vm.childrenOf(group.id).length,
      parentName: _vm.groupNameFor(group.parentId),
    );
    if (!confirmed || !mounted) return;
    try {
      await _vm.deleteGroup(group.id, moveNodesToParent: true);
      _collapsedGroups.remove(group.id);
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _assignNode(SshNode node) async {
    final choice = await showSshGroupAssignmentSheet(
      context: context,
      groups: _vm.groups,
      node: node,
    );
    if (choice == null || !mounted) return;
    try {
      await _vm.assignNodeToGroup(node.id, choice.groupId);
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _openNodeMenu(SshNode node) async {
    final action = await showNoklyrSheet<String>(
      context: context,
      builder: (sheetCtx) {
        final cs = Theme.of(sheetCtx).colorScheme;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NoklyrSectionHeader(title: node.label),
            Text(
              node.endpointDisplay,
              style: NoklyrTheme.monoStyle(sheetCtx, fontSize: 11)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            ListTile(
              key: const Key('ssh-node-menu-assign'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.drive_file_move_outline, size: 20),
              title: Text(sheetCtx.tr('Changer de groupe', 'Change group')),
              subtitle: Text(
                _vm.groupNameFor(node.groupId) ??
                    sheetCtx.tr('Aucun groupe', 'No group'),
                style: Theme.of(sheetCtx).textTheme.bodySmall,
              ),
              onTap: () => Navigator.of(sheetCtx).pop('assign'),
            ),
            ListTile(
              key: const Key('ssh-node-menu-sftp'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.folder_open_outlined, size: 20),
              title: Text(sheetCtx.tr('Fichiers (SFTP)', 'Files (SFTP)')),
              subtitle: Text(
                sheetCtx.tr(
                  'Parcourir et transférer sans ouvrir de terminal',
                  'Browse and transfer without opening a terminal',
                ),
                style: Theme.of(sheetCtx).textTheme.bodySmall,
              ),
              onTap: () => Navigator.of(sheetCtx).pop('sftp'),
            ),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.edit_outlined, size: 20),
              title: Text(sheetCtx.tr('Modifier le serveur', 'Edit server')),
              onTap: () => Navigator.of(sheetCtx).pop('edit'),
            ),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_outline, size: 20, color: cs.error),
              title: Text(
                sheetCtx.l10n.actionDelete,
                style: TextStyle(color: cs.error),
              ),
              onTap: () => Navigator.of(sheetCtx).pop('delete'),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    switch (action) {
      case 'assign':
        await _assignNode(node);
        break;
      case 'sftp':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SftpBrowserView(
              node: node,
              serviceFactory: () => connectSftpBrowserService(
                repository: widget.repository,
                node: node,
              ),
            ),
          ),
        );
        break;
      case 'edit':
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AddNodeView(viewModel: _vm, initialNode: node),
          ),
        );
        break;
      case 'delete':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              ctx.tr(
                'Supprimer « ${node.label} » ?',
                'Delete "${node.label}"?',
              ),
            ),
            content: Text(
              ctx.tr(
                'Le serveur et ses snippets sont retirés de l’appareil. '
                    'Le groupe reste en place.',
                'The server and its snippets will be removed from this '
                    'device. The group remains.',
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
        if (confirmed == true && mounted) {
          await widget.sessionManager.closeSession(node.id);
          await _vm.deleteNode(node.id);
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([_vm, widget.sessionManager]),
      builder: (context, _) {
        final visible = _vm.filteredNodes;
        final activeSessions = widget.sessionManager.activeSessions;
        final tags = _vm.availableTags;
        final groups = _vm.groups;

        final visibleByGroup = <String?, List<SshNode>>{};
        for (final node in visible) {
          visibleByGroup.putIfAbsent(node.groupId, () => <SshNode>[]).add(node);
        }
        for (final list in visibleByGroup.values) {
          list.sort(
            (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(context.tr('Nœuds', 'Nodes')),
            actions: [
              IconButton(
                tooltip: context.tr(
                  'Tester la latence TCP',
                  'Ping hosts (TCP)',
                ),
                onPressed: _vm.isPinging ? null : _vm.pingAllNodes,
                icon: _vm.isPinging
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 20),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: _openAddNode,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                  ),
                  child: Text(context.tr('+ Nœud', '+ Node')),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: _vm.isLoading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _vm.allNodes.isEmpty && groups.isEmpty
                    ? NoklyrEmptyState(
                        icon: Icons.terminal_outlined,
                        badge: 'SSH · v0.1',
                        title: context.tr(
                          'Aucun nœud SSH',
                          'No SSH nodes yet',
                        ),
                        subtitle: context.tr(
                          'Connectez vos VPS, Raspberry Pi ou hôtes Tailscale/WireGuard avec clés Ed25519, métriques sans agent, snippets et terminal multi-session.',
                          'Connect VPS, Raspberry Pi, or private Tailscale/WireGuard hosts with Ed25519 keys, agentless metrics, snippets, and multi-session terminal.',
                        ),
                        actionLabel: context.tr(
                          '+ Ajouter un nœud SSH',
                          '+ Add SSH Node',
                        ),
                        onAction: _openAddNode,
                      )
                    : RefreshIndicator(
                        onRefresh: _vm.pingAllNodes,
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            // Search input
                            TextField(
                              onChanged: _vm.setSearchQuery,
                              style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                  .copyWith(color: cs.onSurface),
                              decoration: InputDecoration(
                                hintText: context.tr(
                                  'Rechercher un hôte, une IP, un utilisateur…',
                                  'Search host, IP, user…',
                                ),
                                hintStyle:
                                    NoklyrTheme.monoStyle(context, fontSize: 12),
                                prefixIcon: const Icon(Icons.search, size: 18),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),

                            // Horizontal tag pills
                            SizedBox(
                              height: 34,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: tags.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 6),
                                itemBuilder: (context, index) {
                                  final tag = tags[index];
                                  final selected = tag == _vm.selectedTag;
                                  return ChoiceChip(
                                    label: Text(
                                      tag,
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ).copyWith(
                                        color: selected
                                            ? cs.onPrimary
                                            : cs.onSurfaceVariant,
                                      ),
                                    ),
                                    selected: selected,
                                    selectedColor: cs.primary,
                                    onSelected: (_) => _vm.setSelectedTag(tag),
                                  );
                                },
                              ),
                            ),

                            // Pinned Active Sessions strip
                            if (activeSessions.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Text(
                                context.tr(
                                  'SESSIONS ACTIVES (${activeSessions.length})',
                                  'ACTIVE SESSIONS (${activeSessions.length})',
                                ),
                                style:
                                    NoklyrTheme.monoStyle(context, fontSize: 10),
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                height: 36,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: activeSessions.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (context, index) {
                                    final session = activeSessions[index];
                                    return InputChip(
                                      avatar: Icon(
                                        Icons.circle,
                                        size: 8,
                                        color: NoklyrTheme.semantic(context)
                                            .success,
                                      ),
                                      label: Text(
                                        session.node.label,
                                        style: NoklyrTheme.monoStyle(
                                          context,
                                          fontSize: 11,
                                        ).copyWith(color: cs.onSurface),
                                      ),
                                      onPressed: () =>
                                          _openTerminal(session.node),
                                      onDeleted: () => widget.sessionManager
                                          .closeSession(session.node.id),
                                    );
                                  },
                                ),
                              ),
                            ],

                            const SizedBox(height: 14),

                            // Group toolbar
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    context.tr(
                                      'GROUPES (${groups.length})',
                                      'GROUPS (${groups.length})',
                                    ),
                                    style: NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  key: const Key('ssh-group-create'),
                                  onPressed: () => _createGroup(),
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(Icons.create_new_folder_outlined,
                                      size: 16),
                                  label: Text(
                                    context.tr('Nouveau groupe', 'New group'),
                                  ),
                                ),
                                IconButton(
                                  key: const Key('ssh-config-import'),
                                  onPressed: _importSshConfig,
                                  tooltip: context.tr(
                                    'Importer ~/.ssh/config',
                                    'Import ~/.ssh/config',
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.file_download_outlined,
                                      size: 18),
                                ),
                                IconButton(
                                  key: const Key('ssh-config-export'),
                                  onPressed: _exportSshConfig,
                                  tooltip: context.tr(
                                    'Exporter ~/.ssh/config',
                                    'Export ~/.ssh/config',
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.file_upload_outlined,
                                      size: 18),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),

                            if (visible.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 24),
                                child: Center(
                                  child: Text(
                                    context.tr(
                                      'Aucun nœud ne correspond à ce filtre.',
                                      'No nodes match this filter.',
                                    ),
                                    style: NoklyrTheme.monoStyle(context),
                                  ),
                                ),
                              ),

                            // Sans groupe d'abord, puis les dossiers racine
                            for (final node in visibleByGroup[null] ?? const []) ...[
                              _buildNodeCard(node),
                              const SizedBox(height: 10),
                            ],
                            if (groups.isNotEmpty &&
                                (visibleByGroup[null] ?? const []).isNotEmpty) ...[
                              const SizedBox(height: 2),
                            ],
                            for (final group in _vm.childrenOf(null))
                              if (_groupHasVisibleNodes(group, visible))
                                _buildGroupBranch(group, 0, visibleByGroup),
                          ],
                        ),
                      ),
          ),
        );
      },
    );
  }

  /// Importe un bloc `~/.ssh/config` collé : chaque `Host` devient un nœud,
  /// les `ProxyJump` sont recâblés sur les nœuds importés quand l'hôte existe,
  /// et les forwards/env/keepalive sont conservés.
  Future<void> _importSshConfig() async {
    final noHostMsg = context.tr(
      'Aucun bloc « Host » exploitable dans ce fichier.',
      'No usable "Host" block found in this file.',
    );
    final chainWord = context.tr('chaîne(s) de bastions', 'bastion chain(s)');
    final importedWord = context.tr('nœud(s) importé(s)', 'node(s) imported');
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(
          dialogCtx.tr('Importer ~/.ssh/config', 'Import ~/.ssh/config'),
        ),
        content: SizedBox(
          width: 520,
          child: TextField(
            key: const Key('ssh-config-import-field'),
            controller: controller,
            maxLines: 12,
            autocorrect: false,
            enableSuggestions: false,
            style: NoklyrTheme.monoStyle(dialogCtx, fontSize: 12),
            decoration: const InputDecoration(
              hintText: 'Host prod\n  HostName 10.0.0.4\n'
                  '  User deploy\n  ProxyJump bastion',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(dialogCtx.l10n.actionCancel),
          ),
          FilledButton(
            key: const Key('ssh-config-import-apply'),
            onPressed: () => Navigator.of(dialogCtx).pop(controller.text),
            child: Text(dialogCtx.tr('Importer', 'Import')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.trim().isEmpty || !mounted) return;

    final warnings = <String>[];
    final entries = parseSshConfig(text, warnings: warnings);
    if (entries.isEmpty) {
      _snack(noHostMsg);
      return;
    }

    final created = <SshNode>[];
    for (final entry in entries) {
      final node = await widget.repository.createNode(
        label: entry.alias,
        host: entry.host,
        port: entry.port,
        username: entry.user ?? 'root',
        // Les clés privées ne quittent jamais le vault : on importe en mot de
        // passe et l'utilisateur rattache une clé depuis le nœud.
        authKind: SshAuthKind.password,
        forwards: entry.forwards,
        env: entry.setEnv,
        keepAliveSeconds: entry.serverAliveInterval ?? 30,
      );
      created.add(node);
    }

    // Recâblage des chaînes de bastions (import + nœuds déjà présents).
    final hostIndex = <String, String>{
      for (final node in [..._vm.allNodes, ...created]) node.host: node.id,
      for (final node in [..._vm.allNodes, ...created]) node.label: node.id,
    };
    var chained = 0;
    for (var i = 0; i < entries.length; i++) {
      final jumps = entries[i].proxyJumps
          .map((j) => hostIndex[j.host])
          .whereType<String>()
          .toList();
      if (jumps.isEmpty) continue;
      await widget.repository.updateNode(
        created[i].copyWith(jumpChainNodeIds: jumps),
      );
      chained++;
    }

    await _vm.reload();
    if (!mounted) return;
    final suffix = [
      if (chained > 0) '$chained $chainWord',
      ...warnings.take(2),
    ].join(' · ');
    _snack(
      '${created.length} $importedWord${suffix.isEmpty ? '' : ' · $suffix'}',
    );
  }

  /// Génère un `~/.ssh/config` à partir des nœuds et le copie dans le
  /// presse-papiers (aperçu éditable avant copie).
  Future<void> _exportSshConfig() async {
    if (_vm.allNodes.isEmpty) {
      _snack(
        context.tr('Aucun nœud à exporter.', 'No nodes to export.'),
      );
      return;
    }
    final copiedMsg = context.tr(
      'Config copiée dans le presse-papiers.',
      'Config copied to clipboard.',
    );
    final text = exportSshConfig(_vm.allNodes);
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(
          dialogCtx.tr('Exporter ~/.ssh/config', 'Export ~/.ssh/config'),
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: NoklyrTheme.monoStyle(dialogCtx, fontSize: 11),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(dialogCtx.l10n.actionClose),
          ),
          FilledButton.icon(
            key: const Key('ssh-config-export-copy'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              Navigator.of(dialogCtx).pop();
              _snack(copiedMsg);
            },
            icon: const Icon(Icons.copy_all_outlined, size: 16),
            label: Text(dialogCtx.tr('Copier', 'Copy')),
          ),
        ],
      ),
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  bool _groupHasVisibleNodes(
    SshGroup group,
    List<SshNode> visibleNodes,
  ) {
    final ids = sshGroupSubtreeIds(_vm.groups, group.id);
    if (visibleNodes.any((n) => n.groupId != null && ids.contains(n.groupId))) {
      return true;
    }
    return false;
  }

  int _visibleCountInGroup(String groupId, List<SshNode> visibleNodes) {
    final ids = sshGroupSubtreeIds(_vm.groups, groupId);
    return visibleNodes
        .where((n) => n.groupId != null && ids.contains(n.groupId))
        .length;
  }

  Widget _buildGroupBranch(
    SshGroup group,
    int depth,
    Map<String?, List<SshNode>> visibleByGroup,
  ) {
    final cs = Theme.of(context).colorScheme;
    final collapsed = _collapsedGroups.contains(group.id);
    final count = _visibleCountInGroup(
      group.id,
      visibleByGroup.values.expand((list) => list).toList(),
    );
    final children = _vm.childrenOf(group.id);
    final directNodes = visibleByGroup[group.id] ?? const <SshNode>[];
    final indent = depth * 12.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(left: indent, bottom: 8),
          child: NoklyrSurfaceCard(
            padding: EdgeInsets.zero,
            onTap: () => setState(() {
              if (!_collapsedGroups.add(group.id)) {
                _collapsedGroups.remove(group.id);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 2, 6),
              child: Row(
                children: [
                  Icon(
                    collapsed ? Icons.chevron_right : Icons.expand_more,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    collapsed ? Icons.folder_outlined : Icons.folder_open,
                    size: 16,
                    color: NoklyrTheme.semantic(context).accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      group.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Container(
                    key: Key('ssh-group-count-${group.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: cs.outline),
                    ),
                    child: Text(
                      '$count',
                      style: NoklyrTheme.monoStyle(context, fontSize: 10)
                          .copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  PopupMenuButton<_GroupMenuAction>(
                    key: Key('ssh-group-menu-${group.id}'),
                    tooltip: context.tr('Actions du groupe', 'Group actions'),
                    iconSize: 18,
                    padding: EdgeInsets.zero,
                    onSelected: (action) {
                      switch (action) {
                        case _GroupMenuAction.rename:
                          _renameGroup(group);
                        case _GroupMenuAction.addChild:
                          _createGroup(parentId: group.id);
                        case _GroupMenuAction.delete:
                          _deleteGroup(group);
                      }
                    },
                    itemBuilder: (ctx) => [
                      PopupMenuItem(
                        value: _GroupMenuAction.rename,
                        child: Text(ctx.l10n.actionRename),
                      ),
                      PopupMenuItem(
                        value: _GroupMenuAction.addChild,
                        child: Text(
                          ctx.tr('Créer un sous-groupe', 'Create subgroup'),
                        ),
                      ),
                      PopupMenuItem(
                        value: _GroupMenuAction.delete,
                        child: Text(
                          ctx.tr('Supprimer le groupe', 'Delete group'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!collapsed) ...[
          for (final child in children)
            if (_groupHasVisibleNodes(child, [
              ...visibleByGroup.values.expand((list) => list),
            ]))
              _buildGroupBranch(child, depth + 1, visibleByGroup),
          for (final node in directNodes)
            Padding(
              padding: EdgeInsets.only(left: indent + 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildNodeCard(node),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          if (directNodes.isEmpty && children.isEmpty)
            Padding(
              padding: EdgeInsets.only(left: indent + 12, bottom: 8),
              child: Text(
                context.tr(
                  'Dossier vide — appui long sur un nœud pour le déplacer.',
                  'Empty folder — long-press a node to move it.',
                ),
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildNodeCard(SshNode node) {
    return _NodeCard(
      node: node,
      groupName: _vm.groupNameFor(node.groupId),
      latencyMs: _vm.latencyFor(node.id),
      hasActiveSession: widget.sessionManager.hasSession(node.id),
      onTapCard: () => _openNodeDetail(node),
      onTapTerminal: () => _openTerminal(node),
      onLongPress: () => _openNodeMenu(node),
    );
  }
}

class _NodeCard extends StatelessWidget {
  const _NodeCard({
    required this.node,
    required this.groupName,
    required this.latencyMs,
    required this.hasActiveSession,
    required this.onTapCard,
    required this.onTapTerminal,
    required this.onLongPress,
  });

  final SshNode node;
  final String? groupName;
  final int? latencyMs;
  final bool hasActiveSession;
  final VoidCallback onTapCard;
  final VoidCallback onTapTerminal;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final online = latencyMs != null || hasActiveSession;
    final jumpCount = node.jumpChain.length;
    final proxyKind = node.proxy?.isConfigured == true ? node.proxy!.kind : null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: InkWell(
                onTap: onTapCard,
                onLongPress: onLongPress,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: online
                                  ? NoklyrTheme.semantic(context).success
                                  : cs.onSurfaceVariant.withValues(alpha: 0.4),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              node.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (node.accessMode != SshAccessMode.direct ||
                              SshService.isPrivateOrOverlayHost(node.host))
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: NoklyrTheme.semantic(context)
                                      .accent
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                switch (node.accessMode) {
                                  SshAccessMode.bastion => 'BASTION',
                                  SshAccessMode.reverseTunnel => 'TUNNEL',
                                  SshAccessMode.direct => 'VPN',
                                },
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 9,
                                ).copyWith(
                                  color: NoklyrTheme.semantic(context).accent,
                                ),
                              ),
                            ),
                          if (node.shareWithMcp)
                            Container(
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: cs.outline),
                              ),
                              child: Text(
                                'MCP',
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 9,
                                ),
                              ),
                            ),
                          Text(
                            latencyMs != null ? '${latencyMs}ms' : '—',
                            style: NoklyrTheme.monoStyle(context, fontSize: 10),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              node.endpointDisplay,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 11),
                            ),
                          ),
                          if (node.tags.isNotEmpty)
                            Text(
                              node.tags.first,
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 10),
                            ),
                        ],
                      ),
                      if (groupName != null ||
                          proxyKind != null ||
                          jumpCount > 0) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (groupName != null)
                              _MiniTag(
                                icon: Icons.folder_outlined,
                                label: groupName!,
                              ),
                            if (proxyKind != null)
                              _MiniTag(
                                icon: Icons.lan_outlined,
                                label: 'proxy ${proxyKind.name}',
                              ),
                            if (jumpCount > 0)
                              _MiniTag(
                                icon: Icons.alt_route,
                                label: context.tr(
                                  'via $jumpCount saut${jumpCount > 1 ? 's' : ''}',
                                  'via $jumpCount hop${jumpCount > 1 ? 's' : ''}',
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            InkWell(
              onTap: onTapTerminal,
              child: Container(
                width: 52,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  border: Border(left: BorderSide(color: cs.outline)),
                ),
                alignment: Alignment.center,
                child: Text(
                  '>_',
                  style: NoklyrTheme.monoStyle(context, fontSize: 13).copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: cs.outline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: cs.onSurfaceVariant),
          const SizedBox(width: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NoklyrTheme.monoStyle(context, fontSize: 9)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}