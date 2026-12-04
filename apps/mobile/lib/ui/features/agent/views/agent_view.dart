import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/compactor.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';
import 'package:noklyr/ui/features/agent/views/external_mcp_servers_view.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';
import 'package:noklyr/ui/features/agent/widgets/app_memory_badge.dart';

/// Full Mobile AI Agent Harness UI:
/// - 1-tap Conversations sheet (resume, rename, new thread, delete)
/// - Antigravity-style Execution Mode pill (Policy / Ask / Auto) in header
/// - Live Token & Prompt Cache hit % bar + Context Compaction
/// - External MCP Servers & Assistant management
class AgentView extends StatefulWidget {
  const AgentView({super.key, required this.viewModel});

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
    final isImg =
        lower.endsWith('.png') ||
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

  /// Context details: usage vs window, window setting, compaction.
  Future<void> _showContextSheet() async {
    final ep = widget.viewModel.selectedEndpoint;
    final conv = widget.viewModel.selectedConversation;
    if (ep == null) return;
    final ctrl = TextEditingController(
      text: (ep.contextWindow ?? 0) > 0 ? '${ep.contextWindow}' : '',
    );
    final window = ContextMeter.windowFor(ep);
    final used = conv?.contextPromptTokens ?? 0;
    final isLocal = ep.kind == AgentBackendKind.localOnDevice;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final mono = NoklyrTheme.monoStyle(ctx, fontSize: 11.5);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Context', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 10),
              Text(
                'Last prompt: ${ContextMeter.short(used)} / '
                '${ContextMeter.short(window)} tokens '
                '(${ContextMeter.percent(conv, ep)}%)',
                style: mono,
              ),
              Text(
                'Window: ${(ep.contextWindow ?? 0) > 0
                    ? 'set on this assistant'
                    : isLocal
                    ? 'on-device engine'
                    : 'automatic for ${ep.model ?? 'this model'}'}',
                style: mono,
              ),
              Text(
                isLocal
                    ? 'On-device prompts are fitted automatically (no auto-compaction).'
                    : 'Auto-compaction at ${(Compactor.autoThreshold * 100).round()}%: older turns are summarized by the model, they stay visible here.',
                style: mono,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Context window (tokens)',
                  hintText: 'auto (${ContextMeter.short(window)})',
                  helperText: 'Leave empty for automatic',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        widget.viewModel.compactConversation();
                      },
                      icon: const Icon(Icons.compress, size: 18),
                      label: const Text('Compact now'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        final v = int.tryParse(ctrl.text.trim());
                        widget.viewModel.setContextWindow(
                          v != null && v >= 512 ? v : null,
                        );
                        Navigator.pop(ctx);
                      },
                      child: const Text('Save'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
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
                })
                .catchError((Object e) {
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
                    .where(
                      (m) => m.toLowerCase().contains(filter.toLowerCase()),
                    )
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
                      style: Theme.of(ctx).textTheme.titleMedium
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
                            style: NoklyrTheme.monoStyle(
                              ctx,
                              fontSize: 11,
                            ).copyWith(color: Theme.of(ctx).colorScheme.error),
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
                                      color: Theme.of(ctx)
                                          .colorScheme
                                          .onSurface,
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
                        style: Theme.of(ctx).textTheme.titleMedium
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
                            'ctx:${ContextMeter.short(c.contextPromptTokens)} · cache:${c.cacheHitPercent}% · Σin:${ContextMeter.short(c.inputTokens + c.cacheReadTokens + c.cacheCreationTokens)} · out:${ContextMeter.short(c.outputTokens)}',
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
                  badge: 'OpenAI · Anthropic · Local · WS',
                  title: 'No assistant configured',
                  subtitle: 'Add DeepSeek, Ollama, Anthropic, OpenAI-compatible API, an On-Device Gemma (.task) model, or a Remote Gateway. Link SSH, S3, Web Search, Scripts, and External MCP tools directly on your phone.',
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
                        border: Border(bottom: BorderSide(color: cs.outline)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.viewModel.endpoints.length > 1) ...[
                            SizedBox(
                              height: 32,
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
                                      '${ep.label} · ${ep.kind.shortTag}',
                                      style:
                                          NoklyrTheme.monoStyle(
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
                                    onSelected: (_) =>
                                        widget.viewModel.selectEndpoint(ep.id),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 6),
                          ],
                          Row(
                            children: [
                              Text(
                                '${tools.length} tools · ctx:${ContextMeter.short(conv?.contextPromptTokens ?? 0)}/${ContextMeter.short(ContextMeter.windowFor(endpoint))} · cache:${conv?.cacheHitPercent ?? 0}% · out:${ContextMeter.short(conv?.outputTokens ?? 0)}',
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
                                  style:
                                      NoklyrTheme.monoStyle(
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
                          if (endpoint.kind == AgentBackendKind.localOnDevice)
                            const Padding(
                              padding: EdgeInsets.only(top: 2),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: AppMemoryBadge(),
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Chat timeline (editorial full-width layout)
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
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                14,
                                14,
                                18,
                              ),
                              itemCount:
                                  messages.length +
                                  (widget.viewModel.isStreaming &&
                                          (messages.isEmpty ||
                                              messages.last.role !=
                                                  AgentMessageRole.assistant)
                                      ? 1
                                      : 0),
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 14),
                              itemBuilder: (context, index) {
                                if (index >= messages.length) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      children: [
                                        const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 1.8,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            endpoint.kind ==
                                                    AgentBackendKind
                                                        .localOnDevice
                                                ? '${endpoint.label} · Loading / thinking...'
                                                : '${endpoint.label} · Thinking...',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: NoklyrTheme.monoStyle(
                                              context,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }
                                final msg = messages[index];
                                final isLastAssistant =
                                    msg.role == AgentMessageRole.assistant &&
                                    index ==
                                        messages.lastIndexWhere(
                                          (m) =>
                                              m.role ==
                                              AgentMessageRole.assistant,
                                        );
                                // Billing totals of the whole thread (all
                                // loop steps), distinct from the context.
                                final totalTok =
                                    (conv?.inputTokens ?? 0) +
                                    (conv?.cacheReadTokens ?? 0) +
                                    (conv?.cacheCreationTokens ?? 0) +
                                    (conv?.outputTokens ?? 0);
                                final footerMeta =
                                    isLastAssistant && totalTok > 0
                                    ? 'Σ ${ContextMeter.short(totalTok)} tok billed · ${conv?.cacheHitPercent ?? 0}% cache'
                                    : null;

                                return switch (msg.role) {
                                  AgentMessageRole.user => EditorialUserCard(
                                    message: msg,
                                  ),
                                  AgentMessageRole.assistant =>
                                    EditorialAssistantTurn(
                                      message: msg,
                                      assistantName: endpoint.label,
                                      footerMeta: footerMeta,
                                    ),
                                  AgentMessageRole.tool =>
                                    CollapsibleToolInspector(
                                      key: ValueKey(msg.id),
                                      message: msg,
                                    ),
                                  AgentMessageRole.approval =>
                                    EditorialApprovalInspector(
                                      key: ValueKey(msg.id),
                                      message: msg,
                                      onDecide: (approved) =>
                                          widget.viewModel.respondToApproval(
                                            msg,
                                            approved: approved,
                                          ),
                                    ),
                                  AgentMessageRole.compaction =>
                                    CompactionDivider(message: msg),
                                };
                              },
                            ),
                    ),

                    if (widget.viewModel.error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                        child: NoklyrErrorBanner(
                          message: widget.viewModel.error!,
                        ),
                      ),

                    // Docked single-box obsidian composer
                    DockedAgentComposer(
                      controller: _inputCtrl,
                      modelLabel: endpoint.model ?? endpoint.kind.shortTag,
                      executionModeLabel: endpoint.executionMode.label,
                      contextPercent: ContextMeter.percent(conv, endpoint),
                      isStreaming: widget.viewModel.isStreaming,
                      pendingAttachments: _pendingAttachments,
                      onRemoveAttachment: (i) =>
                          setState(() => _pendingAttachments.removeAt(i)),
                      onPickAttachment: _pickAttachment,
                      onTapModel:
                          endpoint.kind == AgentBackendKind.remoteGateway
                          ? null
                          : _showModelPickerSheet,
                      onCycleMode:
                          endpoint.kind == AgentBackendKind.remoteGateway
                          ? null
                          : widget.viewModel.cycleExecutionMode,
                      onTapContext: _showContextSheet,
                      onSend: _send,
                      onStop: widget.viewModel.stopStreaming,
                    ),
                  ],
                ),
        );
      },
    );
  }
}
