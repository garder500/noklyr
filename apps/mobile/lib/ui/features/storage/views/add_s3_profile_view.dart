import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';

/// Screen to configure a new S3-compatible bucket profile (R2, AWS, MinIO, OVH, Scaleway).
class AddS3ProfileView extends StatefulWidget {
  const AddS3ProfileView({
    super.key,
    required this.viewModel,
  });

  final StorageViewModel viewModel;

  @override
  State<AddS3ProfileView> createState() => _AddS3ProfileViewState();
}

class _AddS3ProfileViewState extends State<AddS3ProfileView> {
  final _formKey = GlobalKey<FormState>();
  final _labelCtrl = TextEditingController();
  final _endpointCtrl = TextEditingController();
  final _regionCtrl = TextEditingController(text: 'auto');
  final _bucketCtrl = TextEditingController();
  final _accessKeyCtrl = TextEditingController();
  final _secretKeyCtrl = TextEditingController();

  S3ProviderPreset _provider = S3ProviderPreset.r2;
  bool _pathStyle = true;
  bool _saving = false;

  @override
  void dispose() {
    _labelCtrl.dispose();
    _endpointCtrl.dispose();
    _regionCtrl.dispose();
    _bucketCtrl.dispose();
    _accessKeyCtrl.dispose();
    _secretKeyCtrl.dispose();
    super.dispose();
  }

  void _selectPreset(S3ProviderPreset preset) {
    setState(() {
      _provider = preset;
      _regionCtrl.text = preset.defaultRegion;
      _pathStyle = preset.defaultPathStyle;
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final created = await widget.viewModel.addProfile(
        label: _labelCtrl.text.trim().isEmpty
            ? _bucketCtrl.text.trim()
            : _labelCtrl.text.trim(),
        provider: _provider,
        endpoint: _endpointCtrl.text.trim(),
        region: _regionCtrl.text.trim(),
        bucket: _bucketCtrl.text.trim(),
        accessKeyId: _accessKeyCtrl.text.trim(),
        secretAccessKey: _secretKeyCtrl.text.trim(),
        pathStyle: _pathStyle,
      );
      if (mounted) {
        Navigator.of(context).pop(created);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('New S3 Bucket'),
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
              'PROVIDER PRESET',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: S3ProviderPreset.values
                  .map(
                    (preset) => ChoiceChip(
                      label: Text(
                        preset.label,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11)
                            .copyWith(
                          color: _provider == preset
                              ? cs.onPrimary
                              : cs.onSurfaceVariant,
                        ),
                      ),
                      selected: _provider == preset,
                      selectedColor: cs.primary,
                      onSelected: (_) => _selectPreset(preset),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    TextFormField(
                      controller: _labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Label',
                        hintText: 'r2-prod-backups',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _endpointCtrl,
                      style: NoklyrTheme.monoStyle(context, fontSize: 12)
                          .copyWith(color: cs.onSurface),
                      decoration: InputDecoration(
                        labelText: 'Endpoint URL',
                        hintText: _provider.endpointHint,
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: _bucketCtrl,
                            style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                .copyWith(color: cs.onSurface),
                            decoration: const InputDecoration(
                              labelText: 'Bucket',
                              hintText: 'noklyr-backups',
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Required'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _regionCtrl,
                            style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                .copyWith(color: cs.onSurface),
                            decoration: const InputDecoration(
                              labelText: 'Region',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Path-style URL'),
                      subtitle: Text(
                        _pathStyle
                            ? 'endpoint/bucket/key (R2, MinIO)'
                            : 'bucket.endpoint/key (AWS virtual-host)',
                        style: NoklyrTheme.monoStyle(context, fontSize: 10),
                      ),
                      value: _pathStyle,
                      onChanged: (v) => setState(() => _pathStyle = v),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    TextFormField(
                      controller: _accessKeyCtrl,
                      style: NoklyrTheme.monoStyle(context, fontSize: 12)
                          .copyWith(color: cs.onSurface),
                      decoration: const InputDecoration(
                        labelText: 'Access Key ID',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _secretKeyCtrl,
                      obscureText: true,
                      style: NoklyrTheme.monoStyle(context, fontSize: 12)
                          .copyWith(color: cs.onSurface),
                      decoration: const InputDecoration(
                        labelText: 'Secret Access Key (encrypted in Vault)',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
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
