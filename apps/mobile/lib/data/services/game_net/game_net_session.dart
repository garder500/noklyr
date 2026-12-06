/// Chef d'orchestre du multijoueur local des Mini-Tools.
///
/// Une seule surface pour l'UI : [GameNetSession.host] ou [GameNetSession.join],
/// puis `send`, enfin `leave`. `sharedWifi`/`wifiDirect` passent par la fabrique
/// ([GameNetTransportFactory]) ; `hotspot` construit [HotspotGameTransport] ici
/// même pour lui donner le [GameNetWebBuilder] servi aux invités sans l'app.
///
/// mDNS est « best effort » : un répondeur muet ne bloque pas l'hébergement (la
/// session reste en IP, [GameNetSession.error] reste `null`), et aucune exception
/// ne remonte : tout échec devient un message français dans
/// [GameNetSession.error], tandis que `host`/`join` renvoient `false`.
///
/// [GameNetSession.shareUrl] est `null` hors session et en Wi-Fi Direct (groupe
/// P2P sans page navigateur) ; [GameNetSession.players] exclut le joueur local
/// et l'hôte, que [GameNetSession.playerCount] rajoute.
library;

import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'game_net_background_service.dart';
import 'game_net_factory.dart';
import 'game_net_mdns_binding.dart';
import 'game_net_transport.dart';
import 'hotspot_game_transport.dart';
import 'lan_game_transport.dart';
import 'relay_game_transport.dart';

/// Wi-Fi partagé, hotspot émis par l'hôte, Wi-Fi Direct natif, ou relais public.
enum GameNetMode { sharedWifi, hotspot, wifiDirect, relay }
/// Ce téléphone héberge la partie ou la rejoint.
enum GameNetRole { host, guest }
/// Construit le transport d'un mode donné (injectable pour les tests).
typedef GameNetTransportFactory = GameNetTransport Function(GameNetMode mode);
/// Rend la page servie aux invités navigateur, à partir du jeton LAN.
typedef GameNetWebBuilder = GameNetWebHandler Function(String token);
/// Rend la page HTML envoyée au relais public pour une salle donnée.
typedef GameNetRelayPageBuilder = String Function(String roomId, String guestToken);
const String _msgBadCode = "Code d'invitation invalide. Scannez le QR affiché par l'hôte.";
const String _msgNoSession = 'Aucune partie en cours.';
const String _msgGeneric = "La partie n'a pas pu démarrer. Réessayez.";
const String _msgMissingBridge = "Le multijoueur local n'est pas disponible sur cette plateforme.";
/// Session multijoueur locale : un hôte OU un invité, jamais les deux.
class GameNetSession extends ChangeNotifier {
  factory GameNetSession({
    GameNetTransportFactory? transportFactory,
    GameNetWebBuilder? webPageBuilder,
    GameNetRelayPageBuilder? relayPageBuilder,
    Future<GameNetMdnsBinding> Function(int port, String token)? mdnsFactory,
    String? gameTitle,
    GameNetBackgroundService? backgroundService,
  }) => GameNetSession._(
    transportFactory,
    webPageBuilder,
    relayPageBuilder,
    mdnsFactory,
    gameTitle,
    backgroundService,
  );

  GameNetSession._(
    this._transportFactory,
    this._webPageBuilder,
    this._relayPageBuilder,
    this._mdnsFactory,
    this._gameTitle,
    this._injectedBg,
  );
  final GameNetTransportFactory? _transportFactory;
  final GameNetWebBuilder? _webPageBuilder;
  final GameNetRelayPageBuilder? _relayPageBuilder;
  /// Doit rendre un binding DÉJÀ démarré (`start` appelé avec ces valeurs).
  final Future<GameNetMdnsBinding> Function(int port, String token)? _mdnsFactory;
  final String? _gameTitle;
  final GameNetBackgroundService? _injectedBg;
  GameNetBackgroundService? _ownedBg;
  final StreamController<GameNetMessageReceived> _messages =
      StreamController<GameNetMessageReceived>.broadcast();
  GameNetTransport? _transport;
  StreamSubscription<GameNetEvent>? _sub;
  GameNetMdnsBinding? _mdns;
  GameNetInvite? _invite;
  HotspotHubInfo? _hubInfo;
  String? _relayBaseUrl;
  GameNetMode _mode = GameNetMode.sharedWifi;
  GameNetRole? _role;
  List<GameNetPeer> _players = const <GameNetPeer>[];
  String? _error;
  bool _disposed = false;
  bool _tearingDown = false;

  GameNetMode get mode => _mode;
  GameNetRole? get role => _role;
  bool get isActive => _role != null && _transport != null;
  GameNetInvite? get invite => _invite;
  HotspotHubInfo? get hubInfo => _hubInfo;
  List<GameNetPeer> get players => _players;
  int get playerCount => _players.length + (isActive ? 1 : 0);
  String? get error => _error;
  Stream<GameNetMessageReceived> get messages => _messages.stream;
  /// Relais public, hotspot, nom mDNS, puis l'IP de l'invitation.
  String? get shareUrl {
    if (!isActive) return null;
    if (_mode == GameNetMode.relay) {
      final code = _invite?.code ?? '';
      return code.isEmpty ? null : code;
    }
    final hub = _hubInfo;
    if (_mode == GameNetMode.hotspot && hub != null && hub.url.isNotEmpty) return hub.url;
    final mdnsUrl = _mdns?.url;
    if (mdnsUrl != null && mdnsUrl.isNotEmpty) return mdnsUrl;
    final parsed = _parseInvite(_invite?.code ?? '');
    if (parsed == null) return null;
    return 'http://${parsed.host}:${parsed.port}/?t=${Uri.encodeQueryComponent(parsed.token)}';
  }
  /// URL en IP, TOUJOURS résoluble par un navigateur : c'est le lien à donner
  /// (le nom mDNS échoue sur tout appareil sans Bonjour — constaté sur un PC
  /// Linux sans nss-mdns). `null` hors session, en Wi-Fi Direct et en relais.
  String? get ipUrl {
    if (!isActive || _mode == GameNetMode.relay) return null;
    final hub = _hubInfo;
    final fromHub = hub == null ? null : Uri.tryParse(hub.url);
    if (fromHub != null && fromHub.host.isNotEmpty) {
      return fromHub.toString();
    }
    final parsed = _parseInvite(_invite?.code ?? '');
    if (parsed == null) return null;
    return 'http://${parsed.host}:${parsed.port}/?t=${Uri.encodeQueryComponent(parsed.token)}';
  }
  /// `ROOM · hôte` en relais, `noklyr-ab12.local` si mDNS, sinon `<ip>:<port>`.
  String get shareName {
    if (_mode == GameNetMode.relay) {
      final uri = Uri.tryParse(_invite?.code ?? '');
      if (uri == null || uri.authority.isEmpty) return '';
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      final roomId = segments.length >= 2 && segments[segments.length - 2] == 'r'
          ? segments.last
          : '';
      return roomId.isEmpty ? uri.authority : '$roomId · ${uri.authority}';
    }
    final hostname = _mdns?.hostname;
    if (hostname != null && hostname.isNotEmpty) return hostname;
    final parsed = _parseInvite(_invite?.code ?? '');
    if (parsed != null) return '${parsed.host}:${parsed.port}';
    final hub = _hubInfo;
    final uri = hub == null ? null : Uri.tryParse(hub.url);
    return uri != null && uri.host.isNotEmpty ? '${uri.host}:${uri.port}' : '';
  }
  /// Ouvre une partie. `false` + [error] en cas d'échec, jamais d'exception.
  Future<bool> host({
    required String gameId,
    required String playerName,
    GameNetMode mode = GameNetMode.sharedWifi,
    String? relayBaseUrl,
  }) => _open(
    isHost: true,
    mode: mode,
    gameId: gameId,
    playerName: playerName,
    relayBaseUrl: relayBaseUrl,
  );
  /// Rejoint une partie. `mode` est déduit du code quand il est absent.
  Future<bool> join({
    required String code,
    required String playerName,
    GameNetMode? mode,
  }) => _open(isHost: false, mode: mode, code: code, playerName: playerName);
  /// Relaie une charge JSON aux autres joueurs.
  Future<void> send(Map<String, dynamic> payload) async {
    final transport = _transport;
    if (transport == null || _role == null) {
      _error = _msgNoSession;
      return _notify();
    }
    try {
      await transport.send(payload);
    } catch (failure) {
      debugPrint('[game_net] envoi: $failure'); _error = _messageFor(failure); _notify();
    }
  }
  /// Ferme la partie (libère mDNS, point d'accès, sockets). Idempotent.
  Future<void> leave() => _teardown();
  @override
  void dispose() {
    _disposed = true;
    unawaited(_teardown(notify: false));
    _ownedBg?.dispose();
    _ownedBg = null;
    if (!_messages.isClosed) unawaited(_messages.close());
    super.dispose();
  }

  GameNetBackgroundService _ensureBg() {
    final bg = _injectedBg ?? (_ownedBg ??= GameNetBackgroundService());
    bg.onStopRequested = () {
      if (!_disposed) unawaited(leave());
    };
    bg.onAppResumed = _onAppResumed;
    return bg;
  }

  void _onAppResumed() {
    if (_disposed || !isActive || _role != GameNetRole.host) return;
    final transport = _transport;
    if (transport is RelayGameTransport) {
      transport.reconnectNow();
    }
  }

  String _notificationTitle() {
    final title = _gameTitle?.trim() ?? '';
    return title.isEmpty ? 'Partie hébergée' : 'Partie hébergée · $title';
  }

  String _notificationStatus() {
    final modeLabel = switch (_mode) {
      GameNetMode.relay => 'Relais public',
      GameNetMode.sharedWifi => 'Wi-Fi partagé',
      GameNetMode.hotspot => 'Point d’accès',
      GameNetMode.wifiDirect => 'Wi-Fi Direct',
    };
    final count = playerCount;
    return '$modeLabel · $count ${count > 1 ? 'joueurs' : 'joueur'}';
  }
  // --------------------------------------------------------------- interne

  Future<bool> _open({
    required bool isHost,
    required String playerName,
    GameNetMode? mode,
    String? code,
    String gameId = '',
    String? relayBaseUrl,
  }) async {
    await leave();
    final GameNetInvite? invite = isHost ? null : GameNetInvite.tryParse(code ?? '');
    if (!isHost && invite == null) {
      _error = _msgBadCode; _notify();
      return false;
    }
    _mode = mode ?? (invite == null ? GameNetMode.sharedWifi : _modeFor(invite.kind));
    _relayBaseUrl = relayBaseUrl;
    final transport = _buildTransport(_mode);
    _transport = transport;
    try {
      if (isHost) {
        _invite = await transport.host(gameId: gameId, playerName: playerName);
      } else {
        await transport.join(invite!, playerName: playerName);
        _invite = invite;
      }
    } catch (failure) {
      await _fail(failure);
      return false;
    }
    _role = isHost ? GameNetRole.host : GameNetRole.guest;
    _players = List<GameNetPeer>.unmodifiable(transport.peers);
    if (transport is HotspotGameTransport) _hubInfo = transport.hubInfo;
    _listen(transport);
    if (_mode != GameNetMode.relay) {
      await _startMdns(_invite);
    }
    if (isHost) {
      unawaited(
        _ensureBg().startHosting(
          title: _notificationTitle(),
          status: _notificationStatus(),
        ),
      );
    }
    _notify();
    return true;
  }
  GameNetTransport _buildTransport(GameNetMode mode) {
    final factory = _transportFactory;
    switch (mode) {
      case GameNetMode.hotspot:
        return HotspotGameTransport(webPageBuilder: _webPageBuilder);
      case GameNetMode.sharedWifi:
        if (factory != null) return factory(mode);
        // Le handler de page est posé ICI : la page doit être servie par le même
        // serveur HTTP que le WebSocket, sinon l'invité sans app reçoit 404.
        return LanGameTransport(webClient: _serveGuestPage);
      case GameNetMode.wifiDirect:
        return factory != null ? factory(mode) : createGameNetTransport(GameNetKind.wifiDirect);
      case GameNetMode.relay:
        if (factory != null) return factory(mode);
        return RelayGameTransport(
          baseUrl: _relayBaseUrl,
          pageBuilder: _relayPageBuilder,
        );
    }
  }
  /// Sert la page aux invités navigateur. Le jeton n'existe qu'APRÈS `host()`,
  /// d'où la résolution à chaque requête (le handler est posé avant).
  FutureOr<void> _serveGuestPage(HttpRequest request) async {
    final builder = _webPageBuilder;
    final token = _invite?.code.split('#').last ?? '';
    if (builder == null || token.isEmpty) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      await request.response.close();
      return;
    }
    await builder(token)(request);
  }

  static GameNetMode _modeFor(GameNetKind kind) => switch (kind) {
        GameNetKind.lan => GameNetMode.sharedWifi,
        GameNetKind.wifiDirect => GameNetMode.wifiDirect,
        GameNetKind.relay => GameNetMode.relay,
      };
  void _listen(GameNetTransport transport) {
    _sub = transport.events.listen(_onEvent, onError: (Object f) => debugPrint('[game_net] transport: $f'));
  }
  void _onEvent(GameNetEvent event) {
    if (_disposed) return;
    switch (event) {
      case GameNetPeersChanged():
        _players = List<GameNetPeer>.unmodifiable(event.peers);
        if (_role == GameNetRole.host) {
          final bg = _injectedBg ?? _ownedBg;
          if (bg != null) {
            unawaited(
              bg.updateHosting(
                title: _notificationTitle(),
                status: _notificationStatus(),
              ),
            );
          }
        }
        _notify();
      case GameNetMessageReceived():
        if (!_messages.isClosed) _messages.add(event);
      case GameNetClosed():
        _error = _closedMessage(event.reason);
        unawaited(_teardown(keepError: true));
    }
  }
  /// Best effort : un mDNS muet ne doit jamais empêcher d'héberger.
  Future<void> _startMdns(GameNetInvite? invite) async {
    final factory = _mdnsFactory;
    final parsed = invite == null ? null : _parseInvite(invite.code);
    if (factory == null || parsed == null) return;
    final GameNetMdnsBinding binding;
    try {
      binding = await factory(parsed.port, parsed.token);
    } catch (failure) {
      debugPrint('[game_net] mDNS indisponible, on reste en IP: $failure');
      return;
    }
    final url = binding.url ?? '';
    if (url.isEmpty) debugPrint('[game_net] mDNS sans URL, on reste en IP');
    if (url.isEmpty || _disposed || _transport == null) return _quiet('arrêt mDNS', binding.stop);
    _mdns = binding;
  }
  Future<void> _fail(Object failure) async {
    debugPrint('[game_net] échec de session: $failure'); _error = _messageFor(failure);
    await _teardown(keepError: true);
  }
  /// Ferme flux, mDNS puis transport ; sans notify pendant `dispose`.
  Future<void> _teardown({bool notify = true, bool keepError = false}) async {
    if (_tearingDown) return;
    final transport = _transport, mdns = _mdns, sub = _sub;
    if (transport == null && mdns == null && sub == null && _role == null) {
      if (!keepError && _error != null) { _error = null; if (notify) _notify(); }
      return;
    }
    _tearingDown = true;
    _transport = null; _mdns = null; _sub = null; _role = null; _invite = null;
    _hubInfo = null; _relayBaseUrl = null; _players = const <GameNetPeer>[];
    if (!keepError) _error = null;
    if (sub != null) await _quiet('flux', sub.cancel);
    if (mdns != null) await _quiet('mDNS', mdns.stop);
    if (transport != null) await _quiet('sortie', transport.leave);
    final bg = _injectedBg ?? _ownedBg;
    if (bg != null) await _quiet('bg', bg.stopHosting);
    _tearingDown = false;
    if (notify) _notify();
  }
  Future<void> _quiet(String label, Future<void> Function() action) async {
    try { await action(); } catch (failure) { debugPrint('[game_net] $label: $failure'); }
  }
  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }
  /// `hote:port#jeton` (LAN, hotspot), sinon `null` : un code Wi-Fi Direct décrit un groupe P2P.
  static ({String host, int port, String token})? _parseInvite(String code) {
    final hash = code.lastIndexOf('#');
    if (hash <= 0) return null;
    final hostPart = code.substring(0, hash).trim();
    final token = code.substring(hash + 1).trim();
    final colon = hostPart.lastIndexOf(':');
    if (colon <= 0) return null;
    final host = hostPart.substring(0, colon).trim();
    final port = int.tryParse(hostPart.substring(colon + 1).trim());
    if (host.isEmpty || token.isEmpty || port == null || port < 1 || port > 65535) return null;
    return (host: host, port: port, token: token);
  }
  static String _messageFor(Object failure) => switch (failure) {
        MissingPluginException() => _msgMissingBridge,
        GameNetException(:final code, :final message) => _errorMessages[code] ?? _orGeneric(message),
        PlatformException(:final code, :final message) => _errorMessages[code] ?? _orGeneric(message ?? ''),
        _ => _msgGeneric,
      };
  static String _orGeneric(String fallback) =>
      fallback.trim().isEmpty ? _msgGeneric : fallback.trim();
  static String _closedMessage(String? reason) {
    final message = _closedMessages[reason ?? ''];
    if (message != null) return message;
    final cause = reason?.trim() ?? '';
    return cause.isEmpty ? 'La partie est terminée.' : 'La partie est terminée ($cause).';
  }
}
/// Causes d'échec connues des transports, en français prêt à afficher.
const Map<String, String> _errorMessages = <String, String>{
  'port_busy': "Aucun port libre pour héberger la partie. Fermez l'autre partie en cours.",
  'host_unreachable': "Impossible de joindre l'hôte. Vérifiez le Wi-Fi, puis rescannez le QR.",
  'bad_invite': _msgBadCode,
  'peer_refused': "L'hôte a refusé la connexion : le code d'invitation ne correspond pas.",
  'hotspot_unavailable': "Le point d'accès local n'est pas disponible sur ce téléphone.",
  'hotspot_denied': "Autorisez la localisation pour créer le point d'accès du jeu.",
  'hotspot_busy': "Un autre point d'accès est déjà actif. Désactivez-le d'abord.",
  'hotspot_timeout': "Le point d'accès n'a pas démarré à temps. Réessayez.",
  'hotspot_no_ip': "Le point d'accès est actif mais son adresse est introuvable.",
  'hotspot_host_only': "Ce mode est réservé à l'hôte : les autres joueurs rejoignent son Wi-Fi puis ouvrent le lien du jeu.",
  'wifi_direct_unavailable': "Le Wi-Fi Direct n'est pas disponible sur ce téléphone.",
  'wifi_direct_denied': 'Autorisez la proximité pour utiliser le Wi-Fi Direct.',
  'wifi_direct_timeout': "Le groupe Wi-Fi Direct n'a pas répondu à temps. Réessayez.",
  'not_connected': 'La connexion avec les autres joueurs est interrompue.',
  'relay_no_url': "Indiquez l'adresse du relais public avant d'héberger à distance.",
  'relay_bad_url': 'Adresse du relais invalide (attendu http:// ou https://).',
  'relay_unreachable': 'Impossible de joindre le relais public. Vérifiez votre connexion Internet.',
  'relay_rate_limited': 'Trop de salles créées depuis cette adresse. Réessayez dans une minute.',
  'relay_capacity': 'Le relais public est complet pour le moment. Réessayez plus tard.',
  'relay_page_too_large': 'La page du mini-jeu dépasse la limite du relais (512 Kio).',
  'relay_error': 'Le relais public a renvoyé une erreur inattendue.',
  'room_full': 'Cette salle est déjà complète.',
};
/// Raisons de fermeture émises par les transports.
const Map<String, String> _closedMessages = <String, String>{
  'host_left': "L'hôte a fermé la partie.",
  'network_error': 'Connexion perdue. Vérifiez que le Wi-Fi est toujours actif.',
  'handshake_failed': "L'hôte a refusé la connexion : le code d'invitation ne correspond pas.",
  'peer_refused': "L'hôte a refusé la connexion : le code d'invitation ne correspond pas.",
  'room_full': 'Cette salle est déjà complète.',
  'room_expired': "La salle a expiré pour cause d'inactivité.",
  'message_too_large': 'Message trop volumineux refusé par le relais.',
  'left': 'La partie est terminée.',
  'closed': 'La partie est terminée.',
};
