import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_code_editor.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/editor/code_editor_view.dart';

/// Lignes affichées au maximum dans l'aperçu (le reste est signalé, pas perdu).
const int workspacePreviewLineLimit = 200;

/// `true` quand l'écriture est refusée par la politique du VFS
/// (`ToolPolicy.deny`, par exemple hors `/plans/*.md` en Plan Mode).
Future<bool> workspaceFileIsReadOnly(NoklyrVfs vfs, String path) async {
  try {
    final policy = await vfs.resolvePolicy(path, VfsOperation.write);
    return policy == ToolPolicy.deny;
  } on Object {
    return true;
  }
}

/// Explorateur du workspace local monté dans le VFS (`/`, `/plans`, …).
///
/// Fil d'Ariane, descente dans les dossiers, pull-to-refresh. Un fichier texte
/// s'ouvre dans [NoklyrCodeEditor] quand l'écriture est autorisée et que le
/// fichier tient sous [workspacePreviewLineLimit] lignes ; sinon un aperçu
/// monospace tronqué propose « Modifier ».
class WorkspaceFilesView extends StatefulWidget {
  const WorkspaceFilesView({
    super.key,
    required this.vfs,
    this.initialPath = '/',
    this.title,
  });

  final NoklyrVfs vfs;
  final String initialPath;
  final String? title;

  @override
  State<WorkspaceFilesView> createState() => _WorkspaceFilesViewState();
}

class _WorkspaceFilesViewState extends State<WorkspaceFilesView> {
  late String _path = widget.initialPath;
  late Future<List<VfsEntry>> _entries;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _entries = _list(_path);
  }

  Future<List<VfsEntry>> _list(String path) =>
      widget.vfs.list(path, includeHidden: false);

  /// Téléverse un fichier du téléphone dans le dossier courant du VFS.
  ///
  /// Fonctionne sur le workspace local, un nœud SSH (`/nodes/…`, SFTP) et un
  /// bucket S3 (`/s3/…`) ; les montages texte seul refusent explicitement.
  Future<void> _importFile() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty || !mounted) return;
    final file = picked.first;
    final localPath = file.path;
    if (localPath == null || localPath.isEmpty) {
      _snack(
        context.tr(
          'Fichier local indisponible pour « ${file.name} ».',
          'Local file unavailable for "${file.name}".',
        ),
      );
      return;
    }
    final target = '$_path/${file.name}'.replaceAll('//', '/');
    setState(() => _importing = true);
    try {
      final written = await widget.vfs.uploadFile(localPath, target);
      if (!mounted) return;
      _snack(
        context.tr(
          '« ${file.name} » téléversé (${_formatBytes(written)}).',
          'Uploaded "${file.name}" (${_formatBytes(written)}).',
        ),
      );
      await _refresh();
    } on VfsException catch (e) {
      if (mounted) _snack(e.message);
    } on FileSystemException catch (e) {
      if (mounted) {
        _snack(
          context.tr(
            'Lecture locale impossible : ${e.message}',
            'Unable to read local file: ${e.message}',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes o';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} Ko';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
  }

  Future<void> _refresh() async {
    final next = _list(_path);
    setState(() => _entries = next);
    try {
      await next;
    } on Object {
      // L'erreur est rendue par le FutureBuilder, pas par l'indicateur.
    }
  }

  void _openDirectory(String path) {
    if (path == _path) return;
    setState(() {
      _path = path;
      _entries = _list(path);
    });
  }

  Future<void> _openFile(VfsEntry entry) async {
    try {
      final result = await widget.vfs.read(entry.path, maxChars: 256000);
      if (!mounted) return;
      // `truncated` = le contenu lu est incomplet : l'ouvrir en écriture
      // écraserait le vrai fichier avec une version amputée.
      final readOnly = entry.readOnly ||
          result.isBinary ||
          result.truncated ||
          await workspaceFileIsReadOnly(widget.vfs, entry.path);
      if (!mounted) return;
      final isLong =
          result.content.split('\n').length > workspacePreviewLineLimit;
      if (result.isBinary || result.truncated || isLong) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                WorkspaceFilePreviewView(vfs: widget.vfs, entry: entry),
          ),
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => CodeEditorView(
            path: entry.path,
            initialText: result.content,
            readOnly: readOnly,
            onSave: (text) => widget.vfs.write(entry.path, text),
          ),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_describeError(context, error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? context.l10n.workspaceFilesTitle),
        actions: [
          IconButton(
            key: const Key('workspace-import'),
            tooltip: context.tr(
              'Importer un fichier dans $_path',
              'Upload a file to $_path',
            ),
            onPressed: _importing ? null : _importFile,
            icon: _importing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file_outlined, size: 20),
          ),
          IconButton(
            tooltip: context.l10n.actionRefresh,
            onPressed: _refresh,
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            _BreadcrumbBar(path: _path, onNavigate: _openDirectory),
            Divider(height: 1, color: cs.outline),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: FutureBuilder<List<VfsEntry>>(
                  future: _entries,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final error = snapshot.error;
                    final entries = snapshot.data ?? const <VfsEntry>[];
                    if (error != null) {
                      return _RefreshableMessage(
                        icon: Icons.folder_off_outlined,
                        title: context.tr(
                          'Dossier illisible',
                          'Folder unreadable',
                        ),
                        subtitle: _describeError(context, error),
                      );
                    }
                    if (entries.isEmpty) {
                      return _RefreshableMessage(
                        icon: Icons.folder_open_outlined,
                        title: context.tr('Dossier vide', 'Empty folder'),
                        subtitle: context.tr(
                          'Aucun fichier dans ce dossier. L’agent peut en '
                          'écrire via le workspace.',
                          'No files in this folder. The agent can write '
                          'files via the workspace.',
                        ),
                      );
                    }
                    return ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: _EntryTile(
                            entry: entry,
                            onTap: entry.isDir
                                ? () => _openDirectory(entry.path)
                                : () => _openFile(entry),
                          ),
                        );
                      },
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
}

/// Fil d'Ariane horizontal défilable (`workspace / plans / …`).
class _BreadcrumbBar extends StatelessWidget {
  const _BreadcrumbBar({required this.path, required this.onNavigate});

  final String path;
  final ValueChanged<String> onNavigate;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    final crumbs = <({String label, String path})>[
      (label: 'workspace', path: '/'),
      for (var i = 0; i < segments.length; i++)
        (
          label: segments[i],
          path: '/${segments.take(i + 1).join('/')}',
        ),
    ];

    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        itemCount: crumbs.length,
        separatorBuilder: (_, _) => Icon(
          Icons.chevron_right,
          size: 16,
          color: cs.onSurfaceVariant,
        ),
        itemBuilder: (context, index) {
          final crumb = crumbs[index];
          final isLast = index == crumbs.length - 1;
          return TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: isLast ? cs.onSurface : cs.onSurfaceVariant,
            ),
            onPressed: isLast ? null : () => onNavigate(crumb.path),
            child: Text(
              crumb.label,
              style: NoklyrTheme.monoStyle(context, fontSize: 12).copyWith(
                fontWeight: isLast ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.onTap});

  final VfsEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return NoklyrSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: onTap,
      child: Row(
        children: [
          Icon(
            entry.isDir ? Icons.folder_outlined : Icons.description_outlined,
            size: 18,
            color: entry.isDir ? sem.accent : cs.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NoklyrTheme.monoStyle(context, fontSize: 12.5),
            ),
          ),
          if (!entry.isDir) ...[
            Text(
              formatWorkspaceBytes(entry.sizeBytes),
              style: NoklyrTheme.monoStyle(
                context,
                fontSize: 10.5,
              ).copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(width: 6),
          ],
          Icon(
            entry.isDir ? Icons.chevron_right : Icons.edit_outlined,
            size: 16,
            color: cs.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// Message centré mais défilable : sans défilement, le pull-to-refresh ne
/// démarrerait pas sur un dossier vide ou en erreur.
class _RefreshableMessage extends StatelessWidget {
  const _RefreshableMessage({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
      children: [
        Icon(icon, size: 28, color: sem.accent),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// Fichier préparé pour l'affichage : contenu, binarité, droit d'écriture.
class _PreparedFile {
  const _PreparedFile({
    required this.content,
    required this.isBinary,
    required this.readOnly,
    this.truncated = false,
  });

  final String content;
  final bool isBinary;
  final bool readOnly;

  /// Le VFS a coupé la lecture (fichier trop gros / lignes trop longues) :
  /// la preview l'annonce et l'édition est interdite.
  final bool truncated;
}

/// Un fichier texte s'ouvre dans [NoklyrCodeEditor] (écriture via
/// `NoklyrVfs.write`), sauf s'il dépasse [workspacePreviewLineLimit] lignes :
/// l'aperçu monospace reste alors disponible avec une action « Modifier ».
class WorkspaceFilePreviewView extends StatefulWidget {
  const WorkspaceFilePreviewView({
    super.key,
    required this.vfs,
    required this.entry,
  });

  final NoklyrVfs vfs;
  final VfsEntry entry;

  @override
  State<WorkspaceFilePreviewView> createState() =>
      _WorkspaceFilePreviewViewState();
}

class _WorkspaceFilePreviewViewState extends State<WorkspaceFilePreviewView> {
  late Future<_PreparedFile> _prepared;

  @override
  void initState() {
    super.initState();
    _prepared = _load();
  }

  Future<_PreparedFile> _load() async {
    final result = await widget.vfs.read(widget.entry.path, maxChars: 256000);
    final readOnly = widget.entry.readOnly ||
        result.isBinary ||
        result.truncated ||
        await workspaceFileIsReadOnly(widget.vfs, widget.entry.path);
    return _PreparedFile(
      content: result.content,
      isBinary: result.isBinary,
      readOnly: readOnly,
      truncated: result.truncated,
    );
  }

  void _retry() {
    setState(() {
      _prepared = _load();
    });
  }

  Future<void> _write(String text) async {
    // Le tap sur « Enregistrer » vaut confirmation utilisateur ; `NoklyrVfs`
    // applique toujours `ToolPolicy.deny` et le verrou Plan Mode.
    await widget.vfs.write(widget.entry.path, text);
  }

  Future<void> _openEditor(_PreparedFile file) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CodeEditorView(
          path: widget.entry.path,
          initialText: file.content,
          readOnly: file.readOnly,
          onSave: _write,
        ),
      ),
    );
    if (mounted) _retry();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.entry.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        top: false,
        child: FutureBuilder<_PreparedFile>(
          future: _prepared,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.tr(
                          'Fichier indisponible',
                          'File unavailable',
                        ),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _describeError(context, snapshot.error!),
                        textAlign: TextAlign.center,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _retry,
                        child: Text(context.l10n.actionRetry),
                      ),
                    ],
                  ),
                ),
              );
            }

            final file = snapshot.data!;
            if (file.isBinary) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    context.tr(
                      'Fichier binaire : aucun aperçu texte disponible.',
                      'Binary file: no text preview available.',
                    ),
                    textAlign: TextAlign.center,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              );
            }

            final lines = file.content.split('\n');
            if (lines.length > workspacePreviewLineLimit) {
              return _buildLongPreview(context, file, lines, cs, sem);
            }

            return Padding(
              padding: const EdgeInsets.all(14),
              child: NoklyrCodeEditor(
                path: widget.entry.path,
                initialText: file.content,
                readOnly: file.readOnly,
                onSave: _write,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLongPreview(
    BuildContext context,
    _PreparedFile file,
    List<String> lines,
    ColorScheme cs,
    NoklyrSemanticColors sem,
  ) {
    final shown = lines
        .take(workspacePreviewLineLimit)
        .join('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          color: sem.warningBg,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  file.truncated
                      ? context.tr(
                          'Lecture partielle : fichier trop volumineux pour être '
                          'édité sans risque — édition désactivée.',
                          'Partial read: file is too large to edit safely — '
                          'editing disabled.',
                        )
                      : context.tr(
                          'Aperçu limité à $workspacePreviewLineLimit lignes '
                          '(${lines.length} au total).',
                          'Preview limited to $workspacePreviewLineLimit lines '
                          '(${lines.length} total).',
                        ),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: sem.warning,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!file.readOnly)
                TextButton(
                  onPressed: () => _openEditor(file),
                  child: Text(context.l10n.actionEdit),
                ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: sem.codeBackground,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: SelectableText(
                shown,
                style: NoklyrTheme.monoStyle(context, fontSize: 12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String formatWorkspaceBytes(int bytes) {
  if (bytes <= 0) return '—';
  if (bytes < 1024) return '$bytes o';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} Ko';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
}

String _describeError(BuildContext context, Object error) {
  if (error is VfsException) {
    final path = error.path;
    final at = path == null ? '' : ' ($path)';
    return switch (error.code) {
      VfsErrorCode.notFound => context.tr(
        'Fichier ou dossier introuvable$at.',
        'File or folder not found$at.',
      ),
      VfsErrorCode.permissionDenied => context.tr(
        'Accès refusé$at.',
        'Access denied$at.',
      ),
      VfsErrorCode.mountDisconnected => context.tr(
        'Le mount demandé n’est pas connecté$at.',
        'Requested mount is disconnected$at.',
      ),
      VfsErrorCode.fileTooLarge => context.tr(
        'Fichier trop volumineux pour l’aperçu.',
        'File too large to preview.',
      ),
      VfsErrorCode.policyBlocked => context.tr(
        'Accès bloqué par la politique locale.',
        'Access blocked by local policy.',
      ),
      _ => error.message,
    };
  }
  return '$error';
}
