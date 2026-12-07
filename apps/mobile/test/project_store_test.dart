import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/projects/project_config.dart';
import 'package:noklyr/data/projects/project_store.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/tools/tool_access.dart';
import 'package:noklyr/data/tools/tool_rules.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  late NoklyrDatabase db;
  late AgentRepository agentRepository;
  late CockpitRepository cockpitRepository;
  late ProjectStore store;

  setUp(() {
    db = NoklyrDatabase.memory();
    agentRepository = AgentRepository(database: db);
    cockpitRepository = CockpitRepository(database: db);
    store = ProjectStore(
      agentRepository: agentRepository,
      cockpitRepository: cockpitRepository,
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('ProjectStore', () {
    test('listProjects crée la config par défaut à la volée', () async {
      final project = await cockpitRepository.createProject(
        name: 'Refonte Éclair',
        description: 'Migration du back-office',
      );

      final configs = await store.listProjects();
      expect(configs, hasLength(1));
      final config = configs.single;
      expect(config.projectId, project.id);
      expect(config.slug, 'refonte-eclair');
      expect(config.name, 'Refonte Éclair');
      expect(config.description, 'Migration du back-office');
      expect(
        config.policyForCategory(ToolAccessCategory.read),
        ToolPolicy.auto,
      );
      expect(
        config.policyForCategory(ToolAccessCategory.write),
        ToolPolicy.confirm,
      );
      expect(
        config.policyForCategory(ToolAccessCategory.exec),
        ToolPolicy.confirm,
      );

      // Persistée immédiatement.
      expect(await agentRepository.getMemory(ProjectStore.configKey(project.id)),
          isNotNull);
      // Deuxième lecture : pas de doublon.
      expect(await store.listProjects(), hasLength(1));
    });

    test('saveProject fait un aller-retour de tous les champs', () async {
      final project = await cockpitRepository.createProject(name: 'Alpha');
      final config = ProjectConfig(
        projectId: project.id,
        slug: 'alpha',
        name: project.name,
        description: project.description,
        soul: 'Tu es un assistant de projet.',
        executionMode: AgentExecutionMode.ask,
        toolMode: ToolCallingMode.plan,
        sshNodeIds: const ['node-1', 'node-2'],
        s3ProfileIds: const ['s3-1'],
        companionScopes: const [
          CompanionScope(
            peerId: 'peer-1',
            project: 'alpha',
            paths: ['/srv/alpha', '/home/jeremy/alpha'],
          ),
        ],
        mcpServerIds: const ['srv-github'],
        mcpToolAllowlist: const {
          'srv-github': ['list_issues', 'get_issue'],
        },
        categoryPolicies: const {
          ToolAccessCategory.read: ToolPolicy.auto,
          ToolAccessCategory.write: ToolPolicy.confirm,
          ToolAccessCategory.exec: ToolPolicy.deny,
        },
        rules: [
          ToolRule(
            id: 'rule-1',
            scope: RuleScope.project,
            projectId: project.id,
            match: RuleMatch.prefix,
            pattern: 'mcp__github__',
            category: ToolAccessCategory.read,
            policy: ToolPolicy.auto,
          ),
        ],
        disabledNativeToolGroups: const {
          NativeToolGroup.web,
          NativeToolGroup.s3,
        },
        updatedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
      );

      await store.saveProject(config);
      final reloaded = await store.getProject(project.id);
      expect(reloaded, isNotNull);
      final value = reloaded!;

      expect(value.projectId, config.projectId);
      expect(value.disabledNativeToolGroups, {
        NativeToolGroup.web,
        NativeToolGroup.s3,
      });
      expect(value.slug, 'alpha');
      expect(value.name, 'Alpha');
      expect(value.soul, 'Tu es un assistant de projet.');
      expect(value.executionMode, AgentExecutionMode.ask);
      expect(value.toolMode, ToolCallingMode.plan);
      expect(value.sshNodeIds, ['node-1', 'node-2']);
      expect(value.s3ProfileIds, ['s3-1']);
      expect(value.companionScopes, hasLength(1));
      expect(value.companionScopes.single.peerId, 'peer-1');
      expect(value.companionScopes.single.project, 'alpha');
      expect(value.companionScopes.single.paths, [
        '/srv/alpha',
        '/home/jeremy/alpha',
      ]);
      expect(value.mcpServerIds, ['srv-github']);
      expect(value.mcpToolAllowlist['srv-github'], [
        'list_issues',
        'get_issue',
      ]);
      expect(value.policyForCategory(ToolAccessCategory.exec), ToolPolicy.deny);
      expect(value.rules, hasLength(1));
      expect(value.rules.single.id, 'rule-1');
      expect(value.rules.single.scope, RuleScope.project);
      expect(value.rules.single.projectId, project.id);
      expect(value.rules.single.match, RuleMatch.prefix);
      expect(value.rules.single.pattern, 'mcp__github__');
      expect(value.rules.single.category, ToolAccessCategory.read);
      expect(value.rules.single.policy, ToolPolicy.auto);
      expect(value.updatedAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
    });

    test('la description saisie survit au rechargement', () async {
      // `ProjectsTable` ne porte pas la description éditable : elle vit dans
      // le KV et ne doit pas être écrasée par la ligne Cockpit.
      // La ligne Cockpit porte déjà une description : c'est le cas où
      // l'ancien code écrasait la saisie de l'utilisateur.
      final project = await cockpitRepository.createProject(
        name: 'Alpha',
        description: 'Description cockpit',
      );
      final base = await store.getProject(project.id);
      await store.saveProject(
        base!.copyWith(description: 'Refonte du site vitrine'),
      );

      final reloaded = await store.getProject(project.id);
      expect(reloaded!.description, 'Refonte du site vitrine');
    });

    test('getProject renvoie null pour un identifiant inconnu', () async {
      expect(await store.getProject('inconnu'), isNull);
    });

    test('deleteProject nettoie la config et le projet actif', () async {
      final project = await cockpitRepository.createProject(name: 'Beta');
      await store.saveProject(
        ProjectConfig.forProject(project),
      );
      await store.setActiveProject(project.id);
      expect(await store.activeProjectId(), project.id);

      await store.deleteProject(project.id);

      expect(await store.getProject(project.id), isNull);
      expect(await cockpitRepository.listProjects(), isEmpty);
      expect(
        await agentRepository.getMemory(ProjectStore.configKey(project.id)),
        anyOf(isNull, isEmpty),
      );
      expect(await store.activeProjectId(), isNull);
      expect(await store.activeProject(), isNull);
    });

    test('activeProjectId / setActiveProject gèrent la valeur vide', () async {
      final project = await cockpitRepository.createProject(name: 'Gamma');
      await store.saveProject(ProjectConfig.forProject(project));

      expect(await store.activeProjectId(), isNull);
      await store.setActiveProject(project.id);
      expect(await store.activeProjectId(), project.id);
      final active = await store.activeProject();
      expect(active?.projectId, project.id);

      await store.setActiveProject('   ');
      expect(await store.activeProjectId(), isNull);
      await store.setActiveProject(project.id);
      await store.setActiveProject(null);
      expect(await store.activeProjectId(), isNull);
      expect(
        await agentRepository.getMemory(ProjectStore.activeProjectKey),
        '',
      );
    });

    test('allowsMcpTool respecte serveur activé et allowlist', () async {
      final config = ProjectConfig(
        projectId: 'p1',
        slug: 'p1',
        name: 'P1',
        mcpServerIds: const ['srv-github'],
        mcpToolAllowlist: const {
          'srv-github': ['list_issues'],
        },
      );
      expect(config.allowsMcpTool('srv-github', 'list_issues'), isTrue);
      expect(config.allowsMcpTool('srv-github', 'delete_repo'), isFalse);
      expect(config.allowsMcpTool('srv-other', 'list_issues'), isFalse);

      final open = ProjectConfig(
        projectId: 'p2',
        slug: 'p2',
        name: 'P2',
        mcpServerIds: const ['srv-github'],
      );
      expect(open.allowsMcpTool('srv-github', 'delete_repo'), isTrue);
      expect(open.allowsMcpTool('srv-github', 'anything'), isTrue);

      final emptyEntry = ProjectConfig(
        projectId: 'p3',
        slug: 'p3',
        name: 'P3',
        mcpServerIds: const ['srv-github'],
        mcpToolAllowlist: const {'srv-github': []},
      );
      expect(emptyEntry.allowsMcpTool('srv-github', 'anything'), isTrue);
    });
  });

  group('ProjectConfig JSON', () {
    test('aller-retour JSON complet', () {
      final config = ProjectConfig(
        projectId: 'p1',
        slug: 'mon-projet',
        name: 'Mon Projet',
        description: 'Desc',
        soul: 'SOUL',
        executionMode: AgentExecutionMode.auto,
        toolMode: ToolCallingMode.classic,
        sshNodeIds: const ['n1'],
        s3ProfileIds: const ['s1'],
        companionScopes: const [
          CompanionScope(peerId: 'peer', project: 'mon-projet', paths: ['/x']),
        ],
        mcpServerIds: const ['mcp-1'],
        mcpToolAllowlist: const {
          'mcp-1': ['a', 'b'],
        },
        categoryPolicies: const {
          ToolAccessCategory.read: ToolPolicy.auto,
          ToolAccessCategory.write: ToolPolicy.auto,
          ToolAccessCategory.exec: ToolPolicy.confirm,
        },
        rules: [
          ToolRule(
            id: 'r',
            match: RuleMatch.category,
            pattern: 'read',
            policy: ToolPolicy.auto,
          ),
        ],
        updatedAt: DateTime.utc(2026, 2, 3, 4, 5, 6),
      );

      final decoded = ProjectConfig.fromJson(
        jsonDecode(jsonEncode(config.toJson())) as Map<String, dynamic>,
      );
      expect(decoded.projectId, 'p1');
      expect(decoded.slug, 'mon-projet');
      expect(decoded.name, 'Mon Projet');
      expect(decoded.description, 'Desc');
      expect(decoded.soul, 'SOUL');
      expect(decoded.executionMode, AgentExecutionMode.auto);
      expect(decoded.toolMode, ToolCallingMode.classic);
      expect(decoded.sshNodeIds, ['n1']);
      expect(decoded.s3ProfileIds, ['s1']);
      expect(decoded.companionScopes.single.paths, ['/x']);
      expect(decoded.mcpServerIds, ['mcp-1']);
      expect(decoded.mcpToolAllowlist['mcp-1'], ['a', 'b']);
      expect(decoded.policyForCategory(ToolAccessCategory.write),
          ToolPolicy.auto);
      expect(decoded.rules.single.match, RuleMatch.category);
      expect(decoded.updatedAt, DateTime.utc(2026, 2, 3, 4, 5, 6));
    });

    test('fromJson tolère un JSON incomplet', () {
      final decoded = ProjectConfig.fromJson(const <String, dynamic>{});
      expect(decoded.projectId, '');
      expect(decoded.policyForCategory(ToolAccessCategory.read),
          ToolPolicy.auto);
      expect(decoded.rules, isEmpty);
      expect(decoded.mcpToolAllowlist, isEmpty);
    });

    test('slugify produit un slug stable', () {
      expect(ProjectConfig.slugify('Refonte Éclair'), 'refonte-eclair');
      expect(ProjectConfig.slugify('  Cœur & Âme  '), 'coeur-ame');
      expect(ProjectConfig.slugify('---'), 'projet');
      expect(ProjectConfig.slugify('ABC_123'), 'abc-123');
    });
  });
}