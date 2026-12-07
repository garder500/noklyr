import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/workspace/code_formatter.dart';

void main() {
  group('detectLanguage', () {
    test('extension prioritaire sur le contenu', () {
      expect(detectLanguage('/x.json', '# titre'), CodeLanguage.json);
      expect(detectLanguage('/x.yaml', '{bad'), CodeLanguage.yaml);
      expect(detectLanguage('/x.toml', ''), CodeLanguage.toml);
      expect(detectLanguage('/x.md', ''), CodeLanguage.markdown);
      expect(detectLanguage('/x.html', ''), CodeLanguage.html);
      expect(detectLanguage('/x.css', ''), CodeLanguage.css);
      expect(detectLanguage('/x.min.js', ''), CodeLanguage.js);
    });

    test('sniffing quand l’extension est inconnue', () {
      expect(detectLanguage('/artefact', '{"a": 1}'), CodeLanguage.json);
      expect(detectLanguage('/artefact', '# Titre\n\n```\nx\n```\n'),
          CodeLanguage.markdown);
      expect(detectLanguage('/artefact', 'name: noklyr\nport: 8080\n'),
          CodeLanguage.yaml);
      expect(detectLanguage('/artefact', 'bonjour'), CodeLanguage.plain);
    });
  });

  group('format', () {
    test('JSON indente à 2 espaces', () {
      expect(
        format(path: '/x.json', content: '{"a":1,"b":[1,2]}'),
        '{\n  "a": 1,\n  "b": [\n    1,\n    2\n  ]\n}',
      );
    });

    test('Markdown retire les espaces de fin et compresse les blocs vides', () {
      expect(
        format(path: '/x.md', content: 'Titre  \n\n\n\nSuite  \n'),
        'Titre\n\nSuite\n',
      );
    });

    test('CSS réindente les blocs', () {
      const source = '.a {\ncolor: red;\n}\n';
      expect(
        format(path: '/x.css', content: source),
        '.a {\n  color: red;\n}\n',
      );
    });

    test('HTML réindente les balises imbriquées', () {
      const source = '<div>\n<p>hi</p>\n</div>\n';
      expect(
        format(path: '/x.html', content: source),
        '<div>\n  <p>hi</p>\n</div>\n',
      );
    });

    test('JSON invalide est renvoyé inchangé', () {
      const broken = '{"a":\n1,,}';
      expect(format(path: '/x.json', content: broken), broken);
    });

    test('fence Markdown non fermée ⇒ contenu inchangé', () {
      const broken = '# T\n\n```dart\nvoid main() {}\n';
      expect(format(path: '/x.md', content: broken), broken);
    });

    test('accolades JS déséquilibrées ⇒ contenu inchangé', () {
      const broken = 'function f() {\n  return 1;\n';
      expect(format(path: '/x.js', content: broken), broken);
    });
  });

  group('lint', () {
    test('signale CRLF et espaces de fin de ligne', () {
      final report = lint(path: '/notes.md', content: 'a  \r\nb\r\n');
      final codes = report.findings.map((f) => f.code).toSet();
      expect(codes, containsAll(<String>{'crlf', 'trailing-space'}));
      expect(report.hasErrors, isFalse);
    });

    test('JSON invalide ⇒ erreur localisée', () {
      final report = lint(path: '/x.json', content: '{\n  "a": 1,\n}\n');
      final invalid =
          report.findings.where((f) => f.code == 'json-invalid').single;
      expect(invalid.isError, isTrue);
      expect(report.hasErrors, isTrue);
      expect(invalid.line, inInclusiveRange(1, 4));
    });

    test('signale tabulations et lignes trop longues', () {
      final report = lint(
        path: '/x.yaml',
        content: '\tclé: ${'v' * 220}\n',
      );
      final codes = report.findings.map((f) => f.code).toSet();
      expect(codes, containsAll(<String>{'tab', 'long-line'}));
    });

    test('fence Markdown non fermée ⇒ erreur', () {
      final report = lint(path: '/x.md', content: '# T\n```\ncode\n');
      expect(
        report.findings.any((f) => f.code == 'md-fence' && f.isError),
        isTrue,
      );
    });
  });

  group('normalizeForSave', () {
    test('retire espaces de fin, CRLF et fins de fichier multiples', () {
      expect(
        normalizeForSave(path: '/notes.md', content: 'a  \r\nb\r\n\r\n\r\n'),
        'a\nb\n',
      );
    });

    test('tabulations → 2 espaces sur un format structuré', () {
      expect(
        normalizeForSave(path: '/x.json', content: '{\n\t"a": 1\n}'),
        '{\n  "a": 1\n}\n',
      );
    });

    test('conserve les tabulations en Markdown', () {
      expect(
        normalizeForSave(path: '/x.md', content: '```\n\tx\n```\n'),
        '```\n\tx\n```\n',
      );
    });

    test('compacte /artifacts/x.json', () {
      expect(
        normalizeForSave(
          path: '/artifacts/x.json',
          content: '{\n  "a": 1,\n  "b": [1, 2]\n}',
        ),
        '{"a":1,"b":[1,2]}\n',
      );
    });

    test('minifie /minigames/g/app.js sans casser les chaînes avec //', () {
      const source =
          'const url = "https://exemple.dev//chemin";  // commentaire\n'
          'const n = 1;\n';
      final out = normalizeForSave(path: '/minigames/g/app.js', content: source);
      expect(out, contains('"https://exemple.dev//chemin"'));
      expect(out, isNot(contains('commentaire')));
      expect(out, contains('const url'));
      expect(out, contains('const n'));
    });

    test('un chemin ordinaire n’est pas recompressé', () {
      expect(
        normalizeForSave(path: '/plans/x.json', content: '{\n  "a": 1\n}'),
        '{\n  "a": 1\n}\n',
      );
    });
  });
}
