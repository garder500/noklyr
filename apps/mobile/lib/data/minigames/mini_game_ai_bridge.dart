import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Brightness, Color;

import 'package:flutter/foundation.dart';
import 'package:noklyr/data/minigames/mini_game_artifact_bundler.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';

/// Routing policy for `window.GameAI` calls inside HTML5 mini-games.
enum MiniGameAiPreference {
  autoLocalFirst,
  localOnly,
  remoteOnly;

  String get label => switch (this) {
    MiniGameAiPreference.autoLocalFirst => "Auto (Local d'abord)",
    MiniGameAiPreference.localOnly => 'Local uniquement',
    MiniGameAiPreference.remoteOnly => 'Distant uniquement',
  };
}

typedef MiniGameModelInvoker = Future<String> Function(
  AgentEndpoint endpoint,
  String systemPrompt,
  String userPrompt,
  int maxTokens,
);

/// Local-first AI runtime bridge exposed to HTML5 mini-games via `window.GameAI`
/// (`NoklyrGame.ai`), enforcing per-minute / per-session budgets, timeouts,
/// and graceful offline fallbacks.
class MiniGameAiBridge extends ChangeNotifier {
  MiniGameAiBridge({
    required this.endpointsProvider,
    required this.selectedEndpointProvider,
    MiniGameModelInvoker? invoker,
    this.maxPerMinute = 15,
    this.maxPerSession = 50,
    this.timeout = const Duration(seconds: 15),
    MiniGameAiPreference initialPreference = MiniGameAiPreference.autoLocalFirst,
  })  : _invoker = invoker ?? _defaultInvoker,
        _preference = initialPreference;

  final List<AgentEndpoint> Function() endpointsProvider;
  final AgentEndpoint? Function() selectedEndpointProvider;
  final MiniGameModelInvoker _invoker;
  final int maxPerMinute;
  final int maxPerSession;
  final Duration timeout;

  final List<DateTime> _recentTimestamps = <DateTime>[];
  MiniGameAiPreference _preference;
  bool _isLoading = false;
  int _callsUsedThisSession = 0;
  String? _activeEngineLabel;
  String? _lastError;

  MiniGameAiPreference get preference => _preference;
  bool get isLoading => _isLoading;
  int get callsUsedThisSession => _callsUsedThisSession;
  int get remainingInSession =>
      (maxPerSession - _callsUsedThisSession).clamp(0, maxPerSession);
  String? get activeEngineLabel => _activeEngineLabel;
  String? get lastError => _lastError;

  void setPreference(MiniGameAiPreference next) {
    if (_preference == next) return;
    _preference = next;
    notifyListeners();
  }

  /// Resolves the ordered list of candidate endpoints for preview/diagnostics.
  List<AgentEndpoint> resolveCandidates() {
    final all = endpointsProvider();
    final selected = selectedEndpointProvider();

    final local = all
        .where((e) => e.kind == AgentBackendKind.localOnDevice)
        .toList();
    final remote = all
        .where(
          (e) =>
              e.kind == AgentBackendKind.anthropic ||
              e.kind == AgentBackendKind.openAiCompatible,
        )
        .toList();

    if (selected != null && remote.any((e) => e.id == selected.id)) {
      remote.removeWhere((e) => e.id == selected.id);
      remote.insert(0, selected);
    }
    if (selected != null && local.any((e) => e.id == selected.id)) {
      local.removeWhere((e) => e.id == selected.id);
      local.insert(0, selected);
    }

    return switch (_preference) {
      MiniGameAiPreference.autoLocalFirst => [...local, ...remote],
      MiniGameAiPreference.localOnly => local,
      MiniGameAiPreference.remoteOnly => remote,
    };
  }

  /// Processes a single JS `window.GameAI.ask` or `askJson` payload safely,
  /// never throwing across the WebView bridge.
  Future<Map<String, dynamic>> handleRequest(
    Map<String, dynamic> payload,
  ) async {
    final kind = payload['kind']?.toString() ?? 'ask';
    final prompt = payload['prompt']?.toString().trim() ?? '';
    final system = payload['system']?.toString().trim();
    final rawFallback = payload['fallback'];
    final fallbackStr = rawFallback is String
        ? rawFallback
        : (rawFallback != null ? jsonEncode(rawFallback) : '');
    final maxTokens =
        ((payload['maxTokens'] as num?)?.toInt() ?? 400).clamp(32, 2048);

    Map<String, dynamic> fallbackResult(String errMsg) => {
      'ok': false,
      'engine': 'fallback',
      'text': fallbackStr,
      'data': rawFallback is Map || rawFallback is List ? rawFallback : null,
      'remaining': remainingInSession,
      'error': errMsg,
    };

    if (prompt.isEmpty) {
      return fallbackResult('Empty GameAI prompt.');
    }

    final now = DateTime.now();
    _recentTimestamps.removeWhere(
      (t) => now.difference(t) >= const Duration(minutes: 1),
    );
    if (_callsUsedThisSession >= maxPerSession) {
      _lastError = 'Limite de session atteinte ($maxPerSession appels).';
      notifyListeners();
      return fallbackResult(_lastError!);
    }
    if (_recentTimestamps.length >= maxPerMinute) {
      _lastError =
          'Trop d’appels IA (max $maxPerMinute/min). Réessayez dans un instant.';
      notifyListeners();
      return fallbackResult(_lastError!);
    }

    final candidates = resolveCandidates();
    if (candidates.isEmpty) {
      _lastError = 'Aucun assistant IA compatible configuré.';
      notifyListeners();
      return fallbackResult(_lastError!);
    }

    _callsUsedThisSession++;
    _recentTimestamps.add(now);
    _isLoading = true;
    _lastError = null;
    notifyListeners();

    final effectiveSystem = (system != null && system.isNotEmpty)
        ? system
        : (kind == 'askJson'
            ? 'You are a responsive game AI engine. Reply ONLY with valid compact JSON (no markdown fences).'
            : 'You are a concise game AI engine embedded inside a mobile mini-game. Reply briefly and directly.');

    Object? lastFailure;
    try {
      for (final ep in candidates) {
        final isLocal = ep.kind == AgentBackendKind.localOnDevice;
        final engineTag = isLocal ? 'local' : 'remote';
        try {
          final raw = await _invoker(
            ep,
            effectiveSystem,
            prompt,
            maxTokens,
          ).timeout(timeout);
          final cleaned = raw.trim();
          if (cleaned.isEmpty) {
            throw const FormatException('Empty AI response.');
          }

          dynamic parsedData;
          if (kind == 'askJson') {
            parsedData = _decodeJsonLenient(cleaned);
          }

          _activeEngineLabel = '${ep.label} (${isLocal ? 'Local' : 'Distant'})';
          _lastError = null;
          return {
            'ok': true,
            'engine': engineTag,
            'modelLabel': ep.label,
            'text': cleaned,
            'data': parsedData,
            'remaining': remainingInSession,
          };
        } catch (e) {
          lastFailure = e;
        }
      }

      _lastError = lastFailure?.toString() ?? 'Échec GameAI.';
      return fallbackResult(_lastError!);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  static dynamic _decodeJsonLenient(String raw) {
    final fenced = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(raw);
    final candidate = (fenced?.group(1) ?? raw).trim();
    return jsonDecode(candidate);
  }

  static Future<String> _defaultInvoker(
    AgentEndpoint endpoint,
    String systemPrompt,
    String userPrompt,
    int maxTokens,
  ) async {
    final client = AgentClientService();
    final epWithSystem = endpoint.copyWith(systemPrompt: systemPrompt);
    final msg = AgentMessage(
      id: 'gameai_${DateTime.now().microsecondsSinceEpoch}',
      endpointId: endpoint.id,
      conversationId: 'minigame_ai',
      role: AgentMessageRole.user,
      content: userPrompt,
      createdAt: DateTime.now(),
    );

    final stream = switch (endpoint.kind) {
      AgentBackendKind.localOnDevice =>
        client.streamLocalOnDevice(endpoint: epWithSystem, history: [msg]),
      AgentBackendKind.anthropic =>
        client.streamAnthropic(endpoint: epWithSystem, history: [msg]),
      AgentBackendKind.openAiCompatible =>
        client.streamOpenAiCompatible(endpoint: epWithSystem, history: [msg]),
      AgentBackendKind.remoteGateway => throw UnsupportedError(
          'WebSocket gateway is not supported for in-game GameAI.',
        ),
    };

    final buf = StringBuffer();
    await for (final ev in stream) {
      if (ev is AgentTextDeltaEvent) buf.write(ev.delta);
      if (ev is AgentErrorEvent) throw Exception(ev.message);
    }
    return buf.toString();
  }
}

/// Injects theme CSS tokens, Top Score sync, persistent Config & multi-Match
/// state, and the `window.GameAI` / `window.NoklyrGame` bridges into mini-game
/// HTML before loading in WebView.
class MiniGameBridgeInjector {
  const MiniGameBridgeInjector._();

  static String _safeJsonLiteral(Object? value) =>
      jsonEncode(value).replaceAll('<', '\\u003c');

  static Map<String, dynamic> _decodeObject(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const <String, dynamic>{};
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return const <String, dynamic>{};
  }

  static String inject(
    MiniGame game, {
    required Brightness brightness,
    required MiniGameAiBridge aiBridge,
    MiniGameMatch? activeMatch,
    List<MiniGameMatch> matches = const [],
    List<AppArtifact> artifacts = const [],
    List<AppArtifact> globalArtifacts = const [],
    bool neutralizeSafeAreaInsets = true,
  }) {
    final initialStateObj = _decodeObject(
      activeMatch != null ? activeMatch.stateJson : game.stateJson,
    );
    final configObj = _decodeObject(game.configJson);
    final activeMatchObj = activeMatch?.toBridgeMap();
    final matchesListObj = [
      for (final m in matches) m.toBridgeMap(includeState: false),
    ];
    final isDark = brightness == Brightness.dark;
    final sem = isDark ? NoklyrSemanticColors.dark : NoklyrSemanticColors.light;

    final cssVars = '''
<style data-noklyr-theme>
:root {
  color-scheme: ${isDark ? 'dark' : 'light'};
  --noklyr-bg: ${_hex(isDark ? NoklyrColors.darkBackground : NoklyrColors.lightBackground)};
  --noklyr-surface: ${_hex(isDark ? NoklyrColors.darkSurface : NoklyrColors.lightSurface)};
  --noklyr-surface-elevated: ${_hex(sem.surfaceElevated)};
  --noklyr-border: ${_hex(isDark ? NoklyrColors.darkBorder : NoklyrColors.lightBorder)};
  --noklyr-text: ${_hex(isDark ? NoklyrColors.darkTextPrimary : NoklyrColors.lightTextPrimary)};
  --noklyr-text-muted: ${_hex(isDark ? NoklyrColors.darkTextSecondary : NoklyrColors.lightTextSecondary)};
  --noklyr-accent: ${_hex(sem.accent)};
  --noklyr-success: ${_hex(sem.success)};
  --noklyr-danger: ${_hex(sem.danger)};
}
</style>''';

    final bridgeScript = '''
<script data-noklyr-bridge>
(function() {
  window.NOKLYR_HIGH_SCORE = ${game.highScore};
  window.NOKLYR_INITIAL_STATE = ${_safeJsonLiteral(initialStateObj)};
  window.NOKLYR_GAME_CONFIG = ${_safeJsonLiteral(configObj)};
  window.NOKLYR_ACTIVE_MATCH = ${_safeJsonLiteral(activeMatchObj)};
  window.NOKLYR_MATCHES = ${_safeJsonLiteral(matchesListObj)};
  window.NOKLYR_THEME = ${jsonEncode(isDark ? 'dark' : 'light')};

  const pendingAi = new Map();
  const pendingGame = new Map();
  const loadingListeners = new Set();
  let nextReqId = 1;
  let nextGameReqId = 1;
  let aiBusy = false;

  window.__noklyrAiResolve = function(reqId, result) {
    const resolver = pendingAi.get(String(reqId));
    if (!resolver) return;
    pendingAi.delete(String(reqId));
    try {
      const parsed = typeof result === 'string' ? JSON.parse(result) : result;
      resolver(parsed);
    } catch (_) {
      resolver({ ok: false, engine: 'fallback', text: '', data: null, error: 'Bridge decode failed' });
    }
  };

  window.__noklyrGameResolve = function(reqId, result) {
    const entry = pendingGame.get(String(reqId));
    if (!entry) return;
    pendingGame.delete(String(reqId));
    try {
      const parsed = typeof result === 'string' ? JSON.parse(result) : result;
      if (parsed && parsed.__noklyrError) {
        entry.reject(new Error(String(parsed.__noklyrError)));
      } else {
        entry.resolve(parsed);
      }
    } catch (e) {
      entry.reject(e);
    }
  };

  window.__noklyrSyncConfig = function(cfg) {
    window.NOKLYR_GAME_CONFIG = (cfg && typeof cfg === 'object') ? cfg : {};
    try {
      window.dispatchEvent(new CustomEvent('noklyr:config', { detail: { config: window.NOKLYR_GAME_CONFIG } }));
    } catch (_) {}
  };

  window.__noklyrSyncMatches = function(active, list) {
    window.NOKLYR_ACTIVE_MATCH = (active && typeof active === 'object') ? active : null;
    window.NOKLYR_MATCHES = Array.isArray(list) ? list : [];
    if (window.NOKLYR_ACTIVE_MATCH && window.NOKLYR_ACTIVE_MATCH.state && typeof window.NOKLYR_ACTIVE_MATCH.state === 'object') {
      window.NOKLYR_INITIAL_STATE = window.NOKLYR_ACTIVE_MATCH.state;
    }
    try {
      window.dispatchEvent(new CustomEvent('noklyr:match', {
        detail: { match: window.NOKLYR_ACTIVE_MATCH, matches: window.NOKLYR_MATCHES }
      }));
    } catch (_) {}
  };

  window.__noklyrAiLoading = function(busy) {
    aiBusy = Boolean(busy);
    loadingListeners.forEach((fn) => {
      try { fn(aiBusy); } catch (_) {}
    });
  };

  window.__noklyrSyncHighScore = function(best) {
    window.NOKLYR_HIGH_SCORE = Number(best) || 0;
    try {
      window.dispatchEvent(new CustomEvent('noklyr:highscore', { detail: { highScore: window.NOKLYR_HIGH_SCORE } }));
    } catch (_) {}
  };

  const askInternal = function(kind, prompt, opts) {
    const options = opts || {};
    const reqId = String(nextReqId++);
    return new Promise((resolve) => {
      pendingAi.set(reqId, resolve);
      if (typeof NoklyrGameAiBridge !== 'undefined') {
        NoklyrGameAiBridge.postMessage(JSON.stringify({
          id: reqId,
          kind: kind,
          prompt: String(prompt || ''),
          system: options.system || null,
          fallback: options.fallback !== undefined ? options.fallback : null,
          maxTokens: options.maxTokens || 400
        }));
      } else {
        pendingAi.delete(reqId);
        resolve({
          ok: false,
          engine: 'fallback',
          text: typeof options.fallback === 'string' ? options.fallback : '',
          data: typeof options.fallback === 'object' ? options.fallback : null,
          remaining: 0,
          error: 'GameAI bridge unavailable'
        });
      }
    });
  };

  const callGameAsync = function(action, extra) {
    const reqId = String(nextGameReqId++);
    return new Promise((resolve, reject) => {
      if (typeof NoklyrGameBridge === 'undefined') {
        reject(new Error('NoklyrGameBridge unavailable'));
        return;
      }
      pendingGame.set(reqId, { resolve, reject });
      const payload = Object.assign({ action: action, reqId: reqId }, extra || {});
      NoklyrGameBridge.postMessage(JSON.stringify(payload));
    });
  };

  window.GameAI = {
    ask: (prompt, opts) => askInternal('ask', prompt, opts),
    askJson: (prompt, opts) => askInternal('askJson', prompt, opts),
    isBusy: () => aiBusy,
    status: () => ({
      preference: ${jsonEncode(aiBridge.preference.name)},
      remaining: ${aiBridge.remainingInSession},
      used: ${aiBridge.callsUsedThisSession},
      engine: ${jsonEncode(aiBridge.activeEngineLabel ?? '')}
    }),
    onLoadingChange: (fn) => {
      if (typeof fn === 'function') loadingListeners.add(fn);
      return () => loadingListeners.delete(fn);
    }
  };

  const matchesApi = {
    listSync: () => Array.isArray(window.NOKLYR_MATCHES) ? window.NOKLYR_MATCHES.slice() : [],
    list: () => {
      if (typeof NoklyrGameBridge === 'undefined') return Promise.resolve(matchesApi.listSync());
      return callGameAsync('listMatches');
    },
    current: () => window.NOKLYR_ACTIVE_MATCH || null,
    create: (opts) => {
      const o = (opts && typeof opts === 'object') ? opts : {};
      return callGameAsync('createMatch', {
        name: o.name || 'Partie',
        status: o.status || 'active',
        config: o.config !== undefined ? o.config : undefined,
        state: o.state !== undefined ? o.state : undefined,
        summary: o.summary || '',
        score: o.score || 0
      });
    },
    load: (matchId) => callGameAsync('loadMatch', { matchId: String(matchId || '') }),
    save: (patch) => {
      const p = (patch && typeof patch === 'object') ? patch : {};
      if (window.NOKLYR_ACTIVE_MATCH && p.state && typeof p.state === 'object') {
        window.NOKLYR_INITIAL_STATE = p.state;
      }
      return callGameAsync('saveMatch', {
        matchId: p.id ? String(p.id) : (window.NOKLYR_ACTIVE_MATCH ? window.NOKLYR_ACTIVE_MATCH.id : null),
        name: p.name,
        status: p.status,
        config: p.config,
        state: p.state,
        summary: p.summary,
        score: p.score
      });
    },
    delete: (matchId) => callGameAsync('deleteMatch', { matchId: String(matchId || '') })
  };

  window.NoklyrGame = {
    saveScore: (score) => {
      const n = Number(score) || 0;
      if (typeof NoklyrGameBridge !== 'undefined') {
        NoklyrGameBridge.postMessage(JSON.stringify({ action: 'saveScore', score: n }));
      }
    },
    reportScore: (score) => {
      const n = Number(score) || 0;
      if (typeof NoklyrGameBridge !== 'undefined') {
        NoklyrGameBridge.postMessage(JSON.stringify({ action: 'reportScore', score: n }));
      }
    },
    getHighScore: () => Number(window.NOKLYR_HIGH_SCORE) || 0,
    resetHighScore: () => {
      if (typeof NoklyrGameBridge !== 'undefined') {
        NoklyrGameBridge.postMessage(JSON.stringify({ action: 'resetHighScore' }));
      }
    },
    saveState: (state) => {
      const safe = (state && typeof state === 'object') ? state : {};
      window.NOKLYR_INITIAL_STATE = safe;
      if (typeof NoklyrGameBridge !== 'undefined') {
        NoklyrGameBridge.postMessage(JSON.stringify({ action: 'saveState', state: safe }));
      }
    },
    loadState: () => window.NOKLYR_INITIAL_STATE || {},
    getConfig: () => window.NOKLYR_GAME_CONFIG || {},
    saveConfig: (config) => {
      const safe = (config && typeof config === 'object') ? config : {};
      window.NOKLYR_GAME_CONFIG = safe;
      if (typeof NoklyrGameBridge === 'undefined') return Promise.resolve(safe);
      return callGameAsync('saveConfig', { config: safe });
    },
    getMatch: () => matchesApi.current(),
    listMatches: () => matchesApi.list(),
    createMatch: (opts) => matchesApi.create(opts),
    loadMatch: (id) => matchesApi.load(id),
    saveMatch: (patch) => matchesApi.save(patch),
    deleteMatch: (id) => matchesApi.delete(id),
    matches: matchesApi,
    haptic: () => {
      if (typeof NoklyrGameBridge !== 'undefined') {
        NoklyrGameBridge.postMessage(JSON.stringify({ action: 'haptic' }));
      }
    },
    ai: window.GameAI,
    assets: window.NoklyrAssets || null
  };
})();
</script>''';

    final bundled = MiniGameArtifactBundler.bundle(
      game.htmlCode,
      artifacts,
      globalArtifacts: globalArtifacts,
    );
    final html = neutralizeSafeAreaInsets
        ? _neutralizeWebViewSafeArea(bundled.html)
        : bundled.html;
    final injection = '$cssVars\n$bridgeScript';
    final headMatch =
        RegExp(r'<head\b[^>]*>', caseSensitive: false).firstMatch(html);
    if (headMatch != null) {
      return '${html.substring(0, headMatch.end)}\n$injection\n${html.substring(headMatch.end)}';
    }
    return '$injection\n$html';
  }

  /// Strips `viewport-fit=cover` and replaces CSS `env(safe-area-inset-*)`
  /// calls with `0px` so the host Scaffold/SafeArea handles system bars once.
  static String _neutralizeWebViewSafeArea(String html) {
    var out = html.replaceAllMapped(
      RegExp(
        r'''<meta\b[^>]*name\s*=\s*["']viewport["'][^>]*>''',
        caseSensitive: false,
      ),
      (m) => m
          .group(0)!
          .replaceAll(
            RegExp(r'\s*,\s*viewport-fit\s*=\s*cover\b', caseSensitive: false),
            '',
          )
          .replaceAll(
            RegExp(r'\bviewport-fit\s*=\s*cover\s*,\s*', caseSensitive: false),
            '',
          )
          .replaceAll(
            RegExp(r'\bviewport-fit\s*=\s*cover\b', caseSensitive: false),
            '',
          ),
    );

    final envStart = RegExp(
      r'\benv\(\s*safe-area-inset-(?:top|bottom|left|right)\b',
      caseSensitive: false,
    );
    final buf = StringBuffer();
    var cursor = 0;
    while (cursor < out.length) {
      final m = envStart.firstMatch(out.substring(cursor));
      if (m == null) {
        buf.write(out.substring(cursor));
        break;
      }
      final absStart = cursor + m.start;
      buf.write(out.substring(cursor, absStart));
      final openIdx = out.indexOf('(', absStart);
      var i = openIdx + 1;
      var depth = 1;
      while (i < out.length && depth > 0) {
        final code = out.codeUnitAt(i);
        if (code == 0x28) {
          depth++;
        } else if (code == 0x29) {
          depth--;
        }
        i++;
      }
      if (depth == 0) {
        buf.write('0px');
        cursor = i;
      } else {
        buf.write(out.substring(absStart, openIdx + 1));
        cursor = openIdx + 1;
      }
    }
    return buf.toString();
  }

  static String _hex(Color c) {
    final argb = c.toARGB32();
    final rgb = (argb & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    return '#$rgb';
  }
}
