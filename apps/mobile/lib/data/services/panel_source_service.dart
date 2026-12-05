import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Live binding of a Cockpit panel to an HTTP endpoint.
///
/// Stored as JSON in `DashboardPanelsTable.dataSourceJson`:
/// `{"url": "https://…", "path": "data.metrics", "refreshSeconds": 60,
///   "headers": {"Authorization": "Bearer …"}}`
///
/// The panel payload is the object selected by [path] (the whole body when
/// [path] is null). A list is accepted and exposed as `{"points": […]}` so a
/// chart can bind directly to `/api/series`.
class PanelDataSource {
  const PanelDataSource({
    required this.url,
    this.path,
    this.refreshSeconds = 60,
    this.headers = const {},
  });

  final String url;
  final String? path;
  final int refreshSeconds;
  final Map<String, String> headers;

  /// Parses the stored binding. Returns null when absent or unusable, so a
  /// malformed source degrades to the static payload instead of crashing.
  static PanelDataSource? parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final url = decoded['url']?.toString().trim() ?? '';
    if (url.isEmpty) return null;
    final rawSeconds = decoded['refreshSeconds'] ?? decoded['refresh_seconds'];
    final seconds = rawSeconds is num ? rawSeconds.toInt() : 60;
    final path = decoded['path']?.toString().trim();
    final headers = <String, String>{};
    final rawHeaders = decoded['headers'];
    if (rawHeaders is Map) {
      for (final entry in rawHeaders.entries) {
        final key = entry.key.toString().trim();
        final value = entry.value?.toString().trim() ?? '';
        // Never let a stored header break the request or leak an empty auth.
        if (key.isNotEmpty && value.isNotEmpty) headers[key] = value;
      }
    }
    return PanelDataSource(
      url: url,
      path: path == null || path.isEmpty ? null : path,
      // Floor: a panel hammering its source is worse than a stale panel.
      refreshSeconds: seconds < 15 ? 15 : seconds,
      headers: headers,
    );
  }

  /// Builds the stored form from the fields the user (or the agent) provides.
  static String encode({
    required String url,
    String? path,
    int refreshSeconds = 60,
    Map<String, String> headers = const {},
  }) {
    return jsonEncode({
      'url': url.trim(),
      if (path != null && path.trim().isNotEmpty) 'path': path.trim(),
      'refreshSeconds': refreshSeconds < 15 ? 15 : refreshSeconds,
      if (headers.isNotEmpty) 'headers': headers,
    });
  }
}

/// Raised when a panel source cannot deliver a usable payload.
class PanelSourceException implements Exception {
  const PanelSourceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Fetches and normalises panel payloads.
class PanelSourceService {
  PanelSourceService({
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;

  /// Returns a payload JSON string ready for a [DashboardPanel].
  Future<String> fetchPayload(PanelDataSource source) async {
    final uri = Uri.tryParse(source.url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw PanelSourceException('URL invalide : ${source.url}');
    }
    http.Response response;
    try {
      response = await _client
          .get(uri, headers: {'Accept': 'application/json', ...source.headers})
          .timeout(timeout);
    } on TimeoutException {
      throw PanelSourceException(
        'Délai dépassé (${timeout.inSeconds} s) sur ${uri.host}',
      );
    } catch (error) {
      throw PanelSourceException('Source injoignable : $error');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PanelSourceException('HTTP ${response.statusCode} sur ${uri.host}');
    }

    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw const PanelSourceException('Réponse non JSON');
    }
    return encodePayload(decoded, path: source.path);
  }

  /// Selects [path] inside [decoded] and renders it as a panel payload.
  ///
  /// Path syntax: `a.b.c`, with numeric segments indexing lists (`items.0.name`).
  static String encodePayload(Object? decoded, {String? path}) {
    var value = decoded;
    if (path != null && path.isNotEmpty) {
      for (final segment in path.split('.')) {
        if (segment.isEmpty) continue;
        if (value is Map && value.containsKey(segment)) {
          value = value[segment];
        } else if (value is List && int.tryParse(segment) != null) {
          final index = int.parse(segment);
          if (index >= value.length || index < 0) {
            throw PanelSourceException('Chemin "$path" hors limites');
          }
          value = value[index];
        } else {
          throw PanelSourceException('Chemin "$path" introuvable');
        }
      }
    }
    if (value is Map) return jsonEncode(value);
    if (value is List) return jsonEncode({'points': value});
    throw PanelSourceException(
      'Le payload doit être un objet JSON (reçu : ${value.runtimeType})',
    );
  }
}
