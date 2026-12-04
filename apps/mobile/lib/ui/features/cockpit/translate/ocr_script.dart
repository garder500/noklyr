// ML Kit OCR script selection for Translate Pro.
//
// ML Kit's Latin recognizer cannot read CJK text; the Japanese / Chinese /
// Korean recognizers also read Latin characters.

/// Scripts to try, in order, for the photo's [sourceLanguage] (English name
/// or 'Auto'). In Auto mode Latin runs first; the CJK passes only run when the
/// Latin pass found little text (see [needsMoreScripts]).
List<String> ocrScriptsFor(String sourceLanguage) =>
    switch (sourceLanguage.trim().toLowerCase()) {
      'japanese' => const ['japanese'],
      'chinese' => const ['chinese'],
      'korean' => const ['korean'],
      'auto' => const ['latin', 'japanese', 'chinese', 'korean'],
      _ => const ['latin'],
    };

/// Readable characters found (letters, digits, CJK), ignoring whitespace and
/// punctuation — used to keep the best pass.
int ocrScore(String text) =>
    RegExp(r'[\p{L}\p{N}]', unicode: true).allMatches(text).length;

/// True when a pass is too weak to stop (likely a non-Latin script).
bool needsMoreScripts(String text) => ocrScore(text) < 12;
