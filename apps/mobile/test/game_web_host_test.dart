import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Brightness;

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/game_net/game_web_host.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

const _token = 'a1b2c3';
const _canary = 'NOKLYR-CANARY-42';
const _t = Duration(seconds: 5);

MiniGame _game() => MiniGame(
  id: 'pong-net',
  title: 'Pong Réseau',
  description: 'jeu de test',
  htmlCode: '<!DOCTYPE html><html><head><title>Pong</title></head>'
      '<body><canvas id="c" data-canary="$_canary"></canvas>'
      '<script>window.__gameBooted = true;</script></body></html>',
  updatedAt: DateTime(2026),
  createdAt: DateTime(2026),
);

typedef _Reply = ({int status, String type, String body});

void main() {
  // flutter_test installe un HttpOverrides qui répond 400 à toute requête :
  // on veut un vrai socket loopback, comme le navigateur d'un invité.
  setUpAll(() => HttpOverrides.global = null);

  late HttpServer server;
  late Uri base;

  setUpAll(() async {
    final host = GameWebHost(
      game: _game(),
      token: _token,
      brightness: Brightness.dark,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(host.handle);
    base = Uri.parse('http://127.0.0.1:${server.port}/');
  });

  tearDownAll(() => server.close(force: true));

  /// GET/POST direct, sans proxy : imite le navigateur d'un invité.
  Future<_Reply> send(String method, String pathAndQuery) async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final request = await client
          .openUrl(method, base.resolve(pathAndQuery))
          .timeout(_t);
      final response = await request.close().timeout(_t);
      final body = await response.transform(utf8.decoder).join().timeout(_t);
      return (
        status: response.statusCode,
        type: (response.headers.contentType?.toString() ?? '').toLowerCase(),
        body: body,
      );
    } finally {
      client.close(force: true);
    }
  }

  test('a. GET / avec le bon jeton : page complète et jouable', () async {
    final reply = await send('GET', '/?t=$_token');
    expect(reply.status, 200);
    expect(reply.type, contains('text/html'));
    expect(reply.type, contains('charset=utf-8'));
    expect(reply.body, contains('Pong Réseau'), reason: 'titre du jeu');
    expect(reply.body, contains('window.NoklyrMultiplayer'), reason: 'shim');
    expect(reply.body, contains(_canary), reason: 'htmlCode servi tel quel');
    expect(reply.body, contains('/ws'), reason: 'le shim parle au WS hôte');
  });

  test('a bis. en-têtes no-store et Connection: close', () async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final request = await client
          .getUrl(base.resolve('/?t=$_token'))
          .timeout(_t);
      final response = await request.close().timeout(_t);
      await response.drain<void>().timeout(_t);
      expect(response.headers.value('cache-control'), 'no-store');
      expect(response.headers.value('connection'), 'close');
    } finally {
      client.close(force: true);
    }
  });

  test('b. jeton absent ou faux : 403 sans le code du jeu', () async {
    for (final query in ['', '?t=', '?t=ffffff', '?t=${_token}x']) {
      final reply = await send('GET', '/$query');
      expect(reply.status, 403, reason: 'query "$query"');
      expect(reply.body, isNot(contains(_canary)), reason: 'query "$query"');
      expect(
        reply.body,
        isNot(contains('window.NoklyrMultiplayer')),
        reason: 'query "$query"',
      );
      expect(reply.body, isNot(contains('Pong Réseau')));
    }
  });

  test('c. POST / : 405', () async {
    final reply = await send('POST', '/?t=$_token');
    expect(reply.status, 405);
  });

  test('d. GET /inconnu : 404', () async {
    final reply = await send('GET', '/inconnu?t=$_token');
    expect(reply.status, 404);
    expect(reply.body, isNot(contains(_canary)));
  });

  test('e. aucune URL absolue http(s) : jouable hors ligne', () async {
    final reply = await send('GET', '/?t=$_token');
    final absolute = RegExp(r'https?://', caseSensitive: false);
    expect(absolute.allMatches(reply.body), isEmpty);
    expect(reply.body, isNot(contains('//cdn')));
    expect(reply.body, isNot(contains('fonts.')));
  });

  test('f. wsPath relais : wss://, chemin /v1/rooms/... sans jeton ni http(s)://',
      () async {
    const relayToken = '0123456789abcdef';
    final relayPage = GameWebHost(
      game: _game(),
      token: relayToken,
      brightness: Brightness.dark,
      wsPath: '/v1/rooms/ABC123/ws?t={t}',
    ).buildPage();

    expect(relayPage, contains('/v1/rooms/ABC123/ws?t={t}'));
    expect(relayPage, contains('wss://'));
    expect(relayPage, contains('window.NoklyrMultiplayer'));
    expect(relayPage, isNot(contains(relayToken)));
    final absolute = RegExp(r'https?://', caseSensitive: false);
    expect(absolute.allMatches(relayPage), isEmpty);
  });

  test('g. lobby pre-jeu propre, nom dote hote, rename et zero http(s)://', () {
    final page = GameWebHost(
      game: _game(),
      token: '0123456789abcdef',
      brightness: Brightness.dark,
      hostName: 'Jeremy',
    ).buildPage();

    expect(page, contains('#nb-lobby'));
    expect(page, contains("lobby.id = 'nb-lobby'"));
    expect(page, contains('nb-name-input'));
    expect(page, contains('nb-roster'));
    expect(page, contains('Entrer dans le jeu'));
    expect(page, contains('Jeremy'));
    expect(page, contains('noklyr.mp.pseudo'));
    expect(page, contains("t: 'rename'"));
    final absolute = RegExp(r'https?://', caseSensitive: false);
    expect(absolute.allMatches(page), isEmpty);
  });
}
