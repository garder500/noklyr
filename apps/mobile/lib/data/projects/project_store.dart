import 'dart:convert';

import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Persistance des projets sans toucher au schéma Drift : l'identité vit dans
/// `ProjectsTable` (via [CockpitRepository]) et la configuration dans le KV
/// chiffré `AgentMemoryTable` (via [AgentRepository]).
class ProjectStore {
  ProjectStore({
    required this.agentRepository,
    required this.cockpitRepository,
  });

  final AgentRepository agentRepository;
  final CockpitRepository cockpitRepository;

  /// Clé KV du projet actif ; valeur vide = aucun projet actif.
  static const String activeProjectKey = 'app.activeProjectId';

  /// Clé KV de la configuration d'un projet.
  static String configKey(String projectId) => 'project.config.$projectId';

  /// Liste les projets Cockpit, en créant leur config par défaut si absente.
  Future<List<ProjectConfig>> listProjects() async {
    final projects = await cockpitRepository.listProjects();
    final configs = <ProjectConfig>[];
    for (final project in projects) {
      configs.add(await _loadOrCreate(project));
    }
    return configs;
  }

  /// Config d'un projet, ou null s'il n'existe pas dans le Cockpit.
  Future<ProjectConfig?> getProject(String id) async {
    final project = await _findProject(id);
    if (project == null) return null;
    return _loadOrCreate(project);
  }

  /// Écrit `project.config.<id>` et renvoie la config persistée telle quelle.
  Future<ProjectConfig> saveProject(ProjectConfig config) async {
    await agentRepository.setMemory(
      configKey(config.projectId),
      jsonEncode(config.toJson()),
    );
    return config;
  }

  /// Supprime le projet Cockpit, sa config KV et le pointeur de projet actif.
  ///
  /// [AgentRepository] n'expose pas de suppression de clé : la config est
  /// vidée (valeur vide), ce que tous les lecteurs traitent comme absente.
  Future<void> deleteProject(String id) async {
    await cockpitRepository.deleteProject(id);
    await agentRepository.setMemory(configKey(id), '');
    if (await activeProjectId() == id) {
      await setActiveProject(null);
    }
  }

  /// Identifiant du projet actif, ou null si aucun.
  Future<String?> activeProjectId() async {
    final raw = await agentRepository.getMemory(activeProjectKey);
    final value = raw?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  /// Définit (ou efface avec null/vide) le projet actif.
  Future<void> setActiveProject(String? id) async {
    final value = id?.trim() ?? '';
    await agentRepository.setMemory(activeProjectKey, value);
  }

  /// Config du projet actif, ou null s'il n'y en a pas.
  Future<ProjectConfig?> activeProject() async {
    final id = await activeProjectId();
    if (id == null) return null;
    return getProject(id);
  }

  Future<NoklyrProject?> _findProject(String id) async {
    final projects = await cockpitRepository.listProjects();
    for (final project in projects) {
      if (project.id == id) return project;
    }
    return null;
  }

  Future<ProjectConfig> _loadOrCreate(NoklyrProject project) async {
    final raw = await agentRepository.getMemory(configKey(project.id));
    if (raw == null || raw.trim().isEmpty) {
      final created = ProjectConfig.forProject(project);
      await saveProject(created);
      return created;
    }
    final config = _decode(raw, project);
    // Le nom vient du Cockpit (seul champ renommable côté table) ; la
    // DESCRIPTION vit dans le KV : `CockpitRepository` n'expose aucune mise à
    // jour, donc l'écraser ici effacerait la saisie de l'utilisateur.
    final described = (config.description ?? '').trim().isEmpty
        ? config.copyWith(description: project.description)
        : config;
    return described.copyWith(projectId: project.id, name: project.name);
  }

  ProjectConfig _decode(String raw, NoklyrProject project) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return ProjectConfig.fromJson(Map<String, dynamic>.from(decoded));
      }
    } on FormatException {
      // Payload corrompu : on repart de la config par défaut du projet.
    }
    return ProjectConfig.forProject(project);
  }
}
