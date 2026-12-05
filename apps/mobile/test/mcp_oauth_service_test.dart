import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/mcp_oauth_service.dart';

import 'support/mcp_oauth_test_server.dart';

/// Discovery and dynamic client registration against a real loopback server.
void main() {
  // flutter_test installs an HttpOverrides that answers 400 to every request;
  // these tests need the real loopback socket.
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  final server = FakeOAuthServer();
  late McpOAuthService service;

  setUp(() async {
    await server.start();
    service = McpOAuthService();
  });

  tearDown(() async {
    service.close();
    await server.stop();
  });

  test('discover uses the resource_metadata link of WWW-Authenticate', () async {
    server.handler = (request) async {
      if (request.uri.path == '/.well-known/oauth-protected-resource') {
        return replyJson(request, server.protectedMetadata());
      }
      if (request.uri.path == '/.well-known/oauth-authorization-server') {
        return replyJson(request, server.serverMetadata());
      }
    };

    final result = await service.discover(
      '${server.origin}/mcp/user',
      wwwAuthenticate:
          'Bearer resource_metadata="${server.origin}/.well-known/oauth-protected-resource"',
    );

    // The header points at the plain location; the derived fallback would have
    // been the path-suffixed one, so its absence proves the header was used.
    expect(server.requests.first.path, '/.well-known/oauth-protected-resource');
    expect(server.requests.first.headers['accept'], 'application/json');
    expect(result.resourceUrl, '${server.origin}/mcp/user');
    expect(result.authorizationServer, server.origin);
    expect(result.authorizationEndpoint, '${server.origin}/oauth/authorize');
    expect(result.tokenEndpoint, '${server.origin}/oauth/token');
    expect(result.registrationEndpoint, '${server.origin}/oauth/register');
    expect(result.revocationEndpoint, '${server.origin}/oauth/revoke');
    expect(result.scopesSupported, ['read:bots', 'write:commands']);
  });

  test('discover falls back to derived well-known and openid metadata', () async {
    server.handler = (request) async {
      if (request.uri.path ==
          '/.well-known/oauth-protected-resource/mcp/user') {
        return replyJson(request, server.protectedMetadata());
      }
      if (request.uri.path == '/.well-known/openid-configuration') {
        return replyJson(request, server.serverMetadata());
      }
    };

    final result = await service.discover('${server.origin}/mcp/user');

    expect(
      server.requests.first.path,
      '/.well-known/oauth-protected-resource/mcp/user',
    );
    expect(
      server.requests.map((request) => request.path),
      contains('/.well-known/openid-configuration'),
    );
    expect(result.tokenEndpoint, '${server.origin}/oauth/token');
  });

  test('discover raises a typed error when metadata is not JSON', () async {
    server.handler = (request) async {
      request.response.statusCode = 200;
      request.response.write('<html>oops</html>');
      await request.response.close();
    };

    await expectLater(
      service.discover('${server.origin}/mcp/user'),
      throwsA(
        isA<McpOAuthException>().having(
          (error) => error.code,
          'code',
          'discovery_failed',
        ),
      ),
    );
  });

  test('register posts a public client and keeps the client id', () async {
    server.handler = (request) async {
      if (request.uri.path == '/oauth/register') {
        return replyJson(request, <String, dynamic>{
          'client_id': 'bcc_abc123',
          'client_id_issued_at': 1700000000,
          'token_endpoint_auth_method': 'none',
          'redirect_uris': [McpOAuthService.loopbackRedirectUri],
          'grant_types': ['authorization_code', 'refresh_token'],
          'response_types': ['code'],
        }, status: 201);
      }
    };

    final client = await service.register(
      discovery: server.discovery(),
      clientName: 'Noklyr Mobile',
      scope: ' read:bots write:commands ',
    );

    final request = server.requests.single;
    expect(request.method, 'POST');
    expect(request.path, '/oauth/register');
    expect(request.headers['content-type'], contains('application/json'));
    expect(request.json['client_name'], 'Noklyr Mobile');
    expect(request.json['redirect_uris'], [
      'http://127.0.0.1:8420/callback',
    ]);
    expect(request.json['token_endpoint_auth_method'], 'none');
    expect(request.json['grant_types'], ['authorization_code', 'refresh_token']);
    expect(request.json['response_types'], ['code']);
    expect(request.json['scope'], 'read:bots write:commands');
    expect(client.clientId, 'bcc_abc123');
    expect(client.redirectUri, McpOAuthService.loopbackRedirectUri);
    expect(client.clientSecret, isNull);
  });

  test('register keeps the secret only for a confidential client', () async {
    server.handler = (request) async {
      return replyJson(request, <String, dynamic>{
        'client_id': 'bcc_secret',
        'client_secret': 'shh',
        'token_endpoint_auth_method': 'client_secret_post',
      }, status: 201);
    };

    final client = await service.register(
      discovery: server.discovery(),
      clientName: 'Noklyr Mobile',
    );

    expect(client.clientSecret, 'shh');
  });

  test('register fails when no registration endpoint exists', () async {
    final noRegistration = McpOAuthDiscovery(
      resourceUrl: '${server.origin}/mcp/user',
      authorizationServer: server.origin,
      authorizationEndpoint: '${server.origin}/oauth/authorize',
      tokenEndpoint: '${server.origin}/oauth/token',
    );

    await expectLater(
      service.register(discovery: noRegistration, clientName: 'Noklyr'),
      throwsA(
        isA<McpOAuthException>().having(
          (error) => error.code,
          'code',
          'registration_not_supported',
        ),
      ),
    );
  });
}
