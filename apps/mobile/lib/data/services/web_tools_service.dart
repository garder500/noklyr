import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Structured search hit returned by [WebToolsService.webSearch].
class WebSearchResult {
  const WebSearchResult({
    required this.title,
    required this.url,
    required this.snippet,
  });

  final String title;
  final String url;
  final String snippet;

  Map<String, dynamic> toJson() => {
        'title': title,
        'url': url,
        'snippet': snippet,
      };
}

/// Hybrid Web Search & Scraping service for the Mobile Agent Harness:
/// - `webSearch`: uses configured Vault connector (SearXNG / Brave / Tavily) if present,
///   else zero-config DuckDuckGo HTML search.
/// - `webScrape`: fast HTTP GET + HTML-to-Markdown cleaner, with automatic or explicit
///   headless Android WebView JS rendering fallback for SPA/JS-heavy pages.
class WebToolsService {
  WebToolsService({
    http.Client? httpClient,
    MethodChannel? webViewChannel,
  })  : _http = httpClient ?? http.Client(),
        _webViewChannel =
            webViewChannel ?? const MethodChannel('com.noklyr.app/webview');

  static const int maxOutputChars = 16384;
  static const String _ua =
      'Mozilla/5.0 (Linux; Android 15; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  final http.Client _http;
  final MethodChannel _webViewChannel;

  Future<Map<String, dynamic>> webSearch({
    required String query,
    int limit = 6,
    List<ApiConnector> apiConnectors = const [],
  }) async {
    final safeLimit = limit.clamp(1, 15);
    final q = query.trim();
    if (q.isEmpty) {
      throw ArgumentError('query must not be empty');
    }

    // 1. Optional Vault search providers (SearXNG / Brave / Tavily)
    for (final c in apiConnectors) {
      final lower = '${c.label} ${c.baseUrl}'.toLowerCase();
      if (lower.contains('tavily')) {
        return _searchTavily(c, q, safeLimit);
      }
      if (lower.contains('brave')) {
        return _searchBrave(c, q, safeLimit);
      }
      if (lower.contains('searx')) {
        return _searchSearxng(c, q, safeLimit);
      }
    }

    // 2. Zero-config DuckDuckGo HTML search
    final uri = Uri.https('html.duckduckgo.com', '/html/', {'q': q});
    final resp = await _http.get(
      uri,
      headers: {
        'User-Agent': _ua,
        'Accept-Language': 'en-US,en;q=0.9,fr;q=0.8',
      },
    ).timeout(const Duration(seconds: 15));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('DuckDuckGo HTTP ${resp.statusCode}');
    }

    final hits = parseDuckDuckGoHtml(resp.body, limit: safeLimit);
    return {
      'engine': 'duckduckgo',
      'query': q,
      'count': hits.length,
      'results': hits.map((h) => h.toJson()).toList(),
    };
  }

  Future<Map<String, dynamic>> webScrape({
    required String url,
    bool renderJs = false,
    String? selector,
    int waitMs = 1200,
  }) async {
    final trimmedUrl = url.trim();
    if (trimmedUrl.isEmpty) {
      throw ArgumentError('url must not be empty');
    }

    // Explicit JS rendering via headless Android WebView
    if (renderJs && Platform.isAndroid) {
      return _scrapeViaWebView(
        url: trimmedUrl,
        selector: selector,
        waitMs: waitMs,
      );
    }

    // Fast HTTP fetch first
    final resp = await _http.get(
      Uri.parse(trimmedUrl),
      headers: {
        'User-Agent': _ua,
        'Accept': 'text/html,application/xhtml+xml,application/json,text/plain,*/*',
      },
    ).timeout(const Duration(seconds: 15));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('HTTP ${resp.statusCode} fetching $trimmedUrl');
    }

    final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
    final isStructuredOrText = contentType.contains('application/json') ||
        contentType.contains('text/plain') ||
        contentType.contains('application/xml') ||
        contentType.contains('text/xml') ||
        contentType.contains('text/csv') ||
        contentType.contains('text/markdown') ||
        _looksLikeJsonBody(resp.body);
    if (isStructuredOrText) {
      return {
        'url': trimmedUrl,
        'mode': 'http',
        'contentType': contentType,
        'content': _truncate(resp.body),
      };
    }

    final title = extractHtmlTitle(resp.body);
    final text = htmlToReadableText(resp.body);

    // Auto-fallback to headless Android WebView when page is an empty JS/SPA shell
    final looksLikeSpa = text.length < 240 &&
        (resp.body.contains('<script') ||
            resp.body.contains('id="root"') ||
            resp.body.contains('id="__next"') ||
            resp.body.contains('id="app"'));

    if ((looksLikeSpa || (selector != null && selector.isNotEmpty)) &&
        Platform.isAndroid) {
      try {
        return await _scrapeViaWebView(
          url: trimmedUrl,
          selector: selector,
          waitMs: waitMs,
        );
      } catch (_) {
        // Fall back to HTTP result if WebView fails
      }
    }

    return {
      'url': trimmedUrl,
      'title': title,
      'mode': 'http',
      'content': _truncate(text),
    };
  }

  Future<Map<String, dynamic>> _scrapeViaWebView({
    required String url,
    String? selector,
    required int waitMs,
  }) async {
    final res = await _webViewChannel.invokeMapMethod<String, dynamic>(
      'scrapeUrl',
      {
        'url': url,
        'selector': selector ?? '',
        'waitMs': waitMs,
      },
    );
    final text = res?['text']?.toString() ?? '';
    return {
      'url': res?['url']?.toString() ?? url,
      'title': res?['title']?.toString() ?? '',
      'mode': 'webview_js',
      'content': _truncate(text),
    };
  }

  Future<Map<String, dynamic>> _searchTavily(
    ApiConnector c,
    String query,
    int limit,
  ) async {
    final base = c.baseUrl.isEmpty ? 'https://api.tavily.com' : c.baseUrl;
    final resp = await _http
        .post(
          Uri.parse('${base.replaceAll(RegExp(r'/$'), '')}/search'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'api_key': c.secretToken,
            'query': query,
            'max_results': limit,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Tavily HTTP ${resp.statusCode}: ${resp.body}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final raw = (decoded['results'] as List?) ?? const [];
    final hits = raw.whereType<Map<String, dynamic>>().take(limit).map((r) {
      return WebSearchResult(
        title: r['title']?.toString() ?? '',
        url: r['url']?.toString() ?? '',
        snippet: r['content']?.toString() ?? '',
      );
    }).toList();
    return {
      'engine': 'tavily',
      'query': query,
      'count': hits.length,
      'results': hits.map((h) => h.toJson()).toList(),
    };
  }

  Future<Map<String, dynamic>> _searchBrave(
    ApiConnector c,
    String query,
    int limit,
  ) async {
    final base = c.baseUrl.isEmpty
        ? 'https://api.search.brave.com/res/v1/web/search'
        : c.baseUrl;
    final uri = Uri.parse(base).replace(
      queryParameters: {'q': query, 'count': '$limit'},
    );
    final resp = await _http.get(
      uri,
      headers: {
        'Accept': 'application/json',
        'X-Subscription-Token': c.secretToken,
      },
    ).timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('Brave HTTP ${resp.statusCode}: ${resp.body}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final web = decoded['web'] as Map<String, dynamic>? ?? const {};
    final raw = (web['results'] as List?) ?? const [];
    final hits = raw.whereType<Map<String, dynamic>>().take(limit).map((r) {
      return WebSearchResult(
        title: r['title']?.toString() ?? '',
        url: r['url']?.toString() ?? '',
        snippet: r['description']?.toString() ?? '',
      );
    }).toList();
    return {
      'engine': 'brave',
      'query': query,
      'count': hits.length,
      'results': hits.map((h) => h.toJson()).toList(),
    };
  }

  Future<Map<String, dynamic>> _searchSearxng(
    ApiConnector c,
    String query,
    int limit,
  ) async {
    final base = c.baseUrl.replaceAll(RegExp(r'/$'), '');
    final uri = Uri.parse('$base/search').replace(
      queryParameters: {'q': query, 'format': 'json'},
    );
    final headers = <String, String>{'Accept': 'application/json'};
    if (c.secretToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer ${c.secretToken}';
    }
    final resp = await _http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('SearXNG HTTP ${resp.statusCode}: ${resp.body}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final raw = (decoded['results'] as List?) ?? const [];
    final hits = raw.whereType<Map<String, dynamic>>().take(limit).map((r) {
      return WebSearchResult(
        title: r['title']?.toString() ?? '',
        url: r['url']?.toString() ?? '',
        snippet: r['content']?.toString() ?? '',
      );
    }).toList();
    return {
      'engine': 'searxng',
      'query': query,
      'count': hits.length,
      'results': hits.map((h) => h.toJson()).toList(),
    };
  }

  /// Parses DuckDuckGo HTML search page into structured results.
  static List<WebSearchResult> parseDuckDuckGoHtml(
    String html, {
    int limit = 6,
  }) {
    final results = <WebSearchResult>[];
    final linkRegex = RegExp(
      r'<a[^>]*class="result__a"[^>]*href="([^"]+)"[^>]*>([\s\S]*?)</a>',
      caseSensitive: false,
    );
    final snippetRegex = RegExp(
      r'<a[^>]*class="result__snippet"[^>]*>([\s\S]*?)</a>|<div[^>]*class="result__snippet"[^>]*>([\s\S]*?)</div>',
      caseSensitive: false,
    );

    final linkMatches = linkRegex.allMatches(html).toList();
    final snippetMatches = snippetRegex.allMatches(html).toList();

    for (var i = 0; i < linkMatches.length && results.length < limit; i++) {
      final rawHref = _decodeEntities(linkMatches[i].group(1) ?? '');
      final url = _unwrapDuckDuckGoUrl(rawHref);
      final title = _stripTags(linkMatches[i].group(2) ?? '').trim();
      final snippet = i < snippetMatches.length
          ? _stripTags(
              snippetMatches[i].group(1) ?? snippetMatches[i].group(2) ?? '',
            ).trim()
          : '';
      if (title.isNotEmpty && url.isNotEmpty) {
        results.add(WebSearchResult(title: title, url: url, snippet: snippet));
      }
    }
    return results;
  }

  static String _unwrapDuckDuckGoUrl(String href) {
    final uri = Uri.tryParse(href.startsWith('//') ? 'https:$href' : href);
    if (uri != null && uri.queryParameters.containsKey('uddg')) {
      return uri.queryParameters['uddg'] ?? href;
    }
    return href;
  }

  static String extractHtmlTitle(String html) {
    final m = RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false)
        .firstMatch(html);
    return m == null ? '' : _stripTags(m.group(1) ?? '').trim();
  }

  /// Strips scripts, styles, navs, and converts basic HTML structure into clean text.
  static String htmlToReadableText(String html) {
    var s = html;
    s = s.replaceAll(
      RegExp(r'<(script|style|noscript|svg|iframe|nav|footer)[^>]*>[\s\S]*?</\1>',
          caseSensitive: false),
      ' ',
    );
    s = s.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    s = s.replaceAll(
      RegExp(r'</(p|div|li|h[1-6]|tr|section|article)>', caseSensitive: false),
      '\n',
    );
    s = _stripTags(s);
    s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
    s = s.replaceAll(RegExp(r'\n[ \t]+'), '\n');
    s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return s.trim();
  }

  static String _stripTags(String input) {
    return _decodeEntities(input.replaceAll(RegExp(r'<[^>]+>'), ' '));
  }

  static String _decodeEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ');
  }

  static bool _looksLikeJsonBody(String body) {
    final trimmed = body.trimLeft();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) {
      return false;
    }
    try {
      jsonDecode(trimmed);
      return true;
    } catch (_) {
      return false;
    }
  }

  static String _truncate(String s) {
    if (s.length <= maxOutputChars) return s;
    return '${s.substring(0, maxOutputChars)}\n... [truncated at $maxOutputChars chars]';
  }
}
