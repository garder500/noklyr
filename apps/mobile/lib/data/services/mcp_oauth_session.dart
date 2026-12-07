import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/mcp_oauth_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// One in-flight authorize request: everything [McpOAuthSession.complete]
/// needs once the browser redirect comes back, plus the URL to open.
class McpOAuthAuthorizeRequest {
  const McpOAuthAuthorizeRequest({
    required this.authorizeUrl,
    required this.verifier,
    required this.state,
    required this.discovery,
    required this.client,
    required this.scopes,
  });

  final Uri authorizeUrl;
  final String verifier;
  final String state;
  final McpOAuthDiscovery discovery;
  final McpOAuthClient client;
  final List<String> scopes;
}

typedef McpOAuthCredentialsListener = void Function(
  String serverId,
  McpOAuthCredentials? credentials,
);

/// Ties the stateless [McpOAuthService] to one external MCP server: it owns the
/// stored credentials, refreshes them before they expire, and hands the client
/// a Bearer header. Every OAuth failure surfaces as [McpOAuthException].
class McpOAuthSession {
  McpOAuthSession({
    required AgentRepository repository,
    McpOAuthService? service,
  }) : _agentRepository = repository,
       _service = service ?? McpOAuthService();

  /// A token expiring inside this window is refreshed before use, so a request
  /// started near the boundary does not fail mid-flight.
  static const Duration refreshSkew = Duration(minutes: 2);

  final AgentRepository _agentRepository;
  final McpOAuthService _service;

  /// Credentials refreshed during this session, fresher than the value object
  /// the caller holds (a refresh must not need a repository reload to be used).
  final Map<String, McpOAuthCredentials> _cache =
      <String, McpOAuthCredentials>{};

  /// Single-flight lock preventing concurrent refresh_token rotations.
  final Map<String, Future<McpOAuthCredentials>> _inFlightRefresh =
      <String, Future<McpOAuthCredentials>>{};

  /// Monotonic per-server generation incremented on `complete` and `disconnect`
  /// so an obsolete in-flight refresh never resurrects cleared credentials.
  final Map<String, int> _generation = <String, int>{};

  /// Servers whose last silent refresh failed due to a transient offline/timeout
  /// or 5xx/429 error while keeping a valid `refresh_token`.
  final Set<String> _transientRefreshFailed = <String>{};

  final List<McpOAuthCredentialsListener> _listeners = [];

  bool hasTransientRefreshFailure(String serverId) =>
      _transientRefreshFailed.contains(serverId);

  void addCredentialsListener(McpOAuthCredentialsListener listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  void removeCredentialsListener(McpOAuthCredentialsListener listener) {
    _listeners.remove(listener);
  }

  void _notifyListeners(String serverId, McpOAuthCredentials? credentials) {
    for (final listener in List<McpOAuthCredentialsListener>.from(_listeners)) {
      listener(serverId, credentials);
    }
  }

  /// Discovers the authorization server, registers the public Noklyr client (or
  /// uses [manualClientId] when DCR is unavailable) and builds the PKCE
  /// authorize URL the web view must open.
  Future<McpOAuthAuthorizeRequest> begin(
    ExternalMcpServer server, {
    String? manualClientId,
    String? manualClientSecret,
    List<String>? manualScopes,
    String? wwwAuthenticate,
  }) async {
    final discovery = await _service.discover(
      server.url,
      wwwAuthenticate: wwwAuthenticate ?? _challengeOf(server),
    );
    final customScopes = manualScopes
        ?.map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final scopes = List<String>.unmodifiable(
      (customScopes != null && customScopes.isNotEmpty)
          ? customScopes
          : discovery.scopesSupported,
    );

    final cleanClientId = manualClientId?.trim() ?? '';
    final cleanClientSecret = manualClientSecret?.trim() ?? '';
    final McpOAuthClient client;
    if (cleanClientId.isNotEmpty) {
      client = McpOAuthClient(
        clientId: cleanClientId,
        redirectUri: McpOAuthService.loopbackRedirectUri,
        clientSecret: cleanClientSecret.isEmpty ? null : cleanClientSecret,
      );
    } else if (discovery.registrationEndpoint == null &&
        server.oauth != null &&
        server.oauth!.clientId.trim().isNotEmpty) {
      client = McpOAuthClient(
        clientId: server.oauth!.clientId.trim(),
        redirectUri: McpOAuthService.loopbackRedirectUri,
        clientSecret: server.oauth!.clientSecret,
      );
    } else {
      client = await _service.register(
        discovery: discovery,
        clientName: 'Noklyr Mobile',
        scope: scopes.join(' '),
        redirectUri: McpOAuthService.loopbackRedirectUri,
      );
    }
    final verifier = McpOAuthService.createVerifier();
    final state = McpOAuthService.createState();
    return McpOAuthAuthorizeRequest(
      authorizeUrl: McpOAuthService.buildAuthorizeUrl(
        discovery: discovery,
        client: client,
        verifier: verifier,
        state: state,
        scopes: scopes,
      ),
      verifier: verifier,
      state: state,
      discovery: discovery,
      client: client,
      scopes: scopes,
    );
  }

  /// Exchanges the redirect `code` for tokens and persists them for [server].
  ///
  /// The caller should reload the server (listExternalMcpServers) to pick up
  /// the new [ExternalMcpServer.oauth] value.
  Future<void> complete(
    ExternalMcpServer server,
    McpOAuthAuthorizeRequest request,
    Uri redirect,
  ) async {
    final result = McpOAuthService.parseRedirect(
      redirect,
      expectedState: request.state,
    );
    if (!result.isSuccess) {
      throw McpOAuthException(
        result.error ?? 'authorization_failed',
        result.errorDescription ?? 'The authorization server returned no code',
      );
    }
    final tokens = await _service.exchangeCode(
      discovery: request.discovery,
      client: request.client,
      code: result.code!,
      verifier: request.verifier,
    );
    final credentials = McpOAuthCredentials(
      clientId: request.client.clientId,
      clientSecret: request.client.clientSecret,
      tokenEndpoint: request.discovery.tokenEndpoint,
      resource: request.discovery.resourceUrl,
      scopes: _scopesOf(tokens.scope, request.scopes),
      accessToken: tokens.accessToken,
      refreshToken: tokens.refreshToken,
      expiresAt: tokens.expiresAt,
      connectedAt: DateTime.now(),
    );
    _generation[server.id] = (_generation[server.id] ?? 0) + 1;
    _transientRefreshFailed.remove(server.id);
    _cache[server.id] = credentials;
    await _agentRepository.saveExternalMcpOAuth(server.id, credentials);
    _notifyListeners(server.id, credentials);
  }

  /// Bearer header for [server], refreshing a token that expires within
  /// [refreshSkew]. Empty when the server is not OAuth-connected.
  Future<Map<String, String>> authHeaders(ExternalMcpServer server) async {
    final stored = _credentialsOf(server);
    if (stored == null) return const <String, String>{};
    final current = stored.isExpiredWithSkew(refreshSkew)
        ? await _refreshSingleFlight(server.id, stored)
        : stored;
    return <String, String>{'Authorization': 'Bearer ${current.accessToken}'};
  }

  /// Forces a refresh after a 401/403; false when no refresh token is stored,
  /// so the caller can tell the user to reconnect instead of retrying.
  Future<bool> refreshIfRejected(
    ExternalMcpServer server, {
    String? failedAccessToken,
  }) async {
    final cached = _cache[server.id];
    if (failedAccessToken != null &&
        cached != null &&
        cached.accessToken != failedAccessToken &&
        !cached.isExpiredWithSkew(refreshSkew)) {
      return true;
    }
    final stored = _credentialsOf(server);
    if (stored == null || !stored.canAutoRefresh) return false;
    await _refreshSingleFlight(server.id, stored, force: true);
    return true;
  }

  /// Ensures [server] has a valid access token if it has a refresh token.
  /// Returns true when the server holds a fresh token (or was refreshed).
  Future<bool> ensureFresh(ExternalMcpServer server) async {
    final stored = _credentialsOf(server);
    if (stored == null) return false;
    if (!stored.isExpiredWithSkew(refreshSkew) &&
        !_transientRefreshFailed.contains(server.id)) {
      return true;
    }
    if (!stored.canAutoRefresh) return false;
    await _refreshSingleFlight(server.id, stored, force: true);
    return true;
  }

  /// Best-effort silent refresh for every server expiring within [refreshSkew]
  /// (or recovering from a transient network error) that holds a refresh token.
  Future<int> refreshExpiringServers(List<ExternalMcpServer> servers) async {
    var refreshed = 0;
    await Future.wait([
      for (final server in servers)
        () async {
          final creds = _credentialsOf(server);
          final shouldRetryTransient = _transientRefreshFailed.contains(server.id);
          if (creds == null ||
              (!creds.isExpiredWithSkew(refreshSkew) && !shouldRetryTransient) ||
              !creds.canAutoRefresh) {
            return;
          }
          try {
            await _refreshSingleFlight(
              server.id,
              creds,
              force: shouldRetryTransient,
            );
            refreshed++;
          } catch (_) {
            // Silent best-effort: refresh_token stays intact & UI moves to `refreshable`.
          }
        }(),
    ]);
    return refreshed;
  }

  Future<void> disconnect(String serverId) async {
    _generation[serverId] = (_generation[serverId] ?? 0) + 1;
    _transientRefreshFailed.remove(serverId);
    _cache.remove(serverId);
    await _agentRepository.clearExternalMcpOAuth(serverId);
    _notifyListeners(serverId, null);
  }

  McpOAuthCredentials? _credentialsOf(ExternalMcpServer server) {
    final cached = _cache[server.id];
    final persisted = server.oauth;
    if (cached == null) return persisted;
    if (persisted == null) return cached;
    if (cached.accessToken == persisted.accessToken) return cached;
    final cachedExp = cached.expiresAt;
    final persistedExp = persisted.expiresAt;
    if (cachedExp != null && persistedExp != null) {
      return persistedExp.isAfter(cachedExp) ? persisted : cached;
    }
    return persisted.connectedAt.isAfter(cached.connectedAt)
        ? persisted
        : cached;
  }

  Future<McpOAuthCredentials> _refreshSingleFlight(
    String serverId,
    McpOAuthCredentials stored, {
    bool force = false,
  }) {
    final existing = _inFlightRefresh[serverId];
    if (existing != null) return existing;

    final cached = _cache[serverId];
    if (!force &&
        cached != null &&
        !cached.isExpiredWithSkew(refreshSkew) &&
        !_transientRefreshFailed.contains(serverId)) {
      return Future<McpOAuthCredentials>.value(cached);
    }

    final effectiveCreds = _pickFresher(cached, stored);
    final future = _refresh(serverId, effectiveCreds).whenComplete(() {
      _inFlightRefresh.remove(serverId);
    });
    _inFlightRefresh[serverId] = future;
    return future;
  }

  static McpOAuthCredentials _pickFresher(
    McpOAuthCredentials? cached,
    McpOAuthCredentials stored,
  ) {
    if (cached == null) return stored;
    if (cached.accessToken == stored.accessToken) return cached;
    final cachedExp = cached.expiresAt;
    final storedExp = stored.expiresAt;
    if (cachedExp != null && storedExp != null) {
      return cachedExp.isAfter(storedExp) ? cached : stored;
    }
    return stored.connectedAt.isAfter(cached.connectedAt) ? stored : cached;
  }

  Future<McpOAuthCredentials> _refresh(
    String serverId,
    McpOAuthCredentials stored,
  ) async {
    final refreshToken = stored.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) {
      throw McpOAuthException(
        'refresh_unavailable',
        'No refresh token stored for $serverId: reconnect the server OAuth',
      );
    }
    if (stored.tokenEndpoint.isEmpty) {
      throw McpOAuthException(
        'refresh_unavailable',
        'No token endpoint stored for $serverId: reconnect the server OAuth',
      );
    }
    final gen = _generation[serverId] ?? 0;
    // refresh() only reads the token endpoint and the resource of `discovery`.
    final resourceUri = Uri.tryParse(stored.resource);
    final discovery = McpOAuthDiscovery(
      resourceUrl: stored.resource,
      authorizationServer: resourceUri?.hasScheme == true ? resourceUri!.origin : '',
      authorizationEndpoint: '',
      tokenEndpoint: stored.tokenEndpoint,
    );

    final McpOAuthTokens tokens;
    try {
      tokens = await _service.refresh(
        discovery: discovery,
        client: McpOAuthClient(
          clientId: stored.clientId,
          redirectUri: McpOAuthService.loopbackRedirectUri,
          clientSecret: stored.clientSecret,
        ),
        refreshToken: refreshToken,
      );
    } on McpOAuthException catch (e) {
      if (e.isTransient && (_generation[serverId] ?? 0) == gen) {
        // Keep refresh_token intact and transition UI cleanly to `refreshable`.
        _transientRefreshFailed.add(serverId);
        _notifyListeners(serverId, stored);
      }
      rethrow;
    } on TimeoutException catch (e) {
      if ((_generation[serverId] ?? 0) == gen) {
        _transientRefreshFailed.add(serverId);
        _notifyListeners(serverId, stored);
      }
      throw McpOAuthException(
        'token_exchange_failed',
        'Token refresh timed out: $e',
        isTransient: true,
      );
    } on SocketException catch (e) {
      if ((_generation[serverId] ?? 0) == gen) {
        _transientRefreshFailed.add(serverId);
        _notifyListeners(serverId, stored);
      }
      throw McpOAuthException(
        'token_exchange_failed',
        'Token refresh offline: $e',
        isTransient: true,
      );
    } on HandshakeException catch (e) {
      if ((_generation[serverId] ?? 0) == gen) {
        _transientRefreshFailed.add(serverId);
        _notifyListeners(serverId, stored);
      }
      throw McpOAuthException(
        'token_exchange_failed',
        'Token refresh TLS failure: $e',
        isTransient: true,
      );
    } on http.ClientException catch (e) {
      if ((_generation[serverId] ?? 0) == gen) {
        _transientRefreshFailed.add(serverId);
        _notifyListeners(serverId, stored);
      }
      throw McpOAuthException(
        'token_exchange_failed',
        'Token refresh connection failed: $e',
        isTransient: true,
      );
    }

    if ((_generation[serverId] ?? 0) != gen) {
      // Server was disconnected or re-authorized while refresh was in flight.
      throw const McpOAuthException(
        'session_superseded',
        'OAuth session changed while refresh was in flight.',
      );
    }

    final updated = McpOAuthCredentials(
      clientId: stored.clientId,
      clientSecret: stored.clientSecret,
      tokenEndpoint: stored.tokenEndpoint,
      resource: stored.resource,
      scopes: _scopesOf(tokens.scope, stored.scopes),
      accessToken: tokens.accessToken,
      refreshToken: tokens.refreshToken ?? stored.refreshToken,
      expiresAt: tokens.expiresAt,
      connectedAt: stored.connectedAt,
    );
    _transientRefreshFailed.remove(serverId);
    _cache[serverId] = updated;
    await _agentRepository.saveExternalMcpOAuth(serverId, updated);
    _notifyListeners(serverId, updated);
    return updated;
  }

  /// The stored value is a `WWW-Authenticate` challenge only when it names a
  /// metadata URL; a plain `Header: value` or a bare token is not one.
  static String? _challengeOf(ExternalMcpServer server) {
    final hint = server.authHeader?.trim();
    if (hint == null || hint.isEmpty) return null;
    final lower = hint.toLowerCase();
    final isChallenge =
        lower.contains('resource_metadata=') ||
        lower.startsWith('bearer ') && lower.contains('realm=');
    return isChallenge ? hint : null;
  }

  static List<String> _scopesOf(String? granted, List<String> previous) {
    final raw = granted?.trim() ?? '';
    if (raw.isEmpty) return previous;
    return raw
        .split(RegExp(r'\s+'))
        .where((scope) => scope.isNotEmpty)
        .toList();
  }
}
