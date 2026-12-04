import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/domain/models/ssh_quick_import.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';

/// Screen to create a new SSH node manually or via Quick Import (`ssh user@host -p 2222` / `~/.ssh/config`).
class AddNodeView extends StatefulWidget {
  const AddNodeView({
    super.key,
    required this.viewModel,
  });

  final NodesViewModel viewModel;

  @override
  State<AddNodeView> createState() => _AddNodeViewState();
}

class _AddNodeViewState extends State<AddNodeView> {
  final _formKey = GlobalKey<FormState>();
  final _quickImportCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '22');
  final _userCtrl = TextEditingController(text: 'root');
  final _tagsCtrl = TextEditingController(text: 'Prod');
  final _passwordCtrl = TextEditingController();

  SshAuthKind _authKind = SshAuthKind.ed25519Key;
  String? _selectedKeyId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final keys = widget.viewModel.keys;
    if (keys.isNotEmpty) {
      _selectedKeyId = keys.first.id;
    } else {
      _authKind = SshAuthKind.password;
    }
  }

  @override
  void dispose() {
    _quickImportCtrl.dispose();
    _labelCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _userCtrl.dispose();
    _tagsCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _applyQuickImport(String raw) {
    final parsed = parseSshQuickImport(raw);
    if (!parsed.hasAnyField) return;
    setState(() {
      if (parsed.label != null && parsed.label!.isNotEmpty) {
        _labelCtrl.text = parsed.label!;
      }
      if (parsed.host != null && parsed.host!.isNotEmpty) {
        _hostCtrl.text = parsed.host!;
      }
      if (parsed.port != null) {
        _portCtrl.text = parsed.port.toString();
      }
      if (parsed.username != null && parsed.username!.isNotEmpty) {
        _userCtrl.text = parsed.username!;
      }
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final tags = _tagsCtrl.text
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();

      final created = await widget.viewModel.addNode(
        label: _labelCtrl.text.trim(),
        host: _hostCtrl.text.trim(),
        port: int.tryParse(_portCtrl.text.trim()) ?? 22,
        username: _userCtrl.text.trim(),
        authKind: _authKind,
        sshKeyId: _authKind == SshAuthKind.password ? null : _selectedKeyId,
        password:
            _authKind == SshAuthKind.password ? _passwordCtrl.text : null,
        tags: tags,
      );

      if (mounted) {
        Navigator.of(context).pop(created);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final keys = widget.viewModel.keys;

    return Scaffold(
      appBar: AppBar(
        title: const Text('New SSH Node'),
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
            // Quick Import Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Quick Import',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const Spacer(),
                        Text(
                          'ssh CLI / ~/.ssh/config',
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _quickImportCtrl,
                      maxLines: 2,
                      style: NoklyrTheme.monoStyle(context, fontSize: 12)
                          .copyWith(color: cs.onSurface),
                      decoration: InputDecoration(
                        hintText: 'Paste: ssh deploy@100.64.0.12 -p 2222',
                        hintStyle: NoklyrTheme.monoStyle(context, fontSize: 11),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        isDense: true,
                      ),
                      onChanged: _applyQuickImport,
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final mlKit = MlKitToolsService();
                          try {
                            final path = await mlKit.capturePhoto();
                            if (path == null) return;
                            final codes = await mlKit.scanBarcodeFromFile(path);
                            String extracted =
                                codes.isNotEmpty ? codes.first.rawValue : '';
                            if (extracted.trim().isEmpty) {
                              final ocr = await mlKit.ocrFromFile(path);
                              extracted = ocr.text;
                            }
                            if (extracted.trim().isNotEmpty && mounted) {
                              _quickImportCtrl.text = extracted.trim();
                              _applyQuickImport(extracted.trim());
                            }
                          } catch (_) {}
                        },
                        icon: const Icon(
                          Icons.document_scanner_outlined,
                          size: 15,
                        ),
                        label: const Text('Scan Terminal Photo / QR (ML Kit)'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Connection Details Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: _labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Label',
                        hintText: 'vps-prod-eu',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            controller: _hostCtrl,
                            style: NoklyrTheme.monoStyle(context, fontSize: 13)
                                .copyWith(color: cs.onSurface),
                            decoration: const InputDecoration(
                              labelText: 'Host / IP',
                              hintText: '100.64.0.12',
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Required'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _portCtrl,
                            keyboardType: TextInputType.number,
                            style: NoklyrTheme.monoStyle(context, fontSize: 13)
                                .copyWith(color: cs.onSurface),
                            decoration: const InputDecoration(
                              labelText: 'Port',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _userCtrl,
                      style: NoklyrTheme.monoStyle(context, fontSize: 13)
                          .copyWith(color: cs.onSurface),
                      decoration: const InputDecoration(
                        labelText: 'Username',
                        hintText: 'deploy',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _tagsCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tags (comma-separated)',
                        hintText: 'Prod, Tailscale',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Authentication Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Authentication',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<SshAuthKind>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: SshAuthKind.ed25519Key,
                            label: Text('Ed25519', maxLines: 1, softWrap: false),
                          ),
                          ButtonSegment(
                            value: SshAuthKind.rsaKey,
                            label: Text('RSA', maxLines: 1, softWrap: false),
                          ),
                          ButtonSegment(
                            value: SshAuthKind.password,
                            label: Text('Password', maxLines: 1, softWrap: false),
                          ),
                        ],
                        selected: {_authKind},
                        onSelectionChanged: (set) {
                          setState(() => _authKind = set.first);
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_authKind == SshAuthKind.password)
                      TextFormField(
                        controller: _passwordCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Password (encrypted in SQLCipher)',
                        ),
                      )
                    else if (keys.isEmpty)
                      Text(
                        'No SSH keys in Vault yet. Add a PEM key in Vault → SSH Keys, or switch to Password.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                      )
                    else
                      DropdownButtonFormField<String>(
                        initialValue: _selectedKeyId ?? keys.first.id,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Vault SSH Key',
                        ),
                        items: keys
                            .map(
                              (k) => DropdownMenuItem(
                                value: k.id,
                                child: Text(
                                  '${k.label} (${k.algorithm})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _selectedKeyId = v),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}
