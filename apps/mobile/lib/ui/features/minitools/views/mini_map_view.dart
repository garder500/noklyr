import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/dynamic_tools_repository.dart';
import 'package:noklyr/data/services/mlkit_tools_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Obsidian Dark Mini-Map powered by OpenStreetMap (Leaflet + CartoDB Dark tiles):
/// - Live GPS fix via Android LocationManager
/// - Place search via Nominatim
/// - Tap map to drop & persist pins in the encrypted Vault
/// - Haversine distance from GPS to saved pins
class MiniMapView extends StatefulWidget {
  const MiniMapView({
    super.key,
    required this.mlKit,
    required this.repository,
  });

  final MlKitToolsService mlKit;
  final DynamicToolsRepository repository;

  @override
  State<MiniMapView> createState() => _MiniMapViewState();
}

class _MiniMapViewState extends State<MiniMapView> {
  final _searchCtrl = TextEditingController();
  late final WebViewController _webCtrl;

  List<MapPin> _pins = const [];
  double? _myLat;
  double? _myLng;
  double? _pickedLat;
  double? _pickedLng;
  bool _locating = false;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _webCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B0B0D))
      ..addJavaScriptChannel(
        'NoklyrMap',
        onMessageReceived: (msg) {
          try {
            final data = jsonDecode(msg.message) as Map<String, dynamic>;
            if (data['type'] == 'error') {
              debugPrint('NoklyrMap error: ${data['message']}');
            } else if (data['type'] == 'tap') {
              setState(() {
                _pickedLat = (data['lat'] as num).toDouble();
                _pickedLng = (data['lng'] as num).toDouble();
              });
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(onPageFinished: (_) => _syncMarkersToMap()),
      )
      ..loadHtmlString(
        _buildMapHtml(48.8566, 2.3522),
        baseUrl: 'https://noklyr.app/',
      );

    _loadPins();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPins() async {
    final pins = await widget.repository.listPins();
    if (!mounted) return;
    setState(() => _pins = pins);
    _syncMarkersToMap();
  }

  Future<void> _syncMarkersToMap() async {
    final payload = jsonEncode(
      _pins
          .map((p) => {'label': p.label, 'lat': p.lat, 'lng': p.lng})
          .toList(),
    );
    try {
      await _webCtrl.runJavaScript('window.setPins($payload);');
    } catch (_) {}
  }

  Future<void> _locateMe() async {
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      final loc = await widget.mlKit.getLocation();
      if (!mounted) return;
      setState(() {
        _myLat = loc.lat;
        _myLng = loc.lng;
      });
      await _webCtrl.runJavaScript(
        'window.setUserLocation(${loc.lat}, ${loc.lng});',
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _searchPlace() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': q,
        'format': 'json',
        'limit': '1',
      });
      final resp = await http.get(
        uri,
        headers: {'User-Agent': 'NoklyrMobile/0.2'},
      ).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        throw Exception('Search HTTP ${resp.statusCode}');
      }
      final list = jsonDecode(resp.body) as List;
      if (list.isEmpty) {
        throw Exception('No place found for "$q"');
      }
      final first = list.first as Map<String, dynamic>;
      final lat = double.parse(first['lat'].toString());
      final lng = double.parse(first['lon'].toString());
      if (!mounted) return;
      setState(() {
        _pickedLat = lat;
        _pickedLng = lng;
      });
      await _webCtrl.runJavaScript('window.flyTo($lat, $lng, 14);');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _savePickedPin() async {
    if (_pickedLat == null || _pickedLng == null) return;
    final labelCtrl = TextEditingController(
      text: _searchCtrl.text.trim().isNotEmpty
          ? _searchCtrl.text.trim()
          : 'Pin ${_pins.length + 1}',
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save Map Pin'),
        content: TextField(
          controller: labelCtrl,
          decoration: const InputDecoration(labelText: 'Label'),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true && labelCtrl.text.trim().isNotEmpty) {
      await widget.repository.addPin(
        label: labelCtrl.text.trim(),
        lat: _pickedLat!,
        lng: _pickedLng!,
      );
      await _loadPins();
    }
    labelCtrl.dispose();
  }

  double _distanceKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  /// MapLibre GL + OpenFreeMap vector tiles (free, no API key). CARTO raster
  /// basemaps now answer every keyless request with an "API KEY REQUIRED" tile.
  static String _buildMapHtml(double initLat, double initLng) => '''
<!doctype html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
<link rel="stylesheet" href="https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.css" />
<script src="https://unpkg.com/maplibre-gl@4.7.1/dist/maplibre-gl.js"></script>
<style>
  html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; background: #0B0B0D; }
  .dot { border-radius: 50%; border: 2px solid #F4F4F6; box-sizing: border-box; }
  .dot.tap { width: 14px; height: 14px; background: #4ADE80; }
  .dot.me { width: 16px; height: 16px; background: rgba(74,222,128,0.35); border-color: #4ADE80; }
  .dot.pin { width: 12px; height: 12px; background: #F4F4F6; }
  .maplibregl-ctrl-attrib { font-size: 9px !important; background: rgba(11,11,13,0.7) !important; color: #8E8E98 !important; }
  .maplibregl-ctrl-attrib a { color: #8E8E98 !important; }
  .maplibregl-popup-content { background: #16161A; color: #F4F4F6; font: 12px sans-serif; padding: 6px 10px; }
  .maplibregl-popup-tip { display: none; }
</style>
</head>
<body>
<div id="map"></div>
<script>
  const map = new maplibregl.Map({
    container: 'map',
    style: 'https://tiles.openfreemap.org/styles/dark',
    center: [$initLng, $initLat],
    zoom: 12,
    attributionControl: { compact: true },
  });
  const dot = (cls) => { const el = document.createElement('div'); el.className = 'dot ' + cls; return el; };
  let tapMarker = null;
  let userMarker = null;
  let pinMarkers = [];
  const placeTap = (lng, lat) => {
    if (tapMarker) tapMarker.remove();
    tapMarker = new maplibregl.Marker({ element: dot('tap') }).setLngLat([lng, lat]).addTo(map);
  };
  map.on('click', (e) => {
    placeTap(e.lngLat.lng, e.lngLat.lat);
    NoklyrMap.postMessage(JSON.stringify({ type: 'tap', lat: e.lngLat.lat, lng: e.lngLat.lng }));
  });
  map.on('error', (e) => {
    try { NoklyrMap.postMessage(JSON.stringify({ type: 'error', message: String((e && e.error && e.error.message) || e) })); } catch (_) {}
  });
  window.flyTo = (lat, lng, z) => {
    map.jumpTo({ center: [lng, lat], zoom: z || 14 });
    placeTap(lng, lat);
  };
  window.setUserLocation = (lat, lng) => {
    if (userMarker) userMarker.remove();
    userMarker = new maplibregl.Marker({ element: dot('me') }).setLngLat([lng, lat]).addTo(map);
    map.jumpTo({ center: [lng, lat], zoom: 14 });
  };
  window.setPins = (pins) => {
    pinMarkers.forEach((m) => m.remove());
    pinMarkers = pins.map((p) =>
      new maplibregl.Marker({ element: dot('pin') })
        .setLngLat([p.lng, p.lat])
        .setPopup(new maplibregl.Popup({ offset: 10, closeButton: false }).setText(p.label))
        .addTo(map));
  };
</script>
</body>
</html>
''';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mini-Map'),
        actions: [
          IconButton(
            tooltip: 'My GPS location',
            onPressed: _locating ? null : _locateMe,
            icon: _locating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            // Search bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _searchPlace(),
                      decoration: const InputDecoration(
                        hintText: 'Search city, address, place...',
                        prefixIcon: Icon(Icons.search, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _searching ? null : _searchPlace,
                    child: Text(_searching ? '...' : 'Go'),
                  ),
                ],
              ),
            ),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: NoklyrErrorBanner(
                  message: _error!,
                  onDismiss: () => setState(() => _error = null),
                ),
              ),

            // Interactive OSM Dark Map
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: cs.outline),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: WebViewWidget(controller: _webCtrl),
                  ),
                ),
              ),
            ),

            // Selected coord action bar
            if (_pickedLat != null && _pickedLng != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: cs.outline),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_pickedLat!.toStringAsFixed(5)}, ${_pickedLng!.toStringAsFixed(5)}'
                          '${_myLat != null && _myLng != null ? ' · ${_distanceKm(_myLat!, _myLng!, _pickedLat!, _pickedLng!).toStringAsFixed(1)} km' : ''}',
                          style: NoklyrTheme.monoStyle(context, fontSize: 11)
                              .copyWith(color: cs.onSurface),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: _savePickedPin,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: const Text('+ Save Pin'),
                      ),
                    ],
                  ),
                ),
              ),

            // Saved Pins list
            Expanded(
              flex: 2,
              child: _pins.isEmpty
                  ? Center(
                      child: Text(
                        'Tap anywhere on the map to drop & save a pin.',
                        style: NoklyrTheme.monoStyle(context, fontSize: 11),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: _pins.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, i) {
                        final p = _pins[i];
                        final dist = (_myLat != null && _myLng != null)
                            ? ' · ${_distanceKm(_myLat!, _myLng!, p.lat, p.lng).toStringAsFixed(1)} km'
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
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            subtitle: Text(
                              '${p.lat.toStringAsFixed(4)}, ${p.lng.toStringAsFixed(4)}$dist',
                              style:
                                  NoklyrTheme.monoStyle(context, fontSize: 10),
                            ),
                            onTap: () => _webCtrl.runJavaScript(
                              'window.flyTo(${p.lat}, ${p.lng}, 15);',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(
                                    Icons.copy_outlined,
                                    size: 16,
                                  ),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: '${p.lat}, ${p.lng}'),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Copied coordinates'),
                                      ),
                                    );
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 16,
                                  ),
                                  onPressed: () async {
                                    await widget.repository.deletePin(p.id);
                                    await _loadPins();
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
