import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/game_net/game_net_transport.dart';
import 'package:noklyr/data/services/game_net/hotspot_game_transport.dart';
import 'package:noklyr/data/services/game_net/lan_game_transport.dart';

const MethodChannel _channel = MethodChannel('com.noklyr.app/game_net_hotspot');

/// Plan de données espion : aucun socket n'est ouvert dans les tests.
class _SpyLan extends LanGameTransport {
  _SpyLan(this.log, {this.ip});

  final List<String> log;
  final String? ip;
  int hostCalls = 0;
  int leaveCalls = 0;
  int? lastPort;

  @override
  Future<GameNetInvite> host({
    required String gameId,
    required String playerName,
    int? port,
  }) async {
    hostCalls++;
    lastPort = port;
    return GameNetInvite(
      kind: GameNetKind.lan,
      code: '${ip ?? '127.0.0.1'}:${port ?? 8766}#abc123',
      hostName: playerName,
      gameId: gameId,
    );
  }

  @override
  Future<void> leave() async {
    leaveCalls++;
    log.add('lan.leave');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void stub(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(_channel, handler);
  }

  Map<String, Object?> available({
    bool supported = true,
    bool granted = true,
  }) =>
      <String, Object?>{
        'ok': true,
        'supported': supported,
        'locationGranted': granted,
      };

  Map<String, Object?> startedOk() => <String, Object?>{
        'ok': true,
        'ssid': 'Noklyr-Partie',
        'password': 'motdepasse123',
        'ip': '192.168.43.1',
      };

  HotspotGameTransport buildTransport({HotspotLanFactory? lanFactory}) =>
      HotspotGameTransport(
        channel: const GameNetNativeChannel(_channel),
        lanFactory: lanFactory,
      );

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('(a) start() échoue en hotspot_unavailable → GameNetException typée',
      () async {
    stub((call) async {
      return switch (call.method) {
        'available' => available(),
        'start' => <String, Object?>{
            'ok': false,
            'code': 'hotspot_unavailable',
            'message': "Le point d'accès local n'est pas disponible sur ce téléphone.",
          },
        _ => <String, Object?>{'ok': true},
      };
    });
    final transport = buildTransport(
      lanFactory: (_) => throw StateError('le plan LAN ne doit pas démarrer'),
    );

    await expectLater(
      transport.host(gameId: 'pong', playerName: 'Ana'),
      throwsA(
        isA<GameNetException>()
            .having((e) => e.code, 'code', 'hotspot_unavailable'),
      ),
    );
  });

  test('(b) plateforme qui refuse → hotspot_denied (start() est TENTÉ)',
      () async {
    final calls = <String>[];
    stub((call) async {
      calls.add(call.method);
      return switch (call.method) {
        // Android peut rapporter « non accordée » alors que l'essai marche :
        // le transport ne doit plus bloquer sur ce drapeau.
        'available' => available(granted: false),
        'start' => <String, Object?>{
            'ok': false,
            'code': 'hotspot_denied',
            'message': 'Android exige la localisation.',
          },
        _ => <String, Object?>{'ok': true},
      };
    });
    final transport = buildTransport(
      lanFactory: (_) => throw StateError('refusé avant le plan LAN'),
    );

    await expectLater(
      transport.host(gameId: 'pong', playerName: 'Ana'),
      throwsA(
        isA<GameNetException>().having((e) => e.code, 'code', 'hotspot_denied'),
      ),
    );
    expect(calls, contains('start'));
  });

  test('(c) canal absent → erreur typée, pas de MissingPluginException nue',
      () async {
    messenger.setMockMethodCallHandler(_channel, null);
    final state = await HotspotGameTransport.availability(
      channel: const GameNetNativeChannel(_channel),
    );
    expect(state.supported, isFalse);
    expect(state.locationGranted, isFalse);

    await expectLater(
      buildTransport().host(gameId: 'pong', playerName: 'Ana'),
      throwsA(
        isA<GameNetException>()
            .having((e) => e.code, 'code', 'hotspot_unavailable'),
      ),
    );
  });

  test('(d) nominal : invitation et hubInfo sur l’IP du point d’accès',
      () async {
    stub((call) async {
      return switch (call.method) {
        'available' => available(),
        'start' => startedOk(),
        _ => <String, Object?>{'ok': true},
      };
    });
    String? builtIp;
    late _SpyLan spy;
    final transport = buildTransport(lanFactory: (ip) {
      builtIp = ip;
      spy = _SpyLan(<String>[], ip: ip);
      return spy;
    });

    final invite = await transport.host(gameId: 'pong', playerName: 'Ana');

    expect(builtIp, '192.168.43.1');
    expect(spy.hostCalls, 1);
    expect(invite.kind, GameNetKind.lan);
    expect(invite.code, '192.168.43.1:8766#abc123');
    expect(invite.code, contains('192.168.43.1'));
    expect(invite.code, contains('8766'));
    expect(invite.code, endsWith('#abc123'));
    expect(invite.hostName, 'Ana');
    expect(transport.isHost, isTrue);
    expect(transport.hubInfo?.ssid, 'Noklyr-Partie');
    expect(transport.hubInfo?.password, 'motdepasse123');
    expect(transport.hubInfo?.url, 'http://192.168.43.1:8766/?t=abc123');

    await expectLater(
      transport.join(invite, playerName: 'Bob'),
      throwsA(
        isA<GameNetException>()
            .having((e) => e.code, 'code', 'hotspot_host_only'),
      ),
    );
  });

  test('(e) leave() ferme le LAN AVANT le point d’accès', () async {
    final order = <String>[];
    stub((call) async {
      order.add(call.method);
      return switch (call.method) {
        'available' => available(),
        'start' => startedOk(),
        _ => <String, Object?>{'ok': true},
      };
    });
    late _SpyLan spy;
    final transport = buildTransport(lanFactory: (ip) {
      spy = _SpyLan(order, ip: ip);
      return spy;
    });

    await transport.host(gameId: 'pong', playerName: 'Ana');
    order.clear();
    await transport.leave();

    expect(spy.leaveCalls, 1);
    expect(order, <String>['lan.leave', 'stop']);
    expect(transport.hubInfo, isNull);
    expect(transport.isHost, isFalse);
  });

  test('(f) requestPermissions : accordé, refusé, et canal absent', () async {
    const native = GameNetNativeChannel(_channel);

    stub((call) async {
      expect(call.method, 'requestPermissions');
      return <String, Object?>{'granted': true};
    });
    expect(await HotspotGameTransport.requestPermissions(channel: native), isTrue);

    stub((_) async => <String, Object?>{'granted': false});
    expect(await HotspotGameTransport.requestPermissions(channel: native), isFalse);

    messenger.setMockMethodCallHandler(_channel, null);
    expect(await HotspotGameTransport.requestPermissions(channel: native), isFalse);
  });
}
