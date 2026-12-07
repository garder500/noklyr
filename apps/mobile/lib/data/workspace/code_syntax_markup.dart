part of 'code_syntax.dart';

List<CodeToken> _tokenizeJson(String text) {
  final out = <CodeToken>[];
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (ch == '"') {
      final end = _quotedEnd(text, i, '"');
      final kind = _keyFollows(text, end, ':')
          ? CodeTokenKind.key
          : CodeTokenKind.string;
      _add(out, i, end, kind);
      i = end;
      continue;
    }
    if (_isDigit(ch) || (ch == '-' && _isDigit(_charAt(text, i + 1)))) {
      final end = _numberEnd(text, i);
      _add(out, i, end, CodeTokenKind.number);
      i = end;
      continue;
    }
    if ('{}[],:'.contains(ch)) {
      _add(out, i, i + 1, CodeTokenKind.punctuation);
    }
    i++;
  }
  return out;
}

List<CodeToken> _tokenizeMarkdown(String text) {
  final out = <CodeToken>[];
  var offset = 0;
  var inFence = false;
  for (final line in text.split('\n')) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('```')) {
      inFence = !inFence;
      offset += line.length + 1;
      continue;
    }
    if (!inFence) {
      final heading = RegExp(r'^#{1,6}\s').firstMatch(trimmed);
      if (heading != null) {
        final start = offset + (line.length - trimmed.length);
        _add(out, start, offset + line.length, CodeTokenKind.keyword);
      } else {
        var i = 0;
        while (i < line.length) {
          if (line[i] == '`') {
            final close = line.indexOf('`', i + 1);
            if (close > i + 1) {
              _add(out, offset + i, offset + close + 1, CodeTokenKind.string);
              i = close + 1;
              continue;
            }
          }
          i++;
        }
      }
    }
    offset += line.length + 1;
  }
  return out;
}

List<CodeToken> _tokenizeHtml(String text) {
  final out = <CodeToken>[];
  var i = 0;
  while (i < text.length) {
    if (text.startsWith('<!--', i)) {
      final close = text.indexOf('-->', i + 4);
      final end = close < 0 ? text.length : close + 3;
      _add(out, i, end, CodeTokenKind.comment);
      i = end;
      continue;
    }
    if (text[i] == '<' &&
        (_isLetter(_charAt(text, i + 1)) || _charAt(text, i + 1) == '/')) {
      _add(out, i, i + 1, CodeTokenKind.punctuation);
      var j = i + 1;
      if (text[j] == '/') {
        _add(out, j, j + 1, CodeTokenKind.punctuation);
        j++;
      }
      final nameStart = j;
      while (j < text.length && _isWordChar(text[j])) {
        j++;
      }
      _add(out, nameStart, j, CodeTokenKind.tag);
      while (j < text.length && text[j] != '>') {
        final ch = text[j];
        if (_isSpace(ch) || ch == '/') {
          j++;
          continue;
        }
        if (ch == '"' || ch == "'") {
          final end = _quotedEnd(text, j, ch);
          _add(out, j, end, CodeTokenKind.string);
          j = end;
          continue;
        }
        final attrStart = j;
        while (j < text.length &&
            !_isSpace(text[j]) &&
            text[j] != '=' &&
            text[j] != '>' &&
            text[j] != '/') {
          j++;
        }
        _add(out, attrStart, j, CodeTokenKind.attribute);
        while (j < text.length && text[j] == '=') {
          _add(out, j, j + 1, CodeTokenKind.punctuation);
          j++;
        }
      }
      if (j < text.length && text[j] == '>') {
        _add(out, j, j + 1, CodeTokenKind.punctuation);
        j++;
      }
      i = j;
      continue;
    }
    i++;
  }
  return out;
}
