import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/soul/soul_service.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/soul/views/soul_editor_view.dart';

void main() {
  group('SoulService', () {
    late Directory wsDir;
    late WorkspaceStore workspace;
    late NoklyrDatabase db;
    late CockpitRepository cockpit;
    late AgentRepository agents;
    late SoulService service;

    setUp(() async {
      wsDir = await Directory.systemTemp.createTemp('noklyr_soul_test_');
      workspace = WorkspaceStore(rootDir: wsDir);
      await workspace.ensureInitialized();
      db = NoklyrDatabase.memory();
      cockpit = CockpitRepository(database: db);
      agents = AgentRepository(database: db);
      service = SoulService(workspace: workspace, cockpitRepository: cockpit);
    });

    tearDown(() async {
      await db.close();
      if (await wsDir.exists()) {
        await wsDir.delete(recursive: true);
      }
    });

    test('assembles 3-level SOUL cascade without duplicating assistant prompt in runtime section', () async {
      await service.writeGlobalSoul('# Global Identity\nAlways verify paths.');
      final project = await cockpit.createProject(
        name: 'Mobile Overhaul',
        description: 'Flutter VFS',
      );
      await service.writeProjectSoul(project, '# Project Rules\nCheck 360dp layout.');

      var ep = await agents.createEndpoint(
        label: 'Coder',
        baseUrl: 'https://api.example.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
        systemPrompt: 'Focus on Dart performance.',
      );
      ep = ep.copyWith(projectId: project.id);

      final assembled = await service.assemble(endpoint: ep);
      expect(assembled.globalSoul, contains('Always verify paths.'));
      expect(assembled.projectSoul, contains('Check 360dp layout.'));
      expect(assembled.assistantPrompt, 'Focus on Dart performance.');
      expect(assembled.projectName, 'Mobile Overhaul');
      expect(assembled.combinedPrompt, contains('## Global SOUL (/SOUL.md)'));
      expect(assembled.combinedPrompt, contains('## Project SOUL (Mobile Overhaul'));
      expect(assembled.combinedPrompt, contains('## Assistant Instructions'));
      expect(assembled.estimatedTokens, greaterThan(10));

      final runtimeSection = await service.buildSystemPromptSection(ep);
      expect(runtimeSection, contains('Always verify paths.'));
      expect(runtimeSection, contains('Check 360dp layout.'));
      expect(runtimeSection, isNot(contains('Focus on Dart performance.')));
    });

    test('supports resetGlobalSoul and clearProjectSoul', () async {
      final project = await cockpit.createProject(name: 'Alpha App');
      await service.writeGlobalSoul('Custom temporary soul');
      await service.writeProjectSoul(project, 'Project note');

      await service.resetGlobalSoul();
      expect(
        await service.readGlobalSoul(),
        WorkspaceStore.defaultSoulTemplate.trimRight(),
      );

      await service.clearProjectSoul(project);
      expect(await service.readProjectSoul(project), '');
    });

    test('caps oversized SOUL sections with omitted lines/bytes indicator in runtime prompt', () async {
      final giantLines = List.generate(
        500,
        (i) => 'Rule line $i: always preserve auditability and deterministic verification.',
      ).join('\n');
      await service.writeGlobalSoul(giantLines);

      final ep = await agents.createEndpoint(
        label: 'Coder',
        baseUrl: 'https://api.example.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
      );
      final section = await service.buildSystemPromptSection(ep);
      expect(section, isNotNull);
      expect(section!.length, lessThan(SoulService.maxGlobalSoulChars + 300));
      expect(section, contains('bytes omitted'));
    });

    testWidgets('SoulEditorView renders 3 tabs at 360dp width and 1.3x text scale without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.runAsync(() => cockpit.createProject(name: 'Infra Dashboard'));

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: SoulEditorView(
            soulService: service,
            cockpitRepository: cockpit,
          ),
        ),
      );
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (!tester.any(find.byType(CircularProgressIndicator))) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('/SOUL.md'), findsOneWidget);

      await tester.tap(find.text('Projet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
      expect(find.text('Infra Dashboard'), findsOneWidget);

      await tester.tap(find.text('Aperçu'));
      await tester.pump();
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 16));
        if (tester.any(find.textContaining('tokens'))) break;
      }
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('tokens'), findsOneWidget);
    });
  });
}
