import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/ui/features/cockpit/translate/speaker_resolver.dart';

void main() {
  test('confident STT detection wins', () {
    final d = resolveSpeaker(
      codeA: 'fr', codeB: 'en',
      sttLocale: 'en-US', sttConfidence: 2,
      mlKitLang: 'fr', // transcript mis-identified
      lastSpeakerIsA: false,
    );
    expect(d.speakerIsA, isFalse);
    expect(d.reason, 'stt');
  });

  test('unconfident STT falls back to ML Kit', () {
    final d = resolveSpeaker(
      codeA: 'fr', codeB: 'en',
      sttLocale: 'en-US', sttConfidence: 1, mlKitLang: 'fr',
    );
    expect(d.speakerIsA, isTrue);
    expect(d.reason, 'mlkit');
  });

  test('und alternates turns', () {
    expect(resolveSpeaker(codeA: 'fr', codeB: 'en').speakerIsA, isTrue);
    final d = resolveSpeaker(codeA: 'fr', codeB: 'en', lastSpeakerIsA: true);
    expect(d.speakerIsA, isFalse);
    expect(d.reason, 'alternate');
  });

  test('same speaker twice is kept when a detector agrees', () {
    final d = resolveSpeaker(
      codeA: 'fr', codeB: 'en', mlKitLang: 'en', lastSpeakerIsA: false,
    );
    expect(d.speakerIsA, isFalse);
  });

  test('expected next speaker', () {
    expect(expectedNextSpeakerIsA(null), isTrue);
    expect(expectedNextSpeakerIsA(true), isFalse);
  });

  test('dual: garbled forced transcript loses', () {
    // English speech: en-US transcript is clean, fr-FR transcript garbled.
    final c = chooseDualTranscript(
      codeA: 'fr', codeB: 'en',
      textA: 'sot ail sait de crasse y', textB: "so I said it's crazy",
      langProbsA: {'fr': 0.31, 'ht': 0.2}, langProbsB: {'en': 0.97},
    );
    expect(c.speakerIsA, isFalse);
    expect(c.ambiguous, isFalse);
  });

  test('dual: french twice in a row stays french', () {
    final c = chooseDualTranscript(
      codeA: 'fr', codeB: 'en',
      textA: "non j'ai dit c'est fou", textB: 'sefu',
      langProbsA: {'fr': 0.99}, langProbsB: {'ja-latn': 0.4},
    );
    expect(c.speakerIsA, isTrue);
  });

  test('dual: close scores are ambiguous; empty side scores 0', () {
    final c = chooseDualTranscript(
      codeA: 'fr', codeB: 'en', textA: 'taxi', textB: 'taxi',
      langProbsA: {'fr': 0.45, 'en': 0.4}, langProbsB: {'fr': 0.45, 'en': 0.4},
    );
    expect(c.ambiguous, isTrue);
    final e = chooseDualTranscript(
      codeA: 'fr', codeB: 'en', textA: '', textB: 'hello there',
      langProbsA: const {}, langProbsB: {'en': 0.9},
    );
    expect(e.speakerIsA, isFalse);
  });

  test('whisper noise annotations are ignored', () {
    expect(isWhisperNoise('[Music]'), isTrue);
    expect(isWhisperNoise('(applause) ♪'), isTrue);
    expect(isWhisperNoise('...'), isTrue);
    expect(isWhisperNoise('Hello (laughs)'), isFalse);
  });
}
