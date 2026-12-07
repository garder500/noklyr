import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/companion/companion_peer.dart';
import 'package:noklyr/data/companion/companion_store.dart';
import 'package:noklyr/data/services/companion_service.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';

/// Compagnon PC : appairage réel (lien `noklyr://pair?...`) puis exploration
/// des projets exposés via `/companion/<hôte>/<projet>`.
///
/// Avant ce panneau, `CompanionVfsMount()` était monté sans provider : la vue
/// affichait « Aucun compagnon connecté » quoi qu'il arrive, et l'appairage
/// n'existait nulle part dans l'app.
class CompanionPanel extends StatefulWidget {
  const CompanionPanel({
    super.key,
    this.vfs,
    this.store,
    this.mlKitToolsService,
  });

  final NoklyrVfs? vfs;
  final CompanionStore? store;
  final MlKitToolsService? mlKitToolsService;

  @override
  State<CompanionPanel> createState() => _CompanionPanelState();
}

class _CompanionPanelState extends State<CompanionPanel> {
  final TextEditingController _linkController = TextEditingController();
  late Future<_CompanionSnapshot> _snapshot;
  bool _loaded = false;
  bool _pairing = false;
  String? _pairingError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _snapshot = _load();
    }
  }

  @override
  void dispose() {
    _linkController.dispose();
    super.dispose();
  }

  Future<_CompanionSnapshot> _load() async {
    final peers = await widget.store?.peers() ?? const <CompanionPeer>[];
    final projects = <({String host, VfsEntry project})>[];
    String? error;
    if (peers.isNotEmpty) {
      try {
        projects.addAll(await _listProjects());
      } on VfsException catch (e) {
        error = e.message;
      } on CompanionException catch (e) {
        error = e.message;
      }
    }
    return _CompanionSnapshot(peers: peers, projects: projects, error: error);
  }

  Future<List<({String host, VfsEntry project})>> _listProjects() async {
    final vfs = widget.vfs;
    if (vfs == null || vfs.companionMount == null) {
      throw VfsException(
        VfsErrorCode.mountDisconnected,
        context.tr(
          'Mount /companion non configuré.',
          'Mount /companion not configured.',
        ),
        path: '/companion',
      );
    }
    final hosts = await vfs.list('/companion');
    final out = <({String host, VfsEntry project})>[];
    for (final host in hosts.where((e) => e.isDir)) {
      final entries = await vfs.list(host.path);
      for (final entry in entries.where((e) => e.isDir)) {
        out.add((host: host.name, project: entry));
      }
    }
    return out;
  }

  void _retry() {
    setState(() {
      _pairingError = null;
      _snapshot = _load();
    });
  }

  /// Appaire depuis le lien affiché par `noklyr-companion pair` sur le PC.
  Future<void> _pair(String raw) async {
    final store = widget.store;
    if (store == null) return;
    final link = raw.trim();
    if (link.isEmpty) {
      setState(
        () => _pairingError = context.tr(
          'Colle le lien affiché par le PC.',
          'Paste the link shown on the PC.',
        ),
      );
      return;
    }
    setState(() {
      _pairing = true;
      _pairingError = null;
    });
    try {
      final peer = await store.pair(link);
      if (!mounted) return;
      _linkController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              '${peer.label} appairé (${peer.host}).',
              '${peer.label} paired (${peer.host}).',
            ),
          ),
        ),
      );
      FocusScope.of(context).unfocus();
      _retry();
    } on CompanionException catch (e) {
      if (mounted) setState(() => _pairingError = e.message);
    } on FormatException catch (e) {
      if (mounted) setState(() => _pairingError = e.message);
    } finally {
      if (mounted) setState(() => _pairing = false);
    }
  }

  Future<void> _pairFromClipboard() async {
    final emptyMsg = context.tr('Presse-papiers vide.', 'Clipboard is empty.');
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (text.isEmpty) {
        if (!mounted) return;
        setState(() => _pairingError = emptyMsg);
        return;
      }
      _linkController.text = text;
      await _pair(text);
    } on PlatformException catch (e) {
      if (mounted) {
        setState(
          () => _pairingError = context.tr(
            'Presse-papiers indisponible : ${e.message}',
            'Clipboard unavailable: ${e.message}',
          ),
        );
      }
    }
  }

  /// Le QR est affiché dans le terminal du PC : un scan évite de recopier.
  Future<void> _pairFromQr() async {
    final mlKit = widget.mlKitToolsService;
    if (mlKit == null) return;
    final noQrMsg = context.tr(
      'Aucun QR lisible sur la photo.',
      'No readable QR in photo.',
    );
    try {
      final photo = await mlKit.capturePhoto();
      if (photo == null) return;
      final codes = await mlKit.scanBarcodeFromFile(photo);
      final raw = codes.isEmpty ? '' : codes.first.rawValue.trim();
      if (raw.isEmpty) {
        if (!mounted) return;
        setState(() => _pairingError = noQrMsg);
        return;
      }
      _linkController.text = raw;
      await _pair(raw);
    } catch (e) {
      if (mounted) {
        setState(
          () => _pairingError = context.tr(
            'Scan QR impossible : $e',
            'QR scan failed: $e',
          ),
        );
      }
    }
  }

  Future<void> _remove(CompanionPeer peer) async {
    final store = widget.store;
    if (store == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          ctx.tr('Oublier ${peer.label} ?', 'Forget ${peer.label}?'),
        ),
        content: Text(
          ctx.tr(
            'Le PC reste appairé de son côté : ce lien peut être refait avec '
            '« noklyr-companion pair » sur la machine.',
            'The PC stays paired on its side: this link can be regenerated with '
            '"noklyr-companion pair" on the machine.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            key: const Key('companion-forget-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.tr('Oublier', 'Forget')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await store.remove(peer.id);
    _retry();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Companion'),
        actions: [
          IconButton(
            key: const Key('companion-rescan'),
            tooltip: context.l10n.actionRetry,
            onPressed: _retry,
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: FutureBuilder<_CompanionSnapshot>(
          future: _snapshot,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final data =
                snapshot.data ??
                const _CompanionSnapshot(
                  peers: [],
                  projects: [],
                  error: null,
                );
            return ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              children: [
                if (data.peers.isNotEmpty) ..._peersSection(data.peers),
                if (data.peers.isEmpty) _intro(),
                _pairingCard(data.peers.isEmpty),
                if (data.error != null) ...[
                  const SizedBox(height: 12),
                  _errorCard(data.error!),
                ],
                if (data.peers.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _sectionLabel(
                    context.tr('Projets exposés', 'Exposed projects'),
                  ),
                  const SizedBox(height: 6),
                  if (data.projects.isEmpty && data.error == null)
                    _emptyProjects(),
                  for (final item in data.projects)
                    _projectTile(item.host, item.project),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _intro() {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.computer_outlined, size: 22, color: sem.accent),
              const SizedBox(width: 8),
              Text(
                context.tr('Appairer un PC', 'Pair a PC'),
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            context.tr(
              'Sur le PC, lance « noklyr-companion pair » : un QR et un lien '
              'noklyr://pair?… s’affichent. Colle le lien ici ou scanne le QR.',
              'On your PC, run "noklyr-companion pair": a QR and a '
              'noklyr://pair?… link appear. Paste the link here or scan the QR.',
            ),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _pairingCard(bool expanded) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return NoklyrSurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('companion-link-field'),
            controller: _linkController,
            maxLines: 3,
            minLines: 1,
            style: NoklyrTheme.monoStyle(context, fontSize: 11),
            decoration: InputDecoration(
              labelText: context.tr('Lien d’appairage', 'Pairing link'),
              hintText: context.tr(
                'noklyr://pair?h=192.168.1.50&p=8765&t=…&n=mon-pc',
                'noklyr://pair?h=192.168.1.50&p=8765&t=…&n=my-pc',
              ),
              border: const OutlineInputBorder(),
            ),
            onSubmitted: _pairing ? null : (value) => _pair(value),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilledButton.icon(
                key: const Key('companion-pair'),
                onPressed: _pairing
                    ? null
                    : () => _pair(_linkController.text),
                icon: _pairing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link, size: 16),
                label: Text(context.tr('Appairer', 'Pair')),
              ),
              OutlinedButton.icon(
                key: const Key('companion-pair-clipboard'),
                onPressed: _pairing ? null : _pairFromClipboard,
                icon: const Icon(Icons.content_paste, size: 16),
                label: Text(context.tr('Coller', 'Paste')),
              ),
              if (widget.mlKitToolsService != null)
                OutlinedButton.icon(
                  key: const Key('companion-pair-qr'),
                  onPressed: _pairing ? null : _pairFromQr,
                  icon: const Icon(Icons.qr_code_scanner, size: 16),
                  label: Text(context.tr('Scanner le QR', 'Scan QR')),
                ),
            ],
          ),
          if (_pairingError != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: sem.codeBackground,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: cs.error.withValues(alpha: 0.5)),
              ),
              child: Text(
                _pairingError!,
                key: const Key('companion-pair-error'),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.error),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _peersSection(List<CompanionPeer> peers) {
    return [
      _sectionLabel(
        peers.length == 1
            ? context.tr('1 PC appairé', '1 paired PC')
            : context.tr(
                '${peers.length} PC appairés',
                '${peers.length} paired PCs',
              ),
      ),
      const SizedBox(height: 6),
      for (final peer in peers)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: NoklyrSurfaceCard(
            key: Key('companion-peer-${peer.id}'),
            child: Row(
              children: [
                Icon(
                  Icons.computer,
                  size: 18,
                  color: NoklyrTheme.semantic(context).accent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        peer.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NoklyrTheme.monoStyle(
                          context,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          '${peer.host}:${peer.port}',
                          if (peer.os != null) peer.os!,
                          if (peer.version != null) 'v${peer.version}',
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: Key('companion-forget-${peer.id}'),
                  tooltip: context.tr('Oublier ce PC', 'Forget this PC'),
                  onPressed: () => _remove(peer),
                  icon: const Icon(Icons.link_off, size: 18),
                ),
              ],
            ),
          ),
        ),
      const SizedBox(height: 10),
    ];
  }

  Widget _sectionLabel(String text) => Text(
    text.toUpperCase(),
    style: Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      letterSpacing: 0.6,
    ),
  );

  Widget _projectTile(String host, VfsEntry project) {
    final sem = NoklyrTheme.semantic(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: NoklyrSurfaceCard(
        child: Row(
          children: [
            Icon(Icons.folder_shared_outlined, size: 18, color: sem.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    project.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NoklyrTheme.monoStyle(context, fontSize: 12.5),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'via $host',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            NoklyrStatusPill(
              label: project.readOnly
                  ? context.tr('Lecture', 'Read-only')
                  : context.tr('Exposé', 'Exposed'),
              tone: project.readOnly ? NoklyrTone.neutral : NoklyrTone.success,
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyProjects() {
    final cs = Theme.of(context).colorScheme;
    return Text(
      context.tr(
        'Ce PC n’expose aucun dossier : sur la machine, '
        '« noklyr-companion add-project ~/Code/mon-projet ».',
        'This PC exposes no folder: on the machine, run '
        '"noklyr-companion add-project ~/Code/my-project".',
      ),
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
    );
  }

  Widget _errorCard(String message) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off, size: 16, color: cs.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompanionSnapshot {
  const _CompanionSnapshot({
    required this.peers,
    required this.projects,
    required this.error,
  });

  final List<CompanionPeer> peers;
  final List<({String host, VfsEntry project})> projects;
  final String? error;
}
