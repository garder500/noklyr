import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Garde-fou : toute page (`Scaffold`) doit protéger son `body` avec une
/// `SafeArea`, sinon son contenu passe sous la barre d'état ou sous la barre de
/// gestes Android (constaté sur Vault, Artifacts, Skills, SOUL, Sandbox,
/// Réglages, Workspace, S3, Companion).
///
/// `top: false` est la forme attendue quand la page a une `AppBar` (elle
/// consomme déjà l'inset du haut) ; la `SafeArea` reste indispensable en bas et
/// sur les côtés.
///
/// Les exceptions (canvas plein écran, shell qui superpose des pages déjà
/// protégées) doivent se déclarer explicitement par un commentaire
/// `// SafeArea-exempt: <raison>` dans le fichier.
void main() {
  const exemptMarker = '// SafeArea-exempt:';

  test('chaque Scaffold de lib/ui protège son body avec une SafeArea', () {
    final offenders = <String>[];
    final root = Directory('lib/ui');

    for (final file in root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final source = file.readAsStringSync();
      if (!source.contains('Scaffold(')) continue;
      if (source.contains(exemptMarker)) continue;

      for (var index = source.indexOf('Scaffold(');
          index != -1;
          index = source.indexOf('Scaffold(', index + 1)) {
        final bodyIndex = source.indexOf('body:', index);
        if (bodyIndex == -1) continue;
        final expression = _expressionAt(source, bodyIndex + 'body:'.length);
        if (!expression.trimLeft().startsWith('SafeArea(')) {
          final line =
              '\n'.allMatches(source.substring(0, bodyIndex)).length + 1;
          offenders.add('${file.path}:$line');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'Ces Scaffold laissent leur corps déborder sous les insets système : '
          '${offenders.join(', ')}',
    );
  });
}

/// Extrait l'expression qui suit `body:` (jusqu'à la virgule de premier niveau).
String _expressionAt(String source, int start) {
  var depth = 0;
  var index = start;
  while (index < source.length) {
    final char = source[index];
    if (char == '(' || char == '[' || char == '{') {
      depth++;
    } else if (char == ')' || char == ']' || char == '}') {
      if (depth == 0) break;
      depth--;
    } else if (char == ',' && depth == 0) {
      break;
    }
    index++;
  }
  return source.substring(start, index);
}
