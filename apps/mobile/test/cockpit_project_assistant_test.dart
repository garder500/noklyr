import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Projets comme entité de plein droit : rattachement assistant → projet
/// persistant, renommage, puis détachement (jamais de suppression
/// d'assistant) à la suppression du projet. Aucune UI montée ici.
void main() {
  late NoklyrDatabase db;
  late AgentRepository agents;
  late CockpitRepository cockpit;

  setUp(() {
    db = NoklyrDatabase.memory();
    agents = AgentRepository(database: db);
    cockpit = CockpitRepository(database: db);
  });

  tearDown(() async {
    await db.close();
  });

  test('endpoint keeps its projectId and survives rename/delete of the project', () async {
    final projet = await cockpit.createProject(
      name: '  Noklyr SaaS  ',
      description: 'Infra prod',
    );
    expect(projet.name, 'Noklyr SaaS');
    expect(projet.description, 'Infra prod');

    final other = await cockpit.createProject(name: 'Client B');

    final cree = await agents.createEndpoint(
      label: 'Assistant SaaS',
      baseUrl: 'https://api.example.com',
      kind: AgentBackendKind.openAiCompatible,
      projectId: projet.id,
    );
    expect(cree.projectId, projet.id);

    // Relecture depuis la base (mapper + colonne drift).
    final relu = (await agents.listEndpoints()).single;
    expect(relu.projectId, projet.id);

    // Déplacement vers un autre projet.
    await agents.updateEndpoint(relu.copyWith(projectId: other.id));
    expect((await agents.listEndpoints()).single.projectId, other.id);

    // Détachement explicite (projectId null).
    await agents.updateEndpoint(
      (await agents.listEndpoints()).single.copyWith(clearProjectId: true),
    );
    expect((await agents.listEndpoints()).single.projectId, isNull);

    // Renommage du projet : le rattachement de l'assistant ne bouge pas.
    await agents.updateEndpoint(
      (await agents.listEndpoints()).single.copyWith(projectId: projet.id),
    );
    await cockpit.renameProject(projet.id, ' Noklyr Cloud ');
    final renomme = (await cockpit.listProjects())
        .firstWhere((p) => p.id == projet.id);
    expect(renomme.name, 'Noklyr Cloud');
    expect((await agents.listEndpoints()).single.projectId, projet.id);

    // Suppression : le projet part, l'assistant reste, détaché.
    await cockpit.deleteProject(projet.id);
    expect(
      (await cockpit.listProjects()).map((p) => p.id),
      isNot(contains(projet.id)),
    );
    final survivant = (await agents.listEndpoints()).single;
    expect(survivant.id, cree.id);
    expect(survivant.projectId, isNull);
  });

  test('renaming with a blank name is a no-op', () async {
    final projet = await cockpit.createProject(name: 'Initial');
    await cockpit.renameProject(projet.id, '   ');
    expect(
      (await cockpit.listProjects()).firstWhere((p) => p.id == projet.id).name,
      'Initial',
    );
  });

  test('createEndpoint without projectId leaves the assistant unattached', () async {
    final ep = await agents.createEndpoint(
      label: 'Libre',
      baseUrl: 'https://x',
      kind: AgentBackendKind.anthropic,
    );
    expect(ep.projectId, isNull);
    expect((await agents.listEndpoints()).single.projectId, isNull);
  });
}
