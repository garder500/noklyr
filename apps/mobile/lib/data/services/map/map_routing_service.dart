import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:noklyr/data/services/map/map_math.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:xml/xml.dart';

const String kMapUserAgent = 'NoklyrMobile/1.0 (+https://github.com/garder500/noklyr)';

/// Place search (Nominatim), OSRM turn-by-turn routing, and GPX import/export.
class MapRoutingService {
  MapRoutingService({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  /// Searches places using OpenStreetMap Nominatim with French locale preference.
  Future<List<MapPoint>> searchPlaces(String query, {int limit = 5}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];

    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': q,
      'format': 'json',
      'limit': '$limit',
      'accept-language': 'fr',
    });

    final resp = await _client
        .get(uri, headers: {'User-Agent': kMapUserAgent})
        .timeout(const Duration(seconds: 12));

    if (resp.statusCode != 200) {
      throw Exception('Recherche HTTP ${resp.statusCode}');
    }

    final decoded = jsonDecode(resp.body);
    if (decoded is! List) return const [];

    final out = <MapPoint>[];
    for (final raw in decoded) {
      if (raw is! Map) continue;
      final lat = double.tryParse(raw['lat']?.toString() ?? '');
      final lng = double.tryParse(raw['lon']?.toString() ?? '');
      if (lat == null || lng == null) continue;
      final display = raw['display_name']?.toString() ?? '';
      out.add(
        MapPoint(
          lat: lat,
          lng: lng,
          label: shortenPlaceLabel(display, fallback: q),
        ),
      );
    }
    return out;
  }

  /// Shortens verbose Nominatim `display_name` strings to max 3 segments.
  static String shortenPlaceLabel(String raw, {String fallback = 'Lieu'}) {
    final parts = raw
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return fallback;
    return parts.take(3).join(', ');
  }

  /// Computes a turn-by-turn route across [points] (at least origin & destination).
  Future<OfflineMapRoute> computeRoute({
    required List<MapPoint> points,
    required MapRouteProfile profile,
    String? name,
  }) async {
    if (points.length < 2) {
      throw ArgumentError('Au moins deux points sont requis pour calculer un itinéraire.');
    }

    // OSRM expects "longitude,latitude;..." order.
    final coords = points.map((p) => '${p.lng},${p.lat}').join(';');
    final queryParams = {
      'overview': 'full',
      'geometries': 'geojson',
      'steps': 'true',
      'annotations': 'false',
    };

    final primaryUri = Uri.https(
      'routing.openstreetmap.de',
      '/${profile.osrmServerPath}/$coords',
      queryParams,
    );

    http.Response resp;
    try {
      resp = await _client
          .get(primaryUri, headers: {'User-Agent': kMapUserAgent})
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200 && profile == MapRouteProfile.driving) {
        resp = await _fallbackDrivingRequest(coords, queryParams);
      }
    } catch (_) {
      if (profile != MapRouteProfile.driving) rethrow;
      resp = await _fallbackDrivingRequest(coords, queryParams);
    }

    if (resp.statusCode != 200) {
      throw Exception('Calcul d\'itinéraire HTTP ${resp.statusCode}');
    }

    final decoded = jsonDecode(resp.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Réponse OSRM invalide');
    }
    if (decoded['code'] != 'Ok') {
      final msg = decoded['message']?.toString() ?? decoded['code']?.toString();
      throw Exception('Itinéraire introuvable${msg != null ? ' ($msg)' : ''}');
    }

    final routes = decoded['routes'];
    if (routes is! List || routes.isEmpty) {
      throw Exception('Aucun itinéraire trouvé entre ces points.');
    }
    final routeJson = routes.first as Map<String, dynamic>;

    final distanceMeters = (routeJson['distance'] as num?)?.toDouble() ?? 0.0;
    final durationSeconds = (routeJson['duration'] as num?)?.toDouble() ?? 0.0;

    final geometry = <MapPoint>[];
    final geomMap = routeJson['geometry'];
    if (geomMap is Map && geomMap['coordinates'] is List) {
      for (final rawPair in geomMap['coordinates'] as List) {
        if (rawPair is List && rawPair.length >= 2) {
          final lng = (rawPair[0] as num).toDouble();
          final lat = (rawPair[1] as num).toDouble();
          geometry.add(MapPoint(lat: lat, lng: lng));
        }
      }
    }

    final steps = <MapRouteStep>[];
    final legs = routeJson['legs'];
    if (legs is List) {
      for (final leg in legs) {
        if (leg is! Map) continue;
        final rawSteps = leg['steps'];
        if (rawSteps is! List) continue;
        for (final rawStep in rawSteps) {
          if (rawStep is! Map) continue;
          final maneuver = rawStep['maneuver'] is Map
              ? Map<String, dynamic>.from(rawStep['maneuver'] as Map)
              : const <String, dynamic>{};
          final loc = maneuver['location'];
          if (loc is! List || loc.length < 2) continue;

          final stepLng = (loc[0] as num).toDouble();
          final stepLat = (loc[1] as num).toDouble();
          final roadName = (rawStep['name']?.toString() ?? '').trim();
          final mType = (maneuver['type']?.toString() ?? 'continue').trim();
          final mModifier = maneuver['modifier']?.toString().trim();
          final exitNum = (maneuver['exit'] as num?)?.toInt();

          steps.add(
            MapRouteStep(
              instruction: formatStepInstructionFr(
                type: mType,
                modifier: mModifier,
                roadName: roadName,
                exitNumber: exitNum,
              ),
              roadName: roadName,
              maneuverType: mType,
              maneuverModifier: mModifier,
              exitNumber: exitNum,
              distanceMeters: (rawStep['distance'] as num?)?.toDouble() ?? 0.0,
              durationSeconds: (rawStep['duration'] as num?)?.toDouble() ?? 0.0,
              lat: stepLat,
              lng: stepLng,
            ),
          );
        }
      }
    }

    final origin = points.first;
    final destination = points.last;
    final waypoints = points.length > 2
        ? points.sublist(1, points.length - 1)
        : const <MapPoint>[];
    final originName = (origin.label ?? '').trim().isNotEmpty
        ? origin.label!.trim()
        : 'Départ';
    final destName = (destination.label ?? '').trim().isNotEmpty
        ? destination.label!.trim()
        : 'Arrivée';
    final routeName = (name ?? '').trim().isNotEmpty
        ? name!.trim()
        : '$originName → $destName';
    final now = DateTime.now();

    return OfflineMapRoute(
      id: '',
      name: routeName,
      profile: profile,
      origin: origin.copyWithLabel(originName),
      destination: destination.copyWithLabel(destName),
      waypoints: waypoints,
      distanceMeters: distanceMeters,
      durationSeconds: durationSeconds,
      geometry: geometry.isNotEmpty ? geometry : points,
      steps: steps,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<http.Response> _fallbackDrivingRequest(
    String coords,
    Map<String, String> queryParams,
  ) {
    final fallbackUri = Uri.https(
      'router.project-osrm.org',
      '/route/v1/driving/$coords',
      queryParams,
    );
    return _client
        .get(fallbackUri, headers: {'User-Agent': kMapUserAgent})
        .timeout(const Duration(seconds: 15));
  }

  /// Generates clear French turn-by-turn guidance from an OSRM maneuver.
  static String formatStepInstructionFr({
    required String type,
    String? modifier,
    String roadName = '',
    int? exitNumber,
  }) {
    final t = type.toLowerCase();
    final mod = modifier?.toLowerCase();
    final road = roadName.trim();
    final surRoad = road.isNotEmpty ? ' sur $road' : '';
    final versRoad = road.isNotEmpty ? ' vers $road' : '';

    String turnDir(String? m) => switch (m) {
      'left' => 'à gauche',
      'right' => 'à droite',
      'slight left' => 'légèrement à gauche',
      'slight right' => 'légèrement à droite',
      'sharp left' => 'franchement à gauche',
      'sharp right' => 'franchement à droite',
      'uturn' => 'demi-tour',
      'straight' => 'tout droit',
      _ => 'tout droit',
    };

    String ordinalExit(int n) => n == 1 ? '1re sortie' : '${n}e sortie';

    switch (t) {
      case 'depart':
        return road.isNotEmpty ? 'Départ sur $road' : 'Départ';
      case 'arrive':
        return road.isNotEmpty ? 'Arrivée ($road)' : 'Vous êtes arrivé à destination';
      case 'roundabout':
      case 'rotary':
      case 'roundabout turn':
        final exitText = exitNumber != null
            ? 'prenez la ${ordinalExit(exitNumber)}'
            : 'prenez la sortie';
        return 'Au rond-point, $exitText$versRoad';
      case 'exit roundabout':
      case 'exit rotary':
        return 'Sortez du rond-point$versRoad';
      case 'fork':
        final dir = mod != null && mod.contains('left') ? 'à gauche' : 'à droite';
        return 'À l\'embranchement, restez $dir$versRoad';
      case 'end of road':
        return 'En bout de voie, tournez ${turnDir(mod)}$surRoad';
      case 'merge':
        return 'Rejoignez la voie${mod != null ? ' ${turnDir(mod)}' : ''}$surRoad';
      case 'on ramp':
        return 'Prenez la bretelle d\'accès${mod != null ? ' ${turnDir(mod)}' : ''}$versRoad';
      case 'off ramp':
        return 'Prenez la sortie${mod != null ? ' ${turnDir(mod)}' : ''}$versRoad';
      case 'new name':
        return road.isNotEmpty ? 'Continuez sur $road' : 'Continuez tout droit';
      case 'turn':
        if (mod == 'uturn') return 'Faites demi-tour$surRoad';
        if (mod == 'straight') return 'Continuez tout droit$surRoad';
        return 'Tournez ${turnDir(mod)}$surRoad';
      case 'continue':
        if (mod != null && mod != 'straight') {
          return 'Continuez ${turnDir(mod)}$surRoad';
        }
        return 'Continuez tout droit$surRoad';
      case 'notification':
        return road.isNotEmpty ? road : 'Suivez l\'itinéraire';
      default:
        return road.isNotEmpty ? 'Continuez sur $road' : 'Suivez l\'itinéraire';
    }
  }

  /// Serializes an [OfflineMapRoute] into valid GPX 1.1 XML.
  static String toGpx(OfflineMapRoute route) {
    final builder = XmlBuilder();
    builder.processing('xml', 'version="1.0" encoding="UTF-8"');
    builder.element(
      'gpx',
      attributes: {
        'version': '1.1',
        'creator': 'Noklyr Mini-Map',
        'xmlns': 'http://www.topografix.com/GPX/1/1',
      },
      nest: () {
        builder.element('metadata', nest: () {
          builder.element('name', nest: route.name);
        });
        builder.element(
          'wpt',
          attributes: {
            'lat': route.origin.lat.toString(),
            'lon': route.origin.lng.toString(),
          },
          nest: () {
            builder.element('name', nest: route.origin.label ?? 'Départ');
          },
        );
        for (var i = 0; i < route.waypoints.length; i++) {
          final wp = route.waypoints[i];
          builder.element(
            'wpt',
            attributes: {
              'lat': wp.lat.toString(),
              'lon': wp.lng.toString(),
            },
            nest: () {
              builder.element('name', nest: wp.label ?? 'Étape ${i + 1}');
            },
          );
        }
        builder.element(
          'wpt',
          attributes: {
            'lat': route.destination.lat.toString(),
            'lon': route.destination.lng.toString(),
          },
          nest: () {
            builder.element('name', nest: route.destination.label ?? 'Arrivée');
          },
        );
        builder.element('trk', nest: () {
          builder.element('name', nest: route.name);
          builder.element('trkseg', nest: () {
            for (final pt in route.geometry) {
              builder.element(
                'trkpt',
                attributes: {
                  'lat': pt.lat.toString(),
                  'lon': pt.lng.toString(),
                },
              );
            }
          });
        });
      },
    );
    return builder.buildDocument().toXmlString(pretty: true);
  }

  /// Parses GPX XML (`<trkpt>` or `<rtept>`) into a saveable [OfflineMapRoute].
  static OfflineMapRoute parseGpx(String xmlContent, {String? fallbackName}) {
    final doc = XmlDocument.parse(xmlContent);
    final geometry = <MapPoint>[];

    Iterable<XmlElement> pointElements = doc.findAllElements('trkpt');
    if (pointElements.isEmpty) {
      pointElements = doc.findAllElements('rtept');
    }
    for (final el in pointElements) {
      final lat = double.tryParse(el.getAttribute('lat') ?? '');
      final lng = double.tryParse(el.getAttribute('lon') ?? '');
      if (lat == null || lng == null) continue;
      final label = el.getElement('name')?.innerText.trim();
      geometry.add(
        MapPoint(
          lat: lat,
          lng: lng,
          label: (label != null && label.isNotEmpty) ? label : null,
        ),
      );
    }

    if (geometry.length < 2) {
      throw const FormatException('Le fichier GPX ne contient pas assez de points.');
    }

    final metadataName = doc
        .findAllElements('metadata')
        .firstOrNull
        ?.getElement('name')
        ?.innerText
        .trim();
    final trkName = doc
        .findAllElements('trk')
        .firstOrNull
        ?.getElement('name')
        ?.innerText
        .trim();
    final rteName = doc
        .findAllElements('rte')
        .firstOrNull
        ?.getElement('name')
        ?.innerText
        .trim();
    final resolvedName = [
      metadataName,
      trkName,
      rteName,
      fallbackName,
      'Trace GPX',
    ].firstWhere((s) => s != null && s.trim().isNotEmpty)!;

    final wpts = doc.findAllElements('wpt').toList();
    final originLabel =
        wpts.isNotEmpty ? wpts.first.getElement('name')?.innerText.trim() : null;
    final destLabel =
        wpts.length > 1 ? wpts.last.getElement('name')?.innerText.trim() : null;

    var totalMeters = 0.0;
    for (var i = 1; i < geometry.length; i++) {
      totalMeters += haversineMeters(
        geometry[i - 1].lat,
        geometry[i - 1].lng,
        geometry[i].lat,
        geometry[i].lng,
      );
    }

    final origin = MapPoint(
      lat: geometry.first.lat,
      lng: geometry.first.lng,
      label: (originLabel != null && originLabel.isNotEmpty)
          ? originLabel
          : 'Départ GPX',
    );
    final destination = MapPoint(
      lat: geometry.last.lat,
      lng: geometry.last.lng,
      label: (destLabel != null && destLabel.isNotEmpty)
          ? destLabel
          : 'Arrivée GPX',
    );

    final estimatedDurationSeconds = totalMeters / 1.35; // ~4.8 km/h fallback
    final now = DateTime.now();

    return OfflineMapRoute(
      id: '',
      name: resolvedName,
      profile: MapRouteProfile.walking,
      origin: origin,
      destination: destination,
      distanceMeters: totalMeters,
      durationSeconds: estimatedDurationSeconds,
      geometry: geometry,
      steps: [
        MapRouteStep(
          instruction: 'Départ de la trace ($resolvedName)',
          roadName: origin.label ?? '',
          maneuverType: 'depart',
          distanceMeters: totalMeters,
          durationSeconds: estimatedDurationSeconds,
          lat: origin.lat,
          lng: origin.lng,
        ),
        MapRouteStep(
          instruction: 'Arrivée (${destination.label})',
          roadName: destination.label ?? '',
          maneuverType: 'arrive',
          distanceMeters: 0,
          durationSeconds: 0,
          lat: destination.lat,
          lng: destination.lng,
        ),
      ],
      createdAt: now,
      updatedAt: now,
    );
  }
}

extension _MapPointLabelHelper on MapPoint {
  MapPoint copyWithLabel(String newLabel) =>
      MapPoint(lat: lat, lng: lng, label: newLabel);
}
