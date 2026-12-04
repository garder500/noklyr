import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/add_node_view.dart';
import 'package:noklyr/ui/features/nodes/views/node_detail_view.dart';
import 'package:noklyr/ui/features/nodes/views/ssh_terminal_view.dart';

/// SSH Nodes tab: search, tag pills, pinned active sessions, TCP ping refresh,
/// tap card -> Node Cockpit, tap `>_` -> 1-tap SSH Terminal.
class NodesView extends StatelessWidget {
  const NodesView({
    super.key,
    required this.viewModel,
    required this.repository,
    required this.sessionManager,
  });

  final NodesViewModel viewModel;
  final NodesRepository repository;
  final SshSessionManager sessionManager;

  void _openAddNode(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddNodeView(viewModel: viewModel),
      ),
    );
  }

  void _openNodeDetail(BuildContext context, SshNode node) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NodeDetailView(
          nodeId: node.id,
          nodesViewModel: viewModel,
          repository: repository,
          sessionManager: sessionManager,
        ),
      ),
    );
  }

  void _openTerminal(BuildContext context, SshNode node) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SshTerminalView(
          initialNode: node,
          nodesViewModel: viewModel,
          repository: repository,
          sessionManager: sessionManager,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([viewModel, sessionManager]),
      builder: (context, _) {
        final nodes = viewModel.filteredNodes;
        final activeSessions = sessionManager.activeSessions;
        final tags = viewModel.availableTags;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Nodes'),
            actions: [
              IconButton(
                tooltip: 'Ping hosts (TCP)',
                onPressed: viewModel.isPinging ? null : viewModel.pingAllNodes,
                icon: viewModel.isPinging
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
                  onPressed: () => _openAddNode(context),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                  ),
                  child: const Text('+ Node'),
                ),
              ),
            ],
          ),
          body: viewModel.isLoading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : viewModel.allNodes.isEmpty
                  ? NoklyrEmptyState(
                      icon: Icons.terminal_outlined,
                      badge: 'SSH · v0.1',
                      title: 'No SSH nodes yet',
                      subtitle:
                          'Connect VPS, Raspberry Pi, or private Tailscale/WireGuard hosts with Ed25519 keys, agentless metrics, snippets, and multi-session terminal.',
                      actionLabel: '+ Add SSH Node',
                      onAction: () => _openAddNode(context),
                    )
                  : RefreshIndicator(
                      onRefresh: viewModel.pingAllNodes,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          // Search input
                          TextField(
                            onChanged: viewModel.setSearchQuery,
                            style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                .copyWith(color: cs.onSurface),
                            decoration: InputDecoration(
                              hintText: 'Search host, IP, or user...',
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
                                final selected = tag == viewModel.selectedTag;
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
                                  onSelected: (_) =>
                                      viewModel.setSelectedTag(tag),
                                );
                              },
                            ),
                          ),

                          // Pinned Active Sessions strip
                          if (activeSessions.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Text(
                              'ACTIVE SESSIONS (${activeSessions.length})',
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
                                        _openTerminal(context, session.node),
                                    onDeleted: () => sessionManager
                                        .closeSession(session.node.id),
                                  );
                                },
                              ),
                            ),
                          ],

                          const SizedBox(height: 14),

                          // Nodes list
                          if (nodes.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 32),
                              child: Center(
                                child: Text(
                                  'No nodes match this filter.',
                                  style: NoklyrTheme.monoStyle(context),
                                ),
                              ),
                            ),
                          for (final node in nodes) ...[
                            _NodeCard(
                              node: node,
                              latencyMs: viewModel.latencyFor(node.id),
                              hasActiveSession:
                                  sessionManager.hasSession(node.id),
                              onTapCard: () => _openNodeDetail(context, node),
                              onTapTerminal: () =>
                                  _openTerminal(context, node),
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

class _NodeCard extends StatelessWidget {
  const _NodeCard({
    required this.node,
    required this.latencyMs,
    required this.hasActiveSession,
    required this.onTapCard,
    required this.onTapTerminal,
  });

  final SshNode node;
  final int? latencyMs;
  final bool hasActiveSession;
  final VoidCallback onTapCard;
  final VoidCallback onTapTerminal;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final online = latencyMs != null || hasActiveSession;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: InkWell(
                onTap: onTapCard,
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
