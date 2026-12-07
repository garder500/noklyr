import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/services/map/map_math.dart';
import 'package:noklyr/data/services/map/map_routing_service.dart';
import 'package:noklyr/data/services/map/offline_map_tile_store.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/core/widgets/noklyr_primitives.dart';
import 'package:noklyr/ui/features/minitools/widgets/offline_slippy_map.dart';

enum _MiniMapTab { offlineRoutes, planner, pins }

/// Native Obsidian Mini-Map powered by OpenStreetMap with local tile caching,
/// OSRM turn-by-turn routing, and 100% offline saved routes.
class MiniMapView extends StatefulWidget {
  const MiniMapView({
    super.key,
    required this.mlKit,
    required this.repository,
    this.tileStore,
    this.routingService,
    this.allowOnlineTiles = true,
  });

  final MlKitToolsService mlKit;
  final DynamicToolsRepository repository;
  final OfflineMapTileStore? tileStore;
  final MapRoutingService? routingService;
  final bool allowOnlineTiles;

  @override
  State<MiniMapView> createState() => _MiniMapViewState();
}

class _MiniMapViewState extends State<MiniMapView> {
  final _searchCtrl = TextEditingController();
  final _mapCtrl = OfflineMapController();

  late final OfflineMapTileStore _tileStore;
  late final bool _ownsTileStore;
  late final MapRoutingService _routingService;
  late final bool _ownsRoutingService;

  _MiniMapTab _tab = _MiniMapTab.offlineRoutes;
  bool _darkMap = true;
  late bool _online;

  List<MapPin> _pins = const [];
  List<OfflineMapRoute> _savedRoutes = const [];
  List<MapPoint> _searchResults = const [];

  ({double lat, double lng, double accuracy, double? bearing})? _userLocation;
  MapPoint? _pickedPoint;

  // Route planner state.
  MapRouteProfile _profile = MapRouteProfile.driving;
  MapPoint? _originDraft;
  MapPoint? _destinationDraft;
  List<MapPoint> _waypointsDraft = const [];
  OfflineMapRoute? _activeRoute;
  int? _highlightedStepIndex;

  // Async flags & offline tile download state.
  bool _locating = false;
  bool _searching = false;
  bool _computingRoute = false;
  String? _downloadingRouteId;
  bool _downloadCancelled = false;
  int _dlDone = 0;
  int _dlTotal = 0;
  int _dlBytes = 0;
  String? _error;

  // Live GPS tracking & guidance state.
  bool _trackingGps = false;
  bool _followGps = true;
  bool _voiceGuidance = false;
  Timer? _gpsTimer;
  RouteNavSnapshot? _navSnapshot;
  int _lastSpokenStepIndex = -1;

  @override
  void initState() {
    super.initState();
    _ownsTileStore = widget.tileStore == null;
    _tileStore = widget.tileStore ?? OfflineMapTileStore();
    _ownsRoutingService = widget.routingService == null;
    _routingService = widget.routingService ?? MapRoutingService();
    _online = widget.allowOnlineTiles;
    _loadInitialData();
  }

  @override
  void dispose() {
    _gpsTimer?.cancel();
    _searchCtrl.dispose();
    _mapCtrl.dispose();
    if (_ownsTileStore) {
      _tileStore.dispose();
    }
    if (_ownsRoutingService) {
      _routingService.dispose();
    }
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final results = await Future.wait([
      widget.repository.listPins(),
      widget.repository.listOfflineRoutes(),
    ]);
    if (!mounted) return;
    setState(() {
      _pins = results[0] as List<MapPin>;
      _savedRoutes = results[1] as List<OfflineMapRoute>;
    });
  }

  Future<void> _refreshSavedRoutes() async {
    final routes = await widget.repository.listOfflineRoutes();
    if (!mounted) return;
    OfflineMapRoute? updatedActive;
    if (_activeRoute != null && _activeRoute!.id.isNotEmpty) {
      for (final r in routes) {
        if (r.id == _activeRoute!.id) {
          updatedActive = r;
          break;
        }
      }
    }
    setState(() {
      _savedRoutes = routes;
      if (updatedActive != null) {
        _activeRoute = updatedActive;
      }
    });
  }

  Future<void> _refreshPins() async {
    final pins = await widget.repository.listPins();
    if (!mounted) return;
    setState(() => _pins = pins);
  }

  Future<void> _locateOnce({bool centerMap = true}) async {
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      final loc = await widget.mlKit.getLocation(fresh: false);
      if (!mounted) return;
      final fix = (
        lat: loc.lat,
        lng: loc.lng,
        accuracy: loc.accuracy,
        bearing: loc.bearing,
      );
      setState(() {
        _userLocation = fix;
        _updateNavSnapshotLocked();
      });
      if (centerMap) {
        _mapCtrl.flyTo(loc.lat, loc.lng, zoom: 14.5);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _toggleGpsTracking() async {
    if (_trackingGps) {
      _gpsTimer?.cancel();
      _gpsTimer = null;
      setState(() {
        _trackingGps = false;
        _lastSpokenStepIndex = -1;
      });
      return;
    }
    setState(() {
      _trackingGps = true;
      _followGps = true;
      _lastSpokenStepIndex = -1;
      _error = null;
    });
    await _pollGpsFix();
    if (!mounted || !_trackingGps) return;
    _gpsTimer?.cancel();
    _gpsTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_pollGpsFix()),
    );
  }

  Future<void> _pollGpsFix() async {
    if (!_trackingGps) return;
    try {
      final loc = await widget.mlKit.getLocation(fresh: true);
      if (!mounted || !_trackingGps) return;
      setState(() {
        _userLocation = (
          lat: loc.lat,
          lng: loc.lng,
          accuracy: loc.accuracy,
          bearing: loc.bearing,
        );
        _updateNavSnapshotLocked();
      });
      if (_followGps) {
        _mapCtrl.flyTo(
          loc.lat,
          loc.lng,
          zoom: _mapCtrl.zoom < 14.0 ? 15.0 : _mapCtrl.zoom,
        );
      }
      _maybeSpeakNextTurn();
    } catch (e) {
      if (mounted && _userLocation == null) {
        setState(() => _error = e.toString());
      }
    }
  }

  void _updateNavSnapshotLocked() {
    final route = _activeRoute;
    final loc = _userLocation;
    if (route == null || loc == null) {
      _navSnapshot = null;
      return;
    }
    _navSnapshot = computeRouteProgress(
      userLat: loc.lat,
      userLng: loc.lng,
      geometry: route.geometry,
      steps: route.steps,
    );
  }

  void _maybeSpeakNextTurn() {
    final route = _activeRoute;
    final snap = _navSnapshot;
    if (!_trackingGps || !_voiceGuidance || route == null || snap == null) {
      return;
    }
    if (snap.nextStepIndex == _lastSpokenStepIndex) return;
    if (snap.nextStepIndex < 0 || snap.nextStepIndex >= route.steps.length) {
      return;
    }
    if (snap.distanceToNextStepMeters > 90.0) return;

    _lastSpokenStepIndex = snap.nextStepIndex;
    final step = route.steps[snap.nextStepIndex];
    final dist = snap.distanceToNextStepMeters.round();
    final phrase = dist > 15
        ? context.tr(
            'Dans $dist mètres, ${step.instruction}',
            'In $dist meters, ${step.instruction}',
          )
        : step.instruction;
    unawaited(widget.mlKit.speak(phrase, locale: context.speechLocale));
  }

  Future<void> _searchPlace() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final results = await _routingService.searchPlaces(q, limit: 5);
      if (!mounted) return;
      if (results.isEmpty) {
        setState(() {
          _searchResults = const [];
          _error = context.tr(
            'Aucun lieu trouvé pour "$q"',
            'No place found for "$q"',
          );
        });
        return;
      }
      final first = results.first;
      setState(() {
        _searchResults = results;
        _pickedPoint = first;
      });
      _mapCtrl.flyTo(first.lat, first.lng, zoom: 14.0);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _savePickedPin() async {
    final picked = _pickedPoint;
    if (picked == null) return;
    final defaultName = (picked.label != null && picked.label!.trim().isNotEmpty)
        ? picked.label!.trim()
        : (_searchCtrl.text.trim().isNotEmpty
              ? _searchCtrl.text.trim()
              : 'Pin ${_pins.length + 1}');
    final labelCtrl = TextEditingController(text: defaultName);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('Enregistrer un pin', 'Save pin')),
        content: TextField(
          controller: labelCtrl,
          decoration: InputDecoration(
            labelText: ctx.tr('Nom', 'Name'),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.actionSave),
          ),
        ],
      ),
    );
    if (saved == true && labelCtrl.text.trim().isNotEmpty) {
      await widget.repository.addPin(
        label: labelCtrl.text.trim(),
        lat: picked.lat,
        lng: picked.lng,
      );
      await _refreshPins();
    }
    labelCtrl.dispose();
  }

  Future<void> _computeRoute() async {
    final origin = _originDraft;
    final dest = _destinationDraft;
    if (origin == null || dest == null) {
      setState(() {
        _error = context.tr(
          "Sélectionnez un point de départ et un point d'arrivée.",
          'Select a starting point and a destination.',
        );
      });
      return;
    }

    setState(() {
      _computingRoute = true;
      _error = null;
      _highlightedStepIndex = null;
    });

    try {
      final points = <MapPoint>[origin, ..._waypointsDraft, dest];
      final route = await _routingService.computeRoute(
        points: points,
        profile: _profile,
      );
      if (!mounted) return;
      setState(() {
        _activeRoute = route;
        _updateNavSnapshotLocked();
      });
      _fitRoute(route);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _computingRoute = false);
    }
  }

  void _fitRoute(OfflineMapRoute route) {
    final b = route.bounds;
    _mapCtrl.fitBounds(b.minLat, b.maxLat, b.minLng, b.maxLng);
  }

  Future<void> _saveActiveRouteOffline() async {
    final route = _activeRoute;
    if (route == null) return;
    final nameCtrl = TextEditingController(text: route.name);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('Sauvegarder hors ligne', 'Save offline')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: ctx.tr("Nom de l'itinéraire", 'Route name'),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              ctx.tr(
                'Le tracé, les étapes et les tuiles de carte le long du trajet '
                'seront téléchargés pour un accès 100 % hors ligne.',
                'The path, turn-by-turn steps and map tiles along the route '
                'will be downloaded for 100% offline access.',
              ),
              style: NoklyrTheme.monoStyle(ctx, fontSize: 10.5),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.tr('Sauvegarder', 'Save')),
          ),
        ],
      ),
    );
    final chosenName = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (confirmed != true) return;

    final saved = await widget.repository.saveOfflineRoute(
      route.copyWith(
        name: chosenName.isNotEmpty ? chosenName : route.name,
      ),
    );
    if (!mounted) return;
    setState(() {
      _activeRoute = saved;
      _tab = _MiniMapTab.offlineRoutes;
    });
    await _refreshSavedRoutes();
    await _downloadTilesForRoute(saved);
  }

  Future<void> _downloadTilesForRoute(OfflineMapRoute route) async {
    if (_downloadingRouteId != null) return;
    final keyPoints = <MapPoint>[
      route.origin,
      ...route.waypoints,
      route.destination,
    ];
    final planned = planCorridorTiles(
      route.geometry,
      keyPoints: keyPoints,
      maxTiles: 120,
    );
    setState(() {
      _downloadingRouteId = route.id;
      _downloadCancelled = false;
      _dlDone = 0;
      _dlTotal = planned.length;
      _dlBytes = 0;
      _error = null;
    });

    try {
      final result = await _tileStore.downloadCorridor(
        planned,
        onProgress: (done, total, bytes) {
          if (!mounted) return;
          setState(() {
            _dlDone = done;
            _dlTotal = total;
            _dlBytes = bytes;
          });
        },
        isCancelled: () => _downloadCancelled || !mounted,
      );

      final status = result.cachedKeys.isEmpty
          ? 'none'
          : (result.complete ? 'ready' : 'partial');

      await widget.repository.updateOfflineRouteTiles(
        route.id,
        tileKeys: result.cachedKeys,
        tileBytes: result.totalBytes,
        tileStatus: status,
      );
      await _refreshSavedRoutes();

      if (mounted && result.failedCount > 0 && !result.cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                '${result.cachedKeys.length}/${planned.length} tuiles téléchargées '
                '(${result.failedCount} en échec).',
                '${result.cachedKeys.length}/${planned.length} tiles downloaded '
                '(${result.failedCount} failed).',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _downloadingRouteId = null;
        });
      }
    }
  }

  void _loadSavedRoute(OfflineMapRoute route) {
    setState(() {
      _activeRoute = route;
      _originDraft = route.origin;
      _destinationDraft = route.destination;
      _waypointsDraft = List<MapPoint>.from(route.waypoints);
      _profile = route.profile;
      _highlightedStepIndex = null;
      _lastSpokenStepIndex = -1;
      _followGps = false;
      _updateNavSnapshotLocked();
    });
    _fitRoute(route);
  }

  Future<void> _renameRoute(OfflineMapRoute route) async {
    final ctrl = TextEditingController(text: route.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr("Renommer l'itinéraire", 'Rename route')),
        content: TextField(
          controller: ctrl,
          decoration: InputDecoration(labelText: ctx.tr('Nom', 'Name')),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.actionConfirm),
          ),
        ],
      ),
    );
    final nextName = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true && nextName.isNotEmpty) {
      await widget.repository.updateOfflineRouteName(route.id, nextName);
      await _refreshSavedRoutes();
    }
  }

  Future<void> _deleteRoute(OfflineMapRoute route) async {
    await widget.repository.deleteOfflineRoute(route.id);
    final remainingKeys = await widget.repository.listAllReferencedTileKeys();
    await _tileStore.pruneUnreferencedPinnedTiles(remainingKeys);
    if (!mounted) return;
    if (_activeRoute?.id == route.id) {
      setState(() {
        _activeRoute = null;
        _navSnapshot = null;
      });
    }
    await _refreshSavedRoutes();
  }

  Future<void> _importGpx() async {
    try {
      final result = await FilePicker.pickFiles();
      if (result.isEmpty) return;
      final file = result.first;
      final rawBytes = await file.readAsBytes();
      final xmlContent = utf8.decode(rawBytes, allowMalformed: true);

      final fallbackName = file.name.replaceFirst(RegExp(r'\.gpx$', caseSensitive: false), '');
      final parsed = MapRoutingService.parseGpx(
        xmlContent,
        fallbackName: fallbackName,
      );
      final saved = await widget.repository.saveOfflineRoute(parsed);
      if (!mounted) return;
      _loadSavedRoute(saved);
      setState(() => _tab = _MiniMapTab.offlineRoutes);
      await _refreshSavedRoutes();
      await _downloadTilesForRoute(saved);
    } catch (e) {
      if (mounted) setState(() => _error = 'Import GPX : $e');
    }
  }

  Future<void> _clearBrowseCache() async {
    final freed = await _tileStore.clearBrowseCache();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            'Cache de navigation vidé (${formatBytes(freed)} libérés).',
            'Browse cache cleared (${formatBytes(freed)} freed).',
          ),
        ),
      ),
    );
  }

  Future<void> _pickEndpointSheet({
    required String title,
    required ValueChanged<MapPoint> onSelected,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(14),
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            ListTile(
              dense: true,
              leading: const Icon(Icons.my_location, size: 18),
              title: Text(ctx.tr('Ma position GPS', 'My GPS location')),
              subtitle: Text(
                _userLocation != null
                    ? '${_userLocation!.lat.toStringAsFixed(4)}, ${_userLocation!.lng.toStringAsFixed(4)}'
                    : ctx.tr(
                        'Obtenir la position actuelle',
                        'Get current location',
                      ),
                style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
              ),
              onTap: () async {
                final myPosLabel = ctx.tr('Ma position', 'My location');
                Navigator.of(ctx).pop();
                if (_userLocation == null) {
                  await _locateOnce(centerMap: false);
                }
                if (_userLocation != null) {
                  onSelected(
                    MapPoint(
                      lat: _userLocation!.lat,
                      lng: _userLocation!.lng,
                      label: myPosLabel,
                    ),
                  );
                }
              },
            ),
            if (_pickedPoint != null)
              ListTile(
                dense: true,
                leading: const Icon(Icons.place_outlined, size: 18),
                title: Text(
                  ctx.tr(
                    'Point sélectionné sur la carte',
                    'Selected map point',
                  ),
                ),
                subtitle: Text(
                  _pickedPoint!.label ??
                      '${_pickedPoint!.lat.toStringAsFixed(4)}, ${_pickedPoint!.lng.toStringAsFixed(4)}',
                  style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  onSelected(
                    MapPoint(
                      lat: _pickedPoint!.lat,
                      lng: _pickedPoint!.lng,
                      label: _pickedPoint!.label ??
                          ctx.tr('Point carte', 'Map point'),
                    ),
                  );
                },
              ),
            if (_pins.isNotEmpty) ...[
              const SizedBox(height: 6),
              NoklyrSectionHeader(
                title: ctx.tr('Pins enregistrés', 'Saved pins'),
              ),
              for (final pin in _pins)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.push_pin_outlined, size: 18),
                  title: Text(pin.label),
                  subtitle: Text(
                    '${pin.lat.toStringAsFixed(4)}, ${pin.lng.toStringAsFixed(4)}',
                    style: NoklyrTheme.monoStyle(ctx, fontSize: 10),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    onSelected(
                      MapPoint(lat: pin.lat, lng: pin.lng, label: pin.label),
                    );
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  IconData _profileIcon(MapRouteProfile p) => switch (p) {
    MapRouteProfile.driving => Icons.directions_car_outlined,
    MapRouteProfile.walking => Icons.directions_walk_outlined,
    MapRouteProfile.cycling => Icons.directions_bike_outlined,
  };

  IconData _stepIcon(MapRouteStep step) {
    final t = step.maneuverType.toLowerCase();
    final m = (step.maneuverModifier ?? '').toLowerCase();
    if (t == 'depart') return Icons.trip_origin;
    if (t == 'arrive') return Icons.flag_outlined;
    if (t.contains('roundabout') || t.contains('rotary')) {
      return Icons.roundabout_right;
    }
    if (m.contains('uturn')) return Icons.u_turn_left;
    if (m.contains('left')) return Icons.turn_left;
    if (m.contains('right')) return Icons.turn_right;
    return Icons.straight;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mini-Map'),
        actions: [
          IconButton(
            tooltip: _trackingGps
                ? context.tr('Arrêter le suivi GPS', 'Stop GPS tracking')
                : context.tr('Démarrer le suivi GPS', 'Start GPS tracking'),
            onPressed: _toggleGpsTracking,
            icon: Icon(
              _trackingGps ? Icons.navigation : Icons.navigation_outlined,
              size: 20,
              color: _trackingGps ? sem.success : null,
            ),
          ),
          IconButton(
            tooltip: context.tr('Ma position', 'My location'),
            onPressed: _locating ? null : () => _locateOnce(centerMap: true),
            icon: _locating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location, size: 20),
          ),
          PopupMenuButton<String>(
            onSelected: (action) {
              if (action == 'import_gpx') {
                _importGpx();
              } else if (action == 'clear_browse') {
                _clearBrowseCache();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'import_gpx',
                child: Text(
                  context.tr('Importer un fichier .gpx', 'Import .gpx file'),
                ),
              ),
              PopupMenuItem(
                value: 'clear_browse',
                child: Text(
                  context.tr(
                    'Vider le cache de navigation',
                    'Clear navigation cache',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            // Search bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _searchPlace(),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: context.tr(
                          'Rechercher un lieu, une adresse…',
                          'Search a place, address…',
                        ),
                        prefixIcon: const Icon(Icons.search, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _searching ? null : _searchPlace,
                    child: Text(_searching ? '…' : 'Go'),
                  ),
                ],
              ),
            ),

            if (_searchResults.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: SizedBox(
                  height: 34,
                  child: Row(
                    children: [
                      Expanded(
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _searchResults.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 6),
                          itemBuilder: (_, i) {
                            final pt = _searchResults[i];
                            final selected = _pickedPoint == pt;
                            return ActionChip(
                              label: Text(
                                pt.label ??
                                    context.tr('Lieu ${i + 1}', 'Place ${i + 1}'),
                                style: const TextStyle(fontSize: 11),
                              ),
                              backgroundColor: selected ? sem.accentMuted : null,
                              onPressed: () {
                                setState(() {
                                  _pickedPoint = pt;
                                  _followGps = false;
                                });
                                _mapCtrl.flyTo(pt.lat, pt.lng, zoom: 14.5);
                              },
                            );
                          },
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        tooltip: context.tr(
                          'Fermer les résultats',
                          'Close results',
                        ),
                        onPressed: () => setState(() => _searchResults = const []),
                      ),
                    ],
                  ),
                ),
              ),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: NoklyrErrorBanner(
                  message: _error!,
                  onDismiss: () => setState(() => _error = null),
                ),
              ),

            // Interactive Native Offline Slippy Map
            Expanded(
              flex: 5,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: cs.outline),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: OfflineSlippyMap(
                            controller: _mapCtrl,
                            tileStore: _tileStore,
                            darkMode: _darkMap,
                            allowOnlineTiles: widget.allowOnlineTiles,
                            pins: _pins,
                            activeRoute: _activeRoute,
                            navSnapshot: _navSnapshot,
                            highlightedStepIndex: _highlightedStepIndex,
                            originDraft: _originDraft,
                            destinationDraft: _destinationDraft,
                            waypointsDraft: _waypointsDraft,
                            pickedPoint: _pickedPoint,
                            userLocation: _userLocation,
                            onTapLatLng: (pt) {
                              setState(() {
                                _pickedPoint = pt;
                                _followGps = false;
                              });
                            },
                            onOnlineStatusChanged: (online) {
                              if (mounted && _online != online) {
                                setState(() => _online = online);
                              }
                            },
                          ),
                        ),

                        // Top-left status or live turn-by-turn HUD
                        Positioned(
                          left: 8,
                          top: 8,
                          right: 52,
                          child: _buildMapOverlayHud(context),
                        ),

                        // Right floating map controls
                        Positioned(
                          right: 8,
                          top: 8,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _mapFab(
                                cs,
                                icon: Icons.add,
                                tooltip: 'Zoom +',
                                onTap: () => _mapCtrl.zoomBy(1.0),
                              ),
                              const SizedBox(height: 6),
                              _mapFab(
                                cs,
                                icon: Icons.remove,
                                tooltip: 'Zoom -',
                                onTap: () => _mapCtrl.zoomBy(-1.0),
                              ),
                              if (_activeRoute != null) ...[
                                const SizedBox(height: 6),
                                _mapFab(
                                  cs,
                                  icon: Icons.fit_screen,
                                  tooltip: context.tr(
                                    'Recentrer sur le trajet',
                                    'Center on route',
                                  ),
                                  onTap: () => _fitRoute(_activeRoute!),
                                ),
                              ],
                              const SizedBox(height: 6),
                              _mapFab(
                                cs,
                                icon: _darkMap
                                    ? Icons.light_mode_outlined
                                    : Icons.dark_mode_outlined,
                                tooltip: _darkMap
                                    ? context.tr('Carte claire', 'Light map')
                                    : context.tr('Carte sombre', 'Dark map'),
                                onTap: () => setState(() => _darkMap = !_darkMap),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Selected coordinate strip
            if (_pickedPoint != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: cs.outline),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_pickedPoint!.lat.toStringAsFixed(5)}, ${_pickedPoint!.lng.toStringAsFixed(5)}'
                          '${_userLocation != null ? ' · ${formatDistance(haversineMeters(_userLocation!.lat, _userLocation!.lng, _pickedPoint!.lat, _pickedPoint!.lng))}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                              .copyWith(color: cs.onSurface),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _compactActionButton('+ Pin', _savePickedPin),
                      const SizedBox(width: 4),
                      _compactActionButton(
                        context.tr('Départ', 'Start'),
                        () {
                          setState(() {
                            _originDraft = MapPoint(
                              lat: _pickedPoint!.lat,
                              lng: _pickedPoint!.lng,
                              label: _pickedPoint!.label ??
                                  context.tr('Départ carte', 'Map start'),
                            );
                            _tab = _MiniMapTab.planner;
                          });
                        },
                      ),
                      const SizedBox(width: 4),
                      _compactActionButton(
                        context.tr('Arrivée', 'Dest'),
                        () {
                          setState(() {
                            _destinationDraft = MapPoint(
                              lat: _pickedPoint!.lat,
                              lng: _pickedPoint!.lng,
                              label: _pickedPoint!.label ??
                                  context.tr('Arrivée carte', 'Map end'),
                            );
                            _tab = _MiniMapTab.planner;
                          });
                        },
                      ),
                    ],
                  ),
                ),
              ),

            // Tab selector bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  _tabChip(
                    context,
                    tab: _MiniMapTab.offlineRoutes,
                    label: context.tr(
                      'Hors ligne (${_savedRoutes.length})',
                      'Offline (${_savedRoutes.length})',
                    ),
                  ),
                  const SizedBox(width: 6),
                  _tabChip(
                    context,
                    tab: _MiniMapTab.planner,
                    label: context.tr('Itinéraire', 'Route'),
                  ),
                  const SizedBox(width: 6),
                  _tabChip(
                    context,
                    tab: _MiniMapTab.pins,
                    label: 'Pins (${_pins.length})',
                  ),
                ],
              ),
            ),

            // Tab body
            Expanded(
              flex: 4,
              child: switch (_tab) {
                _MiniMapTab.offlineRoutes => _buildOfflineRoutesTab(context),
                _MiniMapTab.planner => _buildPlannerTab(context),
                _MiniMapTab.pins => _buildPinsTab(context),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMapOverlayHud(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final route = _activeRoute;
    final snap = _navSnapshot;

    if (_trackingGps && route != null && snap != null && route.steps.isNotEmpty) {
      final stepIdx = snap.nextStepIndex.clamp(0, route.steps.length - 1);
      final step = route.steps[stepIdx];
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: cs.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: snap.isOffRoute ? sem.warning : sem.success),
        ),
        child: Row(
          children: [
            Icon(
              snap.isOffRoute ? Icons.warning_amber_rounded : _stepIcon(step),
              size: 18,
              color: snap.isOffRoute ? sem.warning : sem.success,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    snap.isOffRoute
                        ? context.tr(
                            'Hors itinéraire (${formatDistance(snap.distanceFromRouteMeters)})',
                            'Off route (${formatDistance(snap.distanceFromRouteMeters)})',
                          )
                        : context.tr(
                            'Dans ${formatDistance(snap.distanceToNextStepMeters)} · ${step.instruction}',
                            'In ${formatDistance(snap.distanceToNextStepMeters)} · ${step.instruction}',
                          ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.tr(
                      'Reste ${formatDistance(snap.remainingMeters)} · ${formatDuration(route.durationSeconds * (1.0 - snap.progressFraction))}',
                      'Left ${formatDistance(snap.remainingMeters)} · ${formatDuration(route.durationSeconds * (1.0 - snap.progressFraction))}',
                    ),
                    style: NoklyrTheme.monoStyle(context, fontSize: 10),
                  ),
                ],
              ),
            ),
            IconButton(
              iconSize: 18,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: _voiceGuidance
                  ? context.tr('Couper guidage vocal', 'Mute voice guidance')
                  : context.tr(
                      'Activer guidage vocal',
                      'Enable voice guidance',
                    ),
              onPressed: () => setState(() => _voiceGuidance = !_voiceGuidance),
              icon: Icon(
                _voiceGuidance ? Icons.volume_up : Icons.volume_off_outlined,
                color: _voiceGuidance ? sem.accent : cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    final isOfflineMode = !widget.allowOnlineTiles || !_online;
    final tileSuffix = (route != null && route.tileCount > 0)
        ? context.tr(' · ${route.tileCount} tuiles', ' · ${route.tileCount} tiles')
        : '';
    return Align(
      alignment: Alignment.topLeft,
      child: NoklyrStatusPill(
        label:
            '${isOfflineMode ? context.tr('HORS LIGNE', 'OFFLINE') : context.tr('EN LIGNE', 'ONLINE')}$tileSuffix',
        tone: isOfflineMode ? NoklyrTone.warning : NoklyrTone.success,
        showDot: true,
      ),
    );
  }

  Widget _mapFab(
    ColorScheme cs, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: cs.surface.withValues(alpha: 0.88),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: cs.outline),
          ),
          child: Icon(icon, size: 17, color: cs.onSurface),
        ),
      ),
    );
  }

  Widget _compactActionButton(String label, VoidCallback onPressed) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }

  Widget _tabChip(
    BuildContext context, {
    required _MiniMapTab tab,
    required String label,
  }) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final active = _tab == tab;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _tab = tab),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
          decoration: BoxDecoration(
            color: active ? sem.accentMuted : cs.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: active ? sem.accent : cs.outline),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              color: active ? sem.accent : cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _downloadProgressBanner(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    final fraction = _dlTotal > 0 ? (_dlDone / _dlTotal).clamp(0.0, 1.0) : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: NoklyrSurfaceCard(
        padding: const EdgeInsets.all(10),
        borderColor: sem.accent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr(
                      'Téléchargement des tuiles : $_dlDone / $_dlTotal (${formatBytes(_dlBytes)})',
                      'Downloading tiles: $_dlDone / $_dlTotal (${formatBytes(_dlBytes)})',
                    ),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _downloadCancelled = true),
                  style: TextButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  child: Text(
                    context.l10n.actionCancel,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: fraction),
          ],
        ),
      ),
    );
  }

  Widget _buildOfflineRoutesTab(BuildContext context) {
    final sem = NoklyrTheme.semantic(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      children: [
        if (_downloadingRouteId != null) _downloadProgressBanner(context),
        if (_savedRoutes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            child: Text(
              context.tr(
                "Aucun itinéraire hors ligne.\nCalculez un trajet dans l'onglet Itinéraire puis sauvegardez-le.",
                'No offline routes.\nCompute a route in the Route tab and save it.',
              ),
              textAlign: TextAlign.center,
              style: NoklyrTheme.monoStyle(context, fontSize: 11),
            ),
          )
        else
          for (final r in _savedRoutes) ...[
            NoklyrSurfaceCard(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              borderColor: _activeRoute?.id == r.id ? sem.accent : null,
              onTap: () => _loadSavedRoute(r),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      _profileIcon(r.profile),
                      size: 18,
                      color: _activeRoute?.id == r.id ? sem.accent : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${formatDistance(r.distanceMeters)} · ${formatDuration(r.durationSeconds)}'
                          ' · ${r.origin.label ?? context.tr('Départ', 'Start')} → ${r.destination.label ?? context.tr('Arrivée', 'Dest')}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        ),
                        const SizedBox(height: 6),
                        NoklyrStatusPill(
                          label: r.isOfflineMapReady
                              ? context.tr(
                                  'Prêt hors ligne · ${r.tileCount} tuiles · ${formatBytes(r.tileBytes)}',
                                  'Offline ready · ${r.tileCount} tiles · ${formatBytes(r.tileBytes)}',
                                )
                              : (r.tileCount > 0
                                    ? context.tr(
                                        'Partiel · ${r.tileCount} tuiles · ${formatBytes(r.tileBytes)}',
                                        'Partial · ${r.tileCount} tiles · ${formatBytes(r.tileBytes)}',
                                      )
                                    : context.tr('Tracé seul', 'Path only')),
                          tone: r.isOfflineMapReady
                              ? NoklyrTone.success
                              : (r.tileCount > 0
                                    ? NoklyrTone.warning
                                    : NoklyrTone.neutral),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (action) {
                      switch (action) {
                        case 'steps':
                          _loadSavedRoute(r);
                          setState(() => _tab = _MiniMapTab.planner);
                        case 'download':
                          _downloadTilesForRoute(r);
                        case 'rename':
                          _renameRoute(r);
                        case 'export_gpx':
                          final gpx = MapRoutingService.toGpx(r);
                          Clipboard.setData(ClipboardData(text: gpx));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                context.tr(
                                  'Trace GPX copiée dans le presse-papiers',
                                  'GPX trace copied to clipboard',
                                ),
                              ),
                            ),
                          );
                        case 'delete':
                          _deleteRoute(r);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'steps',
                        child: Text(
                          context.tr('Voir les étapes', 'View steps'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'download',
                        child: Text(
                          context.tr(
                            'Télécharger / MAJ les tuiles',
                            'Download / Update tiles',
                          ),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(context.l10n.actionRename),
                      ),
                      PopupMenuItem(
                        value: 'export_gpx',
                        child: Text(
                          context.tr(
                            'Exporter GPX (copier)',
                            'Export GPX (copy)',
                          ),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(context.l10n.actionDelete),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _buildPlannerTab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = NoklyrTheme.semantic(context);
    final route = _activeRoute;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        if (_downloadingRouteId != null) _downloadProgressBanner(context),

        // Mode chips
        Wrap(
          spacing: 6,
          children: [
            for (final mode in MapRouteProfile.values)
              ChoiceChip(
                avatar: Icon(_profileIcon(mode), size: 15),
                label: Text(
                  context.isEnglish
                      ? switch (mode) {
                          MapRouteProfile.driving => 'Car',
                          MapRouteProfile.walking => 'Walk',
                          MapRouteProfile.cycling => 'Bike',
                        }
                      : mode.labelFr,
                  style: const TextStyle(fontSize: 11.5),
                ),
                selected: _profile == mode,
                onSelected: (_) => setState(() => _profile = mode),
              ),
          ],
        ),
        const SizedBox(height: 8),

        // Origin / swap / Destination selector card
        NoklyrSurfaceCard(
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _endpointRow(
                          context,
                          badge: 'A',
                          badgeBg: sem.successBg,
                          badgeFg: sem.success,
                          label: _originDraft?.label ??
                              context.tr(
                                'Choisir le départ…',
                                'Choose start…',
                              ),
                          onTap: () => _pickEndpointSheet(
                            title: context.tr(
                              'Point de départ (A)',
                              'Starting point (A)',
                            ),
                            onSelected: (pt) => setState(() => _originDraft = pt),
                          ),
                        ),
                        const SizedBox(height: 6),
                        _endpointRow(
                          context,
                          badge: 'B',
                          badgeBg: sem.accentMuted,
                          badgeFg: sem.accent,
                          label: _destinationDraft?.label ??
                              context.tr(
                                "Choisir l'arrivée…",
                                'Choose destination…',
                              ),
                          onTap: () => _pickEndpointSheet(
                            title: context.tr(
                              'Destination (B)',
                              'Destination (B)',
                            ),
                            onSelected: (pt) =>
                                setState(() => _destinationDraft = pt),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: context.tr(
                      'Inverser départ et arrivée',
                      'Swap start and destination',
                    ),
                    onPressed: () {
                      setState(() {
                        final tmp = _originDraft;
                        _originDraft = _destinationDraft;
                        _destinationDraft = tmp;
                        _waypointsDraft = _waypointsDraft.reversed.toList();
                      });
                    },
                    icon: const Icon(Icons.swap_vert, size: 20),
                  ),
                ],
              ),

              if (_waypointsDraft.isNotEmpty) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (var i = 0; i < _waypointsDraft.length; i++)
                        Chip(
                          label: Text(
                            '${i + 1}. ${_waypointsDraft[i].label ?? context.tr('Étape', 'Stop')}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          deleteIcon: const Icon(Icons.close, size: 14),
                          onDeleted: () {
                            setState(() {
                              _waypointsDraft = List.of(_waypointsDraft)..removeAt(i);
                            });
                          },
                        ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _pickEndpointSheet(
                      title: context.tr('Ajouter une étape', 'Add stop'),
                      onSelected: (pt) {
                        setState(() {
                          _waypointsDraft = [..._waypointsDraft, pt];
                        });
                      },
                    ),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 16),
                    label: Text(
                      context.tr('Étape', 'Stop'),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _computingRoute ? null : _computeRoute,
                      icon: _computingRoute
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.directions, size: 17),
                      label: Text(
                        _computingRoute
                            ? context.tr('Calcul…', 'Computing…')
                            : context.tr(
                                "Calculer l'itinéraire",
                                'Compute route',
                              ),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        if (route != null) ...[
          const SizedBox(height: 10),
          NoklyrSurfaceCard(
            padding: const EdgeInsets.all(10),
            borderColor: sem.success,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(_profileIcon(route.profile), size: 17, color: sem.success),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        route.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${formatDistance(route.distanceMeters)} · ${formatDuration(route.durationSeconds)}',
                      style: NoklyrTheme.monoStyle(context, fontSize: 10.5)
                          .copyWith(color: sem.success),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _downloadingRouteId != null
                            ? null
                            : _saveActiveRouteOffline,
                        icon: const Icon(Icons.download_for_offline_outlined, size: 17),
                        label: Text(
                          route.id.isEmpty
                              ? context.tr(
                                  'Sauvegarder hors ligne',
                                  'Save offline',
                                )
                              : context.tr(
                                  'MAJ tuiles hors ligne',
                                  'Update offline tiles',
                                ),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (route.steps.isNotEmpty) ...[
            const SizedBox(height: 10),
            NoklyrSectionHeader(
              title: context.tr(
                'Étapes (${route.steps.length})',
                'Steps (${route.steps.length})',
              ),
            ),
            for (var i = 0; i < route.steps.length; i++) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 5),
                decoration: BoxDecoration(
                  color: _highlightedStepIndex == i ? sem.accentMuted : cs.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _highlightedStepIndex == i ? sem.accent : cs.outline,
                  ),
                ),
                child: ListTile(
                  dense: true,
                  leading: Icon(_stepIcon(route.steps[i]), size: 18),
                  title: Text(
                    route.steps[i].instruction,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  trailing: route.steps[i].distanceMeters > 0
                      ? Text(
                          formatDistance(route.steps[i].distanceMeters),
                          style: NoklyrTheme.monoStyle(context, fontSize: 10),
                        )
                      : null,
                  onTap: () {
                    setState(() {
                      _highlightedStepIndex = i;
                      _followGps = false;
                    });
                    _mapCtrl.flyTo(
                      route.steps[i].lat,
                      route.steps[i].lng,
                      zoom: 16.0,
                    );
                  },
                ),
              ),
            ],
          ],
        ],
      ],
    );
  }

  Widget _endpointRow(
    BuildContext context, {
    required String badge,
    required Color badgeBg,
    required Color badgeFg,
    required String label,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: cs.outline),
        ),
        child: Row(
          children: [
            Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: badgeFg,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ),
            Icon(Icons.chevron_right, size: 16, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _buildPinsTab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_pins.isEmpty) {
      return Center(
        child: Text(
          context.tr(
            'Appuyez sur la carte pour enregistrer un pin.',
            'Tap the map to save a pin.',
          ),
          style: NoklyrTheme.monoStyle(context, fontSize: 11),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      itemCount: _pins.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, i) {
        final p = _pins[i];
        final dist = _userLocation != null
            ? ' · ${formatDistance(haversineMeters(_userLocation!.lat, _userLocation!.lng, p.lat, p.lng))}'
            : '';
        return Container(
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: cs.outline),
          ),
          child: ListTile(
            dense: true,
            title: Text(
              p.label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
            subtitle: Text(
              '${p.lat.toStringAsFixed(4)}, ${p.lng.toStringAsFixed(4)}$dist',
              style: NoklyrTheme.monoStyle(context, fontSize: 10),
            ),
            onTap: () {
              setState(() => _followGps = false);
              _mapCtrl.flyTo(p.lat, p.lng, zoom: 15.0);
            },
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: context.tr('Y aller', 'Navigate'),
                  icon: const Icon(Icons.directions_outlined, size: 17),
                  onPressed: () {
                    setState(() {
                      if (_originDraft == null && _userLocation != null) {
                        _originDraft = MapPoint(
                          lat: _userLocation!.lat,
                          lng: _userLocation!.lng,
                          label: context.tr('Ma position', 'My location'),
                        );
                      }
                      _destinationDraft = MapPoint(
                        lat: p.lat,
                        lng: p.lng,
                        label: p.label,
                      );
                      _tab = _MiniMapTab.planner;
                    });
                    if (_originDraft != null) {
                      _computeRoute();
                    }
                  },
                ),
                IconButton(
                  tooltip: context.tr(
                    'Copier les coordonnées',
                    'Copy coordinates',
                  ),
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: '${p.lat}, ${p.lng}'),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          context.tr(
                            'Coordonnées copiées',
                            'Coordinates copied',
                          ),
                        ),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: context.l10n.actionDelete,
                  icon: const Icon(Icons.delete_outline, size: 16),
                  onPressed: () async {
                    await widget.repository.deletePin(p.id);
                    await _refreshPins();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
