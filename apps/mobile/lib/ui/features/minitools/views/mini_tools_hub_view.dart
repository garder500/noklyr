import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/artifacts_repository.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/repositories/mini_games_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/on_device_ai_service.dart';
import 'package:noklyr/data/services/script_runner_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/artifacts/views/artifacts_view.dart';
import 'package:noklyr/ui/features/cockpit/views/translate_view.dart';
import 'package:noklyr/ui/features/minitools/views/dev_utils_view.dart';
import 'package:noklyr/ui/features/minitools/views/mini_games_view.dart';
import 'package:noklyr/ui/features/minitools/views/mini_map_view.dart';
import 'package:noklyr/ui/features/minitools/views/ocr_scanner_view.dart';
import 'package:noklyr/ui/features/minitools/views/qr_hub_view.dart';
import 'package:noklyr/ui/features/vault/views/dynamic_tools_view.dart';

/// Builds the full list of built-in on-device mini-tool cards shown inside
/// `WorkspaceView` (and [MiniToolsHubView]).
List<MiniToolTileData> buildBuiltinMiniTools(
  BuildContext context, {
  required OnDeviceAiService onDeviceAi,
  required MlKitToolsService mlKit,
  DynamicToolsRepository? dynamicToolsRepository,
  MiniGamesRepository? miniGamesRepository,
  ArtifactsRepository? artifactsRepository,
  AgentViewModel? agentViewModel,
  NodesRepository? nodesRepository,
  ScriptRunnerService? scriptRunnerService,
}) {
  void pushPage(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  final artifactsRepo = artifactsRepository ?? miniGamesRepository?.artifacts;

  return <MiniToolTileData>[
    MiniToolTileData(
      icon: Icons.translate,
      badge: context.tr('ML KIT · VOIX', 'ML KIT · VOICE'),
      title: 'Translate Pro',
      subtitle: context.tr(
        'Texte en direct, voix STT/TTS & OCR photo',
        'Live text, conversational STT/TTS & photo OCR',
      ),
      onTap: () => pushPage(TranslateView(onDeviceAi: onDeviceAi, mlKit: mlKit)),
    ),
    MiniToolTileData(
      icon: Icons.document_scanner_outlined,
      badge: 'ML KIT · OCR',
      title: 'OCR Scanner',
      subtitle: context.tr(
        'Caméra ou capture d’écran vers texte & traduction locale',
        'Camera or screenshot to local text & translate',
      ),
      onTap: () =>
          pushPage(OcrScannerView(mlKit: mlKit, onDeviceAi: onDeviceAi)),
    ),
    MiniToolTileData(
      icon: Icons.qr_code_scanner,
      badge: 'ML KIT · ZXING',
      title: 'QR & Barcode',
      subtitle: context.tr(
        'Scanner appairage noklyr-mcp, URL, Wi-Fi & générer un QR',
        'Scan noklyr-mcp pairing, URLs, Wi-Fi & generate QR',
      ),
      onTap: () => pushPage(QrHubView(mlKit: mlKit)),
    ),
    if (dynamicToolsRepository != null)
      MiniToolTileData(
        icon: Icons.map_outlined,
        badge: context.tr('OSM · HORS LIGNE', 'OSM · OFFLINE'),
        title: 'Mini-Map',
        subtitle: context.tr(
          'Carte sombre, itinéraires hors ligne, GPS & pins sauvegardés',
          'Dark map, offline routing, GPS & saved pins',
        ),
        onTap: () => pushPage(
          MiniMapView(mlKit: mlKit, repository: dynamicToolsRepository),
        ),
      ),
    MiniToolTileData(
      icon: Icons.data_object,
      badge: 'ML KIT · DEV',
      title: 'Dev & Entities',
      subtitle: context.tr(
        'Extracteur d’entités (dates/URLs), JSON, JWT, Base64 & Regex',
        'Entity extractor (dates/URLs), JSON, JWT, Base64 & Regex',
      ),
      onTap: () => pushPage(DevUtilsView(mlKit: mlKit)),
    ),
    if (miniGamesRepository != null && agentViewModel != null)
      MiniToolTileData(
        icon: Icons.sports_esports_outlined,
        badge: 'AI · HTML5',
        title: 'Mini-Games & Apps',
        subtitle: context.tr(
          'Jouer et générer des jeux/apps HTML5 hors ligne avec l’IA',
          'Play & generate offline HTML5 games/apps with your AI',
        ),
        onTap: () => pushPage(
          MiniGamesView(
            repository: miniGamesRepository,
            agentViewModel: agentViewModel,
            nodesRepository: nodesRepository,
          ),
        ),
      ),
    if (artifactsRepo != null)
      MiniToolTileData(
        icon: Icons.layers_outlined,
        badge: 'VAULT · GLOBAL',
        title: 'Artifacts',
        subtitle: context.tr(
          'SVG, HTML, Markdown, JSON & médias réutilisables partout',
          'SVG, HTML, Markdown, JSON & media reusable everywhere',
        ),
        onTap: () => pushPage(
          ArtifactsView(
            repository: artifactsRepo,
            initialScope: ArtifactScope.global,
          ),
        ),
      ),
    if (dynamicToolsRepository != null && scriptRunnerService != null)
      MiniToolTileData(
        icon: Icons.build_circle_outlined,
        badge: 'SCRIPT · SANDBOX',
        title: context.tr('Outils dynamiques', 'Dynamic Tools'),
        subtitle: context.tr(
          'Scripts JS, Python, Shell & SSH créés par l’agent',
          'JS, Python, Shell & SSH scripts created by the agent',
        ),
        onTap: () => pushPage(
          DynamicToolsView(
            repository: dynamicToolsRepository,
            scriptRunner: scriptRunnerService,
          ),
        ),
      ),
  ];
}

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
    this.scriptRunnerService,
  });

  final OnDeviceAiService onDeviceAi;
  final MlKitToolsService mlKit;
  final DynamicToolsRepository dynamicToolsRepository;
  final MiniGamesRepository? miniGamesRepository;
  final ArtifactsRepository? artifactsRepository;
  final AgentViewModel? agentViewModel;
  final NodesRepository? nodesRepository;
  final ScriptRunnerService? scriptRunnerService;

  @override
  Widget build(BuildContext context) {
    final items = buildBuiltinMiniTools(
      context,
      onDeviceAi: onDeviceAi,
      mlKit: mlKit,
      dynamicToolsRepository: dynamicToolsRepository,
      miniGamesRepository: miniGamesRepository,
      artifactsRepository: artifactsRepository,
      agentViewModel: agentViewModel,
      nodesRepository: nodesRepository,
      scriptRunnerService: scriptRunnerService,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Text(
          context.tr(
            'MINI-OUTILS SUR L’APPAREIL (ML KIT · NATIF)',
            'ON-DEVICE MINI-TOOLS (ML KIT · NATIVE)',
          ),
          style: NoklyrTheme.monoStyle(
            context,
            fontSize: 10,
          ).copyWith(letterSpacing: 0.8),
        ),
        const SizedBox(height: 12),
        MiniToolsGrid(items: items),
      ],
    );
  }
}

/// Reusable 2-column grid of mini-tool cards (built-in + extension UIs).
class MiniToolsGrid extends StatelessWidget {
  const MiniToolsGrid({super.key, required this.items});

  final List<MiniToolTileData> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < items.length; i += 2)
          Padding(
            padding: EdgeInsets.only(bottom: i + 2 < items.length ? 10 : 0),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: MiniToolCard(data: items[i])),
                  const SizedBox(width: 10),
                  Expanded(
                    child: i + 1 < items.length
                        ? MiniToolCard(data: items[i + 1])
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class MiniToolTileData {
  const MiniToolTileData({
    required this.icon,
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onLongPress,
    this.trailingBadge,
  });

  final IconData icon;
  final String badge;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? trailingBadge;
}

class MiniToolCard extends StatelessWidget {
  const MiniToolCard({super.key, required this.data});
  final MiniToolTileData data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: data.onTap,
        onLongPress: data.onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 148),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                    if (data.trailingBadge != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          data.trailingBadge!,
                          style: NoklyrTheme.monoStyle(context, fontSize: 8.5)
                              .copyWith(
                                color: cs.onPrimaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NoklyrTheme.monoStyle(
                    context,
                    fontSize: 9,
                  ).copyWith(letterSpacing: 0.7),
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
                Text(
                  data.subtitle,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
