import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/device_harness_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/share_intake_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/agent/views/agent_view.dart';

void main() {
  group('Lot 3 — Share Target (ACTION_SEND) to Agent Composer', () {
    test('SharedIntakePayload.composedText combines subject and text cleanly',
        () {
      const linkOnly = SharedIntakePayload(text: 'https://noklyr.dev');
      expect(linkOnly.composedText, 'https://noklyr.dev');

      const withSubj = SharedIntakePayload(
        subject: 'Rapport PDF',
        text: 'https://noklyr.dev/report',
      );
      expect(withSubj.composedText, 'Rapport PDF\nhttps://noklyr.dev/report');

      const duplicateSubj = SharedIntakePayload(
        subject: 'Noklyr',
        text: 'Découvrez Noklyr sur Android',
      );
      expect(duplicateSubj.composedText, 'Découvrez Noklyr sur Android');
    });

    test('ShareIntakeService consumes pending launch share cleanly', () async {
      Map<String, dynamic>? queued = {
        'subject': 'Log serveur',
        'text': 'Erreur 502 sur nginx',
        'files': [
          {
            'name': 'nginx.log',
            'mimeType': 'text/plain',
            'path': '/tmp/nginx.log',
            'isImage': false,
          },
        ],
      };

      final service = ShareIntakeService(
        invoker: (method, _) async {
          if (method == 'consumePendingShare') {
            final res = queued;
            queued = null;
            return res;
          }
          return null;
        },
      );
      addTearDown(service.dispose);

      await service.checkPendingShare();
      expect(service.pendingShare.value, isNotNull);

      final taken = service.takePendingShare();
      expect(taken, isNotNull);
      expect(taken!.composedText, 'Log serveur\nErreur 502 sur nginx');
      expect(taken.files.single.name, 'nginx.log');
      expect(service.takePendingShare(), isNull);
    });

    testWidgets(
      'AgentView pre-fills text and attaches shared file without auto-sending',
      (tester) async {
        final tmpDir = Directory.systemTemp.createTempSync('noklyr_share_');
        addTearDown(() {
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
        final sharedFile = File('${tmpDir.path}/notes.txt')
          ..writeAsStringSync('Contenu partagé test');

        final db = NoklyrDatabase.memory();
        addTearDown(db.close);
        final agentRepo = AgentRepository(database: db);
        final registry = LocalToolsRegistry(
          nodesRepository: NodesRepository(database: db),
          storageRepository: StorageRepository(database: db),
          agentRepository: agentRepo,
          deviceHarnessService: DeviceHarnessService(
            invoker: (_, _) async => const <String, dynamic>{},
          ),
        );
        final vm = AgentViewModel(repository: agentRepo, toolsRegistry: registry);
        addTearDown(vm.dispose);
        await vm.initialize();
        await vm.addEndpoint(
          label: 'Test Claude',
          baseUrl: 'https://api.anthropic.com',
          kind: AgentBackendKind.anthropic,
          model: 'claude-sonnet',
        );

        final shareService = ShareIntakeService(
          invoker: (method, _) async {
            if (method == 'consumePendingShare') {
              return {
                'subject': 'Analyse log',
                'text': 'Peux-tu vérifier ce fichier ?',
                'files': [
                  {
                    'name': 'notes.txt',
                    'mimeType': 'text/plain',
                    'path': sharedFile.path,
                    'isImage': false,
                  },
                ],
              };
            }
            return null;
          },
        );
        addTearDown(shareService.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: NoklyrTheme.dark(),
            home: AgentView(
              viewModel: vm,
              shareIntakeService: shareService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await shareService.checkPendingShare();
        await tester.pumpAndSettle();

        expect(
          find.text('Analyse log\nPeux-tu vérifier ce fichier ?'),
          findsOneWidget,
        );
        expect(find.text('notes.txt'), findsOneWidget);
        // Must NOT auto-send until user confirms/taps Send.
        expect(vm.messages, isEmpty);
      },
    );
  });
}
