import 'dart:convert';

/// Turns a (usually JSON) tool result into compact readable text, without any
/// model call: "key: value" lines, bullet lists, nulls/empties dropped.
/// MCP envelopes ({"content":[{"type":"text","text":"..."}]}) are unwrapped
/// and JSON embedded in strings is parsed too. Non-JSON input is returned as is.
class ToolResultFormatter {
  const ToolResultFormatter._();

  static const _inlineListMax = 500;
  static final _ansiCsi = RegExp(r'\x1B\[[0-9;?]*[ -/]*[@-~]');
  static final _ansiOsc = RegExp(r'\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)');
  static final _trailingSpace = RegExp(r'[ \t]+$');

  // Per-call options (format() is synchronous, so static state is safe).
  static int _maxString = 300;
  static bool _collapse = true;
  static bool _cleanText = false;

  /// Strips ANSI escapes, resolves `\r` progress bar overwrites, trims
  /// trailing spaces, collapses excessive blank lines, and deduplicates `>= 3`
  /// consecutive identical non-empty lines into `<line> (×N)`.
  static String cleanPlainText(String raw) {
    if (raw.isEmpty) return raw;
    var text = raw.replaceAll(_ansiOsc, '').replaceAll(_ansiCsi, '');
    text = text.replaceAll('\r\n', '\n');

    final lines = text.split('\n');
    final out = <String>[];
    String? prevLine;
    var repeatCount = 0;
    var blankRun = 0;

    void flushRepeat() {
      if (prevLine == null) return;
      if (repeatCount >= 3) {
        out.add('$prevLine (×$repeatCount)');
      } else {
        for (var i = 0; i < repeatCount; i++) {
          out.add(prevLine!);
        }
      }
      prevLine = null;
      repeatCount = 0;
    }

    for (final rawLine in lines) {
      var line = rawLine;
      if (line.contains('\r')) {
        line = line.split('\r').last;
      }
      line = line.replaceFirst(_trailingSpace, '');

      if (line.isEmpty) {
        flushRepeat();
        if (blankRun < 1) {
          out.add('');
        }
        blankRun++;
        continue;
      }

      blankRun = 0;
      if (line == prevLine) {
        repeatCount++;
      } else {
        flushRepeat();
        prevLine = line;
        repeatCount = 1;
      }
    }
    flushRepeat();

    return out.join('\n');
  }

  /// Preserves 60% head + 40% tail when [text] exceeds [maxChars], snapping
  /// near line boundaries when possible so trailing error lines stay visible.
  static String headTailTruncate(String text, int maxChars) {
    if (maxChars <= 0 || text.length <= maxChars) return text;
    if (maxChars < 120) return text.substring(0, maxChars);

    final usable = (maxChars - 96).clamp(40, maxChars);
    var headEnd = (usable * 0.6).floor();
    final minHead = (headEnd * 0.5).floor();
    final headNl = text.lastIndexOf('\n', headEnd);
    if (headNl > minHead && headEnd - headNl <= 160) {
      headEnd = headNl;
    }

    var tailStart = text.length - (usable - headEnd);
    final tailLen = text.length - tailStart;
    final maxTailNl = tailStart + 160;
    final tailNl = text.indexOf('\n', tailStart);
    if (tailNl != -1 &&
        tailNl < maxTailNl &&
        text.length - tailNl >= (tailLen * 0.5).floor()) {
      tailStart = tailNl + 1;
    }

    final omitted = tailStart - headEnd;
    if (omitted <= 0) return text;
    final approxTokens = (omitted / 3.5).round();
    return '${text.substring(0, headEnd)}\n'
        '... [truncated $omitted chars (~$approxTokens tok); head+tail preserved] ...\n'
        '${text.substring(tailStart)}';
  }

  /// [maxString]: longer strings are cut (300 for small local models; remote
  /// models get more). [collapseWhitespace]: newlines in strings -> spaces.
  static String format(
    String raw, {
    int maxString = 300,
    bool collapseWhitespace = true,
    int? maxChars,
    bool cleanText = false,
  }) {
    _maxString = maxString;
    _collapse = collapseWhitespace;
    _cleanText = cleanText;
    final value = _decode(raw.trim());
    if (value == null) {
      final base = cleanText ? cleanPlainText(raw) : raw;
      return maxChars != null ? headTailTruncate(base, maxChars) : base;
    }
    final out = StringBuffer();
    _write(_unwrapMcp(value), out, 0, null);
    final s = out.toString().trimRight();
    final formatted = s.isEmpty
        ? (cleanText ? cleanPlainText(raw) : raw)
        : s;
    return maxChars != null ? headTailTruncate(formatted, maxChars) : formatted;
  }

  static Object? _decode(String s) {
    if (s.isEmpty || !(s.startsWith('{') || s.startsWith('['))) return null;
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  /// MCP tools/call result -> its content (texts joined / parsed).
  static Object? _unwrapMcp(Object? v) {
    if (v is Map && v['content'] is List) {
      final parts = (v['content'] as List)
          .whereType<Map>()
          .where((c) => c['type'] == 'text' && c['text'] is String)
          .map((c) => c['text'] as String)
          .toList();
      if (parts.isNotEmpty) {
        final decoded = parts.map((p) => _decode(p.trim()) ?? p).toList();
        final inner = decoded.length == 1 ? decoded.first : decoded;
        return v['isError'] == true ? {'error': inner} : inner;
      }
    }
    return v;
  }

  /// Only nulls are dropped: an empty list / map / string is information
  /// ("0 nodes") and must stay visible, or the model invents a value.
  static bool _isEmpty(Object? v) => v == null;

  static bool _isScalar(Object? v) =>
      (v is! Map && v is! List) ||
      (v is List && v.isEmpty) ||
      (v is Map && v.isEmpty);

  static String _scalar(Object? v) {
    if (v is List && v.isEmpty) return '[] (empty, 0 items)';
    if (v is Map && v.isEmpty) return '{} (empty)';
    if (v is String && v.trim().isEmpty) return '(empty string)';
    if (v is String) {
      var t = _collapse ? v.replaceAll(RegExp(r'\s+'), ' ').trim() : v.trim();
      if (_cleanText && !_collapse) {
        t = cleanPlainText(t);
      }
      return t.length > _maxString ? '${t.substring(0, _maxString)}…' : t;
    }
    return '$v';
  }

  static List<String>? _tabularColumns(List items) {
    if (items.length < 4) return null;
    final cols = <String>[];
    final seen = <String>{};
    for (final item in items) {
      if (item is! Map) return null;
      for (final entry in item.entries) {
        final v = entry.value;
        if (_isEmpty(v)) continue;
        if (!_isScalar(v)) return null;
        if (v is String && v.contains('\n')) return null;
        final cell = _scalar(v);
        if (cell.length > 120) return null;
        final k = '${entry.key}';
        if (seen.add(k)) {
          cols.add(k);
          if (cols.length > 10) return null;
        }
      }
    }
    return cols.length >= 2 ? cols : null;
  }

  static void _write(Object? v, StringBuffer out, int depth, String? key) {
    final pad = '  ' * depth;
    final label = key == null ? '' : '$key: ';
    if (v is String) {
      final nested = _decode(v.trim());
      if (nested != null) return _write(nested, out, depth, key);
    }
    if (_isScalar(v)) {
      out.writeln('$pad$label${_scalar(v)}');
      return;
    }
    if (v is List) {
      final items = v.where((e) => !_isEmpty(e)).toList();
      if (items.every(_isScalar) && items.length <= _inlineListMax) {
        out.writeln('$pad$label${items.map(_scalar).join(', ')}');
        return;
      }
      final cols = _tabularColumns(items);
      if (cols != null) {
        out.writeln(
          '$pad${key ?? 'items'} (${items.length}) [${cols.join(' | ')}]:',
        );
        final rowPad = '$pad  ';
        for (final row in items.cast<Map>()) {
          final cells = [
            for (final c in cols)
              _isEmpty(row[c]) ? '-' : _scalar(row[c]).replaceAll('|', '¦'),
          ];
          out.writeln('$rowPad${cells.join(' | ')}');
        }
        return;
      }
      if (key != null) out.writeln('$pad$key (${items.length}):');
      final d = key == null ? depth : depth + 1;
      for (final e in items) {
        if (e is Map && _flat(e)) {
          out.writeln('${'  ' * d}- ${_inline(e)}');
        } else if (_isScalar(e)) {
          out.writeln('${'  ' * d}- ${_scalar(e)}');
        } else {
          out.writeln('${'  ' * d}-');
          _write(e, out, d + 1, null);
        }
      }
      return;
    }
    if (v is Map) {
      final entries = v.entries.where((e) => !_isEmpty(e.value)).toList();
      if (key != null) {
        if (_flat(v)) {
          out.writeln('$pad$key: ${_inline(v)}');
          return;
        }
        out.writeln('$pad$key:');
      }
      final d = key == null ? depth : depth + 1;
      for (final e in entries) {
        _write(e.value, out, d, '${e.key}');
      }
    }
  }

  /// A small map of scalars that fits on one line.
  static bool _flat(Map m) {
    final vals = m.values.where((x) => !_isEmpty(x)).toList();
    return vals.length <= 6 &&
        vals.every((x) => _isScalar(x) && _scalar(x).length <= 60);
  }

  static String _inline(Map m) => m.entries
      .where((e) => !_isEmpty(e.value))
      .map((e) => '${e.key}=${_scalar(e.value)}')
      .join(', ');
}
