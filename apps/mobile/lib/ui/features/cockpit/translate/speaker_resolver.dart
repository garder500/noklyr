/// Decides which side (A or B) spoke in the auto conversation mode.
///
/// Order of trust:
/// 1. the language detected by the speech recognizer itself (Android 14+),
///    when it is at least "confident" and matches one of the two sides;
/// 2. ML Kit language identification of the transcript;
/// 3. turn alternation (the side that did not speak last).
class SpeakerDecision {
  const SpeakerDecision(this.speakerIsA, this.reason);

  final bool speakerIsA;

  /// 'stt' | 'mlkit' | 'alternate' (shown in debug logs / UI hints).
  final String reason;
}

/// Android LANGUAGE_DETECTION_CONFIDENCE_LEVEL_CONFIDENT.
const int kSttConfidentLevel = 2;

/// [codeA]/[codeB] are ISO 639-1 codes ("fr", "en"); [sttLocale] is a BCP-47
/// tag ("en-US") or null; [mlKitLang] is ML Kit's code ("en", "und", ...).
SpeakerDecision resolveSpeaker({
  required String codeA,
  required String codeB,
  String? sttLocale,
  int sttConfidence = -1,
  String mlKitLang = 'und',
  bool? lastSpeakerIsA,
}) {
  final a = codeA.toLowerCase();
  final b = codeB.toLowerCase();

  final stt = _lang(sttLocale);
  if (stt != null && sttConfidence >= kSttConfidentLevel && a != b) {
    if (stt == a) return const SpeakerDecision(true, 'stt');
    if (stt == b) return const SpeakerDecision(false, 'stt');
  }

  final ml = _lang(mlKitLang);
  if (ml != null && a != b) {
    if (ml == a) return const SpeakerDecision(true, 'mlkit');
    if (ml == b) return const SpeakerDecision(false, 'mlkit');
  }

  return SpeakerDecision(
    lastSpeakerIsA == null ? true : !lastSpeakerIsA,
    'alternate',
  );
}

/// Outcome of comparing the two transcriptions of the same audio.
class DualChoice {
  const DualChoice({
    required this.speakerIsA,
    required this.scoreA,
    required this.scoreB,
  });

  final bool speakerIsA;
  final double scoreA;
  final double scoreB;

  /// Too close to call: ask an LLM judge (or fall back to turn order).
  bool get ambiguous => (scoreA - scoreB).abs() < 0.15;
}

/// Picks the transcript that is most convincingly in its own language:
/// transcript A (recognized as locale A) should be identified as language A,
/// transcript B as language B. A garbled transcript (English speech forced
/// into French: "sefu") scores low for its own language.
DualChoice chooseDualTranscript({
  required String codeA,
  required String codeB,
  required String textA,
  required String textB,
  required Map<String, double> langProbsA,
  required Map<String, double> langProbsB,
  double recognizerConfA = -1,
  double recognizerConfB = -1,
}) {
  double score(String text, Map<String, double> probs, String code, double rc) {
    if (text.trim().isEmpty) return 0;
    var p = 0.0;
    probs.forEach((k, v) {
      if (k.split(RegExp('[-_]')).first == code) p += v;
    });
    // Recognizer confidence (when the service provides it) is a weaker hint.
    return rc >= 0 ? 0.8 * p + 0.2 * rc : p;
  }

  final a = score(textA, langProbsA, codeA.toLowerCase(), recognizerConfA);
  final b = score(textB, langProbsB, codeB.toLowerCase(), recognizerConfB);
  return DualChoice(speakerIsA: a >= b, scoreA: a, scoreB: b);
}

/// The side expected to speak next (used to pick the listening locale).
bool expectedNextSpeakerIsA(bool? lastSpeakerIsA) =>
    lastSpeakerIsA == null ? true : !lastSpeakerIsA;

String? _lang(String? tag) {
  if (tag == null) return null;
  final t = tag.trim().toLowerCase();
  if (t.isEmpty || t == 'und') return null;
  return t.split(RegExp('[-_]')).first;
}

/// Whisper's non-speech annotations: "[Music]", "(applause)", "♪ ♪", "...".
bool isWhisperNoise(String text) {
  final t = text.trim();
  if (t.isEmpty) return true;
  final stripped = t
      .replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)|\*[^*]*\*'), '')
      .replaceAll(RegExp(r'[\s♪.…,!?-]'), '');
  return stripped.isEmpty;
}
