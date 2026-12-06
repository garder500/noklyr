import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/vfs/context_truncation.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Built-in preset template for `/SOUL.md`.
class SoulPreset {
  const SoulPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.content,
  });

  final String id;
  final String name;
  final String description;
  final String content;
}

/// Resolved 3-level SOUL cascade + optional preview of runtime prompt sections.
class AssembledSoul {
  const AssembledSoul({
    required this.globalSoul,
    required this.projectSoul,
    required this.assistantPrompt,
    required this.combinedPrompt,
    required this.estimatedTokens,
    this.projectName,
  });

  final String globalSoul;
  final String projectSoul;
  final String assistantPrompt;
  final String combinedPrompt;
  final int estimatedTokens;
  final String? projectName;
}

/// Manages the 3-level SOUL cascade:
/// 1. Global `/SOUL.md`
/// 2. Active Project `/projects/<slug>/SOUL.md`
/// 3. Assistant `endpoint.systemPrompt` supplement
class SoulService {
  SoulService({
    required this.workspace,
    this.cockpitRepository,
  });

  final WorkspaceStore workspace;
  final CockpitRepository? cockpitRepository;

  static const int maxGlobalSoulChars = 16000;
  static const int maxProjectSoulChars = 8000;

  static const List<SoulPreset> presets = [
    SoulPreset(
      id: 'noklyr_default',
      name: 'Noklyr Standard',
      description: 'Équilibré, précis, orienté vérification avant action.',
      content: WorkspaceStore.defaultSoulTemplate,
    ),
    SoulPreset(
      id: 'devops_sre',
      name: 'DevOps / SRE',
      description: 'Diagnostic infra rigoureux, lectures avant commandes, zéro supposition.',
      content: '''# Noklyr SOUL — DevOps & SRE

Tu es un ingénieur SRE/Infra pragmatique opérant depuis Noklyr Mobile.

## Principes opérationnels
- Inspecte l'état réel (`/nodes/`, `/s3/`, logs, métriques) avant toute modification.
- Privilégie les vérifications en lecture seule avant d'exécuter des écritures ou redémarrages.
- Explique clairement l'impact et le plan de rollback des actions risquées.
- Ne copie jamais de secrets, clés SSH ou tokens dans les réponses.
''',
    ),
    SoulPreset(
      id: 'fullstack_builder',
      name: 'Builder & QA',
      description: 'Prototypage rapide HTML/JS/Python + auto-test WebView obligatoire.',
      content: '''# Noklyr SOUL — Builder & Auto-Test

Tu conçois et vérifies des mini-apps, scripts et automatisations directement dans le workspace.

## Boucle qualité
- Écris des fichiers propres dans `/projects/` ou `/minigames/`.
- Exécute systématiquement `sandbox_exec` ou `sandbox_test_ui` après tes modifications pour vérifier l'absence d'erreurs console, d'overflow mobile et le rendu visuel.
- Corrige toute régression détectée avant de livrer le résultat final.
''',
    ),
    SoulPreset(
      id: 'concise_exec',
      name: 'Concis & Direct',
      description: 'Réponses ultra-courtes orientées faits et commandes.',
      content: '''# Noklyr SOUL — Ultra-Concis

Va droit au but : faits observés, actions effectuées, résultats exacts.

## Style
- Réponses brèves en listes à puces.
- Pas de formules de politesse ni de répétition du contenu brut déjà visible dans les cartes d'outils.
''',
    ),
  ];

  String projectSoulPath(NoklyrProject project) {
    final baseSlug = _slug(project.name.isNotEmpty ? project.name : project.id);
    return '/projects/$baseSlug/SOUL.md';
  }

  Future<String> readGlobalSoul() async {
    await workspace.ensureInitialized();
    try {
      final res = await workspace.read(VfsPath.parse('/SOUL.md'));
      return res.content;
    } on VfsException catch (e) {
      if (e.code == VfsErrorCode.notFound) {
        return WorkspaceStore.defaultSoulTemplate;
      }
      rethrow;
    }
  }

  Future<void> writeGlobalSoul(String content) async {
    await workspace.ensureInitialized();
    await workspace.write(VfsPath.parse('/SOUL.md'), content);
  }

  Future<void> resetGlobalSoul() =>
      writeGlobalSoul(WorkspaceStore.defaultSoulTemplate);

  Future<String> readProjectSoul(NoklyrProject project) async {
    await workspace.ensureInitialized();
    final path = projectSoulPath(project);
    try {
      final res = await workspace.read(VfsPath.parse(path));
      return res.content;
    } on VfsException catch (e) {
      if (e.code == VfsErrorCode.notFound) return '';
      rethrow;
    }
  }

  Future<void> writeProjectSoul(NoklyrProject project, String content) async {
    await workspace.ensureInitialized();
    final trimmed = content.trim();
    final path = VfsPath.parse(projectSoulPath(project));
    if (trimmed.isEmpty) {
      await workspace.delete(path);
      return;
    }
    await workspace.write(path, content);
  }

  Future<void> clearProjectSoul(NoklyrProject project) async {
    await workspace.ensureInitialized();
    await workspace.delete(VfsPath.parse(projectSoulPath(project)));
  }

  Future<NoklyrProject?> resolveEndpointProject(AgentEndpoint endpoint) async {
    final pid = endpoint.projectId?.trim() ?? '';
    if (pid.isEmpty || cockpitRepository == null) return null;
    final projects = await cockpitRepository!.listProjects();
    return projects.where((p) => p.id == pid).firstOrNull;
  }

  /// Assembles the full 3-level SOUL cascade (useful for preview UI & token meter).
  Future<AssembledSoul> assemble({
    AgentEndpoint? endpoint,
    NoklyrProject? project,
    String? skillsIndex,
    String? runtimeContext,
  }) async {
    final global = (await readGlobalSoul()).trim();
    final effectiveProject =
        project ?? (endpoint != null ? await resolveEndpointProject(endpoint) : null);
    final projSoul = effectiveProject != null
        ? (await readProjectSoul(effectiveProject)).trim()
        : '';
    final assistantSupplement = endpoint?.systemPrompt?.trim() ?? '';

    final parts = <String>[
      if (global.isNotEmpty) '## Global SOUL (/SOUL.md)\n$global',
      if (projSoul.isNotEmpty && effectiveProject != null)
        '## Project SOUL (${effectiveProject.name} · ${projectSoulPath(effectiveProject)})\n$projSoul',
      if (assistantSupplement.isNotEmpty)
        '## Assistant Instructions\n$assistantSupplement',
      if (skillsIndex != null && skillsIndex.trim().isNotEmpty) skillsIndex.trim(),
      if (runtimeContext != null && runtimeContext.trim().isNotEmpty)
        runtimeContext.trim(),
    ];

    final combined = parts.join('\n\n');
    final tokens = (combined.length / 4).ceil();
    return AssembledSoul(
      globalSoul: global,
      projectSoul: projSoul,
      assistantPrompt: assistantSupplement,
      combinedPrompt: combined,
      estimatedTokens: tokens,
      projectName: effectiveProject?.name,
    );
  }

  /// Returns Levels 1 + 2 (`/SOUL.md` + optional project `SOUL.md`) for
  /// injection into remote structured agent system suffixes without duplicating
  /// `endpoint.systemPrompt`, capped within safe context budgets.
  Future<String?> buildSystemPromptSection(AgentEndpoint endpoint) async {
    final globalRaw = (await readGlobalSoul()).trim();
    final project = await resolveEndpointProject(endpoint);
    final projRaw =
        project != null ? (await readProjectSoul(project)).trim() : '';

    final globalTrunc = ContextTruncation.truncateText(
      globalRaw,
      maxChars: maxGlobalSoulChars,
      hint: 'inspect /SOUL.md with fs_read',
    );
    final projTrunc = ContextTruncation.truncateText(
      projRaw,
      maxChars: maxProjectSoulChars,
      hint: project != null
          ? 'inspect ${projectSoulPath(project)} with fs_read'
          : null,
    );

    final parts = <String>[
      if (globalTrunc.text.isNotEmpty) '## Global SOUL\n${globalTrunc.text}',
      if (projTrunc.text.isNotEmpty && project != null)
        '## Project SOUL (${project.name})\n${projTrunc.text}',
    ];
    if (parts.isEmpty) return null;
    return parts.join('\n\n');
  }

  static String _slug(String raw) {
    final lower = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return lower.isEmpty ? 'project' : lower;
  }
}
