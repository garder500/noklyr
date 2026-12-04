import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Native GitHub REST API & Universal Business REST API client
/// (GitHub code/patch/CI, Stripe, PayPal, Custom REST JSON).
class BusinessApiService {
  BusinessApiService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final http.Client _http;

  Map<String, String> _headers(ApiConnector connector) {
    final token = connector.secretToken.trim();
    final headers = <String, String>{
      'Accept': connector.preset == ApiConnectorPreset.github
          ? 'application/vnd.github+json'
          : 'application/json',
      'Content-Type': 'application/json',
    };
    if (token.isNotEmpty) {
      if (token.contains(':')) {
        final idx = token.indexOf(':');
        headers[token.substring(0, idx).trim()] = token.substring(idx + 1).trim();
      } else {
        headers['Authorization'] =
            token.startsWith('Bearer ') ? token : 'Bearer $token';
      }
    }
    if (connector.preset == ApiConnectorPreset.github) {
      headers['X-GitHub-Api-Version'] = '2022-11-28';
    }
    return headers;
  }

  /// Generic REST API fetch for Stripe, PayPal, GitHub, or Custom Business APIs.
  Future<String> fetch({
    required ApiConnector connector,
    required String path,
    String method = 'GET',
    String? body,
  }) async {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('${connector.baseUrl}$cleanPath');
    final headers = _headers(connector);

    final http.Response resp = switch (method.toUpperCase()) {
      'POST' => await _http.post(uri, headers: headers, body: body),
      'PUT' => await _http.put(uri, headers: headers, body: body),
      'PATCH' => await _http.patch(uri, headers: headers, body: body),
      'DELETE' => await _http.delete(uri, headers: headers),
      _ => await _http.get(uri, headers: headers),
    };

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception(
        '${connector.label} HTTP ${resp.statusCode}: ${resp.body}',
      );
    }
    return resp.body;
  }

  // ---------------------------------------------------------------------------
  // GitHub Helpers (Repos, Read/Commit/Patch Files, GitHub Actions CI Runs)
  // ---------------------------------------------------------------------------

  Future<String> githubListRepos(ApiConnector gh) async {
    final raw = await fetch(
      connector: gh,
      path: '/user/repos?sort=updated&per_page=20',
    );
    final list = jsonDecode(raw) as List<dynamic>;
    return jsonEncode(
      list
          .whereType<Map<String, dynamic>>()
          .map(
            (r) => {
              'full_name': r['full_name'],
              'private': r['private'],
              'default_branch': r['default_branch'],
              'updated_at': r['updated_at'],
            },
          )
          .toList(),
    );
  }

  Future<({String content, String sha})> githubReadFile(
    ApiConnector gh, {
    required String repo,
    required String path,
    String? ref,
  }) async {
    final q = (ref != null && ref.isNotEmpty) ? '?ref=$ref' : '';
    final raw = await fetch(
      connector: gh,
      path: '/repos/$repo/contents/$path$q',
    );
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final sha = map['sha']?.toString() ?? '';
    final encoded = (map['content']?.toString() ?? '').replaceAll('\n', '');
    final decoded = utf8.decode(base64Decode(encoded), allowMalformed: true);
    return (content: decoded, sha: sha);
  }

  Future<String> githubCommitFile(
    ApiConnector gh, {
    required String repo,
    required String path,
    required String content,
    required String message,
    String? branch,
    String? sha,
  }) async {
    String? existingSha = sha;
    if (existingSha == null) {
      try {
        final existing =
            await githubReadFile(gh, repo: repo, path: path, ref: branch);
        existingSha = existing.sha;
      } catch (_) {
        // Creating a brand new file.
      }
    }

    final payload = <String, dynamic>{
      'message': message,
      'content': base64Encode(utf8.encode(content)),
      if (branch != null && branch.isNotEmpty) 'branch': branch,
      if (existingSha != null && existingSha.isNotEmpty) 'sha': existingSha,
    };

    final resp = await fetch(
      connector: gh,
      path: '/repos/$repo/contents/$path',
      method: 'PUT',
      body: jsonEncode(payload),
    );
    final decoded = jsonDecode(resp) as Map<String, dynamic>;
    final commitSha = (decoded['commit'] as Map?)?['sha']?.toString() ?? 'ok';
    return 'Committed $path on $repo ($commitSha)';
  }

  /// Surgical search/replace patch + commit directly on GitHub.
  Future<String> githubPatchFile(
    ApiConnector gh, {
    required String repo,
    required String path,
    required String search,
    required String replace,
    required String message,
    String? branch,
  }) async {
    final file = await githubReadFile(gh, repo: repo, path: path, ref: branch);
    if (!file.content.contains(search)) {
      throw Exception('Patch failed: target snippet not found in $path');
    }
    final patched = file.content.replaceFirst(search, replace);
    return githubCommitFile(
      gh,
      repo: repo,
      path: path,
      content: patched,
      message: message,
      branch: branch,
      sha: file.sha,
    );
  }

  /// Inspects latest GitHub Actions CI workflow runs for [repo].
  Future<String> githubListCiRuns(
    ApiConnector gh, {
    required String repo,
    int limit = 10,
  }) async {
    final raw = await fetch(
      connector: gh,
      path: '/repos/$repo/actions/runs?per_page=$limit',
    );
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final runs = (map['workflow_runs'] as List<dynamic>?) ?? const [];
    return jsonEncode(
      runs
          .whereType<Map<String, dynamic>>()
          .map(
            (r) => {
              'id': r['id'],
              'name': r['name'],
              'branch': r['head_branch'],
              'status': r['status'],
              'conclusion': r['conclusion'],
              'created_at': r['created_at'],
              'html_url': r['html_url'],
            },
          )
          .toList(),
    );
  }
}
