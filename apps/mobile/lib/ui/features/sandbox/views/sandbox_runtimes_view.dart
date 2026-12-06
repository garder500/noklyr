import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/sandbox/sandbox_runtime_manager.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Displays local sandbox runtimes and manages on-demand Pyodide WASM installation.
class SandboxRuntimesView extends StatefulWidget {
  const SandboxRuntimesView({
    super.key,
    required this.runtimeManager,
    this.scriptRunner,
  });

  final SandboxRuntimeManager runtimeManager;
  final ScriptRunnerService? scriptRunner;

  @override
  State<SandboxRuntimesView> createState() => _SandboxRuntimesViewState();
}

class _SandboxRuntimesViewState extends State<SandboxRuntimesView> {
  SandboxRuntimeStatus? _status;
  PyodideDownloadProgress? _progress;
  bool _busy = false;
  String? _testOutput;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final s = await widget.runtimeManager.status();
    if (!mounted) return;
    setState(() => _status = s);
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
    final next = await widget.runtimeManager.status();
    if (!mounted) return;
    setState(() {
      _status = next;
      _busy = false;
    });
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

  @override
  Widget build(BuildContext context) {
    final status = _status;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Runtimes Sandbox',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Actualiser',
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
                        ? 'Isolate natif Android disponible + WebView V8 workspace'
                        : 'WebView V8 isolé avec accès workspace /fs',
                    badgeLabel: 'Prêt',
                    tone: NoklyrTone.success,
                    actions: [
                      if (widget.scriptRunner != null)
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _runSmokeTest(DynamicToolRuntime.js),
                          child: const Text('Tester JS'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildRuntimeCard(
                    context,
                    title: 'WebView Headless QA',
                    subtitle:
                        'Origine locale https://noklyr.local/, scénarios async, console complète & captures PNG',
                    badgeLabel: 'Prêt',
                    tone: NoklyrTone.success,
                  ),
                  const SizedBox(height: 10),
                  _buildRuntimeCard(
                    context,
                    title: 'Shell Workspace (/bin/sh)',
                    subtitle: 'Processus shell ancré dans le répertoire workspace local',
                    badgeLabel: 'Prêt',
                    tone: NoklyrTone.success,
                    actions: [
                      if (widget.scriptRunner != null)
                        OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _runSmokeTest(DynamicToolRuntime.sh),
                          child: const Text('Tester SH'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildPyodideCard(context, status),
                ],
              ),
      ),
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
          ? 'Installé hors-ligne (${status.pyodideVersion} · $sizeMb Mo) avec /workspace & noklyr_fs'
          : 'Téléchargement à la demande (~12 Mo, 0 Mo dans l\'APK Play Store)',
      badgeLabel: status.pyodideInstalled ? 'Installé' : 'Optionnel',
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
            status.pyodideInstalled ? 'Mettre à jour' : 'Télécharger Pyodide',
          ),
        ),
        if (status.pyodideInstalled && widget.scriptRunner != null)
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => _runSmokeTest(DynamicToolRuntime.python),
            child: const Text('Tester Python'),
          ),
        if (status.pyodideInstalled)
          OutlinedButton.icon(
            onPressed: _busy ? null : _deletePyodide,
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Supprimer'),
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
