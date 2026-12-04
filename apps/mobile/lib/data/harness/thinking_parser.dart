/// Streaming parser separating `<think>...</think>` and `<thought>...</thought>`
/// reasoning blocks from visible answer text even when tags span chunk boundaries.
class ThinkTagStreamParser {
  ThinkTagStreamParser();

  static const _openTags = ['<think>', '<thought>'];
  static const _closeTags = ['</think>', '</thought>'];

  bool _insideThinking = false;
  String _carry = '';
  final StringBuffer _thinkingBuf = StringBuffer();

  String get accumulatedThinking => _thinkingBuf.toString();

  /// Consumes a chunk and returns zero or more `(isThinking, delta)` segments.
  List<({bool isThinking, String text})> addChunk(String chunk) {
    if (chunk.isEmpty) return const [];
    var buf = '$_carry$chunk';
    _carry = '';
    final out = <({bool isThinking, String text})>[];

    while (buf.isNotEmpty) {
      if (_insideThinking) {
        final (idx, tagLen) = _findFirstTag(buf, _closeTags);
        if (idx >= 0) {
          if (idx > 0) {
            final part = buf.substring(0, idx);
            _thinkingBuf.write(part);
            out.add((isThinking: true, text: part));
          }
          buf = buf.substring(idx + tagLen);
          _insideThinking = false;
          continue;
        }
        final tailHold = _trailingPartialTagLength(buf, _closeTags);
        final emitEnd = buf.length - tailHold;
        if (emitEnd > 0) {
          final part = buf.substring(0, emitEnd);
          _thinkingBuf.write(part);
          out.add((isThinking: true, text: part));
        }
        _carry = buf.substring(emitEnd);
        break;
      } else {
        final (idx, tagLen) = _findFirstTag(buf, _openTags);
        if (idx >= 0) {
          if (idx > 0) {
            out.add((isThinking: false, text: buf.substring(0, idx)));
          }
          buf = buf.substring(idx + tagLen);
          _insideThinking = true;
          continue;
        }
        final tailHold = _trailingPartialTagLength(buf, _openTags);
        final emitEnd = buf.length - tailHold;
        if (emitEnd > 0) {
          out.add((isThinking: false, text: buf.substring(0, emitEnd)));
        }
        _carry = buf.substring(emitEnd);
        break;
      }
    }
    return out;
  }

  /// Flushes any buffered trailing prefix at the end of a stream.
  List<({bool isThinking, String text})> flush() {
    if (_carry.isEmpty) return const [];
    final rem = _carry;
    _carry = '';
    if (_insideThinking) {
      _thinkingBuf.write(rem);
    }
    return [(isThinking: _insideThinking, text: rem)];
  }

  static (int index, int length) _findFirstTag(String s, List<String> tags) {
    final lower = s.toLowerCase();
    var bestIdx = -1;
    var bestLen = 0;
    for (final tag in tags) {
      final idx = lower.indexOf(tag);
      if (idx != -1 && (bestIdx == -1 || idx < bestIdx)) {
        bestIdx = idx;
        bestLen = tag.length;
      }
    }
    return (bestIdx, bestLen);
  }

  static int _trailingPartialTagLength(String s, List<String> tags) {
    final lower = s.toLowerCase();
    var maxHold = 0;
    for (final tag in tags) {
      final maxPrefix = tag.length - 1;
      final start = (lower.length - maxPrefix).clamp(0, lower.length);
      for (var i = start; i < lower.length; i++) {
        final suffix = lower.substring(i);
        if (tag.startsWith(suffix) && suffix.length > maxHold) {
          maxHold = suffix.length;
        }
      }
    }
    return maxHold;
  }
}
