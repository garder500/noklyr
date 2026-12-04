import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class _LocalModelCatalogItem {
  const _LocalModelCatalogItem({
    required this.name,
    required this.fileName,
    required this.sizeHint,
    required this.url,
    this.requiresHfToken = false,
  });

  final String name;
  final String fileName;
  final String sizeHint;
  final String url;
  final bool requiresHfToken;
}

/// Screen to add an AI Assistant / Agent endpoint (Anthropic Claude, OpenAI-compatible, or Gateway WS)
/// with local harness tools (SSH, S3, Memory), External MCP servers, and Execution Mode.
class AddAgentEndpointView extends StatefulWidget {
  const AddAgentEndpointView({
    super.key,
    required this.viewModel,
  });

  final AgentViewModel viewModel;

  @override
  State<AddAgentEndpointView> createState() => _AddAgentEndpointViewState();
}

class _AddAgentEndpointViewState extends State<AddAgentEndpointView> {
  final _formKey = GlobalKey<FormState>();
  final _labelCtrl = TextEditingController();
  final _urlCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  final _systemPromptCtrl = TextEditingController();

  AgentBackendKind _kind = AgentBackendKind.anthropic;
  AgentExecutionMode _executionMode = AgentExecutionMode.policy;
  bool _enableSsh = true;
  bool _enableS3 = true;
  bool _enableMemory = true;
  final Set<String> _selectedMcpIds = {};
  static const _localCatalog = <_LocalModelCatalogItem>[
    _LocalModelCatalogItem(
      name: 'Gemma 3 1B IT (Google)',
      fileName: 'gemma3-1b-it-int4.task',
      sizeHint: '~555 MB · HF token',
      url:
          'https://huggingface.co/litert-community/Gemma3-1B-IT/resolve/main/gemma3-1b-it-int4.task',
      requiresHfToken: true,
    ),
    _LocalModelCatalogItem(
      name: 'Gemma 3n E2B IT (Google)',
      fileName: 'gemma-3n-E2B-it-int4.task',
      sizeHint: '~3.0 GB · HF token',
      url:
          'https://huggingface.co/google/gemma-3n-E2B-it-litert-preview/resolve/main/gemma-3n-E2B-it-int4.task',
      requiresHfToken: true,
    ),
    _LocalModelCatalogItem(
      name: 'Qwen 2.5 0.5B (Fast)',
      fileName: 'Qwen2.5-0.5B-Instruct_multi-prefill-seq_f32_ekv1280.task',
      sizeHint: '~500 MB · No token',
      url:
          'https://huggingface.co/litert-community/Qwen2.5-0.5B-Instruct/resolve/main/Qwen2.5-0.5B-Instruct_multi-prefill-seq_f32_ekv1280.task',
    ),
    _LocalModelCatalogItem(
      name: 'Qwen 2.5 1.5B (Smart)',
      fileName: 'Qwen2.5-1.5B-Instruct_multi-prefill-seq_f32_ekv1280.task',
      sizeHint: '~1.5 GB · No token',
      url:
          'https://huggingface.co/litert-community/Qwen2.5-1.5B-Instruct/resolve/main/Qwen2.5-1.5B-Instruct_multi-prefill-seq_f32_ekv1280.task',
    ),
  ];

  final _hfTokenCtrl = TextEditingController();

  List<String> _fetchedModels = const [];
  bool _fetchingModels = false;
  String? _fetchModelsError;
  bool _saving = false;

  String? _downloadingModelName;
  double _downloadProgress = 0;
  String _downloadStatus = '';
  Map<String, String> _installedLocalModels = const {};

  Future<Directory> _modelsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'models'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<void> _refreshInstalledLocalModels() async {
    try {
      final dir = await _modelsDir();
      final map = <String, String>{};
      for (final entity in dir.listSync()) {
        if (entity is File && entity.lengthSync() > 1024 * 1024) {
          map[p.basename(entity.path)] = entity.path;
        }
      }
      if (mounted) setState(() => _installedLocalModels = map);
    } catch (_) {}
  }

  Future<void> _downloadLocalModel(_LocalModelCatalogItem item) async {
    if (_downloadingModelName != null) return;
    setState(() {
      _downloadingModelName = item.fileName;
      _downloadProgress = 0;
      _downloadStatus = 'Starting download...';
      _fetchModelsError = null;
    });

    final client = http.Client();
    IOSink? sink;
    File? tempFile;
    try {
      final dir = await _modelsDir();
      final targetFile = File(p.join(dir.path, item.fileName));
      tempFile = File('${targetFile.path}.part');

      final req = http.Request('GET', Uri.parse(item.url));
      final hfToken = _hfTokenCtrl.text.trim();
      if (hfToken.isNotEmpty) {
        req.headers['Authorization'] =
            hfToken.startsWith('Bearer ') ? hfToken : 'Bearer $hfToken';
      }
      final resp = await client.send(req);
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        throw Exception(
          'HTTP ${resp.statusCode}: Gemma requires a HuggingFace token (hf_...) after accepting the Gemma license on huggingface.co.',
        );
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode} downloading model');
      }
      final total = resp.contentLength ?? 0;
      var received = 0;
      sink = tempFile.openWrite();

      await for (final chunk in resp.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (mounted) {
          final mb = (received / (1024 * 1024)).toStringAsFixed(1);
          final totalMb =
              total > 0 ? (total / (1024 * 1024)).toStringAsFixed(0) : '?';
          setState(() {
            _downloadProgress = total > 0 ? (received / total).clamp(0, 1) : 0;
            _downloadStatus = '$mb / $totalMb MB';
          });
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (targetFile.existsSync()) targetFile.deleteSync();
      tempFile.renameSync(targetFile.path);

      await _refreshInstalledLocalModels();
      if (mounted) {
        setState(() {
          _urlCtrl.text = targetFile.path;
          _modelCtrl.text = item.name;
          _labelCtrl.text = item.name;
          _downloadingModelName = null;
          _downloadStatus = '';
        });
      }
    } catch (e) {
      try {
        await sink?.close();
        if (tempFile != null && tempFile.existsSync()) tempFile.deleteSync();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _downloadingModelName = null;
          _fetchModelsError = 'Download failed: $e';
        });
      }
    } finally {
      client.close();
    }
  }

  Future<void> _fetchModels() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty || _fetchingModels) return;
    setState(() {
      _fetchingModels = true;
      _fetchModelsError = null;
    });
    try {
      final models = await widget.viewModel.fetchAvailableModels(
        kind: _kind,
        baseUrl: url,
        apiKey: _apiKeyCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _fetchedModels = models;
        if (models.isNotEmpty && _modelCtrl.text.trim().isEmpty) {
          _modelCtrl.text = models.first;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _fetchModelsError = e.toString());
    } finally {
      if (mounted) setState(() => _fetchingModels = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _applyPreset('deepseek');
    _refreshInstalledLocalModels();
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _urlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _hfTokenCtrl.dispose();
    _systemPromptCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(String preset) {
    setState(() {
      switch (preset) {
        case 'deepseek':
          _kind = AgentBackendKind.openAiCompatible;
          _labelCtrl.text = 'DeepSeek';
          _urlCtrl.text = 'https://api.deepseek.com';
          _modelCtrl.text = 'deepseek-chat';
        case 'claude':
          _kind = AgentBackendKind.anthropic;
          _labelCtrl.text = 'Anthropic / Claude';
          _urlCtrl.text = 'https://api.anthropic.com';
          _modelCtrl.text = 'claude-sonnet-4-6';
        case 'ollama':
          _kind = AgentBackendKind.openAiCompatible;
          _labelCtrl.text = 'Ollama · Homelab';
          _urlCtrl.text = 'http://100.64.0.42:11434/v1';
          _modelCtrl.text = 'qwen3-coder:32b';
        case 'openrouter':
          _kind = AgentBackendKind.openAiCompatible;
          _labelCtrl.text = 'OpenRouter';
          _urlCtrl.text = 'https://openrouter.ai/api/v1';
          _modelCtrl.text = 'deepseek/deepseek-chat';
        case 'local_gemma':
          _kind = AgentBackendKind.localOnDevice;
          _labelCtrl.text = 'Local On-Device LLM';
          final firstInstalled = _installedLocalModels.values.firstOrNull;
          _urlCtrl.text = firstInstalled ?? '';
          _modelCtrl.text = firstInstalled != null
              ? p.basename(firstInstalled)
              : 'qwen-local';
          _apiKeyCtrl.text = '';
        case 'zeroclaw':
          _kind = AgentBackendKind.remoteGateway;
          _labelCtrl.text = 'ZeroClaw · VPS';
          _urlCtrl.text = 'ws://100.64.0.12:8788/ws';
          _modelCtrl.text = '';
      }
    });
  }

  Future<void> _pickLocalModelFile() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty || picked.first.path == null) return;
    final src = File(picked.first.path!);
    final dir = await _modelsDir();
    final dst = File(p.join(dir.path, picked.first.name));
    if (src.path != dst.path) {
      await src.copy(dst.path);
    }
    await _refreshInstalledLocalModels();
    if (!mounted) return;
    setState(() {
      _urlCtrl.text = dst.path;
      _modelCtrl.text = picked.first.name;
      if (_labelCtrl.text.trim().isEmpty) {
        _labelCtrl.text = 'Local · ${picked.first.name}';
      }
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final created = await widget.viewModel.addEndpoint(
        label: _labelCtrl.text.trim(),
        baseUrl: _urlCtrl.text.trim(),
        kind: _kind,
        model: _modelCtrl.text.trim(),
        apiKey: _apiKeyCtrl.text.trim(),
        systemPrompt: _systemPromptCtrl.text.trim(),
        executionMode: _executionMode,
        enableLocalSshTools: _enableSsh,
        enableLocalS3Tools: _enableS3,
        enableLocalMemoryTools: _enableMemory,
        enabledMcpServerIds: _selectedMcpIds.toList(),
      );
      if (mounted) Navigator.of(context).pop(created);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mcpServers = widget.viewModel.mcpServers;

    return Scaffold(
      appBar: AppBar(
        title: const Text('New Assistant'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _submit,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
            Text(
              'QUICK PRESETS',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  label: Text(
                    'DeepSeek',
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                  ),
                  onPressed: () => _applyPreset('deepseek'),
                ),
                ActionChip(
                  label: Text(
                    'Anthropic',
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                  ),
                  onPressed: () => _applyPreset('claude'),
                ),
                ActionChip(
                  label: Text(
                    'Ollama',
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                  ),
                  onPressed: () => _applyPreset('ollama'),
                ),
                ActionChip(
                  label: Text(
                    'OpenRouter',
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                  ),
                  onPressed: () => _applyPreset('openrouter'),
                ),
                ActionChip(
                  label: Text(
                    'Gemma (Local)',
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: const Color(0xFF4ADE80)),
                  ),
                  onPressed: () => _applyPreset('local_gemma'),
                ),
                ActionChip(
                  label: Text(
                    'ZeroClaw (WS)',
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                  ),
                  onPressed: () => _applyPreset('zeroclaw'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<AgentBackendKind>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: AgentBackendKind.openAiCompatible,
                            label: Text(
                              'OpenAI',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                          ButtonSegment(
                            value: AgentBackendKind.anthropic,
                            label: Text(
                              'Anthropic',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                          ButtonSegment(
                            value: AgentBackendKind.localOnDevice,
                            label: Text(
                              'Local',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                          ButtonSegment(
                            value: AgentBackendKind.remoteGateway,
                            label: Text(
                              'WS',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ],
                        selected: {_kind},
                        onSelectionChanged: (set) =>
                            setState(() => _kind = set.first),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Assistant Label',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    if (_kind == AgentBackendKind.localOnDevice) ...[
                      Text(
                        'ON-DEVICE MODELS (GEMMA & QWEN)',
                        style: NoklyrTheme.monoStyle(context, fontSize: 10),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _hfTokenCtrl,
                        obscureText: true,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11.5)
                            .copyWith(color: cs.onSurface),
                        decoration: const InputDecoration(
                          labelText: 'HuggingFace Token (only for Gemma)',
                          hintText: 'hf_... (optional for Qwen)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final item in _localCatalog) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _urlCtrl.text ==
                                      _installedLocalModels[item.fileName]
                                  ? const Color(0xFF4ADE80)
                                  : cs.outline,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.name,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: cs.onSurface,
                                          ),
                                        ),
                                        Text(
                                          item.sizeHint,
                                          style: NoklyrTheme.monoStyle(
                                            context,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_installedLocalModels
                                      .containsKey(item.fileName))
                                    FilledButton(
                                      onPressed: () {
                                        setState(() {
                                          _urlCtrl.text =
                                              _installedLocalModels[
                                                  item.fileName]!;
                                          _modelCtrl.text = item.name;
                                          _labelCtrl.text = item.name;
                                        });
                                      },
                                      style: FilledButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        minimumSize: Size.zero,
                                      ),
                                      child: const Text('Use ✓'),
                                    )
                                  else
                                    OutlinedButton(
                                      onPressed: _downloadingModelName != null
                                          ? null
                                          : () => _downloadLocalModel(item),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        minimumSize: Size.zero,
                                      ),
                                      child: Text(
                                        _downloadingModelName == item.fileName
                                            ? '...'
                                            : 'Download',
                                      ),
                                    ),
                                ],
                              ),
                              if (_downloadingModelName == item.fileName) ...[
                                const SizedBox(height: 8),
                                LinearProgressIndicator(
                                  value: _downloadProgress > 0
                                      ? _downloadProgress
                                      : null,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _downloadStatus,
                                  style: NoklyrTheme.monoStyle(
                                    context,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _urlCtrl,
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 11)
                                      .copyWith(color: cs.onSurface),
                              decoration: const InputDecoration(
                                labelText: 'Or Local .task File Path',
                              ),
                              validator: (v) =>
                                  (v == null || v.trim().isEmpty)
                                      ? 'Download or pick a .task model'
                                      : null,
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: _pickLocalModelFile,
                            child: const Text('Pick File'),
                          ),
                        ],
                      ),
                    ] else ...[
                      TextFormField(
                        controller: _urlCtrl,
                        style: NoklyrTheme.monoStyle(context, fontSize: 12)
                            .copyWith(color: cs.onSurface),
                        decoration: const InputDecoration(
                          labelText: 'Base URL (custom proxy supported)',
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _apiKeyCtrl,
                        obscureText: true,
                        style: NoklyrTheme.monoStyle(context, fontSize: 12)
                            .copyWith(color: cs.onSurface),
                        decoration: const InputDecoration(
                          labelText: 'API Key / Bearer Token (encrypted)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _modelCtrl,
                              style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                  .copyWith(color: cs.onSurface),
                              decoration: const InputDecoration(
                                labelText: 'Model',
                                hintText: 'deepseek-chat / claude-sonnet-4-6',
                              ),
                            ),
                          ),
                          if (_kind != AgentBackendKind.remoteGateway) ...[
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: _fetchingModels ? null : _fetchModels,
                              child: Text(_fetchingModels ? '...' : 'Fetch'),
                            ),
                          ],
                        ],
                      ),
                    ],
                    if (_fetchModelsError != null) ...[
                      const SizedBox(height: 10),
                      NoklyrErrorBanner(
                        message: _fetchModelsError!,
                        onDismiss: () =>
                            setState(() => _fetchModelsError = null),
                      ),
                    ],
                    if (_fetchedModels.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _fetchedModels.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 6),
                          itemBuilder: (ctx, i) {
                            final m = _fetchedModels[i];
                            final selected = _modelCtrl.text.trim() == m;
                            return ChoiceChip(
                              label: Text(
                                m,
                                style: NoklyrTheme.monoStyle(ctx, fontSize: 11)
                                    .copyWith(
                                  color: selected
                                      ? cs.onPrimary
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                              selected: selected,
                              selectedColor: cs.primary,
                              onSelected: (_) =>
                                  setState(() => _modelCtrl.text = m),
                            );
                          },
                        ),
                      ),
                    ],
                    if (_kind != AgentBackendKind.remoteGateway) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _systemPromptCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'System Prompt (cached automatically)',
                          hintText:
                              'You are my personal infrastructure assistant.',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            if (_kind != AgentBackendKind.remoteGateway) ...[
              const SizedBox(height: 16),
              Text(
                'LOCAL HARNESS TOOLS & EXECUTION MODE',
                style: NoklyrTheme.monoStyle(context, fontSize: 10),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<AgentExecutionMode>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: AgentExecutionMode.policy,
                              label: Text('Policy'),
                            ),
                            ButtonSegment(
                              value: AgentExecutionMode.ask,
                              label: Text('Ask'),
                            ),
                            ButtonSegment(
                              value: AgentExecutionMode.auto,
                              label: Text('Auto'),
                            ),
                          ],
                          selected: {_executionMode},
                          onSelectionChanged: (set) =>
                              setState(() => _executionMode = set.first),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Local SSH Tools'),
                        subtitle: Text(
                          'Nodes, metrics probe, exec, snippets',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        value: _enableSsh,
                        onChanged: (v) => setState(() => _enableSsh = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Local S3 Tools'),
                        subtitle: Text(
                          'Buckets, list, read/write text, presign',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        value: _enableS3,
                        onChanged: (v) => setState(() => _enableS3 = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Encrypted Local Memory'),
                        subtitle: Text(
                          'Persistent notes across threads',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        value: _enableMemory,
                        onChanged: (v) => setState(() => _enableMemory = v),
                      ),
                      if (mcpServers.isNotEmpty) ...[
                        const Divider(),
                        const SizedBox(height: 6),
                        Text(
                          'External MCP Servers',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        for (final s in mcpServers)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(s.label),
                            subtitle: Text(
                              s.url,
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 10),
                            ),
                            value: _selectedMcpIds.contains(s.id),
                            onChanged: (checked) {
                              setState(() {
                                if (checked == true) {
                                  _selectedMcpIds.add(s.id);
                                } else {
                                  _selectedMcpIds.remove(s.id);
                                }
                              });
                            },
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        ),
      ),
    );
  }
}
