import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/mcp_oauth_models.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_external_mcp_view.dart';
import 'package:noklyr/ui/features/agent/views/mcp_oauth_login_view.dart';
import 'package:noklyr/ui/features/agent/views/mcp_oauth_status_card.dart';

/// Manage external Streamable HTTP MCP servers connected directly from Noklyr mobile.
class ExternalMcpServersView extends StatefulWidget {
  const ExternalMcpServersView({super.key, required this.viewModel});

  final AgentViewModel viewModel;

  @override
  State<ExternalMcpServersView> createState() => _ExternalMcpServersViewState();
}

class _ExternalMcpServersViewState extends State<ExternalMcpServersView> {
  String? _syncingServerId;
  String? _oauthServerId;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(widget.viewModel.refreshExpiringMcpTokens());
  }

  void _openAddOrEdit([ExternalMcpServer? existing]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            AddExternalMcpView(viewModel: widget.viewModel, existing: existing),
      ),
    );
  }

  Future<void> _syncTools(ExternalMcpServer server) async {
    setState(() => _syncingServerId = server.id);
    try {
      final count = await widget.viewModel.syncExternalMcpServerTools(server);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$count outil(s) mis en cache depuis ${server.label}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Discovery failed: $e')));
    } finally {
      if (mounted) setState(() => _syncingServerId = null);
    }
  }

  List<String> _cachedToolNames(ExternalMcpServer server) {
    try {
      final list = jsonDecode(server.cachedToolsJson);
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((t) => t['name']?.toString() ?? '')
          .where((n) => n.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Libelles FR du cycle de politique (le model garde ses noms techniques).
  String _policyLabel(ToolPolicy policy) => switch (policy) {
    ToolPolicy.auto => 'AUTO',
    ToolPolicy.confirm => 'CONFIRMER',
    ToolPolicy.deny => 'REFUSER',
  };

  String _authSummary(ExternalMcpServer server) {
    final oauthState = mcpOAuthStateOf(
      server,
      transientRefreshFailed:
          widget.viewModel.isMcpOAuthTransientlyFailed(server.id),
    );
    if (oauthState != null) return mcpOAuthStateLabel(oauthState);
    final headers = ExternalMcpClient.parseStoredHeaders(server.authHeader);
    if (headers.isEmpty) return 'Aucune authentification';
    if (headers.length == 1 &&
        headers.keys.first.toLowerCase() == 'authorization') {
      return 'Bearer';
    }
    return '${headers.length} en-tete(s)';
  }

  /// Re-runs the OAuth flow for an already saved server.
  Future<void> _reconnect(ExternalMcpServer server) async {
    if (_oauthServerId != null) return;
    setState(() {
      _oauthServerId = server.id;
      _error = null;
    });
    try {
      final request = await widget.viewModel.beginMcpOAuth(server);
      if (!mounted) return;
      final redirect = await McpOAuthLoginView.show(
        context,
        request.authorizeUrl,
      );
      if (redirect == null) return;
      final updated = await widget.viewModel.completeMcpOAuth(
        server,
        request,
        redirect,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${updated?.label ?? server.label} est connecté en OAuth.',
          ),
        ),
      );
    } on McpOAuthException catch (e) {
      if (mounted) setState(() => _error = 'OAuth ${e.code} : ${e.message}');
    } catch (e) {
      if (mounted) setState(() => _error = 'Connexion OAuth impossible : $e');
    } finally {
      if (mounted) setState(() => _oauthServerId = null);
    }
  }

  Future<void> _refreshToken(ExternalMcpServer server) async {
    if (_oauthServerId != null) return;
    setState(() {
      _oauthServerId = server.id;
      _error = null;
    });
    try {
      final ok = await widget.viewModel.refreshMcpOAuth(server);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Jeton OAuth de ${server.label} renouvelé.'
                : 'Impossible de renouveler sans reconnexion.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Refresh OAuth impossible : $e');
    } finally {
      if (mounted) setState(() => _oauthServerId = null);
    }
  }

  Future<void> _disconnect(ExternalMcpServer server) async {
    if (_oauthServerId != null) return;
    setState(() {
      _oauthServerId = server.id;
      _error = null;
    });
    try {
      await widget.viewModel.disconnectMcpOAuth(server.id);
    } catch (e) {
      if (mounted) setState(() => _error = 'Déconnexion OAuth impossible : $e');
    } finally {
      if (mounted) setState(() => _oauthServerId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: const Text('Serveurs MCP externes'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: () => _openAddOrEdit(),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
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
            return Column(
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: NoklyrErrorBanner(
                      message: _error!,
                      onDismiss: () => setState(() => _error = null),
                    ),
                  ),
                Expanded(
                  child: servers.isEmpty
                      ? NoklyrEmptyState(
                          icon: Icons.extension_outlined,
                          badge: 'Streamable HTTP · Auto-Detect',
                          title: 'No external MCP servers',
                          subtitle: 'Connect any remote or local MCP endpoint with optional auth, custom headers, or Claude / Antigravity JSON paste.',
                          actionLabel: '+ Add MCP Server',
                          onAction: () => _openAddOrEdit(),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                          itemCount: servers.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final s = servers[index];
                            final toolNames = _cachedToolNames(s);
                            final oauthState = mcpOAuthStateOf(
                              s,
                              transientRefreshFailed: widget.viewModel
                                  .isMcpOAuthTransientlyFailed(s.id),
                            );
                            final policyColor = switch (s.defaultPolicy) {
                              ToolPolicy.auto => sem.success,
                              ToolPolicy.confirm => sem.warning,
                              ToolPolicy.deny => sem.danger,
                            };

                            return Card(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => _openAddOrEdit(s),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              s.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ),
                                          InkWell(
                                            onTap: () => widget.viewModel
                                                .cycleExternalMcpPolicy(s),
                                            child: Text(
                                              '${_policyLabel(s.defaultPolicy)} ↻',
                                              style:
                                                  NoklyrTheme.monoStyle(
                                                    context,
                                                    fontSize: 11,
                                                  ).copyWith(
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
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NoklyrTheme.monoStyle(
                                          context,
                                          fontSize: 11,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          if (oauthState != null)
                                            McpOAuthStateChip(state: oauthState)
                                          else
                                            Text(
                                              _authSummary(s),
                                              style:
                                                  NoklyrTheme.monoStyle(
                                                    context,
                                                    fontSize: 10,
                                                  ).copyWith(
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                            ),
                                          Text(
                                            '${toolNames.length} outil(s)',
                                            style:
                                                NoklyrTheme.monoStyle(
                                                  context,
                                                  fontSize: 10,
                                                ).copyWith(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                          ),
                                        ],
                                      ),
                                      if (toolNames.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: toolNames.take(6).map((t) {
                                            return Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color:
                                                    cs.surfaceContainerHighest,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                border: Border.all(
                                                  color: cs.outline,
                                                ),
                                              ),
                                              child: Text(
                                                t,
                                                style: NoklyrTheme.monoStyle(
                                                  context,
                                                  fontSize: 10,
                                                ).copyWith(color: cs.onSurface),
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      ],
                                      const SizedBox(height: 10),
                                      // Wrap, not Row: the action line (button + label +
                                      // switch + two icons) is ~38 px too wide on a 360 dp
                                      // phone and painted the overflow stripe on the card.
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          OutlinedButton(
                                            onPressed: _syncingServerId == s.id
                                                ? null
                                                : () => _syncTools(s),
                                            child: Text(
                                              _syncingServerId == s.id
                                                  ? 'Syncing...'
                                                  : 'Decouvrir les outils',
                                            ),
                                          ),
                                          if (oauthState ==
                                              McpOAuthState.refreshable)
                                            FilledButton(
                                              onPressed: _oauthServerId == s.id
                                                  ? null
                                                  : () => _refreshToken(s),
                                              child: const Text('Rafraîchir'),
                                            ),
                                          if (oauthState != null)
                                            OutlinedButton(
                                              onPressed: _oauthServerId == s.id
                                                  ? null
                                                  : () => _reconnect(s),
                                              child: Text(
                                                _oauthServerId == s.id
                                                    ? 'Connexion…'
                                                    : 'Se reconnecter',
                                              ),
                                            ),
                                          if (oauthState != null &&
                                              s.oauth != null)
                                            TextButton(
                                              onPressed: _oauthServerId == s.id
                                                  ? null
                                                  : () => _disconnect(s),
                                              child: const Text('Déconnecter'),
                                            ),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                s.enabled
                                                    ? 'Active'
                                                    : 'Disabled',
                                                style:
                                                    NoklyrTheme.monoStyle(
                                                      context,
                                                      fontSize: 10,
                                                    ).copyWith(
                                                      color:
                                                          cs.onSurfaceVariant,
                                                    ),
                                              ),
                                              Switch(
                                                value: s.enabled,
                                                onChanged: (v) => widget
                                                    .viewModel
                                                    .setMcpEnabled(s, v),
                                              ),
                                              IconButton(
                                                tooltip:
                                                    'Edit server & headers',
                                                icon: const Icon(
                                                  Icons.edit_outlined,
                                                  size: 18,
                                                ),
                                                onPressed: () =>
                                                    _openAddOrEdit(s),
                                              ),
                                              IconButton(
                                                tooltip: 'Delete server',
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 18,
                                                ),
                                                onPressed: () => widget
                                                    .viewModel
                                                    .deleteExternalMcpServer(
                                                      s.id,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
