import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/minitools/views/mini_tools_hub_view.dart';

void main() {
  final sampleItems = <MiniToolTileData>[
    MiniToolTileData(
      icon: Icons.qr_code_scanner,
      badge: 'ML KIT · ZXING',
      title: 'QR & Barcode',
      subtitle: 'Scanner appairage noklyr-mcp, URL, Wi-Fi & générer un QR',
      onTap: () {},
    ),
    MiniToolTileData(
      icon: Icons.map_outlined,
      badge: 'OSM · HORS LIGNE',
      title: 'Mini-Map',
      subtitle: 'Carte sombre, itinéraires hors ligne, GPS & pins sauvegardés',
      onTap: () {},
    ),
    MiniToolTileData(
      icon: Icons.data_object,
      badge: 'ML KIT · DEV',
      title: 'Dev & Entities',
      subtitle:
          'Extracteur d’entités (dates/URLs), JSON, JWT, Base64 & Regex',
      onTap: () {},
    ),
    MiniToolTileData(
      icon: Icons.sports_esports_outlined,
      badge: 'AI · HTML5',
      title: 'Mini-Games & Apps',
      subtitle: 'Jouer et générer des jeux/apps HTML5 hors ligne avec l’IA',
      onTap: () {},
    ),
    MiniToolTileData(
      icon: Icons.layers_outlined,
      badge: 'VAULT · GLOBAL',
      title: 'Artifacts',
      subtitle: 'SVG, HTML, Markdown, JSON & médias réutilisables partout',
      onTap: () {},
    ),
    MiniToolTileData(
      icon: Icons.build_circle_outlined,
      badge: 'SCRIPT · SANDBOX',
      title: 'Outils dynamiques',
      subtitle: 'Scripts JS, Python, Shell & SSH créés par l’agent',
      onTap: () {},
    ),
  ];

  for (final scale in [1.0, 1.3]) {
    testWidgets(
      'MiniToolsGrid fits subtitles without vertical clipping at 360dp (${scale}x)',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: NoklyrTheme.dark(),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: TextScaler.linear(scale),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [MiniToolsGrid(items: sampleItems)],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final cardFinder = find.byType(MiniToolCard);
        expect(cardFinder, findsNWidgets(sampleItems.length));

        for (var i = 0; i < sampleItems.length; i++) {
          final card = cardFinder.at(i);
          final cardRect = tester.getRect(card);
          final subFinder = find.descendant(
            of: card,
            matching: find.text(sampleItems[i].subtitle),
          );
          expect(subFinder, findsOneWidget);
          final textRect = tester.getRect(subFinder);
          expect(
            textRect.bottom,
            lessThanOrEqualTo(cardRect.bottom - 10),
            reason: 'Subtitle clipped vertically in ${sampleItems[i].title}',
          );

          final renderParagraph = tester.renderObject<RenderParagraph>(subFinder);
          final natural = renderParagraph.getDryLayout(
            BoxConstraints(maxWidth: textRect.width),
          );
          expect(
            renderParagraph.size.height,
            greaterThanOrEqualTo(natural.height - 0.5),
            reason:
                'RenderParagraph height compressed in ${sampleItems[i].title}',
          );
        }

        // Pairwise row height parity
        for (var i = 0; i < sampleItems.length; i += 2) {
          final leftRect = tester.getRect(cardFinder.at(i));
          final rightRect = tester.getRect(cardFinder.at(i + 1));
          expect((leftRect.height - rightRect.height).abs(), lessThan(0.5));
        }
      },
    );
  }
}
