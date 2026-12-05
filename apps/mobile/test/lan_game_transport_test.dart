import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/game_net/game_net_transport.dart';
import 'package:noklyr/data/services/game_net/lan_game_transport.dart';

/// Toutes les attentes sont bornées : aucun test ne peut pendre.
const _t = Duration(seconds: 5);
const _settle = Duration(milliseconds: 200);

int _portOf(GameNetInvite invite) => int.parse(invite.code.split('#').first.split(':').last);

String _tokenOf(GameNetInvite invite) => invite.code.split('#').last;

/// Jeton de même format mais faux (jamais égal au vrai).
String _forge(String code) {
  final cut = code.lastIndexOf('#');
  final wrong = code
      .substring(cut + 1)
      .split('')
      .map((c) => ((int.parse(c, radix: 16) + 1) % 16).toRadixString(16))
      .join();
  return '${code.substring(0, cut)}#$wrong';
}

/// Un téléphone de test : transport + collecte d'événements + nettoyage.
class _Peer {
  _Peer({int? port, GameNetWebHandler? web})
    : t = LanGameTransport(hostAddressOverride: '127.0.0.1', preferredPort: port, webClient: web) {
    _sub = t.events.listen(_events.add);
    addTearDown(t.leave);
    addTearDown(_sub.cancel);
  }

  final LanGameTransport t;
  final List<GameNetEvent> _events = [];
  late final StreamSubscription<GameNetEvent> _sub;

  List<GameNetEvent> get events => List.unmodifiable(_events);
  List<GameNetMessageReceived> get messages =>
      _events.whereType<GameNetMessageReceived>().toList();
  List<GameNetPeer> get peers => t.peers;
  bool get connected => t.isConnected;

  Future<GameNetInvite> host({String game = 'pong', String name = 'Alice', int? port}) =>
      t.host(gameId: game, playerName: name, port: port).timeout(_t);

  Future<void> join(GameNetInvite invite, {String name = 'Bob'}) =>
      t.join(invite, playerName: name).timeout(_t);

  Future<void> send(Map<String, dynamic> payload, {String? to}) =>
      t.send(payload, toPeerId: to).timeout(_t);

  Future<T> waitFor<T extends GameNetEvent>({
    bool Function(T event)? where,
    Duration timeout = _t,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      for (final event in _events.whereType<T>()) {
        if (where == null || where(event)) return event;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('Aucun $T en ${timeout.inSeconds}s (reçu: ${_events.map((e) => e.runtimeType).toList()})');
  }
}

/// GET HTTP direct (sans proxy) : imite un navigateur sur le même Wi-Fi.
/// `flutter_test` installe un `HttpClient` bouchonné (400) : on rétablit un
/// client réel le temps de la requête — le serveur testé, lui, est bien réel.
Future<({int status, String body})> _get(String url) async {
  final mocked = HttpOverrides.current;
  HttpOverrides.global = null;
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    final request = await client.getUrl(Uri.parse(url)).timeout(_t);
    final response = await request.close().timeout(_t);
    final body = await response.transform(utf8.decoder).join().timeout(_t);
    return (status: response.statusCode, body: body);
  } finally {
    client.close(force: true);
    HttpOverrides.global = mocked;
  }
}

void main() {
  test('hôte + invité : pairs à jour des deux côtés', () async {
    final host = _Peer();
    final guest = _Peer();
    final invite = await host.host();
    expect(invite.kind, GameNetKind.lan);
    expect(invite.hostName, 'Alice');
    expect(invite.gameId, 'pong');
    expect(invite.code, matches(RegExp(r'^127\.0\.0\.1:\d{4,5}#[0-9a-f]{6}$')));
    expect(_portOf(invite), inInclusiveRange(8766, 8775));

    await guest.join(invite, name: 'Bob');
    expect(host.t.isHost, isTrue);
    expect(guest.t.isHost, isFalse);
    expect(host.connected, isTrue);
    expect(guest.connected, isTrue);
    expect(guest.t.hostName, 'Alice');

    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 1);
    expect(host.peers.single.name, 'Bob');
    // L'hôte JOUE : il figure dans les pairs de l'invité (id réservé `host`).
    await guest.waitFor<GameNetPeersChanged>();
    expect(guest.peers.single.name, 'Alice');
    expect(guest.peers.single.id, 'host');
    expect(host.events.whereType<GameNetClosed>(), isEmpty);
  });

  test("send d'un invité : l'hôte reçoit le payload et le bon fromPeerId", () async {
    final host = _Peer();
    final guest = _Peer();
    final invite = await host.host();
    await guest.join(invite);
    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 1);
    final guestId = host.peers.single.id;

    await guest.send({'t': 'move', 'x': 3});
    final message = await host.waitFor<GameNetMessageReceived>(where: (m) => m.payload['x'] == 3);
    expect(message.fromPeerId, guestId);
    expect(message.payload['t'], 'move');
  });

  test('relais : un message d’invité arrive à l’autre invité ET à l’hôte', () async {
    final host = _Peer();
    final bob = _Peer();
    final carol = _Peer();
    final invite = await host.host();
    await bob.join(invite, name: 'Bob');
    await carol.join(invite, name: 'Carol');
    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 2);
    final bobId = host.peers.firstWhere((p) => p.name == 'Bob').id;

    // Bob voit Carol ET l'hôte (Alice) — l'hôte est un joueur, mais jamais
    // lui-même.
    await bob.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 2);
    expect(bob.peers.map((p) => p.name), containsAll(['Carol', 'Alice']));
    expect(bob.peers.any((p) => p.id == 'host'), isTrue);

    await bob.send({'t': 'ping', 'n': 1});
    final atHost = await host.waitFor<GameNetMessageReceived>(where: (m) => m.payload['n'] == 1);
    final atCarol = await carol.waitFor<GameNetMessageReceived>(where: (m) => m.payload['n'] == 1);
    expect(atHost.fromPeerId, bobId);
    expect(atCarol.fromPeerId, bobId);
    expect(bob.messages, isEmpty, reason: 'pas de retour à l’expéditeur');
  });

  test('send(toPeerId:) n’atteint que la cible', () async {
    final host = _Peer();
    final bob = _Peer();
    final carol = _Peer();
    final invite = await host.host();
    await bob.join(invite, name: 'Bob');
    await carol.join(invite, name: 'Carol');
    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 2);
    final bobId = host.peers.firstWhere((p) => p.name == 'Bob').id;

    await host.send({'t': 'secret'}, to: bobId);
    final atBob = await bob.waitFor<GameNetMessageReceived>(where: (m) => m.payload['t'] == 'secret');
    expect(atBob.fromPeerId, 'host');
    await Future<void>.delayed(_settle);
    expect(carol.messages, isEmpty, reason: 'Carol ne doit rien recevoir');
    expect(host.messages, isEmpty, reason: 'l’hôte ne s’auto-émet pas');
  });

  test('jeton forgé : invité fermé proprement, hôte sain, vrai client accepté', () async {
    final refusals = <GameNetException>[];
    LanGameTransport.onPeerRefused = refusals.add;
    addTearDown(() => LanGameTransport.onPeerRefused = null);
    final host = _Peer();
    final invite = await host.host();
    final forged = GameNetInvite(
      kind: GameNetKind.lan,
      code: _forge(invite.code),
      hostName: invite.hostName,
      gameId: invite.gameId,
    );
    expect(forged.code, isNot(invite.code));

    final mallory = _Peer();
    await mallory.join(forged, name: 'Mallory');
    final closed = await mallory.waitFor<GameNetClosed>();
    expect(closed.reason, 'peer_refused');
    expect(mallory.connected, isFalse);
    expect(host.connected, isTrue);
    expect(host.peers, isEmpty);
    expect(refusals.map((e) => e.code), contains('peer_refused'));

    // L'hôte reste sain : un vrai client est accepté ensuite.
    final bob = _Peer();
    await bob.join(invite);
    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 1);
    await bob.send({'t': 'ok'});
    await host.waitFor<GameNetMessageReceived>(where: (m) => m.payload['t'] == 'ok');
  });

  test("leave() de l'hôte : l'invité reçoit GameNetClosed, leave est idempotent", () async {
    final host = _Peer();
    final guest = _Peer();
    final invite = await host.host();
    await guest.join(invite);
    await host.t.leave().timeout(_t);
    final closed = await guest.waitFor<GameNetClosed>();
    expect(closed.reason, isNotNull);
    expect(guest.connected, isFalse);
    await host.t.leave().timeout(_t); // idempotent, sans effet de bord
  });

  test('port occupé : bascule sur le suivant et l’invitation reflète le port réel', () async {
    HttpServer? blocker;
    var blocked = 0;
    for (var p = 8766; p <= 8774 && blocker == null; p++) {
      try {
        blocker = await HttpServer.bind(InternetAddress.anyIPv4, p);
        blocked = p;
      } on SocketException {
        // déjà pris par l'environnement : on essaie le suivant
      }
    }
    expect(blocker, isNotNull, reason: 'aucun port libre entre 8766 et 8774');
    addTearDown(() => blocker!.close(force: true));

    final host = _Peer();
    final invite = await host.host(port: blocked);
    final real = _portOf(invite);
    expect(real, isNot(blocked));
    expect(real, greaterThan(blocked));
    expect(real, lessThanOrEqualTo(8775));

    final guest = _Peer();
    await guest.join(invite);
    expect(guest.connected, isTrue);
  });

  test('webClient : GET /?t=… est délégué et peut répondre 200 avec une page', () async {
    final seen = <Uri>[];
    final host = _Peer(
      web: (HttpRequest request) async {
        seen.add(request.uri);
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.html;
        request.response.write('<html><body>pong</body></html>');
        await request.response.close();
      },
    );
    final invite = await host.host();
    final response = await _get('http://127.0.0.1:${_portOf(invite)}/?t=${_tokenOf(invite)}');
    expect(response.status, 200);
    expect(response.body, contains('pong'));
    expect(seen, hasLength(1));
    expect(seen.single.path, '/');
    expect(seen.single.queryParameters['t'], _tokenOf(invite));
  });

  test('sans webClient : GET / renvoie 404 tandis que /ws sert toujours', () async {
    final host = _Peer();
    final invite = await host.host();
    final response = await _get('http://127.0.0.1:${_portOf(invite)}/');
    expect(response.status, 404);
    expect(response.body, isNot(contains('Exception')));

    final guest = _Peer();
    await guest.join(invite);
    expect(guest.connected, isTrue);
    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 1);
  });

  test('pseudos uniques (casse + hôte) et trame rename côté navigateur', () async {
    final host = _Peer();
    final invite = await host.host(name: 'Jeremy');
    final port = _portOf(invite);
    final token = _tokenOf(invite);

    final ws1 = await WebSocket.connect('ws://127.0.0.1:$port/ws').timeout(_t);
    addTearDown(ws1.close);
    final ws1Frames = <Map<String, dynamic>>[];
    final sub1 = ws1.listen((d) {
      if (d is String) ws1Frames.add(jsonDecode(d) as Map<String, dynamic>);
    });
    addTearDown(sub1.cancel);
    ws1.add(jsonEncode({'t': 'hello', 'name': 'Alex', 'token': token, 'game': 'pong'}));
    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 1);

    final ws2 = await WebSocket.connect('ws://127.0.0.1:$port/ws').timeout(_t);
    addTearDown(ws2.close);
    final ws2Frames = <Map<String, dynamic>>[];
    final sub2 = ws2.listen((d) {
      if (d is String) ws2Frames.add(jsonDecode(d) as Map<String, dynamic>);
    });
    addTearDown(sub2.cancel);
    ws2.add(jsonEncode({'t': 'hello', 'name': 'alex', 'token': token, 'game': 'pong'}));
    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 2);

    expect(host.peers.map((p) => p.name).toList(), ['Alex', 'alex 2']);
    expect(
      ws2Frames.firstWhere((f) => f['t'] == 'welcome')['name'],
      'alex 2',
    );

    // Pseudo identique à celui de l'hôte -> dédupliqué aussi.
    final ws3 = await WebSocket.connect('ws://127.0.0.1:$port/ws').timeout(_t);
    addTearDown(ws3.close);
    ws3.add(jsonEncode({'t': 'hello', 'name': 'jeremy', 'token': token, 'game': 'pong'}));
    await host.waitFor<GameNetPeersChanged>(where: (e) => e.peers.length == 3);
    expect(host.peers.map((p) => p.name).toList(), ['Alex', 'alex 2', 'jeremy 2']);

    // Rename ws2 -> Sam
    ws2.add(jsonEncode({'t': 'rename', 'name': '  Sam  '}));
    await host.waitFor<GameNetPeersChanged>(
      where: (e) => e.peers.any((p) => p.name == 'Sam'),
    );
    expect(
      ws2Frames.lastWhere((f) => f['t'] == 'renamed')['name'],
      'Sam',
    );
  });
}
