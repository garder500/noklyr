import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/artifacts/views/artifacts_view.dart';
import 'package:noklyr/ui/features/cockpit/views/translate_view.dart';
import 'package:noklyr/ui/features/minitools/views/dev_utils_view.dart';
import 'package:noklyr/ui/features/minitools/views/mini_games_view.dart';
import 'package:noklyr/ui/features/minitools/views/mini_map_view.dart';
import 'package:noklyr/ui/features/minitools/views/ocr_scanner_view.dart';
import 'package:noklyr/ui/features/minitools/views/qr_hub_view.dart';

/// Obsidian Mini-Tools Hub powered by Android On-Device ML Kit, Native Voice, & OSM WebView.
class MiniToolsHubView extends StatelessWidget {
  const MiniToolsHubView({
    super.key,
    required this.onDeviceAi,
    required this.mlKit,
    required this.dynamicToolsRepository,
    this.miniGamesRepository,
    this.artifactsRepository,
    this.agentViewModel,
    this.nodesRepository,
  });

  final OnDeviceAiService onDeviceAi;
  final MlKitToolsService mlKit;
  final DynamicToolsRepository dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final ArtifactsRepository? artifactsRepository;
  final AgentViewModel? agentViewModel;
  final NodesRepository? nodesRepository;

  @override
  Widget build(BuildContext context) {
    final items = <_MiniToolTileData>[
      _MiniToolTileData(
        icon: Icons.translate,
        badge: 'ML KIT · VOICE',
        title: 'Translate Pro',
        subtitle: 'Live text, conversational STT/TTS & photo OCR',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TranslateView(
              onDeviceAi: onDeviceAi,
              mlKit: mlKit,
            ),
          ),
        ),
      ),
      _MiniToolTileData(
        icon: Icons.document_scanner_outlined,
        badge: 'ML KIT · OCR',
        title: 'OCR Scanner',
        subtitle: 'Camera or screenshot to local text & translate',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => OcrScannerView(
              mlKit: mlKit,
              onDeviceAi: onDeviceAi,
            ),
          ),
        ),
      ),
      _MiniToolTileData(
        icon: Icons.qr_code_scanner,
        badge: 'ML KIT · ZXING',
        title: 'QR & Barcode',
        subtitle: 'Scan noklyr-mcp pairing, URLs, Wi-Fi & generate QR',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => QrHubView(mlKit: mlKit),
          ),
        ),
      ),
      _MiniToolTileData(
        icon: Icons.map_outlined,
        badge: 'OSM · HORS LIGNE',
        title: 'Mini-Map',
        subtitle: 'Carte sombre, itinéraires hors ligne, GPS & pins sauvegardés',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MiniMapView(
              mlKit: mlKit,
              repository: dynamicToolsRepository,
            ),
          ),
        ),
      ),
      _MiniToolTileData(
        icon: Icons.data_object,
        badge: 'ML KIT · DEV',
        title: 'Dev & Entities',
        subtitle: 'Entity extractor (dates/URLs), JSON, JWT, Base64 & Regex',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DevUtilsView(mlKit: mlKit),
          ),
        ),
      ),
      if (miniGamesRepository != null && agentViewModel != null)
        _MiniToolTileData(
          icon: Icons.sports_esports_outlined,
          badge: 'AI · HTML5',
          title: 'Mini-Games & Apps',
          subtitle: 'Play & generate offline HTML5 games/apps with your AI',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MiniGamesView(
                repository: miniGamesRepository!,
                agentViewModel: agentViewModel!,
                nodesRepository: nodesRepository,
              ),
            ),
          ),
        ),
      if ((artifactsRepository ?? miniGamesRepository?.artifacts) != null)
        _MiniToolTileData(
          icon: Icons.layers_outlined,
          badge: 'VAULT · GLOBAL',
          title: 'Artifacts',
          subtitle: 'SVG, HTML, Markdown, JSON & médias réutilisables partout',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ArtifactsView(
                repository:
                    artifactsRepository ?? miniGamesRepository!.artifacts,
                initialScope: ArtifactScope.global,
              ),
            ),
          ),
        ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Text(
          'ON-DEVICE MINI-TOOLS (ML KIT · NATIVE)',
          style: NoklyrTheme.monoStyle(context, fontSize: 10)
              .copyWith(letterSpacing: 0.8),
        ),
        const SizedBox(height: 12),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.05,
          ),
          itemBuilder: (context, index) => _MiniToolCard(data: items[index]),
        ),
      ],
    );
  }
}

class _MiniToolTileData {
  const _MiniToolTileData({
    required this.icon,
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String badge;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

class _MiniToolCard extends StatelessWidget {
  const _MiniToolCard({required this.data});
  final _MiniToolTileData data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: data.onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: cs.outline),
                    ),
                    child: Icon(data.icon, size: 17, color: cs.onSurface),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.arrow_outward,
                    size: 14,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                data.badge,
                style: NoklyrTheme.monoStyle(context, fontSize: 9)
                    .copyWith(letterSpacing: 0.7),
              ),
              const SizedBox(height: 3),
              Text(
                data.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: Text(
                  data.subtitle,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
