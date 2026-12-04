import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  group('Cockpit Projects & AI-Generated Panels', () {
    late NoklyrDatabase db;
    late CockpitRepository cockpitRepo;
    late AgentRepository agentRepo;
    late LocalToolsRegistry registry;

    setUp(() {
      db = NoklyrDatabase.memory();
      cockpitRepo = CockpitRepository(database: db);
      agentRepo = AgentRepository(database: db);
      registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: agentRepo,
        cockpitRepository: cockpitRepo,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('AI tools can create a project and declarative KPI/Chart panels',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Claude',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);

      final createProj =
          catalog.firstWhere((t) => t.name == 'noklyr_create_project');
      final createPanel =
          catalog.firstWhere((t) => t.name == 'noklyr_create_panel');
      final listPanels =
          catalog.firstWhere((t) => t.name == 'noklyr_list_panels');

      await registry.executeTool(createProj, {
        'name': 'Noklyr SaaS',
        'description': 'Stripe + Prod infra',
      });

      await registry.executeTool(createPanel, {
        'project_name': 'Noklyr SaaS',
        'title': 'Monthly Recurring Revenue',
        'kind': 'kpi',
        'payload': {'value': '€4,820', 'delta': '+14.2%', 'note': 'Stripe live'},
      });

      final listed = jsonDecode(await registry.executeTool(listPanels, {}))
          as List<dynamic>;
      expect(listed.length, 1);
      expect((listed.first as Map)['title'], 'Monthly Recurring Revenue');

      final projects = await cockpitRepo.listProjects();
      final filtered = await cockpitRepo.listPanels(projectId: projects.single.id);
      expect(filtered.length, 1);
      expect(filtered.single.kind, DashboardPanelKind.kpi);
    });
  });
}
