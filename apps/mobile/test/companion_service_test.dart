import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noklyr/data/services/companion_service.dart';

const _token = '0123456789abcdef0123456789abcdef';
final _base = Uri.parse('http://192.168.1.50:8765');

const _healthJson =
    '{"name":"noklyr-companion","version":"0.1.0","protocol":1,'
    '"os":"linux","arch":"x86_64","hostname":"jeremy-pc","projects":3}';

/// Faux transport : aucun socket, aucune base de données.
CompanionService _service(
  List<http.Request> seen,
  http.Response Function(http.Request request) respond,
) {
  final client = MockClient((request) async {
    seen.add(request);
    return respond(request);
  });
  return CompanionService(base: _base, token: _token, httpClient: client);
}

http.Response _json(String body, [int status = 200]) => http.Response(
  body,
  status,
  headers: const {'content-type': 'application/json'},
);

void main() {
  group('probe /health', () {
    test('parse une réponse valide', () async {
      final health = await CompanionService.probe(
        base: _base,
        httpClient: MockClient((_) async => _json(_healthJson)),
      );

      expect(health, isNotNull);
      expect(health!.name, 'noklyr-companion');
      expect(health.version, '0.1.0');
      expect(health.protocol, 1);
      expect(health.os, 'linux');
      expect(health.arch, 'x86_64');
      expect(health.hostname, 'jeremy-pc');
      expect(health.projects, 3);
    });

    test('renvoie null pour un hôte étranger', () async {
      final health = await CompanionService.probe(
        base: _base,
        httpClient: MockClient(
          (_) async => _json('{"name":"autre-serveur","version":"9"}'),
        ),
      );

      expect(health, isNull);
    });

    test('renvoie null sur JSON invalide ou statut non 200', () async {
      expect(
        await CompanionService.probe(
          base: _base,
          httpClient: MockClient((_) async => _json('<html>')),
        ),
        isNull,
      );
      expect(
        await CompanionService.probe(
          base: _base,
          httpClient: MockClient((_) async => _json(_healthJson, 503)),
        ),
        isNull,
      );
    });

    test('renvoie null quand rien ne répond avant le délai', () async {
      final pending = Completer<http.Response>();
      final health = await CompanionService.probe(
        base: _base,
        timeout: const Duration(milliseconds: 40),
        httpClient: MockClient((_) => pending.future),
      );

      expect(health, isNull);
    }, timeout: const Timeout(Duration(seconds: 5)));
  });

  group('pairingFromUri', () {
    test('parse un QR complet', () {
      final pairing = CompanionService.pairingFromUri(
        'noklyr://pair?h=192.168.1.50&p=8765&t=$_token&n=jeremy-pc&os=linux',
      );

      expect(pairing.host, '192.168.1.50');
      expect(pairing.port, 8765);
      expect(pairing.token, _token);
      expect(pairing.hostname, 'jeremy-pc');
      expect(pairing.os, 'linux');
      expect(pairing.base.toString(), 'http://192.168.1.50:8765');
    });

    test('tolère les paramètres optionnels absents', () {
      final pairing = CompanionService.pairingFromUri(
        'noklyr://pair?h=10.0.0.2&p=9000&t=$_token',
      );

      expect(pairing.hostname, isNull);
      expect(pairing.os, isNull);
      expect(pairing.port, 9000);
    });

    final Matcher rejects = throwsA(
      isA<CompanionException>().having((e) => e.code, 'code', 'bad_pairing'),
    );

    test('rejette un schéma inconnu', () {
      expect(
        () => CompanionService.pairingFromUri(
          'https://pair?h=1.2.3.4&p=8765&t=$_token',
        ),
        rejects,
      );
    });

    test('rejette un hôte manquant', () {
      expect(
        () => CompanionService.pairingFromUri('noklyr://pair?p=8765&t=$_token'),
        rejects,
      );
    });

    test('rejette un jeton vide', () {
      expect(
        () => CompanionService.pairingFromUri('noklyr://pair?h=1.2.3.4&p=8765&t='),
        rejects,
      );
    });

    test('rejette un port hors 1..65535', () {
      expect(
        () => CompanionService.pairingFromUri(
          'noklyr://pair?h=1.2.3.4&p=0&t=$_token',
        ),
        rejects,
      );
      expect(
        () => CompanionService.pairingFromUri(
          'noklyr://pair?h=1.2.3.4&p=70000&t=$_token',
        ),
        rejects,
      );
    });
  });

  group('appels protégés', () {
    test('Authorization présent sur chaque route /v1', () async {
      final seen = <http.Request>[];
      final service = _service(seen, (request) {
        return switch (request.url.path) {
          '/v1/projects' => _json('{"projects":[]}'),
          _ => _json('{"path":"."}'),
        };
      });

      await service.listProjects();
      await service.listTree('3f9a1c2b');
      await service.readFile('3f9a1c2b', 'README.md');
      await service.writeFile('3f9a1c2b', 'notes/todo.md', 'ok');
      await service.exec('3f9a1c2b', const ['git', 'status']);

      expect(seen, hasLength(5));
      for (final request in seen) {
        expect(request.headers['Authorization'], 'Bearer $_token');
        expect(request.headers['Accept'], 'application/json');
      }
    });

    test('listProjects et listTree décodent les entités', () async {
      final seen = <http.Request>[];
      final service = _service(seen, (request) {
        if (request.url.path == '/v1/projects') {
          return _json(
            '{"projects":[{"id":"3f9a1c2b","name":"noklyr",'
            '"path":"/home/jeremy/Code/noklyr","read":true,"write":false,"exec":true}]}',
          );
        }
        return _json(
          '{"path":".","entries":[{"name":"apps","kind":"dir"},'
          '{"name":"README.md","kind":"file","size":1234,'
          '"modified":"2026-12-05T02:00:00Z"}]}',
        );
      });

      final projects = await service.listProjects();
      expect(projects.single.id, '3f9a1c2b');
      expect(projects.single.write, isFalse);
      expect(projects.single.exec, isTrue);

      final tree = await service.listTree('3f9a1c2b', path: 'apps', depth: 2);
      expect(tree.entries, hasLength(2));
      expect(tree.entries.first.isDir, isTrue);
      expect(tree.entries.last.size, 1234);
      expect(tree.entries.last.modified, isNotNull);

      final treeRequest = seen.last;
      expect(treeRequest.url.path, '/v1/projects/3f9a1c2b/tree');
      expect(treeRequest.url.queryParameters, {'path': 'apps', 'depth': '2'});
    });

    test('readFile transmet path et max_bytes', () async {
      final seen = <http.Request>[];
      final service = _service(
        seen,
        (_) => _json(
          '{"path":"README.md","size":1234,"truncated":true,'
          '"encoding":"utf-8","content":"# Noklyr"}',
        ),
      );

      final file = await service.readFile('3f9a1c2b', 'README.md', maxBytes: 512);
      expect(file.content, '# Noklyr');
      expect(file.truncated, isTrue);
      expect(file.isBase64, isFalse);

      expect(seen.single.method, 'GET');
      expect(seen.single.url.path, '/v1/projects/3f9a1c2b/file');
      expect(seen.single.url.queryParameters, {
        'path': 'README.md',
        'max_bytes': '512',
      });
    });

    test('exec envoie le payload argv + timeout_ms et lit la réponse', () async {
      final seen = <http.Request>[];
      final service = _service(
        seen,
        (_) => _json(
          '{"code":0,"stdout":" M lib/main.dart\\n","stderr":"",'
          '"truncated":false,"timed_out":false}',
        ),
      );

      final result = await service.exec(
        '3f9a1c2b',
        const ['git', 'status', '--short'],
        timeoutMs: 5000,
      );

      expect(result.ok, isTrue);
      expect(result.stdout, contains('lib/main.dart'));
      expect(result.stderr, isEmpty);
      expect(result.timedOut, isFalse);

      final request = seen.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/v1/projects/3f9a1c2b/exec');
      expect(jsonDecode(request.body), {
        'argv': ['git', 'status', '--short'],
        'timeout_ms': 5000,
      });
    });

    test('exec plafonne timeout_ms à 120000', () async {
      final seen = <http.Request>[];
      final service = _service(
        seen,
        (_) => _json('{"code":-1,"stdout":"","stderr":"","timed_out":true}'),
      );

      final result = await service.exec('id', const ['sleep'], timeoutMs: 999999);
      expect(result.timedOut, isTrue);
      expect(result.code, -1);
      expect(jsonDecode(seen.single.body)['timeout_ms'], 120000);
    });

    test('401 -> CompanionException unauthorized', () async {
      final service = _service(
        [],
        (_) => _json(
          '{"error":{"code":"unauthorized","message":"jeton invalide"}}',
          401,
        ),
      );

      await expectLater(
        service.listProjects(),
        throwsA(
          isA<CompanionException>()
              .having((e) => e.code, 'code', 'unauthorized')
              .having((e) => e.statusCode, 'status', 401)
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)
              .having((e) => e.message, 'message', 'jeton invalide'),
        ),
      );
    });

    test('403 en écriture -> forbidden avec message du serveur', () async {
      final service = _service(
        [],
        (_) => _json(
          '{"error":{"code":"forbidden","message":"projet en lecture seule"}}',
          403,
        ),
      );

      await expectLater(
        service.writeFile('3f9a1c2b', 'README.md', 'x'),
        throwsA(
          isA<CompanionException>()
              .having((e) => e.code, 'code', 'forbidden')
              .having((e) => e.statusCode, 'status', 403)
              .having((e) => e.isForbidden, 'isForbidden', isTrue)
              .having((e) => e.message, 'message', 'projet en lecture seule'),
        ),
      );
    });

    test('erreur sans JSON -> message français par défaut, pas de HTML', () async {
      final service = _service(
        [],
        (_) => http.Response('<html>Bad Gateway</html>', 500),
      );

      await expectLater(
        service.listTree('3f9a1c2b'),
        throwsA(
          isA<CompanionException>()
              .having((e) => e.code, 'code', 'internal')
              .having((e) => e.message, 'message', 'Erreur interne du compagnon.'),
        ),
      );
    });

    test('délai dépassé sur un appel -> CompanionException timeout', () async {
      final pending = Completer<http.Response>();
      final service = CompanionService(
        base: _base,
        token: _token,
        timeout: const Duration(milliseconds: 40),
        httpClient: MockClient((_) => pending.future),
      );

      await expectLater(
        service.listProjects(),
        throwsA(
          isA<CompanionException>()
              .having((e) => e.code, 'code', 'timeout')
              .having((e) => e.statusCode, 'status', isNull),
        ),
      );
    }, timeout: const Timeout(Duration(seconds: 5)));
  });
}
