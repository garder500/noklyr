import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/extensions/extension_models.dart';
import 'package:noklyr/data/extensions/extensions_service.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/sandbox/sandbox_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/extensions/views/extension_player_view.dart';
import 'package:noklyr/ui/features/workspace/views/workspace_files_view.dart';

/// Maps a manifest icon string to a Material [IconData].
IconData iconDataForExtension(String? iconName) {
  final key = iconName?.trim().toLowerCase() ?? '';
  return switch (key) {
    'code' => Icons.code_rounded,
    'terminal' => Icons.terminal_rounded,
    'calculate' || 'calc' || 'calculator' => Icons.calculate_outlined,
    'calendar' || 'date' => Icons.calendar_today_outlined,
    'note' || 'notes' || 'edit' => Icons.sticky_note_2_outlined,
    'chart' || 'analytics' => Icons.bar_chart_rounded,
    'palette' || 'design' || 'color' => Icons.palette_outlined,
    'translate' || 'language' => Icons.translate_rounded,
    'timer' || 'clock' => Icons.timer_outlined,
    'bolt' || 'flash' => Icons.bolt_rounded,
    'search' => Icons.search_rounded,
    'build' || 'tool' || 'tools' => Icons.build_outlined,
    'music' || 'audio' => Icons.music_note_outlined,
    'sports_esports' || 'game' => Icons.sports_esports_outlined,
    'science' || 'lab' => Icons.science_outlined,
    'folder' || 'files' => Icons.folder_outlined,
    _ => Icons.extension_outlined,
  };
}

class _ExtensionItemState {
  const _ExtensionItemState({
    required this.extension,
    required this.missingDeps,
  });

  final NoklyrExtension extension;
  final MissingExtensionDependencies missingDeps;
}

/// Manages VFS extensions under `/extensions/<slug>/`: toggle ON/OFF, inspect
/// and install missing Python/JS deps, open HTML5 UI or code, and import/export `.zip`.
class ExtensionsView extends StatefulWidget {
  const ExtensionsView({
    super.key,
    required this.extensionsService,
    this.vfs,
    this.scriptRunner,
    this.agentViewModel,
    this.toolsRegistry,
    this.sandboxService,
    this.runtimeManager,
  });

  final ExtensionsService extensionsService;
  final NoklyrVfs? vfs;
  final ScriptRunnerService? scriptRunner;
  final AgentViewModel? agentViewModel;
  final LocalToolsRegistry? toolsRegistry;
  final SandboxService? sandboxService;
  final SandboxRuntimeManager? runtimeManager;

  @override
  State<ExtensionsView> createState() => _ExtensionsViewState();
}

class _ExtensionsViewState extends State<ExtensionsView> {
  List<_ExtensionItemState> _items = const [];
  final Set<String> _installingDeps = <String>{};
  bool _loading = true;
  bool _importing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final exts = await widget.extensionsService.listExtensions();
      final items = <_ExtensionItemState>[];
      for (final ext in exts) {
        final missing = await widget.extensionsService.checkMissingDependencies(
          ext,
        );
        items.add(_ExtensionItemState(extension: ext, missingDeps: missing));
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _toggleEnabled(NoklyrExtension ext, bool enabled) async {
    try {
      await widget.extensionsService.setEnabled(ext.slug, enabled);
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _installMissingDeps(NoklyrExtension ext) async {
    if (_installingDeps.contains(ext.slug)) return;
    setState(() => _installingDeps.add(ext.slug));
    try {
      await widget.extensionsService.installDependencies(ext.slug);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.extensionsDepsInstalled(ext.name))),
      );
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) {
        setState(() => _installingDeps.remove(ext.slug));
      }
    }
  }

  Future<void> _importZip() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['zip'],
      );
      if (picked.isEmpty) return;
      final file = picked.first;
      Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } catch (_) {
        if (file.path == null) return;
        bytes = await File(file.path!).readAsBytes();
      }
      if (bytes.isEmpty) return;
      final imported = await widget.extensionsService.importFromZipBytes(bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.extensionsImported(imported.slug))),
      );
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _exportZip(NoklyrExtension ext) async {
    final exportDialogTitle = context.l10n.extensionsExportZip;
    try {
      final bytes = await widget.extensionsService.exportToZipBytes(ext.slug);
      final fileName = '${ext.slug}-${ext.manifest.version}.zip';
      var savedExternally = false;
      try {
        final savedUri = await FilePicker.saveFile(
          dialogTitle: exportDialogTitle,
          fileName: fileName,
          bytes: bytes,
          mimeType: 'application/zip',
        );
        savedExternally = savedUri != null;
      } catch (_) {
        savedExternally = false;
      }
      if (!savedExternally && widget.vfs != null) {
        final vfsTarget = '/artifacts/exports/$fileName';
        await widget.vfs!.workspace.writeBytes(
          VfsPath.parse(vfsTarget),
          bytes,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.extensionsExportSavedVfs(vfsTarget))),
        );
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.extensionsExported)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _confirmAndDelete(NoklyrExtension ext) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.extensionsDeleteTitle),
        content: Text(l10n.extensionsDeleteConfirm(ext.slug)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.actionDelete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.extensionsService.deleteExtension(ext.slug);
    await _refresh();
  }

  void _openUi(NoklyrExtension ext) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExtensionPlayerView(
          extension: ext,
          extensionsService: widget.extensionsService,
          vfs: widget.vfs,
          scriptRunner: widget.scriptRunner,
          agentViewModel: widget.agentViewModel,
          toolsRegistry: widget.toolsRegistry,
          sandboxService: widget.sandboxService,
          runtimeManager: widget.runtimeManager,
        ),
      ),
    );
  }

  void _openCode(NoklyrExtension ext) {
    final vfs = widget.vfs;
    if (vfs == null) return;
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => WorkspaceFilesView(
              vfs: vfs,
              initialPath: ext.rootVfsPath,
            ),
          ),
        )
        .then((_) => _refresh());
  }

  Widget _buildMetaBadge(BuildContext context, String label, {Color? color}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color?.withValues(alpha: 0.14) ?? cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: NoklyrTheme.monoStyle(
          context,
          fontSize: 10,
        ).copyWith(
          fontWeight: FontWeight.w600,
          color: color ?? cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildExtensionCard(BuildContext context, _ExtensionItemState item) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final ext = item.extension;
    final missing = item.missingDeps;
    final busyDeps = _installingDeps.contains(ext.slug);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: sem.accentMuted,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    iconDataForExtension(ext.manifest.icon),
                    size: 20,
                    color: sem.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${ext.name}  v${ext.manifest.version}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ext.rootVfsPath,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoklyrTheme.monoStyle(
                          context,
                          fontSize: 11,
                        ).copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: ext.enabled,
                  onChanged: (v) => _toggleEnabled(ext, v),
                ),
              ],
            ),
            if (ext.manifest.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                ext.manifest.description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _buildMetaBadge(
                  context,
                  (ext.manifest.badge ?? 'EXT').toUpperCase(),
                  color: sem.accent,
                ),
                if (ext.manifest.tools.isNotEmpty)
                  _buildMetaBadge(
                    context,
                    l10n.extensionsToolsCount(ext.manifest.tools.length),
                  ),
                if (ext.hasSkill) _buildMetaBadge(context, l10n.extensionsHasSkill),
                if (ext.hasUi) _buildMetaBadge(context, l10n.extensionsHasUi),
              ],
            ),
            if (missing.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: sem.warningBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.extensionsMissingDeps(missing.allLabels.join(', ')),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: sem.warning,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (widget.extensionsService.packageManager != null) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.tonalIcon(
                          onPressed: busyDeps
                              ? null
                              : () => _installMissingDeps(ext),
                          icon: busyDeps
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.download_rounded, size: 16),
                          label: Text(
                            busyDeps
                                ? l10n.extensionsInstallingDeps
                                : l10n.extensionsInstallDeps,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (ext.hasUi && ext.enabled)
                  FilledButton.tonalIcon(
                    onPressed: () => _openUi(ext),
                    icon: const Icon(Icons.open_in_browser_rounded, size: 16),
                    label: Text(l10n.extensionsOpenUi),
                  ),
                if (widget.vfs != null)
                  OutlinedButton.icon(
                    onPressed: () => _openCode(ext),
                    icon: const Icon(Icons.code_rounded, size: 16),
                    label: Text(l10n.extensionsOpenCode),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _exportZip(ext),
                  icon: const Icon(Icons.archive_outlined, size: 16),
                  label: Text(l10n.extensionsExportZip),
                ),
                TextButton.icon(
                  onPressed: () => _confirmAndDelete(ext),
                  style: TextButton.styleFrom(foregroundColor: sem.danger),
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: Text(l10n.actionDelete),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.extensionsTitle),
        actions: [
          IconButton(
            onPressed: _importing ? null : _importZip,
            icon: const Icon(Icons.file_upload_outlined),
            tooltip: l10n.extensionsImportZip,
          ),
          IconButton(
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: l10n.actionRefresh,
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NoklyrErrorBanner(message: _error!),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(l10n.actionRetry),
                      ),
                    ],
                  ),
                ),
              )
            : _items.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: NoklyrSurfaceCard(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.extension_outlined,
                          size: 40,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.extensionsEmptyTitle,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.extensionsEmptySubtitle,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _importing ? null : _importZip,
                          icon: const Icon(
                            Icons.file_upload_outlined,
                            size: 18,
                          ),
                          label: Text(l10n.extensionsImportZip),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : RefreshIndicator(
                onRefresh: _refresh,
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  itemCount: _items.length + 1,
                  itemBuilder: (ctx, idx) {
                    if (idx == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          l10n.workspaceExtensionsSubtitle,
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      );
                    }
                    return _buildExtensionCard(ctx, _items[idx - 1]);
                  },
                ),
              ),
      ),
    );
  }
}
