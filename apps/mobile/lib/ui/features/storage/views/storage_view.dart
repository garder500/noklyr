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

/// S3 / R2 / MinIO Object Storage browser, uploader, presigned URL sharer & inline editor.
class StorageView extends StatelessWidget {
  const StorageView({
    super.key,
    required this.viewModel,
  });

  final StorageViewModel viewModel;

  Future<void> _openAddProfile(BuildContext context) async {
    final created = await Navigator.of(context).push<S3Profile>(
      MaterialPageRoute<S3Profile>(
        builder: (_) => AddS3ProfileView(viewModel: viewModel),
      ),
    );
    if (created != null) {
      await viewModel.refreshObjects();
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
                          style: Theme.of(ctx)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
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
                    '${current.endpoint} · ${current.bucket} (${current.region})',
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
        final entries = viewModel.filteredEntries;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Storage'),
            actions: [
              if (profile != null) ...[
                IconButton(
                  tooltip: 'Bucket & MCP settings',
                  onPressed: () => _showProfileSettings(context, profile),
                  icon: const Icon(Icons.tune, size: 20),
                ),
                IconButton(
                  tooltip: 'Refresh objects',
                  onPressed:
                      viewModel.isLoadingObjects ? null : viewModel.refreshObjects,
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
                  child: const Text('+ Bucket'),
                ),
              ),
            ],
          ),
          body: viewModel.isLoadingProfiles
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : profile == null
                  ? NoklyrEmptyState(
                      icon: Icons.dns_outlined,
                      badge: 'S3 SigV4 · v0.1',
                      title: 'No storage buckets configured',
                      subtitle:
                          'Browse AWS S3, Cloudflare R2, MinIO, OVH, or Scaleway buckets, preview files, share presigned URLs, and edit text/YAML configs inline.',
                      actionLabel: '+ Add S3 Bucket',
                      onAction: () => _openAddProfile(context),
                    )
                  : RefreshIndicator(
                      onRefresh: viewModel.refreshObjects,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          // Bucket profile selector pills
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

                          // Breadcrumb & action bar
                          Row(
                            children: [
                              if (viewModel.currentPrefix.isNotEmpty)
                                IconButton(
                                  tooltip: 'Up one folder',
                                  onPressed: viewModel.navigateUp,
                                  icon: const Icon(
                                    Icons.arrow_upward,
                                    size: 18,
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  '${profile.bucket}/${viewModel.currentPrefix}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
                                  '+ File',
                                  style: NoklyrTheme.monoStyle(
                                    context,
                                    fontSize: 11,
                                  ).copyWith(color: cs.onSurface),
                                ),
                              ),
                              const SizedBox(width: 6),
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
                          const SizedBox(height: 10),

                          // Filter input
                          TextField(
                            onChanged: viewModel.setSearchQuery,
                            style: NoklyrTheme.monoStyle(context, fontSize: 12)
                                .copyWith(color: cs.onSurface),
                            decoration: InputDecoration(
                              hintText: 'Filter objects...',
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

                          if (viewModel.isLoadingObjects)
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
                                    OutlinedButton(
                                      onPressed: viewModel.refreshObjects,
                                      child: const Text('Retry'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else if (entries.isEmpty)
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Center(
                                  child: Text(
                                    'Empty prefix (pull to refresh or tap + File / Upload)',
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
                        ],
                      ),
                    ),
        );
      },
    );
  }
}

class _ObjectRow extends StatelessWidget {
  const _ObjectRow({
    required this.entry,
    required this.onTap,
    this.onCopyUrl,
    this.onDelete,
  });

  final S3ObjectEntry entry;
  final VoidCallback onTap;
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
                    icon: const Icon(Icons.link, size: 18),
                    onPressed: onCopyUrl,
                  ),
                if (onDelete != null)
                  IconButton(
                    tooltip: 'Delete object',
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: onDelete,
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
