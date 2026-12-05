import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/artifacts/views/artifact_viewer_view.dart';

/// Unified Vault Artifact browser usable across Global, Mini-Game, Project,
/// and Agent scopes: search, preview SVG/HTML/Markdown/images/JSON, import files.
class ArtifactsView extends StatefulWidget {
  const ArtifactsView({
    super.key,
    required this.repository,
    this.initialScope,
    this.initialScopeId,
    this.headerTitle,
  });

  final ArtifactsRepository repository;
  final ArtifactScope? initialScope;
  final String? initialScopeId;
  final String? headerTitle;

  @override
  State<ArtifactsView> createState() => _ArtifactsViewState();
}

class _ArtifactsViewState extends State<ArtifactsView> {
  final _searchCtrl = TextEditingController();
  ArtifactScope? _selectedScope;
  List<AppArtifact> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _selectedScope = widget.initialScope;
    unawaited(_reload());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (mounted) setState(() => _loading = true);
    try {
      final list = await widget.repository.listAll(
        scope: _selectedScope,
        scopeId: widget.initialScopeId,
        query: _searchCtrl.text,
      );
      if (mounted) {
        setState(() {
          _items = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes o';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} Ko';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} Mo';
  }

  static IconData _iconFor(AppArtifact a) {
    if (a.isSvg) return Icons.gesture_outlined;
    if (a.isHtml) return Icons.html;
    if (a.isMarkdown) return Icons.description_outlined;
    if (a.isJson) return Icons.data_object;
    if (a.isRasterImage) return Icons.image_outlined;
    if (a.mimeType.startsWith('audio/')) return Icons.audiotrack_outlined;
    return Icons.insert_drive_file_outlined;
  }

  Future<void> _openCreateDialog() async {
    var scope = _selectedScope ?? ArtifactScope.global;
    if (widget.initialScopeId != null && scope == ArtifactScope.global) {
      scope = widget.initialScope ?? ArtifactScope.global;
    }
    final nameCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final contentCtrl = TextEditingController();
    String? error;

    final created = await showDialog<AppArtifact>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Nouvel artifact'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.initialScopeId == null)
                    DropdownButtonFormField<ArtifactScope>(
                      initialValue: scope,
                      decoration: const InputDecoration(labelText: 'Portée'),
                      items: [
                        for (final s in [
                          ArtifactScope.global,
                          ArtifactScope.conversation,
                        ])
                          DropdownMenuItem(value: s, child: Text(s.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => scope = v);
                      },
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Nom / chemin',
                      hintText: 'ex: icons/shield.svg ou notes/brief.md',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Titre (optionnel)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: contentCtrl,
                    maxLines: 8,
                    minLines: 4,
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 11),
                    decoration: const InputDecoration(
                      labelText: 'Contenu',
                      alignLabelWithHint: true,
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: NoklyrTheme.monoStyle(ctx, fontSize: 10).copyWith(
                        color: Theme.of(ctx).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  final saved = await widget.repository.upsertArtifact(
                    scope: scope,
                    scopeId: scope == ArtifactScope.global
                        ? ''
                        : (widget.initialScopeId ?? 'manual'),
                    name: nameCtrl.text,
                    title: titleCtrl.text,
                    content: contentCtrl.text,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop(saved);
                } catch (e) {
                  setDialogState(() => error = e.toString());
                }
              },
              child: const Text('Créer'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    titleCtrl.dispose();
    contentCtrl.dispose();

    if (created != null) {
      await _reload();
    }
  }

  Future<void> _importFile() async {
    try {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      final rawName = file.name.trim().isEmpty ? 'imported.bin' : file.name.trim();
      final safeName = rawName.replaceAll(RegExp(r'[^a-zA-Z0-9._\-]'), '_');
      final mime = AppArtifact.inferMimeType(safeName);
      final isB64 = AppArtifact.inferIsBase64(mime);
      final content = isB64 ? base64Encode(bytes) : utf8.decode(bytes, allowMalformed: true);
      final targetScope = (widget.initialScopeId != null &&
              widget.initialScope != null)
          ? widget.initialScope!
          : ArtifactScope.global;
      final saved = await widget.repository.upsertArtifact(
        scope: targetScope,
        scopeId: widget.initialScopeId ?? '',
        name: safeName,
        content: content,
        mimeType: mime,
        isBase64: isB64,
      );
      await _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Importé : ${saved.name}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import impossible : $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final totalBytes = _items.fold<int>(0, (s, a) => s + a.sizeBytes);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.headerTitle ?? 'Artifacts'),
            Text(
              '${_items.length} élément${_items.length > 1 ? 's' : ''} · ${_formatBytes(totalBytes)}',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Importer un fichier',
            icon: const Icon(Icons.upload_file_outlined, size: 20),
            onPressed: _importFile,
          ),
          IconButton(
            tooltip: 'Nouvel artifact',
            icon: const Icon(Icons.add, size: 22),
            onPressed: _openCreateDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => unawaited(_reload()),
              style: NoklyrTheme.monoStyle(context, fontSize: 12),
              decoration: InputDecoration(
                hintText: 'Rechercher (nom, MIME, description)...',
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () {
                          _searchCtrl.clear();
                          unawaited(_reload());
                        },
                      ),
              ),
            ),
          ),
          if (widget.initialScopeId == null)
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  _scopeChip(null, 'Tous'),
                  const SizedBox(width: 6),
                  for (final s in ArtifactScope.values) ...[
                    _scopeChip(
                      s,
                      s == ArtifactScope.global
                          ? 'Globaux'
                          : (s == ArtifactScope.game
                                ? 'Mini-Jeux'
                                : (s == ArtifactScope.project
                                      ? 'Projets'
                                      : 'Agent')),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _items.isEmpty
                ? NoklyrEmptyState(
                    icon: Icons.layers_outlined,
                    badge: 'ARTIFACT VAULT',
                    title: 'Aucun artifact trouvé',
                    subtitle:
                        'Demandez à votre assistant Agent de générer SVG, HTML, '
                        'Markdown ou données JSON avec noklyr_artifacts, ou importez un fichier.',
                    actionLabel: '+ Créer',
                    onAction: _openCreateDialog,
                  )
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final a = _items[i];
                        return NoklyrSurfaceCard(
                          onTap: () async {
                            await Navigator.of(context).push<bool>(
                              MaterialPageRoute<bool>(
                                builder: (_) => ArtifactViewerView(
                                  artifact: a,
                                  repository: widget.repository,
                                ),
                              ),
                            );
                            await _reload();
                          },
                          child: Row(
                            children: [
                              Icon(_iconFor(a), size: 20, color: cs.onSurface),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            a.displayTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        NoklyrStatusPill(
                                          label: a.scope.label.toUpperCase(),
                                          tone: a.isGlobal
                                              ? NoklyrTone.success
                                              : NoklyrTone.neutral,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${a.name} · ${a.mimeType} · ${_formatBytes(a.sizeBytes)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Copier la référence',
                                icon: const Icon(Icons.link, size: 17),
                                onPressed: () {
                                  Clipboard.setData(
                                    ClipboardData(text: a.refUri),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Copié : ${a.refUri}'),
                                      duration: const Duration(milliseconds: 1200),
                                    ),
                                  );
                                },
                              ),
                              IconButton(
                                tooltip: 'Supprimer',
                                icon: const Icon(Icons.delete_outline, size: 17),
                                onPressed: () async {
                                  await widget.repository.deleteById(a.id);
                                  await _reload();
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _scopeChip(ArtifactScope? scope, String label) {
    final selected = _selectedScope == scope;
    final cs = Theme.of(context).colorScheme;
    return ChoiceChip(
      label: Text(
        label,
        style: NoklyrTheme.monoStyle(context, fontSize: 10.5).copyWith(
          color: selected ? cs.onPrimary : cs.onSurfaceVariant,
        ),
      ),
      selected: selected,
      selectedColor: cs.primary,
      onSelected: (_) {
        setState(() => _selectedScope = scope);
        unawaited(_reload());
      },
    );
  }
}
