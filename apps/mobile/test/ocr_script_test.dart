import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/ui/features/cockpit/translate/ocr_script.dart';

void main() {
  test('script per source language', () {
    expect(ocrScriptsFor('Japanese'), ['japanese']);
    expect(ocrScriptsFor('French'), ['latin']);
    expect(ocrScriptsFor('Auto').first, 'latin');
    expect(ocrScriptsFor('Auto'), contains('korean'));
  });

  test('score counts letters/digits incl. CJK', () {
    expect(ocrScore('東京駅 2番線'), 6);
    expect(ocrScore(' - . , '), 0);
    expect(needsMoreScripts('ab'), isTrue);
    expect(needsMoreScripts('Bonjour tout le monde'), isFalse);
  });
}
