import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';

/// Screen to create or edit an S3-compatible account or pinned bucket profile
/// (R2, AWS, MinIO, OVH, Scaleway, custom).
class AddS3ProfileView extends StatefulWidget {
  const AddS3ProfileView({
    super.key,
    required this.viewModel,
    this.initialProfile,
  });

  final StorageViewModel viewModel;
  final S3Profile? initialProfile;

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
  bool _testing = false;
  bool _obscureSecret = true;
  List<S3BucketInfo>? _discoveredBuckets;
  String? _testError;

  bool get _isEditing => widget.initialProfile != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialProfile;
    if (initial != null) {
      _provider = initial.provider;
      _labelCtrl.text = initial.label;
      _endpointCtrl.text = initial.endpoint;
      _regionCtrl.text = initial.region;
      _bucketCtrl.text = initial.bucket;
      _accessKeyCtrl.text = initial.accessKeyId;
      _secretKeyCtrl.text = initial.secretAccessKey;
      _pathStyle = initial.pathStyle;
    }
  }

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

  String _deriveLabel() {
    final typed = _labelCtrl.text.trim();
    if (typed.isNotEmpty) return typed;
    final bucket = _bucketCtrl.text.trim();
    if (bucket.isNotEmpty) return bucket;
    final endpoint = _endpointCtrl.text.trim();
    final uri = Uri.tryParse(
      endpoint.contains('://') ? endpoint : 'https://$endpoint',
    );
    final host = (uri?.host ?? '').trim();
    if (host.isNotEmpty) return '${_provider.name}-$host';
    return _provider.label;
  }

  Future<void> _testAndDiscover() async {
    if (!_formKey.currentState!.validate()) return;
    final restrictedHint = context.tr(
      '\nAstuce : cette clé IAM semble restreinte à un bucket précis. Saisissez le nom du bucket ci-dessus.',
      '\nTip: this IAM key appears restricted to a specific bucket. Enter the bucket name above.',
    );
    setState(() {
      _testing = true;
      _testError = null;
      _discoveredBuckets = null;
    });
    try {
      final buckets = await widget.viewModel.testAndDiscoverBuckets(
        provider: _provider,
        endpoint: _endpointCtrl.text.trim(),
        region: _regionCtrl.text.trim(),
        accessKeyId: _accessKeyCtrl.text.trim(),
        secretAccessKey: _secretKeyCtrl.text.trim(),
        pathStyle: _pathStyle,
      );
      if (!mounted) return;
      setState(() => _discoveredBuckets = buckets);
    } catch (e) {
      if (!mounted) return;
      final raw = e.toString();
      final hint = raw.contains('403') || raw.contains('AccessDenied')
          ? restrictedHint
          : '';
      setState(() => _testError = '$raw$hint');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final label = _deriveLabel();
      final bucket = _bucketCtrl.text.trim();
      final region = _regionCtrl.text.trim().isEmpty
          ? _provider.defaultRegion
          : _regionCtrl.text.trim();

      final initial = widget.initialProfile;
      if (initial != null) {
        final updated = initial.copyWith(
          label: label,
          provider: _provider,
          endpoint: _endpointCtrl.text.trim(),
          region: region,
          bucket: bucket,
          accessKeyId: _accessKeyCtrl.text.trim(),
          secretAccessKey: _secretKeyCtrl.text.trim(),
          pathStyle: _pathStyle,
        );
        await widget.viewModel.updateProfile(updated);
        if (mounted) {
          Navigator.of(context).pop(updated);
        }
      } else {
        final created = await widget.viewModel.addProfile(
          label: label,
          provider: _provider,
          endpoint: _endpointCtrl.text.trim(),
          region: region,
          bucket: bucket,
          accessKeyId: _accessKeyCtrl.text.trim(),
          secretAccessKey: _secretKeyCtrl.text.trim(),
          pathStyle: _pathStyle,
        );
        if (mounted) {
          Navigator.of(context).pop(created);
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final selectedBucket = _bucketCtrl.text.trim();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Modifier le compte S3', 'Edit S3 Account')
              : context.tr('Nouveau compte S3', 'New S3 Account'),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _submit,
              child: Text(context.l10n.actionSave),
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
                context.tr('PRÉRÉGLAGE FOURNISSEUR', 'PROVIDER PRESET'),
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
                        decoration: InputDecoration(
                          labelText: context.tr(
                            'Label (optionnel)',
                            'Label (optional)',
                          ),
                          hintText: 'r2-prod / minio-homelab',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _endpointCtrl,
                        style: NoklyrTheme.monoStyle(context, fontSize: 12)
                            .copyWith(color: cs.onSurface),
                        decoration: InputDecoration(
                          labelText: context.tr('URL Endpoint', 'Endpoint URL'),
                          hintText: _provider.endpointHint,
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? context.tr('Requis', 'Required')
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _bucketCtrl,
                              onChanged: (_) => setState(() {}),
                              style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                  .copyWith(color: cs.onSurface),
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'Bucket (optionnel — vide = discovery)',
                                  'Bucket (optional — empty = discovery)',
                                ),
                                hintText: context.tr(
                                  'Laisser vide pour découvrir',
                                  'Leave empty to discover',
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _regionCtrl,
                              style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                  .copyWith(color: cs.onSurface),
                              decoration: InputDecoration(
                                labelText: context.tr('Région', 'Region'),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          context.tr('URL Path-style', 'Path-style URL'),
                        ),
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
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _accessKeyCtrl,
                        style: NoklyrTheme.monoStyle(context, fontSize: 12)
                            .copyWith(color: cs.onSurface),
                        decoration: const InputDecoration(
                          labelText: 'Access Key ID',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? context.tr('Requis', 'Required')
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _secretKeyCtrl,
                        obscureText: _obscureSecret,
                        style: NoklyrTheme.monoStyle(context, fontSize: 12)
                            .copyWith(color: cs.onSurface),
                        decoration: InputDecoration(
                          labelText: context.tr(
                            'Secret Access Key (chiffré dans le coffre)',
                            'Secret Access Key (encrypted in Vault)',
                          ),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureSecret
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                            ),
                            onPressed: () =>
                                setState(() => _obscureSecret = !_obscureSecret),
                          ),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? context.tr('Requis', 'Required')
                            : null,
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: _testing ? null : _testAndDiscover,
                        icon: _testing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.radar_outlined, size: 16),
                        label: Text(
                          _testing
                              ? context.tr(
                                  'Découverte des buckets...',
                                  'Discovering buckets...',
                                )
                              : context.tr(
                                  'Tester & découvrir les buckets',
                                  'Test & Discover Buckets',
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_testError != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: sem.dangerBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: sem.danger.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    _testError!,
                    style: NoklyrTheme.monoStyle(context, fontSize: 11)
                        .copyWith(color: sem.danger),
                  ),
                ),
              ],
              if (_discoveredBuckets != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: sem.successBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: sem.success.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr(
                          '${_discoveredBuckets!.length} bucket(s) découvert(s)',
                          '${_discoveredBuckets!.length} bucket(s) discovered',
                        ),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: Text(
                              context.tr(
                                'Tous (discovery)',
                                'All (discovery)',
                              ),
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 11,
                              ).copyWith(
                                color: selectedBucket.isEmpty
                                    ? cs.onPrimary
                                    : cs.onSurface,
                              ),
                            ),
                            selected: selectedBucket.isEmpty,
                            selectedColor: cs.primary,
                            onSelected: (_) =>
                                setState(() => _bucketCtrl.clear()),
                          ),
                          for (final b in _discoveredBuckets!)
                            ChoiceChip(
                              label: Text(
                                b.name,
                                style: NoklyrTheme.monoStyle(
                                  context,
                                  fontSize: 11,
                                ).copyWith(
                                  color: selectedBucket == b.name
                                      ? cs.onPrimary
                                      : cs.onSurface,
                                ),
                              ),
                              selected: selectedBucket == b.name,
                              selectedColor: cs.primary,
                              onSelected: (_) =>
                                  setState(() => _bucketCtrl.text = b.name),
                            ),
                        ],
                      ),
                    ],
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
