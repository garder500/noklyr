import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/share_intake_service.dart';
import 'package:noklyr/data/services/tool_result_formatter.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/data/skills/skill_models.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';
import 'package:noklyr/ui/features/agent/views/agent_conversation_sheet.dart';
import 'package:noklyr/ui/features/agent/views/external_mcp_servers_view.dart';
import 'package:noklyr/ui/features/artifacts/views/artifacts_view.dart';
import 'package:noklyr/ui/features/sandbox/views/sandbox_runtimes_view.dart';
import 'package:noklyr/ui/features/skills/views/skills_view.dart';
import 'package:noklyr/ui/features/soul/views/soul_editor_view.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';
import 'package:noklyr/ui/features/agent/widgets/app_memory_badge.dart';
import 'package:noklyr/ui/features/agent/widgets/plan_question_card.dart';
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
    this.artifactsRepository,
  });

  final AgentViewModel viewModel;
  final MlKitToolsService? mlKitToolsService;
  final WakeWordService? wakeWordService;
  final ShareIntakeService? shareIntakeService;
  final ArtifactsRepository? artifactsRepository;

  @override
  State<AgentView> createState() => _AgentViewState();
}

class _AgentViewState extends State<AgentView> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final List<AgentAttachment> _pendingAttachments = [];
  bool _isListening = false;

  /// True while the reader is parked at the bottom: new content follows.
  bool _stickToBottom = true;
  bool _loadingOlder = false;
  List<SkillDocument> _slashSkills = const [];
  bool _slashLoaded = false;

  @override
  void initState() {
    super.initState();
    widget.shareIntakeService?.pendingShare.addListener(_onPendingShare);
    _scrollCtrl.addListener(_onScroll);
    _inputCtrl.addListener(_onInputChanged);
    // Assist triggers are owned by NoklyrShell: it opens the assistant overlay,
    // which is the assistant UI. Consuming the one-shot trigger here would steal
    // it from the shell at cold start (thread filled, no overlay, no tab switch).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleShareTrigger();
    });
  }

  /// Pull the next page of history when the reader reaches the top. Only when
  /// they scrolled away from the bottom, so the initial layout (which jumps to
  /// the newest message) never triggers a cascade of loads.
  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (!_stickToBottom &&
        pos.extentBefore < 240 &&
        widget.viewModel.hasOlderMessages) {
      _loadOlderMessages();
    }
  }

  /// A scroll gesture ended: that is the only moment we decide whether the
  /// reader wants to follow the bottom. Viewport resizes (keyboard) also move
  /// the offset, so deriving stickiness from the position alone would drop the
  /// follow mode as soon as the keyboard opens.
  bool _onScrollNotification(ScrollNotification n) {
    // The list measures lazily: maxScrollExtent grows after the first frame, so
    // a single jump at build time lands mid-thread. Follow the metrics while the
    // reader is in "stick" mode (this also covers the keyboard opening).
    if (n is ScrollMetricsNotification) {
      if (!_stickToBottom || !n.metrics.hasContentDimensions) return false;
      if (n.metrics.extentAfter <= 0) return false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollCtrl.hasClients || !_stickToBottom) return;
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      });
      return false;
    }
    if (n is! ScrollEndNotification || !_scrollCtrl.hasClients) return false;
    final pos = _scrollCtrl.position;
    final atBottom = pos.extentAfter < 80;
    if (atBottom != _stickToBottom) {
      setState(() => _stickToBottom = atBottom);
    }
    if (!atBottom &&
        pos.extentBefore < 240 &&
        widget.viewModel.hasOlderMessages) {
      _loadOlderMessages();
    }
    return false;
  }

  Future<void> _loadOlderMessages() async {
    if (_loadingOlder || !widget.viewModel.hasOlderMessages) return;
    _loadingOlder = true;
    final before = _scrollCtrl.hasClients
        ? _scrollCtrl.position.maxScrollExtent
        : 0.0;
    final offset = _scrollCtrl.hasClients ? _scrollCtrl.offset : 0.0;
    await widget.viewModel.loadOlderMessages();
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && _scrollCtrl.hasClients) {
      // Prepending grows the list above the viewport: keep the reader in place.
      final after = _scrollCtrl.position.maxScrollExtent;
      _scrollCtrl.jumpTo(offset + (after - before));
    }
    _loadingOlder = false;
  }

  /// Keep the newest content visible while it streams in (and when the keyboard
  /// opens), but never fight a user who scrolled up to read.
  void _keepBottomVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients || !_stickToBottom) return;
      _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
    });
  }

  @override
  void didUpdateWidget(covariant AgentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shareIntakeService != widget.shareIntakeService) {
      oldWidget.shareIntakeService?.pendingShare.removeListener(
        _onPendingShare,
      );
      widget.shareIntakeService?.pendingShare.addListener(_onPendingShare);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _handleShareTrigger(),
      );
    }
  }

  @override
  void dispose() {
    widget.shareIntakeService?.pendingShare.removeListener(_onPendingShare);
    _scrollCtrl.removeListener(_onScroll);
    _inputCtrl.removeListener(_onInputChanged);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    final text = _inputCtrl.text.trimLeft();
    if (text.startsWith('/') && !text.contains(' ') && !_slashLoaded) {
      _slashLoaded = true;
      widget.viewModel.listEnabledSkills().then((list) {
        if (!mounted) return;
        setState(() => _slashSkills = list);
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  List<SkillDocument> _matchingSlashSkills() {
    final raw = _inputCtrl.text.trimLeft();
    if (!raw.startsWith('/') || raw.contains(' ')) return const [];
    final needle = raw.substring(1).toLowerCase();
    return [
      for (final s in _slashSkills)
        if (s.meta.slug.toLowerCase().startsWith(needle)) s,
    ];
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
            bytes = utf8.encode(
              ToolResultFormatter.headTailTruncate(text, 32000),
            );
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
        if (sf.path.contains(
          '${Platform.pathSeparator}shared${Platform.pathSeparator}',
        )) {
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
        final compressed = await const MethodChannel('com.noklyr.app/media')
            .invokeMapMethod<String, dynamic>('compressImage', {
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

  void _openEditEndpoint(AgentEndpoint endpoint) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddAgentEndpointView(
          viewModel: widget.viewModel,
          initialEndpoint: endpoint,
        ),
      ),
    );
  }

  Future<void> _setDefaultEndpoint(AgentEndpoint endpoint) async {
    await widget.viewModel.setDefaultEndpoint(endpoint.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Assistant par défaut : ${endpoint.label}')),
    );
  }

  Future<void> _confirmDeleteEndpoint(AgentEndpoint endpoint) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer l’assistant ?'),
        content: Text(
          '« ${endpoint.label} » et ses conversations seront supprimés. '
          'Cette action est irréversible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.viewModel.deleteEndpointById(endpoint.id);
  }

  /// Per-assistant actions: edit, set as default, delete.
  Future<void> _showEndpointActions(AgentEndpoint endpoint) async {
    final isDefault = widget.viewModel.isDefaultEndpoint(endpoint.id);
    final action = await showNoklyrSheet<String>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              endpoint.label,
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Modifier'),
            onTap: () => Navigator.of(ctx).pop('edit'),
          ),
          ListTile(
            leading: const Icon(Icons.star_outline),
            title: const Text('Définir par défaut'),
            enabled: !isDefault,
            onTap: () => Navigator.of(ctx).pop('default'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Supprimer'),
            onTap: () => Navigator.of(ctx).pop('delete'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'edit':
        _openEditEndpoint(endpoint);
      case 'default':
        await _setDefaultEndpoint(endpoint);
      case 'delete':
        await _confirmDeleteEndpoint(endpoint);
    }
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
          ok ? 'Context compacted · earlier turns summarized' : 'Nothing to compact yet (need at least 2 turns or multiple tool steps)',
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
    final visionModelCtrl = TextEditingController(
      text: ep.visionModel ?? '',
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
    var enableVisualPreview = ep.enableVisualPreview;
    final visionEndpoint = ep.visionEndpointId != null
        ? widget.viewModel.endpoints
              .where((e) => e.id == ep.visionEndpointId)
              .firstOrNull
        : null;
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
                            style: NoklyrTheme.monoStyle(ctx, fontSize: 11)
                                .copyWith(
                                  color:
                                      (tokens == null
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
                                style: NoklyrTheme.monoStyle(ctx, fontSize: 11)
                                    .copyWith(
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
                        helperText: 'Use a cheaper/faster model to summarize older turns',
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('WebView visual preview'),
                    subtitle: Text(
                      visionEndpoint != null
                          ? 'Reviewer: ${visionEndpoint.label}'
                          : 'Reviewer: same assistant (${ep.visionModel?.isNotEmpty == true ? ep.visionModel : (ep.model ?? ep.kind.shortTag)})',
                      style: mono,
                    ),
                    value: enableVisualPreview,
                    onChanged: (v) =>
                        setModalState(() => enableVisualPreview = v),
                  ),
                  if (enableVisualPreview) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: visionModelCtrl,
                      style: mono.copyWith(color: cs.onSurface),
                      decoration: const InputDecoration(
                        labelText: 'Vision model (optional)',
                        hintText: 'e.g. gpt-4o, claude-sonnet-4-5',
                        helperText:
                            'Pick dedicated Vision Assistant in "Edit assistant"',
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
                      helperText: 'Leave empty or 0 for unlimited turns with loop guard',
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
                              autoCompactThresholdPercent: isLocal
                                  ? null
                                  : thresholdPct,
                              responseStyle: isLocal ? null : responseStyle,
                              compactionModel: isLocal
                                  ? null
                                  : compactionModelCtrl.text,
                              updateCompactionModel: !isLocal,
                              maxSteps: stepsParsed != null && stepsParsed >= 0
                                  ? stepsParsed
                                  : 0,
                              visionModel: visionModelCtrl.text,
                              updateVisionModel: true,
                              enableVisualPreview: enableVisualPreview,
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
      visionModelCtrl.dispose();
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
                          style: NoklyrTheme.monoStyle(
                            ctx,
                            fontSize: 12,
                          ).copyWith(color: cs.onSurface),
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

  Future<void> _showConversationsSheet() =>
      showAgentConversationSheet(context: context, viewModel: widget.viewModel);

  Future<void> _openSoulEditor() async {
    final soul = widget.viewModel.soulService;
    if (soul == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SoulEditorView(
          soulService: soul,
          skillsService: widget.viewModel.skillsService,
          cockpitRepository: soul.cockpitRepository,
          agentViewModel: widget.viewModel,
        ),
      ),
    );
  }

  Future<void> _openSkillsView() async {
    final skills = widget.viewModel.skillsService;
    if (skills == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SkillsView(
          skillsService: skills,
          onUseSlashCommand: (cmd) {
            _inputCtrl.value = TextEditingValue(
              text: cmd,
              selection: TextSelection.collapsed(offset: cmd.length),
            );
          },
        ),
      ),
    );
    _slashLoaded = false;
    final fresh = await widget.viewModel.listEnabledSkills();
    if (mounted) setState(() => _slashSkills = fresh);
  }

  Future<void> _openSandboxRuntimes() async {
    final mgr = widget.viewModel.sandboxRuntimeManager;
    if (mgr == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SandboxRuntimesView(
          runtimeManager: mgr,
          scriptRunner: widget.viewModel.sandboxService?.scriptRunner,
        ),
      ),
    );
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty && _pendingAttachments.isEmpty) return;

    // `/plan <objectif>` démarre un tour en Mode Plan (lecture seule) : le
    // préfixe est consommé ici, sinon il partirait au modèle comme du texte.
    if (text == '/plan' || text.startsWith('/plan ')) {
      final goal = text.substring('/plan'.length).trim();
      _inputCtrl.clear();
      if (goal.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Décris ton objectif : /plan <ce que tu veux faire>'),
          ),
        );
        return;
      }
      await widget.viewModel.startPlan(goal);
      _stickToBottom = true;
      return;
    }

    final attachments = List<AgentAttachment>.from(_pendingAttachments);
    _inputCtrl.clear();
    setState(() => _pendingAttachments.clear());
    await widget.viewModel.sendPrompt(text, attachments: attachments);
    _stickToBottom = true;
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
        final messages = widget.viewModel.visibleMessages;
        _keepBottomVisible();
        final tools = widget.viewModel.activeTools;
        // The header must reflect the thread's own assistant when one is open,
        // falling back to the globally selected assistant otherwise.
        final convEndpoint = widget.viewModel.endpointForConversation(conv);

        return NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: Scaffold(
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
                          '${(convEndpoint ?? endpoint).label} · ${(convEndpoint ?? endpoint).kind.shortTag}',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                      ],
                    ),
              actions: [
                if (widget.artifactsRepository != null)
                  IconButton(
                    tooltip: 'Artifacts globaux',
                    icon: const Icon(Icons.layers_outlined, size: 20),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ArtifactsView(
                            repository: widget.artifactsRepository!,
                          ),
                        ),
                      );
                    },
                  ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (value) {
                    switch (value) {
                      case 'new_agent':
                        _openAddEndpoint();
                      case 'edit_agent':
                        final target = convEndpoint ?? endpoint;
                        if (target != null) _openEditEndpoint(target);
                      case 'switch_model':
                        _showModelPickerSheet();
                      case 'mcp':
                        _openExternalMcp();
                      case 'soul':
                        _openSoulEditor();
                      case 'skills':
                        _openSkillsView();
                      case 'runtimes':
                        _openSandboxRuntimes();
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
                      child: Text('Nouvel assistant'),
                    ),
                    const PopupMenuItem(
                      value: 'mcp',
                      child: Text('Serveurs MCP externes'),
                    ),
                    if (widget.viewModel.soulService != null)
                      const PopupMenuItem(
                        value: 'soul',
                        child: Text('SOUL & Instructions'),
                      ),
                    if (widget.viewModel.skillsService != null)
                      const PopupMenuItem(
                        value: 'skills',
                        child: Text('Skills (Claude Code)'),
                      ),
                    if (widget.viewModel.sandboxRuntimeManager != null)
                      const PopupMenuItem(
                        value: 'runtimes',
                        child: Text('Runtimes Sandbox'),
                      ),
                    if (endpoint != null) ...[
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'edit_agent',
                        child: Text("Modifier l'assistant"),
                      ),
                      if (endpoint.kind != AgentBackendKind.remoteGateway)
                        const PopupMenuItem(
                          value: 'switch_model',
                          child: Text('Changer de modèle (récupérer)'),
                        ),
                      const PopupMenuItem(
                        value: 'compact',
                        child: Text('Compacter le contexte'),
                      ),
                      const PopupMenuItem(
                        value: 'clear',
                        child: Text('Effacer le fil'),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text("Supprimer l'assistant"),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: widget.viewModel.isLoading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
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
                                      final isDefault = widget.viewModel
                                          .isDefaultEndpoint(ep.id);
                                      return GestureDetector(
                                        // Long press keeps the previous gesture:
                                        // make this assistant the default one.
                                        onLongPress: () =>
                                            _setDefaultEndpoint(ep),
                                        child: ChoiceChip(
                                          avatar: GestureDetector(
                                            onTap: () =>
                                                _showEndpointActions(ep),
                                            child: Icon(
                                              isDefault
                                                  ? Icons.star
                                                  : Icons.more_horiz,
                                              size: 14,
                                              color: selected
                                                  ? cs.onPrimary
                                                  : (isDefault
                                                        ? cs.primary
                                                        : cs.onSurfaceVariant),
                                            ),
                                          ),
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
                                          // Tapping the active chip (or its avatar)
                                          // opens Modifier / Par défaut / Supprimer.
                                          onSelected: (_) {
                                            if (selected) {
                                              _showEndpointActions(ep);
                                            } else {
                                              widget.viewModel.selectEndpoint(
                                                ep.id,
                                              );
                                            }
                                          },
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(height: 6),
                                if (!widget.viewModel.isDefaultEndpoint(
                                  endpoint.id,
                                ))
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () =>
                                          _setDefaultEndpoint(endpoint),
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 6,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.star_border,
                                              size: 13,
                                              color: cs.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Définir « ${endpoint.label} » par défaut',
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
                                      ),
                                    ),
                                  ),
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
                                          '${endpoint.usesFileDrivenMode ? 'File · ' : (endpoint.usesCodeMode ? 'Code · ' : '')}${tools.length} tools · ctx:${ContextMeter.short(conv?.contextPromptTokens ?? 0)}/${ContextMeter.short(ContextMeter.windowFor(endpoint))} · cache:${conv?.cacheHitPercent ?? 0}% · out:${ContextMeter.short(conv?.outputTokens ?? 0)}',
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
                              if (endpoint.kind ==
                                  AgentBackendKind.localOnDevice)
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
                          child:
                              messages.isEmpty && !widget.viewModel.isStreaming
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      '${endpoint.label} (${endpoint.model ?? endpoint.kind.shortTag})\n'
                                      'Mode : ${endpoint.executionMode.label}${endpoint.usesFileDrivenMode ? ' · File-Driven' : (endpoint.usesCodeMode ? ' · Mode code' : '')} · ${tools.length} outils prêts',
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
                                      liveStatus:
                                          widget.viewModel.streamingStatus,
                                      runStartedAt:
                                          widget.viewModel.runStartedAt,
                                    );
                                    final lastTurnWithOutputIdx = timeline
                                        .lastIndexWhere(
                                          (item) =>
                                              item
                                                  is AssistantTurnTimelineItem &&
                                              item.finalAssistantMessage !=
                                                  null,
                                        );
                                    final totalTok =
                                        (conv?.inputTokens ?? 0) +
                                        (conv?.cacheReadTokens ?? 0) +
                                        (conv?.cacheCreationTokens ?? 0) +
                                        (conv?.outputTokens ?? 0);

                                    final hasOlder =
                                        widget.viewModel.hasOlderMessages;
                                    return ListView.separated(
                                      controller: _scrollCtrl,
                                      padding: const EdgeInsets.fromLTRB(
                                        14,
                                        14,
                                        14,
                                        18,
                                      ),
                                      itemCount:
                                          timeline.length + (hasOlder ? 1 : 0),
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 14),
                                      itemBuilder: (context, index) {
                                        if (hasOlder && index == 0) {
                                          return Center(
                                            child: TextButton.icon(
                                              onPressed: _loadOlderMessages,
                                              icon: const Icon(
                                                Icons.history,
                                                size: 15,
                                              ),
                                              label: const Text(
                                                'Messages précédents',
                                              ),
                                            ),
                                          );
                                        }
                                        final timelineIndex = hasOlder
                                            ? index - 1
                                            : index;
                                        final item = timeline[timelineIndex];
                                        return switch (item) {
                                          UserTimelineItem(:final message) =>
                                            EditorialUserCard(message: message),
                                          CompactionTimelineItem(
                                            :final message,
                                          ) =>
                                            CompactionDivider(message: message),
                                          AssistantTurnTimelineItem() => TurnActivityView(
                                            key: ValueKey(
                                              'turn_${item.turnKey}',
                                            ),
                                            turn: item,
                                            assistantName: endpoint.label,
                                            toolExecution:
                                                widget.viewModel.toolExecution,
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
                                            onAcceptHostKey: (node, fingerprint) {
                                              widget.viewModel.sendPrompt(
                                                "Accepte la clé d'hôte de $node "
                                                '(empreinte $fingerprint) avec '
                                                'noklyr_accept_host_key, puis '
                                                'relance la commande qui a '
                                                'échoué.',
                                              );
                                            },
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

                        if (_matchingSlashSkills().isNotEmpty)
                          SizedBox(
                            height: 36,
                            child: ListView.separated(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              scrollDirection: Axis.horizontal,
                              itemCount: _matchingSlashSkills().length,
                              separatorBuilder: (_, _) => const SizedBox(width: 6),
                              itemBuilder: (context, index) {
                                final sk = _matchingSlashSkills()[index];
                                return ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(
                                    '/${sk.meta.slug}',
                                    style: NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 11,
                                    ),
                                  ),
                                  onPressed: () {
                                    final next = '/${sk.meta.slug} ';
                                    _inputCtrl.value = TextEditingValue(
                                      text: next,
                                      selection: TextSelection.collapsed(
                                        offset: next.length,
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          ),

                        // Mode Plan : question persistée de l'agent, puis barre
                        // d'approbation dès qu'un fichier /plans/*.md a été écrit.
                        if (widget.viewModel.pendingPlanQuestion != null)
                          PlanQuestionCard(
                            key: ValueKey(
                              widget.viewModel.pendingPlanQuestion!.id,
                            ),
                            question: widget.viewModel.pendingPlanQuestion!,
                            enabled: !widget.viewModel.isStreaming,
                            onSubmit: (options, text) {
                              final question =
                                  widget.viewModel.pendingPlanQuestion;
                              if (question == null) return;
                              widget.viewModel.answerPlanQuestion(
                                question,
                                options: options,
                                text: text,
                              );
                            },
                          ),
                        if (widget.viewModel.lastPlanPath != null &&
                            !widget.viewModel.isStreaming)
                          PlanApproveBar(
                            path: widget.viewModel.lastPlanPath!,
                            onApprove: widget.viewModel.approvePlan,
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
                              (endpoint.kind !=
                                      AgentBackendKind.localOnDevice &&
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
          ),
        );
      },
    );
  }
}
