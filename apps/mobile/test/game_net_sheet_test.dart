import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/services/game_net/game_net_session.dart';
import 'package:noklyr/data/services/game_net/game_net_transport.dart';
import 'package:noklyr/data/services/game_net/hotspot_game_transport.dart';
import 'package:noklyr/data/services/game_net/relay_host_installer.dart';
import 'package:noklyr/data/services/game_net/relay_preferences.dart';
import 'package:noklyr/data/services/game_net/wifi_direct_game_transport.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/widgets/noklyr_error_banner.dart';
import 'package:noklyr/ui/features/minitools/views/game_net_sheet.dart';

const String _shareUrl = 'http://noklyr-ab12.local:8766/?t=abc123';
const String _ipUrl = 'http://192.168.1.20:8766/?t=abc123';
const String _errorText =
    'Connexion perdue. Vérifiez que le Wi-Fi est toujours actif.';
const String _hostReason =
    "Point d'accès local indisponible sur cet appareil.";

/// PNG 1×1 RGBA valide (70 octets) : `Image.memory` le décode sans lever.
final Uint8List _png1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGA'
  'hKmMIQAAAABJRU5ErkJggg==',
);

final MiniGame _game = MiniGame(
  id: 'jeu-1',
  title: 'Snake',
  description: 'Un serpent.',
  htmlCode: '<html></html>',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

/// Double de [GameNetSession] : aucun transport, aucun canal, aucune I/O.
///
/// `implements` (et non `extends`) car le constructeur public de la vraie
/// session est un `factory` : l'interface décrit tout ce que la feuille lit.
class _FakeSession extends ChangeNotifier implements GameNetSession {
  _FakeSession();

  /// Hôte déjà en session : c'est l'état rendu par `host()` côté production.
  _FakeSession.hosting({
    required this.mode,
    required this.shareUrl,
    required this.ipUrl,
    this.shareName = '',
    this.players = const <GameNetPeer>[],
  })  : role = GameNetRole.host,
        isActive = true,
        playerCount = players.length + 1;

  final StreamController<GameNetMessageReceived> _messages =
      StreamController<GameNetMessageReceived>.broadcast();
  final List<GameNetMode> hostCalls = <GameNetMode>[];
  String? lastRelayBaseUrl;
  String? lastPlayerName;
  final List<String> joinCalls = <String>[];
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];
  bool left = false;

  @override
  GameNetMode mode = GameNetMode.sharedWifi;

  @override
  GameNetRole? role;

  @override
  bool isActive = false;

  @override
  GameNetInvite? invite;

  @override
  HotspotHubInfo? hubInfo;

  @override
  String? shareUrl;

  @override
  String? ipUrl;

  @override
  String shareName = '';

  @override
  List<GameNetPeer> players = const <GameNetPeer>[];

  @override
  int playerCount = 0;

  @override
  String? error;

  @override
  Stream<GameNetMessageReceived> get messages => _messages.stream;

  @override
  Future<bool> host({
    required String gameId,
    required String playerName,
    GameNetMode mode = GameNetMode.sharedWifi,
    String? relayBaseUrl,
  }) async {
    hostCalls.add(mode);
    lastRelayBaseUrl = relayBaseUrl;
    lastPlayerName = playerName;
    return true;
  }

  @override
  Future<bool> join({
    required String code,
    required String playerName,
    GameNetMode? mode,
  }) async {
    joinCalls.add(code);
    return true;
  }

  @override
  Future<void> send(Map<String, dynamic> payload) async => sent.add(payload);

  @override
  Future<void> leave() async {
    left = true;
    isActive = false;
    role = null;
  }

  @override
  void dispose() {
    if (!_messages.isClosed) _messages.close();
    super.dispose();
  }
}

Future<({bool supported, bool locationGranted})> _hotspotReady() async =>
    (supported: true, locationGranted: true);

const WifiDirectAvailability _wifiDirectReady = WifiDirectAvailability(
  supported: true,
  wifiP2pEnabled: true,
  permissionsGranted: true,
);

/// Monte la feuille nue (pas de `showNoklyrSheet`) dans un viewport haut, pour
/// que la liste des joueurs et le QR tiennent sans overflow parasite.
Future<void> _pumpSheet(
  WidgetTester tester,
  _FakeSession session, {
  HotspotProbe? hotspotProbe,
  WifiDirectProbe? wifiDirectProbe,
  RelayHostInstaller? relayInstaller,
  Future<List<SshNode>> Function()? loadNodes,
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: GameNetSheet(
          session: session,
          game: _game,
          playerName: 'Ana',
          hotspotProbe: hotspotProbe ?? _hotspotReady,
          wifiDirectProbe: wifiDirectProbe ?? () async => _wifiDirectReady,
          relayInstaller: relayInstaller,
          loadNodes: loadNodes,
        ),
      ),
    ),
  );
  // Sondes de plateforme et QR passent par des `Future` : deux frames.
  await tester.pump();
  await tester.pump();
}

/// Espionne le canal ML Kit et renvoie un PNG 1×1 valide.
List<MethodCall> _spyQrChannel() {
  final calls = <MethodCall>[];
  const channel = MethodChannel(mlKitChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call);
    if (call.method == 'generateQrPng') return _png1x1;
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return calls;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('(a) état initial : 4 modes, champ code, Rejoindre désactivé',
      (tester) async {
    final session = _FakeSession();
    addTearDown(session.dispose);

    await _pumpSheet(tester, session);

    expect(find.text('Wi-Fi partagé'), findsOneWidget);
    expect(find.text('Hotspot du téléphone'), findsOneWidget);
    expect(find.text('Wi-Fi Direct'), findsOneWidget);
    expect(find.text('À distance (relais)'), findsOneWidget);
    expect(find.byKey(const Key('game-net-mode-sharedWifi')), findsOneWidget);
    expect(find.byKey(const Key('game-net-mode-hotspot')), findsOneWidget);
    expect(find.byKey(const Key('game-net-mode-wifiDirect')), findsOneWidget);
    expect(find.byKey(const Key('game-net-mode-relay')), findsOneWidget);
    expect(find.byKey(const Key('game-net-code')), findsOneWidget);

    final join = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Rejoindre'),
    );
    expect(join.onPressed, isNull, reason: 'champ vide → rien à rejoindre');

    await tester.enterText(find.byKey(const Key('game-net-code')), 'noklyr-mp:x');
    await tester.pump();

    final joinRempli = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Rejoindre'),
    );
    expect(joinRempli.onPressed, isNotNull);
  });

  testWidgets('(b) hotspot refusé par la plateforme : visible mais grisé',
      (tester) async {
    final session = _FakeSession();
    addTearDown(session.dispose);

    await _pumpSheet(
      tester,
      session,
      hotspotProbe: () async => (supported: false, locationGranted: false),
    );

    final button = tester.widget<OutlinedButton>(
      find.byKey(const Key('game-net-mode-hotspot')),
    );
    expect(button, isA<ButtonStyleButton>());
    expect(button.enabled, isFalse, reason: 'mode indisponible → onPressed null');
    expect(button.onPressed, isNull);
    expect(find.text(_hostReason), findsOneWidget);

    // Les modes disponibles restent, eux, actionnables.
    final shared = tester.widget<OutlinedButton>(
      find.byKey(const Key('game-net-mode-sharedWifi')),
    );
    expect(shared.enabled, isTrue);
  });

  testWidgets('(c) hôte : IP affichée et encodée dans le QR', (tester) async {
    final calls = _spyQrChannel();
    final session = _FakeSession.hosting(
      mode: GameNetMode.sharedWifi,
      shareUrl: _shareUrl,
      ipUrl: _ipUrl,
    );
    addTearDown(session.dispose);

    await _pumpSheet(tester, session);

    final liens = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((w) => w.data)
        .toList();
    expect(liens, contains(_ipUrl));

    expect(calls, hasLength(1));
    expect(calls.single.method, 'generateQrPng');
    expect((calls.single.arguments as Map)['content'], _ipUrl,
        reason: 'le QR encode l\'URL en IP, pas le nom mDNS');
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Copier'), findsOneWidget);

    await tester.tap(find.text('Copier'));
    await tester.pump();
    expect(find.text('Lien copié'), findsOneWidget);
  });

  testWidgets('(d) erreur de session : bannière avec le texte exact',
      (tester) async {
    final session = _FakeSession()
      ..error = _errorText
      ..mode = GameNetMode.sharedWifi;
    addTearDown(session.dispose);

    await _pumpSheet(tester, session);

    expect(find.byType(NoklyrErrorBanner), findsOneWidget);
    expect(find.text(_errorText), findsOneWidget);
  });

  testWidgets('(e) deux pairs + hôte : deux lignes de pairs, compteur à 3',
      (tester) async {
    const peers = [
      GameNetPeer(id: 'g1', name: 'Bob'),
      GameNetPeer(id: 'g2', name: 'Cara'),
    ];
    final session = _FakeSession.hosting(
      mode: GameNetMode.sharedWifi,
      shareUrl: _shareUrl,
      ipUrl: _ipUrl,
      players: peers,
    );
    addTearDown(session.dispose);

    await _pumpSheet(tester, session);

    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('Cara'), findsOneWidget);
    expect(find.text('Ana (vous)'), findsOneWidget);
    expect(find.byIcon(Icons.person_outline), findsNWidgets(3));
    expect(session.playerCount, 3);
    expect(find.text('3 JOUEURS'), findsOneWidget);
  });

  testWidgets('(f) mode relais : saisie URL, persistance et appel host(relay)',
      (tester) async {
    final prefs = RelayPreferences();
    await prefs.setBaseUrl(null);
    addTearDown(() => prefs.setBaseUrl(null));

    final session = _FakeSession();
    addTearDown(session.dispose);

    await _pumpSheet(tester, session);

    expect(find.byKey(const Key('game-net-relay-url')), findsNothing);
    await tester.tap(find.byKey(const Key('game-net-mode-relay')));
    await tester.pump();

    expect(find.byKey(const Key('game-net-relay-url')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('game-net-relay-url')),
      'https://relay.test/',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('game-net-relay-go')));
    await tester.pumpAndSettle();

    expect(session.hostCalls, [GameNetMode.relay]);
    expect(session.lastRelayBaseUrl, 'https://relay.test');
    expect(await prefs.baseUrl(), 'https://relay.test');
  });

  testWidgets('(g) hôte relais : URL HTTPS affichée, QR encodé, nom de salle',
      (tester) async {
    const joinUrl = 'https://relay.test/r/ABC123?t=0123456789abcdef';
    final calls = _spyQrChannel();
    final session = _FakeSession.hosting(
      mode: GameNetMode.relay,
      shareUrl: joinUrl,
      ipUrl: null,
      shareName: 'ABC123 · relay.test',
    );
    addTearDown(session.dispose);

    await _pumpSheet(tester, session);

    final liens = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((w) => w.data)
        .toList();
    expect(liens, contains(joinUrl));
    expect(find.text('Relais : ABC123 · relay.test'), findsOneWidget);
    expect(calls, hasLength(1));
    expect((calls.single.arguments as Map)['content'], joinUrl);
  });

  testWidgets('(h) Host public filtré + installation 1-tap via SSH + hébergement',
      (tester) async {
    final prefs = RelayPreferences();
    await prefs.setBaseUrl(null);
    await prefs.setSelectedNodeId(null);
    addTearDown(() async {
      await prefs.setBaseUrl(null);
      await prefs.setSelectedNodeId(null);
    });

    var installed = false;
    var sshCalls = 0;
    final installer = RelayHostInstaller(
      httpClient: MockClient((req) async {
        if (req.url.path == '/health' && installed) {
          return http.Response('{"ok":true}', 200);
        }
        return http.Response('down', 503);
      }),
      execOverride: (_, _, {key, trustFingerprint}) async {
        sshCalls++;
        installed = true;
        return const SnippetExecutionResult(
          command: '',
          stdout: 'NOKLYR_RELAY_READY\n',
          stderr: '',
          exitCode: 0,
          durationMs: 90,
        );
      },
    );

    final nodes = [
      SshNode(
        id: 'pub-1',
        label: 'VPS Paris',
        host: '203.0.113.10',
        username: 'root',
        authKind: SshAuthKind.ed25519Key,
        createdAt: DateTime(2026),
      ),
      SshNode(
        id: 'ts-1',
        label: 'Mac Tailscale',
        host: '100.64.0.12',
        username: 'jeremy',
        authKind: SshAuthKind.ed25519Key,
        createdAt: DateTime(2026),
      ),
      SshNode(
        id: 'lan-1',
        label: 'Pi LAN',
        host: '192.168.1.20',
        username: 'pi',
        authKind: SshAuthKind.ed25519Key,
        createdAt: DateTime(2026),
      ),
      SshNode(
        id: 'bastion-1',
        label: 'Via Bastion',
        host: '198.51.100.2',
        username: 'ops',
        authKind: SshAuthKind.ed25519Key,
        accessMode: SshAccessMode.bastion,
        createdAt: DateTime(2026),
      ),
    ];

    final session = _FakeSession();
    addTearDown(session.dispose);

    await _pumpSheet(
      tester,
      session,
      relayInstaller: installer,
      loadNodes: () async => nodes,
    );

    await tester.tap(find.byKey(const Key('game-net-mode-relay')));
    await tester.pumpAndSettle();

    expect(find.text('VPS Paris (203.0.113.10)'), findsOneWidget);
    expect(find.textContaining('Mac Tailscale'), findsNothing);
    expect(find.textContaining('Pi LAN'), findsNothing);
    expect(find.textContaining('Via Bastion'), findsNothing);

    final installBtn = find.byKey(const Key('game-net-relay-install-btn'));
    expect(installBtn, findsOneWidget);
    await tester.tap(installBtn);
    await tester.pumpAndSettle();

    expect(sshCalls, 1);
    expect(session.hostCalls, [GameNetMode.relay]);
    expect(session.lastRelayBaseUrl, 'http://203.0.113.10:8099');
  });

  testWidgets('(i) deux invités visibles même si noms proches + pseudo modifiable',
      (tester) async {
    final prefs = RelayPreferences();
    await prefs.setPlayerName(null);
    addTearDown(() => prefs.setPlayerName(null));

    const peers = [
      GameNetPeer(id: 'g1', name: 'Invité'),
      GameNetPeer(id: 'g2', name: 'Invité'),
    ];
    final session = _FakeSession.hosting(
      mode: GameNetMode.sharedWifi,
      shareUrl: _shareUrl,
      ipUrl: _ipUrl,
      players: peers,
    );
    addTearDown(session.dispose);

    await _pumpSheet(tester, session);

    expect(find.text('Ana (vous)'), findsOneWidget);
    expect(find.text('Invité'), findsNWidgets(2));
    expect(find.byIcon(Icons.person_outline), findsNWidgets(3));
    expect(find.text('3 JOUEURS'), findsOneWidget);
  });

  testWidgets('(j) pseudo personnalisé persisté et transmis à session.host',
      (tester) async {
    final prefs = RelayPreferences();
    await prefs.setPlayerName(null);
    addTearDown(() => prefs.setPlayerName(null));

    final session = _FakeSession();
    addTearDown(session.dispose);

    String? latestName;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GameNetSheet(
            session: session,
            game: _game,
            playerName: 'Hôte',
            onPlayerNameChanged: (v) => latestName = v,
            hotspotProbe: _hotspotReady,
            wifiDirectProbe: () async => _wifiDirectReady,
            relayPreferences: prefs,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('game-net-player-name')),
      'Jeremy',
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('game-net-mode-sharedWifi')));
    await tester.pumpAndSettle();

    expect(latestName, 'Jeremy');
    expect(session.lastPlayerName, 'Jeremy');
    expect(await prefs.playerName(), 'Jeremy');
  });

  testWidgets('(k) relais obsolète v0.1.0 : mise à jour 1-tap SSH vers v0.2.0',
      (tester) async {
    var version = '0.1.0';
    var sshUpdateCalls = 0;
    final installer = RelayHostInstaller(
      httpClient: MockClient((req) async {
        if (req.url.path == '/health') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'version': version,
              'maxPageBytes': 524288,
            }),
            200,
          );
        }
        return http.Response('down', 404);
      }),
      execOverride: (_, cmd, {key, trustFingerprint}) async {
        sshUpdateCalls++;
        expect(cmd, contains('NOKLYR_RELAY_UPDATED'));
        version = targetRelayVersion;
        return const SnippetExecutionResult(
          command: '',
          stdout: 'NOKLYR_RELAY_UPDATED\n',
          stderr: '',
          exitCode: 0,
          durationMs: 80,
        );
      },
    );

    final nodes = [
      SshNode(
        id: 'pub-1',
        label: 'OVH',
        host: '137.74.42.224',
        username: 'root',
        authKind: SshAuthKind.ed25519Key,
        createdAt: DateTime(2026),
      ),
    ];

    final session = _FakeSession();
    addTearDown(session.dispose);

    await _pumpSheet(
      tester,
      session,
      relayInstaller: installer,
      loadNodes: () async => nodes,
    );

    await tester.tap(find.byKey(const Key('game-net-mode-relay')));
    await tester.pumpAndSettle();

    expect(find.text('v0.1.0 · MAJ'), findsOneWidget);
    final updateBtn = find.byKey(const Key('game-net-relay-update-btn'));
    expect(updateBtn, findsOneWidget);

    await tester.tap(updateBtn);
    await tester.pumpAndSettle();

    expect(sshUpdateCalls, 1);
    expect(find.text('v$targetRelayVersion'), findsOneWidget);
    expect(find.byKey(const Key('game-net-relay-update-btn')), findsNothing);
    expect(find.byKey(const Key('game-net-relay-host-btn')), findsOneWidget);
  });
}
