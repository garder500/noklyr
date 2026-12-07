import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/workspace/code_syntax.dart';

List<CodeToken> _tokens(String path, String content) =>
    tokenizeCode(path: path, content: content);

List<String> _texts(
  String content,
  List<CodeToken> tokens,
  CodeTokenKind kind,
) => [
  for (final token in tokens)
    if (token.kind == kind) content.substring(token.start, token.end),
];

void _expectInvariants(String content, List<CodeToken> tokens) {
  var previousEnd = 0;
  for (final token in tokens) {
    expect(token.start, lessThan(token.end), reason: 'start < end');
    expect(token.start, greaterThanOrEqualTo(0));
    expect(token.end, lessThanOrEqualTo(content.length));
    expect(
      token.start,
      greaterThanOrEqualTo(previousEnd),
      reason: 'tokens triés et sans chevauchement',
    );
    previousEnd = token.end;
  }
}

void main() {
  group('JSON', () {
    const content = '{\n  "name": "valeur",\n  "nombre": 42\n}';

    test('clés, chaînes et nombres', () {
      final tokens = _tokens('/data.json', content);
      expect(
        _texts(content, tokens, CodeTokenKind.key),
        containsAll(<String>['"name"', '"nombre"']),
      );
      expect(
        _texts(content, tokens, CodeTokenKind.string),
        contains('"valeur"'),
      );
      expect(_texts(content, tokens, CodeTokenKind.number), ['42']);
      _expectInvariants(content, tokens);
    });

    test('aucun commentaire n’est reconnu', () {
      const invalid = '{"a": 1} // pas un commentaire\n/* non plus */';
      final tokens = _tokens('/data.json', invalid);
      expect(_texts(invalid, tokens, CodeTokenKind.comment), isEmpty);
      _expectInvariants(invalid, tokens);
    });
  });

  test('YAML : # est un commentaire et les clés sont repérées', () {
    const content = '# commentaire\nname: valeur\nflag: true\n';
    final tokens = _tokens('/config.yaml', content);
    expect(_texts(content, tokens, CodeTokenKind.comment), ['# commentaire']);
    expect(
      _texts(content, tokens, CodeTokenKind.key),
      containsAll(<String>['name', 'flag']),
    );
    expect(_texts(content, tokens, CodeTokenKind.keyword), contains('true'));
    _expectInvariants(content, tokens);
  });

  test('JS : commentaires //, /* */ et chaîne échappée', () {
    const content =
        '// ligne\nconst x = 1;\n/* bloc\nsuite */\nlet s = "a\\"b";';
    final tokens = _tokens('/app.js', content);
    expect(
      _texts(content, tokens, CodeTokenKind.comment),
      containsAll(<String>['// ligne', '/* bloc\nsuite */']),
    );
    expect(
      _texts(content, tokens, CodeTokenKind.keyword),
      containsAll(<String>['const', 'let']),
    );
    expect(_texts(content, tokens, CodeTokenKind.number), ['1']);
    final strings = _texts(content, tokens, CodeTokenKind.string);
    expect(strings, contains('"a\\"b"'));
    _expectInvariants(content, tokens);
  });

  test('Markdown : les titres sont des mots-clés', () {
    const content = '# Titre\n\nTexte `code` ici\n';
    final tokens = _tokens('/notes.md', content);
    expect(_texts(content, tokens, CodeTokenKind.keyword), ['# Titre']);
    expect(_texts(content, tokens, CodeTokenKind.string), ['`code`']);
    _expectInvariants(content, tokens);
  });

  test('Dart : /// est un commentaire de documentation', () {
    const content = '/// Documentation\nvoid main() {}\n';
    final tokens = _tokens('/main.dart', content);
    expect(_texts(content, tokens, CodeTokenKind.comment), [
      '/// Documentation',
    ]);
    expect(_texts(content, tokens, CodeTokenKind.keyword), contains('void'));
    _expectInvariants(content, tokens);
  });

  test('Shell : shebang et # en fin de ligne sont des commentaires', () {
    const content = '#!/bin/bash\necho "x" # fin\n';
    final tokens = _tokens('/run.sh', content);
    expect(
      _texts(content, tokens, CodeTokenKind.comment),
      containsAll(<String>['#!/bin/bash', '# fin']),
    );
    expect(_texts(content, tokens, CodeTokenKind.string), ['"x"']);
    _expectInvariants(content, tokens);
  });

  test('TypeScript, Python et Rust sont reconnus', () {
    const ts = 'interface A { x: string; }\n';
    const py = '# doc\ndef f():\n    return 1\n';
    const rust = '// doc\nfn main() { let x = 1; }\n';
    final samples = <String, String>{
      '/a.ts': ts,
      '/a.py': py,
      '/a.rs': rust,
      '/a.toml': '[section]\nkey = "value"\n',
      '/a.css': '.x { color: #fff; }\n',
      '/a.html': '<div class="x">t</div>\n',
    };
    for (final entry in samples.entries) {
      final tokens = _tokens(entry.key, entry.value);
      expect(tokens, isNotEmpty, reason: entry.key);
      _expectInvariants(entry.value, tokens);
    }
    expect(
      _texts(ts, _tokens('/a.ts', ts), CodeTokenKind.keyword),
      contains('interface'),
    );
    expect(_texts(py, _tokens('/a.py', py), CodeTokenKind.comment), ['# doc']);
    expect(_texts(rust, _tokens('/a.rs', rust), CodeTokenKind.comment), [
      '// doc',
    ]);
  });

  test('un langage inconnu retombe sur plain (aucun token)', () {
    const content = 'texte brut 123\n';
    expect(_tokens('/notes.zzz', content), isEmpty);
  });

  test('lineCountOf compte au moins une ligne', () {
    expect(lineCountOf(''), 1);
    expect(lineCountOf('a'), 1);
    expect(lineCountOf('a\nb'), 2);
    expect(lineCountOf('a\nb\n'), 3);
  });
}
