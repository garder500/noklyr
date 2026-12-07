import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/l10n_labels.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/add_node_view.dart';
import 'package:noklyr/ui/features/nodes/views/ssh_terminal_view.dart';
import 'package:noklyr/ui/features/nodes/views/tofu_dialog.dart';
import 'package:noklyr/ui/features/nodes/widgets/node_metrics_dashboard.dart';

/// Server Cockpit view ("Fiche Nœud") with agentless metrics, one-shot snippets,
/// inline `+ Snippet` creator, MCP opt-in policies, and TOFU host key info.
class NodeDetailView extends StatefulWidget {
  const NodeDetailView({
    super.key,
    required this.nodeId,
    required this.nodesViewModel,
    required this.repository,
    required this.sessionManager,
    this.sshService = const SshService(),
  });

  final String nodeId;
  final NodesViewModel nodesViewModel;
  final NodesRepository repository;
  final SshSessionManager sessionManager;
  final SshService sshService;

  @override
  State<NodeDetailView> createState() => _NodeDetailViewState();
}

class _NodeDetailViewState extends State<NodeDetailView> {
  List<SshSnippet> _snippets = const [];
  final List<NodeMetrics> _metricsHistory = <NodeMetrics>[];
  bool _probing = false;
  bool _livePolling = false;
  Timer? _liveTimer;
  String? _probeError;

  NodeMetrics? get _latestMetrics =>
      _metricsHistory.isEmpty ? null : _metricsHistory.last;

  bool _showAddSnippet = false;
  final _snipNameCtrl = TextEditingController();
  final _snipCmdCtrl = TextEditingController();
  bool _snipGlobal = false;
  bool _snipConfirm = false;

  SshSnippet? _pendingRiskSnippet;
  bool _runningSnippet = false;
  SnippetExecutionResult? _lastResult;
  String? _snippetError;

  /// Configuration héritée du groupe (proxy, chaîne, TERM…) affichée en
  /// lecture seule, avec la mention « hérité de [groupe] ».
  SshNode? _effectiveNode;
  SshGroup? _inheritedGroup;
  String? _inheritanceGroupId;

  SshNode? get _node {
    for (final n in widget.nodesViewModel.allNodes) {
      if (n.id == widget.nodeId) return n;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadSnippets();
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    _snipNameCtrl.dispose();
    _snipCmdCtrl.dispose();
    super.dispose();
  }

  void _toggleLivePolling() {
    if (_livePolling) {
      _stopLivePolling();
      return;
    }
    setState(() => _livePolling = true);
    if (!_probing) {
      _probeMetrics();
    }
    _liveTimer?.cancel();
    _liveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_probing && mounted) {
        _probeMetrics();
      }
    });
  }

  void _stopLivePolling() {
    _liveTimer?.cancel();
    _liveTimer = null;
    if (mounted && _livePolling) {
      setState(() => _livePolling = false);
    }
  }

  /// Résout la configuration effective (défauts du groupe, « plus proche
  /// gagne ») une seule fois par groupe. Un cycle ne casse pas la fiche : on
  /// retombe sur les valeurs brutes du nœud.
  void _scheduleInheritance(SshNode node) {
    if (_inheritanceGroupId == node.groupId) return;
    _inheritanceGroupId = node.groupId;
    if (node.groupId == null) {
      _effectiveNode = node;
      _inheritedGroup = null;
      return;
    }
    () async {
      try {
        final effective = await widget.repository.resolveEffectiveNode(node);
        final group = await widget.repository.getGroup(node.groupId!);
        if (!mounted) return;
        setState(() {
          _effectiveNode = effective;
          _inheritedGroup = group;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _effectiveNode = node;
          _inheritedGroup = null;
        });
      }
    }();
  }

  SshNode _effective(SshNode node) => _effectiveNode ?? node;

  String _chainLabel(BuildContext context, SshNode node) {
    final chain = _effective(node).jumpChain;
    if (chain.isEmpty) {
      return context.tr(
        'Aucune (connexion directe)',
        'None (direct connection)',
      );
    }
    final byId = {for (final n in widget.nodesViewModel.allNodes) n.id: n};
    return [
      for (var i = 0; i < chain.length; i++)
        '${i + 1}. ${byId[chain[i]]?.label ?? chain[i]}',
    ].join('  →  ');
  }

  String _proxyLabel(BuildContext context, SshNode node) {
    final proxy = _effective(node).proxy;
    if (proxy == null || !proxy.isConfigured) {
      return context.tr('Aucun', 'None');
    }
    final auth = proxy.username == null || proxy.username!.isEmpty
        ? ''
        : ' · ${proxy.username}';
    return '${proxy.kind.label} ${proxy.host}:${proxy.effectivePort}$auth';
  }

  Future<void> _loadSnippets() async {
    final list = await widget.repository.listSnippetsForNode(widget.nodeId);
    if (mounted) setState(() => _snippets = list);
  }

  Future<void> _probeMetrics({
    String? trustFingerprint,
    String? jumpTrustFingerprint,
  }) async {
    final node = _node;
    if (node == null || _probing) return;
    final notTrustedMsg = context.tr(
      'Clé hôte non approuvée.',
      'Host key not trusted.',
    );
    final mismatchMsg = context.tr(
      'Bloqué : empreinte SSH incompatible.',
      'Blocked: host key mismatch.',
    );
    setState(() {
      _probing = true;
      _probeError = null;
    });
    try {
      final ctx = await widget.repository.resolveConnectionContext(node);
      final metrics = await widget.sshService.fetchAgentlessMetrics(
        ctx.node,
        key: ctx.key,
        trustFingerprint: trustFingerprint,
        jumpNode: ctx.jumpNode,
        jumpKey: ctx.jumpKey,
        jumpTrustFingerprint: jumpTrustFingerprint,
      );
      if (jumpTrustFingerprint != null &&
          ctx.jumpNode != null &&
          jumpTrustFingerprint != ctx.jumpNode!.hostKeyFingerprint) {
        await widget.nodesViewModel.updateNode(
          ctx.jumpNode!.copyWith(hostKeyFingerprint: jumpTrustFingerprint),
        );
      }
      if (trustFingerprint != null && trustFingerprint != node.hostKeyFingerprint) {
        await widget.nodesViewModel
            .updateNode(node.copyWith(hostKeyFingerprint: trustFingerprint));
      }
      if (mounted) {
        setState(() {
          _metricsHistory.add(metrics);
          if (_metricsHistory.length > 24) {
            _metricsHistory.removeAt(0);
          }
        });
      }
    } on HostKeyFirstSeenException catch (e) {
      if (!mounted) return;
      final ok = await showTofuFirstSeenDialog(context, e);
      if (ok && mounted) {
        setState(() => _probing = false);
        await _probeMetrics(
          trustFingerprint: e.isJumpHost ? trustFingerprint : e.fingerprint,
          jumpTrustFingerprint:
              e.isJumpHost ? e.fingerprint : jumpTrustFingerprint,
        );
        return;
      }
      _stopLivePolling();
      setState(() => _probeError = notTrustedMsg);
    } on HostKeyMismatchException catch (e) {
      if (!mounted) return;
      final ok = await showTofuMismatchDialog(context, e);
      if (ok && mounted) {
        setState(() => _probing = false);
        await _probeMetrics(
          trustFingerprint:
              e.isJumpHost ? trustFingerprint : e.actualFingerprint,
          jumpTrustFingerprint:
              e.isJumpHost ? e.actualFingerprint : jumpTrustFingerprint,
        );
        return;
      }
      _stopLivePolling();
      setState(() => _probeError = mismatchMsg);
    } catch (e) {
      _stopLivePolling();
      if (mounted) setState(() => _probeError = e.toString());
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  Future<void> _addSnippet() async {
    final name = _snipNameCtrl.text.trim();
    final cmd = _snipCmdCtrl.text.trim();
    if (name.isEmpty || cmd.isEmpty) return;

    await widget.repository.createSnippet(
      nodeId: _snipGlobal ? null : widget.nodeId,
      name: name,
      command: cmd,
      confirmBeforeRun: _snipConfirm,
    );

    _snipNameCtrl.clear();
    _snipCmdCtrl.clear();
    setState(() {
      _showAddSnippet = false;
      _snipGlobal = false;
      _snipConfirm = false;
    });
    await _loadSnippets();
  }

  Future<void> _runSnippet(
    SshSnippet snippet, {
    bool confirmed = false,
    String? trustFingerprint,
    String? jumpTrustFingerprint,
  }) async {
    final node = _node;
    if (node == null) return;
    final notTrustedMsg = context.tr(
      'Clé hôte non approuvée.',
      'Host key not trusted.',
    );
    final mismatchMsg = context.tr(
      'Bloqué : empreinte SSH incompatible.',
      'Blocked: host key mismatch.',
    );

    if (snippet.confirmBeforeRun && !confirmed) {
      setState(() => _pendingRiskSnippet = snippet);
      return;
    }

    setState(() {
      _pendingRiskSnippet = null;
      _runningSnippet = true;
      _snippetError = null;
    });

    try {
      final ctx = await widget.repository.resolveConnectionContext(node);
      final res = await widget.sshService.execOneShot(
        ctx.node,
        snippet.command,
        key: ctx.key,
        trustFingerprint: trustFingerprint,
        jumpNode: ctx.jumpNode,
        jumpKey: ctx.jumpKey,
        jumpTrustFingerprint: jumpTrustFingerprint,
      );
      if (jumpTrustFingerprint != null &&
          ctx.jumpNode != null &&
          jumpTrustFingerprint != ctx.jumpNode!.hostKeyFingerprint) {
        await widget.nodesViewModel.updateNode(
          ctx.jumpNode!.copyWith(hostKeyFingerprint: jumpTrustFingerprint),
        );
      }
      if (trustFingerprint != null && trustFingerprint != node.hostKeyFingerprint) {
        await widget.nodesViewModel
            .updateNode(node.copyWith(hostKeyFingerprint: trustFingerprint));
      }
      if (mounted) setState(() => _lastResult = res);
    } on HostKeyFirstSeenException catch (e) {
      if (!mounted) return;
      final ok = await showTofuFirstSeenDialog(context, e);
      if (ok && mounted) {
        await _runSnippet(
          snippet,
          confirmed: true,
          trustFingerprint: e.isJumpHost ? trustFingerprint : e.fingerprint,
          jumpTrustFingerprint:
              e.isJumpHost ? e.fingerprint : jumpTrustFingerprint,
        );
        return;
      }
      setState(() => _snippetError = notTrustedMsg);
    } on HostKeyMismatchException catch (e) {
      if (!mounted) return;
      final ok = await showTofuMismatchDialog(context, e);
      if (ok && mounted) {
        await _runSnippet(
          snippet,
          confirmed: true,
          trustFingerprint:
              e.isJumpHost ? trustFingerprint : e.actualFingerprint,
          jumpTrustFingerprint:
              e.isJumpHost ? e.actualFingerprint : jumpTrustFingerprint,
        );
        return;
      }
      setState(() => _snippetError = mismatchMsg);
    } catch (e) {
      if (mounted) setState(() => _snippetError = e.toString());
    } finally {
      if (mounted) setState(() => _runningSnippet = false);
    }
  }

  void _openTerminal(SshNode node) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SshTerminalView(
          initialNode: node,
          nodesViewModel: widget.nodesViewModel,
          repository: widget.repository,
          sessionManager: widget.sessionManager,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.nodesViewModel,
      builder: (context, _) {
        final node = _node;
        if (node == null) {
          return Scaffold(
            appBar: AppBar(title: Text(context.tr('Nœud', 'Node'))),
            body: SafeArea(
              top: false,
              child: Center(
                child: Text(
                  context.tr('Nœud introuvable', 'Node not found'),
                ),
              ),
            ),
          );
        }

        _scheduleInheritance(node);

        final latency = widget.nodesViewModel.latencyFor(node.id);

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node.label,
                  style: NoklyrTheme.monoStyle(context, fontSize: 15)
                      .copyWith(color: cs.onSurface, fontWeight: FontWeight.w600),
                ),
                Text(
                  '${node.endpointDisplay}${latency != null ? ' · ${latency}ms' : ''}',
                  style: NoklyrTheme.monoStyle(context, fontSize: 11),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: context.tr('Modifier le nœud', 'Edit node'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AddNodeView(
                        viewModel: widget.nodesViewModel,
                        initialNode: node,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                tooltip: context.tr('Supprimer le nœud', 'Delete node'),
                onPressed: () async {
                  await widget.sessionManager.closeSession(node.id);
                  await widget.nodesViewModel.deleteNode(node.id);
                  if (context.mounted) Navigator.of(context).pop();
                },
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
              // Primary CTAs
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                      onPressed: () => _openTerminal(node),
                      icon: const Icon(Icons.terminal, size: 18),
                      label: Text(
                        context.tr('Ouvrir le terminal', 'Open Terminal'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _probing ? null : () => _probeMetrics(),
                      child: _probing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(context.tr('Sonder', 'Probe')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Visual Agentless Telemetry Charts
              NodeMetricsDashboard(
                latest: _latestMetrics,
                history: _metricsHistory,
                isProbing: _probing,
                isLive: _livePolling,
                error: _probeError,
                onProbe: () => _probeMetrics(),
                onToggleLive: _toggleLivePolling,
              ),
              const SizedBox(height: 20),

              // One-Shot Snippets
              Row(
                children: [
                  Text(
                    context.tr(
                      'SNIPPETS (EXÉCUTION RAPIDE)',
                      'SNIPPETS (ONE-SHOT)',
                    ),
                    style: NoklyrTheme.monoStyle(context, fontSize: 10),
                  ),
                  const Spacer(),
                  OutlinedButton(
                    onPressed: () =>
                        setState(() => _showAddSnippet = !_showAddSnippet),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      _showAddSnippet
                          ? context.l10n.actionClose
                          : '+ Snippet',
                      style: NoklyrTheme.monoStyle(context, fontSize: 11)
                          .copyWith(color: cs.onSurface),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              if (_showAddSnippet) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _snipNameCtrl,
                          decoration: InputDecoration(
                            labelText: context.tr('Nom', 'Name'),
                            hintText: 'Logs Caddy',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _snipCmdCtrl,
                          style: NoklyrTheme.monoStyle(context, fontSize: 12)
                              .copyWith(color: cs.onSurface),
                          decoration: InputDecoration(
                            labelText: context.tr('Commande', 'Command'),
                            hintText: 'journalctl -u caddy -n 20',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilterChip(
                              label: Text(context.tr('Global', 'Global')),
                              selected: _snipGlobal,
                              onSelected: (v) =>
                                  setState(() => _snipGlobal = v),
                            ),
                            FilterChip(
                              label: Text(
                                context.tr(
                                  'Confirmer avant exécution',
                                  'Confirm before run',
                                ),
                              ),
                              selected: _snipConfirm,
                              onSelected: (v) =>
                                  setState(() => _snipConfirm = v),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _addSnippet,
                            child: Text(
                              context.tr('Ajouter le snippet', 'Add Snippet'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],

              Card(
                child: Column(
                  children: [
                    if (_snippets.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          context.tr(
                            'Aucun snippet pour le moment.',
                            'No snippets yet.',
                          ),
                        ),
                      ),
                    for (var i = 0; i < _snippets.length; i++) ...[
                      if (i > 0) const Divider(),
                      ListTile(
                        dense: true,
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                _snippets[i].name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (_snippets[i].isGlobal) ...[
                              const SizedBox(width: 6),
                              _TagPill(label: context.tr('GLOBAL', 'GLOBAL')),
                            ],
                            if (_snippets[i].confirmBeforeRun) ...[
                              const SizedBox(width: 6),
                              _TagPill(
                                label: context.tr('CONFIRMER', 'CONFIRM'),
                                color: NoklyrTheme.semantic(context).warning,
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          _snippets[i].command,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NoklyrTheme.monoStyle(context, fontSize: 11),
                        ),
                        trailing: IconButton(
                          tooltip: context.tr(
                            'Exécuter le snippet',
                            'Run snippet',
                          ),
                          onPressed: _runningSnippet
                              ? null
                              : () => _runSnippet(_snippets[i]),
                          icon: const Icon(Icons.play_arrow_outlined, size: 20),
                        ),
                        onTap: _runningSnippet
                            ? null
                            : () => _runSnippet(_snippets[i]),
                        onLongPress: () async {
                          await widget.repository
                              .deleteSnippet(_snippets[i].id);
                          await _loadSnippets();
                        },
                      ),
                    ],
                  ],
                ),
              ),

              if (_pendingRiskSnippet != null) ...[
                const SizedBox(height: 10),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr(
                            'Confirmer l’exécution sensible ?',
                            'Confirm sensitive execution?',
                          ),
                          style: NoklyrTheme.monoStyle(context, fontSize: 11)
                              .copyWith(
                                color: NoklyrTheme.semantic(context).warning,
                              ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _pendingRiskSnippet!.command,
                          style: NoklyrTheme.monoStyle(context, fontSize: 11)
                              .copyWith(color: cs.onSurface),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () =>
                                    setState(() => _pendingRiskSnippet = null),
                                child: Text(context.l10n.actionCancel),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton(
                                onPressed: () => _runSnippet(
                                  _pendingRiskSnippet!,
                                  confirmed: true,
                                ),
                                child: Text(context.tr('Exécuter', 'Execute')),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              if (_snippetError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _snippetError!,
                  style: NoklyrTheme.monoStyle(context, fontSize: 11)
                      .copyWith(color: cs.error),
                ),
              ],

              if (_lastResult != null) ...[
                const SizedBox(height: 10),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '\$ ${_lastResult!.command}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 11,
                                ).copyWith(color: cs.onSurface),
                              ),
                            ),
                            Text(
                              context.tr(
                                'sortie ${_lastResult!.exitCode}',
                                'exit ${_lastResult!.exitCode}',
                              ),
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 10,
                              ).copyWith(
                                color: _lastResult!.exitCode == 0
                                    ? NoklyrTheme.semantic(context).success
                                    : cs.error,
                              ),
                            ),
                            IconButton(
                              tooltip: context.tr(
                                'Copier la sortie',
                                'Copy output',
                              ),
                              icon: const Icon(Icons.copy, size: 16),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(
                                    text: _lastResult!.combinedOutput,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: SelectableText(
                            _lastResult!.combinedOutput,
                            style: NoklyrTheme.monoStyle(context, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 20),

              // Agent Access (MCP) Section
              Text(
                context.tr(
                  'ACCÈS AGENT (NOKLYR-MCP)',
                  'AGENT ACCESS (NOKLYR-MCP)',
                ),
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: Text(
                        context.tr(
                          'Partager avec noklyr-mcp',
                          'Share with noklyr-mcp',
                        ),
                      ),
                      subtitle: Text(
                        context.tr(
                          'Opt-in · synchro E2E via X25519 (v0.2)',
                          'Opt-in · E2E synced via X25519 (v0.2)',
                        ),
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      ),
                      value: node.shareWithMcp,
                      onChanged: (v) => widget.nodesViewModel
                          .updateNode(node.copyWith(shareWithMcp: v)),
                    ),
                    if (node.shareWithMcp) ...[
                      const Divider(),
                      ListTile(
                        dense: true,
                        title: Text(
                          'ssh.exec_readonly',
                          style: NoklyrTheme.monoStyle(context, fontSize: 12)
                              .copyWith(color: cs.onSurface),
                        ),
                        trailing: _PolicyBadge(policy: node.mcpReadonlyPolicy),
                        onTap: () => widget.nodesViewModel.updateNode(
                          node.copyWith(
                            mcpReadonlyPolicy: node.mcpReadonlyPolicy.next,
                          ),
                        ),
                      ),
                      const Divider(),
                      ListTile(
                        dense: true,
                        title: Text(
                          context.tr(
                            'ssh.exec (écriture)',
                            'ssh.exec (write)',
                          ),
                          style: NoklyrTheme.monoStyle(context, fontSize: 12)
                              .copyWith(color: cs.onSurface),
                        ),
                        trailing: _PolicyBadge(policy: node.mcpExecPolicy),
                        onTap: () => widget.nodesViewModel.updateNode(
                          node.copyWith(
                            mcpExecPolicy: node.mcpExecPolicy.next,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // SSH Security / TOFU Card
              Text(
                context.tr('SÉCURITÉ SSH (TOFU)', 'SSH SECURITY (TOFU)'),
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            context.tr(
                              'Auth : ${node.authKind.label}',
                              'Auth: ${node.authKind.label}',
                            ),
                            style: NoklyrTheme.monoStyle(context, fontSize: 11)
                                .copyWith(color: cs.onSurface),
                          ),
                          const Spacer(),
                          if (node.hostKeyFingerprint != null)
                            TextButton(
                              onPressed: () => widget.nodesViewModel.updateNode(
                                node.copyWith(clearFingerprint: true),
                              ),
                              child: Text(
                                context.tr(
                                  'Réinitialiser TOFU',
                                  'Reset TOFU',
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        node.hostKeyFingerprint ??
                            context.tr(
                              'Pas encore vérifiée (demandée à la 1ʳᵉ connexion)',
                              'Not verified yet (will prompt on first connect)',
                            ),
                        style: NoklyrTheme.monoStyle(context, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // Configuration (proxy, chaîne, redirections, TERM, keepalive)
              // avec la mention explicite de l'héritage de groupe.
              Text(
                'CONFIGURATION',
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              const SizedBox(height: 8),
              _buildConfigurationCard(context, node),
            ],
            ),
          ),
        );
      },
    );
  }
  Widget _buildConfigurationCard(BuildContext context, SshNode node) {
    final cs = Theme.of(context).colorScheme;
    final effective = _effective(node);
    final groupName = _inheritedGroup?.name;

    bool inherited(bool condition) => groupName != null && condition;

    final proxy = effective.proxy;
    final forwards = effective.forwards;
    final env = effective.env;
    final start = effective.startCommand;
    final extra = node.extraPassword ?? effective.extraPassword;

    final rows = <Widget>[
      _ConfigRow(
        label: 'Proxy',
        value: _proxyLabel(context, node),
        inheritedFrom: inherited(
          !(node.proxy?.isConfigured ?? false) &&
              (proxy?.isConfigured ?? false),
        )
            ? groupName
            : null,
      ),
      _ConfigRow(
        label: context.tr('Chaîne de bastions', 'Jump host chain'),
        value: _chainLabel(context, node),
        inheritedFrom:
            inherited(node.jumpChain.isEmpty && effective.jumpChain.isNotEmpty)
            ? groupName
            : null,
      ),
      _ConfigRow(
        label: context.tr('Redirections', 'Port forwards'),
        value: forwards.isEmpty
            ? context.tr('Aucune', 'None')
            : forwards.map((f) => f.spec).join('\n'),
        mono: true,
        inheritedFrom:
            inherited(node.forwards.isEmpty && effective.forwards.isNotEmpty)
            ? groupName
            : null,
      ),
      _ConfigRow(
        label: 'TERM',
        value: effective.termType,
        inheritedFrom: inherited(node.termType != effective.termType)
            ? groupName
            : null,
      ),
      _ConfigRow(
        label: 'Keepalive',
        value: effective.keepAliveSeconds <= 0
            ? context.tr('désactivé', 'disabled')
            : '${effective.keepAliveSeconds} s',
        inheritedFrom:
            inherited(node.keepAliveSeconds != effective.keepAliveSeconds)
            ? groupName
            : null,
      ),
      _ConfigRow(
        label: context.tr('Timeout connexion', 'Connection timeout'),
        value: effective.connectTimeoutSeconds <= 0
            ? context.tr('illimité', 'unlimited')
            : '${effective.connectTimeoutSeconds} s',
        inheritedFrom: inherited(
          node.connectTimeoutSeconds != effective.connectTimeoutSeconds,
        )
            ? groupName
            : null,
      ),
      if ((start ?? '').trim().isNotEmpty)
        _ConfigRow(
          label: context.tr('Démarrage', 'Startup command'),
          value: start!.trim(),
          mono: true,
          inheritedFrom: inherited((node.startCommand ?? '').trim().isEmpty)
              ? groupName
              : null,
        ),
      if (env.isNotEmpty)
        _ConfigRow(
          label: 'Env',
          value: env.entries.map((e) => '${e.key}=${e.value}').join('  '),
          mono: true,
          inheritedFrom: inherited(node.env.isEmpty) ? groupName : null,
        ),
      _ConfigRow(
        label: context.tr(
          'Transfert d’agent (ForwardAgent)',
          'Agent forwarding',
        ),
        value: effective.agentForwarding
            ? context.tr('activé', 'enabled')
            : context.tr('désactivé', 'disabled'),
      ),
      if (effective.authKind == SshAuthKind.keyboardInteractive)
        _ConfigRow(
          label: context.tr('2ᵉ secret (2FA)', '2nd secret (2FA)'),
          value: (extra ?? '').isEmpty
              ? context.tr('non défini', 'not set')
              : context.tr('défini', 'set'),
        ),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (groupName != null) ...[
              Row(
                children: [
                  Icon(
                    Icons.account_tree_outlined,
                    size: 14,
                    color: NoklyrTheme.semantic(context).accent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      context.tr(
                        'Hérité de « $groupName »',
                        'Inherited from "$groupName"',
                      ),
                      key: const Key('ssh-config-inherited'),
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                          .copyWith(
                        color: NoklyrTheme.semantic(context).accent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 14, color: cs.outline),
              rows[i],
            ],
            if (groupName == null && node.groupId == null) ...[
              const SizedBox(height: 6),
              Text(
                context.tr(
                  'Configuration propre au nœud (aucun groupe).',
                  'Node-specific configuration (no group).',
                ),
                style: NoklyrTheme.monoStyle(context, fontSize: 9.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConfigRow extends StatelessWidget {
  const _ConfigRow({
    required this.label,
    required this.value,
    this.mono = false,
    this.inheritedFrom,
  });

  final String label;
  final String value;
  final bool mono;
  final String? inheritedFrom;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              if (inheritedFrom != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: sem.accent.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    context.tr(
                      'hérité de $inheritedFrom',
                      'inherited from $inheritedFrom',
                    ),
                    style: NoklyrTheme.monoStyle(context, fontSize: 8.5)
                        .copyWith(color: sem.accent),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: mono
                ? NoklyrTheme.monoStyle(context, fontSize: 11)
                    .copyWith(color: cs.onSurface)
                : Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurface),
          ),
        ],
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: cs.outline),
      ),
      child: Text(
        label,
        style: NoklyrTheme.monoStyle(context, fontSize: 9)
            .copyWith(color: color ?? cs.onSurfaceVariant),
      ),
    );
  }
}

class _PolicyBadge extends StatelessWidget {
  const _PolicyBadge({required this.policy});

  final ToolPolicy policy;

  @override
  Widget build(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    final color = switch (policy) {
      ToolPolicy.auto => sem.success,
      ToolPolicy.confirm => sem.warning,
      ToolPolicy.deny => sem.danger,
    };
    return Text(
      '${policy.localizedLabel(context.l10n)} ↻',
      style: NoklyrTheme.monoStyle(context, fontSize: 11)
          .copyWith(color: color, fontWeight: FontWeight.w600),
    );
  }
}
