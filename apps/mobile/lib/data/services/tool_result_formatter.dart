import 'dart:convert';

/// Turns a (usually JSON) tool result into compact readable text, without any
/// model call: "key: value" lines, bullet lists, nulls/empties dropped.
/// MCP envelopes ({"content":[{"type":"text","text":"..."}]}) are unwrapped
/// and JSON embedded in strings is parsed too. Non-JSON input is returned as is.
class ToolResultFormatter {
  const ToolResultFormatter._();

  static const _inlineListMax = 500;

  // Per-call options (format() is synchronous, so static state is safe).
  static int _maxString = 300;
  static bool _collapse = true;

  /// [maxString]: longer strings are cut (300 for small local models; remote
  /// models get more). [collapseWhitespace]: newlines in strings -> spaces.
  static String format(
    String raw, {
    int maxString = 300,
    bool collapseWhitespace = true,
  }) {
    _maxString = maxString;
    _collapse = collapseWhitespace;
    final value = _decode(raw.trim());
    if (value == null) return raw;
    final out = StringBuffer();
    _write(_unwrapMcp(value), out, 0, null);
    final s = out.toString().trimRight();
    return s.isEmpty ? raw : s;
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
      final t = _collapse ? v.replaceAll(RegExp(r'\s+'), ' ').trim() : v.trim();
      return t.length > _maxString ? '${t.substring(0, _maxString)}…' : t;
    }
    return '$v';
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
