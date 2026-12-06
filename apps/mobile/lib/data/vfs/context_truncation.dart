import 'dart:convert';

/// Output of truncating large text or logs before LLM context injection.
class TruncationResult {
  const TruncationResult({
    required this.text,
    required this.truncated,
    this.omittedChars = 0,
    this.omittedBytes = 0,
    this.omittedLines = 0,
  });

  final String text;
  final bool truncated;
  final int omittedChars;
  final int omittedBytes;
  final int omittedLines;
}

/// Shared, deterministic truncation helpers reporting omitted lines & bytes
/// before large tool outputs, logs, SOUL sections, or diffs enter the LLM context.
class ContextTruncation {
  const ContextTruncation._();

  /// Truncates [input] at [maxChars] (preferring a clean newline break within
  /// the final 20% window) and appends an explicit omitted-lines/bytes footer.
  static TruncationResult truncateText(
    String input, {
    required int maxChars,
    String? hint,
  }) {
    if (maxChars <= 0) {
      final omittedBytes = utf8.encode(input).length;
      final omittedLines = input.isEmpty
          ? 0
          : const LineSplitter().convert(input).length;
      final note = hint != null && hint.trim().isNotEmpty ? ' — $hint' : '';
      return TruncationResult(
        text: '... [truncated: $omittedLines lines, $omittedBytes bytes omitted$note]',
        truncated: input.isNotEmpty,
        omittedChars: input.length,
        omittedBytes: omittedBytes,
        omittedLines: omittedLines,
      );
    }
    if (input.length <= maxChars) {
      return TruncationResult(text: input, truncated: false);
    }

    var cut = maxChars;
    final minBreak = (maxChars * 0.8).floor();
    final nl = input.lastIndexOf('\n', maxChars);
    if (nl >= minBreak && nl > 0) {
      cut = nl;
    }

    final head = input.substring(0, cut);
    final remainder = input.substring(cut);
    final omittedChars = remainder.length;
    final omittedBytes = utf8.encode(remainder).length;
    final omittedLines = remainder.isEmpty
        ? 0
        : const LineSplitter().convert(remainder).length;
    final note = hint != null && hint.trim().isNotEmpty ? ' — $hint' : '';
    final suffix =
        '\n... [truncated: $omittedLines lines, $omittedBytes bytes omitted$note]';

    return TruncationResult(
      text: '$head$suffix',
      truncated: true,
      omittedChars: omittedChars,
      omittedBytes: omittedBytes,
      omittedLines: omittedLines,
    );
  }

  /// Truncates a single log/grep line at [maxChars] with an explicit byte count.
  static String truncateSingleLine(String line, {int maxChars = 300}) {
    if (maxChars <= 0 || line.length <= maxChars) return line;
    final remainder = line.substring(maxChars);
    final omittedBytes = utf8.encode(remainder).length;
    return '${line.substring(0, maxChars)}… [+$omittedBytes bytes omitted]';
  }
}
