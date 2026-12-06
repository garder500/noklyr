import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/nodes_view.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/storage/views/storage_view.dart';

/// Onglet Infra : une seule entrée, trois transports.
///
/// Le SegmentedButton mémorise la section choisie (`SSH` | `S3` | `Companion`)
/// dans l'état de la vue ; chaque section délègue aux vues existantes.
enum InfraSection { ssh, s3, companion }

class InfraView extends StatefulWidget {
  const InfraView({
    super.key,
    required this.nodesViewModel,
    required this.nodesRepository,
    required this.sessionManager,
    required this.storageViewModel,
    this.vfs,
  });

  final NodesViewModel nodesViewModel;
  final NodesRepository nodesRepository;
  final SshSessionManager sessionManager;
  final StorageViewModel storageViewModel;

  /// VFS porteur du mount `/companion` (optionnel : état vide hors connexion).
  final NoklyrVfs? vfs;

  @override
  State<InfraView> createState() => _InfraViewState();
}

class _InfraViewState extends State<InfraView> {
  InfraSection _section = InfraSection.ssh;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Container(
              width: double.infinity,
              color: cs.surface,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: SegmentedButton<InfraSection>(
                showSelectedIcon: false,
                expandedInsets: EdgeInsets.zero,
                // Libellés compacts : « Companion » doit tenir sur une ligne
                // à 360 dp avec les deux autres segments.
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12)),
                  padding: WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  ),
                ),
                segments: const [
                  ButtonSegment(
                    value: InfraSection.ssh,
                    icon: Icon(Icons.terminal, size: 14),
                    label: Text('SSH', maxLines: 1, softWrap: false),
                  ),
                  ButtonSegment(
                    value: InfraSection.s3,
                    icon: Icon(Icons.dns_outlined, size: 14),
                    label: Text('S3', maxLines: 1, softWrap: false),
                  ),
                  ButtonSegment(
                    value: InfraSection.companion,
                    icon: Icon(Icons.computer_outlined, size: 14),
                    label: Text(
                      'Companion',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                    ),
                  ),
                ],
                selected: {_section},
                onSelectionChanged: (selection) {
                  setState(() => _section = selection.first);
                },
              ),
            ),
            Divider(height: 1, color: cs.outline),
            Expanded(
              child: switch (_section) {
                InfraSection.ssh => NodesView(
                  viewModel: widget.nodesViewModel,
                  repository: widget.nodesRepository,
                  sessionManager: widget.sessionManager,
                ),
                InfraSection.s3 => StorageView(viewModel: widget.storageViewModel),
                InfraSection.companion => CompanionPanel(vfs: widget.vfs),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Projets exposés par le compagnon PC (`/companion/<host>/<projet>`).
///
/// Hors connexion, rien n'est simulé : l'écran explique l'appairage (port
/// 8765, LAN/QR, `adb reverse`) et propose « Réessayer ».
class CompanionPanel extends StatefulWidget {
  const CompanionPanel({super.key, this.vfs});

  final NoklyrVfs? vfs;

  @override
  State<CompanionPanel> createState() => _CompanionPanelState();
}

class _CompanionPanelState extends State<CompanionPanel> {
  late Future<List<({String host, VfsEntry project})>> _projects;

  @override
  void initState() {
    super.initState();
    _projects = _load();
  }

  Future<List<({String host, VfsEntry project})>> _load() async {
    final vfs = widget.vfs;
    if (vfs == null || vfs.companionMount == null) {
      throw const VfsException(
        VfsErrorCode.mountDisconnected,
        'Mount /companion non configuré.',
        path: '/companion',
      );
    }
    final hosts = await vfs.list('/companion');
    final projects = <({String host, VfsEntry project})>[];
    for (final host in hosts.where((e) => e.isDir)) {
      final entries = await vfs.list(host.path);
      for (final entry in entries.where((e) => e.isDir)) {
        projects.add((host: host.name, project: entry));
      }
    }
    return projects;
  }

  void _retry() {
    setState(() => _projects = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Companion'),
        actions: [
          IconButton(
            tooltip: 'Réessayer',
            onPressed: _retry,
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: FutureBuilder<List<({String host, VfsEntry project})>>(
          future: _projects,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final projects = snapshot.data ?? const [];
            if (snapshot.hasError || projects.isEmpty) {
              return _CompanionOffline(
                detail: snapshot.hasError ? '${snapshot.error}' : null,
                onRetry: _retry,
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
              itemCount: projects.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final item = projects[index];
                return NoklyrSurfaceCard(
                  child: Row(
                    children: [
                      Icon(
                        Icons.folder_shared_outlined,
                        size: 18,
                        color: NoklyrTheme.semantic(context).accent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.project.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NoklyrTheme.monoStyle(
                                context,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'via ${item.host}',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const NoklyrStatusPill(
                        label: 'Exposé',
                        tone: NoklyrTone.success,
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _CompanionOffline extends StatelessWidget {
  const _CompanionOffline({this.detail, required this.onRetry});

  final String? detail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        Icon(Icons.computer_outlined, size: 30, color: sem.accent),
        const SizedBox(height: 12),
        Text(
          'Aucun compagnon connecté',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          'Le compagnon PC expose tes projets en HTTP sur le port 8765. '
          'Appaire-le sur le même réseau local (QR) ou par câble USB.',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: sem.codeBackground,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: cs.outline),
          ),
          child: SelectableText(
            'adb reverse tcp:8765 tcp:8765',
            style: NoklyrTheme.monoStyle(context, fontSize: 12),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Puis relance la détection. Aucun projet n’est affiché sans '
          'compagnon réellement appairé.',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        if (detail != null) ...[
          const SizedBox(height: 12),
          Text(
            detail!,
            textAlign: TextAlign.center,
            style: NoklyrTheme.monoStyle(
              context,
              fontSize: 10.5,
            ).copyWith(color: cs.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 18),
        Center(
          child: FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Réessayer'),
          ),
        ),
      ],
    );
  }
}