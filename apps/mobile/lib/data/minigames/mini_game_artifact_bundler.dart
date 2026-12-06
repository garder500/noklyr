import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:noklyr/data/repositories/artifact_blob_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Output produced by [MiniGameArtifactBundler.bundle].
class MiniGameBundleResult {
  const MiniGameBundleResult({
    required this.html,
    required this.bundleHash,
    required this.totalBytes,
    required this.missingReferences,
    this.includedGlobalCount = 0,
  });

  final String html;
  final String bundleHash;
  final int totalBytes;
  final List<String> missingReferences;
  final int includedGlobalCount;
}

/// Deterministically compiles a Mini-Game HTML document together with its
/// vault-persisted [AppArtifact] assets (game-local + referenced global assets)
/// into a single self-contained page so Host WebView, LAN/Hotspot guests, and
/// Relay guests render identically.
class MiniGameArtifactBundler {
  const MiniGameArtifactBundler._();

  static final RegExp _stylesheetLinkRe = RegExp(
    r'''<link\b(?=[^>]*\brel\s*=\s*(["'])stylesheet\1)(?=[^>]*\bhref\s*=\s*(["'])([^"']+)\2)[^>]*>''',
    caseSensitive: false,
  );

  static final RegExp _scriptSrcRe = RegExp(
    r'''<script\b([^>]*?)\bsrc\s*=\s*(["'])([^"']+)\2([^>]*)>\s*</script>''',
    caseSensitive: false,
  );

  static final RegExp _cssUrlRe = RegExp(
    r'''url\(\s*(?:(["'])([^"'\s)]+)\1|([^)"'\s]+))\s*\)''',
    caseSensitive: false,
  );

  static final RegExp _htmlAttrRefRe = RegExp(
    r'''\b(src|href)\s*=\s*(["'])([^"']+)\2''',
    caseSensitive: false,
  );

  static final RegExp _anySchemeRefRe = RegExp(
    r'''(?:artifact://|artifact:|(?:\./|/)?artifacts/)([^\s"'`<>)]+)''',
    caseSensitive: false,
  );

  static final RegExp _quotedLiteralRe = RegExp(
    r'''(["'`])([^"'`\r\n]{1,140})\1''',
  );

  static MiniGameBundleResult bundle(
    String rawHtml,
    List<AppArtifact> artifacts, {
    List<AppArtifact> globalArtifacts = const [],
  }) {
    final sortedLocal = [...artifacts]..sort((a, b) => a.name.compareTo(b.name));
    final localByName = <String, AppArtifact>{
      for (final a in sortedLocal) a.name: a,
    };
    final sortedAllGlobals = [...globalArtifacts]
      ..sort((a, b) => a.name.compareTo(b.name));
    final globalByName = <String, AppArtifact>{
      for (final g in sortedAllGlobals) g.name: g,
    };

    final sortedIncludedGlobals = _collectReferencedGlobals(
      rawHtml: rawHtml,
      sortedLocal: sortedLocal,
      localByName: localByName,
      globalByName: globalByName,
    );
    final includedGlobalByName = <String, AppArtifact>{
      for (final g in sortedIncludedGlobals) g.name: g,
    };

    final bundleHash = computeBundleHash(
      rawHtml,
      sortedLocal,
      sortedIncludedGlobals,
    );
    final missing = <String>{};
    final inlinedKeys = <String>{};
    var out = rawHtml;

    // 1. Inline <link rel="stylesheet" href="artifact:...">
    out = out.replaceAllMapped(_stylesheetLinkRe, (m) {
      final rawHref = m.group(3) ?? '';
      final ref = resolveArtifactRef(rawHref);
      if (ref == null) return m.group(0)!;
      final hit = _lookupArtifact(ref, localByName, includedGlobalByName);
      if (hit == null) {
        missing.add(_missingLabel(ref));
        return m.group(0)!;
      }
      inlinedKeys.add(hit.key);
      final cssText = _artifactAsText(hit.artifact);
      final resolvedCss = _resolveCssUrls(
        cssText,
        localByName,
        includedGlobalByName,
        missing,
      );
      return '<style data-noklyr-artifact="${_escapeAttr(hit.key)}">\n'
          '$resolvedCss\n</style>';
    });

    // 2. Inline <script src="artifact:..."></script>
    out = out.replaceAllMapped(_scriptSrcRe, (m) {
      final before = m.group(1) ?? '';
      final rawSrc = m.group(3) ?? '';
      final after = m.group(4) ?? '';
      final ref = resolveArtifactRef(rawSrc);
      if (ref == null) return m.group(0)!;
      final hit = _lookupArtifact(ref, localByName, includedGlobalByName);
      if (hit == null) {
        missing.add(_missingLabel(ref));
        return m.group(0)!;
      }
      inlinedKeys.add(hit.key);
      final jsText = _artifactAsText(hit.artifact).replaceAll(
        RegExp(r'</script', caseSensitive: false),
        r'<\/script',
      );
      final attrs = '${before.trimRight()} ${after.trimLeft()}'.trim();
      final attrSpace = attrs.isEmpty ? '' : ' $attrs';
      return '<script$attrSpace data-noklyr-artifact="${_escapeAttr(hit.key)}">\n'
          '$jsText\n</script>';
    });

    // 3. Resolve CSS url("artifact:...") in inline styles / attributes
    out = _resolveCssUrls(out, localByName, includedGlobalByName, missing);

    // 4. Deduplicate element src="artifact:..." / href="artifact:..." attributes
    var hasDomArtifactAttr = false;
    out = out.replaceAllMapped(_htmlAttrRefRe, (m) {
      final attr = (m.group(1) ?? 'src').toLowerCase();
      final quote = m.group(2) ?? '"';
      final rawVal = m.group(3) ?? '';
      final ref = resolveArtifactRef(rawVal);
      if (ref == null) return m.group(0)!;
      hasDomArtifactAttr = true;
      final hit = _lookupArtifact(ref, localByName, includedGlobalByName);
      final targetKey = hit?.key ?? _missingLabel(ref);
      if (hit == null) {
        missing.add(targetKey);
      }
      final dataAttr = attr == 'href' ? 'data-noklyr-href' : 'data-noklyr-src';
      return '$dataAttr=$quote${_escapeAttr(targetKey)}$quote';
    });

    // Only inject the artifact runtime when local assets or referenced global
    // assets exist, keeping zero-artifact HTML completely unchanged.
    if (sortedLocal.isEmpty &&
        sortedIncludedGlobals.isEmpty &&
        !hasDomArtifactAttr &&
        missing.isEmpty) {
      return MiniGameBundleResult(
        html: out,
        bundleHash: bundleHash,
        totalBytes: utf8.encode(out).length,
        missingReferences: const [],
        includedGlobalCount: 0,
      );
    }

    final runtimeScript = _buildRuntimeScript(
      sortedLocal: sortedLocal,
      sortedIncludedGlobals: sortedIncludedGlobals,
      inlinedKeys: inlinedKeys,
      bundleHash: bundleHash,
    );

    final headMatch = RegExp(
      r'<head\b[^>]*>',
      caseSensitive: false,
    ).firstMatch(out);
    if (headMatch != null) {
      out = '${out.substring(0, headMatch.end)}\n$runtimeScript\n'
          '${out.substring(headMatch.end)}';
    } else {
      out = '$runtimeScript\n$out';
    }

    final missingList = missing.toList()..sort();
    return MiniGameBundleResult(
      html: out,
      bundleHash: bundleHash,
      totalBytes: utf8.encode(out).length,
      missingReferences: missingList,
      includedGlobalCount: sortedIncludedGlobals.length,
    );
  }

  /// Collects only global artifacts actually referenced in [rawHtml], local
  /// text artifacts, or transitively inside already-included text globals.
  static List<AppArtifact> _collectReferencedGlobals({
    required String rawHtml,
    required List<AppArtifact> sortedLocal,
    required Map<String, AppArtifact> localByName,
    required Map<String, AppArtifact> globalByName,
  }) {
    if (globalByName.isEmpty) return const [];

    final included = <String, AppArtifact>{};
    final queue = <String>[
      rawHtml,
      for (final a in sortedLocal)
        if (!a.isBase64) a.content,
    ];

    void includeGlobal(AppArtifact g) {
      if (included.containsKey(g.name)) return;
      included[g.name] = g;
      if (!g.isBase64) {
        queue.add(g.content);
      }
    }

    while (queue.isNotEmpty) {
      final text = queue.removeLast();

      // Scheme-qualified refs (`artifact:...`, `/artifacts/...`, `./artifacts/...`).
      for (final m in _anySchemeRefRe.allMatches(text)) {
        final ref = resolveArtifactRef(m.group(0) ?? '');
        if (ref == null) continue;
        final hit = _lookupArtifact(ref, localByName, globalByName);
        if (hit != null && hit.isGlobal) {
          includeGlobal(hit.artifact);
        }
      }

      // Quoted literals used in JS calls (`NoklyrAssets.json('@global/...')` or
      // fallback `NoklyrAssets.json('shared/palette.json')`).
      for (final m in _quotedLiteralRe.allMatches(text)) {
        var lit = (m.group(2) ?? '').trim().replaceAll('\\', '/');
        while (lit.startsWith('./')) {
          lit = lit.substring(2);
        }
        while (lit.startsWith('/')) {
          lit = lit.substring(1);
        }
        var explicitGlobal = false;
        if (lit.startsWith('@global/')) {
          explicitGlobal = true;
          lit = lit.substring('@global/'.length);
        } else if (lit.startsWith('global/')) {
          explicitGlobal = true;
          lit = lit.substring('global/'.length);
        }
        String normalized;
        try {
          normalized = AppArtifact.normalizeName(lit);
        } catch (_) {
          continue;
        }
        if (explicitGlobal) {
          final g = globalByName[normalized];
          if (g != null) includeGlobal(g);
        } else if (!localByName.containsKey(normalized)) {
          final g = globalByName[normalized];
          if (g != null) includeGlobal(g);
        }
      }
    }

    final list = included.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  /// Deterministic 16-char hash of HTML + sorted local & included global assets.
  static String computeBundleHash(
    String rawHtml,
    List<AppArtifact> sortedLocal, [
    List<AppArtifact> sortedIncludedGlobals = const [],
  ]) {
    final buf = StringBuffer(rawHtml);
    for (final a in sortedLocal) {
      buf.write('\n@@ARTIFACT:${a.name}:${a.mimeType}:');
      if (a.sha256.isNotEmpty) {
        buf.write(a.sha256);
      } else {
        buf.write(sha256.convert(utf8.encode(a.content)).toString());
      }
    }
    for (final g in sortedIncludedGlobals) {
      buf.write('\n@@GLOBAL_ARTIFACT:${g.name}:${g.mimeType}:');
      if (g.sha256.isNotEmpty) {
        buf.write(g.sha256);
      } else {
        buf.write(sha256.convert(utf8.encode(g.content)).toString());
      }
    }
    return sha256.convert(utf8.encode(buf.toString())).toString().substring(0, 16);
  }

  /// Parses an artifact URI (`artifact:@global/...`, `artifact:...`,
  /// `./artifacts/...`, `/artifacts/...`, `artifacts/...`), returning scope flag
  /// and normalized path, or `null` if [rawRef] is not an artifact reference.
  static ({bool isGlobal, String name})? resolveArtifactRef(String rawRef) {
    final s = rawRef.trim();
    if (s.isEmpty) return null;
    String? rel;
    if (s.startsWith('artifact://')) {
      rel = s.substring('artifact://'.length);
    } else if (s.startsWith('artifact:')) {
      rel = s.substring('artifact:'.length);
    } else if (s.startsWith('./artifacts/')) {
      rel = s.substring('./artifacts/'.length);
    } else if (s.startsWith('/artifacts/')) {
      rel = s.substring('/artifacts/'.length);
    } else if (s.startsWith('artifacts/')) {
      rel = s.substring('artifacts/'.length);
    }
    if (rel == null) return null;

    final qIdx = rel.indexOf('?');
    if (qIdx >= 0) rel = rel.substring(0, qIdx);
    final hIdx = rel.indexOf('#');
    if (hIdx >= 0) rel = rel.substring(0, hIdx);

    var clean = rel.trim().replaceAll('\\', '/');
    while (clean.startsWith('./')) {
      clean = clean.substring(2);
    }
    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }

    var isGlobal = false;
    if (clean.startsWith('@global/')) {
      isGlobal = true;
      clean = clean.substring('@global/'.length);
    } else if (clean.startsWith('global/')) {
      isGlobal = true;
      clean = clean.substring('global/'.length);
    }

    try {
      return (isGlobal: isGlobal, name: AppArtifact.normalizeName(clean));
    } catch (_) {
      return null;
    }
  }

  /// Convenience string representation (`@global/<name>` or `<name>`).
  static String? resolveArtifactName(String rawRef) {
    final ref = resolveArtifactRef(rawRef);
    if (ref == null) return null;
    return ref.isGlobal ? '@global/${ref.name}' : ref.name;
  }

  static String _missingLabel(({bool isGlobal, String name}) ref) =>
      ref.isGlobal ? '@global/${ref.name}' : ref.name;

  static ({String key, bool isGlobal, AppArtifact artifact})? _lookupArtifact(
    ({bool isGlobal, String name}) ref,
    Map<String, AppArtifact> localByName,
    Map<String, AppArtifact> globalByName,
  ) {
    if (ref.isGlobal) {
      final g = globalByName[ref.name];
      if (g == null) return null;
      return (key: '@global/${g.name}', isGlobal: true, artifact: g);
    }
    final local = localByName[ref.name];
    if (local != null) {
      return (key: local.name, isGlobal: false, artifact: local);
    }
    final g = globalByName[ref.name];
    if (g == null) return null;
    return (key: '@global/${g.name}', isGlobal: true, artifact: g);
  }

  static String _resolveCssUrls(
    String css,
    Map<String, AppArtifact> localByName,
    Map<String, AppArtifact> globalByName,
    Set<String> missing,
  ) {
    return css.replaceAllMapped(_cssUrlRe, (m) {
      final raw = m.group(2) ?? m.group(3) ?? '';
      final ref = resolveArtifactRef(raw);
      if (ref == null) return m.group(0)!;
      final hit = _lookupArtifact(ref, localByName, globalByName);
      if (hit == null) {
        missing.add(_missingLabel(ref));
        return m.group(0)!;
      }
      final art = hit.artifact;
      final b64 = art.isBase64
          ? readArtifactBase64Sync(art)
          : base64Encode(utf8.encode(art.content));
      return 'url("data:${art.mimeType};base64,$b64")';
    });
  }

  static String _artifactAsText(AppArtifact art) {
    if (!art.isBase64) return art.content;
    try {
      final bytes = readArtifactBytesSync(art);
      if (bytes == null) return '';
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      return art.content;
    }
  }

  static String _safeJsonLiteral(Object? value) =>
      jsonEncode(value).replaceAll('<', r'\u003c');

  static String _escapeAttr(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _buildRuntimeScript({
    required List<AppArtifact> sortedLocal,
    required List<AppArtifact> sortedIncludedGlobals,
    required Set<String> inlinedKeys,
    required String bundleHash,
  }) {
    Map<String, dynamic> entryFor(String key, AppArtifact a, {bool isGlobal = false}) => {
      'm': a.mimeType,
      'b': a.isBase64,
      'h': a.sha256,
      's': a.sizeBytes,
      if (isGlobal) 'g': true,
      if (!inlinedKeys.contains(key))
        'd': a.isBase64 ? readArtifactBase64Sync(a) : a.content,
      if (inlinedKeys.contains(key)) 'inlined': true,
    };

    final manifest = <String, Map<String, dynamic>>{
      for (final a in sortedLocal) a.name: entryFor(a.name, a),
      for (final g in sortedIncludedGlobals)
        '@global/${g.name}': entryFor('@global/${g.name}', g, isGlobal: true),
    };

    return '''
<script data-noklyr-artifacts>
(function() {
  'use strict';
  var MANIFEST = ${_safeJsonLiteral(manifest)};
  var HASH = ${jsonEncode(bundleHash)};
  var URI_CACHE = {};
  var IMG_CACHE = {};

  function norm(raw) {
    var s = String(raw || '').trim().replace(/\\\\/g, '/');
    if (s.indexOf('artifact://') === 0) s = s.slice(11);
    else if (s.indexOf('artifact:') === 0) s = s.slice(9);
    else if (s.indexOf('./artifacts/') === 0) s = s.slice(12);
    else if (s.indexOf('/artifacts/') === 0) s = s.slice(11);
    else if (s.indexOf('artifacts/') === 0) s = s.slice(10);
    s = s.replace(/^(\\.\\/)+/, '').replace(/^\\/+/, '');
    if (s.indexOf('global/') === 0) s = '@global/' + s.slice(7);
    var q = s.indexOf('?'); if (q >= 0) s = s.slice(0, q);
    var h = s.indexOf('#'); if (h >= 0) s = s.slice(0, h);
    return s;
  }

  function resolveKey(raw) {
    var k = norm(raw);
    if (Object.prototype.hasOwnProperty.call(MANIFEST, k)) return k;
    if (k.indexOf('@global/') !== 0) {
      var gk = '@global/' + k;
      if (Object.prototype.hasOwnProperty.call(MANIFEST, gk)) return gk;
    }
    return k;
  }

  function decodeText(entry) {
    if (!entry || entry.d === undefined || entry.d === null) return null;
    if (!entry.b) return String(entry.d);
    try {
      var bin = atob(String(entry.d));
      var bytes = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      return new TextDecoder('utf-8').decode(bytes);
    } catch (_) { return null; }
  }

  function makeDataUri(key) {
    if (Object.prototype.hasOwnProperty.call(URI_CACHE, key)) return URI_CACHE[key];
    var entry = MANIFEST[key];
    if (!entry || entry.d === undefined || entry.d === null) return null;
    var uri = entry.b
      ? ('data:' + entry.m + ';base64,' + String(entry.d).replace(/\\s+/g, ''))
      : ('data:' + entry.m + ';charset=utf-8,' + encodeURIComponent(String(entry.d)));
    URI_CACHE[key] = uri;
    return uri;
  }

  var api = {
    bundleHash: HASH,
    list: function() { return Object.keys(MANIFEST); },
    has: function(name) { return Object.prototype.hasOwnProperty.call(MANIFEST, resolveKey(name)); },
    meta: function(name) {
      var k = resolveKey(name), e = MANIFEST[k];
      if (!e) return null;
      return { name: k, isGlobal: !!e.g, mimeType: e.m, isBase64: !!e.b, sha256: e.h, sizeBytes: e.s, inlined: !!e.inlined };
    },
    text: function(name) { return decodeText(MANIFEST[resolveKey(name)]); },
    global: function(name) {
      var k = norm(name).replace(/^@global\\//, '');
      return api.text('@global/' + k);
    },
    json: function(name) {
      var t = api.text(name);
      if (t == null) return null;
      try { return JSON.parse(t); } catch (_) { return null; }
    },
    dataUri: function(name) { return makeDataUri(resolveKey(name)); },
    image: function(name) {
      var k = resolveKey(name);
      if (IMG_CACHE[k]) return IMG_CACHE[k];
      var uri = makeDataUri(k);
      if (!uri) return Promise.reject(new Error('Missing artifact: ' + k));
      IMG_CACHE[k] = new Promise(function(resolve, reject) {
        var img = new Image();
        img.onload = function() { resolve(img); };
        img.onerror = function() { reject(new Error('Image decode failed: ' + k)); };
        img.src = uri;
      });
      return IMG_CACHE[k];
    },
    svgElement: function(name) {
      var txt = api.text(name);
      if (!txt) return null;
      try {
        var doc = new DOMParser().parseFromString(txt, 'image/svg+xml');
        var root = doc && doc.documentElement;
        if (!root || root.nodeName.toLowerCase() !== 'svg') return null;
        return document.importNode(root, true);
      } catch (_) { return null; }
    }
  };

  window.NOKLYR_BUNDLE_HASH = HASH;
  window.NOKLYR_ARTIFACTS = MANIFEST;
  window.NoklyrAssets = api;
  if (window.NoklyrGame && !window.NoklyrGame.assets) {
    window.NoklyrGame.assets = api;
  }

  function hydrateNode(el) {
    if (!el || el.nodeType !== 1 || !el.getAttribute) return;
    var sAttr = el.getAttribute('data-noklyr-src') || el.getAttribute('src');
    if (sAttr) {
      var sk = resolveKey(sAttr);
      if (MANIFEST[sk] && (el.hasAttribute('data-noklyr-src') || /^(artifact:|\\.?\\/artifacts\\/|artifacts\\/)/i.test(sAttr))) {
        var uri = makeDataUri(sk);
        if (uri) el.setAttribute('src', uri);
        el.removeAttribute('data-noklyr-src');
      }
    }
    var hAttr = el.getAttribute('data-noklyr-href') || el.getAttribute('href');
    if (hAttr) {
      var hk = resolveKey(hAttr);
      if (MANIFEST[hk] && (el.hasAttribute('data-noklyr-href') || /^(artifact:|\\.?\\/artifacts\\/|artifacts\\/)/i.test(hAttr))) {
        var huri = makeDataUri(hk);
        if (huri) el.setAttribute('href', huri);
        el.removeAttribute('data-noklyr-href');
      }
    }
  }

  function hydrateAll(root) {
    hydrateNode(root);
    if (!root || !root.querySelectorAll) return;
    var list = root.querySelectorAll('[data-noklyr-src],[data-noklyr-href],[src^="artifact:"],[href^="artifact:"],[src^="/artifacts/"],[src^="artifacts/"]');
    for (var i = 0; i < list.length; i++) hydrateNode(list[i]);
  }

  function startHydration() {
    hydrateAll(document);
    if (typeof MutationObserver !== 'undefined' && document.documentElement) {
      new MutationObserver(function(muts) {
        for (var i = 0; i < muts.length; i++) {
          var added = muts[i].addedNodes;
          for (var j = 0; j < added.length; j++) hydrateAll(added[j]);
        }
      }).observe(document.documentElement, { childList: true, subtree: true });
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', startHydration);
  } else {
    startHydration();
  }
})();
</script>''';
  }
}
