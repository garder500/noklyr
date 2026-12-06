import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/sftp_browser_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_empty_state.dart';

/// Explorateur SFTP plein écran pour un nœud SSH.
///
/// L'écran reçoit une fabrique de [SftpBrowserService] : l'appelant décide
/// comment la session est ouverte (`connectSftpBrowserService`, réutilisation
/// d'un canal existant, doublure de test…).
class SftpBrowserView extends StatefulWidget {
  const SftpBrowserView({
    super.key,
    required this.node,
    required this.serviceFactory,
    this.initialPath = '/',
  });

  final SshNode node;

  /// Ouvre (ou réutilise) la session SFTP. Appelée une seule fois au montage.
  final Future<SftpBrowserService> Function() serviceFactory;

  /// Dossier affiché à l'ouverture.
  final String initialPath;

  @override
  State<SftpBrowserView> createState() => _SftpBrowserViewState();
}

class _SftpBrowserViewState extends State<SftpBrowserView> {
  SftpBrowserService? _service;
  List<SftpEntry> _entries = const [];
  String _path = '/';
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _path = SftpBrowserService.normalizePath(widget.initialPath);
    _bootstrap();
  }

  @override
  void dispose() {
    _service?.close().ignore();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final service = await widget.serviceFactory();
      if (!mounted) {
        await service.close();
        return;
      }
      setState(() => _service = service);
      await _load(_path);
    } on SftpBrowserException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Connexion SFTP impossible : $e';
        _loading = false;
      });
    }
  }

  Future<void> _load(String path) async {
    final service = _service;
    if (service == null) {
      setState(() {
        _error = 'Session SFTP non ouverte.';
        _loading = false;
      });
      return;
    }
    final target = SftpBrowserService.normalizePath(path);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await service.list(target);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _path = target;
        _loading = false;
      });
    } on SftpBrowserException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Impossible de lister « $target » : $e';
        _loading = false;
      });
    }
  }

  void _open(SftpEntry entry) {
    if (entry.isDirectory) {
      _load(entry.path);
    } else {
      _download(entry);
    }
  }

  Future<void> _upload() async {
    final service = _service;
    if (service == null) return;
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final file = picked.first;
    final localPath = file.path;
    if (localPath == null || localPath.isEmpty) {
      _snack('Fichier local indisponible pour « ${file.name} ».');
      return;
    }
    final remotePath = SftpBrowserService.joinPath(_path, file.name);
    setState(() => _busy = true);
    try {
      await service.upload(localPath, remotePath);
      await _load(_path);
      _snack('« ${file.name} » téléversé dans $_path.');
    } on SftpBrowserException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download(SftpEntry entry) async {
    final service = _service;
    if (service == null) return;
    setState(() => _busy = true);
    try {
      final directory = Directory('${Directory.systemTemp.path}/noklyr_sftp');
      await directory.create(recursive: true);
      final localPath = '${directory.path}/${entry.name}';
      await service.download(entry.path, localPath);
      _snack('« ${entry.name} » téléchargé vers $localPath.');
    } on SftpBrowserException catch (e) {
      _snack(e.message);
    } on FileSystemException catch (e) {
      _snack('Écriture locale impossible : ${e.message}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDelete(SftpEntry entry) async {
    final service = _service;
    if (service == null) return;
    final sem = NoklyrTheme.semantic(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Supprimer ?'),
          content: Text(
            entry.isDirectory
                ? '« ${entry.name} » et tout son contenu seront supprimés '
                    'définitivement du serveur distant.'
                : '« ${entry.name} » sera supprimé définitivement du serveur '
                    'distant.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: sem.danger),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Supprimer'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await service.remove(entry.path, recursive: entry.isDirectory);
      await _load(_path);
      _snack('« ${entry.name} » supprimé.');
    } on SftpBrowserException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(SftpEntry entry) async {
    final service = _service;
    if (service == null) return;
    final controller = TextEditingController(text: entry.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Renommer'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Nouveau nom'),
            onSubmitted: (value) =>
                Navigator.of(dialogContext).pop(value.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text.trim()),
              child: const Text('Renommer'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (newName == null || newName.isEmpty || newName == entry.name) return;
    if (newName.contains('/')) {
      _snack('Le nom ne doit pas contenir « / ».');
      return;
    }

    setState(() => _busy = true);
    try {
      await service.rename(
        entry.path,
        SftpBrowserService.joinPath(_path, newName),
      );
      await _load(_path);
      _snack('« ${entry.name} » renommé en « $newName ».');
    } on SftpBrowserException catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.node.label} · SFTP',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Dossier parent',
            onPressed: _path == '/' ? null : () => _load(
              SftpBrowserService.parentPath(_path),
            ),
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
          IconButton(
            tooltip: 'Téléverser un fichier',
            onPressed: service == null || _busy ? null : _upload,
            icon: const Icon(Icons.cloud_upload_outlined),
          ),
          const SizedBox(width: 4),
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: SafeArea(
        child: Column(
          children: [
            _BreadcrumbBar(
              path: _path,
              onNavigate: _load,
            ),
            Expanded(child: _buildBody(service)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(SftpBrowserService? service) {
    if (_loading && _entries.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _ErrorState(message: _error!, onRetry: _retry);
    }
    if (_entries.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _load(_path),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 48),
          children: const [
            NoklyrEmptyState(
              icon: Icons.folder_open_rounded,
              title: 'Dossier vide',
              subtitle: 'Aucun fichier visible ici. Téléversez un fichier ou '
                  'remontez dans l’arborescence.',
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(_path),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: _entries.length,
        separatorBuilder: (_, _) => const Divider(height: 1, indent: 56),
        itemBuilder: (context, index) {
          final entry = _entries[index];
          return _SftpTile(
            entry: entry,
            formatSize: service?.formatSize ?? (bytes) => '$bytes o',
            formatDate: _formatDate,
            onTap: () => _open(entry),
            onDelete: () => _confirmDelete(entry),
            onRename: () => _rename(entry),
            onDownload: entry.isDirectory ? null : () => _download(entry),
          );
        },
      ),
    );
  }

  void _retry() {
    if (_service == null) {
      _bootstrap();
    } else {
      _load(_path);
    }
  }

  static String _formatDate(DateTime? date) {
    if (date == null) return '—';
    final local = date.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

class _BreadcrumbBar extends StatelessWidget {
  const _BreadcrumbBar({required this.path, required this.onNavigate});

  final String path;
  final ValueChanged<String> onNavigate;

  @override
  Widget build(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    final segments = path == '/'
        ? const <String>[]
        : path.split('/').where((s) => s.isNotEmpty).toList();

    final crumbs = <Widget>[
      _crumb(context, label: 'racine', target: '/', isLast: segments.isEmpty),
    ];
    final buffer = StringBuffer();
    for (var i = 0; i < segments.length; i++) {
      buffer.write('/${segments[i]}');
      crumbs
        ..add(Icon(
          Icons.chevron_right_rounded,
          size: 16,
          color: sem.borderSubtle,
        ))
        ..add(
          _crumb(
            context,
            label: segments[i],
            target: buffer.toString(),
            isLast: i == segments.length - 1,
          ),
        );
    }

    return Container(
      height: 42,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: sem.borderSubtle)),
        color: Theme.of(context).colorScheme.surface,
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: [
          for (final crumb in crumbs)
            Center(child: crumb),
        ],
      ),
    );
  }

  Widget _crumb(
    BuildContext context, {
    required String label,
    required String target,
    required bool isLast,
  }) {
    final sem = NoklyrTheme.semantic(context);
    return TextButton(
      onPressed: isLast ? null : () => onNavigate(target),
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor:
            isLast ? Theme.of(context).colorScheme.onSurface : sem.accent,
        disabledForegroundColor: Theme.of(context).colorScheme.onSurface,
      ),
      child: Text(
        label,
        style: NoklyrTheme.monoStyle(context, fontSize: 12).copyWith(
          fontWeight: isLast ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
  }
}

class _SftpTile extends StatelessWidget {
  const _SftpTile({
    required this.entry,
    required this.formatSize,
    required this.formatDate,
    required this.onTap,
    required this.onDelete,
    required this.onRename,
    required this.onDownload,
  });

  final SftpEntry entry;
  final String Function(int bytes) formatSize;
  final String Function(DateTime? date) formatDate;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onRename;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final subtitle = entry.isDirectory
        ? 'Dossier'
        : '${formatSize(entry.sizeBytes)} · ${formatDate(entry.modifiedAt)}';

    return ListTile(
      onTap: onTap,
      onLongPress: onDelete,
      leading: Icon(
        entry.isDirectory
            ? Icons.folder_rounded
            : (entry.isSymlink
                ? Icons.link_rounded
                : Icons.insert_drive_file_outlined),
        color: entry.isDirectory ? sem.accent : cs.onSurfaceVariant,
      ),
      title: Text(
        entry.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        subtitle,
        style: NoklyrTheme.monoStyle(context, fontSize: 11),
      ),
      trailing: PopupMenuButton<String>(
        tooltip: 'Actions',
        onSelected: (value) {
          switch (value) {
            case 'download':
              onDownload?.call();
            case 'rename':
              onRename();
            case 'delete':
              onDelete();
          }
        },
        itemBuilder: (context) => [
          if (onDownload != null)
            const PopupMenuItem(
              value: 'download',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.download_rounded),
                title: Text('Télécharger'),
              ),
            ),
          const PopupMenuItem(
            value: 'rename',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.drive_file_rename_outline_rounded),
              title: Text('Renommer'),
            ),
          ),
          PopupMenuItem(
            value: 'delete',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_outline_rounded, color: sem.danger),
              title: Text('Supprimer', style: TextStyle(color: sem.danger)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 40, color: sem.danger),
            const SizedBox(height: 14),
            Text(
              'Impossible de lister ce dossier',
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }
}
