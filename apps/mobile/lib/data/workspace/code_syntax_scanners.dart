part of 'code_syntax.dart';

void _add(List<CodeToken> out, int start, int end, CodeTokenKind kind) {
  if (end <= start) return;
  if (out.isNotEmpty && start < out.last.end) return;
  out.add(CodeToken(start: start, end: end, kind: kind));
}

List<CodeToken> _tokenizeCode(String text, _SyntaxLanguage language) {
  final out = <CodeToken>[];
  final keywords = _keywordsFor(language) ?? const <String>{};
  final hashComments =
      language == _SyntaxLanguage.yaml ||
      language == _SyntaxLanguage.toml ||
      language == _SyntaxLanguage.python ||
      language == _SyntaxLanguage.shell;
  final slashComments =
      language == _SyntaxLanguage.js ||
      language == _SyntaxLanguage.dart ||
      language == _SyntaxLanguage.rust;
  final blockComments = slashComments || language == _SyntaxLanguage.css;
  final nestedBlocks = language == _SyntaxLanguage.rust;
  final tripleQuotes =
      language == _SyntaxLanguage.python || language == _SyntaxLanguage.dart;
  final backtick = language == _SyntaxLanguage.js;
  final keySeparator = switch (language) {
    _SyntaxLanguage.yaml || _SyntaxLanguage.css => ':',
    _SyntaxLanguage.toml => '=',
    _ => null,
  };
  final yaml = language == _SyntaxLanguage.yaml;

  var i = 0;
  while (i < text.length) {
    final ch = text[i];

    if (hashComments && ch == '#' && _hashStartsComment(text, i, language)) {
      final end = _lineEnd(text, i);
      _add(out, i, end, CodeTokenKind.comment);
      i = end;
      continue;
    }
    if (slashComments && ch == '/' && _charAt(text, i + 1) == '/') {
      final end = _lineEnd(text, i);
      _add(out, i, end, CodeTokenKind.comment);
      i = end;
      continue;
    }
    if (blockComments && ch == '/' && _charAt(text, i + 1) == '*') {
      final end = _blockCommentEnd(text, i, nested: nestedBlocks);
      _add(out, i, end, CodeTokenKind.comment);
      i = end;
      continue;
    }
    if (language == _SyntaxLanguage.css &&
        ch == '#' &&
        _isHex(_charAt(text, i + 1))) {
      var end = i + 1;
      while (end < text.length && _isHex(text[end])) {
        end++;
      }
      _add(out, i, end, CodeTokenKind.number);
      i = end;
      continue;
    }
    if (ch == '"' || ch == "'" || (backtick && ch == '`')) {
      final end = _quotedEnd(
        text,
        i,
        ch,
        triple: tripleQuotes,
        multiline: backtick && ch == '`',
      );
      var kind = CodeTokenKind.string;
      if (keySeparator != null && _keyFollows(text, end, keySeparator)) {
        kind = CodeTokenKind.key;
      }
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
    if (language == _SyntaxLanguage.css &&
        ch == '@' &&
        _isLetter(_charAt(text, i + 1))) {
      var end = i + 1;
      while (end < text.length && _isWordChar(text[end])) {
        end++;
      }
      _add(out, i, end, CodeTokenKind.keyword);
      i = end;
      continue;
    }
    if (_isWordStart(ch)) {
      var end = i + 1;
      while (end < text.length && _isWordChar(text[end])) {
        end++;
      }
      // Les propriétés CSS acceptent les tirets (`font-size`).
      if (language == _SyntaxLanguage.css) {
        while (end < text.length &&
            text[end] == '-' &&
            _isWordStart(_charAt(text, end + 1))) {
          end++;
          while (end < text.length && _isWordChar(text[end])) {
            end++;
          }
        }
      }
      final word = text.substring(i, end);
      var kind = CodeTokenKind.plain;
      if (keywords.contains(word)) {
        kind = CodeTokenKind.keyword;
      } else if (keySeparator != null &&
          _keyFollows(text, end, keySeparator, requireSpaceAfter: yaml)) {
        kind = CodeTokenKind.key;
      }
      if (kind != CodeTokenKind.plain) _add(out, i, end, kind);
      i = end;
      continue;
    }
    if (_punctuation.contains(ch)) {
      _add(out, i, i + 1, CodeTokenKind.punctuation);
      i++;
      continue;
    }
    i++;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Utilitaires de scan
// ---------------------------------------------------------------------------

const String _punctuation = '{}[]()<>:=;,+-*/%&|!?.@';

bool _hashStartsComment(String text, int index, _SyntaxLanguage language) {
  if (language != _SyntaxLanguage.shell) return true;
  if (index == 0) return true;
  final previous = text[index - 1];
  return previous == ' ' || previous == '\t' || previous == '\n';
}

int _lineEnd(String text, int start) {
  final index = text.indexOf('\n', start);
  return index < 0 ? text.length : index;
}

int _blockCommentEnd(String text, int start, {required bool nested}) {
  var depth = 0;
  var i = start;
  while (i < text.length) {
    if (text.startsWith('/*', i) && (nested || depth == 0)) {
      depth++;
      i += 2;
      continue;
    }
    if (text.startsWith('*/', i)) {
      depth--;
      i += 2;
      if (depth <= 0) return i;
      continue;
    }
    i++;
  }
  return text.length;
}

int _quotedEnd(
  String text,
  int start,
  String quote, {
  bool triple = false,
  bool multiline = false,
}) {
  if (triple && text.startsWith('$quote$quote$quote', start)) {
    final close = text.indexOf('$quote$quote$quote', start + 3);
    return close < 0 ? text.length : close + 3;
  }
  var i = start + 1;
  while (i < text.length) {
    final ch = text[i];
    if (ch == '\\') {
      i += 2;
      continue;
    }
    if (ch == quote) return i + 1;
    if (ch == '\n' && !multiline) return i;
    i++;
  }
  return text.length;
}

int _numberEnd(String text, int start) {
  var i = start;
  if (text[i] == '-' || text[i] == '+') i++;
  if (i + 1 < text.length && text[i] == '0' && 'xXbBoO'.contains(text[i + 1])) {
    i += 2;
    while (i < text.length && _isHex(text[i])) {
      i++;
    }
    return i;
  }
  while (i < text.length && (_isDigit(text[i]) || text[i] == '_')) {
    i++;
  }
  if (i + 1 < text.length && text[i] == '.' && _isDigit(text[i + 1])) {
    i++;
    while (i < text.length && (_isDigit(text[i]) || text[i] == '_')) {
      i++;
    }
  }
  if (i < text.length && (text[i] == 'e' || text[i] == 'E')) {
    var j = i + 1;
    if (j < text.length && (text[j] == '+' || text[j] == '-')) j++;
    if (j < text.length && _isDigit(text[j])) {
      i = j;
      while (i < text.length && _isDigit(text[i])) {
        i++;
      }
    }
  }
  return i;
}

bool _keyFollows(
  String text,
  int end,
  String separator, {
  bool requireSpaceAfter = false,
}) {
  var i = end;
  while (i < text.length && (text[i] == ' ' || text[i] == '\t')) {
    i++;
  }
  if (i >= text.length || text[i] != separator) return false;
  if (!requireSpaceAfter) return true;
  final next = _charAt(text, i + 1);
  return next.isEmpty ||
      next == ' ' ||
      next == '\t' ||
      next == '\n' ||
      next == '\r';
}

String _charAt(String text, int index) =>
    index >= 0 && index < text.length ? text[index] : '';

bool _isSpace(String ch) => ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r';

bool _isDigit(String ch) {
  if (ch.isEmpty) return false;
  final unit = ch.codeUnitAt(0);
  return unit >= 0x30 && unit <= 0x39;
}

bool _isHex(String ch) {
  if (ch.isEmpty) return false;
  final unit = ch.codeUnitAt(0);
  return _isDigit(ch) ||
      (unit >= 0x41 && unit <= 0x46) ||
      (unit >= 0x61 && unit <= 0x66);
}

bool _isLetter(String ch) {
  if (ch.isEmpty) return false;
  final unit = ch.codeUnitAt(0);
  return (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);
}

bool _isWordStart(String ch) => _isLetter(ch) || ch == '_' || ch == r'$';

bool _isWordChar(String ch) => _isWordStart(ch) || _isDigit(ch);
