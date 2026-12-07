import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/l10n_labels.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';

/// Manage persisted AI/user-created Dynamic Tools (`js`, `sh`, `ssh`) stored in the Vault.
class DynamicToolsView extends StatefulWidget {
  const DynamicToolsView({
    super.key,
    required this.repository,
    required this.scriptRunner,
  });

  final DynamicToolsRepository repository;
  final ScriptRunnerService scriptRunner;

  @override
  State<DynamicToolsView> createState() => _DynamicToolsViewState();
}

class _DynamicToolsViewState extends State<DynamicToolsView> {
  List<DynamicTool> _tools = const [];
  bool _loading = true;
  String? _runningId;
  String? _lastOutput;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await widget.repository.listTools();
    if (mounted) {
      setState(() {
        _tools = list;
        _loading = false;
      });
    }
  }

  Future<void> _cyclePolicy(DynamicTool tool) async {
    await widget.repository.updateToolPolicy(tool.id, tool.policy.next);
    await _load();
  }

  Future<void> _delete(DynamicTool tool) async {
    await widget.repository.deleteTool(tool.id);
    await _load();
  }

  Future<void> _testRun(DynamicTool tool) async {
    setState(() {
      _runningId = tool.id;
      _error = null;
      _lastOutput = null;
    });
    try {
      final res = await widget.scriptRunner.run(
        runtime: tool.runtime,
        script: tool.script,
        nodeIdOrLabel: tool.nodeId,
      );
      if (!mounted) return;
      setState(() {
        _lastOutput = const JsonEncoder.withIndent('  ').convert(res);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _runningId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Outils dynamiques', 'Dynamic Tools')),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : _tools.isEmpty
                ? NoklyrEmptyState(
                    icon: Icons.code_outlined,
                    badge: 'JS · SH · SSH',
                    title: context.tr(
                      'Aucun outil dynamique pour l’instant',
                      'No dynamic tools yet',
                    ),
                    subtitle: context.tr(
                      'Demandez à votre Agent de créer un outil script réutilisable (via noklyr_create_tool) : il apparaîtra ici avec sa politique d’exécution.',
                      'Ask your Agent to create a reusable script tool (via noklyr_create_tool) and it will appear here with its execution policy.',
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
                    children: [
                      if (_error != null) ...[
                        NoklyrErrorBanner(
                          message: _error!,
                          onDismiss: () => setState(() => _error = null),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_lastOutput != null) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: cs.outline),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    context.tr(
                                      'DERNIÈRE EXÉCUTION',
                                      'LAST RUN OUTPUT',
                                    ),
                                    style: NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 10,
                                    ),
                                  ),
                                  const Spacer(),
                                  InkWell(
                                    onTap: () =>
                                        setState(() => _lastOutput = null),
                                    child: const Icon(Icons.close, size: 15),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              SelectableText(
                                _lastOutput!,
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 11,
                                ).copyWith(color: cs.onSurface),
                              ),
                            ],
                          ),
                        ),
                      ],
                      for (final t in _tools) ...[
                        Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: cs.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: cs.outline),
                                      ),
                                      child: Text(
                                        t.runtime.label,
                                        style: NoklyrTheme.monoStyle(
                                          context,
                                          fontSize: 10,
                                        ).copyWith(
                                          color: cs.onSurface,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        t.name,
                                        style: NoklyrTheme.monoStyle(
                                          context,
                                          fontSize: 12.5,
                                        ).copyWith(
                                          color: cs.onSurface,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () => _cyclePolicy(t),
                                      child: Text(
                                        '${t.policy.localizedLabel(context.l10n)} ↻',
                                        style: NoklyrTheme.monoStyle(
                                          context,
                                          fontSize: 11,
                                        ).copyWith(
                                          color: switch (t.policy) {
                                            ToolPolicy.auto =>
                                              NoklyrTheme.semantic(context)
                                                  .success,
                                            ToolPolicy.confirm =>
                                              NoklyrTheme.semantic(context)
                                                  .warning,
                                            ToolPolicy.deny =>
                                              NoklyrTheme.semantic(context)
                                                  .danger,
                                          },
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  t.description,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: cs.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: cs.outline),
                                  ),
                                  child: Text(
                                    t.script,
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 10.5,
                                    ).copyWith(color: cs.onSurface),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: _runningId == t.id
                                          ? null
                                          : () => _testRun(t),
                                      icon: const Icon(
                                        Icons.play_arrow,
                                        size: 16,
                                      ),
                                      label: Text(
                                        _runningId == t.id
                                            ? context.tr(
                                                'Exécution...',
                                                'Running...',
                                              )
                                            : context.tr('Tester', 'Test Run'),
                                      ),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: context.tr(
                                        'Supprimer l’outil',
                                        'Delete tool',
                                      ),
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                      ),
                                      onPressed: () => _delete(t),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
      ),
    );
  }
}