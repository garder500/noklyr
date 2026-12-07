import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:noklyr/data/services/mcp_oauth_service.dart';
import 'package:noklyr/data/services/mcp_oauth_session.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Result of probing an external MCP endpoint before saving.
class McpProbeResult {
  const McpProbeResult({
    this.serverName,
    this.serverVersion,
    this.protocolVersion,
    this.tools = const [],
    this.requiresAuth = false,
    this.authHint,
    this.oauthMetadataUrl,
  });

  final String? serverName;
  final String? serverVersion;
  final String? protocolVersion;
  final List<Map<String, dynamic>> tools;
  final bool requiresAuth;
  final String? authHint;
  final String? oauthMetadataUrl;
}

/// Streamable HTTP MCP Client (JSON-RPC 2.0) connecting Noklyr mobile directly
/// to external remote MCP servers (e.g. noklyr-mcp, Context7, Cloudflare, Linear, GitHub, custom).
///
/// Supports:
/// - Unauthenticated / public / local / Tailscale MCP servers (no token required)
/// - Bearer tokens, single `Header: Value`, or full JSON custom headers map
/// - `Mcp-Session-Id` stateful session forwarding
/// - Both `application/json` and `text/event-stream` (`data: {...}`) responses
/// - Auto-detection of server metadata, tools, and 401/OAuth auth requirements
class ExternalMcpClient {
  ExternalMcpClient({
    http.Client? httpClient,
    McpOAuthSession? oauth,
    this.timeout = const Duration(seconds: 30),
  }) : _http = httpClient ?? http.Client(),
       _oauthSession = oauth;

  final http.Client _http;
  final Duration timeout;

  /// Present once the app wires OAuth: it supplies the Bearer header of a
  /// connected server and renews it on expiry or on a 401/403.
  final McpOAuthSession? _oauthSession;

  /// Parses `authHeader` stored in Vault into HTTP headers.
  /// Supports:
  /// - Empty / null -> no auth headers
  /// - JSON object `{"X-API-Key": "...", "Authorization": "Bearer ..."}` -> multiple custom headers
  /// - `Header-Name: Value` -> single custom header
  /// - Raw token -> `Authorization: Bearer <token>`
  static Map<String, String> parseStoredHeaders(String? stored) {
    final raw = stored?.trim();
    if (raw == null || raw.isEmpty) return const {};

    if (raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final out = <String, String>{};
          for (final entry in decoded.entries) {
            final k = entry.key.toString().trim();
            final v = entry.value?.toString().trim() ?? '';
            if (k.isNotEmpty && v.isNotEmpty) {
              out[k] = v;
            }
          }
          return out;
        }
      } catch (_) {
        // Fall through to legacy parsing
      }
    }

    if (raw.contains(':')) {
      final idx = raw.indexOf(':');
      final k = raw.substring(0, idx).trim();
      final v = raw.substring(idx + 1).trim();
      if (k.isNotEmpty) {
        return {k: v};
      }
    }

    return {'Authorization': raw.startsWith('Bearer ') ? raw : 'Bearer $raw'};
  }

  /// Auto-detects server info, auth requirements (401/OAuth), and available tools
  /// just like Antigravity / Claude Code MCP onboarding.
  ///
  /// When [existingServer] is OAuth-connected and no manual [authHeader]
  /// overrides it, the stored OAuth session is used (and refreshed if needed)
  /// instead of sending an unauthenticated probe.
  Future<McpProbeResult> probeServer({
    required String url,
    String? authHeader,
    ExternalMcpServer? existingServer,
  }) {
    final cleanUrl = url.trim();
    final hasManualHeader = authHeader != null && authHeader.trim().isNotEmpty;
    if (existingServer != null &&
        existingServer.isOAuthConnected &&
        !hasManualHeader) {
      return _probe(
        existingServer.copyWith(url: cleanUrl, authHeader: ''),
      );
    }
    return _probe(
      ExternalMcpServer(
        id: existingServer?.id ?? 'probe',
        label: existingServer?.label ?? 'probe',
        url: cleanUrl,
        authHeader: authHeader,
        createdAt: existingServer?.createdAt ?? DateTime.now(),
      ),
    );
  }

  Future<McpProbeResult> _probe(ExternalMcpServer probeServer) async {
    final http.Response initResp;
    try {
      initResp = await _rpcRaw(
        probeServer,
        method: 'initialize',
        params: {
          'protocolVersion': '2025-03-26',
          'capabilities': <String, dynamic>{},
          'clientInfo': {'name': 'noklyr-mobile', 'version': '0.2.0'},
        },
        requestId: _nextRequestId(),
      );
    } on McpOAuthException catch (e) {
      if (_isAuthChallengeException(e)) {
        return McpProbeResult(
          requiresAuth: true,
          authHint: e.message,
          oauthMetadataUrl: probeServer.oauth?.resource,
        );
      }
      rethrow;
    }

    if (initResp.statusCode == 401 || initResp.statusCode == 403) {
      final wwwAuth = initResp.headers['www-authenticate'] ?? '';
      final oauthMatch = RegExp(
        r'resource_metadata="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(wwwAuth);
      return McpProbeResult(
        requiresAuth: true,
        authHint: wwwAuth.isNotEmpty
            ? 'HTTP ${initResp.statusCode} · $wwwAuth'
            : 'HTTP ${initResp.statusCode} · Authentication required (add Bearer token or Custom Headers)',
        oauthMetadataUrl: oauthMatch?.group(1),
      );
    }

    if (initResp.statusCode < 200 || initResp.statusCode >= 300) {
      throw Exception('MCP HTTP ${initResp.statusCode}: ${initResp.body}');
    }

    final sessionId = initResp.headers['mcp-session-id'];
    final initPayload = extractJsonRpcPayload(initResp.body);
    if (initPayload['error'] != null) {
      throw Exception('MCP error: ${initPayload['error']}');
    }
    final initResult = initPayload['result'] is Map<String, dynamic>
        ? initPayload['result'] as Map<String, dynamic>
        : <String, dynamic>{};

    final serverInfo = initResult['serverInfo'] is Map<String, dynamic>
        ? initResult['serverInfo'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final protocolVersion =
        initResult['protocolVersion']?.toString().trim().isNotEmpty == true
            ? initResult['protocolVersion'].toString().trim()
            : '2025-03-26';

    // Send best-effort notifications/initialized (required by strict MCP servers)
    try {
      await _rpcRaw(
        probeServer,
        method: 'notifications/initialized',
        params: const {},
        sessionId: sessionId,
        protocolVersion: protocolVersion,
        isNotification: true,
      );
    } on McpOAuthException {
      rethrow;
    } catch (_) {
      // Ignore if server doesn't require initialized notification
    }

    final Map<String, dynamic> toolsResult;
    try {
      toolsResult = await _rpc(
        probeServer,
        method: 'tools/list',
        params: const {},
        sessionId: sessionId,
        protocolVersion: protocolVersion,
      );
    } on McpOAuthException catch (e) {
      if (_isAuthChallengeException(e)) {
        return McpProbeResult(
          requiresAuth: true,
          authHint: e.message,
          oauthMetadataUrl: probeServer.oauth?.resource,
        );
      }
      rethrow;
    }
    final rawTools = toolsResult['tools'];
    final tools = rawTools is List
        ? rawTools
              .whereType<Map<String, dynamic>>()
              .map((t) => Map<String, dynamic>.from(t))
              .toList()
        : const <Map<String, dynamic>>[];

    return McpProbeResult(
      serverName: serverInfo['name']?.toString(),
      serverVersion: serverInfo['version']?.toString(),
      protocolVersion: initResult['protocolVersion']?.toString(),
      tools: tools,
    );
  }

  static bool _isAuthChallengeException(McpOAuthException e) =>
      e.code == 'oauth_reconnect_required' ||
      e.code == 'refresh_unavailable' ||
      e.code == 'invalid_grant';

  /// Runs `initialize` + `tools/list` against [server] and returns raw tool schema maps.
  Future<List<Map<String, dynamic>>> discoverTools(
    ExternalMcpServer server,
  ) async {
    final probe = await _probe(server);
    if (probe.requiresAuth) {
      throw Exception(
        probe.authHint ?? 'MCP authentication required (${server.label})',
      );
    }
    return probe.tools;
  }

  /// Calls a remote MCP tool via `tools/call` and returns flattened text output.
  Future<String> callTool(
    ExternalMcpServer server, {
    required String toolName,
    required Map<String, dynamic> arguments,
  }) async {
    // Establish session if server requires Mcp-Session-Id
    String? sessionId;
    String protocolVersion = '2025-03-26';
    try {
      final initResp = await _rpcRaw(
        server,
        method: 'initialize',
        params: {
          'protocolVersion': '2025-03-26',
          'capabilities': <String, dynamic>{},
          'clientInfo': {'name': 'noklyr-mobile', 'version': '0.2.0'},
        },
        requestId: _nextRequestId(),
      );
      if (initResp.statusCode >= 200 && initResp.statusCode < 300) {
        sessionId = initResp.headers['mcp-session-id'];
        try {
          final payload = extractJsonRpcPayload(initResp.body);
          final res = payload['result'];
          if (res is Map<String, dynamic>) {
            final negotiated = res['protocolVersion']?.toString().trim();
            if (negotiated != null && negotiated.isNotEmpty) {
              protocolVersion = negotiated;
            }
          }
        } catch (_) {}
        try {
          await _rpcRaw(
            server,
            method: 'notifications/initialized',
            params: const {},
            sessionId: sessionId,
            protocolVersion: protocolVersion,
            isNotification: true,
          );
        } on McpOAuthException {
          rethrow;
        } catch (_) {
          // Ignore if stateless server ignores notifications/initialized
        }
      }
    } on McpOAuthException {
      rethrow;
    } catch (_) {
      // Proceed directly to tools/call if stateless server rejects initialize
    }

    final result = await _rpc(
      server,
      method: 'tools/call',
      params: {'name': toolName, 'arguments': arguments},
      sessionId: sessionId,
      protocolVersion: protocolVersion,
    );

    final content = result['content'];
    if (content is List) {
      final parts = <String>[];
      for (final item in content) {
        if (item is Map<String, dynamic> && item['text'] != null) {
          parts.add(item['text'].toString());
        }
      }
      if (parts.isNotEmpty) return parts.join('\n');
    }
    return jsonEncode(result);
  }

  static int _rpcCounter = 0;
  static int _nextRequestId() {
    _rpcCounter++;
    return DateTime.now().microsecondsSinceEpoch * 1000 + (_rpcCounter % 1000);
  }

  Future<http.Response> _rpcRaw(
    ExternalMcpServer server, {
    required String method,
    required Map<String, dynamic> params,
    String? sessionId,
    String? protocolVersion,
    int? requestId,
    bool isNotification = false,
    bool allowRefresh = true,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
      ...parseStoredHeaders(server.authHeader),
    };
    final oauth = _oauthSession;
    String? usedOAuthToken;
    if (oauth != null && server.isOAuthConnected) {
      // A server authenticated by OAuth has no authHeader, but if one is kept
      // the freshly minted Bearer must win.
      final oauthHeaders = await oauth.authHeaders(server);
      final authHeaderVal = oauthHeaders['Authorization'];
      if (authHeaderVal != null && authHeaderVal.startsWith('Bearer ')) {
        usedOAuthToken = authHeaderVal.substring('Bearer '.length);
      }
      headers.addAll(oauthHeaders);
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      headers['Mcp-Session-Id'] = sessionId;
    }
    if (protocolVersion != null && protocolVersion.isNotEmpty) {
      headers['MCP-Protocol-Version'] = protocolVersion;
    }

    final payload = <String, dynamic>{
      'jsonrpc': '2.0',
      'method': method,
      'params': params,
    };
    if (!isNotification) {
      payload['id'] = requestId ?? _nextRequestId();
    }

    final response = await _http
        .post(
          Uri.parse(server.url.trim()),
          headers: headers,
          body: jsonEncode(payload),
        )
        .timeout(timeout);

    final rejected = response.statusCode == 401 || response.statusCode == 403;
    if (!rejected ||
        !allowRefresh ||
        oauth == null ||
        !server.isOAuthConnected) {
      return response;
    }
    final renewed = await oauth.refreshIfRejected(
      server,
      failedAccessToken: usedOAuthToken,
    );
    if (!renewed) {
      throw McpOAuthException(
        'oauth_reconnect_required',
        'OAuth access to ${server.label} was refused and no refresh token '
            'is stored: reconnect the server OAuth',
      );
    }
    return _rpcRaw(
      server,
      method: method,
      params: params,
      sessionId: sessionId,
      protocolVersion: protocolVersion,
      requestId: requestId,
      isNotification: isNotification,
      allowRefresh: false,
    );
  }

  Future<Map<String, dynamic>> _rpc(
    ExternalMcpServer server, {
    required String method,
    required Map<String, dynamic> params,
    String? sessionId,
    String? protocolVersion,
  }) async {
    final requestId = _nextRequestId();
    final response = await _rpcRaw(
      server,
      method: method,
      params: params,
      sessionId: sessionId,
      protocolVersion: protocolVersion,
      requestId: requestId,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'MCP HTTP ${response.statusCode} (${server.label}): ${response.body}',
      );
    }

    final decoded = extractJsonRpcPayload(response.body, expectedId: requestId);
    if (decoded['error'] != null) {
      throw Exception('MCP error (${server.label}): ${decoded['error']}');
    }
    final result = decoded['result'];
    return result is Map<String, dynamic> ? result : <String, dynamic>{};
  }

  /// Supports both plain `application/json` and `text/event-stream` (`data: {...}`) MCP replies.
  ///
  /// When SSE streams multiple events (notifications, progress, final response),
  /// selects the JSON-RPC object matching [expectedId] or carrying `result`/`error`.
  @visibleForTesting
  static Map<String, dynamic> extractJsonRpcPayload(
    String raw, {
    int? expectedId,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return <String, dynamic>{};
    if (trimmed.startsWith('{')) {
      return jsonDecode(trimmed) as Map<String, dynamic>;
    }

    final candidates = <Map<String, dynamic>>[];
    final eventBuf = StringBuffer();

    void flushEvent() {
      final content = eventBuf.toString().trim();
      eventBuf.clear();
      if (!content.startsWith('{')) return;
      try {
        final decoded = jsonDecode(content);
        if (decoded is Map<String, dynamic>) {
          candidates.add(decoded);
        } else if (decoded is Map) {
          candidates.add(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }

    for (final line in const LineSplitter().convert(trimmed)) {
      final l = line.trim();
      if (l.isEmpty) {
        flushEvent();
        continue;
      }
      if (l.startsWith('data:')) {
        final chunk = l.substring(5).trim();
        if (eventBuf.isNotEmpty) eventBuf.writeln();
        eventBuf.write(chunk);
        // Handle servers emitting one JSON object per `data:` line without blank lines.
        if (chunk.endsWith('}') && eventBuf.toString().trim().startsWith('{')) {
          try {
            final parsed = jsonDecode(eventBuf.toString().trim());
            if (parsed is Map) {
              candidates.add(Map<String, dynamic>.from(parsed));
              eventBuf.clear();
            }
          } catch (_) {
            // Incomplete multi-line event: keep accumulating.
          }
        }
      }
    }
    flushEvent();

    if (candidates.isEmpty) {
      throw FormatException('Unrecognized MCP response: $trimmed');
    }
    if (expectedId != null) {
      for (final c in candidates.reversed) {
        if (c['id'] == expectedId) return c;
      }
    }
    for (final c in candidates.reversed) {
      if (c.containsKey('result') || c.containsKey('error')) return c;
    }
    return candidates.last;
  }
}
