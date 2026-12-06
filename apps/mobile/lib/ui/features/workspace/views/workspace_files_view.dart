import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Lignes affichées au maximum dans l'aperçu (le reste est signalé, pas perdu).
const int workspacePreviewLineLimit = 200;

/// Explorateur du workspace local monté dans le VFS (`/`, `/plans`, …).
///
/// Lecture seule : fil d'Ariane, descente dans les dossiers, aperçu monospace
/// des fichiers texte, pull-to-refresh. Les autres mounts (`/s3`, `/nodes`,
/// `/companion`) restent visibles tels que `NoklyrVfs.list` les expose.
class WorkspaceFilesView extends StatefulWidget {
  const WorkspaceFilesView({
    super.key,
    required this.vfs,
    this.initialPath = '/',
    this.title = 'Fichiers',
  });

  final NoklyrVfs vfs;
  final String initialPath;
  final String title;

  @override
  State<WorkspaceFilesView> createState() => _WorkspaceFilesViewState();
}

class _WorkspaceFilesViewState extends State<WorkspaceFilesView> {
  late String _path = widget.initialPath;
  late Future<List<VfsEntry>> _entries;

  @override
  void initState() {
    super.initState();
    _entries = _list(_path);
  }

  Future<List<VfsEntry>> _list(String path) =>
      widget.vfs.list(path, includeHidden: false);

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

  void _previewFile(VfsEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkspaceFilePreviewView(vfs: widget.vfs, entry: entry),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Rafraîchir',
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
                        title: 'Dossier illisible',
                        subtitle: _describeError(error),
                      );
                    }
                    if (entries.isEmpty) {
                      return const _RefreshableMessage(
                        icon: Icons.folder_open_outlined,
                        title: 'Dossier vide',
                        subtitle:
                            'Aucun fichier dans ce dossier. L’agent peut en '
                            'écrire via le workspace.',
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
                                : () => _previewFile(entry),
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
            entry.isDir ? Icons.chevron_right : Icons.visibility_outlined,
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

/// Aperçu d'un fichier texte : monospace, tronqué proprement à
/// [workspacePreviewLineLimit] lignes.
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
  late Future<VfsReadResult> _read;

  @override
  void initState() {
    super.initState();
    _read = widget.vfs.read(widget.entry.path, maxChars: 256000);
  }

  void _retry() {
    setState(() {
      _read = widget.vfs.read(widget.entry.path, maxChars: 256000);
    });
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
        child: FutureBuilder<VfsReadResult>(
          future: _read,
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
                        'Aperçu indisponible',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _describeError(snapshot.error!),
                        textAlign: TextAlign.center,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _retry,
                        child: const Text('Réessayer'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final result = snapshot.data!;
            if (result.isBinary) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'Fichier binaire : aucun aperçu texte disponible.',
                    textAlign: TextAlign.center,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              );
            }

            final lines = result.content.split('\n');
            final clipped = lines.length > workspacePreviewLineLimit;
            final shown = clipped
                ? lines.take(workspacePreviewLineLimit).join('\n')
                : result.content;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (clipped)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    color: sem.warningBg,
                    child: Text(
                      'Aperçu limité à $workspacePreviewLineLimit lignes '
                      '(${lines.length} au total).',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: sem.warning,
                        fontWeight: FontWeight.w600,
                      ),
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
          },
        ),
      ),
    );
  }
}

String formatWorkspaceBytes(int bytes) {
  if (bytes <= 0) return '—';
  if (bytes < 1024) return '$bytes o';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} Ko';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
}

String _describeError(Object error) {
  if (error is VfsException) {
    final path = error.path;
    final at = path == null ? '' : ' ($path)';
    return switch (error.code) {
      VfsErrorCode.notFound => 'Fichier ou dossier introuvable$at.',
      VfsErrorCode.permissionDenied => 'Accès refusé$at.',
      VfsErrorCode.mountDisconnected => 'Le mount demandé n’est pas connecté$at.',
      VfsErrorCode.fileTooLarge => 'Fichier trop volumineux pour l’aperçu.',
      VfsErrorCode.policyBlocked => 'Accès bloqué par la politique locale.',
      _ => error.message,
    };
  }
  return '$error';
}
