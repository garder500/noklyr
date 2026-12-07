import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifact_blob_store.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/artifacts/views/artifact_editor_view.dart';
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

  static String _formatBytes(BuildContext context, int bytes) {
    if (bytes < 1024) return context.tr('$bytes o', '$bytes B');
    if (bytes < 1024 * 1024) {
      return context.tr(
        '${(bytes / 1024).toStringAsFixed(1)} Ko',
        '${(bytes / 1024).toStringAsFixed(1)} KB',
      );
    }
    return context.tr(
      '${(bytes / (1024 * 1024)).toStringAsFixed(2)} Mo',
      '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB',
    );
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

  Widget _buildLeading(AppArtifact a, ColorScheme cs) {
    if (a.isRasterImage) {
      Widget fallback() => Icon(_iconFor(a), size: 20, color: cs.onSurface);
      if (a.isFileBacked) {
        final file = File(a.storagePath!);
        if (file.existsSync()) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.file(
              file,
              width: 36,
              height: 36,
              fit: BoxFit.cover,
              cacheWidth: 120,
              errorBuilder: (_, _, _) => SizedBox(
                width: 36,
                height: 36,
                child: Center(child: fallback()),
              ),
            ),
          );
        }
      }
      final bytes = readArtifactBytesSync(a);
      if (bytes != null) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.memory(
            bytes,
            width: 36,
            height: 36,
            fit: BoxFit.cover,
            cacheWidth: 120,
            errorBuilder: (_, _, _) => SizedBox(
              width: 36,
              height: 36,
              child: Center(child: fallback()),
            ),
          ),
        );
      }
    }
    return Icon(_iconFor(a), size: 20, color: cs.onSurface);
  }

  Future<void> _openCreateDialog() async {
    final created = await Navigator.of(context).push<AppArtifact>(
      MaterialPageRoute<AppArtifact>(
        builder: (_) => ArtifactEditorView(
          repository: widget.repository,
          initialScope: _selectedScope,
          initialScopeId: widget.initialScopeId,
        ),
      ),
    );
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
      final targetScope = (widget.initialScopeId != null &&
              widget.initialScope != null)
          ? widget.initialScope!
          : ArtifactScope.global;
      final AppArtifact saved;
      if (isB64) {
        saved = await widget.repository.upsertBinaryArtifact(
          scope: targetScope,
          scopeId: widget.initialScopeId ?? '',
          name: safeName,
          bytes: Uint8List.fromList(bytes),
          mimeType: mime,
        );
      } else {
        saved = await widget.repository.upsertArtifact(
          scope: targetScope,
          scopeId: widget.initialScopeId ?? '',
          name: safeName,
          content: utf8.decode(bytes, allowMalformed: true),
          mimeType: mime,
          isBase64: false,
        );
      }
      await _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr('Importé : ${saved.name}', 'Imported: ${saved.name}'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr('Import impossible : $e', 'Import failed: $e'),
            ),
          ),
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
              '${context.tr('${_items.length} élément${_items.length > 1 ? 's' : ''}', '${_items.length} item${_items.length == 1 ? '' : 's'}')} · ${_formatBytes(context, totalBytes)}',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: context.tr('Importer un fichier', 'Import file'),
            icon: const Icon(Icons.upload_file_outlined, size: 20),
            onPressed: _importFile,
          ),
          IconButton(
            tooltip: context.tr('Nouvel artifact', 'New artifact'),
            icon: const Icon(Icons.add, size: 22),
            onPressed: _openCreateDialog,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => unawaited(_reload()),
                style: NoklyrTheme.monoStyle(context, fontSize: 12),
                decoration: InputDecoration(
                  hintText: context.tr(
                    'Rechercher (nom, MIME, description)...',
                    'Search (name, MIME, description)...',
                  ),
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
                    _scopeChip(null, context.tr('Tous', 'All')),
                    const SizedBox(width: 6),
                    for (final s in ArtifactScope.values) ...[
                      _scopeChip(
                        s,
                        s == ArtifactScope.global
                            ? context.tr('Globaux', 'Global')
                            : (s == ArtifactScope.game
                                  ? context.tr('Mini-Jeux', 'Mini-Games')
                                  : (s == ArtifactScope.project
                                        ? context.tr('Projets', 'Projects')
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
                      title: context.tr(
                        'Aucun artifact trouvé',
                        'No artifacts found',
                      ),
                      subtitle: context.tr(
                        'Demandez à votre assistant Agent de générer SVG, HTML, Markdown ou données JSON avec noklyr_artifacts, ou importez un fichier.',
                        'Ask your Agent assistant to generate SVG, HTML, Markdown, or JSON data with noklyr_artifacts, or import a file.',
                      ),
                      actionLabel: context.tr('+ Créer', '+ Create'),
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
                                _buildLeading(a, cs),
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
                                        '${a.name} · ${a.mimeType} · ${_formatBytes(context, a.sizeBytes)}',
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
                                  tooltip: context.tr(
                                    'Copier la référence',
                                    'Copy reference',
                                  ),
                                  icon: const Icon(Icons.link, size: 17),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: a.refUri),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          context.tr(
                                            'Copié : ${a.refUri}',
                                            'Copied: ${a.refUri}',
                                          ),
                                        ),
                                        duration: const Duration(milliseconds: 1200),
                                      ),
                                    );
                                  },
                                ),
                                IconButton(
                                  tooltip: context.l10n.actionDelete,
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
