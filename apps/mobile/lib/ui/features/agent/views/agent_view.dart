import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/share_intake_service.dart';
import 'package:noklyr/data/services/tool_result_formatter.dart';
import 'package:noklyr/data/services/wake_word_service.dart';
import 'package:noklyr/data/skills/skill_models.dart';
import 'package:noklyr/domain/context_meter.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/l10n_labels.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/add_agent_endpoint_view.dart';
import 'package:noklyr/ui/features/agent/views/agent_conversation_sheet.dart';
import 'package:noklyr/ui/features/agent/views/external_mcp_servers_view.dart';
import 'package:noklyr/ui/features/artifacts/views/artifacts_view.dart';
import 'package:noklyr/ui/features/projects/views/projects_view.dart';
import 'package:noklyr/ui/features/projects/widgets/active_project_pill.dart';
import 'package:noklyr/ui/features/sandbox/views/sandbox_runtimes_view.dart';
import 'package:noklyr/ui/features/skills/views/skills_view.dart';
import 'package:noklyr/ui/features/soul/views/soul_editor_view.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';
import 'package:noklyr/ui/features/agent/widgets/app_memory_badge.dart';
import 'package:noklyr/ui/features/agent/widgets/plan_question_card.dart';
import 'package:noklyr/ui/features/agent/widgets/project_approval_card.dart';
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

  /// Store dérivé du registre d'outils (même base Drift, mêmes dépôts).
  late final ProjectStore? _projectStore = _resolveProjectStore();
  final GlobalKey<ActiveProjectPillState> _projectPillKey =
      GlobalKey<ActiveProjectPillState>();

  ProjectStore? _resolveProjectStore() {
    final registry = widget.viewModel.toolsRegistry;
    final cockpit = registry.cockpitRepository;
    if (cockpit == null) return null;
    return ProjectStore(
      agentRepository: registry.agentRepository,
      cockpitRepository: cockpit,
    );
  }

  Future<void> _openProjects() async {
    final store = _projectStore;
    if (store == null) return;
    final registry = widget.viewModel.toolsRegistry;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProjectsView(
          store: store,
          nodesRepository: registry.nodesRepository,
          storageRepository: registry.storageRepository,
          agentRepository: registry.agentRepository,
        ),
      ),
    );
    if (!mounted) return;
    await _projectPillKey.currentState?.refresh();
    await widget.viewModel.refreshActiveProjectScope();
  }

  /// Le catalogue d'outils dépend du projet actif : on le reconstruit.
  Future<void> _onProjectChanged() =>
      widget.viewModel.refreshActiveProjectScope();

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

    final speechLocale = context.speechLocale;
    setState(() => _isListening = true);
    try {
      final transcript = (await voice.listenOnce(
        locale: speechLocale,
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
          content: Text(
            context.tr(
              'Dictée vocale indisponible : $e',
              'Voice dictation unavailable: $e',
            ),
          ),
          duration: const Duration(milliseconds: 2400),
        ),
      );
    }
  }

  Future<void> _pickAttachment({bool imagesOnly = false}) async {
    final picked = await FilePicker.pickFiles(
      type: imagesOnly ? FileType.image : FileType.any,
    );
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
      SnackBar(
        content: Text(
          context.tr(
            'Assistant par défaut : ${endpoint.label}',
            'Default assistant: ${endpoint.label}',
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteEndpoint(AgentEndpoint endpoint) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('Supprimer l’assistant ?', 'Delete assistant?')),
        content: Text(
          ctx.tr(
            '« ${endpoint.label} » et ses conversations seront supprimés. '
            'Cette action est irréversible.',
            '"${endpoint.label}" and its conversations will be deleted. '
            'This cannot be undone.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.actionDelete),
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
            title: Text(ctx.l10n.actionEdit),
            onTap: () => Navigator.of(ctx).pop('edit'),
          ),
          ListTile(
            leading: const Icon(Icons.star_outline),
            title: Text(ctx.tr('Définir par défaut', 'Set as default')),
            enabled: !isDefault,
            onTap: () => Navigator.of(ctx).pop('default'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: Text(ctx.l10n.actionDelete),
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

  /// Sélecteur unique de l'en-tête : assistants disponibles, changement de
  /// modèle, création d'un assistant.
  Future<void> _showAssistantSwitcherSheet() async {
    final current = widget.viewModel.selectedEndpoint;
    if (current == null) return;
    final cs = Theme.of(context).colorScheme;
    final action = await showNoklyrSheet<String>(
      context: context,
      builder: (ctx) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ctx.tr('Assistant & modèle', 'Assistant & model'),
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            for (final ep in widget.viewModel.endpoints)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                selected: ep.id == current.id,
                title: Text(ep.label),
                subtitle: Text(
                  '${ep.model ?? ep.kind.shortTag} · ${ep.kind.shortTag}',
                  style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.viewModel.isDefaultEndpoint(ep.id))
                      Icon(Icons.star, size: 14, color: cs.primary),
                    IconButton(
                      tooltip: ctx.tr(
                        'Gérer cet assistant',
                        'Manage this assistant',
                      ),
                      icon: const Icon(Icons.more_horiz, size: 18),
                      onPressed: () => Navigator.pop(ctx, 'manage:${ep.id}'),
                    ),
                  ],
                ),
                onTap: () => Navigator.pop(ctx, 'select:${ep.id}'),
              ),
            const Divider(),
            if (current.kind != AgentBackendKind.remoteGateway)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.memory, size: 20),
                title: Text(ctx.tr('Changer de modèle', 'Switch model')),
                onTap: () => Navigator.pop(ctx, 'model'),
              ),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.add, size: 20),
              title: Text(ctx.tr('Nouvel assistant', 'New assistant')),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'model') {
      await _showModelPickerSheet();
    } else if (action == 'new') {
      _openAddEndpoint();
    } else if (action.startsWith('select:')) {
      await widget.viewModel.selectEndpoint(action.substring(7));
    } else if (action.startsWith('manage:')) {
      final id = action.substring(7);
      final target = widget.viewModel.endpoints
          .where((e) => e.id == id)
          .firstOrNull;
      if (target != null) await _showEndpointActions(target);
    }
  }

  /// Le viewmodel n'expose que la rotation comme écriture persistante du mode
  /// d'exécution : on tourne jusqu'au mode demandé (3 sauts au plus), en
  /// quittant d'abord le verrou Plan (mode d'outils en lecture seule).
  Future<void> _setExecutionMode(AgentExecutionMode target) async {
    var ep = widget.viewModel.selectedEndpoint;
    if (ep == null) return;
    if (ep.toolCallingMode == ToolCallingMode.plan) {
      await widget.viewModel.toggleToolCallingMode();
      ep = widget.viewModel.selectedEndpoint;
    }
    var hops = 0;
    while (ep != null &&
        ep.executionMode != target &&
        hops < AgentExecutionMode.values.length) {
      await widget.viewModel.cycleExecutionMode();
      ep = widget.viewModel.selectedEndpoint;
      hops++;
    }
  }

  /// Idem pour le mode d'outils (File → Code → Classic → Plan).
  Future<void> _setToolMode(ToolCallingMode target) async {
    var ep = widget.viewModel.selectedEndpoint;
    var hops = 0;
    while (ep != null &&
        ep.toolCallingMode != target &&
        hops < ToolCallingMode.values.length) {
      await widget.viewModel.toggleToolCallingMode();
      ep = widget.viewModel.selectedEndpoint;
      hops++;
    }
  }

  Future<void> _triggerManualCompaction() async {
    final ok = await widget.viewModel.compactConversation();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? context.tr(
                  'Contexte compacté · tours précédents résumés',
                  'Context compacted · earlier turns summarized',
                )
              : context.tr(
                  'Rien à compacter (il faut au moins 2 tours ou plusieurs outils)',
                  'Nothing to compact yet (need at least 2 turns or multiple tool steps)',
                ),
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
                  Text(
                    ctx.tr('Contexte', 'Context'),
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    ctx.tr(
                      'Dernier prompt : ${ContextMeter.short(used)} / '
                      '${ContextMeter.short(window)} tokens '
                      '(${ContextMeter.percent(conv, ep)}%)',
                      'Last prompt: ${ContextMeter.short(used)} / '
                      '${ContextMeter.short(window)} tokens '
                      '(${ContextMeter.percent(conv, ep)}%)',
                    ),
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
                      ctx.tr(
                        'Économie de tokens : ~${ContextMeter.short(savings.totalSavedTokens)} tok '
                        '(cache:${ContextMeter.short(savings.cacheReadTokens)} · '
                        'compact:${ContextMeter.short(savings.compressionSavedTokens)} · '
                        'élagués:${ContextMeter.short(savings.prunedSavedTokens)})',
                        'Token savings: ~${ContextMeter.short(savings.totalSavedTokens)} tok '
                        '(cache:${ContextMeter.short(savings.cacheReadTokens)} · '
                        'compact:${ContextMeter.short(savings.compressionSavedTokens)} · '
                        'pruned:${ContextMeter.short(savings.prunedSavedTokens)})',
                      ),
                      style: mono.copyWith(color: sem.success),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    ctx.tr(
                      'Fenêtre : ${(ep.contextWindow ?? 0) > 0
                          ? 'définie sur cet assistant'
                          : isLocal
                          ? 'moteur embarqué'
                          : 'automatique pour ${ep.model ?? 'ce modèle'}'}',
                      'Window: ${(ep.contextWindow ?? 0) > 0
                          ? 'set on this assistant'
                          : isLocal
                          ? 'on-device engine'
                          : 'automatic for ${ep.model ?? 'this model'}'}',
                    ),
                    style: mono,
                  ),
                  if (isLocal) ...[
                    const SizedBox(height: 6),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: AppMemoryBadge(),
                    ),
                  ],
                  Text(
                    isLocal
                        ? ctx.tr(
                            'Les prompts locaux sont ajustés automatiquement (pas d’auto-compaction).',
                            'On-device prompts are fitted automatically (no auto-compaction).',
                          )
                        : autoCompact
                        ? ctx.tr(
                            'Auto-compaction à $thresholdPct% (${ContextMeter.short(triggerTokens)} tok) : les anciens tours sont résumés mais restent visibles ici.',
                            'Auto-compaction at $thresholdPct% (${ContextMeter.short(triggerTokens)} tok): older turns are summarized by the model, they stay visible here.',
                          )
                        : ctx.tr(
                            'Auto-compaction désactivée (résumé manuel uniquement via Compacter maintenant).',
                            'Auto-compaction is off (older turns are only summarized when you tap Compact now).',
                          ),
                    style: mono,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: ctrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setModalState(() {}),
                    decoration: InputDecoration(
                      labelText: ctx.tr(
                        'Fenêtre de contexte (tokens)',
                        'Context window (tokens)',
                      ),
                      hintText: 'auto (${ContextMeter.short(defaultWindow)})',
                      helperText: ctx.tr(
                        'Laisser vide pour automatique',
                        'Leave empty for automatic',
                      ),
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
                    Text(ctx.tr('Style de réponse', 'Response style'), style: mono),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ResponseStyle>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: ResponseStyle.concise,
                            label: Text(ResponseStyle.concise.localizedLabel(ctx)),
                          ),
                          ButtonSegment(
                            value: ResponseStyle.normal,
                            label: Text(ResponseStyle.normal.localizedLabel(ctx)),
                          ),
                          ButtonSegment(
                            value: ResponseStyle.detailed,
                            label: Text(ResponseStyle.detailed.localizedLabel(ctx)),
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
                      title: Text(ctx.tr('Auto-compaction', 'Auto-compaction')),
                      subtitle: Text(
                        autoCompact
                            ? ctx.tr(
                                'À $thresholdPct% (${ContextMeter.short(triggerTokens)} tokens) + sur dépassement',
                                'At $thresholdPct% (${ContextMeter.short(triggerTokens)} tokens) + on overflow',
                              )
                            : ctx.tr(
                                'Désactivée · compaction manuelle uniquement',
                                'Disabled · manual compact only',
                              ),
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
                      decoration: InputDecoration(
                        labelText: ctx.tr(
                          'Modèle de compaction (optionnel)',
                          'Compaction model (optional)',
                        ),
                        hintText: ctx.tr(
                          'identique à l’assistant (ex. deepseek-chat)',
                          'same as assistant (e.g. deepseek-chat)',
                        ),
                        helperText: ctx.tr(
                          'Utiliser un modèle plus rapide/économique pour résumer',
                          'Use a cheaper/faster model to summarize older turns',
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      ctx.tr('Aperçu visuel WebView', 'WebView visual preview'),
                    ),
                    subtitle: Text(
                      visionEndpoint != null
                          ? ctx.tr(
                              'Relecteur : ${visionEndpoint.label}',
                              'Reviewer: ${visionEndpoint.label}',
                            )
                          : ctx.tr(
                              'Relecteur : même assistant (${ep.visionModel?.isNotEmpty == true ? ep.visionModel : (ep.model ?? ep.kind.shortTag)})',
                              'Reviewer: same assistant (${ep.visionModel?.isNotEmpty == true ? ep.visionModel : (ep.model ?? ep.kind.shortTag)})',
                            ),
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
                      decoration: InputDecoration(
                        labelText: ctx.tr(
                          'Modèle Vision (optionnel)',
                          'Vision model (optional)',
                        ),
                        hintText: ctx.tr(
                          'ex. gpt-4o, claude-sonnet-4-5',
                          'e.g. gpt-4o, claude-sonnet-4-5',
                        ),
                        helperText: ctx.tr(
                          'Choisir un assistant Vision dédié dans « Modifier l’assistant »',
                          'Pick dedicated Vision Assistant in "Edit assistant"',
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: maxStepsCtrl,
                    keyboardType: TextInputType.number,
                    style: mono.copyWith(color: cs.onSurface),
                    decoration: InputDecoration(
                      labelText: ctx.tr(
                        'Limite d’étapes de sécurité (0 = illimité)',
                        'Safety step limit (0 = unlimited)',
                      ),
                      hintText: ctx.tr(
                        'illimité (stop / anti-boucle actif)',
                        'unlimited (stop / anti-loop active)',
                      ),
                      helperText: ctx.tr(
                        'Laisser vide ou 0 pour tours illimités avec garde-fou anti-boucle',
                        'Leave empty or 0 for unlimited turns with loop guard',
                      ),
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
                          label: Text(
                            ctx.tr('Compacter', 'Compact now'),
                          ),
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
                          child: Text(ctx.l10n.actionSave),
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
                ctx.tr(
                  'Choisir un modèle (${ep.label})',
                  'Select Model (${ep.label})',
                ),
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              TextField(
                onChanged: (v) => setModalState(() => filter = v),
                style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                decoration: InputDecoration(
                  hintText: ctx.tr(
                    'Filtrer les modèles…',
                    'Filter models...',
                  ),
                  prefixIcon: const Icon(Icons.search, size: 18),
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
          packageManager: widget.viewModel.toolsRegistry.packageManager,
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
          SnackBar(
            content: Text(
              context.tr(
                'Décris ton objectif : /plan <ce que tu veux faire>',
                'Describe your goal: /plan <what you want to do>',
              ),
            ),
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

  /// Pastille « assistant · modèle » de l'en-tête, tap → sélecteur.
  Widget _assistantPill(BuildContext context, AgentEndpoint endpoint) {
    final cs = Theme.of(context).colorScheme;
    // Le modèle reste dans le tooltip et la feuille `+` : avec la pastille de
    // projet, l'en-tête n'a pas la largeur pour les deux libellés.
    final label = endpoint.label;
    return Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        message:
            '${endpoint.label} · ${endpoint.model ?? endpoint.kind.shortTag}'
            ' — ${context.tr('changer d’assistant ou de modèle', 'switch assistant or model')}',
        child: InkWell(
          key: const Key('composer-model'),
          borderRadius: BorderRadius.circular(7),
          onTap: _showAssistantSwitcherSheet,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: cs.outline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NoklyrTheme.monoStyle(context, fontSize: 11).copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 14,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Jauge discrète `N% · used/window` (ou `N% · used` sur en-tête étroit), tap → feuille contexte.
  Widget _contextGauge(
    BuildContext context,
    AgentEndpoint endpoint,
    AgentConversation? conversation, {
    bool compact = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final pct = ContextMeter.percent(conversation, endpoint);
    final used = conversation?.contextPromptTokens ?? 0;
    final window = ContextMeter.windowFor(endpoint);
    final fullLabel =
        '$pct% · ${ContextMeter.short(used)}/${ContextMeter.short(window)}';
    final label = compact ? '$pct% · ${ContextMeter.short(used)}' : fullLabel;
    final threshold = endpoint.kind == AgentBackendKind.localOnDevice
        ? 100
        : endpoint.autoCompactEnabled
        ? endpoint.autoCompactThresholdPercent
        : 80;
    return Tooltip(
      key: const Key('agent-header-context'),
      message: context.tr(
        'Contexte : $fullLabel · toucher pour la fenêtre, le cache et le compactage',
        'Context: $fullLabel · tap for window, cache, and compaction',
      ),
      child: InkWell(
        key: const Key('composer-context'),
        borderRadius: BorderRadius.circular(7),
        onTap: _showContextSheet,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                  color: pct >= threshold ? sem.warning : sem.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: NoklyrTheme.monoStyle(context, fontSize: 10).copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
        final supportsToolModes =
            endpoint != null &&
            (endpoint.kind == AgentBackendKind.anthropic ||
                endpoint.kind == AgentBackendKind.openAiCompatible);

        return NotificationListener<ScrollNotification>(
          onNotification: _onScrollNotification,
          child: Scaffold(
            appBar: AppBar(
              toolbarHeight: 54,
              titleSpacing: 2,
              leading: endpoint == null
                  ? null
                  : IconButton(
                      tooltip: context.tr('Conversations', 'Conversations'),
                      onPressed: _showConversationsSheet,
                      icon: const Icon(Icons.menu, size: 20),
                    ),
              // Une seule rangée : pastille assistant · modèle + jauge de
              // contexte. La timeline récupère la hauteur des anciennes cartes
              // d'endpoints et de la barre de télémétrie.
              title: endpoint == null
                  ? Text(context.l10n.navAgent)
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final hasProject = _projectStore != null;
                        final compactGauge =
                            hasProject && constraints.maxWidth < 290;
                        final pillMaxWidth = hasProject
                            ? (constraints.maxWidth * 0.35).clamp(44.0, 92.0)
                            : 0.0;
                        return Row(
                          children: [
                            Expanded(
                              child: _assistantPill(
                                context,
                                convEndpoint ?? endpoint,
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (_projectStore != null) ...[
                              ActiveProjectPill(
                                key: _projectPillKey,
                                store: _projectStore,
                                maxWidth: pillMaxWidth,
                                onManage: _openProjects,
                                onChanged: _onProjectChanged,
                              ),
                              const SizedBox(width: 6),
                            ],
                            _contextGauge(
                              context,
                              convEndpoint ?? endpoint,
                              conv,
                              compact: compactGauge,
                            ),
                          ],
                        );
                      },
                    ),
              actions: [
                PopupMenuButton<String>(
                  key: const Key('agent-header-menu'),
                  tooltip: context.tr('Plus d’options', 'More options'),
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (value) {
                    switch (value) {
                      case 'conversations':
                        _showConversationsSheet();
                      case 'new_thread':
                        widget.viewModel.newConversation();
                        _stickToBottom = true;
                      case 'new_agent':
                        _openAddEndpoint();
                      case 'edit_agent':
                        final target = convEndpoint ?? endpoint;
                        if (target != null) _openEditEndpoint(target);
                      case 'switch_model':
                        _showModelPickerSheet();
                      case 'artifacts':
                        final repo = widget.artifactsRepository;
                        if (repo != null) {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ArtifactsView(repository: repo),
                            ),
                          );
                        }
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
                    if (conv != null)
                      PopupMenuItem<String>(
                        enabled: false,
                        child: Text(
                          conv.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                      ),
                    PopupMenuItem(
                      value: 'conversations',
                      child: Text(context.tr('Conversations', 'Conversations')),
                    ),
                    PopupMenuItem(
                      value: 'new_thread',
                      child: Text(context.tr('Nouveau fil', 'New thread')),
                    ),
                    if (endpoint != null) ...[
                      PopupMenuItem(
                        value: 'edit_agent',
                        child: Text(
                          context.tr(
                            'Réglages de l’assistant',
                            'Assistant settings',
                          ),
                        ),
                      ),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'new_agent',
                        child: Text(
                          context.tr('Nouvel assistant', 'New assistant'),
                        ),
                      ),
                      if (endpoint.kind != AgentBackendKind.remoteGateway)
                        PopupMenuItem(
                          value: 'switch_model',
                          child: Text(
                            context.tr(
                              'Changer de modèle (récupérer)',
                              'Switch model (fetch)',
                            ),
                          ),
                        ),
                      PopupMenuItem(
                        value: 'mcp',
                        child: Text(context.l10n.mcpTitle),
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
                        PopupMenuItem(
                          value: 'runtimes',
                          child: Text(
                            context.tr('Runtimes Sandbox', 'Sandbox Runtimes'),
                          ),
                        ),
                      if (widget.artifactsRepository != null)
                        PopupMenuItem(
                          value: 'artifacts',
                          child: Text(
                            context.tr('Artifacts globaux', 'Global Artifacts'),
                          ),
                        ),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'compact',
                        child: Text(
                          context.tr('Compacter le contexte', 'Compact context'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'clear',
                        child: Text(
                          context.tr('Effacer le fil', 'Clear thread'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          context.tr(
                            "Supprimer l'assistant",
                            'Delete assistant',
                          ),
                        ),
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
                      title: context.l10n.agentNoAssistantTitle,
                      subtitle: context.l10n.agentNoAssistantSubtitle,
                      actionLabel: context.l10n.agentAddAssistantButton,
                      onAction: _openAddEndpoint,
                    )
                  : Column(
                      children: [
                        // Chat timeline (editorial full-width layout with condensed turn activity)
                        Expanded(
                          child:
                              messages.isEmpty && !widget.viewModel.isStreaming
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      '${endpoint.label} (${endpoint.model ?? endpoint.kind.shortTag})\n'
                                      '${endpoint.enableTools ? '${context.tr('Mode', 'Mode')} : ${endpoint.executionMode.localizedLabel(context)}${endpoint.usesFileDrivenMode ? ' · File-Driven' : (endpoint.usesCodeMode ? context.tr(' · Mode code', ' · Code mode') : '')} · ${tools.length} ${context.tr('outils prêts', 'tools ready')}' : context.tr('Chat pur · outils désactivés', 'Pure chat · tools disabled')}',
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
                                              label: Text(
                                                context.tr(
                                                  'Messages précédents',
                                                  'Previous messages',
                                                ),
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
                                                ? context.tr(
                                                    'Σ ${ContextMeter.short(totalTok)} tok facturés · ${conv?.cacheHitPercent ?? 0}% cache',
                                                    'Σ ${ContextMeter.short(totalTok)} tok billed · ${conv?.cacheHitPercent ?? 0}% cache',
                                                  )
                                                : null,
                                            onApprovalDecision: (app, ok) =>
                                                widget.viewModel
                                                    .respondToApproval(
                                                      app,
                                                      approved: ok,
                                                    ),
                                            approvalCardBuilder: (app) {
                                              final registry = widget
                                                  .viewModel
                                                  .toolsRegistry;
                                              final category = registry
                                                  .categoryForName(
                                                    app.toolName ?? '',
                                                  );
                                              return ProjectApprovalCard(
                                                key: ValueKey(app.id),
                                                message: app,
                                                category: category,
                                                projectName:
                                                    registry.activeProjectName,
                                                onDecide: (ok) =>
                                                    widget.viewModel
                                                        .respondToApproval(
                                                          app,
                                                          approved: ok,
                                                        ),
                                                onAlwaysAllow: () async {
                                                  await registry
                                                      .alwaysAllowCategory(
                                                        category,
                                                      );
                                                  await widget.viewModel
                                                      .respondToApproval(
                                                        app,
                                                        approved: true,
                                                      );
                                                },
                                              );
                                            },
                                            onAcceptHostKey: (node, fingerprint) {
                                              widget.viewModel.sendPrompt(
                                                context.tr(
                                                  "Accepte la clé d'hôte de $node "
                                                  '(empreinte $fingerprint) avec '
                                                  'noklyr_accept_host_key, puis '
                                                  'relance la commande qui a '
                                                  'échoué.',
                                                  'Accept the host key for $node '
                                                  '(fingerprint $fingerprint) using '
                                                  'noklyr_accept_host_key, then '
                                                  'retry the failed command.',
                                                ),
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

                        // Composeur : une rangée au repos, le reste dans `+`.
                        DockedAgentComposer(
                          controller: _inputCtrl,
                          modelLabel: endpoint.model ?? endpoint.kind.shortTag,
                          executionModeLabel: endpoint.executionMode.label,
                          toolModeLabel: supportsToolModes
                              ? endpoint.toolCallingMode.label
                              : null,
                          toolsEnabled:
                              endpoint.kind == AgentBackendKind.remoteGateway
                              ? null
                              : endpoint.enableTools,
                          onToggleToolsEnabled:
                              endpoint.kind == AgentBackendKind.remoteGateway
                              ? null
                              : widget.viewModel.setToolsEnabled,
                          contextPercent: ContextMeter.percent(conv, endpoint),
                          isStreaming: widget.viewModel.isStreaming,
                          pendingAttachments: _pendingAttachments,
                          onRemoveAttachment: (i) =>
                              setState(() => _pendingAttachments.removeAt(i)),
                          onPickAttachment: _pickAttachment,
                          onPickImage: () =>
                              _pickAttachment(imagesOnly: true),
                          isListening: _isListening,
                          onToggleVoice: () => _toggleVoiceInput(),
                          onOpenMcp: _openExternalMcp,
                          onSelectExecutionMode:
                              endpoint.kind == AgentBackendKind.remoteGateway
                              ? null
                              : _setExecutionMode,
                          onSelectToolMode: supportsToolModes
                              ? _setToolMode
                              : null,
                          onTapModel:
                              endpoint.kind == AgentBackendKind.remoteGateway
                              ? null
                              : _showModelPickerSheet,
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