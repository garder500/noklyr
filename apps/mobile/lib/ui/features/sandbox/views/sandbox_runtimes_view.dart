import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/sandbox/package_manager_service.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Displays local sandbox runtimes, manages on-demand Pyodide WASM
/// installation, and manages offline Python & JS/WASM packages.
class SandboxRuntimesView extends StatefulWidget {
  const SandboxRuntimesView({
    super.key,
    required this.runtimeManager,
    this.scriptRunner,
    this.packageManager,
  });

  final SandboxRuntimeManager runtimeManager;
  final ScriptRunnerService? scriptRunner;
  final PackageManagerService? packageManager;

  @override
  State<SandboxRuntimesView> createState() => _SandboxRuntimesViewState();
}

class _SandboxRuntimesViewState extends State<SandboxRuntimesView> {
  late PackageManagerService _pkgManager;
  SandboxRuntimeStatus? _status;
  PyodideDownloadProgress? _progress;
  List<InstalledPackage> _packages = const [];
  int _totalPackagesBytes = 0;
  bool _busy = false;
  String? _testOutput;
  String? _error;

  @override
  void initState() {
    super.initState();
    _pkgManager =
        widget.packageManager ??
        PackageManagerService(runtimeManager: widget.runtimeManager);
    _refresh();
  }

  @override
  void didUpdateWidget(covariant SandboxRuntimesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.packageManager != widget.packageManager ||
        oldWidget.runtimeManager != widget.runtimeManager) {
      _pkgManager =
          widget.packageManager ??
          PackageManagerService(runtimeManager: widget.runtimeManager);
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final s = await widget.runtimeManager.status();
    final pkgs = await _pkgManager.listPackages();
    final totalBytes = pkgs.fold<int>(0, (sum, item) => sum + item.sizeBytes);
    if (!mounted) return;
    setState(() {
      _status = s;
      _packages = pkgs;
      _totalPackagesBytes = totalBytes;
    });
  }

  Future<void> _downloadPyodide() async {
    setState(() {
      _busy = true;
      _error = null;
      _testOutput = null;
      _progress = null;
    });
    try {
      final next = await widget.runtimeManager.downloadPyodide(
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _status = next;
        _busy = false;
        _progress = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = null;
        _error = '$e';
      });
    }
  }

  Future<void> _deletePyodide() async {
    setState(() {
      _busy = true;
      _error = null;
      _testOutput = null;
    });
    await widget.runtimeManager.deletePyodide();
    await _refresh();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  Future<void> _runSmokeTest(DynamicToolRuntime runtime) async {
    final runner = widget.scriptRunner;
    if (runner == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _testOutput = null;
    });
    try {
      final res = switch (runtime) {
        DynamicToolRuntime.python => await runner.run(
            runtime: DynamicToolRuntime.python,
            script: 'import sys\nprint("Python OK", sys.version.split()[0])',
          ),
        DynamicToolRuntime.js => await runner.run(
            runtime: DynamicToolRuntime.js,
            script: 'return { ok: true, sum: 21 + 21 };',
          ),
        DynamicToolRuntime.sh => await runner.run(
            runtime: DynamicToolRuntime.sh,
            script: 'pwd && echo "sh OK"',
          ),
        DynamicToolRuntime.ssh => throw UnimplementedError(),
      };
      if (!mounted) return;
      setState(() {
        _busy = false;
        _testOutput = '${runtime.label}: $res';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Test ${runtime.label} : $e';
      });
    }
  }

  Future<void> _removePackage(InstalledPackage pkg) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.sandboxPackageRemoveTitle),
        content: Text(ctx.l10n.sandboxPackageRemoveConfirm(pkg.name)),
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
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _pkgManager.removePackage(pkg.name, ecosystem: pkg.ecosystem);
      await _refresh();
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.sandboxPackageRemoved(pkg.name))),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  Future<void> _openInstallSheet() async {
    final installed = await showNoklyrSheet<PackageInstallResult>(
      context: context,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      builder: (ctx) => _InstallPackageSheet(packageManager: _pkgManager),
    );
    if (installed == null || !mounted) return;
    await _refresh();
    if (!mounted) return;
    final sizeMb = (installed.package.sizeBytes / (1024 * 1024)).toStringAsFixed(2);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.l10n.sandboxPackageInstalled(installed.package.name, sizeMb),
        ),
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr('Runtimes Sandbox', 'Sandbox Runtimes'),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: context.l10n.actionRefresh,
            onPressed: _busy ? null : _refresh,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: status == null
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NoklyrStatusPill(
                        label: _error!,
                        tone: NoklyrTone.danger,
                      ),
                    ),
                  if (_testOutput != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: NoklyrSurfaceCard(
                        padding: const EdgeInsets.all(10),
                        child: Text(
                          _testOutput!,
                          style: NoklyrTheme.monoStyle(context, fontSize: 11),
                        ),
                      ),
                    ),
                  _buildRuntimeCard(
                    context,
                    title: 'JavaScript (V8 / JavaScriptEngine)',
                    subtitle: status.jsIsolateSupported
                        ? context.tr(
                            'Isolate natif Android disponible + WebView V8 workspace',
                            'Native Android isolate available + workspace V8 WebView',
                          )
                        : context.tr(
                            'WebView V8 isolé avec accès workspace /fs',
                            'Isolated V8 WebView with /fs workspace access',
                          ),
                    badgeLabel: context.tr('Prêt', 'Ready'),
                    tone: NoklyrTone.success,
                    actions: [
                      if (widget.scriptRunner != null)
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _runSmokeTest(DynamicToolRuntime.js),
                          child: Text(context.tr('Tester JS', 'Test JS')),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildRuntimeCard(
                    context,
                    title: context.tr(
                      'WebView Headless QA',
                      'Headless QA WebView',
                    ),
                    subtitle: context.tr(
                      'Origine locale https://noklyr.local/, scénarios async, console complète & captures PNG',
                      'Local origin https://noklyr.local/, async scenarios, full console & PNG captures',
                    ),
                    badgeLabel: context.tr('Prêt', 'Ready'),
                    tone: NoklyrTone.success,
                  ),
                  const SizedBox(height: 10),
                  _buildRuntimeCard(
                    context,
                    title: context.tr(
                      'Shell Workspace (/bin/sh)',
                      'Workspace Shell (/bin/sh)',
                    ),
                    subtitle: context.tr(
                      'Processus shell ancré dans le répertoire workspace local',
                      'Shell process anchored in the local workspace directory',
                    ),
                    badgeLabel: context.tr('Prêt', 'Ready'),
                    tone: NoklyrTone.success,
                    actions: [
                      if (widget.scriptRunner != null)
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _runSmokeTest(DynamicToolRuntime.sh),
                          child: Text(context.tr('Tester SH', 'Test SH')),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildPyodideCard(context, status),
                  const SizedBox(height: 18),
                  _buildPackagesSection(context),
                ],
              ),
      ),
    );
  }

  Widget _buildPackagesSection(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final totalMb = (_totalPackagesBytes / (1024 * 1024)).toStringAsFixed(2);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.sandboxPackagesSection,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            NoklyrStatusPill(
              label: l10n.sandboxPackagesTotalSize(_packages.length, totalMb),
              tone: _packages.isEmpty ? NoklyrTone.neutral : NoklyrTone.accent,
            ),
          ],
        ),
        const SizedBox(height: 8),
        NoklyrSurfaceCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_packages.isEmpty)
                Text(
                  l10n.sandboxPackagesEmpty,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                )
              else
                for (var i = 0; i < _packages.length; i++) ...[
                  if (i > 0) Divider(color: cs.outline, height: 16),
                  _PackageRow(
                    package: _packages[i],
                    sizeText: _formatBytes(_packages[i].sizeBytes),
                    originText: l10n.sandboxPackageOrigin(
                      '${_packages[i].source.displayLabel} · ${_packages[i].originHost}',
                    ),
                    onDelete: _busy ? null : () => _removePackage(_packages[i]),
                    deleteTooltip: l10n.actionDelete,
                  ),
                ],
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  key: const Key('sandbox-install-package-btn'),
                  onPressed: _busy ? null : _openInstallSheet,
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: Text(l10n.sandboxInstallPackage),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPyodideCard(BuildContext context, SandboxRuntimeStatus status) {
    final sizeMb = (status.pyodideSizeBytes / (1024 * 1024)).toStringAsFixed(1);
    final prog = _progress;
    final fraction = (prog != null && prog.totalFiles > 0)
        ? prog.completedFiles / prog.totalFiles
        : null;

    return _buildRuntimeCard(
      context,
      title: 'Python 3 (Pyodide WASM)',
      subtitle: status.pyodideInstalled
          ? context.tr(
              'Installé hors-ligne (${status.pyodideVersion} · $sizeMb Mo) avec /workspace & noklyr_fs',
              'Installed offline (${status.pyodideVersion} · $sizeMb MB) with /workspace & noklyr_fs',
            )
          : context.tr(
              "Téléchargement à la demande (~12 Mo, 0 Mo dans l'APK Play Store)",
              'On-demand download (~12 MB, 0 MB in Play Store APK)',
            ),
      badgeLabel: status.pyodideInstalled
          ? context.tr('Installé', 'Installed')
          : context.tr('Optionnel', 'Optional'),
      tone: status.pyodideInstalled ? NoklyrTone.success : NoklyrTone.neutral,
      extraContent: prog != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                LinearProgressIndicator(value: fraction),
                const SizedBox(height: 4),
                Text(
                  '${prog.currentFile} (${prog.completedFiles}/${prog.totalFiles})',
                  style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                ),
              ],
            )
          : null,
      actions: [
        FilledButton.icon(
          onPressed: _busy ? null : _downloadPyodide,
          icon: Icon(
            status.pyodideInstalled
                ? Icons.sync_rounded
                : Icons.download_rounded,
            size: 16,
          ),
          label: Text(
            status.pyodideInstalled
                ? context.tr('Mettre à jour', 'Update')
                : context.tr('Télécharger Pyodide', 'Download Pyodide'),
          ),
        ),
        if (status.pyodideInstalled && widget.scriptRunner != null)
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => _runSmokeTest(DynamicToolRuntime.python),
            child: Text(context.tr('Tester Python', 'Test Python')),
          ),
        if (status.pyodideInstalled)
          OutlinedButton.icon(
            onPressed: _busy ? null : _deletePyodide,
            icon: const Icon(Icons.delete_outline, size: 16),
            label: Text(context.l10n.actionDelete),
          ),
      ],
    );
  }

  Widget _buildRuntimeCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String badgeLabel,
    required NoklyrTone tone,
    Widget? extraContent,
    List<Widget> actions = const [],
  }) {
    return NoklyrSurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              NoklyrStatusPill(label: badgeLabel, tone: tone),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ?extraContent,
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}

class _PackageRow extends StatelessWidget {
  const _PackageRow({
    required this.package,
    required this.sizeText,
    required this.originText,
    required this.deleteTooltip,
    this.onDelete,
  });

  final InstalledPackage package;
  final String sizeText;
  final String originText;
  final String deleteTooltip;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ecoLabel = package.ecosystem == PackageEcosystem.python ? 'PY' : 'JS';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: NoklyrStatusPill(
            label: ecoLabel,
            tone: package.ecosystem == PackageEcosystem.python
                ? NoklyrTone.accent
                : NoklyrTone.success,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${package.name} ${package.version}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    sizeText,
                    style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                originText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: deleteTooltip,
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline, size: 18),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }
}

class _InstallPackageSheet extends StatefulWidget {
  const _InstallPackageSheet({required this.packageManager});

  final PackageManagerService packageManager;

  @override
  State<_InstallPackageSheet> createState() => _InstallPackageSheetState();
}

class _InstallPackageSheetState extends State<_InstallPackageSheet> {
  PackageEcosystem _ecosystem = PackageEcosystem.python;
  bool _customUrl = false;
  String _jsRegistry = 'esm.sh';
  final TextEditingController _inputCtrl = TextEditingController();
  final TextEditingController _shaCtrl = TextEditingController();
  bool _installing = false;
  String? _error;

  @override
  void dispose() {
    _inputCtrl.dispose();
    _shaCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final input = _inputCtrl.text.trim();
    if (input.isEmpty) return;
    setState(() {
      _installing = true;
      _error = null;
    });
    try {
      final sha = _shaCtrl.text.trim();
      final res = await widget.packageManager.install(
        ecosystem: _ecosystem,
        packageName: _customUrl ? null : input,
        url: _customUrl ? input : null,
        registry: _customUrl
            ? null
            : (_ecosystem == PackageEcosystem.js ? _jsRegistry : 'auto'),
        expectedSha256: sha.isEmpty ? null : sha,
      );
      if (!mounted) return;
      Navigator.of(context).pop(res);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _installing = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final input = _inputCtrl.text.trim();
    final preview = input.isEmpty
        ? null
        : PackageManagerService.describeInstallTarget(
            ecosystem: _ecosystem,
            packageName: _customUrl ? null : input,
            url: _customUrl ? input : null,
            registry: _customUrl
                ? null
                : (_ecosystem == PackageEcosystem.js ? _jsRegistry : 'auto'),
            pyodideCdnBase: widget.packageManager.runtimeManager.baseCdnUrl,
          );

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
            Text(
              l10n.sandboxInstallPackage,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            NoklyrSectionHeader(title: l10n.sandboxPackageEcosystem),
            SegmentedButton<PackageEcosystem>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: PackageEcosystem.python,
                  label: Text(
                    l10n.sandboxPackageEcosystemPython,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ButtonSegment(
                  value: PackageEcosystem.js,
                  label: Text(
                    l10n.sandboxPackageEcosystemJs,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              selected: {_ecosystem},
              onSelectionChanged: _installing
                  ? null
                  : (sel) => setState(() {
                        _ecosystem = sel.first;
                        _error = null;
                      }),
            ),
            const SizedBox(height: 12),
            NoklyrSectionHeader(title: l10n.sandboxPackageSource),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(
                    l10n.sandboxPackageSourceAuto,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(
                    l10n.sandboxPackageSourceCustomUrl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              selected: {_customUrl},
              onSelectionChanged: _installing
                  ? null
                  : (sel) => setState(() {
                        _customUrl = sel.first;
                        _error = null;
                      }),
            ),
            if (!_customUrl && _ecosystem == PackageEcosystem.js) ...[
              const SizedBox(height: 10),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'esm.sh', label: Text('esm.sh')),
                  ButtonSegment(value: 'jsdelivr', label: Text('jsDelivr')),
                ],
                selected: {_jsRegistry},
                onSelectionChanged: _installing
                    ? null
                    : (sel) => setState(() => _jsRegistry = sel.first),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const Key('sandbox-pkg-input'),
              controller: _inputCtrl,
              enabled: !_installing,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                labelText: _customUrl
                    ? l10n.sandboxPackageSourceCustomUrl
                    : null,
                hintText: _customUrl
                    ? l10n.sandboxPackageUrlHint
                    : l10n.sandboxPackageNameHint,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _shaCtrl,
              enabled: !_installing,
              decoration: InputDecoration(
                isDense: true,
                labelText: 'SHA-256',
                hintText: l10n.sandboxPackageSha256Hint,
              ),
            ),
            if (preview != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: cs.outline),
                ),
                child: Text(
                  l10n.sandboxPackageTargetPreview(
                    preview.registry,
                    preview.host,
                    preview.resolvedUrl,
                  ),
                  style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: NoklyrTheme.semantic(context).danger,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _installing
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(l10n.actionCancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('sandbox-pkg-submit'),
                  onPressed: _installing || input.isEmpty ? null : _submit,
                  child: _installing
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                l10n.sandboxPackageInstalling(input),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        )
                      : Text(l10n.actionInstall),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
