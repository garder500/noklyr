import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';
import 'package:noklyr/ui/features/agent/views/external_mcp_servers_view.dart';

/// Full Mobile AI Agent Harness UI:
/// - 1-tap Conversations sheet (resume, rename, new thread, delete)
/// - Antigravity-style Execution Mode pill (Policy / Ask / Auto) in header
/// - Live Token & Prompt Cache hit % bar + Context Compaction
/// - External MCP Servers & Assistant management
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
  final List<AgentAttachment> _pendingAttachments = [];

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAttachment() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final file = picked.first;
    final path = file.path;
    if (path == null) return;
    final bytes = await File(path).readAsBytes();
    final lower = file.name.toLowerCase();
    final isImg = lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif');
    final mime = lower.endsWith('.png')
        ? 'image/png'
        : lower.endsWith('.webp')
            ? 'image/webp'
            : lower.endsWith('.gif')
                ? 'image/gif'
                : isImg
                    ? 'image/jpeg'
                    : 'text/plain';

    setState(() {
      _pendingAttachments.add(
        AgentAttachment(
          name: file.name,
          mimeType: mime,
          base64Data: base64Encode(bytes),
          isImage: isImg,
        ),
      );
    });
  }

  void _openAddEndpoint() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddAgentEndpointView(viewModel: widget.viewModel),
      ),
    );
  }

  void _openExternalMcp() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExternalMcpServersView(viewModel: widget.viewModel),
      ),
    );
  }

  Future<void> _showModelPickerSheet() async {
    final ep = widget.viewModel.selectedEndpoint;
    if (ep == null || ep.kind == AgentBackendKind.remoteGateway) return;

    List<String> models = const [];
    String? error;
    bool loading = true;
    String filter = '';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (loading && models.isEmpty && error == null) {
            widget.viewModel
                .fetchAvailableModels(
              kind: ep.kind,
              baseUrl: ep.baseUrl,
              apiKey: ep.apiKey,
            )
                .then((list) {
              if (ctx.mounted) {
                setModalState(() {
                  models = list;
                  loading = false;
                });
              }
            }).catchError((Object e) {
              if (ctx.mounted) {
                setModalState(() {
                  error = e.toString();
                  loading = false;
                });
              }
            });
          }

          final visible = filter.isEmpty
              ? models
              : models
                  .where((m) => m.toLowerCase().contains(filter.toLowerCase()))
                  .toList();

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                height: 420,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Select Model (${ep.label})',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      onChanged: (v) => setModalState(() => filter = v),
                      style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                      decoration: const InputDecoration(
                        hintText: 'Filter models...',
                        prefixIcon: Icon(Icons.search, size: 18),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (loading)
                      const Expanded(
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else if (error != null)
                      Expanded(
                        child: Center(
                          child: Text(
                            error!,
                            style: NoklyrTheme.monoStyle(ctx, fontSize: 11)
                                .copyWith(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: ListView.separated(
                          itemCount: visible.length,
                          separatorBuilder: (_, _) => const Divider(),
                          itemBuilder: (ctx, i) {
                            final m = visible[i];
                            final selected = ep.model == m;
                            return ListTile(
                              dense: true,
                              selected: selected,
                              title: Text(
                                m,
                                style: NoklyrTheme.monoStyle(ctx, fontSize: 12)
                                    .copyWith(
                                  color: Theme.of(ctx).colorScheme.onSurface,
                                ),
                              ),
                              trailing: selected
                                  ? const Icon(Icons.check, size: 18)
                                  : null,
                              onTap: () async {
                                await widget.viewModel.updateSelectedModel(m);
                                if (ctx.mounted) Navigator.of(ctx).pop();
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showConversationsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: widget.viewModel,
        builder: (ctx, _) {
          final convs = widget.viewModel.conversations;
          final activeId = widget.viewModel.selectedConversation?.id;

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        'Conversations',
                        style: Theme.of(ctx)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () async {
                          await widget.viewModel.newConversation();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: const Text('+ New Thread'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: convs.length,
                      separatorBuilder: (_, _) => const Divider(),
                      itemBuilder: (ctx, idx) {
                        final c = convs[idx];
                        final selected = c.id == activeId;
                        return ListTile(
                          dense: true,
                          selected: selected,
                          title: Text(
                            c.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            'in:${c.inputTokens} · cache:${c.cacheHitPercent}% · out:${c.outputTokens}',
                            style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () =>
                                widget.viewModel.deleteConversation(c.id),
                          ),
                          onTap: () async {
                            await widget.viewModel.selectConversation(c.id);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty && _pendingAttachments.isEmpty) return;
    final attachments = List<AgentAttachment>.from(_pendingAttachments);
    _inputCtrl.clear();
    setState(() => _pendingAttachments.clear());
    await widget.viewModel.sendPrompt(text, attachments: attachments);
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
        final conv = widget.viewModel.selectedConversation;
        final messages = widget.viewModel.messages;
        final tools = widget.viewModel.activeTools;

        return Scaffold(
          appBar: AppBar(
            leading: endpoint == null
                ? null
                : IconButton(
                    tooltip: 'Conversations',
                    onPressed: _showConversationsSheet,
                    icon: const Icon(Icons.forum_outlined, size: 20),
                  ),
            title: endpoint == null
                ? const Text('Agent')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        conv?.title ?? endpoint.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${endpoint.label} · ${endpoint.kind.shortTag}',
                        style: NoklyrTheme.monoStyle(context, fontSize: 10),
                      ),
                    ],
                  ),
            actions: [
              if (endpoint != null &&
                  endpoint.kind != AgentBackendKind.remoteGateway)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ActionChip(
                    label: Text(
                      endpoint.executionMode.label,
                      style: NoklyrTheme.monoStyle(context, fontSize: 10)
                          .copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: widget.viewModel.cycleExecutionMode,
                  ),
                ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  switch (value) {
                    case 'new_agent':
                      _openAddEndpoint();
                    case 'switch_model':
                      _showModelPickerSheet();
                    case 'mcp':
                      _openExternalMcp();
                    case 'compact':
                      widget.viewModel.compactConversation();
                    case 'clear':
                      widget.viewModel.clearChat();
                    case 'delete':
                      widget.viewModel.deleteSelectedEndpoint();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'new_agent',
                    child: Text('+ New Assistant'),
                  ),
                  const PopupMenuItem(
                    value: 'mcp',
                    child: Text('External MCP Servers'),
                  ),
                  if (endpoint != null) ...[
                    const PopupMenuDivider(),
                    if (endpoint.kind != AgentBackendKind.remoteGateway)
                      const PopupMenuItem(
                        value: 'switch_model',
                        child: Text('Switch Model (Fetch)'),
                      ),
                    const PopupMenuItem(
                      value: 'compact',
                      child: Text('Compact context'),
                    ),
                    const PopupMenuItem(
                      value: 'clear',
                      child: Text('Clear thread'),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete assistant'),
                    ),
                  ],
                ],
              ),
            ],
          ),
          body: widget.viewModel.isLoading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : endpoint == null
                  ? NoklyrEmptyState(
                      icon: Icons.hub_outlined,
                      badge: 'Claude / OpenAI / WS',
                      title: 'No assistant configured',
                      subtitle:
                          'Add Anthropic Claude (with Prompt Caching), Ollama / OpenAI-compatible API, or a Remote Gateway. Link local SSH, S3, Memory, and External MCP tools directly on your phone.',
                      actionLabel: '+ Add Assistant',
                      onAction: _openAddEndpoint,
                    )
                  : Column(
                      children: [
                        // Assistant switcher + Token/Cache telemetry bar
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (widget.viewModel.endpoints.length > 1) ...[
                                SizedBox(
                                  height: 32,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount:
                                        widget.viewModel.endpoints.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 8),
                                    itemBuilder: (context, index) {
                                      final ep =
                                          widget.viewModel.endpoints[index];
                                      final selected = ep.id == endpoint.id;
                                      return ChoiceChip(
                                        label: Text(
                                          '${ep.label} · ${ep.kind.shortTag}',
                                          style: NoklyrTheme.monoStyle(
                                            context,
                                            fontSize: 10,
                                          ).copyWith(
                                            color: selected
                                                ? cs.onPrimary
                                                : cs.onSurfaceVariant,
                                          ),
                                        ),
                                        selected: selected,
                                        selectedColor: cs.primary,
                                        onSelected: (_) => widget.viewModel
                                            .selectEndpoint(ep.id),
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(height: 6),
                              ],
                              Row(
                                children: [
                                  Text(
                                    '${tools.length} tools · in:${conv?.inputTokens ?? 0} · cache:${conv?.cacheHitPercent ?? 0}% · out:${conv?.outputTokens ?? 0}',
                                    style: NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 10,
                                    ),
                                  ),
                                  const Spacer(),
                                  InkWell(
                                    onTap: _openExternalMcp,
                                    child: Text(
                                      'MCP (${widget.viewModel.mcpServers.length})',
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 10,
                                      ).copyWith(
                                        color: cs.onSurface,
                                        decoration: TextDecoration.underline,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // Chat timeline
                        Expanded(
                          child: messages.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      '${endpoint.label} (${endpoint.model ?? endpoint.kind.shortTag})\n'
                                      'Mode: ${endpoint.executionMode.label} · ${tools.length} tools ready',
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
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (_pendingAttachments.isNotEmpty) ...[
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      for (var i = 0;
                                          i < _pendingAttachments.length;
                                          i++)
                                        InputChip(
                                          avatar: Icon(
                                            _pendingAttachments[i].isImage
                                                ? Icons.image_outlined
                                                : Icons.description_outlined,
                                            size: 14,
                                          ),
                                          label: Text(
                                            _pendingAttachments[i].name,
                                            style: NoklyrTheme.monoStyle(
                                              context,
                                              fontSize: 10,
                                            ).copyWith(color: cs.onSurface),
                                          ),
                                          onDeleted: () => setState(
                                            () => _pendingAttachments.removeAt(i),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                ],
                                Row(
                                  children: [
                                    IconButton(
                                      tooltip: 'Attach image or file',
                                      onPressed: _pickAttachment,
                                      icon: const Icon(
                                        Icons.attach_file,
                                        size: 20,
                                      ),
                                    ),
                                    Expanded(
                                      child: TextField(
                                        controller: _inputCtrl,
                                        textInputAction: TextInputAction.send,
                                        onSubmitted: (_) => _send(),
                                        decoration: InputDecoration(
                                          hintText:
                                              'Message ${endpoint.label}...',
                                          isDense: true,
                                          border: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (widget.viewModel.isStreaming)
                                      OutlinedButton(
                                        onPressed:
                                            widget.viewModel.stopStreaming,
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
                  message.toolInput!,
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
                      ? 'CONFIRM'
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
