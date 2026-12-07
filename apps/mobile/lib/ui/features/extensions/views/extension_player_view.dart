import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/extensions/extension_models.dart';
import 'package:noklyr/data/extensions/extensions_service.dart';
import 'package:noklyr/data/minigames/mini_game_ai_bridge.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/sandbox/sandbox_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/l10n_labels.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/widgets/agent_chat_widgets.dart';
import 'package:noklyr/ui/features/extensions/views/extension_bridge.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_files_view.dart';
import 'package:path/path.dart' as p;

/// Builder override for embedding the HTML5 WebView in widget tests.
typedef ExtensionWebViewBuilder = Widget Function(
  BuildContext context,
  ExtensionBridge bridge,
  String injectedHtml,
);

/// Displays the native Flutter confirmation bottom sheet when an extension
/// UI invokes `window.NoklyrExt.invokeNoklyrTool(...)` under a `confirm` policy.
Future<bool> showExtensionToolConfirmSheet(
  BuildContext context, {
  required String extensionName,
  required HarnessToolDefinition tool,
  required ToolAccessCategory category,
  required Map<String, dynamic> arguments,
  String? projectName,
}) async {
  final result = await showNoklyrSheet<bool>(
    context: context,
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    builder: (ctx) {
      final l10n = ctx.l10n;
      final cs = Theme.of(ctx).colorScheme;
      final sem = NoklyrTheme.semantic(ctx);
      final (catColor, catBg) = switch (category) {
        ToolAccessCategory.read => (
          cs.onSurfaceVariant,
          cs.surfaceContainerHighest,
        ),
        ToolAccessCategory.write => (sem.warning, sem.warningBg),
        ToolAccessCategory.exec => (sem.danger, sem.dangerBg),
      };
      final prettyArgs = const JsonEncoder.withIndent('  ').convert(arguments);
      final toolTitle = humanizeToolName(tool.name, context: ctx);

      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.security_rounded, color: catColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.extensionsToolConfirmTitle,
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              l10n.extensionsToolConfirmBody(extensionName, toolTitle),
              style: Theme.of(ctx).textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: catBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    l10n.extensionsToolCategory(
                      category.localizedLabel(ctx),
                    ),
                    style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                      color: catColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (projectName != null && projectName.trim().isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      l10n.extensionsToolProject(projectName),
                      style: Theme.of(ctx).textTheme.labelSmall,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    prettyArgs,
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(l10n.actionDeny),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text(l10n.actionAllow),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return result ?? false;
}

/// Confined HTML5 WebView player for `/extensions/<slug>/ui/...` exposing
/// `window.NoklyrExt` and `globalThis.noklyrImport(pkg)`.
class ExtensionPlayerView extends StatefulWidget {
  const ExtensionPlayerView({
    super.key,
    required this.extension,
    required this.extensionsService,
    this.vfs,
    this.scriptRunner,
    this.agentViewModel,
    this.toolsRegistry,
    this.sandboxService,
    this.runtimeManager,
    this.webViewBuilder,
  });

  final NoklyrExtension extension;
  final ExtensionsService extensionsService;
  final NoklyrVfs? vfs;
  final ScriptRunnerService? scriptRunner;
  final AgentViewModel? agentViewModel;
  final LocalToolsRegistry? toolsRegistry;
  final SandboxService? sandboxService;
  final SandboxRuntimeManager? runtimeManager;
  final ExtensionWebViewBuilder? webViewBuilder;

  @override
  State<ExtensionPlayerView> createState() => _ExtensionPlayerViewState();
}

class _ExtensionPlayerViewState extends State<ExtensionPlayerView> {
  late final MiniGameAiBridge _aiBridge;
  late final ExtensionBridge _bridge;
  MethodChannel? _channel;
  String? _injectedHtml;
  String? _error;
  bool _loading = true;
  bool _disposed = false;
  Brightness? _lastBrightness;

  String get _baseUrl =>
      'https://noklyr.local${widget.extension.rootVfsPath}/ui/';

  @override
  void initState() {
    super.initState();
    _aiBridge = MiniGameAiBridge(
      endpointsProvider: () => widget.agentViewModel?.endpoints ?? const [],
      selectedEndpointProvider: () => widget.agentViewModel?.selectedEndpoint,
    )..addListener(_onAiBridgeChanged);

    _bridge = ExtensionBridge(
      extension: widget.extension,
      extensionsService: widget.extensionsService,
      vfs: widget.vfs,
      scriptRunner: widget.scriptRunner,
      aiBridge: _aiBridge,
      toolsRegistry: widget.toolsRegistry ?? widget.agentViewModel?.toolsRegistry,
      sandboxService: widget.sandboxService ?? widget.agentViewModel?.sandboxService,
      activeEndpointProvider: () => widget.agentViewModel?.selectedEndpoint,
      onConfirmTool: _confirmToolFromBridge,
      onHaptic: _handleHaptic,
      onCopy: _handleCopy,
      onToast: _handleToast,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (_lastBrightness != brightness) {
      _lastBrightness = brightness;
      unawaited(_loadHtml());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _channel?.setMethodCallHandler(null);
    _aiBridge.removeListener(_onAiBridgeChanged);
    _aiBridge.dispose();
    super.dispose();
  }

  void _onAiBridgeChanged() {
    if (mounted && !_disposed) setState(() {});
  }

  Future<bool> _confirmToolFromBridge({
    required HarnessToolDefinition tool,
    required ToolAccessCategory category,
    required Map<String, dynamic> arguments,
    String? projectName,
  }) async {
    if (!mounted || _disposed) return false;
    return showExtensionToolConfirmSheet(
      context,
      extensionName: widget.extension.name,
      tool: tool,
      category: category,
      arguments: arguments,
      projectName: projectName,
    );
  }

  Future<void> _handleHaptic(String style) async {
    switch (style) {
      case 'medium':
        await HapticFeedback.mediumImpact();
      case 'heavy':
        await HapticFeedback.heavyImpact();
      case 'selection':
        await HapticFeedback.selectionClick();
      default:
        await HapticFeedback.lightImpact();
    }
  }

  Future<void> _handleCopy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted && !_disposed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.actionCopied)),
      );
    }
  }

  Future<void> _handleToast(String message) async {
    if (!mounted || _disposed || message.trim().isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<Map<String, String>> _readJsPackageIndex() async {
    final jsDir = widget.runtimeManager?.jsPackagesDirectory;
    if (jsDir == null) return const {};
    final indexFile = File(p.join(jsDir.path, '.index.json'));
    try {
      if (!await indexFile.exists()) return const {};
      final decoded = jsonDecode(await indexFile.readAsString());
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.value != null)
              entry.key.toString(): entry.value.toString(),
        };
      }
    } catch (_) {}
    return const {};
  }

  Future<void> _loadHtml() async {
    if (_disposed) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rawHtml = await widget.extensionsService.readUiHtml(
        widget.extension,
      );
      final jsIndex = await _readJsPackageIndex();
      final brightness = _lastBrightness ?? Brightness.dark;
      final injected = ExtensionBridgeInjector.inject(
        extension: widget.extension,
        rawHtml: rawHtml,
        brightness: brightness,
        jsPackageIndex: jsIndex,
      );
      if (_disposed || !mounted) return;
      setState(() {
        _injectedHtml = injected;
        _loading = false;
      });
      await _pushHtmlToNativeWebView(injected);
    } catch (e) {
      if (_disposed || !mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _pushHtmlToNativeWebView(String html) async {
    final ch = _channel;
    if (ch == null || _disposed) return;
    try {
      await ch.invokeMethod('loadHtml', {
        'baseUrl': _baseUrl,
        'html': html,
      });
    } catch (_) {}
  }

  void _onPlatformViewCreated(int viewId) {
    final ch = MethodChannel('com.noklyr.app/extension_webview_$viewId');
    _channel = ch;
    ch.setMethodCallHandler((call) async {
      if (_disposed) return null;
      if (call.method == 'onMessage') {
        final raw = call.arguments?.toString() ?? '';
        await _handleNativeWebViewMessage(raw);
      }
      return null;
    });
  }

  Future<void> _handleNativeWebViewMessage(String raw) async {
    if (raw.isEmpty || _disposed) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final type = decoded['type']?.toString();
      if (type == '__console') {
        debugPrint(
          '[ext:${widget.extension.slug}:${decoded['level']}] ${decoded['message']}',
        );
        return;
      }
      if (type != 'rpc') return;
      final reqId = decoded['reqId']?.toString() ?? '';
      final action = decoded['action']?.toString() ?? '';
      final rawArgs = decoded['args'];
      final args = rawArgs is Map
          ? Map<String, dynamic>.from(rawArgs)
          : const <String, dynamic>{};

      final resp = await _bridge.handleAction(action, args);
      if (_disposed || reqId.isEmpty) return;
      final ch = _channel;
      if (ch == null) return;
      final js =
          'window.__noklyrExtResolve(${jsonEncode(reqId)}, ${jsonEncode(jsonEncode(resp))});';
      await ch.invokeMethod('evalJs', {'js': js});
    } catch (e) {
      debugPrint('[ext:${widget.extension.slug}] RPC error: $e');
    }
  }

  Future<void> _showAiRoutingSheet() async {
    final endpoints = widget.agentViewModel?.endpoints ?? const [];
    final candidates = endpoints
        .where((e) => e.kind != AgentBackendKind.remoteGateway)
        .toList();

    await showNoklyrSheet<void>(
      context: context,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      builder: (ctx) {
        final l10n = ctx.l10n;
        return StatefulBuilder(
          builder: (ctx, setSheetState) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.extensionsAiRouting,
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${_aiBridge.callsUsedThisSession}/${_aiBridge.maxPerSession} · max ${_aiBridge.maxPerMinute}/min',
                  style: NoklyrTheme.monoStyle(ctx, fontSize: 12),
                ),
                const SizedBox(height: 8),
                RadioGroup<MiniGameAiPreference>(
                  groupValue: _aiBridge.preference,
                  onChanged: (v) {
                    if (v == null) return;
                    _aiBridge.setPreference(v);
                    setSheetState(() {});
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final pref in MiniGameAiPreference.values)
                        RadioListTile<MiniGameAiPreference>(
                          value: pref,
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(pref.label),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  candidates.isEmpty
                      ? ctx.tr(
                          'Aucun modèle compatible configuré (repli hors-ligne actif).',
                          'No compatible model configured (offline fallback active).',
                        )
                      : candidates.map((e) => e.label).join(' → '),
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              NoklyrErrorBanner(message: _error!),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loadHtml,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(context.l10n.actionRetry),
              ),
            ],
          ),
        ),
      );
    }
    final injected = _injectedHtml ?? '';
    if (widget.webViewBuilder != null) {
      return widget.webViewBuilder!(context, _bridge, injected);
    }
    if (!kIsWeb && Platform.isAndroid) {
      final bg = Theme.of(context).scaffoldBackgroundColor;
      final workspaceDir =
          widget.vfs?.workspace.rootDir.path ??
          widget.extensionsService.workspace.rootDir.path;
      return AndroidView(
        viewType: 'noklyr/extension_webview',
        creationParams: <String, dynamic>{
          'slug': widget.extension.slug,
          'workspaceDir': workspaceDir,
          'jsPackagesDir':
              widget.runtimeManager?.jsPackagesDirectory.path ?? '',
          'baseUrl': _baseUrl,
          'html': injected,
          'backgroundColor': bg.toARGB32(),
        },
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: _onPlatformViewCreated,
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.web_asset_off_rounded,
              size: 40,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              context.l10n.extensionsUnavailableDesktop,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final title =
        widget.extension.manifest.ui?.title ?? widget.extension.name;

    return Scaffold(
      appBar: AppBar(
        title: Text(title, overflow: TextOverflow.ellipsis),
        actions: [
          if (widget.extension.manifest.hasPermission('ai'))
            IconButton(
              icon: const Icon(Icons.auto_awesome_outlined),
              tooltip: l10n.extensionsAiRouting,
              onPressed: _showAiRoutingSheet,
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.extensionsReload,
            onPressed: _loadHtml,
          ),
          if (widget.vfs != null)
            IconButton(
              icon: const Icon(Icons.code_rounded),
              tooltip: l10n.extensionsOpenCode,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => WorkspaceFilesView(
                      vfs: widget.vfs!,
                      initialPath: widget.extension.rootVfsPath,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      body: SafeArea(child: _buildBody(context)),
    );
  }
}
