/// Transport multijoueur Wi-Fi Direct (option 3) : deux téléphones, sans routeur.
///
/// Wi-Fi Direct ne fournit que la couche liaison (découverte + IP du group
/// owner) via le canal natif `com.noklyr.app/game_net_p2p`. Le plan de données
/// reste [LanGameTransport] (WebSocket, jeton d'appairage) : ce transport forme
/// le groupe puis délègue tout l'échange au transport LAN déjà éprouvé.
///
/// Le `code` d'invitation encode `p2p1|adresse|ssid|port|jeton` (composants
/// URI-encodés) : l'adresse sert à `connect()`, le jeton LAN n'est jamais perdu.
library;

import 'dart:async';

import 'package:flutter/services.dart';

import 'game_net_transport.dart';
import 'lan_game_transport.dart';

const MethodChannel _p2pChannel = MethodChannel('com.noklyr.app/game_net_p2p');
const int _primaryPort = 8766;
const int _fallbackPort = 8776;

/// Construit le plan de données LAN ; injectable pour les tests.
typedef WifiDirectLanBuilder = GameNetTransport Function(
  String hostAddress,
  int port,
);

/// État natif exposé à l'UI pour griser le choix Wi-Fi Direct.
class WifiDirectAvailability {
  const WifiDirectAvailability({
    required this.supported,
    required this.wifiP2pEnabled,
    required this.permissionsGranted,
    this.message,
  });

  final bool supported;
  final bool wifiP2pEnabled;
  final bool permissionsGranted;

  /// Message FR actionnable, `null` quand tout est prêt.
  final String? message;

  bool get canHost => supported && wifiP2pEnabled && permissionsGranted;

  static const String unavailableMessage =
      'Wi-Fi Direct indisponible sur ce téléphone.';
  static const String deniedMessage =
      "Autorisez l'accès aux appareils à proximité pour jouer.";
  static const String disabledMessage =
      'Activez le Wi-Fi pour jouer sans routeur.';
}

/// Session Wi-Fi Direct : le groupe P2P porte la session LAN interne.
class WifiDirectGameTransport implements GameNetTransport {
  WifiDirectGameTransport({
    MethodChannel? channel,
    WifiDirectLanBuilder? lanBuilder,
  })  : _channel = channel ?? _p2pChannel,
        _lanBuilder = lanBuilder ?? _defaultLanBuilder;

  static GameNetTransport _defaultLanBuilder(String address, int port) =>
      LanGameTransport(hostAddressOverride: address, preferredPort: port);

  final MethodChannel _channel;
  final WifiDirectLanBuilder _lanBuilder;
  final StreamController<GameNetEvent> _events =
      StreamController<GameNetEvent>.broadcast();

  GameNetTransport? _lan;
  StreamSubscription<GameNetEvent>? _lanEvents;
  String _hostName = '';
  bool _isHost = false;
  bool _closed = false;

  /// Interroge le pont natif sans jamais lever : l'UI peut appeler ceci à tout
  /// moment, y compris hors Android ou sans canal enregistré.
  static Future<WifiDirectAvailability> available({MethodChannel? channel}) async {
    final target = channel ?? _p2pChannel;
    try {
      final raw = await target.invokeMethod<Object?>('available');
      final map = raw is Map ? raw : const <String, Object?>{};
      final supported = map['supported'] == true;
      final enabled = map['wifiP2pEnabled'] == true;
      final granted = map['permissionsGranted'] == true;
      return WifiDirectAvailability(
        supported: supported,
        wifiP2pEnabled: enabled,
        permissionsGranted: granted,
        message: !supported
            ? WifiDirectAvailability.unavailableMessage
            : !granted
                ? WifiDirectAvailability.deniedMessage
                : !enabled
                    ? WifiDirectAvailability.disabledMessage
                    : null,
      );
    } on MissingPluginException {
      return const WifiDirectAvailability(
        supported: false,
        wifiP2pEnabled: false,
        permissionsGranted: false,
        message: WifiDirectAvailability.unavailableMessage,
      );
    } on PlatformException catch (error) {
      return WifiDirectAvailability(
        supported: false,
        wifiP2pEnabled: false,
        permissionsGranted: false,
        message: error.message ?? WifiDirectAvailability.unavailableMessage,
      );
    }
  }

  @override
  GameNetKind get kind => GameNetKind.wifiDirect;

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

  /// Pairs Wi-Fi Direct visibles (nom + adresse), utile pour un sélecteur.
  Future<List<GameNetPeer>> discoverPeers() async {
    final result = await _call('discoverPeers');
    final raw = result['peers'];
    if (raw is! List) return const <GameNetPeer>[];
    return <GameNetPeer>[
      for (final entry in raw.whereType<Map<Object?, Object?>>())
        if ((entry['address']?.toString() ?? '').isNotEmpty)
          GameNetPeer(
            id: entry['address'].toString(),
            name: entry['name']?.toString().trim().isNotEmpty == true
                ? entry['name'].toString()
                : 'téléphone',
          ),
    ];
  }

  @override
  Future<GameNetInvite> host({
    required String gameId,
    required String playerName,
    int? port,
  }) async {
    await _ensureUsable();
    final group = await _call('createGroup');
    final owner = group['groupOwnerAddress']?.toString().trim() ?? '';
    final device = group['deviceAddress']?.toString().trim() ?? '';
    final ssid = group['ssid']?.toString().trim() ?? '';
    if (owner.isEmpty || device.isEmpty) {
      await _removeGroupQuietly();
      throw const GameNetException(
        'wifi_direct_unavailable',
        'Groupe Wi-Fi Direct incomplet : adresse du group owner inconnue.',
      );
    }
    try {
      final lan = await _hostLan(gameId, playerName, port ?? _primaryPort, owner);
      _attach(lan.transport);
      _isHost = true;
      _hostName = playerName;
      return GameNetInvite(
        kind: GameNetKind.wifiDirect,
        code: _encodeCode(
          device: device,
          ssid: ssid,
          port: lan.port,
          token: lan.token,
        ),
        hostName: playerName,
        gameId: gameId,
      );
    } catch (_) {
      await _removeGroupQuietly();
      rethrow;
    }
  }

  @override
  Future<void> join(GameNetInvite invite, {required String playerName}) async {
    if (invite.kind != GameNetKind.wifiDirect) {
      throw const GameNetException('bad_invite', 'Invitation non Wi-Fi Direct.');
    }
    final parsed = _decodeCode(invite.code);
    if (parsed == null) {
      throw const GameNetException(
        'bad_invite',
        'Invitation Wi-Fi Direct illisible.',
      );
    }
    await _ensureUsable();
    await _call('connect', <String, dynamic>{'address': parsed.device});
    final info = await _call('groupOwnerAddress');
    final owner = info['groupOwnerAddress']?.toString().trim() ?? '';
    if (owner.isEmpty) {
      await _removeGroupQuietly();
      throw const GameNetException(
        'wifi_direct_unavailable',
        "Le groupe Wi-Fi Direct n'a pas fourni d'adresse.",
      );
    }
    final lan = _lanBuilder(owner, parsed.port);
    try {
      await lan.join(
        GameNetInvite(
          kind: GameNetKind.lan,
          code: '$owner:${parsed.port}#${parsed.token}',
          hostName: invite.hostName,
          gameId: invite.gameId,
        ),
        playerName: playerName,
      );
    } catch (_) {
      await lan.leave();
      await _removeGroupQuietly();
      rethrow;
    }
    _isHost = false;
    _hostName = invite.hostName;
    _attach(lan);
  }

  @override
  Future<void> send(Map<String, dynamic> payload, {String? toPeerId}) async {
    final lan = _lan;
    if (lan == null) {
      throw const GameNetException('not_connected', 'Aucune partie Wi-Fi Direct.');
    }
    await lan.send(payload, toPeerId: toPeerId);
  }

  @override
  Future<void> leave() async {
    if (_closed) return;
    _closed = true;
    final lan = _lan;
    _lan = null;
    await _lanEvents?.cancel();
    _lanEvents = null;
    try {
      await lan?.leave();
    } catch (_) {
      // session déjà fermée : removeGroup reste la seule ressource à libérer
    }
    await _removeGroupQuietly();
    await _events.close();
  }

  // --------------------------------------------------------------- interne

  Future<({GameNetTransport transport, int port, String token})> _hostLan(
    String gameId,
    String playerName,
    int preferred,
    String owner,
  ) async {
    Object? lastError;
    for (final candidate in <int>{
      preferred,
      if (preferred != _fallbackPort) _fallbackPort,
    }) {
      final lan = _lanBuilder(owner, candidate);
      try {
        final invite =
            await lan.host(gameId: gameId, playerName: playerName, port: candidate);
        final parsed = _parseLanCode(invite.code);
        return (transport: lan, port: parsed.port, token: parsed.token);
      } on GameNetException catch (error) {
        await lan.leave();
        if (error.code != 'port_busy') rethrow;
        lastError = error;
      }
    }
    throw GameNetException(
      'port_busy',
      lastError?.toString() ?? 'Aucun port libre pour le plan de données.',
    );
  }

  void _attach(GameNetTransport lan) {
    _lan = lan;
    _lanEvents = lan.events.listen((event) {
      if (!_events.isClosed) _events.add(event);
    });
  }

  /// Garde d'entrée : sans elle, `host()` laisserait le natif échouer plus loin
  /// avec un code moins précis (et le test de non-vacuité le prouve).
  Future<void> _ensureUsable() async {
    final state = await available(channel: _channel);
    if (!state.supported) {
      throw const GameNetException(
        'wifi_direct_unavailable',
        WifiDirectAvailability.unavailableMessage,
      );
    }
    if (!state.permissionsGranted) {
      throw const GameNetException(
        'wifi_direct_denied',
        WifiDirectAvailability.deniedMessage,
      );
    }
    if (!state.wifiP2pEnabled) {
      throw const GameNetException(
        'wifi_direct_unavailable',
        WifiDirectAvailability.disabledMessage,
      );
    }
  }

  Future<Map<String, dynamic>> _call(
    String method, [
    Map<String, dynamic>? arguments,
  ]) async {
    final Object? raw;
    try {
      raw = await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      throw const GameNetException(
        'wifi_direct_unavailable',
        'Le pont Wi-Fi Direct est absent sur cette plateforme.',
      );
    } on PlatformException catch (error) {
      throw GameNetException(
        error.code.isEmpty ? 'wifi_direct_unavailable' : error.code,
        error.message ?? WifiDirectAvailability.unavailableMessage,
      );
    }
    if (raw is! Map) {
      throw const GameNetException(
        'wifi_direct_unavailable',
        'Réponse native invalide.',
      );
    }
    final map = <String, dynamic>{
      for (final entry in raw.entries) '${entry.key}': entry.value,
    };
    if (map['ok'] != true) {
      throw GameNetException(
        map['code']?.toString() ?? 'wifi_direct_unavailable',
        map['message']?.toString() ?? WifiDirectAvailability.unavailableMessage,
      );
    }
    return map;
  }

  Future<void> _removeGroupQuietly() async {
    try {
      await _call('removeGroup');
    } catch (_) {
      // le groupe a pu disparaître seul (Wi-Fi coupé) : rien à signaler
    }
  }

  static String _encodeCode({
    required String device,
    required String ssid,
    required int port,
    required String token,
  }) =>
      'p2p1|${Uri.encodeComponent(device)}|${Uri.encodeComponent(ssid)}|$port'
      '|${Uri.encodeComponent(token)}';

  static ({String device, String ssid, int port, String token})? _decodeCode(
    String code,
  ) {
    final parts = code.split('|');
    if (parts.length < 5 || parts.first != 'p2p1') return null;
    final port = int.tryParse(parts[3]);
    final device = Uri.decodeComponent(parts[1]);
    final token = Uri.decodeComponent(parts.sublist(4).join('|'));
    if (port == null || port < 1 || port > 65535) return null;
    if (device.isEmpty || !RegExp(r'^[0-9a-f]{6}$').hasMatch(token)) return null;
    return (
      device: device,
      ssid: Uri.decodeComponent(parts[2]),
      port: port,
      token: token,
    );
  }

  static ({int port, String token}) _parseLanCode(String code) {
    final hash = code.lastIndexOf('#');
    final hostPart = hash > 0 ? code.substring(0, hash) : '';
    final token = hash > 0 ? code.substring(hash + 1).trim().toLowerCase() : '';
    final colon = hostPart.lastIndexOf(':');
    final port = colon > 0 ? int.tryParse(hostPart.substring(colon + 1)) : null;
    if (port == null || token.length != 6) {
      throw const GameNetException(
        'bad_invite',
        "Le plan de données LAN n'a pas fourni hôte:port#jeton.",
      );
    }
    return (port: port, token: token);
  }
}
