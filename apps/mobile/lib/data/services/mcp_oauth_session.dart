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

  /// Discovers the authorization server, registers the public Noklyr client and
  /// builds the PKCE authorize URL the web view must open.
  Future<McpOAuthAuthorizeRequest> begin(ExternalMcpServer server) async {
    final discovery = await _service.discover(
      server.url,
      wwwAuthenticate: _challengeOf(server),
    );
    final scopes = List<String>.unmodifiable(discovery.scopesSupported);
    final client = await _service.register(
      discovery: discovery,
      clientName: 'Noklyr Mobile',
      scope: scopes.join(' '),
      redirectUri: McpOAuthService.loopbackRedirectUri,
    );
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
    _cache[server.id] = credentials;
    await _agentRepository.saveExternalMcpOAuth(server.id, credentials);
  }

  /// Bearer header for [server], refreshing a token that expires within
  /// [refreshSkew]. Empty when the server is not OAuth-connected.
  Future<Map<String, String>> authHeaders(ExternalMcpServer server) async {
    final stored = _credentialsOf(server);
    if (stored == null) return const <String, String>{};
    final current = stored.isExpiredWithSkew(refreshSkew)
        ? await _refresh(server.id, stored)
        : stored;
    return <String, String>{'Authorization': 'Bearer ${current.accessToken}'};
  }

  /// Forces a refresh after a 401/403; false when no refresh token is stored,
  /// so the caller can tell the user to reconnect instead of retrying.
  Future<bool> refreshIfRejected(ExternalMcpServer server) async {
    final stored = _credentialsOf(server);
    if (stored == null) return false;
    final refreshToken = stored.refreshToken;
    if (refreshToken == null || refreshToken.isEmpty) return false;
    await _refresh(server.id, stored);
    return true;
  }

  Future<void> disconnect(String serverId) async {
    _cache.remove(serverId);
    await _agentRepository.clearExternalMcpOAuth(serverId);
  }

  McpOAuthCredentials? _credentialsOf(ExternalMcpServer server) =>
      _cache[server.id] ?? server.oauth;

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
    // refresh() only reads the token endpoint and the resource of `discovery`.
    final discovery = McpOAuthDiscovery(
      resourceUrl: stored.resource,
      authorizationServer: Uri.parse(stored.resource).origin,
      authorizationEndpoint: '',
      tokenEndpoint: stored.tokenEndpoint,
    );
    final tokens = await _service.refresh(
      discovery: discovery,
      client: McpOAuthClient(
        clientId: stored.clientId,
        redirectUri: McpOAuthService.loopbackRedirectUri,
        clientSecret: stored.clientSecret,
      ),
      refreshToken: refreshToken,
    );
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
    _cache[serverId] = updated;
    await _agentRepository.saveExternalMcpOAuth(serverId, updated);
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
