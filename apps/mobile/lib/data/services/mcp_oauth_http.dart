import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'mcp_oauth_models.dart';

/// JSON transport for OAuth discovery, registration and token endpoints.
///
/// One place maps transport errors, non-2xx statuses and malformed payloads to
/// a typed [McpOAuthException] carrying the server's `error` code, so callers
/// never see a raw socket or format error.
class McpOAuthHttp {
  McpOAuthHttp({
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;

  Future<Map<String, dynamic>> get(Uri uri, String failureCode) =>
      _send(uri, failureCode);

  Future<Map<String, dynamic>> postJson(
    Uri uri,
    String failureCode,
    Map<String, dynamic> json,
  ) => _send(
    uri,
    failureCode,
    body: jsonEncode(json),
    contentType: 'application/json',
  );

  Future<Map<String, dynamic>> postForm(
    Uri uri,
    String failureCode,
    Map<String, String> form, {
    Map<String, String>? extraHeaders,
  }) => _send(
    uri,
    failureCode,
    body: Uri(queryParameters: form).query,
    contentType: 'application/x-www-form-urlencoded',
    extraHeaders: extraHeaders,
  );

  void close() => _client.close();

  Future<Map<String, dynamic>> _send(
    Uri uri,
    String failureCode, {
    String? body,
    String? contentType,
    Map<String, String>? extraHeaders,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': ?contentType,
      ...?extraHeaders,
    };
    final http.Response response;
    try {
      response =
          await (body == null
                  ? _client.get(uri, headers: headers)
                  : _client.post(uri, headers: headers, body: body))
              .timeout(timeout);
    } on TimeoutException catch (error) {
      throw McpOAuthException(
        failureCode,
        '${body == null ? 'GET' : 'POST'} $uri timed out: $error',
        isTransient: true,
      );
    } on SocketException catch (error) {
      throw McpOAuthException(
        failureCode,
        '${body == null ? 'GET' : 'POST'} $uri failed (offline): $error',
        isTransient: true,
      );
    } on HandshakeException catch (error) {
      throw McpOAuthException(
        failureCode,
        '${body == null ? 'GET' : 'POST'} $uri TLS failed: $error',
        isTransient: true,
      );
    } on http.ClientException catch (error) {
      throw McpOAuthException(
        failureCode,
        '${body == null ? 'GET' : 'POST'} $uri connection failed: $error',
        isTransient: true,
      );
    } on Exception catch (error) {
      throw McpOAuthException(
        failureCode,
        '${body == null ? 'GET' : 'POST'} $uri failed: $error',
      );
    }

    final json = _decode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final isTransientStatus =
          response.statusCode == 429 || response.statusCode >= 500;
      throw McpOAuthException(
        _text(json?['error']) ?? failureCode,
        _text(json?['error_description']) ??
            'HTTP ${response.statusCode} from $uri',
        isTransient: isTransientStatus,
        statusCode: response.statusCode,
      );
    }
    if (json == null) {
      throw McpOAuthException(failureCode, 'Invalid JSON from $uri');
    }
    return json;
  }

  static Map<String, dynamic>? _decode(String body) {
    if (body.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        return <String, dynamic>{
          for (final entry in decoded.entries)
            entry.key.toString(): entry.value,
        };
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static String? _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }
}
