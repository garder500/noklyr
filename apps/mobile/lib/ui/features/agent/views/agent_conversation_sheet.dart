import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';

/// Opens the unified conversations sheet: one row per thread, showing the
/// assistant that answers it, with a per-thread "Changer d'assistant" action.
Future<void> showAgentConversationSheet({
  required BuildContext context,
  required AgentViewModel viewModel,
}) {
  return showNoklyrSheet<void>(
    context: context,
    builder: (_) => _ConversationSheetBody(viewModel: viewModel),
  );
}

class _ConversationSheetBody extends StatefulWidget {
  const _ConversationSheetBody({required this.viewModel});

  final AgentViewModel viewModel;

  @override
  State<_ConversationSheetBody> createState() => _ConversationSheetBodyState();
}

class _ConversationSheetBodyState extends State<_ConversationSheetBody> {
  List<AgentConversation> _conversations = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final all = await widget.viewModel.listAllConversations();
    if (!mounted) return;
    setState(() {
      _conversations = all;
      _loading = false;
    });
  }

  AgentEndpoint? _endpointOf(AgentConversation conversation) {
    for (final endpoint in widget.viewModel.endpoints) {
      if (endpoint.id == conversation.endpointId) return endpoint;
    }
    return null;
  }

  Future<void> _startNewThread() async {
    await widget.viewModel.newConversation();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _open(AgentConversation conversation) async {
    await widget.viewModel.openConversation(conversation);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete(AgentConversation conversation) async {
    await widget.viewModel.deleteConversation(conversation.id);
    await _reload();
  }

  Future<void> _changeAssistant(AgentConversation conversation) async {
    final choice = await showNoklyrSheet<String>(
      context: context,
      builder: (_) => _AssistantPicker(
        viewModel: widget.viewModel,
        currentEndpointId: conversation.endpointId,
      ),
    );
    if (choice == null || !mounted) return;

    if (choice == _AssistantPicker.newAssistantValue) {
      final created = await Navigator.of(context).push<AgentEndpoint?>(
        MaterialPageRoute<AgentEndpoint?>(
          builder: (_) => AddAgentEndpointView(viewModel: widget.viewModel),
        ),
      );
      if (created == null) return;
      await widget.viewModel.reassignConversationEndpoint(
        conversation.id,
        created.id,
      );
    } else {
      await widget.viewModel.reassignConversationEndpoint(
        conversation.id,
        choice,
      );
    }
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              context.tr('Conversations', 'Conversations'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Spacer(),
            FilledButton(
              onPressed: _startNewThread,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                minimumSize: Size.zero,
              ),
              child: Text(context.tr('+ Nouveau fil', '+ New thread')),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_conversations.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              context.tr('Aucun fil pour le moment.', 'No threads yet.'),
              style: NoklyrTheme.monoStyle(context, fontSize: 11),
            ),
          )
        else
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _conversations.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, index) {
                final conversation = _conversations[index];
                final endpoint = _endpointOf(conversation);
                final isActive =
                    conversation.id ==
                    widget.viewModel.selectedConversation?.id;
                final assistantLabel =
                    endpoint?.label ??
                    context.tr('Assistant supprimé', 'Deleted assistant');
                final model = endpoint?.model;
                final assistantLine =
                    model == null || model.trim().isEmpty
                    ? assistantLabel
                    : '$assistantLabel · $model';
                return ListTile(
                  dense: true,
                  isThreeLine: true,
                  selected: isActive,
                  title: Text(
                    conversation.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        assistantLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoklyrTheme.monoStyle(
                          context,
                          fontSize: 10.5,
                        ).copyWith(color: cs.primary),
                      ),
                      Text(
                        'ctx:${ContextMeter.short(conversation.contextPromptTokens)}'
                        ' · cache:${conversation.cacheHitPercent}%'
                        ' · Σin:${ContextMeter.short(conversation.inputTokens + conversation.cacheReadTokens + conversation.cacheCreationTokens)}'
                        ' · out:${ContextMeter.short(conversation.outputTokens)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoklyrTheme.monoStyle(context, fontSize: 9.5),
                      ),
                    ],
                  ),
                  trailing: PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, size: 18),
                    onSelected: (value) {
                      if (value == 'assistant') {
                        _changeAssistant(conversation);
                      } else if (value == 'delete') {
                        _delete(conversation);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'assistant',
                        child: Text(
                          context.tr(
                            "Changer d'assistant",
                            'Switch assistant',
                          ),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          context.tr('Supprimer le fil', 'Delete thread'),
                        ),
                      ),
                    ],
                  ),
                  onTap: () => _open(conversation),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Lists every assistant plus a "Nouvel assistant" entry; pops the chosen
/// endpoint id (or [_newAssistantValue] to open the creation form).
class _AssistantPicker extends StatelessWidget {
  const _AssistantPicker({
    required this.viewModel,
    required this.currentEndpointId,
  });

  static const String newAssistantValue = '__new_assistant__';

  final AgentViewModel viewModel;
  final String currentEndpointId;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr("Changer d'assistant", 'Switch assistant'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          context.tr(
            'Le fil et son historique seront rattachés à l’assistant choisi.',
            'The thread and its history will be bound to the selected assistant.',
          ),
          style: NoklyrTheme.monoStyle(context, fontSize: 10),
        ),
        const SizedBox(height: 8),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final endpoint in viewModel.endpoints)
                ListTile(
                  dense: true,
                  leading: Icon(
                    endpoint.id == currentEndpointId
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                  ),
                  title: Text(
                    endpoint.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    endpoint.model == null || endpoint.model!.trim().isEmpty
                        ? endpoint.kind.shortTag
                        : '${endpoint.kind.shortTag} · ${endpoint.model}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NoklyrTheme.monoStyle(context, fontSize: 10),
                  ),
                  trailing: endpoint.id == currentEndpointId
                      ? Icon(Icons.check, size: 18, color: cs.primary)
                      : null,
                  onTap: () => Navigator.of(context).pop(endpoint.id),
                ),
              const Divider(),
              ListTile(
                dense: true,
                leading: const Icon(Icons.add, size: 18),
                title: Text(context.l10n.assistantsNew),
                onTap: () => Navigator.of(context).pop(newAssistantValue),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
