/// Transport multijoueur LAN (option 2) : WebSocket sur le Wi-Fi local.
///
/// L'hôte ouvre un `HttpServer` (8766, puis 8767..8775 si le port est pris) et
/// n'accepte qu'un client porteur du jeton du QR ; l'app relaie, le jeu n'ouvre
/// aucune socket. Deux publics sur le même port : `GET /ws` → le WebSocket
/// ci-dessous (clients de l'app) ; tout le reste → `webClient` injecté (page
/// navigateur), 404 sinon. Rien du disque n'est jamais servi.
///
/// Trames JSON (`t` = type) : `{"t":"hello","name","token","game"}` puis
/// `{"t":"welcome","id"}` ; l'hôte diffuse `{"t":"players","players":[{id,name}]}` ;
/// `{"t":"msg","from","payload","to"?}` est relayé (`from` réécrit par l'hôte) ;
/// `{"t":"bye"}` ferme. `players` contient l'HÔTE en tête (id réservé `host`,
/// nommé par [hostName], marqué `"host":true`) puis les invités : l'hôte joue,
/// il doit donc compter dans la liste. Jeton invalide = close 1008
/// `peer_refused`, journalisée côté
/// hôte. Un seul QR : `code` = `hote:port#jeton`, un navigateur ouvre
/// `http://<ip>:<port>/?t=<jeton>` et parle le même protocole sur `/ws`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'game_net_transport.dart';

/// Sert les invités qui n'ont pas l'app (page HTML + shim WebSocket).
typedef GameNetWebHandler = FutureOr<void> Function(HttpRequest request);

const _firstPort = 8766, _lastPort = 8775, _hostPeerId = 'host';
const _handshake = Duration(seconds: 8), _connect = Duration(seconds: 6);
typedef _Guest = ({String name, WebSocket socket});

/// Session LAN : hôte (`host`) ou invité (`join`), jamais les deux.
class LanGameTransport implements GameNetTransport {
  LanGameTransport({this.hostAddressOverride, this.preferredPort, this.webClient});

  /// IP annoncée (Wi-Fi Direct y met l'IP du group owner) ; défaut : première
  /// IPv4 non-loopback de la machine.
  final String? hostAddressOverride;
  final int? preferredPort; // port souhaité (8766, le suivant s'il est pris)
  final GameNetWebHandler? webClient; // page des navigateurs ; null → 404

  /// Journal des refus d'appairage : l'UI/le support peut s'y brancher.
  static void Function(GameNetException error)? onPeerRefused;

  static final _random = Random.secure();
  final _events = StreamController<GameNetEvent>.broadcast();
  final _guests = <String, _Guest>{};
  HttpServer? _server;
  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  List<GameNetPeer> _peers = const <GameNetPeer>[];
  String _token = '', _myId = '', _hostName = '';
  int _nextGuest = 1;
  bool _hosting = false, _connected = false, _left = true;

  @override GameNetKind get kind => GameNetKind.lan;
  @override bool get isHost => _hosting;
  @override String get hostName => _hostName;
  @override bool get isConnected => _connected && !_left;
  @override Stream<GameNetEvent> get events => _events.stream;
  @override List<GameNetPeer> get peers => _hosting
      ? List.unmodifiable(_guests.entries.map((e) => GameNetPeer(id: e.key, name: e.value.name)))
      : _peers;

  @override Future<GameNetInvite> host({required String gameId, required String playerName, int? port}) async {
    await leave();
    final wanted = port ?? preferredPort ?? _firstPort;
    if (wanted < 1 || wanted > 65535) throw const GameNetException('bad_invite', 'Port hors plage: 1..65535');
    final address = await _advertisedAddress();
    final last = wanted > _lastPort ? wanted : _lastPort;
    HttpServer? server;
    var bound = wanted;
    for (var p = wanted; p <= last && server == null; p++) {
      try { server = await HttpServer.bind(InternetAddress.anyIPv4, p); bound = p; }
      on SocketException { /* port occupé : on essaie le suivant */ }
    }
    if (server == null) throw GameNetException('port_busy', 'Aucun port libre entre $wanted et $last');
    _hosting = true; _connected = true; _left = false; _server = server;
    _hostName = playerName; _token = _newToken(); _nextGuest = 1;
    _guests.clear(); _peers = const <GameNetPeer>[];
    server.listen(_accept, onError: (Object e) => debugPrint('[game_net] serveur: $e'));
    return GameNetInvite(kind: GameNetKind.lan, code: '$address:$bound#$_token', hostName: playerName, gameId: gameId);
  }

  @override Future<void> join(GameNetInvite invite, {required String playerName}) async {
    await leave();
    if (invite.kind != GameNetKind.lan) throw const GameNetException('bad_invite', 'Invitation non LAN');
    final target = _parseCode(invite.code); final WebSocket socket;
    try { socket = await WebSocket.connect('ws://${target.host}:${target.port}/ws').timeout(_connect); }
    catch (error) { throw GameNetException('host_unreachable', 'Connexion impossible: $error'); }
    _hosting = false; _left = false; _socket = socket; _hostName = invite.hostName;
    final ready = Completer<String>();
    _socketSub = socket.listen(
      (dynamic data) {
        final frame = data is String ? tryDecodeJson(data) : null;
        if (frame == null) return;
        if (ready.isCompleted) return _onHostFrame(frame);
        if (frame['t'] != 'welcome') return;
        _myId = frame['id']?.toString() ?? ''; _connected = true; ready.complete(_myId);
      },
      onDone: () { if (!ready.isCompleted) ready.complete(''); _shutdown(socket.closeReason ?? 'handshake_failed'); },
      onError: (Object error) { debugPrint('[game_net] invité: $error'); if (!ready.isCompleted) ready.complete(''); _shutdown('network_error'); },
    );
    socket.add(encodeJson({'t': 'hello', 'name': playerName, 'token': target.token, 'game': invite.gameId}));
    final id = await ready.future.timeout(_connect, onTimeout: () => '');
    if (id.isNotEmpty || _left) return; // refus/coupure : GameNetClosed déjà émis
    _shutdown('host_unreachable');
    throw const GameNetException('host_unreachable', "L'hôte n'a pas répondu");
  }

  @override Future<void> send(Map<String, dynamic> payload, {String? toPeerId}) async {
    if (_left) throw const GameNetException('not_connected', 'Session terminée');
    if (!_hosting) {
      final socket = _socket;
      if (socket == null || !_connected) throw const GameNetException('not_connected', 'Aucun hôte connecté');
      socket.add(encodeJson({'t': 'msg', 'from': _myId, 'payload': payload, 'to': ?toPeerId}));
      return;
    }
    if (_server == null) throw const GameNetException('not_connected', 'Aucune partie hébergée');
    final frame = encodeJson({'t': 'msg', 'from': _hostPeerId, 'payload': payload});
    if (toPeerId == null) { for (final g in _guests.values) { g.socket.add(frame); } return; }
    final target = _guests[toPeerId];
    if (target == null) throw GameNetException('not_connected', 'Pair inconnu: $toPeerId');
    target.socket.add(frame);
  }

  @override Future<void> leave() async {
    if (_left) return;
    _left = true; _connected = false;
    final bye = encodeJson({'t': 'bye', 'reason': 'host_left'});
    for (final guest in _guests.values) {
      if (_hosting) { try { guest.socket.add(bye); } catch (_) { /* déjà morte */ } }
      _closeQuietly(guest.socket);
    }
    _guests.clear(); final socket = _socket; _socket = null; if (socket != null) _closeQuietly(socket);
    final sub = _socketSub; _socketSub = null; await sub?.cancel();
    final server = _server; _server = null; await server?.close(force: true);
    _hosting = false; _myId = ''; _peers = const <GameNetPeer>[];
    _emit(const GameNetClosed(reason: 'left'));
  }

  Future<void> _accept(HttpRequest request) async {
    if (request.uri.path != '/ws') {
      final handler = webClient;
      if (handler == null) { _reply(request, HttpStatus.notFound); return; }
      try { await handler(request); }
      catch (error) { debugPrint('[game_net] webClient: $error'); _reply(request, HttpStatus.internalServerError); }
      return;
    }
    final WebSocket socket;
    try { socket = await WebSocketTransformer.upgrade(request); }
    catch (error) { debugPrint('[game_net] upgrade refusé: $error'); _reply(request, HttpStatus.badRequest); return; }
    try { _trackGuest(socket); }
    catch (error) { debugPrint('[game_net] poignée de main: $error'); _closeQuietly(socket); }
  }

  /// 404/400/500 minimal : jamais de stack trace vers le client.
  void _reply(HttpRequest request, int status) {
    try {
      final response = request.response..statusCode = status..headers.contentType = ContentType.text;
      response.write(status == HttpStatus.notFound ? 'Aucun client web ici' : 'Erreur');
      unawaited(response.close());
    } catch (_) { /* réponse déjà engagée */ }
  }

  void _trackGuest(WebSocket socket) {
    var welcomed = false, done = false, id = '';
    _Guest? guest;

    void refuse(String cause) {
      done = true;
      final error = GameNetException('peer_refused', 'Appairage refusé ($cause)');
      onPeerRefused?.call(error);
      debugPrint('[game_net] $error');
      _closeQuietly(socket, WebSocketStatus.policyViolation, 'peer_refused');
    }

    final timer = Timer(_handshake, () { if (!welcomed) refuse('hello absent'); });
    socket.listen(
      (dynamic data) {
        if (done) return;
        final frame = data is String ? tryDecodeJson(data) : null;
        if (!welcomed) {
          if (frame == null || frame['t'] != 'hello') { refuse('hello invalide'); return; }
          if (frame['token']?.toString() != _token) { refuse('jeton invalide'); return; }
          id = 'g${_nextGuest++}';
          final resolvedName = _uniqueGuestName(frame['name']);
          guest = (name: resolvedName, socket: socket);
          _guests[id] = guest!;
          welcomed = true; timer.cancel();
          socket.add(encodeJson({'t': 'welcome', 'id': id, 'name': resolvedName}));
          _broadcastPlayers();
          return;
        }
        _onGuestFrame(id, frame);
      },
      onDone: () { timer.cancel(); if (guest != null) _dropGuest(id); },
      onError: (Object error) { timer.cancel(); debugPrint('[game_net] client: $error'); if (guest != null) _dropGuest(id); },
    );
  }

  void _onGuestFrame(String fromId, Map<String, dynamic>? frame) {
    if (frame == null) return;
    switch (frame['t']) {
      case 'msg':
        final payload = frame['payload'];
        if (payload is! Map<String, dynamic>) return;
        final to = frame['to']?.toString() ?? '';
        _emit(GameNetMessageReceived(fromPeerId: fromId, payload: payload));
        final relay = encodeJson({'t': 'msg', 'from': fromId, 'payload': payload});
        for (final entry in _guests.entries) {
          if (entry.key == fromId || (to.isNotEmpty && entry.key != to)) continue;
          entry.value.socket.add(relay);
        }
      case 'rename':
        final existing = _guests[fromId];
        if (existing == null) return;
        final resolvedName = _uniqueGuestName(frame['name'], ignoreId: fromId);
        _guests[fromId] = (name: resolvedName, socket: existing.socket);
        existing.socket.add(encodeJson({
          't': 'renamed',
          'id': fromId,
          'name': resolvedName,
        }));
        _broadcastPlayers();
      case 'bye':
        _dropGuest(fromId);
    }
  }

  void _dropGuest(String id) {
    final guest = _guests.remove(id);
    if (guest == null) return;
    _closeQuietly(guest.socket); _broadcastPlayers();
  }

  void _broadcastPlayers() {
    // L'hôte JOUE aussi : il figure donc dans la liste, marqué `host`, sinon la
    // page invitée affiche « 1 joueur » alors qu'ils sont deux.
    final roster = <Map<String, Object>>[
      {'id': _hostPeerId, 'name': _hostName, 'host': true},
      for (final e in _guests.entries) {'id': e.key, 'name': e.value.name},
    ];
    final frame = encodeJson({'t': 'players', 'players': roster});
    for (final guest in _guests.values) { guest.socket.add(frame); }
    _emit(GameNetPeersChanged(peers));
  }

  void _onHostFrame(Map<String, dynamic> frame) {
    final payload = frame['payload'];
    switch (frame['t']) {
      case 'players':
        final raw = frame['players'];
        if (raw is! List) return;
        final next = <GameNetPeer>[];
        for (final entry in raw.whereType<Map>()) {
          final id = entry['id']?.toString() ?? '';
          final name = entry['name']?.toString().trim() ?? '';
          if (id == _hostPeerId && name.isNotEmpty) _hostName = name;
          if (_isOther(id)) {
            next.add(GameNetPeer(id: id, name: name.isEmpty ? 'joueur' : name));
          }
        }
        _peers = List<GameNetPeer>.unmodifiable(next);
        _emit(GameNetPeersChanged(_peers));
      case 'msg':
        if (payload is Map<String, dynamic>) {
          _emit(GameNetMessageReceived(fromPeerId: frame['from']?.toString() ?? _hostPeerId, payload: payload));
        }
      case 'bye':
        _shutdown(frame['reason']?.toString() ?? 'host_left');
    }
  }

  /// Vrai pour tout pair AUTRE que soi — l'hôte compris : il joue lui aussi.
  bool _isOther(String id) => id.isNotEmpty && id != _myId;

  void _shutdown(String reason) {
    if (_left) return;
    _left = true; _connected = false; _peers = const <GameNetPeer>[];
    final socket = _socket; _socket = null; if (socket != null) _closeQuietly(socket);
    _emit(GameNetClosed(reason: reason));
  }

  void _emit(GameNetEvent event) { if (!_events.isClosed) _events.add(event); }

  void _closeQuietly(WebSocket socket, [int code = WebSocketStatus.normalClosure, String? reason]) {
    try { unawaited(socket.close(code, reason)); } catch (_) { /* déjà fermé */ }
  }

  Future<String> _advertisedAddress() async {
    final override = hostAddressOverride?.trim(); if (override != null && override.isNotEmpty) return override;
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLinkLocal: false);
      for (final address in interfaces.expand((i) => i.addresses)) { if (!address.isLoopback) return address.address; }
    } on SocketException catch (error) { debugPrint('[game_net] interfaces: $error'); }
    throw const GameNetException('host_unreachable', 'Aucune IPv4 locale pour le Wi-Fi');
  }

  static String _newToken() => String.fromCharCodes(List.generate(6, (_) => _hex(_random.nextInt(16))));
  static int _hex(int n) => n < 10 ? 48 + n : 87 + n; // 0-9 puis a-f

  String _uniqueGuestName(dynamic raw, {String? ignoreId}) {
    final base = _cleanName(raw);
    bool isTaken(String candidate) {
      final needle = candidate.toLowerCase();
      if (_hostName.trim().toLowerCase() == needle) return true;
      return _guests.entries.any(
        (e) => e.key != ignoreId && e.value.name.toLowerCase() == needle,
      );
    }

    if (!isTaken(base)) return base;
    for (var n = 2; n <= 999; n++) {
      final suffix = ' $n';
      final maxStem = (40 - suffix.length).clamp(0, 40);
      final stem = (base.length <= maxStem ? base : base.substring(0, maxStem))
          .trimRight();
      final candidate = '$stem$suffix';
      if (!isTaken(candidate)) return candidate;
    }
    return base;
  }

  static String _cleanName(dynamic raw) {
    final name = raw?.toString().trim() ?? '';
    return name.isEmpty ? 'joueur' : (name.length <= 40 ? name : name.substring(0, 40));
  }

  ({String host, int port, String token}) _parseCode(String code) {
    final hash = code.lastIndexOf('#');
    final hostPart = hash > 0 ? code.substring(0, hash).trim() : '';
    final token = hash > 0 ? code.substring(hash + 1).trim().toLowerCase() : '';
    final colon = hostPart.lastIndexOf(':');
    final host = colon > 0 ? hostPart.substring(0, colon) : '';
    final port = colon > 0 ? int.tryParse(hostPart.substring(colon + 1)) : null;
    if (host.isEmpty || port == null || port < 1 || port > 65535) {
      throw const GameNetException('bad_invite', 'Code invalide: hote:port#jeton');
    }
    if (!RegExp(r'^[0-9a-f]{6}$').hasMatch(token)) throw const GameNetException('bad_invite', 'Jeton invalide (6 hex)');
    return (host: host, port: port, token: token);
  }
}
