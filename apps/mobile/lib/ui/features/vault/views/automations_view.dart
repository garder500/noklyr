import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/guarded_action.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';

/// Manage local Reminders & Android WorkManager Background Loops (SSH checks / Agent prompts).
class AutomationsView extends StatelessWidget {
  const AutomationsView({
    super.key,
    required this.viewModel,
    required this.nodesViewModel,
  });

  final AutomationsViewModel viewModel;
  final NodesViewModel nodesViewModel;

  Future<void> _showCreateDialog(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();
    final minutesCtrl = TextEditingController(text: '30');
    AutomationKind kind = AutomationKind.reminder;
    String? selectedNodeId = nodesViewModel.allNodes.firstOrNull?.id;
    NotifyCondition notifyCond = NotifyCondition.onFailure;
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(
            ctx.tr('Nouveau rappel / boucle', 'New Reminder / Loop'),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<AutomationKind>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: AutomationKind.reminder,
                      label: Text(
                        ctx.tr('Rappel', 'Reminder'),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                    const ButtonSegment(
                      value: AutomationKind.sshCheck,
                      label: Text('SSH', maxLines: 1, softWrap: false),
                    ),
                    const ButtonSegment(
                      value: AutomationKind.agentPrompt,
                      label: Text('Agent', maxLines: 1, softWrap: false),
                    ),
                  ],
                  selected: {kind},
                  onSelectionChanged: (s) =>
                      setModalState(() => kind = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: InputDecoration(
                    labelText: ctx.tr('Titre', 'Title'),
                    hintText: ctx.tr(
                      'Vérifier backup / santé Caddy',
                      'Check backup / Caddy health',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 2,
                  style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                  decoration: InputDecoration(
                    labelText: kind == AutomationKind.reminder
                        ? ctx.tr('Message du rappel', 'Reminder message')
                        : kind == AutomationKind.sshCheck
                            ? ctx.tr('Commande SSH', 'SSH command')
                            : ctx.tr('Prompt IA', 'AI prompt'),
                    hintText: kind == AutomationKind.sshCheck
                        ? 'systemctl is-active caddy'
                        : ctx.tr(
                            'Vérifier les backups prod',
                            'Verify prod backups',
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                if (kind == AutomationKind.reminder) ...[
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final speechLocale = ctx.speechLocale;
                            final noSpeechMsg = ctx.tr(
                              'Aucune parole détectée : réessayez en dictant plus près du micro.',
                              'No speech detected: try again closer to the mic.',
                            );
                            final dictErrPrefix = ctx.tr(
                              'Dictée impossible',
                              'Dictation failed',
                            );
                            final mlKit = MlKitToolsService();
                            await runGuarded(
                              ctx,
                              () async {
                                final spoken = await mlKit.listenOnce(
                                  locale: speechLocale,
                                );
                                if (spoken.trim().isEmpty) {
                                  if (!ctx.mounted) return;
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(content: Text(noSpeechMsg)),
                                  );
                                  return;
                                }
                                bodyCtrl.text = spoken;
                                if (titleCtrl.text.trim().isEmpty) {
                                  titleCtrl.text = spoken.length > 36
                                      ? '${spoken.substring(0, 36)}...'
                                      : spoken;
                                }
                                final entities =
                                    await mlKit.extractEntities(spoken);
                                final dt = entities
                                    .where((e) => e.timestampMs != null)
                                    .firstOrNull;
                                if (dt?.timestampMs != null) {
                                  final diff =
                                      DateTime.fromMillisecondsSinceEpoch(
                                    dt!.timestampMs!,
                                  ).difference(DateTime.now()).inMinutes;
                                  if (diff > 0) {
                                    minutesCtrl.text = '$diff';
                                  }
                                }
                              },
                              errorPrefix: dictErrPrefix,
                            );
                          },
                          icon: const Icon(Icons.mic_none, size: 15),
                          label: Text(ctx.tr('Dicter', 'Dictate')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final emptyErr = ctx.tr(
                              'Renseignez un titre ou un message avant l’analyse de date.',
                              'Enter a title or message before date parsing.',
                            );
                            final noDateErr = ctx.tr(
                              'Aucune date reconnue dans le texte.',
                              'No date recognized in text.',
                            );
                            final pastDateErr = ctx.tr(
                              'La date détectée est déjà passée.',
                              'Detected date is in the past.',
                            );
                            final parseErrPrefix = ctx.tr(
                              'Analyse de date impossible',
                              'Date parsing failed',
                            );
                            final raw =
                                '${titleCtrl.text} ${bodyCtrl.text}'.trim();
                            if (raw.isEmpty) {
                              setModalState(() => dialogError = emptyErr);
                              return;
                            }
                            final mlKit = MlKitToolsService();
                            await runGuarded(
                              ctx,
                              () async {
                                final entities =
                                    await mlKit.extractEntities(raw);
                                final dt = entities
                                    .where((e) => e.timestampMs != null)
                                    .firstOrNull;
                                if (dt?.timestampMs == null) {
                                  if (!ctx.mounted) return;
                                  setModalState(() => dialogError = noDateErr);
                                  return;
                                }
                                final diff =
                                    DateTime.fromMillisecondsSinceEpoch(
                                  dt!.timestampMs!,
                                ).difference(DateTime.now()).inMinutes;
                                if (diff > 0) {
                                  minutesCtrl.text = '$diff';
                                  setModalState(() => dialogError = null);
                                } else {
                                  setModalState(
                                    () => dialogError = pastDateErr,
                                  );
                                }
                              },
                              errorPrefix: parseErrPrefix,
                            );
                          },
                          icon: const Icon(Icons.schedule, size: 15),
                          label: Text(ctx.tr('Auto-Date', 'Auto-Date')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: minutesCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: kind == AutomationKind.reminder
                        ? ctx.tr('Dans (minutes)', 'In minutes')
                        : ctx.tr(
                            'Répéter toutes les (min, >=15)',
                            'Repeat every (min, >=15)',
                          ),
                  ),
                ),
                if (kind == AutomationKind.sshCheck &&
                    nodesViewModel.allNodes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedNodeId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: ctx.tr('Nœud cible', 'Target Node'),
                    ),
                    items: nodesViewModel.allNodes
                        .map(
                          (n) => DropdownMenuItem(
                            value: n.id,
                            child: Text(
                              n.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setModalState(() => selectedNodeId = v),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      ctx.tr(
                        'Notifier seulement en cas d’échec',
                        'Notify on failure only',
                      ),
                    ),
                    value: notifyCond == NotifyCondition.onFailure,
                    onChanged: (v) => setModalState(
                      () => notifyCond = v
                          ? NotifyCondition.onFailure
                          : NotifyCondition.always,
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      dialogError!,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(ctx.l10n.actionCancel),
            ),
            FilledButton(
              onPressed: () async {
                final title = titleCtrl.text.trim();
                if (title.isEmpty) return;
                final mins = int.tryParse(minutesCtrl.text.trim()) ?? 30;
                if (kind == AutomationKind.reminder) {
                  await viewModel.createReminder(
                    title: title,
                    message: bodyCtrl.text.trim().isEmpty
                        ? title
                        : bodyCtrl.text.trim(),
                    inMinutes: mins,
                  );
                } else {
                  await viewModel.createBackgroundLoop(
                    title: title,
                    kind: kind,
                    intervalMinutes: mins,
                    commandOrPrompt: bodyCtrl.text.trim(),
                    targetNodeId: selectedNodeId,
                    notifyCondition: notifyCond,
                  );
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: Text(ctx.l10n.actionCreate),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr('Rappels & boucles', 'Reminders & Loops'),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: () => _showCreateDialog(context),
              style: FilledButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size.zero,
              ),
              child: Text(context.tr('+ Ajouter', '+ Add')),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: viewModel,
        builder: (context, _) {
          final tasks = viewModel.tasks;
          if (tasks.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.tr(
                    'Aucun rappel ni boucle en arrière-plan.\nTouchez + Ajouter ou demandez à l’assistant dans le chat d’en planifier.',
                    'No reminders or background loops yet.\nTap + Add or ask your AI assistant in chat to schedule one!',
                  ),
                  textAlign: TextAlign.center,
                  style: NoklyrTheme.monoStyle(context, fontSize: 12),
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: tasks.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final t = tasks[index];
              final running = viewModel.runningTaskId == t.id;
              return Card(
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
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: cs.outline),
                            ),
                            child: Text(
                              t.kind.label,
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 9),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              t.title,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          Switch(
                            value: t.enabled,
                            onChanged: (v) => viewModel.toggleTask(t, v),
                          ),
                        ],
                      ),
                      if (t.commandOrPrompt.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          t.commandOrPrompt,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NoklyrTheme.monoStyle(context, fontSize: 11),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              t.isRecurring
                                  ? context.tr(
                                      'Toutes les ${t.intervalMinutes} min · ${t.lastStatus ?? 'en attente'}',
                                      'Every ${t.intervalMinutes}m · ${t.lastStatus ?? 'pending'}',
                                    )
                                  : context.tr(
                                      'Ponctuel · ${t.lastStatus ?? 'planifié'}',
                                      'One-shot · ${t.lastStatus ?? 'scheduled'}',
                                    ),
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 10),
                            ),
                          ),
                          OutlinedButton(
                            onPressed: running ? null : () => viewModel.runNow(t),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                            ),
                            child: Text(
                              running
                                  ? context.tr('Exécution...', 'Running...')
                                  : context.tr('Lancer', 'Run Now'),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () => viewModel.deleteTask(t),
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