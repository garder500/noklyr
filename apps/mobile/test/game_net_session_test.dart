import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/game_net/game_net_background_service.dart';
import 'package:noklyr/data/services/game_net/game_net_session.dart';
import 'package:noklyr/data/services/game_net/game_net_shim.dart';
import 'package:noklyr/data/services/game_net/game_net_transport.dart';

const Timeout _borne = Timeout(Duration(seconds: 10));
const String _codeHote = '192.168.1.20:8766#a1b2c3';

/// Transport factice : aucune socket, aucun canal de plateforme.
class _FauxTransport implements GameNetTransport {
  _FauxTransport({
    this.kindOverride = GameNetKind.lan,
    this.codeOverride = _codeHote,
  });

  final GameNetKind kindOverride;
  final String codeOverride;
  final StreamController<GameNetEvent> _events =
      StreamController<GameNetEvent>.broadcast();
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];
  final List<GameNetInvite> joins = <GameNetInvite>[];
  bool hosted = false;
  bool left = false;
  bool _connected = false;
  bool _isHost = false;
  String _hostName = '';
  List<GameNetPeer> _peers = const <GameNetPeer>[];

  void emit(GameNetEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  Future<void> close() => _events.close();

  @override
  GameNetKind get kind => kindOverride;

  @override
  bool get isHost => _isHost;

  @override
  String get hostName => _hostName;

  @override
  bool get isConnected => _connected;

  @override
  List<GameNetPeer> get peers => _peers;

  @override
  Stream<GameNetEvent> get events => _events.stream;

  @override
  Future<GameNetInvite> host({
    required String gameId,
    required String playerName,
    int? port,
  }) async {
    hosted = true;
    _isHost = true;
    _connected = true;
    _hostName = playerName;
    return GameNetInvite(
      kind: kindOverride,
      code: codeOverride,
      hostName: playerName,
      gameId: gameId,
    );
  }

  @override
  Future<void> join(GameNetInvite invite, {required String playerName}) async {
    joins.add(invite);
    _connected = true;
    _hostName = invite.hostName;
  }

  @override
  Future<void> send(Map<String, dynamic> payload, {String? toPeerId}) async {
    sent.add(payload);
  }

  @override
  Future<void> leave() async {
    left = true;
    _connected = false;
    _peers = const <GameNetPeer>[];
  }

  void setPeers(List<GameNetPeer> peers) => _peers = peers;
}

GameNetSession _sessionAvec(
  _FauxTransport transport, {
  bool mdnsEchoue = false,
  List<(int, String)>? mdnsCalls,
}) {
  final avecMdns = mdnsEchoue || mdnsCalls != null;
  final session = GameNetSession(
    transportFactory: (GameNetMode mode) => transport,
    mdnsFactory: avecMdns
        ? (port, token) async {
            mdnsCalls?.add((port, token));
            throw const GameNetException('mdns_ko', 'boom');
          }
        : null,
  );
  addTearDown(session.dispose);
  addTearDown(transport.close);
  return session;
}

void main() {
  test('(a) host(sharedWifi) : session active, URL en IP, un seul joueur',
      () async {
    final transport = _FauxTransport();
    final session = _sessionAvec(transport);

    final ok = await session.host(
      gameId: 'jeu-1',
      playerName: 'Ana',
      mode: GameNetMode.sharedWifi,
    );

    expect(ok, isTrue);
    expect(session.error, isNull);
    expect(session.mode, GameNetMode.sharedWifi);
    expect(session.role, GameNetRole.host);
    expect(session.isActive, isTrue);
    expect(session.invite?.code, _codeHote);
    expect(session.shareUrl, 'http://192.168.1.20:8766/?t=a1b2c3');
    expect(session.shareName, '192.168.1.20:8766');
    expect(session.players, isEmpty);
    expect(session.playerCount, 1);
    expect(transport.hosted, isTrue);
  }, timeout: _borne);

  test('(b) GameNetPeersChanged peuple players et le compteur', () async {
    final transport = _FauxTransport();
    final session = _sessionAvec(transport);
    await session.host(
      gameId: 'jeu-1',
      playerName: 'Ana',
      mode: GameNetMode.sharedWifi,
    );

    const bob = GameNetPeer(id: 'g1', name: 'Bob');
    transport.setPeers(const [bob]);
    transport.emit(const GameNetPeersChanged([bob]));
    await pumpEventQueue();

    expect(session.players.map((p) => p.name), ['Bob']);
    expect(session.playerCount, 2);
  }, timeout: _borne);

  test('(c) GameNetMessageReceived arrive sur le flux messages', () async {
    final transport = _FauxTransport();
    final session = _sessionAvec(transport);
    await session.host(
      gameId: 'jeu-1',
      playerName: 'Ana',
      mode: GameNetMode.sharedWifi,
    );

    final recus = <GameNetMessageReceived>[];
    final abonnement = session.messages.listen(recus.add);
    addTearDown(abonnement.cancel);

    transport.emit(const GameNetMessageReceived(
      fromPeerId: 'g1',
      payload: <String, dynamic>{'coup': 7},
    ));
    await pumpEventQueue();

    expect(recus, hasLength(1));
    expect(recus.single.fromPeerId, 'g1');
    expect(recus.single.payload['coup'], 7);
  }, timeout: _borne);

  test('(d) GameNetClosed(host_left) côté invité : erreur FR et session close',
      () async {
    final transport = _FauxTransport();
    final session = _sessionAvec(transport);
    final invitation = GameNetInvite(
      kind: GameNetKind.lan,
      code: '192.168.1.9:8766#a1b2c3',
      hostName: 'Ana',
      gameId: 'jeu-1',
    );

    expect(await session.join(code: invitation.encode(), playerName: 'Bob'),
        isTrue);
    expect(session.role, GameNetRole.guest);
    expect(session.mode, GameNetMode.sharedWifi);

    transport.emit(const GameNetClosed(reason: 'host_left'));
    await pumpEventQueue();

    expect(session.error, isNotNull);
    expect(session.error, contains('hôte'));
    expect(session.error, startsWith('L'));

    await session.leave();

    expect(session.isActive, isFalse);
    expect(session.role, isNull);
    expect(transport.left, isTrue);
  }, timeout: _borne);

  test('(e) mDNS en échec : host réussit quand même, URL en IP', () async {
    final transport = _FauxTransport();
    final appels = <(int, String)>[];
    final session = _sessionAvec(transport, mdnsEchoue: true, mdnsCalls: appels);

    final ok = await session.host(
      gameId: 'jeu-1',
      playerName: 'Ana',
      mode: GameNetMode.sharedWifi,
    );

    expect(ok, isTrue);
    expect(session.error, isNull);
    expect(session.isActive, isTrue);
    expect(session.shareUrl, 'http://192.168.1.20:8766/?t=a1b2c3');
    expect(session.shareName, '192.168.1.20:8766');
    expect(appels, [(8766, 'a1b2c3')]);
  }, timeout: _borne);

  test('(f) join avec un code forgé : false + erreur FR, aucune exception',
      () async {
    final transport = _FauxTransport();
    final session = _sessionAvec(transport);

    final ok = await session.join(
      code: 'noklyr-mp:{"nope":1}',
      playerName: 'Bob',
    );

    expect(ok, isFalse);
    expect(session.error, isNotNull);
    expect(session.error, contains('invitation'));
    expect(session.role, isNull);
    expect(session.isActive, isFalse);
    expect(transport.joins, isEmpty);
  }, timeout: _borne);

  test('shim : injection autonome et push via le runner', () async {
    final js = GameNetShim.injection(isHost: true, playerName: 'Ana');
    expect(js, contains('window.NoklyrMultiplayer'));
    expect(js, contains('NoklyrNetBridge'));
    expect(js, contains('__noklyrNetPush'));
    expect(js, contains('isHost = true'));
    expect(js, contains('"Ana"'));
    expect(js, contains("t: 'ready'"));

    final scripts = <String>[];
    GameNetShim.runner = (session, script) async {
      expect(session, 'wv-1');
      scripts.add(script);
    };
    addTearDown(() => GameNetShim.runner = null);

    await GameNetShim.pushPlayers(
      'wv-1',
      const [GameNetPeer(id: 'g1', name: 'Bob')],
      'Ana',
    );
    await GameNetShim.pushMessage('wv-1', {'coup': 7}, 'Bob');
    await GameNetShim.pushClosed('wv-1', 'host_left');

    expect(scripts, hasLength(3));
    for (final script in scripts) {
      expect(script, startsWith('window.__noklyrNetPush('));
    }
    expect(scripts[0], contains('peers'));
    expect(scripts[0], contains('Bob'));
    expect(scripts[1], contains(r'\"coup\":7'));
    expect(scripts[2], contains('host_left'));
  }, timeout: _borne);

  test('(g) host(relay) : shareUrl public, ipUrl null, shareName salle, zéro mDNS',
      () async {
    const joinUrl = 'https://relay.example/r/ABC123?t=0123456789abcdef';
    final transport = _FauxTransport(
      kindOverride: GameNetKind.relay,
      codeOverride: joinUrl,
    );
    final mdnsCalls = <(int, String)>[];
    final session = _sessionAvec(transport, mdnsCalls: mdnsCalls);

    final ok = await session.host(
      gameId: 'jeu-1',
      playerName: 'Ana',
      mode: GameNetMode.relay,
      relayBaseUrl: 'https://relay.example',
    );

    expect(ok, isTrue);
    expect(session.mode, GameNetMode.relay);
    expect(session.shareUrl, joinUrl);
    expect(session.ipUrl, isNull);
    expect(session.shareName, 'ABC123 · relay.example');
    expect(mdnsCalls, isEmpty, reason: 'aucun mDNS en mode relais');
  }, timeout: _borne);

  test('(h) service arrière-plan : start/update à la connexion, stop sur leave ou notif',
      () async {
    final events = <String>[];
    final bg = GameNetBackgroundService(
      enablePlatformChannel: false,
      startNative: (title, status) async => events.add('start:$title|$status'),
      updateNative: (title, status) async => events.add('update:$title|$status'),
      stopNative: () async => events.add('stop'),
    );
    addTearDown(bg.dispose);

    final transport = _FauxTransport(
      kindOverride: GameNetKind.relay,
      codeOverride: 'https://relay.example/r/ROOM1?t=secret',
    );
    addTearDown(transport.close);

    final session = GameNetSession(
      gameTitle: 'Snake Territoire',
      transportFactory: (_) => transport,
      backgroundService: bg,
    );
    addTearDown(session.dispose);

    expect(
      await session.host(
        gameId: 'snake',
        playerName: 'Ana',
        mode: GameNetMode.relay,
        relayBaseUrl: 'https://relay.example',
      ),
      isTrue,
    );
    await pumpEventQueue();
    expect(events, hasLength(1));
    expect(events.first, startsWith('start:Partie hébergée · Snake Territoire|'));
    expect(bg.isActive, isTrue);

    const bob = GameNetPeer(id: 'g1', name: 'Bob');
    transport.setPeers(const [bob]);
    transport.emit(const GameNetPeersChanged([bob]));
    await pumpEventQueue();
    expect(events, hasLength(2));
    expect(events[1], contains('2 joueurs'));

    // Action "Terminer" depuis la notification Android.
    bg.onStopRequested?.call();
    await pumpEventQueue();
    expect(session.isActive, isFalse);
    expect(bg.isActive, isFalse);
    expect(events.last, 'stop');
  }, timeout: _borne);
}
