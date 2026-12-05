import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/services/map/map_math.dart';
import 'package:noklyr/data/services/map/map_routing_service.dart';
import 'package:noklyr/data/services/map/offline_map_tile_store.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/minitools/views/mini_map_view.dart';
import 'package:path/path.dart' as p;

final Uint8List _kValidPng = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x50, 0x68, 0x70, 0xF8,
  0x0F, 0x00, 0x03, 0x84, 0x01, 0xE0, 0x1B, 0x43, 0xE3, 0x33, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  group('map_math', () {
    test('Mercator lat/lng <-> world pixel round-trip and tile coords', () {
      const lat = 48.8566;
      const lng = 2.3522;
      const zoom = 14.0;

      final px = latLngToWorldPx(lat, lng, zoom);
      final back = worldPxToLatLng(px.x, px.y, zoom);
      expect(back.lat, closeTo(lat, 1e-6));
      expect(back.lng, closeTo(lng, 1e-6));

      final tile = latLngToTile(lat, lng, 13);
      expect(tile.z, 13);
      expect(tile.x, 4149);
      expect(tile.y, 2818);
      expect(MapTileCoord.parse(tile.key), tile);
      expect(MapTileCoord.parse('99/0/0'), isNull);
    });

    test('haversine and point-to-segment distance', () {
      final parisEiffel = haversineMeters(48.8566, 2.3522, 48.8584, 2.2945);
      expect(parisEiffel, inInclusiveRange(4100, 4400));

      final onSeg = distancePointToSegmentMeters(
        48.8570,
        2.3200,
        48.8570,
        2.3000,
        48.8570,
        2.3500,
      );
      expect(onSeg, lessThan(2.0));

      final offSeg = distancePointToSegmentMeters(
        48.8580,
        2.3200,
        48.8570,
        2.3000,
        48.8570,
        2.3500,
      );
      expect(offSeg, inInclusiveRange(100, 125));
    });

    test('computeRouteProgress tracks progress, next step, and off-route detection', () {
      final geometry = const [
        MapPoint(lat: 48.8560, lng: 2.3500),
        MapPoint(lat: 48.8570, lng: 2.3500),
        MapPoint(lat: 48.8570, lng: 2.3520),
        MapPoint(lat: 48.8580, lng: 2.3520),
      ];
      final steps = const [
        MapRouteStep(
          instruction: 'Départ',
          roadName: 'Rue A',
          maneuverType: 'depart',
          distanceMeters: 111,
          durationSeconds: 30,
          lat: 48.8560,
          lng: 2.3500,
        ),
        MapRouteStep(
          instruction: 'Tournez à droite sur Rue B',
          roadName: 'Rue B',
          maneuverType: 'turn',
          maneuverModifier: 'right',
          distanceMeters: 146,
          durationSeconds: 40,
          lat: 48.8570,
          lng: 2.3500,
        ),
        MapRouteStep(
          instruction: 'Arrivée',
          roadName: 'Rue C',
          maneuverType: 'arrive',
          distanceMeters: 0,
          durationSeconds: 0,
          lat: 48.8580,
          lng: 2.3520,
        ),
      ];

      final midFirstSeg = computeRouteProgress(
        userLat: 48.8565,
        userLng: 2.3500,
        geometry: geometry,
        steps: steps,
      );
      expect(midFirstSeg.isOffRoute, isFalse);
      expect(midFirstSeg.nextStepIndex, 1);
      expect(midFirstSeg.distanceToNextStepMeters, inInclusiveRange(45, 65));
      expect(midFirstSeg.progressFraction, inInclusiveRange(0.1, 0.25));

      final offRoute = computeRouteProgress(
        userLat: 48.8565,
        userLng: 2.3530,
        geometry: geometry,
        steps: steps,
      );
      expect(offRoute.isOffRoute, isTrue);
      expect(offRoute.distanceFromRouteMeters, greaterThan(65));
    });

    test('planCorridorTiles caps tile count, deduplicates, and sorts low-to-high zoom', () {
      final shortRoute = const [
        MapPoint(lat: 48.8566, lng: 2.3522),
        MapPoint(lat: 48.8606, lng: 2.3622),
      ];
      final shortTiles = planCorridorTiles(
        shortRoute,
        keyPoints: shortRoute,
        maxTiles: 60,
      );
      expect(shortTiles.length, lessThanOrEqualTo(60));
      expect(shortTiles.length, greaterThan(10));
      expect(shortTiles.toSet().length, shortTiles.length);
      for (var i = 1; i < shortTiles.length; i++) {
        expect(shortTiles[i].z, greaterThanOrEqualTo(shortTiles[i - 1].z));
      }

      final longRoute = const [
        MapPoint(lat: 48.8566, lng: 2.3522),
        MapPoint(lat: 45.7640, lng: 4.8357),
      ];
      final longTiles = planCorridorTiles(
        longRoute,
        keyPoints: longRoute,
        maxTiles: 95,
      );
      expect(longTiles.length, lessThanOrEqualTo(95));
      expect(longTiles.toSet().length, longTiles.length);
    });

    test('distance, duration, and bytes formatters', () {
      expect(formatDistance(450), '450 m');
      expect(formatDistance(1240), '1.2 km');
      expect(formatDistance(24400), '24 km');
      expect(formatDuration(30), '< 1 min');
      expect(formatDuration(840), '14 min');
      expect(formatDuration(5100), '1 h 25');
      expect(formatBytes(512), '512 o');
      expect(formatBytes(430080), '420 Ko');
      expect(formatBytes(2516582), '2.4 Mo');
    });
  });

  group('MapRoutingService', () {
    test('parses OSRM [lng, lat] geometry, French instructions, and driving fallback', () async {
      final seenHosts = <String>[];
      final mockClient = MockClient((req) async {
        seenHosts.add(req.url.host);
        if (req.url.host == 'routing.openstreetmap.de' &&
            req.url.path.contains('/routed-car/')) {
          return http.Response('Service Unavailable', 503);
        }
        return http.Response(
          jsonEncode({
            'code': 'Ok',
            'routes': [
              {
                'distance': 1520.0,
                'duration': 240.0,
                'geometry': {
                  'type': 'LineString',
                  'coordinates': [
                    [2.3522, 48.8566],
                    [2.3400, 48.8580],
                    [2.2945, 48.8584],
                  ],
                },
                'legs': [
                  {
                    'steps': [
                      {
                        'name': 'Rue de Rivoli',
                        'distance': 600.0,
                        'duration': 90.0,
                        'maneuver': {
                          'type': 'depart',
                          'modifier': 'straight',
                          'location': [2.3522, 48.8566],
                        },
                      },
                      {
                        'name': 'Avenue Victor Hugo',
                        'distance': 920.0,
                        'duration': 150.0,
                        'maneuver': {
                          'type': 'roundabout',
                          'exit': 1,
                          'location': [2.3400, 48.8580],
                        },
                      },
                      {
                        'name': 'Champ de Mars',
                        'distance': 0.0,
                        'duration': 0.0,
                        'maneuver': {
                          'type': 'arrive',
                          'location': [2.2945, 48.8584],
                        },
                      },
                    ],
                  },
                ],
              },
            ],
          }),
          200,
        );
      });

      final svc = MapRoutingService(client: mockClient);
      final route = await svc.computeRoute(
        points: const [
          MapPoint(lat: 48.8566, lng: 2.3522, label: 'Hôtel de Ville'),
          MapPoint(lat: 48.8584, lng: 2.2945, label: 'Tour Eiffel'),
        ],
        profile: MapRouteProfile.driving,
      );

      expect(seenHosts, ['routing.openstreetmap.de', 'router.project-osrm.org']);
      expect(route.name, 'Hôtel de Ville → Tour Eiffel');
      expect(route.geometry, hasLength(3));
      // Verify [lng, lat] -> (lat, lng) swap.
      expect(route.geometry.first.lat, closeTo(48.8566, 1e-6));
      expect(route.geometry.first.lng, closeTo(2.3522, 1e-6));
      expect(route.steps, hasLength(3));
      expect(route.steps[0].instruction, 'Départ sur Rue de Rivoli');
      expect(
        route.steps[1].instruction,
        'Au rond-point, prenez la 1re sortie vers Avenue Victor Hugo',
      );
      expect(route.steps[2].instruction, 'Arrivée (Champ de Mars)');

      final bikeRoute = await svc.computeRoute(
        points: const [
          MapPoint(lat: 48.8566, lng: 2.3522),
          MapPoint(lat: 48.8584, lng: 2.2945),
        ],
        profile: MapRouteProfile.cycling,
      );
      expect(bikeRoute.profile, MapRouteProfile.cycling);
      expect(seenHosts.last, 'routing.openstreetmap.de');
    });

    test('French maneuver formatter covers turns, exits, and forks', () {
      expect(
        MapRoutingService.formatStepInstructionFr(
          type: 'turn',
          modifier: 'slight left',
          roadName: 'Rue Lafayette',
        ),
        'Tournez légèrement à gauche sur Rue Lafayette',
      );
      expect(
        MapRoutingService.formatStepInstructionFr(
          type: 'roundabout',
          exitNumber: 3,
          roadName: 'D910',
        ),
        'Au rond-point, prenez la 3e sortie vers D910',
      );
      expect(
        MapRoutingService.formatStepInstructionFr(
          type: 'fork',
          modifier: 'right',
          roadName: 'A1',
        ),
        'À l\'embranchement, restez à droite vers A1',
      );
    });

    test('searchPlaces parses and shortens Nominatim display names', () async {
      final mockClient = MockClient(
        (_) async => http.Response(
          jsonEncode([
            {
              'lat': '48.8583701',
              'lon': '2.2944813',
              'display_name': 'Tour Eiffel, 5, Avenue Anatole France, Paris, France',
            },
          ]),
          200,
        ),
      );
      final svc = MapRoutingService(client: mockClient);
      final results = await svc.searchPlaces('Tour Eiffel');
      expect(results, hasLength(1));
      expect(results.single.label, 'Tour Eiffel, 5, Avenue Anatole France');
      expect(results.single.lat, closeTo(48.85837, 1e-4));
    });

    test('GPX export and import round-trip', () {
      final now = DateTime.utc(2026);
      final route = OfflineMapRoute(
        id: 'r-gpx',
        name: 'Sentier du Lac',
        profile: MapRouteProfile.walking,
        origin: const MapPoint(lat: 45.8, lng: 6.1, label: 'Annecy'),
        destination: const MapPoint(lat: 45.82, lng: 6.14, label: 'Veyrier'),
        distanceMeters: 4200,
        durationSeconds: 3000,
        geometry: const [
          MapPoint(lat: 45.8, lng: 6.1),
          MapPoint(lat: 45.81, lng: 6.12),
          MapPoint(lat: 45.82, lng: 6.14),
        ],
        steps: const [],
        createdAt: now,
        updatedAt: now,
      );

      final gpx = MapRoutingService.toGpx(route);
      final imported = MapRoutingService.parseGpx(gpx);
      expect(imported.name, 'Sentier du Lac');
      expect(imported.origin.label, 'Annecy');
      expect(imported.destination.label, 'Veyrier');
      expect(imported.geometry, hasLength(3));
      expect(imported.distanceMeters, greaterThan(3500));
    });
  });

  group('OfflineMapTileStore', () {
    test('downloads corridor tiles, promotes browse->pinned, finds ancestor, and prunes cleanly', () async {
      final tmpDir = Directory.systemTemp.createTempSync('noklyr_tile_store');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      final networkCalls = <String>[];
      final client = MockClient((req) async {
        networkCalls.add(req.url.path);
        return http.Response.bytes(_kValidPng, 200);
      });

      final store = OfflineMapTileStore(rootDir: tmpDir, client: client);
      addTearDown(store.dispose);

      // Seed one tile in browse/ to prove corridor download promotes it without HTTP.
      final browseTile = File(p.join(tmpDir.path, 'browse', '13', '4149', '2818.png'));
      browseTile.createSync(recursive: true);
      browseTile.writeAsBytesSync(_kValidPng);

      final progressEvents = <int>[];
      final res = await store.downloadCorridor(
        const [
          MapTileCoord(13, 4149, 2818),
          MapTileCoord(14, 8298, 5636),
          MapTileCoord(15, 16597, 11273),
        ],
        onProgress: (done, total, bytes) => progressEvents.add(done),
      );

      expect(res.complete, isTrue);
      expect(res.cachedKeys, hasLength(3));
      expect(progressEvents.last, 3);
      // 13/4149/2818 was copied from browse/, so only 2 HTTP calls were made.
      expect(networkCalls, hasLength(2));

      // Ancestor fallback for missing zoom 17 tile should hit 15/16597/11273.
      final ancestor = await store.findBestCachedAncestor(
        const MapTileCoord(17, (16597 << 2) + 3, (11273 << 2) + 1),
      );
      expect(ancestor, isNotNull);
      expect(ancestor!.coord, const MapTileCoord(15, 16597, 11273));
      expect(ancestor.subSize, closeTo(0.25, 1e-6));
      expect(ancestor.subLeft, closeTo(0.75, 1e-6));
      expect(ancestor.subTop, closeTo(0.25, 1e-6));

      // Cancellation before finishing returns partial cancelled result.
      var cancelNow = false;
      final cancelRes = await store.downloadCorridor(
        const [
          MapTileCoord(16, 10, 10),
          MapTileCoord(16, 11, 10),
          MapTileCoord(16, 12, 10),
        ],
        onProgress: (done, total, _) {
          if (done >= 1) cancelNow = true;
        },
        isCancelled: () => cancelNow,
      );
      expect(cancelRes.cancelled, isTrue);

      // Reference-counted pruning deletes orphaned tiles while keeping shared ones.
      final deleted = await store.pruneUnreferencedPinnedTiles(
        const {'13/4149/2818', '15/16597/11273'},
      );
      expect(deleted, greaterThanOrEqualTo(1));
      expect(await store.readCachedTile(const MapTileCoord(13, 4149, 2818)), isNotNull);
      expect(
        File(p.join(tmpDir.path, 'pinned', '14', '8298', '5636.png')).existsSync(),
        isFalse,
      );
    });
  });

  group('DynamicToolsRepository offline routes', () {
    test('saves, updates name/tiles, lists referenced keys, and deletes routes', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final repo = DynamicToolsRepository(db);
      final now = DateTime.utc(2026);

      final saved = await repo.saveOfflineRoute(
        OfflineMapRoute(
          id: '',
          name: 'Boucle Bastille',
          profile: MapRouteProfile.cycling,
          origin: const MapPoint(lat: 48.853, lng: 2.369, label: 'Bastille'),
          destination: const MapPoint(lat: 48.867, lng: 2.363, label: 'République'),
          distanceMeters: 2100,
          durationSeconds: 420,
          geometry: const [
            MapPoint(lat: 48.853, lng: 2.369),
            MapPoint(lat: 48.867, lng: 2.363),
          ],
          steps: const [
            MapRouteStep(
              instruction: 'Départ sur Boulevard Beaumarchais',
              roadName: 'Boulevard Beaumarchais',
              maneuverType: 'depart',
              distanceMeters: 2100,
              durationSeconds: 420,
              lat: 48.853,
              lng: 2.369,
            ),
          ],
          createdAt: now,
          updatedAt: now,
        ),
      );
      expect(saved.id, isNotEmpty);

      await repo.updateOfflineRouteName(saved.id, 'Boucle Bastille (V2)');
      await repo.updateOfflineRouteTiles(
        saved.id,
        tileKeys: const ['13/4149/2818', '14/8298/5636'],
        tileBytes: 64000,
        tileStatus: 'ready',
      );

      final loaded = await repo.getOfflineRoute(saved.id);
      expect(loaded, isNotNull);
      expect(loaded!.name, 'Boucle Bastille (V2)');
      expect(loaded.isOfflineMapReady, isTrue);
      expect(loaded.tileBytes, 64000);
      expect(await repo.listAllReferencedTileKeys(), {
        '13/4149/2818',
        '14/8298/5636',
      });

      await repo.deleteOfflineRoute(saved.id);
      expect(await repo.listOfflineRoutes(), isEmpty);
      expect(await repo.listAllReferencedTileKeys(), isEmpty);
    });
  });

  group('MiniMapView widget offline mode', () {
    testWidgets('renders pre-saved offline route and loads it without network calls', (tester) async {
      final db = NoklyrDatabase.memory();
      final repo = DynamicToolsRepository(db);
      final tmpDir = Directory.systemTemp.createTempSync('noklyr_minimap_widget');
      addTearDown(() async {
        await tester.runAsync(() async {
          await db.close();
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
      });

      await tester.runAsync(() async {
        final now = DateTime.utc(2026);
        final tileCoord = latLngToTile(48.8566, 2.3522, 13);
        final tileFile = File(
          p.join(
            tmpDir.path,
            'pinned',
            '${tileCoord.z}',
            '${tileCoord.x}',
            '${tileCoord.y}.png',
          ),
        );
        tileFile.createSync(recursive: true);
        tileFile.writeAsBytesSync(_kValidPng);

        await repo.saveOfflineRoute(
          OfflineMapRoute(
            id: 'r-offline-1',
            name: 'Trajet Montmartre Offline',
            profile: MapRouteProfile.walking,
            origin: const MapPoint(lat: 48.8566, lng: 2.3522, label: 'Châtelet'),
            destination: const MapPoint(lat: 48.8867, lng: 2.3431, label: 'Sacré-Cœur'),
            distanceMeters: 3600,
            durationSeconds: 2700,
            geometry: const [
              MapPoint(lat: 48.8566, lng: 2.3522),
              MapPoint(lat: 48.8710, lng: 2.3470),
              MapPoint(lat: 48.8867, lng: 2.3431),
            ],
            steps: const [
              MapRouteStep(
                instruction: 'Départ sur Rue Saint-Denis',
                roadName: 'Rue Saint-Denis',
                maneuverType: 'depart',
                distanceMeters: 1800,
                durationSeconds: 1350,
                lat: 48.8566,
                lng: 2.3522,
              ),
              MapRouteStep(
                instruction: 'Arrivée (Sacré-Cœur)',
                roadName: 'Parvis du Sacré-Cœur',
                maneuverType: 'arrive',
                distanceMeters: 0,
                durationSeconds: 0,
                lat: 48.8867,
                lng: 2.3431,
              ),
            ],
            tileKeys: [tileCoord.key],
            tileBytes: _kValidPng.length,
            tileStatus: 'ready',
            createdAt: now,
            updatedAt: now,
          ),
        );
      });

      var networkRequests = 0;
      final neverNetworkClient = MockClient((_) async {
        networkRequests++;
        throw const SocketException('Offline');
      });
      final tileStore = OfflineMapTileStore(
        rootDir: tmpDir,
        client: neverNetworkClient,
      );
      final routingService = MapRoutingService(client: neverNetworkClient);
      addTearDown(() {
        tileStore.dispose();
        routingService.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          home: MiniMapView(
            mlKit: MlKitToolsService(),
            repository: repo,
            tileStore: tileStore,
            routingService: routingService,
            allowOnlineTiles: false,
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.text('Trajet Montmartre Offline'), findsOneWidget);
      expect(find.textContaining('Prêt hors ligne · 1 tuiles'), findsOneWidget);
      expect(find.text('HORS LIGNE'), findsOneWidget);

      await tester.tap(find.text('Trajet Montmartre Offline'));
      await tester.pumpAndSettle();

      expect(find.text('HORS LIGNE · 1 tuiles'), findsOneWidget);
      expect(networkRequests, 0);
    });
  });
}
