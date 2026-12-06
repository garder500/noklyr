import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/harness/harness_engine.dart';
import 'package:noklyr/data/harness/harness_ports.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/services/agent_client_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/skills/skill_models.dart';
import 'package:noklyr/data/skills/skills_service.dart';
import 'package:noklyr/data/skills/zip_extractor.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/skills/views/skills_view.dart';

class _CaptureModels implements ModelGateway {
  final List<String?> suffixes = [];
  final List<List<AgentMessage>> histories = [];

  @override
  Stream<AgentStreamEvent> stream({
    required AgentEndpoint endpoint,
    required List<AgentMessage> history,
    required List<HarnessToolDefinition> tools,
    List<AgentAttachment> attachments = const [],
    String? systemPromptSuffix,
    int? maxTokensOverride,
  }) {
    suffixes.add(systemPromptSuffix);
    histories.add(history);
    return Stream.fromIterable(const [
      AgentTextDeltaEvent('done'),
      AgentDoneEvent(stopReason: 'end_turn'),
    ]);
  }

  @override
  Future<String> complete({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async =>
      'ok';

  @override
  Future<String> completeLocal({
    required AgentEndpoint endpoint,
    required String system,
    required String user,
  }) async =>
      'ok';
}

class _EmptyTools implements ToolHost {
  @override
  Future<List<HarnessToolDefinition>> catalog(AgentEndpoint endpoint) async =>
      const [];

  @override
  Future<EffectiveToolDecision> decide(
    AgentEndpoint endpoint,
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async =>
      EffectiveToolDecision.allow;

  @override
  Future<String> execute(
    HarnessToolDefinition tool,
    Map<String, dynamic> arguments,
  ) async =>
      '';

  @override
  List<String> get issues => const [];
}

void main() {
  group('parseSkillMarkdown & SkillsService', () {
    late Directory wsDir;
    late WorkspaceStore workspace;

    setUp(() async {
      wsDir = await Directory.systemTemp.createTemp('noklyr_skills_test_');
      workspace = WorkspaceStore(rootDir: wsDir);
      await workspace.ensureInitialized();
    });

    tearDown(() async {
      if (await wsDir.exists()) {
        await wsDir.delete(recursive: true);
      }
    });

    test('parses YAML frontmatter (inline & block lists) and missing-header fallback', () {
      final doc = parseSkillMarkdown(
        'deploy-check',
        '''---
name: "Deploy Check"
description: Vérifie l'état avant déploiement
allowed-tools: [fs_read, noklyr_ssh_exec_readonly]
tags:
  - infra
  - release
version: 1.2.0
---
# Steps
1. Check health endpoint.
''',
      );
      expect(doc.meta.slug, 'deploy-check');
      expect(doc.meta.name, 'Deploy Check');
      expect(doc.meta.description, 'Vérifie l\'état avant déploiement');
      expect(doc.meta.allowedTools, ['fs_read', 'noklyr_ssh_exec_readonly']);
      expect(doc.meta.tags, ['infra', 'release']);
      expect(doc.meta.version, '1.2.0');
      expect(doc.body, startsWith('# Steps'));

      final plain = parseSkillMarkdown('quick', '# Just a title\nSome text.');
      expect(plain.meta.name, 'quick');
      expect(plain.meta.description, 'Just a title');
    });

    test('builds progressive index, persists enabled toggles, and injects slash skill per turn', () async {
      final service = SkillsService(workspace: workspace);
      await service.installStarter('code-review');
      await service.installStarter('ssh-audit');
      await service.setEnabled('ssh-audit', false);

      final index = await service.buildPromptIndex();
      expect(index, contains('/skills/code-review/SKILL.md'));
      expect(index, isNot(contains('/skills/ssh-audit/SKILL.md')));

      final slash = await service.resolveSlashInvocation('/code-review lib/main.dart');
      expect(slash, isNotNull);
      expect(slash!.rawArgs, 'lib/main.dart');
      expect(slash.turnSuffix, contains('Active Skill Invocation: /code-review'));

      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final repo = AgentRepository(database: db);
      final ep = await repo.createEndpoint(
        label: 'Agent',
        baseUrl: 'https://api.example.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
      );
      final conv = await repo.createConversation(endpointId: ep.id, title: 't');
      final models = _CaptureModels();
      final engine = HarnessEngine(
        repository: repo,
        tools: _EmptyTools(),
        models: models,
        skillsContext: service.buildPromptIndex,
      );

      await engine
          .start(
            endpoint: ep,
            conversationId: conv.id,
            prompt: slash.cleanedPrompt,
            turnSystemSuffix: slash.turnSuffix,
          )
          .drain<void>();

      expect(models.suffixes.single, contains('## Available Skills'));
      expect(models.suffixes.single, contains('Active Skill Invocation: /code-review'));
      expect(models.histories.single.first.content, '[Skill /code-review] lib/main.dart');
    });

    test('progressive loading excludes SKILL.md body until invoked and enforces index budget', () async {
      final service = SkillsService(workspace: workspace);
      await service.importMarkdown(
        slug: 'deploy-prod',
        rawMarkdown: '''---
name: Deploy Prod
description: Déploie en toute sécurité avec rollback.
tags: [ops]
---
# Private Body Instructions
UNIQUE_SKILL_BODY_SENTINEL_XYZ_999
Step 1: verify SHA256.
''',
      );

      final index = await service.buildPromptIndex();
      expect(index, isNotNull);
      expect(index, contains('/skills/deploy-prod/SKILL.md'));
      expect(index, contains('Deploy Prod'));
      expect(index, isNot(contains('UNIQUE_SKILL_BODY_SENTINEL_XYZ_999')));

      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final repo = AgentRepository(database: db);
      final ep = await repo.createEndpoint(
        label: 'Agent',
        baseUrl: 'https://api.example.com',
        kind: AgentBackendKind.anthropic,
        model: 'claude-sonnet-4-6',
      );
      final conv = await repo.createConversation(endpointId: ep.id, title: 't');
      final models = _CaptureModels();
      final engine = HarnessEngine(
        repository: repo,
        tools: _EmptyTools(),
        models: models,
        skillsContext: service.buildPromptIndex,
      );

      // Normal prompt: body is NOT in system prompt.
      await engine
          .start(
            endpoint: ep,
            conversationId: conv.id,
            prompt: 'Bonjour',
          )
          .drain<void>();
      expect(models.suffixes[0], isNot(contains('UNIQUE_SKILL_BODY_SENTINEL_XYZ_999')));

      // Explicit slash invocation: body IS loaded for this turn only.
      final slash = await service.resolveSlashInvocation('/deploy-prod check');
      expect(slash, isNotNull);
      await engine
          .start(
            endpoint: ep,
            conversationId: conv.id,
            prompt: slash!.cleanedPrompt,
            turnSystemSuffix: slash.turnSuffix,
          )
          .drain<void>();
      expect(models.suffixes[1], contains('UNIQUE_SKILL_BODY_SENTINEL_XYZ_999'));

      // Subsequent normal turn: turn suffix cleared again.
      await engine
          .start(
            endpoint: ep,
            conversationId: conv.id,
            prompt: 'Autre question',
          )
          .drain<void>();
      expect(models.suffixes[2], isNot(contains('UNIQUE_SKILL_BODY_SENTINEL_XYZ_999')));

      // Many skills -> index stays bounded under maxPromptIndexChars with omitted indicator.
      for (var i = 0; i < 60; i++) {
        await service.importMarkdown(
          slug: 'skill-$i',
          rawMarkdown:
              '---\nname: Skill Number $i\ndescription: ${List.filled(140, 'd').join()}\n---\nBody $i',
        );
      }
      final boundedIndex = await service.buildPromptIndex();
      expect(boundedIndex!.length, lessThanOrEqualTo(SkillsService.maxPromptIndexChars));
      expect(boundedIndex, contains('omitted due to context budget'));
    });

    test('imports GitHub blob and tree directory URLs cleanly', () async {
      final client = MockClient((req) async {
        final u = req.url.toString();
        if (u ==
            'https://raw.githubusercontent.com/acme/skills/main/audit/SKILL.md') {
          return http.Response(
            '---\nname: Remote Audit\ndescription: Single file\n---\nCheck logs.',
            200,
          );
        }
        if (u ==
            'https://api.github.com/repos/acme/skills/contents/bundle?ref=main') {
          return http.Response(
            jsonEncode([
              {
                'type': 'file',
                'name': 'SKILL.md',
                'download_url':
                    'https://raw.githubusercontent.com/acme/skills/main/bundle/SKILL.md',
              },
              {
                'type': 'dir',
                'name': 'scripts',
                'url':
                    'https://api.github.com/repos/acme/skills/contents/bundle/scripts?ref=main',
              },
            ]),
            200,
          );
        }
        if (u ==
            'https://api.github.com/repos/acme/skills/contents/bundle/scripts?ref=main') {
          return http.Response(
            jsonEncode([
              {
                'type': 'file',
                'name': 'run.py',
                'download_url':
                    'https://raw.githubusercontent.com/acme/skills/main/bundle/scripts/run.py',
              },
            ]),
            200,
          );
        }
        if (u.endsWith('/bundle/SKILL.md')) {
          return http.Response(
            '---\nname: Bundle Skill\ndescription: Multi file\n---\nRun script.',
            200,
          );
        }
        if (u.endsWith('/bundle/scripts/run.py')) {
          return http.Response('print("ok")', 200);
        }
        return http.Response('Not found: $u', 404);
      });

      final service = SkillsService(workspace: workspace, httpClient: client);

      final blobSkill = await service.importFromUrl(
        'https://github.com/acme/skills/blob/main/audit/SKILL.md',
      );
      expect(blobSkill.meta.slug, 'audit');
      expect(blobSkill.meta.name, 'Remote Audit');

      final treeSkill = await service.importFromUrl(
        'https://github.com/acme/skills/tree/main/bundle',
      );
      expect(treeSkill.meta.slug, 'bundle');
      expect(treeSkill.auxiliaryFiles, contains('scripts/run.py'));
    });

    test('imports ZIP bundle with auxiliary files and rejects Zip-Slip traversal', () async {
      final service = SkillsService(workspace: workspace);

      final goodZip = ZipExtractor.buildStoredZip({
        'perf-skill/SKILL.md': utf8.encode(
          '---\nname: Perf Tuning\ndescription: Profile CPU\n---\nUse perf.\n',
        ),
        'perf-skill/scripts/bench.sh': utf8.encode('#!/bin/sh\necho bench\n'),
      });
      final imported = await service.importFromZipBytes(goodZip);
      expect(imported.meta.slug, 'perf-skill');
      expect(imported.meta.name, 'Perf Tuning');
      expect(imported.auxiliaryFiles, contains('scripts/bench.sh'));

      final slipZip = ZipExtractor.buildStoredZip({
        'SKILL.md': utf8.encode('---\nname: Evil\ndescription: Bad\n---\nx'),
        '../../outside.txt': utf8.encode('pwned'),
      });
      expect(
        () => service.importFromZipBytes(slipZip),
        throwsA(isA<FormatException>()),
      );
    });

    testWidgets('SkillsView renders starters and installed toggles without overflow at 360dp 1.3x', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final service = SkillsService(workspace: workspace);
      await tester.runAsync(() => service.installStarter('code-review'));

      await tester.pumpWidget(
        MaterialApp(
          theme: NoklyrTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: SkillsView(skillsService: service),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump();
        if (!tester.any(find.byType(CircularProgressIndicator))) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Code Review'), findsWidgets);
    });
  });
}
