import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/mcp_oauth_service.dart';
import 'package:noklyr/data/services/mcp_oauth_session.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/features/agent/views/mcp_oauth_status_card.dart';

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

  test('concurrent authHeaders calls coalesce into one single-flight refresh', () async {
    await repository.saveExternalMcpOAuth(
      mcp.id,
      credentials(
        expiresAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
    );
    fake.handler = (request) async {
      if (request.uri.path == '/oauth/token') {
        tokenCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 40));
        return replyJson(request, <String, dynamic>{
          'access_token': 'access-single-flight',
          'refresh_token': 'refresh-next',
          'expires_in': 3600,
        });
      }
    };
    final server = await storedServer();

    final results = await Future.wait([
      session.authHeaders(server),
      session.authHeaders(server),
      session.authHeaders(server),
    ]);

    expect(tokenCalls, 1);
    for (final headers in results) {
      expect(headers['Authorization'], 'Bearer access-single-flight');
    }
  });

  test('begin adds offline_access when advertised by server metadata', () async {
    fake.handler = (request) async {
      switch (request.uri.path) {
        case '/.well-known/oauth-protected-resource/mcp/user':
          return replyJson(request, fake.protectedMetadata());
        case '/.well-known/oauth-authorization-server':
          return replyJson(request, {
            ...fake.serverMetadata(),
            'scopes_supported': ['read:bots', 'offline_access'],
          });
        case '/oauth/register':
          return replyJson(request, <String, dynamic>{
            'client_id': 'bcc_offline',
            'token_endpoint_auth_method': 'none',
          }, status: 201);
      }
    };

    final request = await session.begin(mcp);
    expect(
      request.authorizeUrl.queryParameters['scope']!.split(' '),
      containsAll(['read:bots', 'write:commands', 'offline_access']),
    );
  });

  test('begin skips DCR registration when manualClientId is provided', () async {
    var registerCalls = 0;
    fake.handler = (request) async {
      switch (request.uri.path) {
        case '/.well-known/oauth-protected-resource/mcp/user':
          return replyJson(request, fake.protectedMetadata());
        case '/.well-known/oauth-authorization-server':
          return replyJson(request, <String, dynamic>{
            'issuer': fake.origin,
            'authorization_endpoint': '${fake.origin}/oauth/authorize',
            'token_endpoint': '${fake.origin}/oauth/token',
          });
        case '/oauth/register':
          registerCalls++;
          return replyJson(request, <String, dynamic>{}, status: 404);
      }
    };

    final request = await session.begin(
      mcp,
      manualClientId: 'manual-client-42',
      manualClientSecret: 'manual-secret',
      manualScopes: const ['mcp:read', 'offline_access'],
    );

    expect(registerCalls, 0);
    expect(request.client.clientId, 'manual-client-42');
    expect(request.client.clientSecret, 'manual-secret');
    expect(
      request.authorizeUrl.queryParameters['scope'],
      'mcp:read offline_access',
    );
  });

  test('refresh falls back without resource on invalid_target', () async {
    await repository.saveExternalMcpOAuth(
      mcp.id,
      credentials(
        expiresAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
    );
    fake.handler = (request) async {
      if (request.uri.path == '/oauth/token') {
        tokenCalls++;
        final body = fake.requests.last.form;
        if (body.containsKey('resource')) {
          return replyJson(request, <String, dynamic>{
            'error': 'invalid_target',
            'error_description': 'resource not allowed on refresh',
          }, status: 400);
        }
        return replyJson(request, <String, dynamic>{
          'access_token': 'access-no-resource',
          'refresh_token': 'refresh-no-resource',
          'expires_in': 3600,
        });
      }
    };
    final server = await storedServer();

    final headers = await session.authHeaders(server);
    expect(tokenCalls, 2);
    expect(headers['Authorization'], 'Bearer access-no-resource');
  });

  test('refreshExpiringServers notifies listeners and renews silently', () async {
    await repository.saveExternalMcpOAuth(
      mcp.id,
      credentials(
        expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
      ),
    );
    tokenPayload = <String, dynamic>{
      'access_token': 'access-silent',
      'refresh_token': 'refresh-silent',
      'expires_in': 3600,
    };
    final events = <(String, String?)>[];
    session.addCredentialsListener((id, creds) {
      events.add((id, creds?.accessToken));
    });

    final count = await session.refreshExpiringServers([await storedServer()]);
    expect(count, 1);
    expect(events, [(mcp.id, 'access-silent')]);
    expect((await storedServer()).oauth!.accessToken, 'access-silent');
  });

  test(
    'parallel resume + authHeaders + ensureFresh share one single-flight refresh_token rotation',
    () async {
      await repository.saveExternalMcpOAuth(
        mcp.id,
        credentials(
          expiresAt: DateTime.now().subtract(const Duration(minutes: 3)),
          refreshToken: 'rt-single-1',
        ),
      );
      fake.handler = (request) async {
        if (request.uri.path == '/oauth/token') {
          tokenCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return replyJson(request, <String, dynamic>{
            'access_token': 'at-rotated-1',
            'refresh_token': 'rt-single-2',
            'expires_in': 3600,
          });
        }
      };
      final staleServer = await storedServer();

      final futures = await Future.wait([
        session.authHeaders(staleServer),
        session.refreshExpiringServers([staleServer]),
        session.ensureFresh(staleServer),
        session.authHeaders(staleServer),
      ]);

      expect(tokenCalls, 1);
      expect((futures[0] as Map<String, String>)['Authorization'], 'Bearer at-rotated-1');
      expect(futures[1], 1);
      expect(futures[2], isTrue);
      expect((futures[3] as Map<String, String>)['Authorization'], 'Bearer at-rotated-1');
      expect((await storedServer()).oauth!.refreshToken, 'rt-single-2');
    },
  );

  test(
    'transient 503/offline error preserves refresh_token and transitions UI state to refreshable',
    () async {
      await repository.saveExternalMcpOAuth(
        mcp.id,
        credentials(
          // Even when the cached clock hasn't quite passed expiry (or just expired),
          // a failed silent refresh keeps refresh_token and sets refreshable.
          expiresAt: DateTime.now().add(const Duration(seconds: 30)),
          accessToken: 'at-old',
          refreshToken: 'rt-keep-me',
        ),
      );
      var failTransient = true;
      fake.handler = (request) async {
        if (request.uri.path == '/oauth/token') {
          tokenCalls++;
          if (failTransient) {
            return replyJson(request, <String, dynamic>{
              'error': 'temporarily_unavailable',
              'error_description': 'upstream overloaded',
            }, status: 503);
          }
          return replyJson(request, <String, dynamic>{
            'access_token': 'at-recovered-after-offline',
            'refresh_token': 'rt-rotated-ok',
            'expires_in': 3600,
          });
        }
      };

      final server = await storedServer();
      final countOffline = await session.refreshExpiringServers([server]);
      expect(countOffline, 0);
      expect(tokenCalls, 1);

      // refresh_token is still persisted and UI transitions cleanly to `refreshable`.
      final afterOffline = await storedServer();
      expect(afterOffline.oauth, isNotNull);
      expect(afterOffline.oauth!.refreshToken, 'rt-keep-me');
      expect(session.hasTransientRefreshFailure(mcp.id), isTrue);
      expect(
        mcpOAuthStateOf(
          afterOffline,
          transientRefreshFailed: session.hasTransientRefreshFailure(mcp.id),
        ),
        McpOAuthState.refreshable,
      );

      // Next app resume / manual retry succeeds seamlessly using preserved refresh_token.
      failTransient = false;
      final countOnline = await session.refreshExpiringServers([afterOffline]);
      expect(countOnline, 1);
      expect(session.hasTransientRefreshFailure(mcp.id), isFalse);
      final recovered = await storedServer();
      expect(recovered.oauth!.accessToken, 'at-recovered-after-offline');
      expect(recovered.oauth!.refreshToken, 'rt-rotated-ok');
      expect(mcpOAuthStateOf(recovered), McpOAuthState.connected);
    },
  );

  test('disconnect during an in-flight refresh prevents credential resurrection', () async {
    await repository.saveExternalMcpOAuth(
      mcp.id,
      credentials(
        expiresAt: DateTime.now().subtract(const Duration(minutes: 2)),
      ),
    );
    fake.handler = (request) async {
      if (request.uri.path == '/oauth/token') {
        tokenCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return replyJson(request, <String, dynamic>{
          'access_token': 'at-zombie',
          'refresh_token': 'rt-zombie',
          'expires_in': 3600,
        });
      }
    };
    final server = await storedServer();
    final refreshFuture = session.authHeaders(server);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await session.disconnect(mcp.id);

    await expectLater(
      refreshFuture,
      throwsA(
        isA<McpOAuthException>()
            .having((e) => e.code, 'code', 'session_superseded'),
      ),
    );
    expect((await storedServer()).isOAuthConnected, isFalse);
  });
}
