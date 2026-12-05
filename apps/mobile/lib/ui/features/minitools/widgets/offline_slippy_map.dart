import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/map/map_math.dart';
import 'package:noklyr/data/services/map/offline_map_tile_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Controller for [OfflineSlippyMap] camera position, zoom, and route bounds fitting.
class OfflineMapController extends ChangeNotifier {
  OfflineMapController({
    double centerLat = 48.8566,
    double centerLng = 2.3522,
    double zoom = 12.0,
  }) : _centerLat = clampMercatorLat(centerLat),
       _centerLng = normalizeLng(centerLng),
       _zoom = zoom.clamp(3.0, 18.0).toDouble();

  double _centerLat;
  double _centerLng;
  double _zoom;
  Size? _viewportSize;
  ({
    double minLat,
    double maxLat,
    double minLng,
    double maxLng,
    double padding,
  })? _pendingBounds;

  double get centerLat => _centerLat;
  double get centerLng => _centerLng;
  double get zoom => _zoom;

  void _attachViewport(Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    _viewportSize = size;
    final pending = _pendingBounds;
    if (pending != null) {
      _pendingBounds = null;
      _applyBoundsInternal(
        pending.minLat,
        pending.maxLat,
        pending.minLng,
        pending.maxLng,
        padding: pending.padding,
        notify: false,
      );
    }
  }

  void setView(double lat, double lng, double zoom) {
    final nextLat = clampMercatorLat(lat);
    final nextLng = normalizeLng(lng);
    final nextZoom = zoom.clamp(3.0, 18.0).toDouble();
    if (nextLat == _centerLat && nextLng == _centerLng && nextZoom == _zoom) {
      return;
    }
    _centerLat = nextLat;
    _centerLng = nextLng;
    _zoom = nextZoom;
    notifyListeners();
  }

  void flyTo(double lat, double lng, {double? zoom}) {
    setView(lat, lng, zoom ?? _zoom);
  }

  void zoomBy(double delta) {
    setView(_centerLat, _centerLng, _zoom + delta);
  }

  void fitBounds(
    double minLat,
    double maxLat,
    double minLng,
    double maxLng, {
    double padding = 48.0,
  }) {
    if (_viewportSize == null ||
        _viewportSize!.width <= 0 ||
        _viewportSize!.height <= 0) {
      _pendingBounds = (
        minLat: minLat,
        maxLat: maxLat,
        minLng: minLng,
        maxLng: maxLng,
        padding: padding,
      );
      return;
    }
    _applyBoundsInternal(
      minLat,
      maxLat,
      minLng,
      maxLng,
      padding: padding,
      notify: true,
    );
  }

  void _applyBoundsInternal(
    double minLat,
    double maxLat,
    double minLng,
    double maxLng, {
    required double padding,
    required bool notify,
  }) {
    final size = _viewportSize!;
    final fittedZoom = computeFitZoom(
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
      viewportWidth: size.width,
      viewportHeight: size.height,
      padding: padding,
    );
    _centerLat = clampMercatorLat((minLat + maxLat) * 0.5);
    _centerLng = normalizeLng((minLng + maxLng) * 0.5);
    _zoom = fittedZoom;
    if (notify) {
      notifyListeners();
    }
  }
}

class _AncestorRenderRef {
  const _AncestorRenderRef({
    required this.ancestorKey,
    required this.subLeft,
    required this.subTop,
    required this.subSize,
  });

  final String ancestorKey;
  final double subLeft;
  final double subTop;
  final double subSize;
}

/// 100% native Flutter slippy-tile interactive map backed by local disk cache.
class OfflineSlippyMap extends StatefulWidget {
  const OfflineSlippyMap({
    super.key,
    required this.controller,
    required this.tileStore,
    this.darkMode = true,
    this.allowOnlineTiles = true,
    this.pins = const [],
    this.activeRoute,
    this.navSnapshot,
    this.highlightedStepIndex,
    this.originDraft,
    this.destinationDraft,
    this.waypointsDraft = const [],
    this.pickedPoint,
    this.userLocation,
    this.onTapLatLng,
    this.onLongPressLatLng,
    this.onOnlineStatusChanged,
  });

  final OfflineMapController controller;
  final OfflineMapTileStore tileStore;
  final bool darkMode;
  final bool allowOnlineTiles;
  final List<MapPin> pins;
  final OfflineMapRoute? activeRoute;
  final RouteNavSnapshot? navSnapshot;
  final int? highlightedStepIndex;
  final MapPoint? originDraft;
  final MapPoint? destinationDraft;
  final List<MapPoint> waypointsDraft;
  final MapPoint? pickedPoint;
  final ({double lat, double lng, double accuracy, double? bearing})? userLocation;
  final ValueChanged<MapPoint>? onTapLatLng;
  final ValueChanged<MapPoint>? onLongPressLatLng;
  final ValueChanged<bool>? onOnlineStatusChanged;

  @override
  State<OfflineSlippyMap> createState() => _OfflineSlippyMapState();
}

class _OfflineSlippyMapState extends State<OfflineSlippyMap> {
  static const int _maxDecodedImages = 140;

  final LinkedHashMap<String, ui.Image> _decodedImages =
      LinkedHashMap<String, ui.Image>();
  final Map<String, _AncestorRenderRef> _ancestorRefs =
      <String, _AncestorRenderRef>{};
  final Set<String> _loadingKeys = <String>{};
  final Set<String> _failedKeys = <String>{};

  int _paintVersion = 0;
  DateTime? _offlineBackoffUntil;
  bool? _lastOnlineStatus;

  // Gesture state.
  Size _viewportSize = const Size(360, 320);
  double _gestureStartZoom = 12.0;
  ({double lat, double lng})? _gestureFocalLatLng;
  Offset _doubleTapLocalPos = Offset.zero;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant OfflineSlippyMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (oldWidget.tileStore != widget.tileStore) {
      _clearDecodedImages();
    }
    if (!oldWidget.allowOnlineTiles && widget.allowOnlineTiles) {
      _offlineBackoffUntil = null;
      _failedKeys.clear();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _clearDecodedImages();
    super.dispose();
  }

  void _clearDecodedImages() {
    final toDispose = _decodedImages.values.toList();
    _decodedImages.clear();
    _ancestorRefs.clear();
    _loadingKeys.clear();
    _failedKeys.clear();
    for (final img in toDispose) {
      img.dispose();
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {
      _paintVersion++;
    });
  }

  void _storeDecodedImage(String key, ui.Image image) {
    final existing = _decodedImages.remove(key);
    _decodedImages[key] = image;
    if (existing != null && !identical(existing, image)) {
      SchedulerBinding.instance.addPostFrameCallback((_) => existing.dispose());
    }
    while (_decodedImages.length > _maxDecodedImages) {
      final oldestKey = _decodedImages.keys.first;
      final oldestImg = _decodedImages.remove(oldestKey);
      if (oldestImg != null) {
        SchedulerBinding.instance.addPostFrameCallback((_) => oldestImg.dispose());
      }
    }
  }

  Future<ui.Image?> _decodeBytes(Uint8List bytes) async {
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (_) {
      return null;
    } finally {
      codec?.dispose();
    }
  }

  bool get _canAttemptOnlineNow {
    if (!widget.allowOnlineTiles) return false;
    final until = _offlineBackoffUntil;
    if (until != null && DateTime.now().isBefore(until)) {
      return false;
    }
    return true;
  }

  void _reportOnline(bool online) {
    if (_lastOnlineStatus == online) return;
    _lastOnlineStatus = online;
    widget.onOnlineStatusChanged?.call(online);
  }

  void _ensureVisibleTilesLoaded(List<MapTileCoord> visibleCoords) {
    for (final coord in visibleCoords) {
      if (_decodedImages.containsKey(coord.key)) {
        // Touch LRU cleanly.
        final img = _decodedImages.remove(coord.key)!;
        _decodedImages[coord.key] = img;
        continue;
      }
      if (_loadingKeys.contains(coord.key) || _failedKeys.contains(coord.key)) {
        continue;
      }
      _loadingKeys.add(coord.key);
      unawaited(_loadTileAsync(coord));
    }
  }

  Future<void> _loadTileAsync(MapTileCoord coord) async {
    try {
      // 1. Check pinned/browse cache on disk or memory.
      final localBytes = await widget.tileStore.readCachedTile(coord);
      if (localBytes != null) {
        final decoded = await _decodeBytes(localBytes);
        if (!mounted) {
          decoded?.dispose();
          return;
        }
        if (decoded != null) {
          _storeDecodedImage(coord.key, decoded);
          _ancestorRefs.remove(coord.key);
          setState(() => _paintVersion++);
          return;
        }
      }

      // 2. Fallback immediately to cached lower-zoom ancestor while (optionally) fetching.
      final ancestor = await widget.tileStore.findBestCachedAncestor(coord);
      if (ancestor != null && mounted) {
        if (!_decodedImages.containsKey(ancestor.coord.key)) {
          final ancImg = await _decodeBytes(ancestor.bytes);
          if (!mounted) {
            ancImg?.dispose();
            return;
          }
          if (ancImg != null) {
            _storeDecodedImage(ancestor.coord.key, ancImg);
          }
        }
        if (_decodedImages.containsKey(ancestor.coord.key)) {
          _ancestorRefs[coord.key] = _AncestorRenderRef(
            ancestorKey: ancestor.coord.key,
            subLeft: ancestor.subLeft,
            subTop: ancestor.subTop,
            subSize: ancestor.subSize,
          );
          setState(() => _paintVersion++);
        }
      }

      // 3. Online fetch when permitted & not in backoff cooldown.
      if (!_canAttemptOnlineNow) {
        _failedKeys.add(coord.key);
        return;
      }

      try {
        final remoteBytes = await widget.tileStore.fetchTileOnline(coord);
        if (remoteBytes != null) {
          _reportOnline(true);
          final decoded = await _decodeBytes(remoteBytes);
          if (!mounted) {
            decoded?.dispose();
            return;
          }
          if (decoded != null) {
            _storeDecodedImage(coord.key, decoded);
            _ancestorRefs.remove(coord.key);
            setState(() => _paintVersion++);
            return;
          }
        }
        _failedKeys.add(coord.key);
      } catch (_) {
        _offlineBackoffUntil = DateTime.now().add(const Duration(seconds: 15));
        _reportOnline(false);
        _failedKeys.add(coord.key);
      }
    } finally {
      _loadingKeys.remove(coord.key);
    }
  }

  List<MapTileCoord> _visibleTileCoords(Size size) {
    final z = widget.controller.zoom.floor().clamp(3, 18);
    final zoomScale = math.pow(2.0, widget.controller.zoom - z).toDouble();
    final tileScreenPx = kMapTileSize * zoomScale;

    final centerWorld = latLngToWorldPx(
      widget.controller.centerLat,
      widget.controller.centerLng,
      z.toDouble(),
    );
    final halfWWorld = (size.width * 0.5) / zoomScale;
    final halfHWorld = (size.height * 0.5) / zoomScale;

    final minTileX = ((centerWorld.x - halfWWorld) / kMapTileSize).floor() - 1;
    final maxTileX = ((centerWorld.x + halfWWorld) / kMapTileSize).floor() + 1;
    final minTileY = ((centerWorld.y - halfHWorld) / kMapTileSize).floor() - 1;
    final maxTileY = ((centerWorld.y + halfHWorld) / kMapTileSize).floor() + 1;

    if (tileScreenPx <= 0) return const [];
    final coords = <MapTileCoord>[];
    for (var ty = minTileY; ty <= maxTileY; ty++) {
      if (!isValidTileY(ty, z)) continue;
      for (var tx = minTileX; tx <= maxTileX; tx++) {
        coords.add(MapTileCoord(z, wrapTileX(tx, z), ty));
      }
    }
    return coords;
  }

  MapPoint _localOffsetToMapPoint(Offset localPos, Size size) {
    final centerWorld = latLngToWorldPx(
      widget.controller.centerLat,
      widget.controller.centerLng,
      widget.controller.zoom,
    );
    final wx = centerWorld.x + (localPos.dx - size.width * 0.5);
    final wy = centerWorld.y + (localPos.dy - size.height * 0.5);
    final geo = worldPxToLatLng(wx, wy, widget.controller.zoom);
    return MapPoint(lat: geo.lat, lng: geo.lng);
  }

  ({String label, double widthPx}) _computeScaleBar() {
    final mpp = metersPerPixel(
      widget.controller.centerLat,
      widget.controller.zoom,
    );
    const candidates = <double>[
      20,
      50,
      100,
      200,
      500,
      1000,
      2000,
      5000,
      10000,
      20000,
      50000,
      100000,
      200000,
    ];
    var bestMeters = candidates.first;
    var bestDiff = double.infinity;
    for (final c in candidates) {
      final px = c / mpp;
      final diff = (px - 70.0).abs();
      if (px >= 34.0 && px <= 125.0 && diff < bestDiff) {
        bestDiff = diff;
        bestMeters = c;
      }
    }
    final widthPx = (bestMeters / mpp).clamp(30.0, 120.0).toDouble();
    return (label: formatDistance(bestMeters), widthPx: widthPx);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        _viewportSize = size;
        widget.controller._attachViewport(size);
        final visible = _visibleTileCoords(size);
        _ensureVisibleTilesLoaded(visible);
        final scaleBar = _computeScaleBar();

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (details) {
            _gestureStartZoom = widget.controller.zoom;
            final pt = _localOffsetToMapPoint(details.localFocalPoint, _viewportSize);
            _gestureFocalLatLng = (lat: pt.lat, lng: pt.lng);
          },
          onScaleUpdate: (details) {
            final focal = _gestureFocalLatLng;
            if (focal == null) return;
            final newZoom =
                (_gestureStartZoom + math.log(math.max(details.scale, 0.05)) / math.ln2)
                    .clamp(3.0, 18.0)
                    .toDouble();
            final focalWorld = latLngToWorldPx(focal.lat, focal.lng, newZoom);
            final nextCenterX =
                focalWorld.x - (details.localFocalPoint.dx - _viewportSize.width * 0.5);
            final nextCenterY =
                focalWorld.y - (details.localFocalPoint.dy - _viewportSize.height * 0.5);
            final nextGeo = worldPxToLatLng(nextCenterX, nextCenterY, newZoom);
            widget.controller.setView(nextGeo.lat, nextGeo.lng, newZoom);
          },
          onScaleEnd: (_) {
            _gestureFocalLatLng = null;
          },
          onDoubleTapDown: (details) {
            _doubleTapLocalPos = details.localPosition;
          },
          onDoubleTap: () {
            final targetPt = _localOffsetToMapPoint(_doubleTapLocalPos, _viewportSize);
            widget.controller.flyTo(
              targetPt.lat,
              targetPt.lng,
              zoom: (widget.controller.zoom + 1.2).clamp(3.0, 18.0),
            );
          },
          onTapUp: (details) {
            final pt = _localOffsetToMapPoint(details.localPosition, _viewportSize);
            widget.onTapLatLng?.call(pt);
          },
          onLongPressStart: (details) {
            final pt = _localOffsetToMapPoint(details.localPosition, _viewportSize);
            widget.onLongPressLatLng?.call(pt);
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SlippyMapPainter(
                      version: _paintVersion,
                      centerLat: widget.controller.centerLat,
                      centerLng: widget.controller.centerLng,
                      zoom: widget.controller.zoom,
                      darkMode: widget.darkMode,
                      decodedImages: _decodedImages,
                      ancestorRefs: _ancestorRefs,
                      pins: widget.pins,
                      activeRoute: widget.activeRoute,
                      navSnapshot: widget.navSnapshot,
                      highlightedStepIndex: widget.highlightedStepIndex,
                      originDraft: widget.originDraft,
                      destinationDraft: widget.destinationDraft,
                      waypointsDraft: widget.waypointsDraft,
                      pickedPoint: widget.pickedPoint,
                      userLocation: widget.userLocation,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 8,
                bottom: 8,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: (widget.darkMode
                              ? const Color(0xFF0A0B0E)
                              : Colors.white)
                          .withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: widget.darkMode
                            ? const Color(0xFF262A36)
                            : const Color(0xFFCBD5E1),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              scaleBar.label,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w600,
                                color: widget.darkMode
                                    ? const Color(0xFFF3F4F6)
                                    : const Color(0xFF111318),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Container(
                              width: scaleBar.widthPx,
                              height: 3,
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    width: 1.5,
                                    color: widget.darkMode
                                        ? const Color(0xFF9499A8)
                                        : const Color(0xFF334155),
                                  ),
                                  right: BorderSide(
                                    width: 1.5,
                                    color: widget.darkMode
                                        ? const Color(0xFF9499A8)
                                        : const Color(0xFF334155),
                                  ),
                                  bottom: BorderSide(
                                    width: 1.5,
                                    color: widget.darkMode
                                        ? const Color(0xFF9499A8)
                                        : const Color(0xFF334155),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '© OSM',
                          style: TextStyle(
                            fontSize: 9,
                            color: widget.darkMode
                                ? const Color(0xFF9499A8)
                                : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SlippyMapPainter extends CustomPainter {
  _SlippyMapPainter({
    required this.version,
    required this.centerLat,
    required this.centerLng,
    required this.zoom,
    required this.darkMode,
    required this.decodedImages,
    required this.ancestorRefs,
    required this.pins,
    required this.activeRoute,
    required this.navSnapshot,
    required this.highlightedStepIndex,
    required this.originDraft,
    required this.destinationDraft,
    required this.waypointsDraft,
    required this.pickedPoint,
    required this.userLocation,
  });

  final int version;
  final double centerLat;
  final double centerLng;
  final double zoom;
  final bool darkMode;
  final Map<String, ui.Image> decodedImages;
  final Map<String, _AncestorRenderRef> ancestorRefs;
  final List<MapPin> pins;
  final OfflineMapRoute? activeRoute;
  final RouteNavSnapshot? navSnapshot;
  final int? highlightedStepIndex;
  final MapPoint? originDraft;
  final MapPoint? destinationDraft;
  final List<MapPoint> waypointsDraft;
  final MapPoint? pickedPoint;
  final ({double lat, double lng, double accuracy, double? bearing})? userLocation;

  // Exact invert + W3C hue-rotate(180°) + obsidian dark contrast adjustment.
  static const ColorFilter _obsidianTileFilter = ColorFilter.matrix(<double>[
     0.517, -1.287, -0.130, 0, 242,
    -0.383, -0.387, -0.130, 0, 242,
    -0.383, -1.287,  0.776, 0, 248,
     0,      0,      0,     1,   0,
  ]);

  @override
  void paint(Canvas canvas, Size size) {
    final bgColor = darkMode ? const Color(0xFF0B0B0D) : const Color(0xFFEAEEF3);
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);

    _drawFallbackGrid(canvas, size);
    _drawTiles(canvas, size);
    _drawRoute(canvas, size);
    _drawPins(canvas, size);
    _drawDraftAndEndpointMarkers(canvas, size);
    _drawPickedMarker(canvas, size);
    _drawUserLocation(canvas, size);
  }

  void _drawFallbackGrid(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = darkMode
          ? const Color(0xFF171A23)
          : const Color(0xFFD5DCE6)
      ..strokeWidth = 1.0;

    final z = zoom.floor().clamp(3, 18);
    final zoomScale = math.pow(2.0, zoom - z).toDouble();
    final tilePx = kMapTileSize * zoomScale;
    final centerWorld = latLngToWorldPx(centerLat, centerLng, z.toDouble());
    final offsetX = ((size.width * 0.5) - centerWorld.x * zoomScale) % tilePx;
    final offsetY = ((size.height * 0.5) - centerWorld.y * zoomScale) % tilePx;

    for (var x = offsetX - tilePx; x < size.width + tilePx; x += tilePx / 2) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var y = offsetY - tilePx; y < size.height + tilePx; y += tilePx / 2) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  void _drawTiles(Canvas canvas, Size size) {
    final z = zoom.floor().clamp(3, 18);
    final zoomScale = math.pow(2.0, zoom - z).toDouble();
    final tileScreenSize = kMapTileSize * zoomScale;
    final centerWorld = latLngToWorldPx(centerLat, centerLng, z.toDouble());
    final originScreenX = size.width * 0.5 - centerWorld.x * zoomScale;
    final originScreenY = size.height * 0.5 - centerWorld.y * zoomScale;

    final minTileX = (((centerWorld.x * zoomScale) - size.width * 0.5) / tileScreenSize).floor() - 1;
    final maxTileX = (((centerWorld.x * zoomScale) + size.width * 0.5) / tileScreenSize).floor() + 1;
    final minTileY = (((centerWorld.y * zoomScale) - size.height * 0.5) / tileScreenSize).floor() - 1;
    final maxTileY = (((centerWorld.y * zoomScale) + size.height * 0.5) / tileScreenSize).floor() + 1;

    final tilePaint = Paint()..filterQuality = FilterQuality.medium;
    if (darkMode) {
      tilePaint.colorFilter = _obsidianTileFilter;
    }

    for (var ty = minTileY; ty <= maxTileY; ty++) {
      if (!isValidTileY(ty, z)) continue;
      for (var tx = minTileX; tx <= maxTileX; tx++) {
        final coord = MapTileCoord(z, wrapTileX(tx, z), ty);
        // Slightly expand dst by 0.5px to prevent hairline seams at fractional zoom.
        final dstRect = Rect.fromLTWH(
          originScreenX + tx * tileScreenSize,
          originScreenY + ty * tileScreenSize,
          tileScreenSize + 0.5,
          tileScreenSize + 0.5,
        );

        final directImg = decodedImages[coord.key];
        if (directImg != null) {
          final srcRect = Rect.fromLTWH(
            0,
            0,
            directImg.width.toDouble(),
            directImg.height.toDouble(),
          );
          canvas.drawImageRect(directImg, srcRect, dstRect, tilePaint);
          continue;
        }

        final ancRef = ancestorRefs[coord.key];
        if (ancRef != null) {
          final ancImg = decodedImages[ancRef.ancestorKey];
          if (ancImg != null) {
            final srcRect = Rect.fromLTWH(
              ancRef.subLeft * ancImg.width,
              ancRef.subTop * ancImg.height,
              ancRef.subSize * ancImg.width,
              ancRef.subSize * ancImg.height,
            );
            canvas.drawImageRect(ancImg, srcRect, dstRect, tilePaint);
          }
        }
      }
    }
  }

  Offset _toScreen(double lat, double lng, Size size, ({double x, double y}) centerWorld) {
    final pt = latLngToWorldPx(lat, lng, zoom);
    return Offset(
      size.width * 0.5 + (pt.x - centerWorld.x),
      size.height * 0.5 + (pt.y - centerWorld.y),
    );
  }

  void _drawRoute(Canvas canvas, Size size) {
    final route = activeRoute;
    if (route == null || route.geometry.length < 2) return;

    final centerWorld = latLngToWorldPx(centerLat, centerLng, zoom);
    final screenPts = route.geometry
        .map((pt) => _toScreen(pt.lat, pt.lng, size, centerWorld))
        .toList();

    final splitIdx = navSnapshot?.closestVertexIndex.clamp(0, screenPts.length - 1) ?? 0;

    final casingPaint = Paint()
      ..color = darkMode ? const Color(0xFF0A0B0E) : const Color(0xFFFFFFFF)
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final fullPath = Path()..moveTo(screenPts.first.dx, screenPts.first.dy);
    for (var i = 1; i < screenPts.length; i++) {
      fullPath.lineTo(screenPts[i].dx, screenPts[i].dy);
    }
    canvas.drawPath(fullPath, casingPaint);

    if (splitIdx > 0 && navSnapshot != null) {
      final donePath = Path()..moveTo(screenPts.first.dx, screenPts.first.dy);
      for (var i = 1; i <= splitIdx; i++) {
        donePath.lineTo(screenPts[i].dx, screenPts[i].dy);
      }
      final donePaint = Paint()
        ..color = darkMode ? const Color(0xFF4B5563) : const Color(0xFF94A3B8)
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      canvas.drawPath(donePath, donePaint);
    }

    final remainingPath = Path()
      ..moveTo(screenPts[splitIdx].dx, screenPts[splitIdx].dy);
    for (var i = splitIdx + 1; i < screenPts.length; i++) {
      remainingPath.lineTo(screenPts[i].dx, screenPts[i].dy);
    }
    final remainingPaint = Paint()
      ..color = const Color(0xFF34D399)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(remainingPath, remainingPaint);

    // Subtle directional chevrons every ~68px along screen polyline.
    final chevronPaint = Paint()
      ..color = const Color(0xFF064E3B)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    var accumPx = 0.0;
    for (var i = math.max(1, splitIdx + 1); i < screenPts.length; i++) {
      final p0 = screenPts[i - 1];
      final p1 = screenPts[i];
      final delta = p1 - p0;
      final segPx = delta.distance;
      if (segPx < 1.0) continue;
      accumPx += segPx;
      if (accumPx >= 68.0) {
        accumPx = 0.0;
        final angle = math.atan2(delta.dy, delta.dx);
        final mid = Offset((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
        const wing = 4.2;
        final backAngle1 = angle + math.pi - 0.6;
        final backAngle2 = angle + math.pi + 0.6;
        canvas.drawLine(
          mid,
          mid + Offset(math.cos(backAngle1) * wing, math.sin(backAngle1) * wing),
          chevronPaint,
        );
        canvas.drawLine(
          mid,
          mid + Offset(math.cos(backAngle2) * wing, math.sin(backAngle2) * wing),
          chevronPaint,
        );
      }
    }

    // Highlighted step or upcoming GPS step ring.
    final stepHighlight = highlightedStepIndex ?? navSnapshot?.nextStepIndex;
    if (stepHighlight != null &&
        stepHighlight >= 0 &&
        stepHighlight < route.steps.length) {
      final st = route.steps[stepHighlight];
      final pos = _toScreen(st.lat, st.lng, size, centerWorld);
      canvas.drawCircle(
        pos,
        10,
        Paint()..color = const Color(0xFFFBBF24).withValues(alpha: 0.25),
      );
      canvas.drawCircle(
        pos,
        6,
        Paint()
          ..color = const Color(0xFFFBBF24)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        pos,
        6,
        Paint()
          ..color = const Color(0xFF0A0B0E)
          ..strokeWidth = 1.8
          ..style = PaintingStyle.stroke,
      );
    }
  }

  void _drawPins(Canvas canvas, Size size) {
    if (pins.isEmpty) return;
    final centerWorld = latLngToWorldPx(centerLat, centerLng, zoom);
    final fill = Paint()
      ..color = darkMode ? const Color(0xFFF3F4F6) : const Color(0xFF1E293B);
    final stroke = Paint()
      ..color = darkMode ? const Color(0xFF0A0B0E) : Colors.white
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    for (final pin in pins) {
      final pos = _toScreen(pin.lat, pin.lng, size, centerWorld);
      if (pos.dx < -30 ||
          pos.dx > size.width + 30 ||
          pos.dy < -30 ||
          pos.dy > size.height + 30) {
        continue;
      }
      canvas.drawCircle(pos, 5.5, fill);
      canvas.drawCircle(pos, 5.5, stroke);

      if (zoom >= 11.5) {
        _drawLabelTag(canvas, pin.label, pos + const Offset(8, -10));
      }
    }
  }

  void _drawDraftAndEndpointMarkers(Canvas canvas, Size size) {
    final centerWorld = latLngToWorldPx(centerLat, centerLng, zoom);
    final route = activeRoute;
    final origin = route?.origin ?? originDraft;
    final dest = route?.destination ?? destinationDraft;
    final wps = route?.waypoints ?? waypointsDraft;

    for (var i = 0; i < wps.length; i++) {
      final pos = _toScreen(wps[i].lat, wps[i].lng, size, centerWorld);
      _drawBadgeMarker(
        canvas,
        pos,
        '${i + 1}',
        const Color(0xFFFBBF24),
        const Color(0xFF111318),
      );
    }
    if (origin != null) {
      final pos = _toScreen(origin.lat, origin.lng, size, centerWorld);
      _drawBadgeMarker(
        canvas,
        pos,
        'A',
        const Color(0xFF34D399),
        const Color(0xFF06281E),
      );
    }
    if (dest != null) {
      final pos = _toScreen(dest.lat, dest.lng, size, centerWorld);
      _drawBadgeMarker(
        canvas,
        pos,
        'B',
        const Color(0xFF6384FF),
        Colors.white,
      );
    }
  }

  void _drawPickedMarker(Canvas canvas, Size size) {
    final picked = pickedPoint;
    if (picked == null) return;
    final centerWorld = latLngToWorldPx(centerLat, centerLng, zoom);
    final pos = _toScreen(picked.lat, picked.lng, size, centerWorld);
    canvas.drawCircle(
      pos,
      11,
      Paint()..color = const Color(0xFF34D399).withValues(alpha: 0.28),
    );
    canvas.drawCircle(pos, 6.5, Paint()..color = const Color(0xFF34D399));
    canvas.drawCircle(
      pos,
      6.5,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke,
    );
  }

  void _drawUserLocation(Canvas canvas, Size size) {
    final loc = userLocation;
    if (loc == null) return;
    final centerWorld = latLngToWorldPx(centerLat, centerLng, zoom);
    final pos = _toScreen(loc.lat, loc.lng, size, centerWorld);

    final mpp = metersPerPixel(loc.lat, zoom);
    final accRadius = (loc.accuracy / math.max(mpp, 0.05)).clamp(10.0, 56.0).toDouble();

    canvas.drawCircle(
      pos,
      accRadius,
      Paint()..color = const Color(0xFF60A5FA).withValues(alpha: 0.16),
    );
    canvas.drawCircle(
      pos,
      accRadius,
      Paint()
        ..color = const Color(0xFF60A5FA).withValues(alpha: 0.45)
        ..strokeWidth = 1.0
        ..style = PaintingStyle.stroke,
    );

    if (loc.bearing != null) {
      final rad = (loc.bearing! - 90.0) * math.pi / 180.0;
      final tip = pos + Offset(math.cos(rad) * 14, math.sin(rad) * 14);
      canvas.drawLine(
        pos,
        tip,
        Paint()
          ..color = const Color(0xFF60A5FA)
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round,
      );
    }

    canvas.drawCircle(pos, 7.0, Paint()..color = const Color(0xFF3B82F6));
    canvas.drawCircle(
      pos,
      7.0,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke,
    );
  }

  void _drawBadgeMarker(
    Canvas canvas,
    Offset pos,
    String text,
    Color bgColor,
    Color fgColor,
  ) {
    canvas.drawCircle(pos, 10.5, Paint()..color = bgColor);
    canvas.drawCircle(
      pos,
      10.5,
      Paint()
        ..color = const Color(0xFF0A0B0E)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: fgColor,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos - Offset(tp.width * 0.5, tp.height * 0.5));
  }

  void _drawLabelTag(Canvas canvas, String text, Offset topLeft) {
    final trimmed = text.length > 22 ? '${text.substring(0, 21)}…' : text;
    final tp = TextPainter(
      text: TextSpan(
        text: trimmed,
        style: TextStyle(
          color: darkMode ? const Color(0xFFF3F4F6) : const Color(0xFF111318),
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 130);
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(topLeft.dx - 4, topLeft.dy - 2, tp.width + 8, tp.height + 4),
      const Radius.circular(4),
    );
    canvas.drawRRect(
      rect,
      Paint()
        ..color = (darkMode ? const Color(0xFF12141A) : Colors.white)
            .withValues(alpha: 0.86),
    );
    tp.paint(canvas, topLeft);
  }

  @override
  bool shouldRepaint(covariant _SlippyMapPainter oldDelegate) =>
      oldDelegate.version != version ||
      oldDelegate.centerLat != centerLat ||
      oldDelegate.centerLng != centerLng ||
      oldDelegate.zoom != zoom ||
      oldDelegate.darkMode != darkMode ||
      oldDelegate.pins != pins ||
      oldDelegate.activeRoute != activeRoute ||
      oldDelegate.navSnapshot != navSnapshot ||
      oldDelegate.highlightedStepIndex != highlightedStepIndex ||
      oldDelegate.originDraft != originDraft ||
      oldDelegate.destinationDraft != destinationDraft ||
      oldDelegate.waypointsDraft != waypointsDraft ||
      oldDelegate.pickedPoint != pickedPoint ||
      oldDelegate.userLocation != userLocation;
}
