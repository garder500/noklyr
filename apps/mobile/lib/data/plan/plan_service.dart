import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';

/// Read/write access to `/plans/`, the only folder Plan Mode may write to.
///
/// One markdown file per goal, `/plans/<slug>.md`, plus the French prompt
/// contract that keeps the agent read-only until the user approves the plan.
class PlanService {
  PlanService({required this.workspace});

  final WorkspaceStore workspace;

  /// Max length of a slug; keeps file names readable on mobile file pickers.
  static const int maxSlugLength = 60;

  static const String fallbackSlug = 'plan';

  /// Accents are folded before slugging so `/plan réparer l’auth` still maps to
  /// a stable ASCII file name.
  static const Map<String, String> _folded = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
    'ç': 'c',
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
    'ñ': 'n',
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
    'ý': 'y', 'ÿ': 'y',
    'œ': 'oe', 'æ': 'ae', 'ß': 'ss',
  };

  /// Every plan file currently stored under `/plans/` (empty when none yet).
  Future<List<VfsEntry>> listPlans() async {
    try {
      final entries = await workspace.list(VfsPath.parse('/plans'));
      return [for (final e in entries) if (!e.isDir) e];
    } on VfsException catch (e) {
      if (e.code == VfsErrorCode.notFound) return const [];
      rethrow;
    }
  }

  /// Markdown of `/plans/<slug>.md`; throws `notFound` when it does not exist.
  Future<String> readPlan(String slug) async {
    final res = await workspace.read(pathFor(slug), maxChars: 200000);
    return res.content;
  }

  Future<VfsEntry> writePlan(String slug, String markdown) =>
      workspace.write(pathFor(slug), markdown);

  VfsPath pathFor(String slug) => VfsPath.parse('/plans/${slugify(slug)}.md');

  /// Lowercase ASCII slug `[a-z0-9-]`, at most [maxSlugLength] characters,
  /// never empty (falls back to [fallbackSlug]).
  static String slugify(String goal) {
    final folded = StringBuffer();
    for (final rune in goal.trim().toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      folded.write(_folded[ch] ?? ch);
    }
    var slug = folded
        .toString()
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp('^-+|-+\$'), '');
    if (slug.length > maxSlugLength) {
      slug = slug.substring(0, maxSlugLength).replaceAll(RegExp('-+\$'), '');
    }
    return slug.isEmpty ? fallbackSlug : slug;
  }

  /// Starter plan the `/plan <objectif>` command writes before the first turn.
  String buildPlanTemplate({required String goal, required DateTime now}) {
    final cleanGoal = goal.trim();
    final stamp =
        '${now.year}-${_two(now.month)}-${_two(now.day)} '
        '${_two(now.hour)}:${_two(now.minute)}';
    return '''# Plan — $cleanGoal

_Objectif consigné le $stamp._

## Objectif
$cleanGoal

## Contexte
- À compléter : état actuel du code concerné, contraintes connues.

## Étapes ordonnées
1. À compléter.

## Fichiers concernés
- À compléter.

## Risques
- À compléter.

## Critères de vérification
- [ ] À compléter.
''';
  }

  /// French contract injected for the duration of a Plan Mode turn.
  static String systemPromptSuffix({required String slug}) {
    final file = '/plans/${slugify(slug)}.md';
    return '''
## Mode Plan — contrat
Tu explores et tu planifies, tu n'exécutes rien.
- LECTURE SEULE : tu peux lister, lire et chercher partout (`fs_ls`, `fs_read`, `fs_grep`, `fs_glob`).
- ÉCRITURE UNIQUE : le seul fichier modifiable est `$file`. Toute autre écriture, édition, suppression, commande shell ou déploiement est refusé.
- ÉTAPES ORDONNÉES : écris dans `$file` un plan numéroté (Objectif, Contexte, Étapes, Fichiers, Risques, Critères de vérification).
- UNE QUESTION À LA FOIS : quand une information manque ou qu'un choix est ambigu, appelle `ask_user` avec 2 à 8 options (ou `kind: text`) au lieu de supposer. N'enchaîne pas deux questions dans le même tour.
- AUCUNE EXÉCUTION avant l'approbation explicite de l'utilisateur : ne prétends jamais avoir lancé une commande, un test ou un build.
- Termine le tour par : le chemin du plan, les décisions prises et la prochaine question s'il en reste une.''';
  }

  static String _two(int value) => value.toString().padLeft(2, '0');
}
