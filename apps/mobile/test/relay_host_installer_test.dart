import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noklyr/data/services/game_net/relay_host_installer.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

SshNode _node({
  String id = 'n1',
  String label = 'VPS',
  required String host,
  SshAccessMode accessMode = SshAccessMode.direct,
}) =>
    SshNode(
      id: id,
      label: label,
      host: host,
      username: 'root',
      authKind: SshAuthKind.ed25519Key,
      accessMode: accessMode,
      createdAt: DateTime(2026),
    );

void main() {
  final previousOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = previousOverrides);

  test('isEligiblePublicHost filtre VPN/Mesh, LAN, Bastion et ReverseTunnel',
      () {
    final nodes = [
      _node(id: 'pub-ip', host: '203.0.113.10'),
      _node(id: 'pub-dns', host: 'relay.example.org'),
      _node(id: 'ts-ip', host: '100.64.0.12'),
      _node(id: 'ts-dns', host: 'box.ts.net'),
      _node(id: 'ts-legacy', host: 'box.tailscale.net'),
      _node(id: 'wg', host: 'srv.wg'),
      _node(id: 'lan-192', host: '192.168.1.20'),
      _node(id: 'lan-10', host: '10.0.0.5'),
      _node(id: 'lan-172', host: '172.16.0.4'),
      _node(id: 'local', host: 'localhost'),
      _node(id: 'mdns', host: 'pi.local'),
      _node(id: 'bastion', host: '198.51.100.2', accessMode: SshAccessMode.bastion),
      _node(
        id: 'rev',
        host: '198.51.100.3',
        accessMode: SshAccessMode.reverseTunnel,
      ),
      _node(id: 'empty', host: '   '),
    ];

    final eligible = RelayHostInstaller.eligibleHosts(nodes);
    expect(eligible.map((n) => n.id), ['pub-ip', 'pub-dns']);
  });

  test('defaultRelayUrlFor formate IPv4, domaine et IPv6', () {
    expect(
      RelayHostInstaller.defaultRelayUrlFor(_node(host: '203.0.113.10')),
      'http://203.0.113.10:8099',
    );
    expect(
      RelayHostInstaller.defaultRelayUrlFor(_node(host: 'vps.example.com')),
      'http://vps.example.com:8099',
    );
    expect(
      RelayHostInstaller.defaultRelayUrlFor(_node(host: '2001:db8::1')),
      'http://[2001:db8::1]:8099',
    );
  });

  test('buildInstallCommand inclut sonde locale, --from-release et quoting sûr',
      () {
    final cmd = RelayHostInstaller.buildInstallCommand(
      publicUrl: "http://203.0.113.10:8099",
    );
    expect(cmd, contains('http://127.0.0.1:8099/health'));
    expect(cmd, contains('--from-release'));
    expect(cmd, contains("--bind '0.0.0.0:8099'"));
    expect(cmd, contains("--public-url 'http://203.0.113.10:8099'"));
    expect(cmd, contains('NOKLYR_RELAY_ALREADY_RUNNING'));
    expect(cmd, contains('NOKLYR_RELAY_READY'));

    final quoted = RelayHostInstaller.buildInstallCommand(
      publicUrl: "http://a'b:8099",
    );
    expect(quoted, contains(r"""'http://a'"'"'b:8099'"""));
  });

  test('probeHealth répond true uniquement sur 200 {"ok":true}', () async {
    var status = 200;
    var body = '{"ok":true}';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      req.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(body);
      await req.response.close();
    });

    final installer = RelayHostInstaller();
    final base = 'http://127.0.0.1:${server.port}';
    expect(await installer.probeHealth(base), isTrue);

    body = '{"ok":false}';
    expect(await installer.probeHealth(base), isFalse);

    status = 500;
    body = '{"ok":true}';
    expect(await installer.probeHealth(base), isFalse);

    await server.close(force: true);
    expect(await installer.probeHealth(base), isFalse);
  });

  test('installOnNode : succès, pare-feu, TOFU et échec SSH', () async {
    final node = _node(label: 'VPS Paris', host: '203.0.113.10');
    var healthOk = true;
    final mockHttp = MockClient((req) async {
      if (req.url.path == '/health' && healthOk) {
        return http.Response(jsonEncode({'ok': true}), 200);
      }
      return http.Response('offline', 503);
    });

    // 1. Succès installation + /health OK
    final okInstaller = RelayHostInstaller(
      httpClient: mockHttp,
      execOverride: (_, _, {key, trustFingerprint}) async =>
          const SnippetExecutionResult(
        command: '',
        stdout: 'NOKLYR_RELAY_READY\n',
        stderr: '',
        exitCode: 0,
        durationMs: 120,
      ),
    );
    final ok = await okInstaller.installOnNode(node: node);
    expect(ok.ok, isTrue);
    expect(ok.alreadyRunning, isFalse);
    expect(ok.relayUrl, 'http://203.0.113.10:8099');

    // 2. Succès SSH mais port 8099 bloqué par pare-feu
    healthOk = false;
    final fw = await okInstaller.installOnNode(node: node);
    expect(fw.ok, isFalse);
    expect(fw.firewallSuspected, isTrue);
    expect(fw.message, contains('8099/tcp'));

    // 3. TOFU premier contact remonté sans contournement
    final tofuInstaller = RelayHostInstaller(
      httpClient: mockHttp,
      execOverride: (_, _, {key, trustFingerprint}) async {
        throw HostKeyFirstSeenException(
          host: '203.0.113.10',
          keyType: 'ssh-ed25519',
          fingerprint: 'SHA256:abc',
          nodeId: 'n1',
        );
      },
    );
    final tofu = await tofuInstaller.installOnNode(node: node);
    expect(tofu.ok, isFalse);
    expect(tofu.pendingTofuFirstSeen, isNotNull);
    expect(tofu.pendingTofuFirstSeen!.fingerprint, 'SHA256:abc');

    // 4. Échec commande distante non-zéro
    final failInstaller = RelayHostInstaller(
      httpClient: mockHttp,
      execOverride: (_, _, {key, trustFingerprint}) async =>
          const SnippetExecutionResult(
        command: '',
        stdout: '',
        stderr: 'permission denied',
        exitCode: 1,
        durationMs: 50,
      ),
    );
    final failed = await failInstaller.installOnNode(node: node);
    expect(failed.ok, isFalse);
    expect(failed.message, contains('permission denied'));
  });

  test('probeHealthInfo, compareSemver et updateOnNode', () async {
    expect(RelayHostInstaller.compareSemver('0.1.0', '0.2.0'), lessThan(0));
    expect(RelayHostInstaller.compareSemver('v0.2.0', '0.2.0'), 0);
    expect(RelayHostInstaller.compareSemver('0.2.1', '0.2.0'), greaterThan(0));

    final updateCmd = RelayHostInstaller.buildInstallCommand(
      publicUrl: 'http://203.0.113.10:8099',
      forceUpdate: true,
    );
    expect(updateCmd, contains('NOKLYR_RELAY_UPDATED'));
    expect(updateCmd, isNot(contains('NOKLYR_RELAY_ALREADY_RUNNING')));

    var currentVer = '0.1.0';
    final node = _node(label: 'VPS Paris', host: '203.0.113.10');
    final installer = RelayHostInstaller(
      httpClient: MockClient((req) async {
        if (req.url.path == '/health') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'version': currentVer,
              'maxPageBytes': 2097152,
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      }),
      execOverride: (_, _, {key, trustFingerprint}) async {
        currentVer = '0.2.0';
        return const SnippetExecutionResult(
          command: '',
          stdout: 'NOKLYR_RELAY_UPDATED\n',
          stderr: '',
          exitCode: 0,
          durationMs: 140,
        );
      },
    );

    final before = await installer.probeHealthInfo('http://203.0.113.10:8099');
    expect(before, isNotNull);
    expect(before!.version, '0.1.0');
    expect(before.isOutdated, isTrue);

    final updated = await installer.updateOnNode(node: node);
    expect(updated.ok, isTrue);
    expect(updated.updated, isTrue);
    expect(updated.health?.version, '0.2.0');
    expect(updated.health?.isOutdated, isFalse);
    expect(updated.message, contains('v0.2.0'));
  });
}
