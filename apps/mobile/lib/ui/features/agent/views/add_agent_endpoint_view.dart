import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_model_download_manager.dart';
import 'package:noklyr/domain/context_meter.dart';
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
  });

  final String name;
  final String fileName;
  final String sizeHint;
  final String url;
}

/// Screen to add an AI Assistant / Agent endpoint (Anthropic Claude, OpenAI-compatible, or Gateway WS)
/// with local harness tools (SSH, S3, Memory), External MCP servers, and Execution Mode.
class AddAgentEndpointView extends StatefulWidget {
  const AddAgentEndpointView({super.key, required this.viewModel});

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
  ToolCallingMode _toolCallingMode = ToolCallingMode.code;
  bool _enableSsh = true;
  bool _enableS3 = true;
  bool _enableMemory = true;
  final Set<String> _selectedMcpIds = {};
  static const _localCatalog = <_LocalModelCatalogItem>[
    _LocalModelCatalogItem(
      name: 'Gemma 4 E2B IT (Google)',
      fileName: 'gemma-4-E2B-it.litertlm',
      sizeHint: '~2.6 GB · 8 GB+ RAM · LiteRT-LM',
      url: 'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm',
    ),
    _LocalModelCatalogItem(
      name: 'Gemma 4 E4B IT (Google)',
      fileName: 'gemma-4-E4B-it.litertlm',
      sizeHint: '~3.6 GB · 12 GB+ RAM · LiteRT-LM',
      url: 'https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm/resolve/main/gemma-4-E4B-it.litertlm',
    ),
    _LocalModelCatalogItem(
      name: 'Qwen 2.5 0.5B Q8 (Fast)',
      fileName: 'Qwen2.5-0.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
      sizeHint: '~500 MB · INT8 · No token',
      url: 'https://huggingface.co/litert-community/Qwen2.5-0.5B-Instruct/resolve/main/Qwen2.5-0.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
    ),
    _LocalModelCatalogItem(
      name: 'Qwen 2.5 1.5B Q8 (Smart)',
      fileName: 'Qwen2.5-1.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
      sizeHint: '~1.5 GB · INT8 · No token',
      url: 'https://huggingface.co/litert-community/Qwen2.5-1.5B-Instruct/resolve/main/Qwen2.5-1.5B-Instruct_multi-prefill-seq_q8_ekv1280.task',
    ),
  ];

  final _hfTokenCtrl = TextEditingController();
  final _dlManager = LocalModelDownloadManager.instance;

  List<RemoteModelInfo> _fetchedModels = const [];
  bool _fetchingModels = false;
  String? _fetchModelsError;
  bool _saving = false;

  Future<Directory> _modelsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'models'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<void> _refreshInstalledLocalModels() => _dlManager.refreshInstalled();

  Future<void> _downloadLocalModel(_LocalModelCatalogItem item) async {
    await _dlManager.startBackgroundDownload(
      url: item.url,
      fileName: item.fileName,
      modelName: item.name,
      hfToken: _hfTokenCtrl.text.trim(),
    );
  }

  Future<void> _fetchModels() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty || _fetchingModels) return;
    setState(() {
      _fetchingModels = true;
      _fetchModelsError = null;
    });
    try {
      final models = await widget.viewModel.fetchAvailableModelsInfo(
        kind: _kind,
        baseUrl: url,
        apiKey: _apiKeyCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _fetchedModels = models;
        if (models.isNotEmpty && _modelCtrl.text.trim().isEmpty) {
          _modelCtrl.text = models.first.id;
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
          final firstInstalled = _dlManager.installed.values.firstOrNull;
          _urlCtrl.text = firstInstalled ?? '';
          _modelCtrl.text = firstInstalled != null
              ? p.basename(firstInstalled)
              : 'local-llm';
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
      final selectedModel = _modelCtrl.text.trim();
      final matched = _fetchedModels
          .where((m) => m.id == selectedModel)
          .firstOrNull;
      final created = await widget.viewModel.addEndpoint(
        label: _labelCtrl.text.trim(),
        baseUrl: _urlCtrl.text.trim(),
        kind: _kind,
        model: selectedModel,
        apiKey: _apiKeyCtrl.text.trim(),
        systemPrompt: _systemPromptCtrl.text.trim(),
        executionMode: _executionMode,
        toolCallingMode: _toolCallingMode,
        contextWindow: matched?.contextWindow,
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
    final sem = NoklyrTheme.semantic(context);

    return Scaffold(
      resizeToAvoidBottomInset: true,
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
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 11,
                      ).copyWith(color: cs.onSurface),
                    ),
                    onPressed: () => _applyPreset('deepseek'),
                  ),
                  ActionChip(
                    label: Text(
                      'Anthropic',
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 11,
                      ).copyWith(color: cs.onSurface),
                    ),
                    onPressed: () => _applyPreset('claude'),
                  ),
                  ActionChip(
                    label: Text(
                      'Ollama',
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 11,
                      ).copyWith(color: cs.onSurface),
                    ),
                    onPressed: () => _applyPreset('ollama'),
                  ),
                  ActionChip(
                    label: Text(
                      'OpenRouter',
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 11,
                      ).copyWith(color: cs.onSurface),
                    ),
                    onPressed: () => _applyPreset('openrouter'),
                  ),
                  ActionChip(
                    label: Text(
                      'Gemma (Local)',
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 11,
                      ).copyWith(color: sem.success),
                    ),
                    onPressed: () => _applyPreset('local_gemma'),
                  ),
                  ActionChip(
                    label: Text(
                      'ZeroClaw (WS)',
                      style: NoklyrTheme.monoStyle(
                        context,
                        fontSize: 11,
                      ).copyWith(color: cs.onSurface),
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
                              label: Text('WS', maxLines: 1, softWrap: false),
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
                          'ON-DEVICE MODELS (BACKGROUND DOWNLOAD)',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _hfTokenCtrl,
                          obscureText: true,
                          style: NoklyrTheme.monoStyle(
                            context,
                            fontSize: 11.5,
                          ).copyWith(color: cs.onSurface),
                          decoration: const InputDecoration(
                            labelText: 'HuggingFace Token (optional)',
                            hintText: 'Not needed for Gemma 4 / Qwen LiteRT-LM',
                          ),
                        ),
                        const SizedBox(height: 10),
                        ListenableBuilder(
                          listenable: _dlManager,
                          builder: (context, _) {
                            final active = _dlManager.active;
                            final installed = _dlManager.installed;
                            final dlError = _dlManager.lastError;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (dlError != null) ...[
                                  NoklyrErrorBanner(
                                    message: dlError,
                                    onDismiss: _dlManager.clearError,
                                  ),
                                  const SizedBox(height: 8),
                                ],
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
                                        color:
                                            _urlCtrl.text ==
                                                installed[item.fileName]
                                            ? sem.success
                                            : cs.outline,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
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
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: cs.onSurface,
                                                    ),
                                                  ),
                                                  Text(
                                                    item.sizeHint,
                                                    style:
                                                        NoklyrTheme.monoStyle(
                                                          context,
                                                          fontSize: 10,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (installed.containsKey(
                                              item.fileName,
                                            )) ...[
                                              FilledButton(
                                                onPressed: () {
                                                  setState(() {
                                                    _urlCtrl.text =
                                                        installed[item
                                                            .fileName]!;
                                                    _modelCtrl.text = item.name;
                                                    _labelCtrl.text = item.name;
                                                  });
                                                },
                                                style: FilledButton.styleFrom(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 6,
                                                      ),
                                                  minimumSize: Size.zero,
                                                ),
                                                child: const Text('Use ✓'),
                                              ),
                                              IconButton(
                                                tooltip: 'Delete model file',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 18,
                                                ),
                                                onPressed: () async {
                                                  final path =
                                                      installed[item.fileName]!;
                                                  await _dlManager.deleteModel(
                                                    path,
                                                  );
                                                  if (_urlCtrl.text == path &&
                                                      mounted) {
                                                    setState(
                                                      () => _urlCtrl.clear(),
                                                    );
                                                  }
                                                },
                                              ),
                                            ] else if (active?.fileName ==
                                                item.fileName)
                                              OutlinedButton(
                                                onPressed:
                                                    _dlManager.cancelActive,
                                                style: OutlinedButton.styleFrom(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 6,
                                                      ),
                                                  minimumSize: Size.zero,
                                                ),
                                                child: const Text('Cancel'),
                                              )
                                            else
                                              OutlinedButton(
                                                onPressed: active != null
                                                    ? null
                                                    : () => _downloadLocalModel(
                                                        item,
                                                      ),
                                                style: OutlinedButton.styleFrom(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 6,
                                                      ),
                                                  minimumSize: Size.zero,
                                                ),
                                                child: const Text('Download'),
                                              ),
                                          ],
                                        ),
                                        if (active?.fileName ==
                                            item.fileName) ...[
                                          const SizedBox(height: 8),
                                          LinearProgressIndicator(
                                            value: active!.progress > 0
                                                ? active.progress
                                                : null,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            active.progressLabel,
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
                                if (installed.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'STORED ON DEVICE (${installed.length})',
                                    style: NoklyrTheme.monoStyle(
                                      context,
                                      fontSize: 10,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  for (final entry in installed.entries)
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 6),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: cs.surface,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: cs.outline),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  entry.key,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style:
                                                      NoklyrTheme.monoStyle(
                                                        context,
                                                        fontSize: 10.5,
                                                      ).copyWith(
                                                        color: cs.onSurface,
                                                      ),
                                                ),
                                                Text(
                                                  LocalModelDownloadManager.formatBytes(
                                                    _dlManager
                                                            .installedSizes[entry
                                                            .key] ??
                                                        0,
                                                  ),
                                                  style: NoklyrTheme.monoStyle(
                                                    context,
                                                    fontSize: 9.5,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Delete file & cache',
                                            visualDensity:
                                                VisualDensity.compact,
                                            icon: Icon(
                                              Icons.delete_outline,
                                              size: 17,
                                              color: sem.danger,
                                            ),
                                            onPressed: () async {
                                              await _dlManager.deleteModel(
                                                entry.value,
                                              );
                                              if (_urlCtrl.text ==
                                                      entry.value &&
                                                  mounted) {
                                                setState(
                                                  () => _urlCtrl.clear(),
                                                );
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _urlCtrl,
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 11,
                                ).copyWith(color: cs.onSurface),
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
                          style: NoklyrTheme.monoStyle(
                            context,
                            fontSize: 12,
                          ).copyWith(color: cs.onSurface),
                          decoration: const InputDecoration(
                            labelText: 'Base URL (custom proxy supported)',
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Required'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _apiKeyCtrl,
                          obscureText: true,
                          style: NoklyrTheme.monoStyle(
                            context,
                            fontSize: 12,
                          ).copyWith(color: cs.onSurface),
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
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 12,
                                ).copyWith(color: cs.onSurface),
                                decoration: const InputDecoration(
                                  labelText: 'Model',
                                  hintText: 'deepseek-chat / claude-sonnet-4-6',
                                ),
                              ),
                            ),
                            if (_kind != AgentBackendKind.remoteGateway) ...[
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: _fetchingModels
                                    ? null
                                    : _fetchModels,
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
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 6),
                            itemBuilder: (ctx, i) {
                              final m = _fetchedModels[i];
                              final selected = _modelCtrl.text.trim() == m.id;
                              final label = m.contextWindow != null
                                  ? '${m.id} (${ContextMeter.short(m.contextWindow!)})'
                                  : m.id;
                              return ChoiceChip(
                                label: Text(
                                  label,
                                  style:
                                      NoklyrTheme.monoStyle(
                                        ctx,
                                        fontSize: 11,
                                      ).copyWith(
                                        color: selected
                                            ? cs.onPrimary
                                            : cs.onSurfaceVariant,
                                      ),
                                ),
                                selected: selected,
                                selectedColor: cs.primary,
                                onSelected: (_) =>
                                    setState(() => _modelCtrl.text = m.id),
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
                        if (_kind == AgentBackendKind.anthropic ||
                            _kind == AgentBackendKind.openAiCompatible) ...[
                          const SizedBox(height: 12),
                          Text(
                            'TOOL ARCHITECTURE',
                            style: NoklyrTheme.monoStyle(context, fontSize: 10),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<ToolCallingMode>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(
                                  value: ToolCallingMode.code,
                                  label: Text('Code Mode (JS)'),
                                ),
                                ButtonSegment(
                                  value: ToolCallingMode.classic,
                                  label: Text('Classic'),
                                ),
                              ],
                              selected: {_toolCallingMode},
                              onSelectionChanged: (set) =>
                                  setState(() => _toolCallingMode = set.first),
                            ),
                          ),
                        ],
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
