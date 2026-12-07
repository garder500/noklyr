import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/companion/companion_store.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/ssh_session_manager.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/nodes/views/nodes_view.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/infra/views/companion_panel.dart';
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
    this.companionStore,
    this.mlKitToolsService,
    this.sectionRequest,
  });

  final NodesViewModel nodesViewModel;
  final NodesRepository nodesRepository;
  final SshSessionManager sessionManager;
  final StorageViewModel storageViewModel;

  /// VFS porteur du mount `/companion` (optionnel : état vide hors connexion).
  final NoklyrVfs? vfs;

  /// Appairage et liste des PC (KV chiffré).
  final CompanionStore? companionStore;

  /// Scan du QR affiché par `noklyr-companion pair` (ML Kit).
  final MlKitToolsService? mlKitToolsService;

  /// Demande externe de bascule de segment (lien d'appairage entrant).
  final ValueNotifier<InfraSection?>? sectionRequest;

  @override
  State<InfraView> createState() => _InfraViewState();
}

class _InfraViewState extends State<InfraView> {
  InfraSection _section = InfraSection.ssh;

  @override
  void initState() {
    super.initState();
    widget.sectionRequest?.addListener(_applySectionRequest);
    _applySectionRequest();
  }

  @override
  void didUpdateWidget(covariant InfraView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sectionRequest != widget.sectionRequest) {
      oldWidget.sectionRequest?.removeListener(_applySectionRequest);
      widget.sectionRequest?.addListener(_applySectionRequest);
    }
  }

  @override
  void dispose() {
    widget.sectionRequest?.removeListener(_applySectionRequest);
    super.dispose();
  }

  /// Un lien d'appairage entrant ouvre directement Infra › Companion.
  void _applySectionRequest() {
    final requested = widget.sectionRequest?.value;
    if (requested == null || requested == _section) return;
    widget.sectionRequest!.value = null;
    setState(() => _section = requested);
  }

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
                InfraSection.companion => CompanionPanel(
                  vfs: widget.vfs,
                  store: widget.companionStore,
                  mlKitToolsService: widget.mlKitToolsService,
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}
