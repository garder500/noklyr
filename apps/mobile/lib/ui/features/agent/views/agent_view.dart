import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';

/// AI Agent streaming chat, structured tool-call display & live approval prompts.
class AgentView extends StatefulWidget {
  const AgentView({
    super.key,
    required this.viewModel,
  });

  final AgentViewModel viewModel;

  @override
  State<AgentView> createState() => _AgentViewState();
}

class _AgentViewState extends State<AgentView> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _openAddEndpoint() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddAgentEndpointView(viewModel: widget.viewModel),
      ),
    );
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    await widget.viewModel.sendPrompt(text);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final endpoint = widget.viewModel.selectedEndpoint;
        final messages = widget.viewModel.messages;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Agent'),
            actions: [
              if (endpoint != null)
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (value) {
                    if (value == 'clear') widget.viewModel.clearChat();
                    if (value == 'delete') {
                      widget.viewModel.deleteSelectedEndpoint();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'clear', child: Text('Clear chat')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete endpoint'),
                    ),
                  ],
                ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: _openAddEndpoint,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                  ),
                  child: const Text('+ Agent'),
                ),
              ),
            ],
          ),
          body: widget.viewModel.isLoading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : endpoint == null
                  ? NoklyrEmptyState(
                      icon: Icons.hub_outlined,
                      badge: 'WS / OpenAI · v0.1',
                      title: 'No agent endpoint connected',
                      subtitle:
                          'Connect a remote agent gateway (ZeroClaw / custom WS/SSE harness) or any OpenAI-compatible API (Ollama, vLLM, OpenRouter) to stream chats and inspect tool calls.',
                      actionLabel: '+ Add Agent Endpoint',
                      onAction: _openAddEndpoint,
                    )
                  : Column(
                      children: [
                        // Endpoint selector strip
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: cs.outline),
                            ),
                          ),
                          child: SizedBox(
                            height: 34,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: widget.viewModel.endpoints.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, index) {
                                final ep = widget.viewModel.endpoints[index];
                                final selected = ep.id == endpoint.id;
                                return ChoiceChip(
                                  label: Text(
                                    '${ep.label} · ${ep.kind == AgentBackendKind.remoteGateway ? 'WS' : 'API'}',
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
                                      widget.viewModel.selectEndpoint(ep.id),
                                );
                              },
                            ),
                          ),
                        ),

                        // Chat timeline
                        Expanded(
                          child: messages.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      'Connected to ${endpoint.label}\n${endpoint.baseUrl}',
                                      textAlign: TextAlign.center,
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  controller: _scrollCtrl,
                                  padding: const EdgeInsets.all(14),
                                  itemCount: messages.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (context, index) {
                                    final msg = messages[index];
                                    return switch (msg.role) {
                                      AgentMessageRole.user =>
                                        _UserBubble(message: msg),
                                      AgentMessageRole.assistant =>
                                        _AssistantBubble(message: msg),
                                      AgentMessageRole.tool =>
                                        _ToolCallCard(message: msg),
                                      AgentMessageRole.approval =>
                                        _ApprovalCard(
                                          message: msg,
                                          onDecide: (approved) =>
                                              widget.viewModel
                                                  .respondToApproval(
                                            msg,
                                            approved: approved,
                                          ),
                                        ),
                                    };
                                  },
                                ),
                        ),

                        if (widget.viewModel.error != null)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            color: cs.error.withValues(alpha: 0.12),
                            child: Text(
                              widget.viewModel.error!,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 11,
                              ).copyWith(color: cs.error),
                            ),
                          ),

                        // Bottom Composer
                        SafeArea(
                          top: false,
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: cs.surface,
                              border: Border(
                                top: BorderSide(color: cs.outline),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _inputCtrl,
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: (_) => _send(),
                                    decoration: InputDecoration(
                                      hintText: 'Message ${endpoint.label}...',
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (widget.viewModel.isStreaming)
                                  OutlinedButton(
                                    onPressed: widget.viewModel.stopStreaming,
                                    child: const Text('Stop'),
                                  )
                                else
                                  FilledButton(
                                    onPressed: _send,
                                    child: const Icon(
                                      Icons.arrow_upward,
                                      size: 18,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
        );
      },
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.message});
  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cs.outline),
        ),
        child: SelectableText(
          message.content,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}

class _AssistantBubble extends StatelessWidget {
  const _AssistantBubble({required this.message});
  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 320),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cs.outline),
        ),
        child: SelectableText(
          message.content,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45),
        ),
      ),
    );
  }
}

class _ToolCallCard extends StatelessWidget {
  const _ToolCallCard({required this.message});
  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final header = message.toolTarget != null
        ? '${message.toolName} · ${message.toolTarget}'
        : (message.toolName ?? 'tool');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.build_outlined, size: 14, color: cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    header,
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                Text(
                  message.toolOutput == null ? 'RUNNING' : 'DONE',
                  style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(
                    color: message.toolOutput == null
                        ? const Color(0xFFFBBF24)
                        : const Color(0xFF4ADE80),
                  ),
                ),
              ],
            ),
            if (message.toolInput != null && message.toolInput!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  '\$ ${message.toolInput}',
                  style: NoklyrTheme.monoStyle(context, fontSize: 11),
                ),
              ),
            ],
            if (message.toolOutput != null &&
                message.toolOutput!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  message.toolOutput!,
                  style: NoklyrTheme.monoStyle(context, fontSize: 10)
                      .copyWith(color: cs.onSurface),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ApprovalCard extends StatelessWidget {
  const _ApprovalCard({
    required this.message,
    required this.onDecide,
  });

  final AgentMessage message;
  final void Function(bool approved) onDecide;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final status = message.approvalStatus ?? ApprovalStatus.pending;
    final statusColor = switch (status) {
      ApprovalStatus.pending => const Color(0xFFFBBF24),
      ApprovalStatus.approved => const Color(0xFF4ADE80),
      ApprovalStatus.denied => const Color(0xFFF87171),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    message.toolTarget != null
                        ? '${message.toolName} · ${message.toolTarget}'
                        : (message.toolName ?? 'Approval'),
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                Text(
                  status == ApprovalStatus.pending
                      ? 'POLICY: CONFIRM'
                      : status.name.toUpperCase(),
                  style: NoklyrTheme.monoStyle(context, fontSize: 10)
                      .copyWith(color: statusColor, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            if (message.toolInput != null && message.toolInput!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  message.toolInput!,
                  style: NoklyrTheme.monoStyle(context, fontSize: 11)
                      .copyWith(color: cs.onSurface),
                ),
              ),
            ],
            if (status == ApprovalStatus.pending) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => onDecide(false),
                      child: const Text('Deny'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => onDecide(true),
                      child: const Text('Approve'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
