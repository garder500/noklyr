import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/mcp_oauth_service.dart';
import 'package:noklyr/data/services/mcp_oauth_session.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

import 'support/mcp_oauth_test_server.dart';

/// The session binds the OAuth service to one stored server: authorize URL,
/// token persistence, pre-expiry refresh and 401 recovery.
void main() {
  // flutter_test installs an HttpOverrides that answers 400 to every request;
  // these tests need the real loopback socket.
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);

  late NoklyrDatabase db;
  late AgentRepository repository;
  late FakeOAuthServer fake;
  late McpOAuthService service;
  late McpOAuthSession session;
  late ExternalMcpServer mcp;
  late Map<String, dynamic> tokenPayload;
  var tokenCalls = 0;

  setUp(() async {
    db = NoklyrDatabase.memory();
    repository = AgentRepository(database: db);
    fake = FakeOAuthServer();
    await fake.start();
    service = McpOAuthService();
    session = McpOAuthSession(repository: repository, service: service);
    mcp = await repository.createExternalMcpServer(
      label: 'Bot Creator',
      url: '${fake.origin}/mcp/user',
    );
    tokenCalls = 0;
    tokenPayload = <String, dynamic>{
      'access_token': 'access-1',
      'refresh_token': 'refresh-1',
      'expires_in': 3600,
      'scope': 'read:bots write:commands',
      'token_type': 'Bearer',
    };
    fake.handler = (request) async {
      switch (request.uri.path) {
        case '/.well-known/oauth-protected-resource/mcp/user':
          return replyJson(request, fake.protectedMetadata());
        case '/.well-known/oauth-authorization-server':
          return replyJson(request, fake.serverMetadata());
        case '/oauth/register':
          return replyJson(request, <String, dynamic>{
            'client_id': 'bcc_abc123',
            'token_endpoint_auth_method': 'none',
          }, status: 201);
        case '/oauth/token':
          tokenCalls++;
          return replyJson(request, tokenPayload);
      }
    };
  });

  tearDown(() async {
    service.close();
    await fake.stop();
    await db.close();
  });

  Future<ExternalMcpServer> storedServer() async =>
      (await repository.listExternalMcpServers()).single;

  McpOAuthCredentials credentials({
    required DateTime? expiresAt,
    String accessToken = 'access-stored',
    String? refreshToken = 'refresh-stored',
  }) => McpOAuthCredentials(
    clientId: 'bcc_abc123',
    tokenEndpoint: '${fake.origin}/oauth/token',
    resource: '${fake.origin}/mcp/user',
    scopes: const ['read:bots', 'write:commands'],
    accessToken: accessToken,
    refreshToken: refreshToken,
    expiresAt: expiresAt,
    connectedAt: DateTime.now(),
  );

  test(
    'begin builds an authorize URL with PKCE S256, state and resource',
    () async {
      final request = await session.begin(mcp);

      final query = request.authorizeUrl.queryParameters;
      expect(request.authorizeUrl.path, '/oauth/authorize');
      expect(query['response_type'], 'code');
      expect(query['client_id'], 'bcc_abc123');
      expect(query['code_challenge_method'], 'S256');
      expect(
        query['code_challenge'],
        McpOAuthService.challengeFor(request.verifier),
      );
      expect(query['state'], request.state);
      expect(request.state, isNotEmpty);
      expect(query['resource'], '${fake.origin}/mcp/user');
      expect(query['scope'], 'read:bots write:commands');
      expect(request.scopes, <String>['read:bots', 'write:commands']);

      // Discovery then registration really hit the network, derived well-known
      // location included (the stored authHeader is not a challenge).
      expect(fake.requests.map((seen) => seen.path), <String>[
        '/.well-known/oauth-protected-resource/mcp/user',
        '/.well-known/oauth-authorization-server',
        '/oauth/register',
      ]);
      expect(fake.requests.last.json['client_name'], 'Noklyr Mobile');
      expect(fake.requests.last.json['redirect_uris'], <String>[
        McpOAuthService.loopbackRedirectUri,
      ]);
    },
  );

  test('complete exchanges the code and persists the tokens', () async {
    final request = await session.begin(mcp);
    final redirect = Uri.parse(
      '${McpOAuthService.loopbackRedirectUri}'
      '?code=code-1&state=${request.state}',
    );

    await session.complete(mcp, request, redirect);

    expect(tokenCalls, 1);
    final tokenRequest = fake.requests.last;
    expect(tokenRequest.form['grant_type'], 'authorization_code');
    expect(tokenRequest.form['code'], 'code-1');
    expect(tokenRequest.form['code_verifier'], request.verifier);
    expect(tokenRequest.form['resource'], '${fake.origin}/mcp/user');

    final stored = await storedServer();
    expect(stored.isOAuthConnected, isTrue);
    expect(stored.oauth!.clientId, 'bcc_abc123');
    expect(stored.oauth!.tokenEndpoint, '${fake.origin}/oauth/token');
    expect(stored.oauth!.resource, '${fake.origin}/mcp/user');
    expect(stored.oauth!.accessToken, 'access-1');
    expect(stored.oauth!.refreshToken, 'refresh-1');
    expect(stored.oauth!.scopes, <String>['read:bots', 'write:commands']);
    expect(stored.oauth!.expiresAt!.isAfter(DateTime.now()), isTrue);
  });

  test('complete rejects a redirect whose state does not match', () async {
    final request = await session.begin(mcp);
    final redirect = Uri.parse(
      '${McpOAuthService.loopbackRedirectUri}?code=code-1&state=forged',
    );

    await expectLater(
      session.complete(mcp, request, redirect),
      throwsA(
        isA<McpOAuthException>().having(
          (error) => error.code,
          'code',
          'state_mismatch',
        ),
      ),
    );
    expect(tokenCalls, 0);
  });

  test('authHeaders does not refresh a fresh token', () async {
    await repository.saveExternalMcpOAuth(
      mcp.id,
      credentials(expiresAt: DateTime.now().add(const Duration(hours: 1))),
    );
    final server = await storedServer();

    final headers = await session.authHeaders(server);

    expect(headers, <String, String>{'Authorization': 'Bearer access-stored'});
    expect(tokenCalls, 0);
    expect(fake.requests, isEmpty);
  });

  test(
    'authHeaders refreshes an expiring token and persists the new one',
    () async {
      await repository.saveExternalMcpOAuth(
        mcp.id,
        credentials(
          expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      tokenPayload = <String, dynamic>{
        'access_token': 'access-refreshed',
        'refresh_token': 'refresh-2',
        'expires_in': 3600,
        'scope': 'read:bots write:commands',
      };
      final server = await storedServer();

      final headers = await session.authHeaders(server);

      expect(headers, <String, String>{
        'Authorization': 'Bearer access-refreshed',
      });
      expect(tokenCalls, 1);
      final tokenRequest = fake.requests.single;
      expect(tokenRequest.form['grant_type'], 'refresh_token');
      expect(tokenRequest.form['refresh_token'], 'refresh-stored');
      expect(tokenRequest.form['client_id'], 'bcc_abc123');
      expect(tokenRequest.form['resource'], '${fake.origin}/mcp/user');

      final reloaded = await storedServer();
      expect(reloaded.oauth!.accessToken, 'access-refreshed');
      expect(reloaded.oauth!.refreshToken, 'refresh-2');
      expect(reloaded.oauth!.expiresAt!.isAfter(DateTime.now()), isTrue);
    },
  );

  test('refreshIfRejected renews the token after a 401', () async {
    await repository.saveExternalMcpOAuth(
      mcp.id,
      credentials(expiresAt: DateTime.now().add(const Duration(hours: 1))),
    );
    tokenPayload = <String, dynamic>{
      'access_token': 'access-recovered',
      'refresh_token': 'refresh-3',
      'expires_in': 3600,
    };
    final server = await storedServer();

    expect(await session.refreshIfRejected(server), isTrue);

    expect(tokenCalls, 1);
    final reloaded = await storedServer();
    expect(reloaded.oauth!.accessToken, 'access-recovered');
    expect(reloaded.oauth!.refreshToken, 'refresh-3');
  });

  test('disconnect clears every stored OAuth column', () async {
    await repository.saveExternalMcpOAuth(
      mcp.id,
      credentials(expiresAt: DateTime.now().add(const Duration(hours: 1))),
    );

    await session.disconnect(mcp.id);

    final stored = await storedServer();
    expect(stored.isOAuthConnected, isFalse);
    expect(await session.authHeaders(stored), isEmpty);
  });
}
