import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/mcp_oauth_service.dart';

import 'support/mcp_oauth_test_server.dart';

/// PKCE helpers, authorize URL, redirect parsing and token grants.
void main() {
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

  test('buildAuthorizeUrl carries PKCE S256, state and resource', () {
    final verifier = McpOAuthService.createVerifier();
    final state = McpOAuthService.createState();

    final url = McpOAuthService.buildAuthorizeUrl(
      discovery: server.discovery(),
      client: server.publicClient(),
      verifier: verifier,
      state: state,
      scopes: const ['read:bots', 'write:commands'],
    );

    expect(url.path, '/oauth/authorize');
    expect(url.queryParameters['response_type'], 'code');
    expect(url.queryParameters['client_id'], 'bcc_abc123');
    expect(
      url.queryParameters['redirect_uri'],
      'http://127.0.0.1:8420/callback',
    );
    expect(url.queryParameters['state'], state);
    expect(url.queryParameters['code_challenge_method'], 'S256');
    expect(
      url.queryParameters['code_challenge'],
      McpOAuthService.challengeFor(verifier),
    );
    expect(url.queryParameters['resource'], '${server.origin}/mcp/user');
    expect(url.queryParameters['scope'], 'read:bots write:commands');
    expect(url.queryParameters['iss'], isNull);
  });

  test('PKCE verifier and challenge match RFC 7636 S256', () {
    const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
    expect(
      McpOAuthService.challengeFor(verifier),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );

    final generated = McpOAuthService.createVerifier();
    expect(generated.length, 43);
    expect(generated, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
    expect(McpOAuthService.createState(), isNot(McpOAuthService.createState()));
  });

  test('parseRedirect reads success, error and rejects a foreign state', () {
    final ok = McpOAuthService.parseRedirect(
      Uri.parse(
        'noklyr://oauth/callback?code=abc&state=s1&iss=${server.origin}',
      ),
      expectedState: 's1',
    );
    expect(ok.isSuccess, isTrue);
    expect(ok.code, 'abc');
    expect(ok.error, isNull);
    expect(ok.issuer, server.origin);

    final failed = McpOAuthService.parseRedirect(
      Uri.parse(
        '${server.origin}?error=invalid_redirect_uri'
        '&error_description=bad+uri&state=s1&iss=${server.origin}',
      ),
      expectedState: 's1',
    );
    expect(failed.isSuccess, isFalse);
    expect(failed.error, 'invalid_redirect_uri');
    expect(failed.errorDescription, 'bad uri');
    expect(failed.issuer, server.origin);

    expect(
      () => McpOAuthService.parseRedirect(
        Uri.parse('${server.origin}?code=abc&state=other'),
        expectedState: 's1',
      ),
      throwsA(
        isA<McpOAuthException>().having(
          (error) => error.code,
          'code',
          'state_mismatch',
        ),
      ),
    );
  });

  test('exchangeCode posts the code and verifier and parses tokens', () async {
    server.handler = (request) async {
      if (request.uri.path == '/oauth/token') {
        return replyJson(request, <String, dynamic>{
          'access_token': 'at_123',
          'refresh_token': 'rt_456',
          'token_type': 'Bearer',
          'expires_in': 3600,
          'scope': 'read:bots',
        });
      }
    };

    final tokens = await service.exchangeCode(
      discovery: server.discovery(),
      client: server.publicClient(),
      code: 'the-code',
      verifier: 'the-verifier',
    );

    final request = server.requests.single;
    expect(
      request.headers['content-type'],
      contains('application/x-www-form-urlencoded'),
    );
    expect(request.path, '/oauth/token');
    expect(request.form['grant_type'], 'authorization_code');
    expect(request.form['code'], 'the-code');
    expect(request.form['code_verifier'], 'the-verifier');
    expect(request.form['redirect_uri'], 'http://127.0.0.1:8420/callback');
    expect(request.form['client_id'], 'bcc_abc123');
    expect(request.form['resource'], '${server.origin}/mcp/user');
    expect(request.form.containsKey('client_secret'), isFalse);

    expect(tokens.accessToken, 'at_123');
    expect(tokens.refreshToken, 'rt_456');
    expect(tokens.tokenType, 'Bearer');
    expect(tokens.scope, 'read:bots');
    final expiresAt = tokens.expiresAt;
    expect(expiresAt, isNotNull);
    expect(
      expiresAt!.isAfter(DateTime.now().add(const Duration(minutes: 59))),
      isTrue,
    );
    expect(
      expiresAt.isBefore(DateTime.now().add(const Duration(minutes: 61))),
      isTrue,
    );
    expect(tokens.isExpired, isFalse);
  });

  test('refresh keeps the previous refresh token when none is returned', () async {
    server.handler = (request) async {
      if (request.uri.path == '/oauth/token') {
        return replyJson(request, <String, dynamic>{
          'access_token': 'at_new',
          'token_type': 'Bearer',
          'expires_in': 60,
        });
      }
    };

    final tokens = await service.refresh(
      discovery: server.discovery(),
      client: McpOAuthClient(
        clientId: 'bcc_abc123',
        redirectUri: McpOAuthService.loopbackRedirectUri,
        clientSecret: 'shh',
      ),
      refreshToken: 'rt_old',
    );

    final form = server.requests.single.form;
    expect(form['grant_type'], 'refresh_token');
    expect(form['refresh_token'], 'rt_old');
    expect(form['client_id'], 'bcc_abc123');
    expect(form['client_secret'], 'shh');
    expect(tokens.accessToken, 'at_new');
    expect(tokens.refreshToken, 'rt_old');
    expect(tokens.expiresAt, isNotNull);
  });

  test('token endpoint errors keep the server error code', () async {
    server.handler = (request) async {
      return replyJson(request, <String, dynamic>{
        'error': 'invalid_grant',
        'error_description': 'authorization code is invalid',
      }, status: 400);
    };

    await expectLater(
      service.exchangeCode(
        discovery: server.discovery(),
        client: server.publicClient(),
        code: 'stale',
        verifier: 'verifier',
      ),
      throwsA(
        isA<McpOAuthException>()
            .having((error) => error.code, 'code', 'invalid_grant')
            .having(
              (error) => error.message,
              'message',
              'authorization code is invalid',
            ),
      ),
    );
  });
}
