import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/share_intake_service.dart';
import 'package:noklyr/data/services/tool_result_formatter.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';
import 'package:noklyr/ui/features/agent/views/external_mcp_servers_view.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';
import 'package:noklyr/ui/features/agent/widgets/app_memory_badge.dart';
import 'package:noklyr/ui/features/agent/widgets/turn_activity_card.dart';
import 'package:noklyr/ui/features/agent/widgets/turn_timeline_grouper.dart';

/// Full Mobile AI Agent Harness UI:
/// - 1-tap Conversations sheet (resume, rename, new thread, delete)
/// - Antigravity-style Execution Mode pill (Policy / Ask / Auto) in header
/// - Live Token & Prompt Cache hit % bar + Context Compaction
/// - External MCP Servers & Assistant management
class AgentView extends StatefulWidget {
  const AgentView({
    super.key,
    required this.viewModel,
    this.mlKitToolsService,
    this.wakeWordService,
    this.shareIntakeService,
  });

  final AgentViewModel viewModel;
  final MlKitToolsService? mlKitToolsService;
  final WakeWordService? wakeWordService;
  final ShareIntakeService? shareIntakeService;

  @override
  State<AgentView> createState() => _AgentViewState();
}

class _AgentViewState extends State<AgentView> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final List<AgentAttachment> _pendingAttachments = [];
  bool _isListening = false;

  @override
  void initState() {
    super.initState();
    widget.wakeWordService?.pendingTrigger.addListener(_onPendingTrigger);
    widget.shareIntakeService?.pendingShare.addListener(_onPendingShare);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleAssistTrigger();
      _handleShareTrigger();
    });
  }

  @override
  void didUpdateWidget(covariant AgentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wakeWordService != widget.wakeWordService) {
      oldWidget.wakeWordService?.pendingTrigger.removeListener(_onPendingTrigger);
      widget.wakeWordService?.pendingTrigger.addListener(_onPendingTrigger);
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleAssistTrigger());
    }
    if (oldWidget.shareIntakeService != widget.shareIntakeService) {
      oldWidget.shareIntakeService?.pendingShare.removeListener(_onPendingShare);
      widget.shareIntakeService?.pendingShare.addListener(_onPendingShare);
      WidgetsBinding.instance.addPostFrameCallback((_) => _handleShareTrigger());
    }
  }

  @override
  void dispose() {
    widget.wakeWordService?.pendingTrigger.removeListener(_onPendingTrigger);
    widget.shareIntakeService?.pendingShare.removeListener(_onPendingShare);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onPendingTrigger() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleAssistTrigger());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onPendingShare() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleShareTrigger());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _handleShareTrigger() {
    if (!mounted) return;
    final payload = widget.shareIntakeService?.takePendingShare();
    if (payload == null || payload.isEmpty) return;

    final sharedText = payload.composedText.trim();
    if (sharedText.isNotEmpty) {
      final existing = _inputCtrl.text.trim();
      final next = existing.isEmpty ? sharedText : '$existing\n$sharedText';
      _inputCtrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }

    final added = <AgentAttachment>[];
    for (final sf in payload.files) {
      try {
        if (sf.path.isEmpty) continue;
        final file = File(sf.path);
        if (!file.existsSync()) continue;
        var bytes = file.readAsBytesSync();
        if (!sf.isImage) {
          final text = utf8.decode(bytes, allowMalformed: true);
          if (text.length > 32000) {
            bytes = utf8.encode(ToolResultFormatter.headTailTruncate(text, 32000));
          }
        }
        added.add(
          AgentAttachment(
            name: sf.name,
            mimeType: sf.mimeType,
            base64Data: base64Encode(bytes),
            isImage: sf.isImage,
          ),
        );
        if (sf.path.contains('${Platform.pathSeparator}shared${Platform.pathSeparator}')) {
          try {
            file.deleteSync();
          } catch (_) {}
        }
      } catch (_) {}
    }

    if (!mounted) return;
    if (added.isNotEmpty) {
      setState(() => _pendingAttachments.addAll(added));
    }
  }

  Future<void> _handleAssistTrigger() async {
    if (!mounted) return;
    final event = widget.wakeWordService?.takePendingTrigger();
    if (event == null) return;
    final command = event.command.trim();
    if (command.isNotEmpty) {
      _inputCtrl.value = TextEditingValue(
        text: command,
        selection: TextSelection.collapsed(offset: command.length),
      );
      if (widget.viewModel.selectedEndpoint != null &&
          !widget.viewModel.isStreaming) {
        await _send();
      }
      return;
    }
    if (event.autoListen) {
      await _toggleVoiceInput(autoSend: true);
    }
  }

  Future<void> _toggleVoiceInput({bool autoSend = false}) async {
    final voice = widget.mlKitToolsService ?? MlKitToolsService();
    if (_isListening) {
      try {
        await voice.stopListening();
      } catch (_) {}
      if (mounted) {
        setState(() => _isListening = false);
      }
      return;
    }

    setState(() => _isListening = true);
    try {
      final transcript = (await voice.listenOnce(
        locale: 'fr-FR',
        allowedLocales: const ['fr-FR', 'en-US'],
      )).trim();
      if (!mounted) return;
      setState(() => _isListening = false);
      if (transcript.isEmpty) return;

      final existing = _inputCtrl.text.trim();
      final nextText = existing.isEmpty ? transcript : '$existing $transcript';
      _inputCtrl.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextText.length),
      );
      if (autoSend &&
          widget.viewModel.selectedEndpoint != null &&
          !widget.viewModel.isStreaming) {
        await _send();
      }
    } on MissingPluginException {
      if (mounted) setState(() => _isListening = false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isListening = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Dictée vocale indisponible : $e'),
          duration: const Duration(milliseconds: 2400),
        ),
      );
    }
  }

  Future<void> _pickAttachment() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final file = picked.first;
    final path = file.path;
    if (path == null) return;
    var bytes = await File(path).readAsBytes();
    final lower = file.name.toLowerCase();
    final isImg =
        lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif');
    var mime = lower.endsWith('.png')
        ? 'image/png'
        : lower.endsWith('.webp')
        ? 'image/webp'
        : lower.endsWith('.gif')
        ? 'image/gif'
        : isImg
        ? 'image/jpeg'
        : 'text/plain';

    if (isImg && !lower.endsWith('.gif')) {
      try {
        final compressed = await const MethodChannel(
          'com.noklyr.app/media',
        ).invokeMapMethod<String, dynamic>('compressImage', {
          'bytes': bytes,
          'maxDim': 1280,
          'quality': 82,
        });
        final nextBytes = compressed?['bytes'];
        if (nextBytes is Uint8List && nextBytes.isNotEmpty) {
          bytes = nextBytes;
        }
        final nextMime = compressed?['mimeType']?.toString();
        if (nextMime != null && nextMime.isNotEmpty) {
          mime = nextMime;
        }
      } catch (_) {}
    } else if (!isImg) {
      final text = utf8.decode(bytes, allowMalformed: true);
      if (text.length > 32000) {
        bytes = utf8.encode(ToolResultFormatter.headTailTruncate(text, 32000));
      }
    }

    if (!mounted) return;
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

  Future<void> _triggerManualCompaction() async {
    final ok = await widget.viewModel.compactConversation();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Context compacted · earlier turns summarized'
              : 'Nothing to compact yet (need at least 2 turns or multiple tool steps)',
        ),
        duration: const Duration(milliseconds: 2200),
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
    final compactionModelCtrl = TextEditingController(
      text: ep.compactionModel ?? '',
    );
    final maxStepsCtrl = TextEditingController(
      text: ep.maxSteps > 0 ? '${ep.maxSteps}' : '',
    );
    final defaultWindow = ContextMeter.defaultWindowFor(ep);
    final window = ContextMeter.windowFor(ep);
    final used = conv?.contextPromptTokens ?? 0;
    final isLocal = ep.kind == AgentBackendKind.localOnDevice;
    var autoCompact = ep.autoCompactEnabled;
    var thresholdPct = ep.autoCompactThresholdPercent.clamp(10, 95);
    var responseStyle = ep.responseStyle;
    final savings = ContextMeter.estimateSavings(
      conv,
      widget.viewModel.messages,
      AgentClientService.compactToolOutputForRemote,
    );
    final presets = isLocal
        ? const <(String, int?)>[
            ('Auto', null),
            ('2k', 2048),
            ('4k', 4096),
            ('8k', 8192),
          ]
        : const <(String, int?)>[
            ('Auto', null),
            ('64k', 64000),
            ('128k', 128000),
            ('200k', 200000),
            ('256k', 256000),
            ('512k', 512000),
            ('1M', 1000000),
            ('2M', 2000000),
          ];
    try {
      await showNoklyrSheet<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final mono = NoklyrTheme.monoStyle(ctx, fontSize: 11.5);
            final cs = Theme.of(ctx).colorScheme;
            final sem = NoklyrTheme.semantic(ctx);
            final parsedInput = int.tryParse(ctrl.text.trim());
            final effectiveWindow = (parsedInput != null && parsedInput >= 512)
                ? parsedInput
                : defaultWindow;
            final triggerTokens = (effectiveWindow * thresholdPct / 100)
                .round();
            return SingleChildScrollView(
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
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      minHeight: 5,
                      value: window > 0 ? (used / window).clamp(0.0, 1.0) : 0,
                    ),
                  ),
                  if (savings.totalSavedTokens > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Token savings: ~${ContextMeter.short(savings.totalSavedTokens)} tok '
                      '(cache:${ContextMeter.short(savings.cacheReadTokens)} · '
                      'compact:${ContextMeter.short(savings.compressionSavedTokens)} · '
                      'pruned:${ContextMeter.short(savings.prunedSavedTokens)})',
                      style: mono.copyWith(color: sem.success),
                    ),
                  ],
                  const SizedBox(height: 8),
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
                        : autoCompact
                        ? 'Auto-compaction at $thresholdPct% (${ContextMeter.short(triggerTokens)} tok): older turns are summarized by the model, they stay visible here.'
                        : 'Auto-compaction is off (older turns are only summarized when you tap Compact now).',
                    style: mono,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: ctrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setModalState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Context window (tokens)',
                      hintText: 'auto (${ContextMeter.short(defaultWindow)})',
                      helperText: 'Leave empty for automatic',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (label, tokens) in presets)
                        ChoiceChip(
                          label: Text(
                            label,
                            style: NoklyrTheme.monoStyle(
                              ctx,
                              fontSize: 11,
                            ).copyWith(
                              color: (tokens == null
                                      ? (parsedInput == null ||
                                          parsedInput < 512)
                                      : parsedInput == tokens)
                                  ? cs.onPrimary
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                          selected: tokens == null
                              ? (parsedInput == null || parsedInput < 512)
                              : parsedInput == tokens,
                          selectedColor: cs.primary,
                          onSelected: (_) => setModalState(
                            () => ctrl.text = tokens == null ? '' : '$tokens',
                          ),
                        ),
                    ],
                  ),
                  if (!isLocal) ...[
                    const SizedBox(height: 12),
                    Text('Response style', style: mono),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ResponseStyle>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: ResponseStyle.concise,
                            label: Text('Concise'),
                          ),
                          ButtonSegment(
                            value: ResponseStyle.normal,
                            label: Text('Normal'),
                          ),
                          ButtonSegment(
                            value: ResponseStyle.detailed,
                            label: Text('Detailed'),
                          ),
                        ],
                        selected: {responseStyle},
                        onSelectionChanged: (s) =>
                            setModalState(() => responseStyle = s.first),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Auto-compaction'),
                      subtitle: Text(
                        autoCompact
                            ? 'At $thresholdPct% (${ContextMeter.short(triggerTokens)} tokens) + on overflow'
                            : 'Disabled · manual compact only',
                        style: mono,
                      ),
                      value: autoCompact,
                      onChanged: (v) => setModalState(() => autoCompact = v),
                    ),
                    if (autoCompact) ...[
                      Slider(
                        min: 10,
                        max: 95,
                        divisions: 17,
                        value: thresholdPct.toDouble(),
                        label: '$thresholdPct%',
                        onChanged: (v) => setModalState(
                          () => thresholdPct = (v / 5).round() * 5,
                        ),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final p in const [20, 50, 75, 80, 90])
                            ChoiceChip(
                              label: Text(
                                '$p%',
                                style: NoklyrTheme.monoStyle(
                                  ctx,
                                  fontSize: 11,
                                ).copyWith(
                                  color: thresholdPct == p
                                      ? cs.onPrimary
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                              selected: thresholdPct == p,
                              selectedColor: cs.primary,
                              onSelected: (_) =>
                                  setModalState(() => thresholdPct = p),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: compactionModelCtrl,
                      style: mono.copyWith(color: cs.onSurface),
                      decoration: const InputDecoration(
                        labelText: 'Compaction model (optional)',
                        hintText: 'same as assistant (e.g. deepseek-chat)',
                        helperText:
                            'Use a cheaper/faster model to summarize older turns',
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: maxStepsCtrl,
                    keyboardType: TextInputType.number,
                    style: mono.copyWith(color: cs.onSurface),
                    decoration: const InputDecoration(
                      labelText: 'Safety step limit (0 = unlimited)',
                      hintText: 'unlimited (stop / anti-loop active)',
                      helperText:
                          'Leave empty or 0 for unlimited turns with loop guard',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _triggerManualCompaction();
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
                            final stepsParsed = int.tryParse(
                              maxStepsCtrl.text.trim(),
                            );
                            widget.viewModel.setContextSettings(
                              contextWindow: v != null && v >= 512 ? v : null,
                              updateContextWindow: true,
                              autoCompactEnabled: isLocal ? null : autoCompact,
                              autoCompactThresholdPercent:
                                  isLocal ? null : thresholdPct,
                              responseStyle: isLocal ? null : responseStyle,
                              compactionModel:
                                  isLocal ? null : compactionModelCtrl.text,
                              updateCompactionModel: !isLocal,
                              maxSteps: stepsParsed != null && stepsParsed >= 0
                                  ? stepsParsed
                                  : 0,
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
        ),
      );
    } finally {
      ctrl.dispose();
      compactionModelCtrl.dispose();
      maxStepsCtrl.dispose();
    }
  }

  Future<void> _showModelPickerSheet() async {
    final ep = widget.viewModel.selectedEndpoint;
    if (ep == null || ep.kind == AgentBackendKind.remoteGateway) return;

    List<RemoteModelInfo> models = const [];
    String? error;
    bool loading = true;
    String filter = '';

    await showNoklyrSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          if (loading && models.isEmpty && error == null) {
            widget.viewModel
                .fetchAvailableModelsInfo(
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
                      (m) => m.id.toLowerCase().contains(filter.toLowerCase()),
                    )
                    .toList();

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Select Model (${ep.label})',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              TextField(
                onChanged: (v) => setModalState(() => filter = v),
                style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                decoration: const InputDecoration(
                  hintText: 'Filter models...',
                  prefixIcon: Icon(Icons.search, size: 18),
                ),
              ),
              const SizedBox(height: 10),
              if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: NoklyrErrorBanner(message: error!),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: visible.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (ctx, i) {
                      final m = visible[i];
                      final selected = ep.model == m.id;
                      final cs = Theme.of(ctx).colorScheme;
                      return ListTile(
                        dense: true,
                        selected: selected,
                        title: Text(
                          m.id,
                          style: NoklyrTheme.monoStyle(ctx, fontSize: 12)
                              .copyWith(color: cs.onSurface),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (m.contextWindow != null)
                              NoklyrStatusPill(
                                label: ContextMeter.short(m.contextWindow!),
                              ),
                            if (selected) ...[
                              if (m.contextWindow != null)
                                const SizedBox(width: 6),
                              Icon(
                                Icons.check,
                                size: 18,
                                color: NoklyrTheme.semantic(ctx).accent,
                              ),
                            ],
                          ],
                        ),
                        onTap: () async {
                          await widget.viewModel.updateSelectedModel(
                            m.id,
                            detectedContextWindow: m.contextWindow,
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showConversationsSheet() async {
    await showNoklyrSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: widget.viewModel,
        builder: (ctx, _) {
          final convs = widget.viewModel.conversations;
          final activeId = widget.viewModel.selectedConversation?.id;

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    'Conversations',
                    style: Theme.of(ctx).textTheme.titleMedium,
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
                        vertical: 7,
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
                      _triggerManualCompaction();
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
          body: SafeArea(
            top: false,
            child: widget.viewModel.isLoading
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
                              Expanded(
                                child: InkWell(
                                  onTap: _showContextSheet,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      '${endpoint.usesCodeMode ? 'Code · ' : ''}${tools.length} tools · ctx:${ContextMeter.short(conv?.contextPromptTokens ?? 0)}/${ContextMeter.short(ContextMeter.windowFor(endpoint))} · cache:${conv?.cacheHitPercent ?? 0}% · out:${ContextMeter.short(conv?.outputTokens ?? 0)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              NoklyrStatusPill(
                                label:
                                    'MCP (${widget.viewModel.mcpServers.length})',
                                tone: widget.viewModel.mcpServers.isNotEmpty
                                    ? NoklyrTone.accent
                                    : NoklyrTone.neutral,
                                onTap: _openExternalMcp,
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

                    // Chat timeline (editorial full-width layout with condensed turn activity)
                    Expanded(
                      child: messages.isEmpty && !widget.viewModel.isStreaming
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  '${endpoint.label} (${endpoint.model ?? endpoint.kind.shortTag})\n'
                                  'Mode: ${endpoint.executionMode.label}${endpoint.usesCodeMode ? ' · Code Mode' : ''} · ${tools.length} tools ready',
                                  textAlign: TextAlign.center,
                                  style: NoklyrTheme.monoStyle(
                                    context,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            )
                          : Builder(
                              builder: (context) {
                                final timeline = TurnTimelineGrouper.group(
                                  messages,
                                  isStreaming: widget.viewModel.isStreaming,
                                  liveThinkingText:
                                      widget.viewModel.liveThinkingText,
                                  liveStatus: widget.viewModel.streamingStatus,
                                  runStartedAt: widget.viewModel.runStartedAt,
                                );
                                final lastTurnWithOutputIdx = timeline
                                    .lastIndexWhere(
                                      (item) =>
                                          item is AssistantTurnTimelineItem &&
                                          item.finalAssistantMessage != null,
                                    );
                                final totalTok =
                                    (conv?.inputTokens ?? 0) +
                                    (conv?.cacheReadTokens ?? 0) +
                                    (conv?.cacheCreationTokens ?? 0) +
                                    (conv?.outputTokens ?? 0);

                                return ListView.separated(
                                  controller: _scrollCtrl,
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    14,
                                    14,
                                    18,
                                  ),
                                  itemCount: timeline.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 14),
                                  itemBuilder: (context, index) {
                                    final item = timeline[index];
                                    return switch (item) {
                                      UserTimelineItem(:final message) =>
                                        EditorialUserCard(message: message),
                                      CompactionTimelineItem(:final message) =>
                                        CompactionDivider(message: message),
                                      AssistantTurnTimelineItem() =>
                                        TurnActivityView(
                                          key: ValueKey('turn_${item.turnKey}'),
                                          turn: item,
                                          assistantName: endpoint.label,
                                          footerMeta:
                                              (index ==
                                                      lastTurnWithOutputIdx &&
                                                  totalTok > 0)
                                              ? 'Σ ${ContextMeter.short(totalTok)} tok billed · ${conv?.cacheHitPercent ?? 0}% cache'
                                              : null,
                                          onApprovalDecision: (app, ok) =>
                                              widget.viewModel
                                                  .respondToApproval(
                                                    app,
                                                    approved: ok,
                                                  ),
                                        ),
                                    };
                                  },
                                );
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
                      toolModeLabel:
                          (endpoint.kind == AgentBackendKind.anthropic ||
                              endpoint.kind ==
                                  AgentBackendKind.openAiCompatible)
                          ? endpoint.toolCallingMode.label
                          : null,
                      contextPercent: ContextMeter.percent(conv, endpoint),
                      autoCompactThresholdPercent:
                          (endpoint.kind != AgentBackendKind.localOnDevice &&
                              endpoint.autoCompactEnabled)
                          ? endpoint.autoCompactThresholdPercent
                          : null,
                      isStreaming: widget.viewModel.isStreaming,
                      pendingAttachments: _pendingAttachments,
                      onRemoveAttachment: (i) =>
                          setState(() => _pendingAttachments.removeAt(i)),
                      onPickAttachment: _pickAttachment,
                      isListening: _isListening,
                      onToggleVoice: () => _toggleVoiceInput(),
                      onTapModel:
                          endpoint.kind == AgentBackendKind.remoteGateway
                          ? null
                          : _showModelPickerSheet,
                      onCycleMode:
                          endpoint.kind == AgentBackendKind.remoteGateway
                          ? null
                          : widget.viewModel.cycleExecutionMode,
                      onToggleToolMode:
                          (endpoint.kind == AgentBackendKind.anthropic ||
                              endpoint.kind ==
                                  AgentBackendKind.openAiCompatible)
                          ? widget.viewModel.toggleToolCallingMode
                          : null,
                      onTapContext: _showContextSheet,
                      onSend: _send,
                      onStop: widget.viewModel.stopStreaming,
                    ),
                  ],
                ),
          ),
        );
      },
    );
  }
}
