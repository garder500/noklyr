/// Validation and mobile-first HTML repair summary for generated mini-games
/// and mini-apps.
class MiniGameValidationReport {
  const MiniGameValidationReport({
    required this.valid,
    required this.missingItems,
    required this.warnings,
    required this.repairedHtml,
  });

  final bool valid;
  final List<String> missingItems;
  final List<String> warnings;
  final String repairedHtml;
}

/// Validates AI-generated HTML5 mini-games/apps for mobile responsiveness,
/// offline self-containment, and guaranteed persistent Top Score wiring.
class MiniGameValidator {
  const MiniGameValidator._();

  static const _viewportTag =
      '<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">';

  static const _mobileStyleBlock = '''
<style data-noklyr-mobile>
  *, *::before, *::after { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  html, body {
    margin: 0;
    min-height: 100dvh;
    width: 100%;
    touch-action: manipulation;
    user-select: none;
    -webkit-user-select: none;
    overscroll-behavior: contain;
  }
</style>''';

  /// Extracts a clean HTML5 document from raw LLM text or fenced code blocks.
  static String? extractHtml(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final fenced = RegExp(
      r'```(?:html)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(trimmed);
    var candidate = (fenced?.group(1) ?? trimmed).trim();

    final lower = candidate.toLowerCase();
    final docStart = lower.indexOf('<!doctype');
    final htmlStart = lower.indexOf('<html');
    final startIdx = switch ((docStart, htmlStart)) {
      (>= 0, >= 0) => docStart < htmlStart ? docStart : htmlStart,
      (>= 0, _) => docStart,
      (_, >= 0) => htmlStart,
      _ => -1,
    };
    if (startIdx == -1) return null;

    candidate = candidate.substring(startIdx).trim();
    return candidate.toLowerCase().contains('<html') ||
            candidate.toLowerCase().contains('<!doctype')
        ? candidate
        : null;
  }

  /// Audits [rawHtml], repairs missing mobile viewport/touch CSS automatically,
  /// flags external CDN dependencies, and requires persistent `saveScore(`
  /// wiring when [category] == `'game'`.
  static MiniGameValidationReport validateAndRepair(
    String rawHtml, {
    required String category,
  }) {
    var html = rawHtml.trim();
    final missingItems = <String>[];
    final warnings = <String>[];

    if (!RegExp(r'<meta[^>]+name=["\x27]viewport["\x27]', caseSensitive: false)
        .hasMatch(html)) {
      html = _injectIntoHead(html, _viewportTag);
    }

    if (!html.contains('data-noklyr-mobile') &&
        (!html.toLowerCase().contains('100dvh') ||
            !html.toLowerCase().contains('touch-action'))) {
      html = _injectIntoHead(html, _mobileStyleBlock);
    }

    if (RegExp(
      r'<(?:script|link)\b[^>]+\b(?:src|href)\s*=\s*["\x27]https?://',
      caseSensitive: false,
    ).hasMatch(html)) {
      warnings.add('external_cdn_dependency');
    }

    final hasPersistenceOrMulti =
        html.contains('saveScore(') ||
        html.contains('saveState(') ||
        html.contains('saveMatch(') ||
        html.contains('createMatch(') ||
        html.contains('matches.') ||
        html.contains('matches?.') ||
        html.contains('saveConfig(') ||
        html.contains('NoklyrMultiplayer');
    if (category != 'app' && !hasPersistenceOrMulti) {
      missingItems.add('top_score_persistence');
    }

    return MiniGameValidationReport(
      valid: missingItems.isEmpty,
      missingItems: missingItems,
      warnings: warnings,
      repairedHtml: html,
    );
  }

  static String _injectIntoHead(String html, String snippet) {
    final headOpen = RegExp(r'<head\b[^>]*>', caseSensitive: false)
        .firstMatch(html);
    if (headOpen != null) {
      return '${html.substring(0, headOpen.end)}\n$snippet'
          '${html.substring(headOpen.end)}';
    }
    final htmlOpen = RegExp(r'<html\b[^>]*>', caseSensitive: false)
        .firstMatch(html);
    if (htmlOpen != null) {
      return '${html.substring(0, htmlOpen.end)}\n<head>\n$snippet\n</head>'
          '${html.substring(htmlOpen.end)}';
    }
    return '<head>\n$snippet\n</head>\n$html';
  }
}
