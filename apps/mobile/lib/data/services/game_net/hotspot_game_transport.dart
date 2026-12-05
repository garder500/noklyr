/// Transport « hotspot local » (option 1) : le téléphone hôte émet un point
/// d'accès (`LocalOnlyHotspot`) et sert le jeu aux navigateurs des invités.
///
/// Aucune socket n'est écrite ici : le plan de données est [LanGameTransport]
/// (WebSocket `GET /ws` + page HTML), déjà éprouvé. Ce transport ne fait que
/// démarrer/fermer le point d'accès via le canal natif
/// `com.noklyr.app/game_net_hotspot`, puis brancher le LAN sur l'IP de
/// l'interface AP. Wi-Fi Direct n'est pas utilisé (même radio, exclusif).
///
/// Invitation : `kind: lan`, `code` = `<ip>:<port>#<jeton>` (le même QR qu'en
/// LAN). Un invité sans l'app se connecte au SSID affiché par [hubInfo] puis
/// ouvre `http://<ip>:<port>/?t=<jeton>`.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'game_net_transport.dart';
import 'lan_game_transport.dart';

const MethodChannel _defaultChannel =
    MethodChannel('com.noklyr.app/game_net_hotspot');
const int _primaryPort = 8766;

const String _msgUnavailable =
    "Le point d'accès local n'est pas disponible sur ce téléphone.";
const String _msgMissingBridge =
    "Le point d'accès local n'est pas disponible sur cette plateforme.";
const String _msgNoIp =
    "Le point d'accès est actif mais son adresse reste introuvable.";
const String _msgHostOnly =
    "Ce mode est réservé à l'hôte : les autres joueurs rejoignent son Wi-Fi "
    'puis ouvrent le lien du jeu dans leur navigateur.';

/// Indirection mince sur le canal natif : injectable dans les tests.
class GameNetNativeChannel {
  const GameNetNativeChannel([this.channel = _defaultChannel]);

  final MethodChannel channel;

  Future<Object?> invoke(String method, [Object? arguments]) =>
      channel.invokeMethod<Object?>(method, arguments);
}

/// Ce qu'un invité doit saisir : nom du Wi-Fi, clé, et URL du jeu.
class HotspotHubInfo {
  const HotspotHubInfo({
    required this.ssid,
    required this.password,
    required this.url,
  });

  final String ssid;
  final String password;

  /// `http://<ip>:<port>/?t=<jeton>`, à ouvrir une fois connecté au SSID.
  final String url;

  @override
  String toString() => 'HotspotHubInfo($ssid, $url)';
}

/// Construit le plan de données LAN sur l'IP du point d'accès.
typedef HotspotLanFactory = LanGameTransport Function(String ip);

/// Session hôte : point d'accès local + LAN interne. `join()` est refusé.
class HotspotGameTransport implements GameNetTransport {
  HotspotGameTransport({
    GameNetNativeChannel? channel,
    this.lanFactory,
    this.webPageBuilder,
  }) : _channel = channel ?? const GameNetNativeChannel();

  final GameNetNativeChannel _channel;

  /// Construit le plan de données ; `null` → [LanGameTransport] par défaut.
  final HotspotLanFactory? lanFactory;

  /// Reçoit le jeton LAN et renvoie la page servie aux navigateurs.
  final GameNetWebHandler Function(String token)? webPageBuilder;
  final StreamController<GameNetEvent> _events =
      StreamController<GameNetEvent>.broadcast();

  LanGameTransport? _lan;
  StreamSubscription<GameNetEvent>? _lanEvents;
  GameNetWebHandler? _page;
  HotspotHubInfo? _hubInfo;
  String _hostName = '';
  bool _isHost = false;
  bool _started = false;

  /// SSID/clé/URL à afficher à l'hôte ; `null` hors session.
  HotspotHubInfo? get hubInfo => _hubInfo;

  /// Sonde le natif sans jamais lever : l'UI peut appeler ceci à tout moment.
  static Future<({bool supported, bool locationGranted})> availability({
    GameNetNativeChannel? channel,
  }) async {
    final target = channel ?? const GameNetNativeChannel();
    try {
      final map = _asMap(await target.invoke('available'));
      return (
        supported: map['supported'] == true,
        locationGranted: map['locationGranted'] == true,
      );
    } on MissingPluginException {
      return (supported: false, locationGranted: false);
    } on PlatformException {
      return (supported: false, locationGranted: false);
    }
  }

  /// Demande les permissions requises par le hotspot (`NEARBY_WIFI_DEVICES`
  /// sur API 33+, `ACCESS_FINE_LOCATION` sinon) sans jamais lever.
  static Future<bool> requestPermissions({
    GameNetNativeChannel? channel,
  }) async {
    final target = channel ?? const GameNetNativeChannel();
    try {
      final map = _asMap(await target.invoke('requestPermissions'));
      return map['granted'] == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  GameNetKind get kind => GameNetKind.lan;

  @override
  bool get isHost => _isHost;

  @override
  String get hostName => _lan?.hostName ?? _hostName;

  @override
  bool get isConnected => _lan?.isConnected ?? false;

  @override
  List<GameNetPeer> get peers => _lan?.peers ?? const <GameNetPeer>[];

  @override
  Stream<GameNetEvent> get events => _events.stream;

  @override
  Future<GameNetInvite> host({
    required String gameId,
    required String playerName,
    int? port,
  }) async {
    await leave();
    final state = await availability(channel: _channel);
    if (!state.supported) {
      throw const GameNetException('hotspot_unavailable', _msgUnavailable);
    }
    // PAS de pré-contrôle sur `locationGranted` : Android rapporte parfois
    // « refusée » alors que la permission est accordée (précision approximative,
    // localisation désactivée…), et ce pré-contrôle transformait un essai
    // possible en échec garanti. Le Kotlin tente et remonte le refus réel.
    final started = await _call('start');
    final ip = started['ip']?.toString().trim() ?? '';
    final ssid = started['ssid']?.toString().trim() ?? '';
    if (ip.isEmpty) {
      await _stopQuietly();
      throw const GameNetException('hotspot_no_ip', _msgNoIp);
    }
    _started = true;
    final lan = _buildLan(ip, port ?? _primaryPort);
    try {
      final invite = await lan.host(
        gameId: gameId,
        playerName: playerName,
        port: port,
      );
      final parsed = _parseCode(invite.code);
      _page = webPageBuilder?.call(parsed.token);
      _hubInfo = HotspotHubInfo(
        ssid: ssid,
        password: started['password']?.toString() ?? '',
        url: 'http://$ip:${parsed.port}/?t=${parsed.token}',
      );
      _hostName = playerName;
      _isHost = true;
      _attach(lan);
      return GameNetInvite(
        kind: GameNetKind.lan,
        code: invite.code,
        hostName: playerName,
        gameId: gameId,
      );
    } catch (_) {
      await lan.leave();
      await _stopQuietly();
      _started = false;
      rethrow;
    }
  }

  @override
  Future<void> join(GameNetInvite invite, {required String playerName}) async {
    throw const GameNetException('hotspot_host_only', _msgHostOnly);
  }

  @override
  Future<void> send(Map<String, dynamic> payload, {String? toPeerId}) async {
    final lan = _lan;
    if (lan == null) {
      throw const GameNetException('not_connected', 'Aucune partie hébergée.');
    }
    await lan.send(payload, toPeerId: toPeerId);
  }

  /// Ferme le LAN d'abord (les invités reçoivent `bye`), PUIS le point
  /// d'accès : couper le Wi-Fi en premier rendrait le message inutile.
  @override
  Future<void> leave() async {
    final lan = _lan;
    _lan = null;
    final sub = _lanEvents;
    _lanEvents = null;
    await sub?.cancel();
    try {
      await lan?.leave();
    } catch (_) {
      // session déjà terminée : seul le point d'accès reste à libérer
    }
    _page = null;
    _hubInfo = null;
    _hostName = '';
    _isHost = false;
    if (_started) {
      _started = false;
      await _stopQuietly();
    }
  }

  // --------------------------------------------------------------- interne

  LanGameTransport _buildLan(String ip, int port) {
    final factory = lanFactory;
    if (factory != null) return factory(ip);
    return LanGameTransport(
      hostAddressOverride: ip,
      preferredPort: port,
      webClient: webPageBuilder == null ? null : _dispatchWeb,
    );
  }

  /// Le jeton LAN n'est connu qu'après `host()` : la page est résolue ici.
  Future<void> _dispatchWeb(HttpRequest request) async {
    final page = _page;
    if (page == null) {
      request.response
        ..statusCode = HttpStatus.notFound
        ..write('Aucun jeu en cours.');
      await request.response.close();
      return;
    }
    await page(request);
  }

  void _attach(LanGameTransport lan) {
    _lan = lan;
    _lanEvents = lan.events.listen((event) {
      if (!_events.isClosed) _events.add(event);
    });
  }

  Future<Map<String, dynamic>> _call(String method) async {
    final Object? raw;
    try {
      raw = await _channel.invoke(method);
    } on MissingPluginException {
      throw const GameNetException('hotspot_unavailable', _msgMissingBridge);
    } on PlatformException catch (error) {
      throw GameNetException(
        error.code.isEmpty ? 'hotspot_unavailable' : error.code,
        error.message ?? _msgUnavailable,
      );
    }
    final map = _asMap(raw);
    if (map.isEmpty) {
      throw const GameNetException('hotspot_unavailable', _msgUnavailable);
    }
    if (map['ok'] != true) {
      throw GameNetException(
        map['code']?.toString() ?? 'hotspot_unavailable',
        map['message']?.toString() ?? _msgUnavailable,
      );
    }
    return map;
  }

  Future<void> _stopQuietly() async {
    try {
      await _call('stop');
    } catch (_) {
      // le point d'accès a pu s'arrêter seul : rien de plus à libérer
    }
  }

  static Map<String, dynamic> _asMap(Object? raw) {
    if (raw is! Map) return const <String, dynamic>{};
    return <String, dynamic>{
      for (final entry in raw.entries) '${entry.key}': entry.value,
    };
  }

  static ({int port, String token}) _parseCode(String code) {
    final hash = code.lastIndexOf('#');
    final hostPart = hash > 0 ? code.substring(0, hash) : '';
    final token = hash > 0 ? code.substring(hash + 1).trim() : '';
    final colon = hostPart.lastIndexOf(':');
    final port = colon > 0 ? int.tryParse(hostPart.substring(colon + 1)) : null;
    if (port == null || port < 1 || port > 65535 || token.isEmpty) {
      throw const GameNetException(
        'bad_invite',
        "Le plan de données n'a pas fourni hote:port#jeton.",
      );
    }
    return (port: port, token: token);
  }
}
