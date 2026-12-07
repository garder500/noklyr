import 'dart:convert';

/// Langage détecté pour un fichier du VFS.
enum CodeLanguage { json, yaml, toml, markdown, html, css, js, plain }

/// Profil de sauvegarde d'un chemin : les artefacts et minigames sont
/// recompressés au `Save` (JSON compact, CSS/JS/HTML minifiés).
class CodeSaveProfiles {
  const CodeSaveProfiles._({required this.compact});

  /// `true` quand le fichier est un artefact livré (compressé au save).
  final bool compact;

  static final RegExp _distPath = RegExp(r'/projects/[^/]+/dist/');
  static final RegExp _minified = RegExp(r'\.min\.[^/]+$');

  static CodeSaveProfiles of(String path) {
    final lower = path.toLowerCase();
    final compact = lower.contains('/minigames/') ||
        lower.contains('/artifacts/') ||
        _distPath.hasMatch(lower) ||
        lower.endsWith('.lock') ||
        _minified.hasMatch(lower);
    return CodeSaveProfiles._(compact: compact);
  }
}

const int _maxLineLength = 200;
const int _maxLintFindings = 240;

/// Diagnostique une anomalie de formatage (ligne 1-indexée).
class LintFinding {
  const LintFinding({
    required this.line,
    required this.code,
    required this.message,
    this.isError = false,
  });

  final int line;
  final String code;
  final String message;
  final bool isError;
}

/// Résultat d'un lint : liste plafonnée de diagnostics.
class LintReport {
  const LintReport({required this.findings});

  final List<LintFinding> findings;

  bool get hasErrors => findings.any((f) => f.isError);

  int get errorCount => findings.where((f) => f.isError).length;

  int get warningCount => findings.length - errorCount;
}

/// Extension d'abord, contenu ensuite (sniffing prudent).
CodeLanguage detectLanguage(String path, String content) {
  final ext = _extension(path);
  switch (ext) {
    case 'json':
    case 'jsonc':
    case 'geojson':
      return CodeLanguage.json;
    case 'yaml':
    case 'yml':
      return CodeLanguage.yaml;
    case 'toml':
      return CodeLanguage.toml;
    case 'md':
    case 'markdown':
    case 'mdx':
      return CodeLanguage.markdown;
    case 'html':
    case 'htm':
    case 'xhtml':
    case 'svg':
      return CodeLanguage.html;
    case 'css':
      return CodeLanguage.css;
    case 'js':
    case 'mjs':
    case 'cjs':
    case 'jsx':
      return CodeLanguage.js;
  }
  return _sniffLanguage(content);
}

/// Analyse un contenu sans jamais lever d'exception.
LintReport lint({required String path, required String content}) {
  final language = detectLanguage(path, content);
  final findings = <LintFinding>[];
  final lines = content.split('\n');
  var crlfReported = false;

  for (var i = 0; i < lines.length && findings.length < _maxLintFindings; i++) {
    final raw = lines[i];
    final lineNo = i + 1;
    if (raw.endsWith('\r') && !crlfReported) {
      findings.add(
        LintFinding(
          line: lineNo,
          code: 'crlf',
          message: 'Fins de ligne CRLF (attendu : LF).',
        ),
      );
      crlfReported = true;
    }
    final line = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    if (RegExp(r'[ \t]+$').hasMatch(line)) {
      findings.add(
        LintFinding(
          line: lineNo,
          code: 'trailing-space',
          message: 'Espaces de fin de ligne.',
        ),
      );
    }
    if (_isStructured(language) && line.contains('\t')) {
      findings.add(
        LintFinding(
          line: lineNo,
          code: 'tab',
          message: 'Tabulation dans un format structuré.',
        ),
      );
    }
    if (line.length > _maxLineLength) {
      findings.add(
        LintFinding(
          line: lineNo,
          code: 'long-line',
          message: 'Ligne de ${line.length} caractères '
              '(maximum conseillé : $_maxLineLength).',
        ),
      );
    }
  }

  if (language == CodeLanguage.markdown) {
    final fence = _lastUnclosedFence(lines);
    if (fence != null) {
      findings.add(
        LintFinding(
          line: fence,
          code: 'md-fence',
          message: 'Bloc de code Markdown non fermé (```).',
          isError: true,
        ),
      );
    }
  }

  if (language == CodeLanguage.json) {
    try {
      jsonDecode(content);
    } on FormatException catch (error) {
      final offset = (error.offset ?? 0).clamp(0, content.length).toInt();
      findings.add(
        LintFinding(
          line: content.substring(0, offset).split('\n').length,
          code: 'json-invalid',
          message: 'JSON invalide : ${error.message}',
          isError: true,
        ),
      );
    }
  }

  return LintReport(findings: List<LintFinding>.unmodifiable(findings));
}

/// Formate l'AFFICHAGE (jamais le disque). Entrée invalide ⇒ inchangée.
String format({required String path, required String content}) {
  switch (detectLanguage(path, content)) {
    case CodeLanguage.json:
      return _formatJson(content) ?? content;
    case CodeLanguage.markdown:
      return _formatMarkdown(content) ?? content;
    case CodeLanguage.yaml:
    case CodeLanguage.toml:
      return _formatKeyValue(content);
    case CodeLanguage.css:
      return _reindentBraces(content, css: true) ?? content;
    case CodeLanguage.js:
      return _reindentBraces(content, css: false) ?? content;
    case CodeLanguage.html:
      return _reindentHtml(content) ?? content;
    case CodeLanguage.plain:
      return content;
  }
}

/// Normalisation écrite sur disque : LF, pas d'espaces de fin, un seul saut
/// de ligne final, tabs → 2 espaces dans les formats structurés, puis
/// recompression si [CodeSaveProfiles.of] marque le chemin comme compact.
String normalizeForSave({required String path, required String content}) {
  final language = detectLanguage(path, content);
  var text = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (_isStructured(language)) text = text.replaceAll('\t', '  ');
  final lines = [for (final line in text.split('\n')) line.trimRight()];
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  if (lines.isEmpty) return '';
  final normalized = '${lines.join('\n')}\n';
  if (!CodeSaveProfiles.of(path).compact) return normalized;
  return switch (language) {
    CodeLanguage.json => _compactJson(normalized),
    CodeLanguage.css => _minifyCss(normalized),
    CodeLanguage.js => _minifyJs(normalized),
    CodeLanguage.html => _minifyHtml(normalized),
    _ => normalized,
  };
}

// ---------------------------------------------------------------------------
// Détection
// ---------------------------------------------------------------------------

String _extension(String path) {
  final name = path.split('/').last.toLowerCase();
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1);
}

bool _isStructured(CodeLanguage language) => switch (language) {
      CodeLanguage.json ||
      CodeLanguage.yaml ||
      CodeLanguage.toml ||
      CodeLanguage.css ||
      CodeLanguage.js ||
      CodeLanguage.html =>
        true,
      CodeLanguage.markdown || CodeLanguage.plain => false,
    };

CodeLanguage _sniffLanguage(String content) {
  final head = content.trimLeft();
  if (head.isEmpty) return CodeLanguage.plain;
  if (head.startsWith('{') || head.startsWith('[')) {
    try {
      jsonDecode(content);
      return CodeLanguage.json;
    } on FormatException {
      // Pas du JSON : on continue le sniffing.
    }
  }
  final lower = head.toLowerCase();
  if (lower.startsWith('<!doctype html') || lower.startsWith('<html')) {
    return CodeLanguage.html;
  }
  if (RegExp(r'^(```|#{1,6} )', multiLine: true).hasMatch(head)) {
    return CodeLanguage.markdown;
  }
  if (!head.contains('{') &&
      RegExp(r'^[ \t]*[\w.-]+[ \t]*:[ \t]+\S', multiLine: true).hasMatch(head)) {
    return CodeLanguage.yaml;
  }
  return CodeLanguage.plain;
}

int? _lastUnclosedFence(List<String> lines) {
  var opened = 0;
  var lastLine = 0;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].trimLeft().startsWith('```')) {
      opened++;
      lastLine = i + 1;
    }
  }
  return opened.isOdd ? lastLine : null;
}

// ---------------------------------------------------------------------------
// Formatage (affichage)
// ---------------------------------------------------------------------------

String? _formatJson(String content) {
  try {
    return const JsonEncoder.withIndent('  ').convert(jsonDecode(content));
  } on FormatException {
    return null;
  }
}

String? _formatMarkdown(String content) {
  final lines = _splitLines(content);
  if (_lastUnclosedFence(lines) != null) return null;
  final out = <String>[];
  var blanks = 0;
  var inFence = false;
  for (final line in lines) {
    final trimmed = line.trimRight();
    if (trimmed.trimLeft().startsWith('```')) {
      if (blanks > 0 && out.isNotEmpty) out.add('');
      blanks = 0;
      out.add(trimmed);
      inFence = !inFence;
      continue;
    }
    if (inFence) {
      out.add(trimmed);
      continue;
    }
    if (trimmed.trim().isEmpty) {
      blanks++;
      continue;
    }
    if (blanks > 0 && out.isNotEmpty) out.add('');
    blanks = 0;
    out.add(trimmed);
  }
  return _joinLines(out);
}

/// YAML / TOML : normalisation déterministe seulement (tabs, espaces de fin,
/// lignes vides), pas de réindentation — les blocs littéraux `|`/`>` et les
/// chaînes multi-lignes seraient corrompus sans parseur complet.
String _formatKeyValue(String content) {
  final lines = [
    for (final line in _splitLines(content)) line.replaceAll('\t', '  ').trimRight(),
  ];
  final out = <String>[];
  var blanks = 0;
  for (final line in lines) {
    if (line.trim().isEmpty) {
      blanks++;
      continue;
    }
    if (blanks > 0 && out.isNotEmpty) out.add('');
    blanks = 0;
    out.add(line);
  }
  return _joinLines(out);
}

String? _reindentBraces(String content, {required bool css}) {
  final out = <String>[];
  var depth = 0;
  var blockComment = false;
  var template = false;
  for (final raw in _splitLines(content)) {
    final line = raw.trimRight();
    final trimmed = line.trimLeft();
    if (trimmed.isEmpty) {
      out.add('');
      continue;
    }
    final closes = trimmed.startsWith('}');
    final lineDepth = closes ? depth - 1 : depth;
    if (lineDepth < 0) return null;
    out.add('${'  ' * lineDepth}$trimmed');
    final scan = _scanBraces(
      trimmed,
      css: css,
      blockComment: blockComment,
      template: template,
    );
    blockComment = scan.blockComment;
    template = scan.template;
    depth += scan.delta;
    if (depth < 0) return null;
  }
  if (depth != 0 || blockComment || template) return null;
  return _joinLines(out);
}

({int delta, bool blockComment, bool template}) _scanBraces(
  String line, {
  required bool css,
  required bool blockComment,
  required bool template,
}) {
  var delta = 0;
  var i = 0;
  var inBlock = blockComment;
  var inTemplate = template;
  var quote = '';
  while (i < line.length) {
    final ch = line[i];
    if (inBlock) {
      final end = line.indexOf('*/', i);
      if (end < 0) return (delta: delta, blockComment: true, template: false);
      i = end + 2;
      inBlock = false;
      continue;
    }
    if (inTemplate) {
      if (ch == '\\') {
        i += 2;
        continue;
      }
      if (ch == '`') inTemplate = false;
      i++;
      continue;
    }
    if (quote.isNotEmpty) {
      if (ch == '\\') {
        i += 2;
        continue;
      }
      if (ch == quote) quote = '';
      i++;
      continue;
    }
    if (ch == '/' && _charAt(line, i + 1) == '*') {
      inBlock = true;
      i += 2;
      continue;
    }
    if (!css && ch == '/' && _charAt(line, i + 1) == '/') break;
    if (ch == "'" || ch == '"') {
      quote = ch;
      i++;
      continue;
    }
    if (!css && ch == '`') {
      inTemplate = true;
      i++;
      continue;
    }
    if (ch == '{') {
      delta++;
    } else if (ch == '}') {
      delta--;
    }
    i++;
  }
  return (delta: delta, blockComment: inBlock, template: inTemplate);
}

const Set<String> _voidTags = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta',
  'param', 'source', 'track', 'wbr',
};

String? _reindentHtml(String content) {
  final out = <String>[];
  var depth = 0;
  var inComment = false;
  for (final raw in _splitLines(content)) {
    final line = raw.trimRight();
    final trimmed = line.trimLeft();
    if (trimmed.isEmpty) {
      out.add('');
      continue;
    }
    var lineDepth = trimmed.startsWith('</') ? depth - 1 : depth;
    if (lineDepth < 0) lineDepth = 0;
    out.add('${'  ' * lineDepth}$trimmed');
    final scan = _scanTags(trimmed, inComment);
    inComment = scan.inComment;
    depth = (depth + scan.delta).clamp(0, 64).toInt();
  }
  return _joinLines(out);
}

({int delta, bool inComment}) _scanTags(String line, bool inComment) {
  var delta = 0;
  var i = 0;
  var inC = inComment;
  while (i < line.length) {
    if (inC) {
      final end = line.indexOf('-->', i);
      if (end < 0) return (delta: 0, inComment: true);
      i = end + 3;
      inC = false;
      continue;
    }
    final lt = line.indexOf('<', i);
    if (lt < 0) break;
    if (line.startsWith('<!--', lt)) {
      inC = true;
      i = lt + 4;
      continue;
    }
    final gt = _tagEnd(line, lt);
    if (gt < 0) break;
    final tag = line.substring(lt, gt + 1);
    if (tag.startsWith('</')) {
      delta--;
    } else if (!tag.startsWith('<!') &&
        !tag.startsWith('<?') &&
        !tag.endsWith('/>')) {
      final name = RegExp(r'^<([a-zA-Z][\w-]*)')
          .firstMatch(tag)
          ?.group(1)
          ?.toLowerCase();
      if (name != null && !_voidTags.contains(name)) delta++;
    }
    i = gt + 1;
  }
  return (delta: delta, inComment: inC);
}

int _tagEnd(String line, int start) {
  var quote = '';
  for (var i = start + 1; i < line.length; i++) {
    final ch = line[i];
    if (quote.isNotEmpty) {
      if (ch == quote) quote = '';
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
      continue;
    }
    if (ch == '>') return i;
  }
  return -1;
}

// ---------------------------------------------------------------------------
// Recompression (« compact »)
// ---------------------------------------------------------------------------

String _compactJson(String text) {
  try {
    return '${jsonEncode(jsonDecode(text))}\n';
  } on FormatException {
    return text;
  }
}

const String _jsTight = '{}();,:';
const String _cssTight = '{};,:';

/// Minifie du JS sans parseur complet : chaînes, gabarits `${…}` et
/// commentaires sont respectés, les espaces ne sont réduits qu'autour des
/// ponctuations sûres. Un `//` dans une chaîne n'est jamais pris pour un
/// commentaire.
String _minifyJs(String source) {
  final parts = <String>[];
  var i = 0;
  var last = '';
  while (i < source.length) {
    final ch = source[i];
    if (ch == '/' && _charAt(source, i + 1) == '/') {
      final nl = source.indexOf('\n', i);
      if (nl < 0) break;
      i = nl;
      continue;
    }
    if (ch == '/' && _charAt(source, i + 1) == '*') {
      final end = source.indexOf('*/', i + 2);
      i = end < 0 ? source.length : end + 2;
      continue;
    }
    if (ch == '"' || ch == "'" || ch == '`') {
      final end = ch == '`' ? _templateEnd(source, i) : _stringEnd(source, i, ch);
      final token = source.substring(i, end);
      parts.add(token);
      last = token[token.length - 1];
      i = end;
      continue;
    }
    if (_isSpace(ch)) {
      var j = i;
      while (j < source.length && _isSpace(source[j])) {
        j++;
      }
      final next = j < source.length ? source[j] : '';
      if (last.isNotEmpty &&
          next.isNotEmpty &&
          _isWord(last.codeUnitAt(0)) &&
          _isWord(next.codeUnitAt(0))) {
        parts.add(' ');
        last = ' ';
      }
      i = j;
      continue;
    }
    last = _dropPendingSpace(parts, ch, _jsTight, last);
    parts.add(ch);
    last = ch;
    i++;
  }
  return '${parts.join().trim()}\n';
}

/// Minifie du CSS : commentaires retirés, espaces compactés hors chaînes.
String _minifyCss(String source) {
  final parts = <String>[];
  var i = 0;
  var last = '';
  while (i < source.length) {
    final ch = source[i];
    if (ch == '/' && _charAt(source, i + 1) == '*') {
      final end = source.indexOf('*/', i + 2);
      i = end < 0 ? source.length : end + 2;
      continue;
    }
    if (ch == '"' || ch == "'") {
      final end = _stringEnd(source, i, ch);
      final token = source.substring(i, end);
      parts.add(token);
      last = token[token.length - 1];
      i = end;
      continue;
    }
    if (_isSpace(ch)) {
      var j = i;
      while (j < source.length && _isSpace(source[j])) {
        j++;
      }
      final next = j < source.length ? source[j] : '';
      if (last.isNotEmpty &&
          next.isNotEmpty &&
          !_cssTight.contains(last) &&
          !_cssTight.contains(next) &&
          (_isWord(last.codeUnitAt(0)) || last == '(' || last == ')') &&
          (_isWord(next.codeUnitAt(0)) || next == '(')) {
        parts.add(' ');
        last = ' ';
      }
      i = j;
      continue;
    }
    last = _dropPendingSpace(parts, ch, _cssTight, last);
    parts.add(ch);
    last = ch;
    i++;
  }
  return '${parts.join().trim()}\n';
}

/// Minifie du HTML : commentaires retirés, espaces compactés, `<pre>` et
/// `<textarea>` recopiés tels quels (leur indentation est signifiante).
String _minifyHtml(String source) {
  final parts = <String>[];
  final lower = source.toLowerCase();
  var i = 0;
  var last = '';
  while (i < source.length) {
    if (source.startsWith('<!--', i)) {
      final end = source.indexOf('-->', i + 4);
      i = end < 0 ? source.length : end + 3;
      continue;
    }
    final head = lower.substring(i, (i + 10).clamp(0, source.length));
    if (head.startsWith('<pre') || head.startsWith('<textarea')) {
      final closing = head.startsWith('<pre>') || head.startsWith('<pre ')
          ? '</pre>'
          : '</textarea>';
      final close = lower.indexOf(closing, i);
      final end = close < 0 ? source.length : close + closing.length;
      final token = source.substring(i, end);
      parts.add(token);
      last = token[token.length - 1];
      i = end;
      continue;
    }
    final ch = source[i];
    if (_isSpace(ch)) {
      var j = i;
      while (j < source.length && _isSpace(source[j])) {
        j++;
      }
      if (last.isNotEmpty && last != '>') {
        parts.add(' ');
        last = ' ';
      }
      i = j;
      continue;
    }
    if (ch == '<' && last == ' ' && parts.isNotEmpty) {
      parts.removeLast();
      last = parts.isEmpty ? '' : parts.last[parts.last.length - 1];
    }
    parts.add(ch);
    last = ch;
    i++;
  }
  return '${parts.join().trim()}\n';
}

/// Retire l'espace en attente avant une ponctuation sûre (ex. `if (x)`).
String _dropPendingSpace(
  List<String> parts,
  String ch,
  String tight,
  String last,
) {
  if (last != ' ' || parts.isEmpty || !tight.contains(ch)) return last;
  parts.removeLast();
  return parts.isEmpty ? '' : parts.last[parts.last.length - 1];
}

// ---------------------------------------------------------------------------
// Utilitaires texte
// ---------------------------------------------------------------------------

List<String> _splitLines(String content) =>
    content.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

String _joinLines(List<String> lines) {
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  return lines.isEmpty ? '' : '${lines.join('\n')}\n';
}

String _charAt(String text, int index) =>
    index >= 0 && index < text.length ? text[index] : '';

bool _isSpace(String ch) =>
    ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r';

bool _isWord(int unit) {
  final isDigit = unit >= 0x30 && unit <= 0x39;
  final isUpper = unit >= 0x41 && unit <= 0x5A;
  final isLower = unit >= 0x61 && unit <= 0x7A;
  final isUnderscore = unit == 0x5F;
  final isDollar = unit == 0x24;
  return isDigit || isUpper || isLower || isUnderscore || isDollar;
}

int _stringEnd(String source, int start, String quote) {
  var i = start + 1;
  while (i < source.length) {
    final ch = source[i];
    if (ch == '\\') {
      i += 2;
      continue;
    }
    if (ch == quote) return i + 1;
    if (ch == '\n') return i;
    i++;
  }
  return source.length;
}

int _templateEnd(String source, int start) {
  var i = start + 1;
  var expressions = 0;
  while (i < source.length) {
    final ch = source[i];
    if (ch == '\\') {
      i += 2;
      continue;
    }
    if (expressions == 0 && ch == '`') return i + 1;
    if (ch == r'$' && _charAt(source, i + 1) == '{') {
      expressions++;
      i += 2;
      continue;
    }
    if (expressions > 0 && ch == '}') {
      expressions--;
      i++;
      continue;
    }
    if (expressions > 0 && (ch == '"' || ch == "'")) {
      i = _stringEnd(source, i, ch);
      continue;
    }
    i++;
  }
  return source.length;
}
