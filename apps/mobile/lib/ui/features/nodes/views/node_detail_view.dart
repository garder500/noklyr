import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/add_node_view.dart';
import 'package:noklyr/ui/features/nodes/views/ssh_terminal_view.dart';
import 'package:noklyr/ui/features/nodes/views/tofu_dialog.dart';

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
  NodeMetrics? _metrics;
  bool _probing = false;
  String? _probeError;

  bool _showAddSnippet = false;
  final _snipNameCtrl = TextEditingController();
  final _snipCmdCtrl = TextEditingController();
  bool _snipGlobal = false;
  bool _snipConfirm = false;

  SshSnippet? _pendingRiskSnippet;
  bool _runningSnippet = false;
  SnippetExecutionResult? _lastResult;
  String? _snippetError;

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
    _snipNameCtrl.dispose();
    _snipCmdCtrl.dispose();
    super.dispose();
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
      if (mounted) setState(() => _metrics = metrics);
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
      setState(() => _probeError = 'Host key not trusted.');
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
      setState(() => _probeError = 'Blocked: host key mismatch.');
    } catch (e) {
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
      setState(() => _snippetError = 'Host key not trusted.');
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
      setState(() => _snippetError = 'Blocked: host key mismatch.');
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
            appBar: AppBar(title: const Text('Node')),
            body: const Center(child: Text('Node not found')),
          );
        }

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
                tooltip: 'Modifier le nœud',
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
                tooltip: 'Delete node',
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
                      label: const Text('Open Terminal'),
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
                          : const Text('Probe'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Agentless Metrics
              Text(
                'METRICS (AGENTLESS SSH)',
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              const SizedBox(height: 8),
              if (_probeError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _probeError!,
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.error),
                  ),
                ),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.1,
                children: [
                  _MetricTile(
                    label: 'LOAD AVG',
                    value: _metrics?.loadAvg ?? '—',
                  ),
                  _MetricTile(
                    label: 'UPTIME',
                    value: _metrics?.uptime ?? '—',
                  ),
                  _MetricTile(
                    label: 'RAM',
                    value: _metrics == null
                        ? '—'
                        : '${_metrics!.ramUsedPercent}% · ${_metrics!.ramSummary}',
                  ),
                  _MetricTile(
                    label: 'DISK /',
                    value: _metrics == null
                        ? '—'
                        : '${_metrics!.diskUsedPercent}% · ${_metrics!.diskSummary}',
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // One-Shot Snippets
              Row(
                children: [
                  Text(
                    'SNIPPETS (ONE-SHOT)',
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
                      _showAddSnippet ? 'Close' : '+ Snippet',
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
                          decoration: const InputDecoration(
                            labelText: 'Name',
                            hintText: 'Logs Caddy',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _snipCmdCtrl,
                          style: NoklyrTheme.monoStyle(context, fontSize: 12)
                              .copyWith(color: cs.onSurface),
                          decoration: const InputDecoration(
                            labelText: 'Command',
                            hintText: 'journalctl -u caddy -n 20',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilterChip(
                              label: const Text('Global'),
                              selected: _snipGlobal,
                              onSelected: (v) =>
                                  setState(() => _snipGlobal = v),
                            ),
                            FilterChip(
                              label: const Text('Confirm before run'),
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
                            child: const Text('Add Snippet'),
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
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No snippets yet.'),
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
                              _TagPill(label: 'GLOBAL'),
                            ],
                            if (_snippets[i].confirmBeforeRun) ...[
                              const SizedBox(width: 6),
                              _TagPill(
                                label: 'CONFIRM',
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
                          tooltip: 'Run snippet',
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
                          'Confirm sensitive execution?',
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
                                child: const Text('Cancel'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton(
                                onPressed: () => _runSnippet(
                                  _pendingRiskSnippet!,
                                  confirmed: true,
                                ),
                                child: const Text('Execute'),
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
                              'exit ${_lastResult!.exitCode}',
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
                              tooltip: 'Copy output',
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
                'AGENT ACCESS (NOKLYR-MCP)',
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Share with noklyr-mcp'),
                      subtitle: Text(
                        'Opt-in · E2E synced via X25519 (v0.2)',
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
                          'ssh.exec (write)',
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
                'SSH SECURITY (TOFU)',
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
                            'Auth: ${node.authKind.label}',
                            style: NoklyrTheme.monoStyle(context, fontSize: 11)
                                .copyWith(color: cs.onSurface),
                          ),
                          const Spacer(),
                          if (node.hostKeyFingerprint != null)
                            TextButton(
                              onPressed: () => widget.nodesViewModel.updateNode(
                                node.copyWith(clearFingerprint: true),
                              ),
                              child: const Text('Reset TOFU'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        node.hostKeyFingerprint ??
                            'Not verified yet (will prompt on first connect)',
                        style: NoklyrTheme.monoStyle(context, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            ),
          ),
        );
      },
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label, style: NoklyrTheme.monoStyle(context, fontSize: 10)),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NoklyrTheme.monoStyle(context, fontSize: 12)
                  .copyWith(color: cs.onSurface, fontWeight: FontWeight.w600),
            ),
          ],
        ),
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
      '${policy.label} ↻',
      style: NoklyrTheme.monoStyle(context, fontSize: 11)
          .copyWith(color: color, fontWeight: FontWeight.w600),
    );
  }
}
