import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/storage/views/add_s3_profile_view.dart';
import 'package:noklyr/ui/features/storage/views/s3_object_editor_view.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// S3 / R2 / MinIO Account & Object Storage browser, uploader, presigned URL sharer & inline editor.
class StorageView extends StatefulWidget {
  const StorageView({
    super.key,
    required this.viewModel,
  });

  final StorageViewModel viewModel;

  @override
  State<StorageView> createState() => _StorageViewState();
}

class _StorageViewState extends State<StorageView> {
  StorageViewModel get viewModel => widget.viewModel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (viewModel.selectedProfile != null &&
          !viewModel.isLoadingBuckets &&
          !viewModel.isLoadingObjects &&
          viewModel.discoveredBuckets.isEmpty &&
          viewModel.filteredEntries.isEmpty &&
          viewModel.error == null) {
        viewModel.refresh();
      }
    });
  }

  Future<void> _openAddProfile(
    BuildContext context, {
    S3Profile? initialProfile,
  }) async {
    final saved = await Navigator.of(context).push<S3Profile>(
      MaterialPageRoute<S3Profile>(
        builder: (_) => AddS3ProfileView(
          viewModel: viewModel,
          initialProfile: initialProfile,
        ),
      ),
    );
    if (saved != null) {
      await viewModel.refresh();
    }
  }

  Future<void> _createBucket(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final bucketName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nouveau bucket S3'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          style: NoklyrTheme.monoStyle(ctx, fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'Nom du bucket',
            hintText: 'noklyr-assets',
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: const Text('Créer'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (bucketName == null || bucketName.isEmpty || !context.mounted) return;
    try {
      await viewModel.createBucket(bucketName);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bucket $bucketName créé')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Création impossible : $e')),
        );
      }
    }
  }

  Future<void> _createFolder(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final folderName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nouveau dossier'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          style: NoklyrTheme.monoStyle(ctx, fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'Nom du dossier',
            hintText: 'backups',
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: const Text('Créer'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (folderName == null || folderName.isEmpty || !context.mounted) return;
    try {
      await viewModel.createFolder(folderName);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Création dossier échouée : $e')),
        );
      }
    }
  }

  Future<void> _uploadFile(BuildContext context) async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;

    final file = picked.first;
    final path = file.path;
    if (path == null) return;
    final bytes = await File(path).readAsBytes();

    try {
      await viewModel.uploadBytes(file.name, bytes);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Uploaded ${file.name}')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload failed: $e')),
        );
      }
    }
  }

  Future<void> _downloadObject(BuildContext context, S3ObjectEntry entry) async {
    try {
      final bytes = await viewModel.getObjectBytes(entry.key);
      final dir = await getApplicationDocumentsDirectory();
      final outPath = p.join(dir.path, entry.name);
      await File(outPath).writeAsBytes(bytes);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Téléchargé : $outPath')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Téléchargement impossible : $e')),
        );
      }
    }
  }

  Future<void> _createNewTextFile(BuildContext context) async {
    final nameCtrl = TextEditingController(text: 'config.yaml');
    final fileName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Text / YAML File'),
        content: TextField(
          controller: nameCtrl,
          style: NoklyrTheme.monoStyle(ctx, fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'File name',
            hintText: 'agent.yaml',
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();

    if (fileName == null || fileName.isEmpty || !context.mounted) return;
    final key = '${viewModel.currentPrefix}$fileName';
    final entry = S3ObjectEntry(key: key, name: fileName, isPrefix: false);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => S3ObjectEditorView(
          entry: entry,
          viewModel: viewModel,
          initialContent: '',
        ),
      ),
    );
  }

  Future<void> _showProfileSettings(
    BuildContext context,
    S3Profile profile,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => ListenableBuilder(
        listenable: viewModel,
        builder: (ctx, _) {
          final current = viewModel.selectedProfile ?? profile;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          current.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(ctx)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openAddProfile(context, initialProfile: current);
                        },
                        child: const Text('Modifier'),
                      ),
                      TextButton(
                        onPressed: () async {
                          await viewModel.deleteProfile(current.id);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        child: Text(
                          'Delete',
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${current.endpoint} · ${current.hasPinnedBucket ? current.bucket : 'discovery'} (${current.region})',
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 11),
                  ),
                  const SizedBox(height: 12),
                  const Divider(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Share with noklyr-mcp'),
                    subtitle: Text(
                      'Opt-in · E2E synced via X25519 (v0.2)',
                      style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                    ),
                    value: current.shareWithMcp,
                    onChanged: (v) => viewModel
                        .updateProfile(current.copyWith(shareWithMcp: v)),
                  ),
                  if (current.shareWithMcp) ...[
                    _PolicyRow(
                      tool: 's3.list',
                      policy: current.mcpListPolicy,
                      onTap: () => viewModel.updateProfile(
                        current.copyWith(
                          mcpListPolicy: current.mcpListPolicy.next,
                        ),
                      ),
                    ),
                    _PolicyRow(
                      tool: 's3.get',
                      policy: current.mcpGetPolicy,
                      onTap: () => viewModel.updateProfile(
                        current.copyWith(
                          mcpGetPolicy: current.mcpGetPolicy.next,
                        ),
                      ),
                    ),
                    _PolicyRow(
                      tool: 's3.put',
                      policy: current.mcpPutPolicy,
                      onTap: () => viewModel.updateProfile(
                        current.copyWith(
                          mcpPutPolicy: current.mcpPutPolicy.next,
                        ),
                      ),
                    ),
                    _PolicyRow(
                      tool: 's3.delete',
                      policy: current.mcpDeletePolicy,
                      onTap: () => viewModel.updateProfile(
                        current.copyWith(
                          mcpDeletePolicy: current.mcpDeletePolicy.next,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final profile = viewModel.selectedProfile;
        final browsingBuckets = viewModel.isBrowsingBuckets;
        final buckets = viewModel.filteredBuckets;
        final entries = viewModel.filteredEntries;
        final busy = viewModel.isLoadingBuckets || viewModel.isLoadingObjects;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Storage'),
            actions: [
              if (profile != null) ...[
                IconButton(
                  tooltip: 'Compte & MCP settings',
                  onPressed: () => _showProfileSettings(context, profile),
                  icon: const Icon(Icons.tune, size: 20),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  onPressed: busy ? null : viewModel.refresh,
                  icon: const Icon(Icons.refresh, size: 20),
                ),
              ],
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: () => _openAddProfile(context),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                  ),
                  child: const Text('+ S3'),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: viewModel.isLoadingProfiles
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : profile == null
                    ? NoklyrEmptyState(
                        icon: Icons.dns_outlined,
                        badge: 'S3 SigV4 · Discovery',
                        title: 'Aucun compte S3 configuré',
                        subtitle:
                            'Connectez un compte AWS S3, Cloudflare R2, MinIO, OVH ou Scaleway (bucket optionnel avec discovery automatique).',
                        actionLabel: '+ Ajouter un compte S3',
                        onAction: () => _openAddProfile(context),
                      )
                    : RefreshIndicator(
                        onRefresh: viewModel.refresh,
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            // Account / Profile selector pills
                            SizedBox(
                              height: 36,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: viewModel.profiles.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 8),
                                itemBuilder: (context, index) {
                                  final p = viewModel.profiles[index];
                                  final selected = p.id == profile.id;
                                  return ChoiceChip(
                                    label: Text(
                                      p.label,
                                      style: NoklyrTheme.monoStyle(
                                        context,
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
                                        viewModel.selectProfile(p.id),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 12),

                            if (browsingBuckets) ...[
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Buckets · ${profile.label}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 12,
                                      ).copyWith(
                                        color: cs.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => _createBucket(context),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                    ),
                                    child: Text(
                                      '+ Bucket',
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ).copyWith(color: cs.onSurface),
                                    ),
                                  ),
                                ],
                              ),
                            ] else ...[
                              // Breadcrumb row
                              Row(
                                children: [
                                  if (viewModel.canNavigateUp)
                                    IconButton(
                                      tooltip: viewModel.currentPrefix.isEmpty
                                          ? 'Retour aux buckets'
                                          : 'Dossier parent',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: viewModel.navigateUp,
                                      icon: const Icon(
                                        Icons.arrow_upward,
                                        size: 18,
                                      ),
                                    ),
                                  Expanded(
                                    child: Text(
                                      '${viewModel.activeBucket ?? ''}/${viewModel.currentPrefix}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ).copyWith(color: cs.onSurface),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  OutlinedButton(
                                    onPressed: () => _createFolder(context),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                    ),
                                    child: Text(
                                      '+ Dossier',
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ).copyWith(color: cs.onSurface),
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => _createNewTextFile(context),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                    ),
                                    child: Text(
                                      '+ Fichier',
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ).copyWith(color: cs.onSurface),
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => _uploadFile(context),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                    ),
                                    child: Text(
                                      'Upload',
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ).copyWith(color: cs.onSurface),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 10),

                            // Filter input
                            TextField(
                              onChanged: viewModel.setSearchQuery,
                              style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                  .copyWith(color: cs.onSurface),
                              decoration: InputDecoration(
                                hintText: browsingBuckets
                                    ? 'Filtrer les buckets...'
                                    : 'Filtrer les objets...',
                                hintStyle:
                                    NoklyrTheme.monoStyle(context, fontSize: 12),
                                prefixIcon: const Icon(Icons.search, size: 18),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),

                            if (busy)
                              const Padding(
                                padding: EdgeInsets.all(24),
                                child: Center(
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                              )
                            else if (viewModel.error != null)
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        viewModel.error!,
                                        style: NoklyrTheme.monoStyle(
                                          context,
                                          fontSize: 11,
                                        ).copyWith(color: cs.error),
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          OutlinedButton(
                                            onPressed: viewModel.refresh,
                                            child: const Text('Retry'),
                                          ),
                                          OutlinedButton(
                                            onPressed: () => _openAddProfile(
                                              context,
                                              initialProfile: profile,
                                            ),
                                            child: const Text('Modifier'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else if (browsingBuckets) ...[
                              if (buckets.isEmpty)
                                Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Center(
                                      child: Text(
                                        'Aucun bucket trouvé (tirez pour rafraîchir ou créez un bucket)',
                                        textAlign: TextAlign.center,
                                        style: NoklyrTheme.monoStyle(
                                          context,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              else
                                Card(
                                  child: Column(
                                    children: [
                                      for (var i = 0; i < buckets.length; i++) ...[
                                        if (i > 0) const Divider(),
                                        _BucketRow(
                                          bucket: buckets[i],
                                          onTap: () => viewModel
                                              .openBucket(buckets[i].name),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                            ] else if (entries.isEmpty)
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Center(
                                    child: Text(
                                      'Empty prefix (pull to refresh or tap + Fichier / Upload)',
                                      textAlign: TextAlign.center,
                                      style: NoklyrTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else ...[
                              Card(
                                child: Column(
                                  children: [
                                    for (var i = 0; i < entries.length; i++) ...[
                                      if (i > 0) const Divider(),
                                      _ObjectRow(
                                        entry: entries[i],
                                        onTap: () {
                                          final e = entries[i];
                                          if (e.isPrefix) {
                                            viewModel.navigateToPrefix(e.key);
                                          } else {
                                            Navigator.of(context).push(
                                              MaterialPageRoute<void>(
                                                builder: (_) =>
                                                    S3ObjectEditorView(
                                                  entry: e,
                                                  viewModel: viewModel,
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                        onDownload: entries[i].isPrefix
                                            ? null
                                            : () => _downloadObject(
                                                  context,
                                                  entries[i],
                                                ),
                                        onCopyUrl: entries[i].isPrefix
                                            ? null
                                            : () async {
                                                final uri = viewModel
                                                    .generatePresignedUrl(
                                                  entries[i].key,
                                                );
                                                await Clipboard.setData(
                                                  ClipboardData(
                                                    text: uri.toString(),
                                                  ),
                                                );
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(
                                                    const SnackBar(
                                                      content: Text(
                                                        'Presigned URL (15m) copied',
                                                      ),
                                                    ),
                                                  );
                                                }
                                              },
                                        onDelete: entries[i].isPrefix
                                            ? null
                                            : () => viewModel
                                                .deleteObject(entries[i].key),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (viewModel.hasMoreObjects) ...[
                                const SizedBox(height: 10),
                                OutlinedButton(
                                  onPressed: viewModel.isLoadingMore
                                      ? null
                                      : viewModel.loadMoreObjects,
                                  child: Text(
                                    viewModel.isLoadingMore
                                        ? 'Chargement...'
                                        : 'Charger plus d\'objets…',
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
          ),
        );
      },
    );
  }
}

class _BucketRow extends StatelessWidget {
  const _BucketRow({
    required this.bucket,
    required this.onTap,
  });

  final S3BucketInfo bucket;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final date = bucket.creationDate?.toLocal();
    final dateStr = date == null
        ? 'bucket'
        : 'créé le ${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    return ListTile(
      dense: true,
      leading: Icon(Icons.storage_outlined, size: 20, color: cs.onSurfaceVariant),
      title: Text(
        bucket.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: NoklyrTheme.monoStyle(context, fontSize: 12)
            .copyWith(color: cs.onSurface),
      ),
      subtitle: Text(
        dateStr,
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      trailing: const Icon(Icons.chevron_right, size: 18),
      onTap: onTap,
    );
  }
}

class _ObjectRow extends StatelessWidget {
  const _ObjectRow({
    required this.entry,
    required this.onTap,
    this.onDownload,
    this.onCopyUrl,
    this.onDelete,
  });

  final S3ObjectEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onDownload;
  final VoidCallback? onCopyUrl;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final icon = entry.isPrefix
        ? Icons.folder_outlined
        : entry.isImage
            ? Icons.image_outlined
            : entry.isTextEditable
                ? Icons.description_outlined
                : Icons.insert_drive_file_outlined;

    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20, color: cs.onSurfaceVariant),
      title: Text(
        entry.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: NoklyrTheme.monoStyle(context, fontSize: 12)
            .copyWith(color: cs.onSurface),
      ),
      subtitle: Text(
        '${entry.formattedSize}${entry.isTextEditable ? ' · editable' : ''}',
        style: NoklyrTheme.monoStyle(context, fontSize: 10),
      ),
      trailing: entry.isPrefix
          ? const Icon(Icons.chevron_right, size: 18)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onCopyUrl != null)
                  IconButton(
                    tooltip: 'Copy Presigned URL',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.link, size: 18),
                    onPressed: onCopyUrl,
                  ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 18),
                  padding: EdgeInsets.zero,
                  onSelected: (action) {
                    switch (action) {
                      case 'download':
                        onDownload?.call();
                      case 'copy':
                        onCopyUrl?.call();
                      case 'delete':
                        onDelete?.call();
                    }
                  },
                  itemBuilder: (_) => [
                    if (onDownload != null)
                      const PopupMenuItem(
                        value: 'download',
                        child: Text('Télécharger'),
                      ),
                    if (onCopyUrl != null)
                      const PopupMenuItem(
                        value: 'copy',
                        child: Text('Copier lien présigné (15m)'),
                      ),
                    if (onDelete != null)
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Supprimer'),
                      ),
                  ],
                ),
              ],
            ),
      onTap: onTap,
    );
  }
}

class _PolicyRow extends StatelessWidget {
  const _PolicyRow({
    required this.tool,
    required this.policy,
    required this.onTap,
  });

  final String tool;
  final ToolPolicy policy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    final color = switch (policy) {
      ToolPolicy.auto => sem.success,
      ToolPolicy.confirm => sem.warning,
      ToolPolicy.deny => sem.danger,
    };
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        tool,
        style: NoklyrTheme.monoStyle(context, fontSize: 12)
            .copyWith(color: Theme.of(context).colorScheme.onSurface),
      ),
      trailing: Text(
        '${policy.label} ↻',
        style: NoklyrTheme.monoStyle(context, fontSize: 11)
            .copyWith(color: color, fontWeight: FontWeight.w600),
      ),
      onTap: onTap,
    );
  }
}
