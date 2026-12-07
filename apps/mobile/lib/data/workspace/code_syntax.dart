import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/workspace/code_formatter.dart';

part 'code_syntax_languages.dart';
part 'code_syntax_markup.dart';
part 'code_syntax_scanners.dart';

/// Nature d’une région colorée du code.
enum CodeTokenKind {
  plain,
  keyword,
  string,
  number,
  comment,
  key,
  punctuation,
  tag,
  attribute,
}

/// Région semi-ouverte `[start, end)` coloriée par le tokenizer.
///
/// Contrat : `0 <= start < end <= content.length`, liste triée et sans
/// chevauchement. Les trous entre deux tokens sont du texte `plain` implicite :
/// aucun token `plain` n’est émis (moins de spans pour le rendu).
@immutable
class CodeToken {
  const CodeToken({required this.start, required this.end, required this.kind})
    : assert(start < end, 'un token doit couvrir au moins un caractère');

  final int start;
  final int end;
  final CodeTokenKind kind;

  @override
  String toString() => 'CodeToken($start..$end, ${kind.name})';
}

/// Nombre de lignes affichables (au moins 1, même pour un texte vide).
int lineCountOf(String text) {
  if (text.isEmpty) return 1;
  var count = 1;
  for (var i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A) count++;
  }
  return count;
}

/// Tokenise [content] selon l’extension de [path] (JSON, YAML, TOML, Markdown,
/// HTML, CSS, JS/TS, Dart, Rust, Python, Shell) puis le contenu en repli.
///
/// Analyse mono-passe, sans expression régulière sur le contenu (aucun
/// backtracking catastrophique). Une langue inconnue rend une liste vide (tout
/// est `plain` implicite).
List<CodeToken> tokenizeCode({required String path, required String content}) {
  if (content.isEmpty) return const <CodeToken>[];
  final language = _languageOf(path, content);
  final tokens = switch (language) {
    _SyntaxLanguage.json => _tokenizeJson(content),
    _SyntaxLanguage.markdown => _tokenizeMarkdown(content),
    _SyntaxLanguage.html => _tokenizeHtml(content),
    _SyntaxLanguage.plain => const <CodeToken>[],
    _ => _tokenizeCode(content, language),
  };
  return List<CodeToken>.unmodifiable(tokens);
}

/// Couleurs monochromes dérivées du thème (aucune teinte vive inventée).
class CodeSyntaxPalette {
  const CodeSyntaxPalette({
    required this.keyword,
    required this.string,
    required this.number,
    required this.comment,
    required this.key,
    required this.punctuation,
    required this.tag,
    required this.attribute,
  });

  factory CodeSyntaxPalette.monochrome(ColorScheme cs) {
    final base = cs.onSurface;
    final dim = cs.onSurfaceVariant;
    Color blend(double amount) => Color.lerp(base, dim, amount) ?? base;
    return CodeSyntaxPalette(
      keyword: base,
      string: blend(0.30),
      number: blend(0.45),
      comment: dim,
      key: blend(0.15),
      punctuation: blend(0.55),
      tag: base,
      attribute: blend(0.25),
    );
  }

  final Color keyword;
  final Color string;
  final Color number;
  final Color comment;
  final Color key;
  final Color punctuation;
  final Color tag;
  final Color attribute;

  Color colorFor(CodeTokenKind kind) => switch (kind) {
    CodeTokenKind.keyword => keyword,
    CodeTokenKind.string => string,
    CodeTokenKind.number => number,
    CodeTokenKind.comment => comment,
    CodeTokenKind.key => key,
    CodeTokenKind.punctuation => punctuation,
    CodeTokenKind.tag => tag,
    CodeTokenKind.attribute => attribute,
    CodeTokenKind.plain => punctuation,
  };
}

/// Contrôleur de texte qui colorise selon [tokenizeCode].
///
/// Le cache évite de retokeniser à chaque frame quand seul le curseur bouge.
class CodeEditingController extends TextEditingController {
  CodeEditingController({
    required this.path,
    super.text,
    required this.palette,
  });

  final String path;
  CodeSyntaxPalette palette;
  String? _cachedText;
  List<CodeToken> _cachedTokens = const <CodeToken>[];

  List<CodeToken> _tokensFor(String content) {
    if (content == _cachedText) return _cachedTokens;
    _cachedText = content;
    _cachedTokens = tokenizeCode(path: path, content: content);
    return _cachedTokens;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final content = text;
    if (content.isEmpty) return TextSpan(style: style, text: '');
    final composing = withComposing ? value.composing : TextRange.empty;
    final children = <InlineSpan>[];
    var cursor = 0;
    for (final token in _tokensFor(content)) {
      if (token.start > cursor) {
        _append(children, content, cursor, token.start, null, composing);
      }
      _append(
        children,
        content,
        token.start,
        token.end,
        TextStyle(color: palette.colorFor(token.kind)),
        composing,
      );
      cursor = token.end;
    }
    if (cursor < content.length) {
      _append(children, content, cursor, content.length, null, composing);
    }
    return TextSpan(style: style, children: children);
  }

  void _append(
    List<InlineSpan> out,
    String content,
    int start,
    int end,
    TextStyle? tokenStyle,
    TextRange composing,
  ) {
    if (end <= start) return;
    if (!composing.isValid || composing.isCollapsed) {
      out.add(TextSpan(text: content.substring(start, end), style: tokenStyle));
      return;
    }
    final composeStart = composing.start.clamp(start, end);
    final composeEnd = composing.end.clamp(start, end);
    if (composeStart == composeEnd) {
      out.add(TextSpan(text: content.substring(start, end), style: tokenStyle));
      return;
    }
    if (composeStart > start) {
      out.add(
        TextSpan(
          text: content.substring(start, composeStart),
          style: tokenStyle,
        ),
      );
    }
    out.add(
      TextSpan(
        text: content.substring(composeStart, composeEnd),
        style: (tokenStyle ?? const TextStyle()).copyWith(
          decoration: TextDecoration.underline,
        ),
      ),
    );
    if (composeEnd < end) {
      out.add(
        TextSpan(text: content.substring(composeEnd, end), style: tokenStyle),
      );
    }
  }
}
