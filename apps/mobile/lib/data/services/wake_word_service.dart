import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Result of matching a speech transcript against a configured wake phrase.
class WakeWordMatchResult {
  const WakeWordMatchResult({
    required this.matched,
    this.trailingCommand = '',
    this.normalizedTranscript = '',
  });

  final bool matched;
  final String trailingCommand;
  final String normalizedTranscript;
}

/// Fuzzy wake-phrase matcher supporting French/English accents, punctuation,
/// and minor STT phonetic typos (e.g. "noclyr" / "noklir" -> "noklyr").
class WakeWordMatcher {
  static const Map<String, String> _diacritics = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'ç': 'c',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ñ': 'n',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ø': 'o',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ý': 'y',
    'ÿ': 'y',
  };

  /// Lowercases, folds Latin accents/ligatures, and normalizes separators.
  static String normalize(String input) {
    final buf = StringBuffer();
    for (final rune in input.toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      if (ch == 'œ') {
        buf.write('oe');
      } else if (ch == 'æ') {
        buf.write('ae');
      } else {
        final folded = _diacritics[ch] ?? ch;
        final isAlphaNum =
            (folded.codeUnitAt(0) >= 97 && folded.codeUnitAt(0) <= 122) ||
            (folded.codeUnitAt(0) >= 48 && folded.codeUnitAt(0) <= 57);
        buf.write(isAlphaNum ? folded : ' ');
      }
    }
    return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Classic edit distance used for fuzzy word comparison.
  static int levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    var curr = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        final del = prev[j] + 1;
        final ins = curr[j - 1] + 1;
        final sub = prev[j - 1] + cost;
        var minVal = del < ins ? del : ins;
        if (sub < minVal) minVal = sub;
        curr[j] = minVal;
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[b.length];
  }

  static bool _tokensMatch(String spoken, String target) {
    if (spoken == target) return true;
    final dist = levenshtein(spoken, target);
    if (target.length >= 7) return dist <= 2;
    if (target.length >= 4) return dist <= 1;
    return false;
  }

  /// Matches [phrase] against [transcript] and returns any spoken command
  /// that immediately follows the wake phrase.
  static WakeWordMatchResult match(String transcript, String phrase) {
    final normTranscript = normalize(transcript);
    final normPhrase = normalize(phrase);
    final phraseTokens = normPhrase.split(' ').where((t) => t.isNotEmpty).toList();
    if (phraseTokens.isEmpty || normTranscript.isEmpty) {
      return WakeWordMatchResult(
        matched: false,
        normalizedTranscript: normTranscript,
      );
    }

    final spanPattern = RegExp(r'''[^\s,.;:!?()\[\]"'«»-]+''');
    final wordSpans = <({String token, int endOffset})>[];
    for (final m in spanPattern.allMatches(transcript)) {
      final normWord = normalize(m.group(0) ?? '');
      if (normWord.isEmpty) continue;
      for (final sub in normWord.split(' ').where((t) => t.isNotEmpty)) {
        wordSpans.add((token: sub, endOffset: m.end));
      }
    }

    final k = phraseTokens.length;
    if (wordSpans.length < k) {
      return WakeWordMatchResult(
        matched: false,
        normalizedTranscript: normTranscript,
      );
    }

    for (var i = 0; i <= wordSpans.length - k; i++) {
      var allMatch = true;
      for (var j = 0; j < k; j++) {
        if (!_tokensMatch(wordSpans[i + j].token, phraseTokens[j])) {
          allMatch = false;
          break;
        }
      }
      if (allMatch) {
        final endOffset = wordSpans[i + k - 1].endOffset;
        final rawTrailing = endOffset < transcript.length
            ? transcript.substring(endOffset)
            : '';
        final trailing = rawTrailing
            .replaceFirst(RegExp(r'^[\s,.;:!?-]+'), '')
            .trim();
        return WakeWordMatchResult(
          matched: true,
          trailingCommand: trailing,
          normalizedTranscript: normTranscript,
        );
      }
    }

    return WakeWordMatchResult(
      matched: false,
      normalizedTranscript: normTranscript,
    );
  }
}

/// Configuration & live status of the opt-in Android Wake Word foreground service.
class WakeWordConfig {
  const WakeWordConfig({
    this.enabled = false,
    this.phrase = 'Hey Noklyr',
    this.locale = 'fr-FR',
    this.running = false,
    this.hasMicPermission = false,
  });

  factory WakeWordConfig.fromMap(Map<dynamic, dynamic>? raw) {
    if (raw == null) return const WakeWordConfig();
    final phraseRaw = raw['phrase']?.toString().trim() ?? '';
    return WakeWordConfig(
      enabled: raw['enabled'] == true,
      phrase: phraseRaw.isEmpty ? 'Hey Noklyr' : phraseRaw,
      locale: raw['locale']?.toString() ?? 'fr-FR',
      running: raw['running'] == true,
      hasMicPermission: raw['hasMicPermission'] == true,
    );
  }

  final bool enabled;
  final String phrase;
  final String locale;
  final bool running;
  final bool hasMicPermission;

  WakeWordConfig copyWith({
    bool? enabled,
    String? phrase,
    String? locale,
    bool? running,
    bool? hasMicPermission,
  }) {
    return WakeWordConfig(
      enabled: enabled ?? this.enabled,
      phrase: phrase ?? this.phrase,
      locale: locale ?? this.locale,
      running: running ?? this.running,
      hasMicPermission: hasMicPermission ?? this.hasMicPermission,
    );
  }
}

/// Event emitted when Android launches or wakes Noklyr via Digital Assistant
/// (`ACTION_ASSIST`), `ACTION_VOICE_COMMAND`, or `WakeWordService`.
class AssistTriggerEvent {
  const AssistTriggerEvent({
    required this.source,
    this.command = '',
    this.autoListen = false,
    this.nonce,
  });

  factory AssistTriggerEvent.fromMap(Map<dynamic, dynamic> raw) {
    return AssistTriggerEvent(
      source: raw['source']?.toString() ?? 'assist',
      command: raw['command']?.toString().trim() ?? '',
      autoListen: raw['autoListen'] == true,
      nonce: raw['nonce']?.toString(),
    );
  }

  final String source;
  final String command;
  final bool autoListen;

  /// Identifiant du déclenchement natif : le même événement peut arriver deux
  /// fois (invokeMethod à chaud puis `consumePendingLaunch` au démarrage) et ne
  /// doit être traité qu'une seule fois.
  final String? nonce;

  String get dedupeKey =>
      nonce ?? '$source|$command|$autoListen';
}

/// Dart coordinator for `com.noklyr.app/wake_word`: manages wake phrase config,
/// foreground service toggle, and incoming Android Assistant / Wake triggers.
class WakeWordService extends ChangeNotifier {
  WakeWordService({
    MethodChannel? channel,
    this.invoker,
  }) : _channel = channel ?? const MethodChannel('com.noklyr.app/wake_word');

  final MethodChannel _channel;
  final Future<dynamic> Function(String method, Map<String, dynamic>? args)?
      invoker;

  final ValueNotifier<AssistTriggerEvent?> pendingTrigger = ValueNotifier(null);
  bool _handlerAttached = false;

  Future<dynamic> _call(String method, [Map<String, dynamic>? args]) async {
    final fn = invoker;
    if (fn != null) return fn(method, args);
    return _channel.invokeMethod<dynamic>(method, args);
  }

  void attachChannelHandler() {
    if (_handlerAttached) return;
    _handlerAttached = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onAssistTriggered' && call.arguments is Map) {
        final event =
            AssistTriggerEvent.fromMap(call.arguments as Map<dynamic, dynamic>);
        if (_acceptOnce(event)) {
          pendingTrigger.value = event;
          notifyListeners();
        }
        // The event reached a live Dart handler: release the native pending
        // slot so it cannot be replayed later.
        unawaited(_call('clearPendingLaunch').catchError((_) => null));
      }
      return true;
    });
  }

  /// Consomme l'éventuel lancement assistant en attente côté Android.
  ///
  /// Retourne l'événement pour que l'appelant puisse réagir même si un autre
  /// abonné ([AgentView]) l'a déjà pris entre-temps : au démarrage à froid,
  /// l'événement peut être posé avant que le shell et la vue Agent ne
  /// s'abonnent, et un simple listener ne rattrape jamais une valeur déjà là.
  Future<AssistTriggerEvent?> checkPendingLaunch() async {
    try {
      final raw = await _call('consumePendingLaunch');
      if (raw is Map && raw.isNotEmpty) {
        final event = AssistTriggerEvent.fromMap(raw);
        if (_acceptOnce(event)) {
          pendingTrigger.value = event;
          notifyListeners();
          // Handled: release the native slot (it is no longer cleared on read,
          // so an early reader cannot swallow the launch).
          unawaited(_call('clearPendingLaunch').catchError((_) => null));
          return event;
        }
      }
    } on MissingPluginException {
      // Safe no-op in widget tests / non-Android runtimes.
    } catch (_) {
      // Ignore bridge lookup errors during boot.
    }
    return pendingTrigger.value;
  }

  String? _lastHandledKey;

  /// True the first time an event is seen. The same native trigger can reach us
  /// twice (live invokeMethod + boot-time consume); acting twice would open the
  /// assistant overlay twice.
  bool _acceptOnce(AssistTriggerEvent event) {
    final key = event.dedupeKey;
    if (key == _lastHandledKey) return false;
    _lastHandledKey = key;
    return true;
  }

  AssistTriggerEvent? takePendingTrigger() {
    final ev = pendingTrigger.value;
    if (ev != null) {
      pendingTrigger.value = null;
    }
    return ev;
  }

  Future<WakeWordConfig> getConfig() async {
    try {
      final raw = await _call('getConfig');
      return WakeWordConfig.fromMap(raw as Map<dynamic, dynamic>?);
    } on MissingPluginException {
      return const WakeWordConfig();
    } catch (_) {
      return const WakeWordConfig();
    }
  }

  Future<WakeWordConfig> setEnabled(bool enabled) async {
    try {
      final raw = await _call('setEnabled', {'enabled': enabled});
      final cfg = WakeWordConfig.fromMap(raw as Map<dynamic, dynamic>?);
      notifyListeners();
      return cfg;
    } on MissingPluginException {
      return WakeWordConfig(enabled: enabled);
    }
  }

  Future<WakeWordConfig> setPhrase(String phrase) async {
    final clean = phrase.trim().isEmpty ? 'Hey Noklyr' : phrase.trim();
    try {
      final raw = await _call('setPhrase', {'phrase': clean});
      final cfg = WakeWordConfig.fromMap(raw as Map<dynamic, dynamic>?);
      notifyListeners();
      return cfg;
    } on MissingPluginException {
      return WakeWordConfig(phrase: clean);
    }
  }

  @override
  void dispose() {
    pendingTrigger.dispose();
    super.dispose();
  }
}
