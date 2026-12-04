import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';

/// Manage external Streamable HTTP MCP servers connected directly from Noklyr mobile.
class ExternalMcpServersView extends StatefulWidget {
  const ExternalMcpServersView({
    super.key,
    required this.viewModel,
  });

  final AgentViewModel viewModel;

  @override
  State<ExternalMcpServersView> createState() => _ExternalMcpServersViewState();
}

class _ExternalMcpServersViewState extends State<ExternalMcpServersView> {
  String? _syncingServerId;

  Future<void> _showAddServerDialog() async {
    final labelCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final authCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add External MCP Server'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: labelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Label',
                  hintText: 'noklyr-vps / github-mcp',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: urlCtrl,
                style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'Streamable HTTP MCP URL',
                  hintText: 'http://100.64.0.12:8786/mcp',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: authCtrl,
                obscureText: true,
                style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'Bearer Token or Header: Value (optional)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (labelCtrl.text.trim().isEmpty ||
                  urlCtrl.text.trim().isEmpty) {
                return;
              }
              await widget.viewModel.addExternalMcpServer(
                label: labelCtrl.text.trim(),
                url: urlCtrl.text.trim(),
                authHeader: authCtrl.text.trim(),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _syncTools(ExternalMcpServer server) async {
    setState(() => _syncingServerId = server.id);
    try {
      final count = await widget.viewModel.syncExternalMcpServerTools(server);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cached $count tool(s) from ${server.label}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Discovery failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _syncingServerId = null);
    }
  }

  int _cachedCount(ExternalMcpServer server) {
    try {
      final list = jsonDecode(server.cachedToolsJson);
      return list is List ? list.length : 0;
    } catch (_) {
      return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('External MCP Servers'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _showAddServerDialog,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size.zero,
              ),
              child: const Text('+ MCP'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: widget.viewModel,
        builder: (context, _) {
          final servers = widget.viewModel.mcpServers;
          if (servers.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No external MCP servers configured.\nConnect any Streamable HTTP MCP endpoint directly from Noklyr.',
                  textAlign: TextAlign.center,
                  style: NoklyrTheme.monoStyle(context, fontSize: 12),
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: servers.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final s = servers[index];
              final count = _cachedCount(s);
              final policyColor = switch (s.defaultPolicy) {
                ToolPolicy.auto => const Color(0xFF4ADE80),
                ToolPolicy.confirm => const Color(0xFFFBBF24),
                ToolPolicy.deny => const Color(0xFFF87171),
              };

              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              s.label,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          InkWell(
                            onTap: () =>
                                widget.viewModel.cycleExternalMcpPolicy(s),
                            child: Text(
                              '${s.defaultPolicy.label} ↻',
                              style: NoklyrTheme.monoStyle(context, fontSize: 11)
                                  .copyWith(
                                color: policyColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.url,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            '$count cached tool(s)',
                            style: NoklyrTheme.monoStyle(context, fontSize: 10)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                          const Spacer(),
                          OutlinedButton(
                            onPressed: _syncingServerId == s.id
                                ? null
                                : () => _syncTools(s),
                            child: Text(
                              _syncingServerId == s.id
                                  ? 'Syncing...'
                                  : 'Discover Tools',
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () =>
                                widget.viewModel.deleteExternalMcpServer(s.id),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
        ),
      ),
    );
  }
}
