import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Réponse de `GET /health` du compagnon.
class CompanionHealth {
  factory CompanionHealth.fromJson(Map<String, dynamic> j) => CompanionHealth(
    _str(j['name']), _str(j['version']), _int(j['protocol']), _str(j['os']),
    _str(j['arch']), _str(j['hostname']), _int(j['projects']),
  );
  const CompanionHealth(
    this.name, this.version, this.protocol, this.os,
    this.arch, this.hostname, this.projects,
  );
  final String name, version, os, arch, hostname;
  final int protocol, projects;
}

/// Contenu d'un QR `noklyr://pair?h=&p=&t=&n=&os=`.
class CompanionPairing {
  const CompanionPairing({
    required this.host, required this.port, required this.token,
    required this.hostname, required this.os, required this.base,
  });
  final String host, token;
  final String? hostname, os;
  final int port;
  final Uri base; // racine HTTP du compagnon, sans barre finale
}

class CompanionProject {
  CompanionProject.fromJson(Map<String, dynamic> j)
    : id = _str(j['id']), name = _str(j['name']), path = _str(j['path']),
      read = j['read'] != false, write = j['write'] == true,
      exec = j['exec'] == true;
  final String id, name, path;
  final bool read, write, exec;
}

class CompanionEntry {
  CompanionEntry.fromJson(Map<String, dynamic> j)
    : name = _str(j['name']), kind = _str(j['kind'], 'file'),
      size = j['size'] is num ? (j['size'] as num).toInt() : null,
      modified = DateTime.tryParse(_str(j['modified']))?.toLocal();
  final String name, kind;
  final int? size;
  final DateTime? modified;
  bool get isDir => kind == 'dir';
}

class CompanionTree {
  CompanionTree.fromJson(Map<String, dynamic> j)
    : path = _str(j['path'], '.'),
      entries = [for (final e in _list(j['entries'])) CompanionEntry.fromJson(e)];
  final String path;
  final List<CompanionEntry> entries;
}

class CompanionFile {
  CompanionFile.fromJson(Map<String, dynamic> j)
    : path = _str(j['path']), size = _int(j['size']),
      truncated = j['truncated'] == true, encoding = _str(j['encoding'], 'utf-8'),
      content = _str(j['content']);
  final String path, encoding, content;
  final int size;
  final bool truncated;
  bool get isBase64 => encoding == 'base64';
}

class CompanionExecResult {
  CompanionExecResult.fromJson(Map<String, dynamic> j)
    : code = _int(j['code'], -1), stdout = _str(j['stdout']),
      stderr = _str(j['stderr']), truncated = j['truncated'] == true,
      timedOut = j['timed_out'] == true;
  final int code;
  final String stdout, stderr;
  final bool truncated, timedOut;
  bool get ok => code == 0;
}

/// Erreur du protocole, message déjà lisible par l'interface.
class CompanionException implements Exception {
  const CompanionException({required this.code, required this.message, this.statusCode});
  final String code, message;
  final int? statusCode;
  bool get isUnauthorized => statusCode == 401 || code == 'unauthorized';
  bool get isForbidden => statusCode == 403 || code == 'forbidden';
  @override
  String toString() => message;
}

/// Client HTTP du compagnon Noklyr (protocole v1, `docs/companion-protocol.md`).
/// Sans état d'interface : chaque appel est indépendant et typé.
class CompanionService {
  CompanionService({
    required this.base, required this.token, http.Client? httpClient,
    this.timeout = const Duration(seconds: 10),
  }) : _http = httpClient ?? http.Client();
  final Uri base;
  final String token;
  final Duration timeout;
  final http.Client _http;

  /// Interroge `/health` ; `null` si rien ne répond, JSON invalide ou hôte étranger.
  static Future<CompanionHealth?> probe({
    required Uri base,
    Duration timeout = const Duration(milliseconds: 800),
    http.Client? httpClient,
  }) async {
    final client = httpClient ?? http.Client();
    try {
      final response = await client
          .get(_at(base, '/health'), headers: const {'Accept': 'application/json'})
          .timeout(timeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
      if (decoded is! Map<String, dynamic>) return null;
      final health = CompanionHealth.fromJson(decoded);
      return health.name == 'noklyr-companion' ? health : null;
    } catch (_) {
      return null;
    } finally {
      if (httpClient == null) client.close();
    }
  }

  /// Parse une URL d'appairage ; lève [CompanionException] (`bad_pairing`).
  static CompanionPairing pairingFromUri(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'noklyr' || uri.host.isEmpty) {
      _badPairing("QR d'appairage invalide : ce n'est pas un lien noklyr://pair.");
    }
    final params = uri.queryParameters;
    // Le schéma `noklyr://pair` est partagé avec l'appairage de nœud MCP
    // (`v/ep/pk/tok`) : le dire clairement plutôt que « adresse absente ».
    if ((params['ep'] ?? '').isNotEmpty &&
        (params['pk'] ?? '').isNotEmpty) {
      _badPairing(
        "C'est un lien de nœud MCP (noklyr://pair?v=1&ep=…&pk=…&tok=…), pas "
        'un appairage de compagnon PC. Utilise Vault › Nœuds MCP.',
      );
    }
    final host = (params['h'] ?? '').trim();
    final token = (params['t'] ?? '').trim();
    if (host.isEmpty) _badPairing("QR d'appairage incomplet : adresse du PC absente.");
    if (token.isEmpty) _badPairing("QR d'appairage incomplet : jeton d'accès absent.");
    final rawPort = (params['p'] ?? '').trim();
    final port = rawPort.isEmpty ? 8765 : int.tryParse(rawPort);
    if (port == null || port < 1 || port > 65535) {
      _badPairing("QR d'appairage invalide : port hors de la plage 1-65535.");
    }
    final hostname = (params['n'] ?? '').trim();
    final os = (params['os'] ?? '').trim();
    final authority = host.contains(':') && !host.startsWith('[') ? '[$host]' : host;
    return CompanionPairing(
      host: host, port: port, token: token,
      hostname: hostname.isEmpty ? null : hostname,
      os: os.isEmpty ? null : os,
      base: Uri.parse('http://$authority:$port'),
    );
  }

  Future<List<CompanionProject>> listProjects() async {
    final json = await _send('GET', _uri(const ['v1', 'projects']));
    return [for (final e in _list(json['projects'])) CompanionProject.fromJson(e)];
  }

  Future<CompanionTree> listTree(String projectId, {String path = '.', int depth = 1}) async =>
      CompanionTree.fromJson(await _send(
        'GET',
        _uri(['v1', 'projects', projectId, 'tree'], {'path': path, 'depth': '$depth'}),
      ));

  Future<CompanionFile> readFile(String projectId, String path, {int? maxBytes}) async =>
      CompanionFile.fromJson(await _send(
        'GET',
        _uri(['v1', 'projects', projectId, 'file'], {
          'path': path,
          if (maxBytes != null) 'max_bytes': '$maxBytes',
        }),
      ));

  /// Renvoie le chemin écrit et sa taille sur le PC.
  Future<({String path, int size})> writeFile(
    String projectId,
    String path,
    String content, {
    String encoding = 'utf-8',
  }) async {
    final j = await _send(
      'PUT',
      _uri(['v1', 'projects', projectId, 'file'], {'path': path}),
      body: {'content': content, 'encoding': encoding},
    );
    return (path: _str(j['path'], path), size: _int(j['size']));
  }

  Future<CompanionExecResult> exec(
    String projectId,
    List<String> argv, {
    int timeoutMs = 15000,
  }) async {
    final clamped = timeoutMs.clamp(100, 120000);
    return CompanionExecResult.fromJson(await _send(
      'POST',
      _uri(['v1', 'projects', projectId, 'exec']),
      body: {'argv': argv, 'timeout_ms': clamped},
      timeout: Duration(milliseconds: clamped) + const Duration(seconds: 5),
    ));
  }

  void close() => _http.close();

  Future<Map<String, dynamic>> _send(
    String method,
    Uri uri, {
    Map<String, dynamic>? body,
    Duration? timeout,
  }) async {
    final request = http.Request(method, uri)
      ..headers['Accept'] = 'application/json'
      ..headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final limit = timeout ?? this.timeout;
    try {
      final streamed = await _http.send(request).timeout(limit);
      final response = await http.Response.fromStream(streamed).timeout(limit);
      final text = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _errorFrom(response.statusCode, text);
      }
      if (text.trim().isEmpty) return const {};
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) {
        _fail('internal', 'Réponse illisible du compagnon (JSON attendu).');
      }
      return decoded;
    } on CompanionException {
      rethrow;
    } on TimeoutException {
      _fail('timeout', 'Le compagnon ne répond pas (délai dépassé).');
    } on SocketException {
      _fail('network', 'Impossible de joindre le PC. Vérifiez le réseau ou Tailscale.');
    } on http.ClientException {
      _fail('network', 'Connexion au compagnon interrompue.');
    } on FormatException {
      _fail('internal', 'Réponse illisible du compagnon (JSON attendu).');
    }
  }

  CompanionException _errorFrom(int status, String text) {
    var code = const {
      400: 'bad_request', 401: 'unauthorized', 403: 'forbidden',
      404: 'not_found', 405: 'method_not_allowed', 413: 'too_large',
    }[status] ?? 'internal';
    var message = _defaultMessage(code);
    try {
      final error = (jsonDecode(text) as Map)['error'];
      if (error is Map) {
        final serverCode = _str(error['code']).trim();
        final serverMessage = _str(error['message']).trim();
        if (serverCode.isNotEmpty) code = serverCode;
        if (serverMessage.isNotEmpty) message = serverMessage;
      }
    } catch (_) {
      // Corps non JSON : message par défaut, jamais de HTML dans l'UI.
    }
    return CompanionException(code: code, message: message, statusCode: status);
  }

  Uri _uri(List<String> segments, [Map<String, String>? query]) => base.replace(
    path: '${_prefix(base)}/${segments.join('/')}',
    queryParameters: query,
    fragment: '',
  );
}

Never _badPairing(String message) => throw CompanionException(code: 'bad_pairing', message: message);
Never _fail(String code, String message) => throw CompanionException(code: code, message: message);
String _prefix(Uri base) => base.path.replaceAll(RegExp(r'/+$'), '');
Uri _at(Uri base, String suffix) => base.replace(path: '${_prefix(base)}$suffix', query: null, fragment: '');
String _defaultMessage(String code) => switch (code) {
  'bad_request' => 'Requête refusée par le compagnon.',
  'unauthorized' => "Jeton d'appairage invalide ou expiré. Réappairez le PC.",
  'forbidden' => 'Action interdite sur ce projet (lecture seule ou exec désactivé).',
  'not_found' => 'Élément introuvable sur le PC.',
  'method_not_allowed' => 'Opération non prise en charge par cette version du compagnon.',
  'too_large' => 'Fichier trop volumineux pour être transféré.',
  _ => 'Erreur interne du compagnon.',
};

List<Map<String, dynamic>> _list(Object? value) => [
  for (final e in value is List ? value : const [])
    if (e is Map<String, dynamic>) e,
];
String _str(Object? value, [String fallback = '']) =>
    value == null ? fallback : value.toString();
int _int(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}
