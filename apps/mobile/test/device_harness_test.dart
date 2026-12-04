import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/harness/code_mode/code_mode_catalog.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/device_harness_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

void main() {
  group('Lot 1 — Play Store Safe SAF Storage & Modular Domain Cockpit', () {
    late NoklyrDatabase db;
    late AgentRepository agentRepo;
    late List<({String method, Map<String, dynamic>? args})> recordedCalls;
    late List<Map<String, dynamic>> safFoldersState;
    late bool calendarReadState;
    late bool calendarWriteState;
    late Map<String, bool> domainOverridesState;
    late DeviceHarnessService fakeDeviceHarness;
    late LocalToolsRegistry registry;

    const lot1ToolNames = <String>[
      'device_audit_overview',
      'device_files_roots',
      'device_files_list',
      'device_files_search',
      'device_files_read_text',
      'device_files_write_text',
      'device_calendar_list',
      'device_calendar_events',
      'device_calendar_create_event',
    ];

    setUp(() {
      db = NoklyrDatabase.memory();
      agentRepo = AgentRepository(database: db);
      recordedCalls = [];
      safFoldersState = [
        {
          'uri': 'content://com.android.externalstorage.documents/tree/primary%3ADocuments',
          'label': 'Documents',
          'docId': 'primary:Documents',
          'writable': true,
        },
      ];
      calendarReadState = true;
      calendarWriteState = true;
      domainOverridesState = {
        for (final d in DeviceHarnessDomain.values) d.key: true,
      };

      fakeDeviceHarness = DeviceHarnessService(
        invoker: (method, args) async {
          recordedCalls.add((method: method, args: args));
          return switch (method) {
            'getPermissionsStatus' => {
                'safFolders': safFoldersState,
                'calendarRead': calendarReadState,
                'calendarWrite': calendarWriteState,
                'contactsRead': false,
                'contactsWrite': false,
                'location': false,
                'microphone': true,
                'camera': true,
                'notifications': true,
                'isDefaultAssistant': false,
                'domainOverrides': domainOverridesState,
              },
            'setDomainEnabled' => () {
                final key = args?['domain']?.toString() ?? '';
                if (key.isNotEmpty) {
                  domainOverridesState[key] = args?['enabled'] == true;
                }
                return {
                  'safFolders': safFoldersState,
                  'calendarRead': calendarReadState,
                  'calendarWrite': calendarWriteState,
                  'domainOverrides': domainOverridesState,
                };
              }(),
            'listSafFolders' => safFoldersState,
            'getDeviceAudit' => {
                'device': {'model': 'SM-S921B', 'androidVersion': '16'},
                'battery': {'levelPercent': 84, 'isCharging': false},
              },
            'listFiles' => {
                'path': args?['path'] ?? 'Documents',
                'entries': [
                  {
                    'name': 'report.txt',
                    'path': 'Documents/report.txt',
                    'isDir': false,
                    'sizeBytes': 128,
                  },
                ],
              },
            'searchFiles' => [
                {
                  'name': 'audit.log',
                  'path': 'Documents/audit.log',
                  'sizeBytes': 2048,
                },
              ],
            'readTextFile' => {
                'path': args?['path'] ?? '',
                'content': 'OK line 1\nOK line 2',
                'truncated': false,
              },
            'writeTextFile' => {
                'status': 'written',
                'path': args?['path'] ?? '',
                'sizeBytes': 15,
              },
            'listCalendars' => [
                {
                  'id': 1,
                  'displayName': 'Personnel',
                  'accountName': 'jeremy@example.com',
                },
              ],
            'listCalendarEvents' => [
                {
                  'id': 42,
                  'title': 'Point Sécurité',
                  'startMs': args?['startMs'] ?? 0,
                  'endMs': args?['endMs'] ?? 0,
                },
              ],
            'createCalendarEvent' => {
                'status': 'created',
                'eventId': 99,
                'title': args?['title'],
                'startMs': args?['startMs'],
                'endMs': args?['endMs'],
              },
            _ => <String, dynamic>{},
          };
        },
      );
      registry = LocalToolsRegistry(
        nodesRepository: NodesRepository(database: db),
        storageRepository: StorageRepository(database: db),
        agentRepository: agentRepo,
        deviceHarnessService: fakeDeviceHarness,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('exposes Play-safe tools (without device_list_apps) when permitted',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Anthropic',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final byName = {for (final t in catalog) t.name: t};

      expect(byName.containsKey('device_list_apps'), isFalse);

      for (final name in lot1ToolNames) {
        expect(byName.containsKey(name), isTrue, reason: 'Missing $name');
        expect(byName[name]!.source, HarnessToolSource.localDevice);
      }

      final bindings = CodeModeCatalog.buildBindings(catalog);
      final routeTools = bindings
          .where((b) => b.namespace == 'noklyr.device')
          .map((b) => b.rawTool.name)
          .toSet();
      for (final name in lot1ToolNames) {
        expect(
          routeTools.contains(name),
          isTrue,
          reason: 'Missing Code Mode route for $name',
        );
      }
    });

    test('Smart Defaults & kill-switch dynamically hide disabled/unpermitted domains',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'OpenAI',
        baseUrl: 'https://api.openai.com',
        kind: AgentBackendKind.openAiCompatible,
      );

      // With zero SAF folders and no Calendar permission: private domains hidden,
      // while non-private audit remains visible.
      safFoldersState = [];
      calendarReadState = false;
      calendarWriteState = false;
      final minCatalog = await registry.buildToolCatalog(ep);
      final minNames = minCatalog.map((t) => t.name).toSet();
      expect(minNames.contains('device_audit_overview'), isTrue);
      expect(minNames.contains('device_files_list'), isFalse);
      expect(minNames.contains('device_files_roots'), isFalse);
      expect(minNames.contains('device_calendar_events'), isFalse);

      // Restore permissions, then toggle `files` domain OFF via kill-switch.
      safFoldersState = [
        {
          'uri': 'content://com.android.externalstorage.documents/tree/primary%3ADocuments',
          'label': 'Documents',
          'writable': true,
        },
      ];
      calendarReadState = true;
      domainOverridesState['files'] = false;

      final maskedCatalog = await registry.buildToolCatalog(ep);
      final maskedNames = maskedCatalog.map((t) => t.name).toSet();
      expect(maskedNames.contains('device_files_list'), isFalse);
      expect(maskedNames.contains('device_files_roots'), isFalse);
      expect(maskedNames.contains('device_calendar_events'), isTrue);
      expect(maskedNames.contains('device_audit_overview'), isTrue);
    });

    test('policy mode allows read tools automatically and confirms writes',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'OpenAI',
        baseUrl: 'https://api.openai.com',
        kind: AgentBackendKind.openAiCompatible,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final byName = {for (final t in catalog) t.name: t};

      const readTools = [
        'device_audit_overview',
        'device_files_roots',
        'device_files_list',
        'device_files_search',
        'device_files_read_text',
        'device_calendar_list',
        'device_calendar_events',
      ];
      for (final name in readTools) {
        final decision = await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: byName[name]!,
          arguments: const {},
        );
        expect(decision, EffectiveToolDecision.allow, reason: name);
      }

      for (final writeName in const [
        'device_files_write_text',
        'device_calendar_create_event',
      ]) {
        final decision = await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: byName[writeName]!,
          arguments: const {},
        );
        expect(decision, EffectiveToolDecision.confirm, reason: writeName);
      }
    });

    test('executes device_files_roots and SAF file/calendar tools', () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Anthropic',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final byName = {for (final t in catalog) t.name: t};

      final rootsOut = jsonDecode(
        await registry.executeTool(byName['device_files_roots']!, const {}),
      ) as List<dynamic>;
      expect((rootsOut.single as Map)['label'], 'Documents');

      final listOut = jsonDecode(
        await registry.executeTool(byName['device_files_list']!, {
          'path': 'Documents',
          'max_entries': 20,
        }),
      ) as Map<String, dynamic>;
      expect(listOut['path'], 'Documents');

      final writeOut = jsonDecode(
        await registry.executeTool(byName['device_files_write_text']!, {
          'path': 'Documents/note.md',
          'content': '# SAF note',
        }),
      ) as Map<String, dynamic>;
      expect(writeOut['status'], 'written');

      final createdOut = jsonDecode(
        await registry.executeTool(byName['device_calendar_create_event']!, {
          'title': 'Déploiement Noklyr',
          'start_iso': '2026-12-05T15:00:00Z',
          'duration_minutes': 45,
          'location': 'Paris',
        }),
      ) as Map<String, dynamic>;
      expect(createdOut['status'], 'created');
      expect(createdOut['title'], 'Déploiement Noklyr');

      expect(
        recordedCalls.map((c) => c.method).toList(),
        containsAll([
          'getPermissionsStatus',
          'listSafFolders',
          'listFiles',
          'writeTextFile',
          'createCalendarEvent',
        ]),
      );
    });
  });
}
