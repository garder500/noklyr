import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/game_net/game_net_transport.dart';
import 'package:noklyr/data/services/game_net/wifi_direct_game_transport.dart';

const MethodChannel _channel = MethodChannel('com.noklyr.app/game_net_p2p');

/// Plan de données factice : on ne teste ici que la couche Wi-Fi Direct.
class _FakeLanTransport implements GameNetTransport {
  _FakeLanTransport({this.portBusy = false});

  static const String hostCode = '192.168.49.1:8766#abc123';
  final bool portBusy;
  final StreamController<GameNetEvent> _events =
      StreamController<GameNetEvent>.broadcast();

  int hostCalls = 0;
  int joinCalls = 0;
  int leaveCalls = 0;
  GameNetInvite? lastHostInvite;
  GameNetInvite? lastJoinInvite;

  @override
  GameNetKind get kind => GameNetKind.lan;

  @override
  bool get isHost => hostCalls > 0;

  @override
  String get hostName => 'hôte-lan';

  @override
  bool get isConnected => hostCalls > 0 || joinCalls > 0;

  @override
  List<GameNetPeer> get peers => const <GameNetPeer>[];

  @override
  Stream<GameNetEvent> get events => _events.stream;

  @override
  Future<GameNetInvite> host({
    required String gameId,
    required String playerName,
    int? port,
  }) async {
    hostCalls++;
    if (portBusy) {
      throw const GameNetException('port_busy', 'port occupé');
    }
    lastHostInvite = GameNetInvite(
      kind: GameNetKind.lan,
      code: hostCode,
      hostName: playerName,
      gameId: gameId,
    );
    return lastHostInvite!;
  }

  @override
  Future<void> join(GameNetInvite invite, {required String playerName}) async {
    joinCalls++;
    lastJoinInvite = invite;
  }

  @override
  Future<void> send(Map<String, dynamic> payload, {String? toPeerId}) async {}

  @override
  Future<void> leave() async {
    leaveCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void stub(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(_channel, handler);
  }

  Map<String, Object?> groupOk() => <String, Object?>{
        'ok': true,
        'groupOwnerAddress': '192.168.49.1',
        'deviceAddress': 'aa:bb:cc:dd:ee:ff',
        'ssid': 'DIRECT-aa-Noklyr',
        'isGroupOwner': true,
      };

  Map<String, Object?> available({
    bool supported = true,
    bool enabled = true,
    bool granted = true,
  }) =>
      <String, Object?>{
        'ok': true,
        'supported': supported,
        'wifiP2pEnabled': enabled,
        'permissionsGranted': granted,
      };

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('(a) available() faux → host() échoue en wifi_direct_unavailable', () async {
    stub((call) async {
      return switch (call.method) {
        'available' => available(supported: false),
        'createGroup' => groupOk(),
        _ => <String, Object?>{'ok': true},
      };
    });
    final transport = WifiDirectGameTransport(
      channel: _channel,
      lanBuilder: (_, _) => throw StateError('le plan LAN ne doit pas démarrer'),
    );

    await expectLater(
      transport.host(gameId: 'pong', playerName: 'Ana'),
      throwsA(
        isA<GameNetException>()
            .having((e) => e.code, 'code', 'wifi_direct_unavailable'),
      ),
    );
  });

  test('(b) permission refusée → wifi_direct_denied', () async {
    stub((call) async {
      return switch (call.method) {
        'available' => available(granted: false),
        'createGroup' => groupOk(),
        _ => <String, Object?>{'ok': true},
      };
    });
    final transport = WifiDirectGameTransport(
      channel: _channel,
      lanBuilder: (_, _) => throw StateError('refusé avant le LAN'),
    );

    await expectLater(
      transport.host(gameId: 'pong', playerName: 'Ana'),
      throwsA(
        isA<GameNetException>().having((e) => e.code, 'code', 'wifi_direct_denied'),
      ),
    );
  });

  test('(c) canal absent → erreur typée, pas MissingPluginException', () async {
    messenger.setMockMethodCallHandler(_channel, null);
    final transport = WifiDirectGameTransport(channel: _channel);

    final state = await WifiDirectGameTransport.available(channel: _channel);
    expect(state.supported, isFalse);
    expect(state.message, WifiDirectAvailability.unavailableMessage);

    await expectLater(
      transport.host(gameId: 'pong', playerName: 'Ana'),
      throwsA(
        isA<GameNetException>()
            .having((e) => e.code, 'code', 'wifi_direct_unavailable'),
      ),
    );
  });

  test('(d) nominal : délègue au LAN avec l’IP du group owner', () async {
    final calls = <String>[];
    stub((call) async {
      calls.add(call.method);
      return switch (call.method) {
        'available' => available(),
        'createGroup' => groupOk(),
        'removeGroup' => <String, Object?>{'ok': true},
        _ => <String, Object?>{'ok': true},
      };
    });

    String? builtAddress;
    int? builtPort;
    final lan = _FakeLanTransport();
    final transport = WifiDirectGameTransport(
      channel: _channel,
      lanBuilder: (address, port) {
        builtAddress = address;
        builtPort = port;
        return lan;
      },
    );

    final invite =
        await transport.host(gameId: 'pong', playerName: 'Ana');

    expect(calls, containsAllInOrder(<String>['available', 'createGroup']));
    expect(builtAddress, '192.168.49.1');
    expect(builtPort, 8766);
    expect(lan.hostCalls, 1);
    expect(invite.kind, GameNetKind.wifiDirect);
    expect(invite.hostName, 'Ana');
    final parts = invite.code.split('|');
    expect(parts.first, 'p2p1');
    expect(Uri.decodeComponent(parts[1]), 'aa:bb:cc:dd:ee:ff');
    expect(parts[3], '8766');
    expect(parts.last, 'abc123');
    expect(transport.isHost, isTrue);
  });

  test('(d bis) join : connect puis LAN sur l’IP du group owner', () async {
    stub((call) async {
      return switch (call.method) {
        'available' => available(),
        'connect' => <String, Object?>{'ok': true},
        'groupOwnerAddress' => <String, Object?>{
            'ok': true,
            'groupOwnerAddress': '192.168.49.1',
            'isGroupOwner': true,
          },
        'removeGroup' => <String, Object?>{'ok': true},
        _ => <String, Object?>{'ok': true},
      };
    });

    String? builtAddress;
    final lan = _FakeLanTransport();
    final transport = WifiDirectGameTransport(
      channel: _channel,
      lanBuilder: (address, _) {
        builtAddress = address;
        return lan;
      },
    );

    await transport.join(
      const GameNetInvite(
        kind: GameNetKind.wifiDirect,
        code: 'p2p1|aa%3Abb%3Acc%3Add%3Aee%3Aff|DIRECT-aa-Noklyr|8766|abc123',
        hostName: 'Ana',
        gameId: 'pong',
      ),
      playerName: 'Bob',
    );

    expect(builtAddress, '192.168.49.1');
    expect(lan.joinCalls, 1);
    expect(lan.lastJoinInvite?.code, '192.168.49.1:8766#abc123');
    expect(lan.lastJoinInvite?.hostName, 'Ana');
    expect(transport.isHost, isFalse);
  });

  test('(e) port 8766 occupé → repli 8776', () async {
    stub((call) async {
      return switch (call.method) {
        'available' => available(),
        'createGroup' => groupOk(),
        _ => <String, Object?>{'ok': true},
      };
    });
    final ports = <int>[];
    final transport = WifiDirectGameTransport(
      channel: _channel,
      lanBuilder: (_, port) {
        ports.add(port);
        return _FakeLanTransport(portBusy: ports.length == 1);
      },
    );

    await transport.host(gameId: 'pong', playerName: 'Ana');
    expect(ports, <int>[8766, 8776]);
  });
}
