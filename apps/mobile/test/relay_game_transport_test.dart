import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/game_net/game_net_transport.dart';
import 'package:noklyr/data/services/game_net/relay_game_transport.dart';

const _t = Duration(seconds: 5);
const _settle = Duration(milliseconds: 120);

class _FakeRelayServer {
  _FakeRelayServer._(this._server) : port = _server.port;

  final HttpServer _server;
  final int port;
  final Map<String, _Room> rooms = <String, _Room>{};
  int? forceCreateStatus;
  String? forceCreateCode;
  int maxPageBytes = 512 * 1024;
  bool forceRoomFull = false;
  int roomSeq = 1;

  String get baseUrl => 'http://127.0.0.1:$port';

  static Future<_FakeRelayServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final relay = _FakeRelayServer._(server);
    server.listen(relay._handle);
    addTearDown(relay.close);
    return relay;
  }

  Future<void> close() async {
    for (final room in rooms.values) {
      await room.closeAll();
    }
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest req) async {
    final path = req.uri.path;
    if (req.method == 'POST' && path == '/v1/rooms') {
      final raw = await utf8.decoder.bind(req).join();
      final body = tryDecodeJson(raw) ?? const <String, dynamic>{};
      if (forceCreateStatus != null) {
        _json(req, forceCreateStatus!, {
          'error': {
            'code': forceCreateCode ?? 'error',
            'message': 'refus simulé',
          },
        });
        return;
      }
      final id = 'ROOM${roomSeq++}';
      final room = _Room(
        id: id,
        hostName: body['hostName']?.toString() ?? 'Hôte',
        hostToken: 'ht-$id-secret',
        guestToken: 'gt-$id-secret',
      );
      rooms[id] = room;
      _json(req, HttpStatus.created, {
        'roomId': id,
        'hostToken': room.hostToken,
        'guestToken': room.guestToken,
        'joinUrl': '$baseUrl/r/$id?t=${room.guestToken}',
      });
      return;
    }

    final putMatch = RegExp(r'^/v1/rooms/([^/]+)/page$').firstMatch(path);
    if (req.method == 'PUT' && putMatch != null) {
      final room = rooms[putMatch.group(1)!];
      if (room == null) {
        _json(req, 404, {'error': {'code': 'room_not_found', 'message': 'inconnue'}});
        return;
      }
      final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
      if (auth != 'Bearer ${room.hostToken}') {
        _json(req, 403, {'error': {'code': 'room_forbidden', 'message': 'interdit'}});
        return;
      }
      final bytes = await req.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      if (bytes.length > maxPageBytes) {
        _json(req, 413, {'error': {'code': 'page_too_large', 'message': 'trop gros'}});
        return;
      }
      room.pageHtml = utf8.decode(bytes);
      req.response.statusCode = HttpStatus.noContent;
      await req.response.close();
      return;
    }

    final getMatch = RegExp(r'^/r/([^/]+)$').firstMatch(path);
    if (req.method == 'GET' && getMatch != null) {
      final room = rooms[getMatch.group(1)!];
      if (room == null) {
        _json(req, 404, {'error': {'code': 'room_not_found', 'message': 'inconnue'}});
        return;
      }
      if (req.uri.queryParameters['t'] != room.guestToken) {
        _json(req, 403, {'error': {'code': 'room_forbidden', 'message': 'interdit'}});
        return;
      }
      req.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.html
        ..write(room.pageHtml ?? '');
      await req.response.close();
      return;
    }

    final wsMatch = RegExp(r'^/v1/rooms/([^/]+)/ws$').firstMatch(path);
    if (req.method == 'GET' && wsMatch != null) {
      final socket = await WebSocketTransformer.upgrade(req);
      final room = rooms[wsMatch.group(1)!];
      final ht = req.uri.queryParameters['ht'] ?? '';
      final t = req.uri.queryParameters['t'] ?? '';
      if (room == null) {
        await socket.close(1008, 'peer_refused');
        return;
      }
      if (ht.isNotEmpty) {
        if (ht != room.hostToken) {
          await socket.close(1008, 'peer_refused');
          return;
        }
        room.attachHost(socket);
        return;
      }
      if (t != room.guestToken) {
        await socket.close(1008, 'peer_refused');
        return;
      }
      if (forceRoomFull) {
        await socket.close(1008, 'room_full');
        return;
      }
      room.attachGuest(socket);
      return;
    }

    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
  }

  static void _json(HttpRequest req, int status, Map<String, Object?> data) {
    req.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(data));
    unawaited(req.response.close());
  }
}

class _Room {
  _Room({
    required this.id,
    required this.hostName,
    required this.hostToken,
    required this.guestToken,
  });

  final String id;
  final String hostName;
  final String hostToken;
  final String guestToken;
  String? pageHtml;
  WebSocket? host;
  bool keepRoomOnHostDrop = false;
  final Map<String, ({String name, WebSocket socket})> guests = {};
  int nextGuest = 1;

  void attachHost(WebSocket socket) {
    host = socket;
    socket.add(encodeJson({'t': 'welcome', 'id': 'host'}));
    _broadcastPlayers();
    socket.listen(
      (dynamic data) => _onFrame('host', data),
      onDone: () {
        if (keepRoomOnHostDrop) {
          if (identical(host, socket)) host = null;
          return;
        }
        unawaited(closeAll());
      },
      onError: (_) {
        if (keepRoomOnHostDrop) {
          if (identical(host, socket)) host = null;
          return;
        }
        unawaited(closeAll());
      },
    );
  }

  void attachGuest(WebSocket socket) {
    var welcomed = false;
    var id = '';
    socket.listen(
      (dynamic data) {
        if (!welcomed) {
          final frame = data is String ? tryDecodeJson(data) : null;
          if (frame == null || frame['t'] != 'hello') return;
          id = 'g${nextGuest++}';
          final name = frame['name']?.toString().trim() ?? 'joueur';
          guests[id] = (name: name.isEmpty ? 'joueur' : name, socket: socket);
          welcomed = true;
          socket.add(encodeJson({'t': 'welcome', 'id': id}));
          _broadcastPlayers();
          return;
        }
        _onFrame(id, data);
      },
      onDone: () {
        if (id.isNotEmpty && guests.remove(id) != null) {
          _broadcastPlayers();
        }
      },
      onError: (_) {
        if (id.isNotEmpty && guests.remove(id) != null) {
          _broadcastPlayers();
        }
      },
    );
  }

  void _onFrame(String from, dynamic data) {
    final frame = data is String ? tryDecodeJson(data) : null;
    if (frame == null) return;
    if (frame['t'] == 'bye') {
      if (from == 'host') {
        unawaited(closeAll());
      } else {
        if (guests.remove(from) != null) _broadcastPlayers();
      }
      return;
    }
    if (frame['t'] != 'msg') return;
    final payload = frame['payload'];
    if (payload is! Map<String, dynamic>) return;
    final to = frame['to']?.toString();
    final out = encodeJson({'t': 'msg', 'from': from, 'payload': payload});
    if (to != null && to.isNotEmpty) {
      if (to == from) return;
      if (to == 'host') {
        host?.add(out);
      } else {
        guests[to]?.socket.add(out);
      }
      return;
    }
    if (from != 'host') host?.add(out);
    for (final entry in guests.entries) {
      if (entry.key != from) entry.value.socket.add(out);
    }
  }

  void _broadcastPlayers() {
    final roster = <Map<String, Object>>[
      {'id': 'host', 'name': hostName, 'host': true},
      for (final e in guests.entries) {'id': e.key, 'name': e.value.name},
    ];
    final frame = encodeJson({'t': 'players', 'players': roster});
    host?.add(frame);
    for (final g in guests.values) {
      g.socket.add(frame);
    }
  }

  Future<void> closeAll() async {
    final bye = encodeJson({'t': 'bye', 'reason': 'host_left'});
    final list = guests.values.toList();
    guests.clear();
    for (final g in list) {
      try {
        g.socket.add(bye);
        await g.socket.close(1000, 'host_left');
      } catch (_) {}
    }
    final h = host;
    host = null;
    if (h != null) {
      try {
        await h.close(1000, 'host_left');
      } catch (_) {}
    }
  }
}

class _Peer {
  _Peer(this.t) {
    _sub = t.events.listen(_events.add);
    addTearDown(t.leave);
    addTearDown(_sub.cancel);
  }

  final RelayGameTransport t;
  final List<GameNetEvent> _events = [];
  late final StreamSubscription<GameNetEvent> _sub;

  List<GameNetMessageReceived> get messages =>
      _events.whereType<GameNetMessageReceived>().toList();

  Future<T> waitFor<T extends GameNetEvent>({
    bool Function(T event)? where,
  }) async {
    final deadline = DateTime.now().add(_t);
    while (DateTime.now().isBefore(deadline)) {
      for (final event in _events.whereType<T>()) {
        if (where == null || where(event)) return event;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('Aucun $T en ${_t.inSeconds}s (reçu: ${_events.map((e) => e.runtimeType).toList()})');
  }
}

Future<({int status, String body})> _get(String url) async {
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    final req = await client.getUrl(Uri.parse(url)).timeout(_t);
    final res = await req.close().timeout(_t);
    return (
      status: res.statusCode,
      body: await res.transform(utf8.decoder).join().timeout(_t),
    );
  } finally {
    client.close(force: true);
  }
}

void main() {
  final previousOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = previousOverrides);

  test('(a) host() crée la salle, publie la page, ouvre WS et renvoie joinUrl',
      () async {
    final server = await _FakeRelayServer.start();
    final host = _Peer(RelayGameTransport(
      baseUrl: server.baseUrl,
      pageBuilder: (roomId, guestToken) =>
          '<html><body>room:$roomId</body></html>',
    ));

    final invite = await host.t.host(gameId: 'duel', playerName: 'Ana');
    expect(invite.kind, GameNetKind.relay);
    expect(invite.hostName, 'Ana');
    expect(invite.gameId, 'duel');
    expect(invite.code, startsWith('${server.baseUrl}/r/ROOM'));
    expect(host.t.isHost, isTrue);
    expect(host.t.isConnected, isTrue);

    final page = await _get(invite.code);
    expect(page.status, 200);
    expect(page.body, contains('room:ROOM1'));

    final forbidden = await _get(invite.code.split('?').first);
    expect(forbidden.status, 403);
  });

  test('(b) deux joueurs : présence cohérente, broadcast, ciblé et leave',
      () async {
    final server = await _FakeRelayServer.start();
    final host = _Peer(RelayGameTransport(baseUrl: server.baseUrl));
    final invite = await host.t.host(gameId: 'duel', playerName: 'Ana');

    final bob = _Peer(RelayGameTransport());
    await bob.t.join(invite, playerName: 'Bob');

    // Join aussi par URL directe collée via tryParse.
    final parsed = GameNetInvite.tryParse(invite.code)!;
    final carol = _Peer(RelayGameTransport());
    await carol.t.join(parsed, playerName: 'Carol');

    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 2);
    expect(host.t.peers.map((p) => p.name), ['Bob', 'Carol']);
    await bob.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 2);
    expect(bob.t.peers.any((p) => p.id == 'host' && p.name == 'Ana'), isTrue);
    expect(bob.t.peers.any((p) => p.name == 'Carol'), isTrue);

    // Broadcast invité → hôte + autre invité.
    await bob.t.send({'t': 'react', 'ms': 42});
    final atHost = await host.waitFor<GameNetMessageReceived>(
      where: (m) => m.payload['ms'] == 42,
    );
    final atCarol = await carol.waitFor<GameNetMessageReceived>(
      where: (m) => m.payload['ms'] == 42,
    );
    expect(atHost.fromPeerId, 'g1');
    expect(atCarol.fromPeerId, 'g1');
    expect(bob.messages, isEmpty);

    // Envoi ciblé hôte → Bob uniquement.
    await host.t.send({'t': 'secret'}, toPeerId: 'g1');
    final atBob = await bob.waitFor<GameNetMessageReceived>(
      where: (m) => m.payload['t'] == 'secret',
    );
    expect(atBob.fromPeerId, 'host');
    await Future<void>.delayed(_settle);
    expect(carol.messages.where((m) => m.payload['t'] == 'secret'), isEmpty);

    // leave() idempotent + fermeture des invités.
    await host.t.leave();
    await host.t.leave();
    await bob.waitFor<GameNetClosed>();
    expect(host.t.isConnected, isFalse);
  });

  test('(c) erreurs typées : URL, 429, 413, 1008 peer_refused/room_full, injoignable',
      () async {
    await expectLater(
      RelayGameTransport(baseUrl: '').host(gameId: 'g', playerName: 'Ana'),
      throwsA(isA<GameNetException>().having((e) => e.code, 'code', 'relay_no_url')),
    );
    await expectLater(
      RelayGameTransport(baseUrl: 'ftp://bad').host(gameId: 'g', playerName: 'Ana'),
      throwsA(isA<GameNetException>().having((e) => e.code, 'code', 'relay_bad_url')),
    );

    final server = await _FakeRelayServer.start();
    server.forceCreateStatus = 429;
    server.forceCreateCode = 'rate_limited';
    await expectLater(
      RelayGameTransport(baseUrl: server.baseUrl)
          .host(gameId: 'g', playerName: 'Ana'),
      throwsA(isA<GameNetException>()
          .having((e) => e.code, 'code', 'relay_rate_limited')),
    );

    server.forceCreateStatus = null;
    server.maxPageBytes = 10;
    await expectLater(
      RelayGameTransport(
        baseUrl: server.baseUrl,
        pageBuilder: (_, _) => '0123456789abcdef',
      ).host(gameId: 'g', playerName: 'Ana'),
      throwsA(isA<GameNetException>()
          .having((e) => e.code, 'code', 'relay_page_too_large')),
    );

    server.maxPageBytes = 512 * 1024;
    final host = _Peer(RelayGameTransport(baseUrl: server.baseUrl));
    final invite = await host.t.host(gameId: 'g', playerName: 'Ana');

    await expectLater(
      RelayGameTransport().join(
        GameNetInvite(
          kind: GameNetKind.relay,
          code: '${server.baseUrl}/r/ROOM1?t=wrong',
          hostName: 'Ana',
          gameId: 'g',
        ),
        playerName: 'Mallory',
      ),
      throwsA(isA<GameNetException>().having((e) => e.code, 'code', 'peer_refused')),
    );

    server.forceRoomFull = true;
    await expectLater(
      RelayGameTransport().join(invite, playerName: 'Late'),
      throwsA(isA<GameNetException>().having((e) => e.code, 'code', 'room_full')),
    );

    // Serveur fermé → relay_unreachable.
    await server.close();
    await expectLater(
      RelayGameTransport(baseUrl: server.baseUrl)
          .host(gameId: 'g', playerName: 'Ana'),
      throwsA(isA<GameNetException>()
          .having((e) => e.code, 'code', 'relay_unreachable')),
    );
  });

  test('(d) GameNetInvite.tryParse accepte noklyr-mp relay et URL directe /r/',
      () {
    final jsonInvite = GameNetInvite(
      kind: GameNetKind.relay,
      code: 'https://relay.example/r/ABC123?t=0123456789abcdef',
      hostName: 'Ana',
      gameId: 'duel',
    );
    final decoded = GameNetInvite.tryParse(jsonInvite.encode());
    expect(decoded, isNotNull);
    expect(decoded!.kind, GameNetKind.relay);
    expect(decoded.code, jsonInvite.code);

    final direct = GameNetInvite.tryParse(
      '  https://relay.example/r/ABC123?t=0123456789abcdef  ',
    );
    expect(direct, isNotNull);
    expect(direct!.kind, GameNetKind.relay);
    expect(direct.hostName, 'relay.example');
    expect(direct.code, 'https://relay.example/r/ABC123?t=0123456789abcdef');

    expect(GameNetInvite.tryParse('https://relay.example/r/ABC123'), isNull);
    expect(GameNetInvite.tryParse('https://relay.example/autre?t=abc'), isNull);
  });

  test('(e) hôte se reconnecte automatiquement après coupure transitoire sans fermer la partie',
      () async {
    final server = await _FakeRelayServer.start();
    final transport = RelayGameTransport(
      baseUrl: server.baseUrl,
      reconnectDelays: const [
        Duration(milliseconds: 20),
        Duration(milliseconds: 40),
        Duration(milliseconds: 80),
      ],
    );
    final closedEvents = <GameNetClosed>[];
    final msgs = <GameNetMessageReceived>[];
    final sub = transport.events.listen((e) {
      if (e is GameNetClosed) closedEvents.add(e);
      if (e is GameNetMessageReceived) msgs.add(e);
    });
    addTearDown(sub.cancel);
    addTearDown(transport.leave);

    final invite = await transport.host(gameId: 'duel', playerName: 'Ana');
    final room = server.rooms['ROOM1']!..keepRoomOnHostDrop = true;
    final bob = _Peer(RelayGameTransport());
    await bob.t.join(invite, playerName: 'Bob');

    // Simule une perte de socket côté Android pendant que la salle reste ouverte.
    final initialSocket = room.host!;
    await initialSocket.close(1001, 'going_away');

    // Attend la reconnexion automatique sur une NOUVELLE socket.
    final deadline = DateTime.now().add(_t);
    while ((identical(room.host, initialSocket) ||
            room.host == null ||
            !transport.isConnected) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    expect(identical(room.host, initialSocket), isFalse);
    expect(transport.isConnected, isTrue);
    expect(closedEvents, isEmpty);

    await bob.t.send({'t': 'ping', 'ok': 1});
    final pollEnd = DateTime.now().add(_t);
    while (msgs.isEmpty && DateTime.now().isBefore(pollEnd)) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    expect(msgs.any((m) => m.payload['ok'] == 1), isTrue);
  });

  test('(f) leave() annule immédiatement une reconnexion en cours', () async {
    final server = await _FakeRelayServer.start();
    final transport = RelayGameTransport(
      baseUrl: server.baseUrl,
      reconnectDelays: const [Duration(seconds: 5)],
    );
    final closed = <GameNetClosed>[];
    final sub = transport.events.listen((e) {
      if (e is GameNetClosed) closed.add(e);
    });
    addTearDown(sub.cancel);

    await transport.host(gameId: 'duel', playerName: 'Ana');
    final room = server.rooms['ROOM1']!..keepRoomOnHostDrop = true;
    await room.host!.close(4000, 'network_drop');
    await Future<void>.delayed(const Duration(milliseconds: 40));

    await transport.leave();
    await pumpEventQueue();
    expect(closed.map((e) => e.reason).toList(), ['left']);
    expect(transport.isConnected, isFalse);
  });

  test('(g) fermeture 1008 peer_refused côté hôte ne boucle pas en reconnexion',
      () async {
    final server = await _FakeRelayServer.start();
    final transport = RelayGameTransport(
      baseUrl: server.baseUrl,
      reconnectDelays: const [Duration(milliseconds: 20)],
    );
    final closed = <GameNetClosed>[];
    final sub = transport.events.listen((e) {
      if (e is GameNetClosed) closed.add(e);
    });
    addTearDown(sub.cancel);
    addTearDown(transport.leave);

    await transport.host(gameId: 'duel', playerName: 'Ana');
    final room = server.rooms['ROOM1']!..keepRoomOnHostDrop = true;
    await room.host!.close(1008, 'peer_refused');

    final deadline = DateTime.now().add(_t);
    while (closed.isEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    expect(closed.single.reason, 'peer_refused');
    expect(transport.isConnected, isFalse);
  });
}
