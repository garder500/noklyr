import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';

/// Screen to add an AI Agent endpoint (Remote Gateway WS or OpenAI-compatible API).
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

  AgentBackendKind _kind = AgentBackendKind.remoteGateway;
  bool _saving = false;

  @override
  void dispose() {
    _labelCtrl.dispose();
    _urlCtrl.dispose();
    _modelCtrl.dispose();
    _apiKeyCtrl.dispose();
    _systemPromptCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(String preset) {
    setState(() {
      switch (preset) {
        case 'zeroclaw':
          _kind = AgentBackendKind.remoteGateway;
          _labelCtrl.text = 'ZeroClaw · VPS';
          _urlCtrl.text = 'ws://100.64.0.12:8788/ws';
          _modelCtrl.text = '';
        case 'ollama':
          _kind = AgentBackendKind.openAiCompatible;
          _labelCtrl.text = 'Ollama · Homelab';
          _urlCtrl.text = 'http://100.64.0.42:11434/v1';
          _modelCtrl.text = 'qwen3-coder:32b';
        case 'openrouter':
          _kind = AgentBackendKind.openAiCompatible;
          _labelCtrl.text = 'OpenRouter';
          _urlCtrl.text = 'https://openrouter.ai/api/v1';
          _modelCtrl.text = 'anthropic/claude-sonnet-4';
        case 'openai':
          _kind = AgentBackendKind.openAiCompatible;
          _labelCtrl.text = 'OpenAI';
          _urlCtrl.text = 'https://api.openai.com/v1';
          _modelCtrl.text = 'gpt-4o-mini';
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
      );
      if (mounted) Navigator.of(context).pop(created);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('New Agent Endpoint'),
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
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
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
                    'ZeroClaw (WS)',
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                  ),
                  onPressed: () => _applyPreset('zeroclaw'),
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
                    'OpenAI',
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: cs.onSurface),
                  ),
                  onPressed: () => _applyPreset('openai'),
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
                    SegmentedButton<AgentBackendKind>(
                      segments: const [
                        ButtonSegment(
                          value: AgentBackendKind.remoteGateway,
                          label: Text('Gateway WS'),
                        ),
                        ButtonSegment(
                          value: AgentBackendKind.openAiCompatible,
                          label: Text('OpenAI API'),
                        ),
                      ],
                      selected: {_kind},
                      onSelectionChanged: (set) =>
                          setState(() => _kind = set.first),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Label',
                        hintText: 'ZeroClaw · vps-prod',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _urlCtrl,
                      style: NoklyrTheme.monoStyle(context, fontSize: 12)
                          .copyWith(color: cs.onSurface),
                      decoration: InputDecoration(
                        labelText: 'Endpoint URL',
                        hintText: _kind == AgentBackendKind.remoteGateway
                            ? 'ws://100.64.0.12:8788/ws'
                            : 'https://api.openai.com/v1',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _modelCtrl,
                      style: NoklyrTheme.monoStyle(context, fontSize: 12)
                          .copyWith(color: cs.onSurface),
                      decoration: const InputDecoration(
                        labelText: 'Model (optional for Gateway)',
                        hintText: 'qwen3-coder:32b',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _apiKeyCtrl,
                      obscureText: true,
                      style: NoklyrTheme.monoStyle(context, fontSize: 12)
                          .copyWith(color: cs.onSurface),
                      decoration: const InputDecoration(
                        labelText: 'Bearer Token / API Key (encrypted)',
                      ),
                    ),
                    if (_kind == AgentBackendKind.openAiCompatible) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _systemPromptCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'System Prompt (optional)',
                          hintText: 'You are a concise DevOps assistant.',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
