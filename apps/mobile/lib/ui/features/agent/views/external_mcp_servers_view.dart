import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/external_mcp_client.dart';
import 'package:noklyr/data/services/mcp_oauth_models.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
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
        SnackBar(
          content: Text(
            context.tr(
              '$count outil(s) mis en cache depuis ${server.label}',
              '$count tool(s) cached from ${server.label}',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Échec de détection : $e', 'Discovery failed: $e'),
          ),
        ),
      );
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

  /// Libelles localises du cycle de politique (le model garde ses noms techniques).
  String _policyLabel(BuildContext context, ToolPolicy policy) =>
      switch (policy) {
        ToolPolicy.auto => 'AUTO',
        ToolPolicy.confirm => context.tr('CONFIRMER', 'CONFIRM'),
        ToolPolicy.deny => context.tr('REFUSER', 'DENY'),
      };

  String _authSummary(BuildContext context, ExternalMcpServer server) {
    final oauthState = mcpOAuthStateOf(
      server,
      transientRefreshFailed:
          widget.viewModel.isMcpOAuthTransientlyFailed(server.id),
    );
    if (oauthState != null) {
      return mcpOAuthStateLabel(oauthState, context: context);
    }
    final headers = ExternalMcpClient.parseStoredHeaders(server.authHeader);
    if (headers.isEmpty) {
      return context.tr('Aucune authentification', 'No authentication');
    }
    if (headers.length == 1 &&
        headers.keys.first.toLowerCase() == 'authorization') {
      return 'Bearer';
    }
    return context.tr(
      '${headers.length} en-tete(s)',
      '${headers.length} header(s)',
    );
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
      final target = updated ?? server;
      if (_cachedToolNames(target).isEmpty) {
        try {
          await widget.viewModel.syncExternalMcpServerTools(target);
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              '${updated?.label ?? server.label} est connecté en OAuth.',
              '${updated?.label ?? server.label} connected via OAuth.',
            ),
          ),
        ),
      );
    } on McpOAuthException catch (e) {
      if (mounted) setState(() => _error = 'OAuth ${e.code} : ${e.message}');
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = context.tr(
            'Connexion OAuth impossible : $e',
            'OAuth sign-in failed: $e',
          ),
        );
      }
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
                ? context.tr(
                    'Jeton OAuth de ${server.label} renouvelé.',
                    'OAuth token for ${server.label} refreshed.',
                  )
                : context.tr(
                    'Impossible de renouveler sans reconnexion.',
                    'Unable to refresh without reconnecting.',
                  ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = context.tr(
            'Refresh OAuth impossible : $e',
            'OAuth refresh failed: $e',
          ),
        );
      }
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
      if (mounted) {
        setState(
          () => _error = context.tr(
            'Déconnexion OAuth impossible : $e',
            'OAuth disconnect failed: $e',
          ),
        );
      }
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
        title: Text(context.l10n.mcpTitle),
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
                          title: context.tr(
                            'Aucun serveur MCP externe',
                            'No external MCP servers',
                          ),
                          subtitle: context.tr(
                            'Connectez tout endpoint MCP distant ou local avec authentification optionnelle, en-têtes personnalisés ou import JSON Claude / Antigravity.',
                            'Connect any remote or local MCP endpoint with optional auth, custom headers, or Claude / Antigravity JSON paste.',
                          ),
                          actionLabel: context.l10n.mcpAddServer,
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
                                              '${_policyLabel(context, s.defaultPolicy)} ↻',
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
                                              _authSummary(context, s),
                                              style:
                                                  NoklyrTheme.monoStyle(
                                                    context,
                                                    fontSize: 10,
                                                  ).copyWith(
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                            ),
                                          Text(
                                            context.tr(
                                              '${toolNames.length} outil(s)',
                                              '${toolNames.length} tool(s)',
                                            ),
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
                                                    ? context.tr(
                                                        'Synchronisation…',
                                                        'Syncing...',
                                                      )
                                                    : context.tr(
                                                        'Decouvrir les outils',
                                                        'Discover tools',
                                                      ),
                                              ),
                                            ),
                                            if (oauthState ==
                                                McpOAuthState.refreshable)
                                              FilledButton(
                                                onPressed: _oauthServerId == s.id
                                                    ? null
                                                    : () => _refreshToken(s),
                                                child: Text(
                                                  context.tr(
                                                    'Rafraîchir',
                                                    'Refresh',
                                                  ),
                                                ),
                                              ),
                                            if (oauthState != null)
                                              OutlinedButton(
                                                onPressed: _oauthServerId == s.id
                                                    ? null
                                                    : () => _reconnect(s),
                                                child: Text(
                                                  _oauthServerId == s.id
                                                      ? context.tr(
                                                          'Connexion…',
                                                          'Connecting…',
                                                        )
                                                      : context.tr(
                                                          'Se reconnecter',
                                                          'Reconnect',
                                                        ),
                                                ),
                                              ),
                                            if (oauthState != null &&
                                                s.oauth != null)
                                              TextButton(
                                                onPressed: _oauthServerId == s.id
                                                    ? null
                                                    : () => _disconnect(s),
                                                child: Text(
                                                  context.tr(
                                                    'Déconnecter',
                                                    'Disconnect',
                                                  ),
                                                ),
                                              ),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  s.enabled
                                                      ? context.tr(
                                                          'Actif',
                                                          'Active',
                                                        )
                                                      : context.tr(
                                                          'Désactivé',
                                                          'Disabled',
                                                        ),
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
                                                  tooltip: context.tr(
                                                    'Modifier le serveur & les en-têtes',
                                                    'Edit server & headers',
                                                  ),
                                                  icon: const Icon(
                                                    Icons.edit_outlined,
                                                    size: 18,
                                                  ),
                                                  onPressed: () =>
                                                      _openAddOrEdit(s),
                                                ),
                                                IconButton(
                                                  tooltip: context.tr(
                                                    'Supprimer le serveur',
                                                    'Delete server',
                                                  ),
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
