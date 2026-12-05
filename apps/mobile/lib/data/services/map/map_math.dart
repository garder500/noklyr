import 'dart:math' as math;

import 'package:noklyr/domain/models/noklyr_models.dart';

const double kMapTileSize = 256.0;
const double _kMinMercatorLat = -85.05112878;
const double _kMaxMercatorLat = 85.05112878;
const double _kEarthRadiusMeters = 6371000.0;

/// Discrete Web Mercator slippy-map tile coordinate (`z/x/y`).
class MapTileCoord {
  const MapTileCoord(this.z, this.x, this.y);

  final int z;
  final int x;
  final int y;

  String get key => '$z/$x/$y';

  static MapTileCoord? parse(String raw) {
    final parts = raw.trim().split('/');
    if (parts.length != 3) return null;
    final z = int.tryParse(parts[0]);
    final x = int.tryParse(parts[1]);
    final y = int.tryParse(parts[2]);
    if (z == null || x == null || y == null) return null;
    if (z < 0 || z > 22) return null;
    final n = 1 << z;
    if (x < 0 || x >= n || y < 0 || y >= n) return null;
    return MapTileCoord(z, x, y);
  }

  @override
  bool operator ==(Object other) =>
      other is MapTileCoord && z == other.z && x == other.x && y == other.y;

  @override
  int get hashCode => Object.hash(z, x, y);

  @override
  String toString() => 'MapTileCoord($z/$x/$y)';
}

/// Live GPS progress snapshot relative to a saved/active route.
class RouteNavSnapshot {
  const RouteNavSnapshot({
    required this.distanceFromRouteMeters,
    required this.remainingMeters,
    required this.distanceToNextStepMeters,
    required this.nextStepIndex,
    required this.progressFraction,
    required this.closestVertexIndex,
  });

  final double distanceFromRouteMeters;
  final double remainingMeters;
  final double distanceToNextStepMeters;
  final int nextStepIndex;
  final double progressFraction;
  final int closestVertexIndex;

  bool get isOffRoute => distanceFromRouteMeters > 65.0;
}

double clampMercatorLat(double lat) =>
    lat.clamp(_kMinMercatorLat, _kMaxMercatorLat).toDouble();

double normalizeLng(double lng) {
  if (lng >= -180.0 && lng <= 180.0) return lng;
  return ((lng + 180.0) % 360.0 + 360.0) % 360.0 - 180.0;
}

({double x, double y}) latLngToWorldPx(double lat, double lng, double zoom) {
  final scale = kMapTileSize * math.pow(2.0, zoom);
  final clampedLat = clampMercatorLat(lat);
  final sinLat = math.sin(clampedLat * math.pi / 180.0);
  final x = (normalizeLng(lng) + 180.0) / 360.0 * scale;
  final y =
      (0.5 - math.log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * math.pi)) *
      scale;
  return (x: x, y: y);
}

({double lat, double lng}) worldPxToLatLng(double x, double y, double zoom) {
  final scale = kMapTileSize * math.pow(2.0, zoom);
  final lng = (x / scale) * 360.0 - 180.0;
  final n = math.pi - 2.0 * math.pi * (y / scale);
  final sinhN = 0.5 * (math.exp(n) - math.exp(-n));
  final lat = (180.0 / math.pi) * math.atan(sinhN);
  return (lat: clampMercatorLat(lat), lng: normalizeLng(lng));
}

MapTileCoord latLngToTile(double lat, double lng, int zoom) {
  final z = zoom.clamp(0, 20);
  final n = 1 << z;
  final x = (((normalizeLng(lng) + 180.0) / 360.0) * n).floor().clamp(0, n - 1);
  final latRad = clampMercatorLat(lat) * math.pi / 180.0;
  final yFrac =
      (1.0 - math.log(math.tan(latRad) + 1.0 / math.cos(latRad)) / math.pi) /
      2.0;
  final y = (yFrac * n).floor().clamp(0, n - 1);
  return MapTileCoord(z, x, y);
}

int wrapTileX(int x, int z) {
  final n = 1 << z;
  return ((x % n) + n) % n;
}

bool isValidTileY(int y, int z) => y >= 0 && y < (1 << z);

double haversineMeters(double lat1, double lng1, double lat2, double lng2) {
  const rad = math.pi / 180.0;
  final dLat = (lat2 - lat1) * rad;
  final dLng = (lng2 - lng1) * rad;
  final sinHalfLat = math.sin(dLat / 2.0);
  final sinHalfLng = math.sin(dLng / 2.0);
  final a =
      sinHalfLat * sinHalfLat +
      math.cos(lat1 * rad) *
          math.cos(lat2 * rad) *
          sinHalfLng *
          sinHalfLng;
  return _kEarthRadiusMeters * 2.0 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a));
}

({double distanceMeters, double projectionT}) _projectPointToSegment(
  double pLat,
  double pLng,
  double aLat,
  double aLng,
  double bLat,
  double bLng,
) {
  const rad = math.pi / 180.0;
  final cosLat = math.cos(((aLat + bLat) * 0.5) * rad);
  final bx = (bLng - aLng) * rad * cosLat * _kEarthRadiusMeters;
  final by = (bLat - aLat) * rad * _kEarthRadiusMeters;
  final px = (pLng - aLng) * rad * cosLat * _kEarthRadiusMeters;
  final py = (pLat - aLat) * rad * _kEarthRadiusMeters;

  final lenSq = bx * bx + by * by;
  if (lenSq < 1e-6) {
    return (
      distanceMeters: haversineMeters(pLat, pLng, aLat, aLng),
      projectionT: 0.0,
    );
  }
  final t = ((px * bx + py * by) / lenSq).clamp(0.0, 1.0).toDouble();
  final projLat = aLat + t * (bLat - aLat);
  final projLng = aLng + t * (bLng - aLng);
  return (
    distanceMeters: haversineMeters(pLat, pLng, projLat, projLng),
    projectionT: t,
  );
}

double distancePointToSegmentMeters(
  double pLat,
  double pLng,
  double aLat,
  double aLng,
  double bLat,
  double bLng,
) => _projectPointToSegment(pLat, pLng, aLat, aLng, bLat, bLng).distanceMeters;

RouteNavSnapshot computeRouteProgress({
  required double userLat,
  required double userLng,
  required List<MapPoint> geometry,
  required List<MapRouteStep> steps,
}) {
  if (geometry.isEmpty) {
    return const RouteNavSnapshot(
      distanceFromRouteMeters: 0,
      remainingMeters: 0,
      distanceToNextStepMeters: 0,
      nextStepIndex: 0,
      progressFraction: 0,
      closestVertexIndex: 0,
    );
  }
  if (geometry.length == 1) {
    final dist = haversineMeters(
      userLat,
      userLng,
      geometry.first.lat,
      geometry.first.lng,
    );
    return RouteNavSnapshot(
      distanceFromRouteMeters: dist,
      remainingMeters: 0,
      distanceToNextStepMeters: dist,
      nextStepIndex: 0,
      progressFraction: 1.0,
      closestVertexIndex: 0,
    );
  }

  final cumDist = List<double>.filled(geometry.length, 0.0);
  for (var i = 1; i < geometry.length; i++) {
    cumDist[i] =
        cumDist[i - 1] +
        haversineMeters(
          geometry[i - 1].lat,
          geometry[i - 1].lng,
          geometry[i].lat,
          geometry[i].lng,
        );
  }
  final totalDist = cumDist.last;

  var bestDist = double.infinity;
  var bestSegIndex = 0;
  var bestProjT = 0.0;
  var closestVertex = 0;

  for (var i = 0; i < geometry.length - 1; i++) {
    final a = geometry[i];
    final b = geometry[i + 1];
    final proj = _projectPointToSegment(
      userLat,
      userLng,
      a.lat,
      a.lng,
      b.lat,
      b.lng,
    );
    if (proj.distanceMeters < bestDist) {
      bestDist = proj.distanceMeters;
      bestSegIndex = i;
      bestProjT = proj.projectionT;
      closestVertex = proj.projectionT < 0.5 ? i : i + 1;
    }
  }

  final segLen = cumDist[bestSegIndex + 1] - cumDist[bestSegIndex];
  final traveled = cumDist[bestSegIndex] + bestProjT * segLen;
  final remaining = math.max(0.0, totalDist - traveled);
  final progress = totalDist > 0
      ? (traveled / totalDist).clamp(0.0, 1.0).toDouble()
      : 1.0;

  if (steps.isEmpty) {
    return RouteNavSnapshot(
      distanceFromRouteMeters: bestDist,
      remainingMeters: remaining,
      distanceToNextStepMeters: remaining,
      nextStepIndex: 0,
      progressFraction: progress,
      closestVertexIndex: closestVertex,
    );
  }

  // Match each maneuver monotonically to its vertex along the polyline.
  final stepRouteMeters = List<double>.filled(steps.length, 0.0);
  var searchStartVertex = 0;
  for (var sIdx = 0; sIdx < steps.length; sIdx++) {
    final step = steps[sIdx];
    var bestV = searchStartVertex;
    var bestVD = double.infinity;
    for (var v = searchStartVertex; v < geometry.length; v++) {
      final d = haversineMeters(
        step.lat,
        step.lng,
        geometry[v].lat,
        geometry[v].lng,
      );
      if (d < bestVD) {
        bestVD = d;
        bestV = v;
      } else if (d > bestVD + 150.0 && bestVD < 40.0) {
        // Past the local snap minimum; avoid snapping onto a returning loop.
        break;
      }
    }
    searchStartVertex = bestV;
    stepRouteMeters[sIdx] = cumDist[bestV];
  }

  var nextStepIndex = steps.length - 1;
  for (var i = 0; i < steps.length; i++) {
    if (stepRouteMeters[i] > traveled + 12.0) {
      nextStepIndex = i;
      break;
    }
  }

  final distToNext = math.max(0.0, stepRouteMeters[nextStepIndex] - traveled);

  return RouteNavSnapshot(
    distanceFromRouteMeters: bestDist,
    remainingMeters: remaining,
    distanceToNextStepMeters: distToNext,
    nextStepIndex: nextStepIndex,
    progressFraction: progress,
    closestVertexIndex: closestVertex,
  );
}

double computeFitZoom({
  required double minLat,
  required double maxLat,
  required double minLng,
  required double maxLng,
  required double viewportWidth,
  required double viewportHeight,
  double padding = 48.0,
  double minZoom = 3.0,
  double maxZoom = 16.5,
}) {
  if ((maxLat - minLat).abs() < 1e-6 && (maxLng - minLng).abs() < 1e-6) {
    return 14.5.clamp(minZoom, maxZoom).toDouble();
  }
  final topLeft = latLngToWorldPx(maxLat, minLng, 0.0);
  final bottomRight = latLngToWorldPx(minLat, maxLng, 0.0);
  final dx = (bottomRight.x - topLeft.x).abs();
  final dy = (bottomRight.y - topLeft.y).abs();

  final availW = math.max(32.0, viewportWidth - padding * 2.0);
  final availH = math.max(32.0, viewportHeight - padding * 2.0);

  final zoomX = dx > 1e-6 ? math.log(availW / dx) / math.ln2 : maxZoom;
  final zoomY = dy > 1e-6 ? math.log(availH / dy) / math.ln2 : maxZoom;
  return math.min(zoomX, zoomY).clamp(minZoom, maxZoom).toDouble();
}

double metersPerPixel(double lat, double zoom) {
  final cosLat = math.cos(clampMercatorLat(lat) * math.pi / 180.0);
  return 156543.03392 * cosLat / math.pow(2.0, zoom);
}

String formatDistance(double meters) {
  if (meters < 1000.0) {
    return '${meters.round()} m';
  }
  final km = meters / 1000.0;
  if (km < 20.0) {
    return '${km.toStringAsFixed(1)} km';
  }
  return '${km.round()} km';
}

String formatDuration(double seconds) {
  if (seconds < 60.0) {
    return '< 1 min';
  }
  final totalMinutes = (seconds / 60.0).round();
  final hours = totalMinutes ~/ 60;
  final mins = totalMinutes % 60;
  if (hours == 0) {
    return '$mins min';
  }
  return '$hours h ${mins.toString().padLeft(2, '0')}';
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes o';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).round()} Ko';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
}

/// Plans a compact, prioritized list of OSM tiles (`<= maxTiles`) covering the
/// overview bounding box, origin/destination/waypoint neighborhoods, and the
/// route polyline corridor from low zoom to detail zoom.
List<MapTileCoord> planCorridorTiles(
  List<MapPoint> geometry, {
  List<MapPoint> keyPoints = const [],
  int maxTiles = 120,
}) {
  if (geometry.isEmpty && keyPoints.isEmpty) return const [];
  final effectivePts = geometry.isNotEmpty ? geometry : keyPoints;

  var minLat = effectivePts.first.lat;
  var maxLat = effectivePts.first.lat;
  var minLng = effectivePts.first.lng;
  var maxLng = effectivePts.first.lng;
  var routeMeters = 0.0;
  for (var i = 0; i < effectivePts.length; i++) {
    final pt = effectivePts[i];
    if (pt.lat < minLat) minLat = pt.lat;
    if (pt.lat > maxLat) maxLat = pt.lat;
    if (pt.lng < minLng) minLng = pt.lng;
    if (pt.lng > maxLng) maxLng = pt.lng;
    if (i > 0) {
      routeMeters += haversineMeters(
        effectivePts[i - 1].lat,
        effectivePts[i - 1].lng,
        pt.lat,
        pt.lng,
      );
    }
  }
  for (final kp in keyPoints) {
    if (kp.lat < minLat) minLat = kp.lat;
    if (kp.lat > maxLat) maxLat = kp.lat;
    if (kp.lng < minLng) minLng = kp.lng;
    if (kp.lng > maxLng) maxLng = kp.lng;
  }

  final selected = <MapTileCoord>{};
  bool addTile(MapTileCoord c) {
    if (selected.length >= maxTiles) return false;
    selected.add(c);
    return selected.length < maxTiles;
  }

  final fitZoom = computeFitZoom(
    minLat: minLat,
    maxLat: maxLat,
    minLng: minLng,
    maxLng: maxLng,
    viewportWidth: 400,
    viewportHeight: 400,
    minZoom: 6.0,
    maxZoom: 13.0,
  ).floor().clamp(6, 13);

  // Step A: Overview bounding box coverage at (fitZoom - 1) and fitZoom.
  final overviewBudget = math.max(12, maxTiles ~/ 4);
  for (final z in {math.max(6, fitZoom - 1), fitZoom}) {
    if (selected.length >= overviewBudget) break;
    final nw = latLngToTile(maxLat, minLng, z);
    final se = latLngToTile(minLat, maxLng, z);
    final n = 1 << z;
    final minX = math.max(0, nw.x - 1);
    final maxX = math.min(n - 1, se.x + 1);
    final minY = math.max(0, nw.y - 1);
    final maxY = math.min(n - 1, se.y + 1);
    for (var x = minX; x <= maxX; x++) {
      for (var y = minY; y <= maxY; y++) {
        if (!addTile(MapTileCoord(z, x, y))) break;
        if (selected.length >= overviewBudget) break;
      }
      if (selected.length >= overviewBudget || selected.length >= maxTiles) break;
    }
  }

  // Step B: Key-point neighborhood detail (origin, destination, waypoints).
  final endpoints = <MapPoint>[
    ...keyPoints,
    if (keyPoints.isEmpty && effectivePts.isNotEmpty) effectivePts.first,
    if (keyPoints.isEmpty && effectivePts.length > 1) effectivePts.last,
  ];
  for (final kp in endpoints) {
    if (selected.length >= maxTiles) break;
    // Center + 3x3 at z=14, center tile + direct neighbors at z=15.
    final t14 = latLngToTile(kp.lat, kp.lng, 14);
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        final ny = t14.y + dy;
        if (!isValidTileY(ny, 14)) continue;
        if (!addTile(MapTileCoord(14, wrapTileX(t14.x + dx, 14), ny))) break;
      }
    }
    if (selected.length < maxTiles) {
      final t15 = latLngToTile(kp.lat, kp.lng, 15);
      addTile(t15);
      for (var dx = -1; dx <= 1; dx++) {
        for (var dy = -1; dy <= 1; dy++) {
          if (dx == 0 && dy == 0) continue;
          final ny = t15.y + dy;
          if (!isValidTileY(ny, 15)) continue;
          if (!addTile(MapTileCoord(15, wrapTileX(t15.x + dx, 15), ny))) break;
        }
      }
    }
  }

  // Step C: Corridor progression from (fitZoom + 1) up to adaptive maxDetailZoom.
  final maxDetailZoom = routeMeters < 6000
      ? 16
      : routeMeters < 40000
      ? 15
      : routeMeters < 150000
      ? 14
      : 13;
  final corridorBuffer = routeMeters < 20000;

  for (var z = fitZoom + 1; z <= maxDetailZoom; z++) {
    if (selected.length >= maxTiles) break;
    // Approximate width of half a tile in meters at the route center latitude.
    final midLat = (minLat + maxLat) * 0.5;
    final tileSpanMeters =
        (metersPerPixel(midLat, z.toDouble()) * kMapTileSize) * 0.45;
    final stepMeters = math.max(30.0, tileSpanMeters);

    for (var i = 0; i < effectivePts.length; i++) {
      if (selected.length >= maxTiles) break;
      final a = effectivePts[i];
      void markAt(double lat, double lng) {
        final c = latLngToTile(lat, lng, z);
        if (!addTile(c)) return;
        if (corridorBuffer && z <= 14) {
          for (var dx = -1; dx <= 1; dx++) {
            for (var dy = -1; dy <= 1; dy++) {
              if (dx == 0 && dy == 0) continue;
              final ny = c.y + dy;
              if (!isValidTileY(ny, z)) continue;
              if (!addTile(MapTileCoord(z, wrapTileX(c.x + dx, z), ny))) return;
            }
          }
        }
      }

      markAt(a.lat, a.lng);
      if (i + 1 < effectivePts.length && selected.length < maxTiles) {
        final b = effectivePts[i + 1];
        final segDist = haversineMeters(a.lat, a.lng, b.lat, b.lng);
        if (segDist > stepMeters) {
          final divisions = (segDist / stepMeters).ceil().clamp(1, 200);
          for (var d = 1; d < divisions; d++) {
            if (selected.length >= maxTiles) break;
            final t = d / divisions;
            markAt(a.lat + t * (b.lat - a.lat), a.lng + t * (b.lng - a.lng));
          }
        }
      }
    }
  }

  final out = selected.toList()
    ..sort((a, b) {
      final cz = a.z.compareTo(b.z);
      if (cz != 0) return cz;
      final cx = a.x.compareTo(b.x);
      if (cx != 0) return cx;
      return a.y.compareTo(b.y);
    });
  return out;
}
