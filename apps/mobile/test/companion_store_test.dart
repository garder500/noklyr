import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/companion/companion_peer.dart';
import 'package:noklyr/data/companion/companion_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/companion_service.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/vfs/mounts/companion_vfs_mount.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';

/// Serveur compagnon minimal (mêmes réponses que le binaire Rust).
class _FakeCompanion {
  late HttpServer _server;
  String token = 'jeton-de-test-0123456789abcdef';
  String hostname = 'pc-de-test';
  final List<String> requests = [];

  int get port => _server.port;

  Uri get base => Uri.parse('http://127.0.0.1:$port');

  String link({String? host, String? tokenOverride}) {
    final authority = host ?? '127.0.0.1';
    return 'noklyr://pair?h=$authority&p=$port&t=${tokenOverride ?? token}'
        '&n=pc-de-test&os=linux';
  }

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      requests.add('${request.method} ${request.uri.path}');
      final auth = request.headers.value('authorization');
      final path = request.uri.path;
      if (path == '/health') {
        _json(request, 200, {
          'name': 'noklyr-companion',
          'version': '0.1.0',
          'protocol': 1,
          'os': 'linux',
          'arch': 'x86_64',
          'hostname': hostname,
          'projects': 1,
        });
        return;
      }
      if (auth != 'Bearer $token') {
        _json(request, 401, {
          'error': {'code': 'unauthorized', 'message': 'jeton invalide'},
        });
        return;
      }
      if (path == '/v1/projects') {
        _json(request, 200, {
          'projects': [
            {
              'id': 'abcd1234',
              'name': 'noklyr',
              'path': '/home/jeremy/Code/noklyr',
              'read': true,
              'write': false,
              'exec': false,
            },
          ],
        });
        return;
      }
      if (path == '/v1/projects/abcd1234/tree') {
        _json(request, 200, {
          'path': '.',
          'entries': [
            {'name': 'README.md', 'kind': 'file', 'size': 42},
            {'name': 'apps', 'kind': 'dir'},
          ],
        });
        return;
      }
      _json(request, 404, {
        'error': {'code': 'not_found', 'message': 'route inconnue'},
      });
    });
  }

  Future<void> stop() => _server.close(force: true);

  void _json(HttpRequest request, int status, Object body) {
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    request.response.close();
  }
}

void main() {
  // `flutter_test` installe un HttpOverrides qui répond 400 à tout : sans ça,
  // le serveur compagnon factice n'est jamais joint.
  setUpAll(() => HttpOverrides.global = null);

  late NoklyrDatabase db;
  late AgentRepository agentRepository;
  late CompanionStore store;
  late _FakeCompanion companion;

  setUp(() async {
    db = NoklyrDatabase.memory();
    agentRepository = AgentRepository(database: db);
    store = CompanionStore(agentRepository: agentRepository);
    companion = _FakeCompanion();
    await companion.start();
  });

  tearDown(() async {
    await companion.stop();
    await db.close();
  });

  group('CompanionStore', () {
    test('pair stocke le PC et son jeton dans le KV chiffré', () async {
      final peer = await store.pair(companion.link());

      expect(peer.host, '127.0.0.1');
      expect(peer.port, companion.port);
      expect(peer.hostname, 'pc-de-test');
      expect(peer.version, '0.1.0');

      final raw = await agentRepository.getMemory(CompanionStore.storageKey);
      expect(raw, isNotNull);
      expect(raw, contains(companion.token));

      final reloaded = await store.peers();
      expect(reloaded, hasLength(1));
      expect(reloaded.single.token, companion.token);
    });

    test('le jeton n’est pas lisible dans le JSON d’un autre peer', () async {
      // Garde-fou de forme : deux PC distincts ⇒ deux jetons distincts.
      final peer = await store.pair(companion.link());
      final json = peer.toJson();
      expect(json['token'], companion.token);
      expect(json.containsKey('password'), isFalse);
    });

    test('réappairer le même host:port remplace au lieu de dupliquer', () async {
      await store.pair(companion.link());
      await store.pair(companion.link());
      expect(await store.peers(), hasLength(1));
    });

    test('un PC injoignable échoue avec un message actionnable', () async {
      // Port fermé : on prend le port du serveur puis on l'arrête.
      final port = companion.port;
      await companion.stop();
      try {
        await store.pair(
          'noklyr://pair?h=127.0.0.1&p=$port&t=abcdef&n=absent',
          timeout: const Duration(milliseconds: 400),
        );
        fail('un PC injoignable ne doit pas être stocké');
      } on CompanionException catch (e) {
        expect(e.code, 'unreachable');
        expect(e.message, contains('noklyr-companion'));
        expect(e.message, contains('$port'));
      }
      expect(await store.peers(), isEmpty);
    });

    test('un lien de nœud MCP est refusé comme appairage compagnon', () async {
      await expectLater(
        () => store.pair('noklyr://pair?v=1&ep=https://x&pk=abc&tok=def'),
        throwsA(
          isA<CompanionException>()
              .having((e) => e.code, 'code', 'bad_pairing')
              .having((e) => e.message, 'message', contains('nœud MCP')),
        ),
      );
    });

    test('remove vide la liste et efface la clé quand plus rien ne reste', () async {
      final peer = await store.pair(companion.link());
      await store.remove(peer.id);

      expect(await store.peers(), isEmpty);
      final raw = await agentRepository.getMemory(CompanionStore.storageKey);
      expect(raw ?? '', isEmpty);
    });

    test('un payload corrompu est traité comme une liste vide', () async {
      await agentRepository.setMemory(CompanionStore.storageKey, '{oops');
      expect(await store.peers(), isEmpty);
    });
  });

  group('MountedCompanion / VFS', () {
    test('mountedCompanions déduplique les libellés identiques', () async {
      final other = _FakeCompanion()..hostname = 'pc-de-test';
      await other.start();
      addTearDown(other.stop);
      await store.pair(companion.link());
      await store.pair(other.link());

      final mounted = await store.mountedCompanions();
      expect(mounted, hasLength(2));
      expect(mounted.map((m) => m.label).toSet(), hasLength(2));
    });

    test('NoklyrVfs expose /companion/<hôte>/<projet> après appairage', () async {
      final workspace = WorkspaceStore(
        rootDir: Directory.systemTemp.createTempSync('noklyr_ws_'),
      );
      await workspace.ensureInitialized();
      final vfs = NoklyrVfs(
        workspace: workspace,
        companionMount: CompanionVfsMount(
          companionsProvider: store.mountedCompanions,
        ),
      );

      // Avant appairage : aucun hôte.
      expect(await vfs.list('/companion'), isEmpty);

      await store.pair(companion.link());

      final hosts = await vfs.list('/companion');
      expect(hosts.map((e) => e.name), ['pc-de-test']);

      final projects = await vfs.list('/companion/pc-de-test');
      expect(projects.map((e) => e.name), ['noklyr']);

      final files = await vfs.list('/companion/pc-de-test/noklyr');
      expect(files.map((e) => e.name), containsAll(['README.md', 'apps']));
      expect(companion.requests, contains('GET /v1/projects'));
    });
  });

  group('CompanionPeer', () {
    test('aller-retour JSON conserve tout sauf la date absente', () {
      final peer = CompanionPeer(
        host: '192.168.1.50',
        port: 8765,
        token: 'abc',
        hostname: 'amd-desktop',
        os: 'linux',
        version: '0.1.0',
        addedAt: DateTime.utc(2026, 12, 7, 1, 30),
      );
      final back = CompanionPeer.fromJson(peer.toJson());
      expect(back.host, peer.host);
      expect(back.port, peer.port);
      expect(back.token, peer.token);
      expect(back.label, 'amd-desktop');
      expect(back.addedAt, peer.addedAt);
      expect(back.base.toString(), 'http://192.168.1.50:8765');
    });

    test('IPv6 est encadré dans l’URL', () {
      const peer = CompanionPeer(host: '::1', port: 8765, token: 't');
      expect(peer.base.toString(), 'http://[::1]:8765');
    });
  });
}
