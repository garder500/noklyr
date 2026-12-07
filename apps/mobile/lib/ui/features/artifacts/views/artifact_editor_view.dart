import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Full-screen Obsidian editor for creating or modifying an [AppArtifact].
class ArtifactEditorView extends StatefulWidget {
  const ArtifactEditorView({
    super.key,
    required this.repository,
    this.existing,
    this.initialScope,
    this.initialScopeId,
  });

  final ArtifactsRepository repository;
  final AppArtifact? existing;
  final ArtifactScope? initialScope;
  final String? initialScopeId;

  @override
  State<ArtifactEditorView> createState() => _ArtifactEditorViewState();
}

class _ArtifactEditorViewState extends State<ArtifactEditorView> {
  static const _editableScopes = <ArtifactScope>[
    ArtifactScope.global,
    ArtifactScope.conversation,
  ];
  static const _extensions = <String>['.svg', '.html', '.md', '.json', '.txt'];

  late ArtifactScope _scope;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _contentCtrl;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.existing != null;
  bool get _scopeLocked => _isEditing || widget.initialScopeId != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _scope = existing.scope;
    } else if (widget.initialScopeId != null) {
      _scope = widget.initialScope ?? ArtifactScope.global;
    } else if (widget.initialScope == ArtifactScope.conversation) {
      _scope = ArtifactScope.conversation;
    } else {
      // Other filter chips (Mini-Jeux / Projets) fall back to Global cleanly.
      _scope = ArtifactScope.global;
    }

    _nameCtrl = TextEditingController(text: existing?.name ?? '');
    _titleCtrl = TextEditingController(text: existing?.title ?? '');
    _descCtrl = TextEditingController(text: existing?.description ?? '');
    _contentCtrl = TextEditingController(text: existing?.content ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  String _detectedMime() {
    final existing = widget.existing;
    if (existing != null) return existing.mimeType;
    final raw = _nameCtrl.text.trim();
    if (raw.isEmpty) return 'text/plain';
    return AppArtifact.inferMimeType(raw);
  }

  void _applyExtension(String ext) {
    final raw = _nameCtrl.text.trim();
    final String next;
    if (raw.isEmpty) {
      next = 'asset$ext';
    } else {
      final slash = raw.lastIndexOf('/');
      final prefix = slash >= 0 ? raw.substring(0, slash + 1) : '';
      final file = slash >= 0 ? raw.substring(slash + 1) : raw;
      final dot = file.lastIndexOf('.');
      final stem = dot > 0 ? file.substring(0, dot) : file;
      next = '$prefix${stem.isEmpty ? 'asset' : stem}$ext';
    }
    setState(() {
      _nameCtrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final existing = widget.existing;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.repository.upsertArtifact(
        scope: existing?.scope ?? _scope,
        scopeId: existing?.scopeId ??
            (_scope == ArtifactScope.global
                ? ''
                : (widget.initialScopeId ?? 'manual')),
        name: existing?.name ?? _nameCtrl.text,
        title: _titleCtrl.text,
        description: _descCtrl.text,
        content: _contentCtrl.text,
        mimeType: existing?.mimeType,
        isBase64: false,
      );
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('FormatException: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final existing = widget.existing;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Modifier l’artifact', 'Edit artifact')
              : context.tr('Nouvel artifact', 'New artifact'),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              key: const Key('artifact-editor-save'),
              onPressed: _saving ? null : _save,
              child: Text(
                _saving
                    ? '…'
                    : (_isEditing
                        ? context.l10n.actionSave
                        : context.l10n.actionCreate),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            if (_error != null) ...[
              NoklyrErrorBanner(
                message: _error!,
                onDismiss: () => setState(() => _error = null),
              ),
              const SizedBox(height: 12),
            ],
            if (!_scopeLocked) ...[
              NoklyrSectionHeader(title: context.tr('Portée', 'Scope')),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final s in _editableScopes)
                    ChoiceChip(
                      key: Key('artifact-editor-scope-${s.name}'),
                      label: Text(
                        s.label,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11)
                            .copyWith(
                          color: _scope == s ? cs.onPrimary : cs.onSurfaceVariant,
                        ),
                      ),
                      selected: _scope == s,
                      selectedColor: cs.primary,
                      onSelected: (_) => setState(() => _scope = s),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _scope == ArtifactScope.global
                    ? context.tr(
                        'Accessible partout (Mini-Jeux via @global/…, Cockpit et Agent).',
                        'Accessible everywhere (Mini-Games via @global/…, Cockpit and Agent).',
                      )
                    : context.tr(
                        'Stocké dans l’espace Agent manuel.',
                        'Stored in the manual Agent space.',
                      ),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
            ] else ...[
              NoklyrSurfaceCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    NoklyrStatusPill(
                      label: _scope.label.toUpperCase(),
                      tone: _scope == ArtifactScope.global
                          ? NoklyrTone.success
                          : NoklyrTone.neutral,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        existing != null
                            ? existing.name
                            : '${_scope.label} · ${widget.initialScopeId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (!_isEditing) ...[
              TextField(
                key: const Key('artifact-editor-name'),
                controller: _nameCtrl,
                autofocus: true,
                textInputAction: TextInputAction.next,
                onChanged: (_) => setState(() {}),
                style: NoklyrTheme.monoStyle(context, fontSize: 12),
                decoration: InputDecoration(
                  labelText: context.tr('Nom / chemin', 'Name / path'),
                  hintText: context.tr(
                    'ex: icons/shield.svg ou notes/brief.md',
                    'e.g. icons/shield.svg or notes/brief.md',
                  ),
                  suffixText: _detectedMime(),
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final ext in _extensions) ...[
                      ActionChip(
                        label: Text(
                          ext,
                          style: NoklyrTheme.monoStyle(context, fontSize: 10.5),
                        ),
                        onPressed: () => _applyExtension(ext),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const Key('artifact-editor-title'),
              controller: _titleCtrl,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: context.tr('Titre (optionnel)', 'Title (optional)'),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('artifact-editor-desc'),
              controller: _descCtrl,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: context.tr(
                  'Description (optionnelle)',
                  'Description (optional)',
                ),
              ),
            ),
            const SizedBox(height: 14),
            NoklyrSectionHeader(title: context.tr('Contenu', 'Content')),
            TextField(
              key: const Key('artifact-editor-content'),
              controller: _contentCtrl,
              minLines: 10,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              style: NoklyrTheme.monoStyle(context, fontSize: 12).copyWith(
                height: 1.45,
              ),
              decoration: InputDecoration(
                hintText: context.tr(
                  '<svg …> ou Markdown / JSON / HTML…',
                  '<svg …> or Markdown / JSON / HTML…',
                ),
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
