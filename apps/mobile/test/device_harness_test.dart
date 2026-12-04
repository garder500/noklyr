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
  group('Lot B — Local Android Phone Harness', () {
    late NoklyrDatabase db;
    late AgentRepository agentRepo;
    late List<({String method, Map<String, dynamic>? args})> recordedCalls;
    late DeviceHarnessService fakeDeviceHarness;
    late LocalToolsRegistry registry;

    const deviceToolNames = <String>[
      'device_audit_overview',
      'device_list_apps',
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
      fakeDeviceHarness = DeviceHarnessService(
        invoker: (method, args) async {
          recordedCalls.add((method: method, args: args));
          return switch (method) {
            'getDeviceAudit' => {
                'device': 'Samsung SM-S921B',
                'androidRelease': '16',
                'securityPatch': '2026-11-01',
                'batteryPct': 84,
              },
            'listInstalledApps' => [
                {
                  'packageName': 'com.noklyr.app',
                  'appName': 'Noklyr',
                  'versionName': '1.0.0',
                  'sensitivePermissions': ['RECORD_AUDIO', 'READ_CALENDAR'],
                },
              ],
            'listFiles' => {
                'path': args?['path'] ?? '',
                'entries': [
                  {'name': 'report.txt', 'isDir': false, 'sizeBytes': 128},
                ],
              },
            'searchFiles' => [
                {
                  'path': 'Download/audit.log',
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
                'bytesWritten': 15,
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
            'getPermissionsStatus' => {
                'storageAllFiles': true,
                'calendarRead': true,
                'calendarWrite': true,
                'microphone': true,
                'notifications': true,
                'isDefaultAssistant': false,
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

    test('exposes all 9 device_* tools in catalog with localDevice source',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Anthropic',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final byName = {for (final t in catalog) t.name: t};

      for (final name in deviceToolNames) {
        expect(byName.containsKey(name), isTrue, reason: 'Missing $name');
        expect(byName[name]!.source, HarnessToolSource.localDevice);
      }

      // Code Mode catalog should also expose noklyr.device routes.
      final bindings = CodeModeCatalog.buildBindings(catalog);
      final deviceBindings = bindings.where((b) => b.namespace == 'noklyr.device');
      final routeTools = deviceBindings.map((b) => b.rawTool.name).toSet();
      for (final name in deviceToolNames) {
        expect(
          routeTools.contains(name),
          isTrue,
          reason: 'Missing Code Mode route for $name',
        );
      }
    });

    test('policy mode allows 7 read tools automatically and confirms 2 writes',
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
        'device_list_apps',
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
        expect(
          decision,
          EffectiveToolDecision.allow,
          reason: '$name should be auto-allowed in policy mode',
        );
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
        expect(
          decision,
          EffectiveToolDecision.confirm,
          reason: '$writeName should require confirmation in policy mode',
        );
      }
    });

    test('DeviceHarnessService.parseIsoToEpochMs handles ISO, seconds, ms', () {
      expect(DeviceHarnessService.parseIsoToEpochMs(null), isNull);
      expect(DeviceHarnessService.parseIsoToEpochMs('  '), isNull);

      final parsed = DeviceHarnessService.parseIsoToEpochMs(
        '2026-12-05T14:30:00Z',
      );
      expect(
        parsed,
        DateTime.parse('2026-12-05T14:30:00Z').millisecondsSinceEpoch,
      );

      // Unix seconds (< 10^11) are promoted to milliseconds.
      expect(
        DeviceHarnessService.parseIsoToEpochMs(1796481000),
        1796481000 * 1000,
      );
      // Epoch milliseconds stay unchanged.
      expect(
        DeviceHarnessService.parseIsoToEpochMs(1796481000123),
        1796481000123,
      );
    });

    test('executes all 9 device tools against injected DeviceHarnessService',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Anthropic',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final byName = {for (final t in catalog) t.name: t};

      final auditOut = jsonDecode(
        await registry.executeTool(byName['device_audit_overview']!, const {}),
      ) as Map<String, dynamic>;
      expect(auditOut['device'], 'Samsung SM-S921B');
      expect(auditOut['batteryPct'], 84);

      final appsOut = jsonDecode(
        await registry.executeTool(byName['device_list_apps']!, {
          'include_system': false,
          'query': 'noklyr',
          'limit': 25,
        }),
      ) as List<dynamic>;
      expect((appsOut.single as Map)['packageName'], 'com.noklyr.app');

      final listOut = jsonDecode(
        await registry.executeTool(byName['device_files_list']!, {
          'path': 'Download',
          'max_entries': 20,
        }),
      ) as Map<String, dynamic>;
      expect(listOut['path'], 'Download');

      final searchOut = jsonDecode(
        await registry.executeTool(byName['device_files_search']!, {
          'root_path': 'Download',
          'extension': 'log',
        }),
      ) as List<dynamic>;
      expect((searchOut.single as Map)['path'], 'Download/audit.log');

      final readOut = jsonDecode(
        await registry.executeTool(byName['device_files_read_text']!, {
          'path': 'Download/audit.log',
        }),
      ) as Map<String, dynamic>;
      expect(readOut['content'], contains('OK line 1'));

      final writeOut = jsonDecode(
        await registry.executeTool(byName['device_files_write_text']!, {
          'path': 'Documents/note.md',
          'content': '# Audit summary',
        }),
      ) as Map<String, dynamic>;
      expect(writeOut['status'], 'written');
      expect(writeOut['path'], 'Documents/note.md');

      final calsOut = jsonDecode(
        await registry.executeTool(byName['device_calendar_list']!, const {}),
      ) as List<dynamic>;
      expect((calsOut.single as Map)['displayName'], 'Personnel');

      final eventsOut = jsonDecode(
        await registry.executeTool(byName['device_calendar_events']!, {
          'start_iso': '2026-12-05T08:00:00Z',
          'end_iso': '2026-12-06T08:00:00Z',
        }),
      ) as List<dynamic>;
      expect((eventsOut.single as Map)['title'], 'Point Sécurité');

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
        createdOut['endMs'],
        DateTime.parse('2026-12-05T15:00:00Z').millisecondsSinceEpoch +
            45 * 60 * 1000,
      );

      expect(
        recordedCalls.map((c) => c.method).toList(),
        [
          'getDeviceAudit',
          'listInstalledApps',
          'listFiles',
          'searchFiles',
          'readTextFile',
          'writeTextFile',
          'listCalendars',
          'listCalendarEvents',
          'createCalendarEvent',
        ],
      );
    });

    test('validates required arguments for device_files_write_text & calendar',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Anthropic',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final byName = {for (final t in catalog) t.name: t};

      final missingTitle = await registry.executeTool(
        byName['device_calendar_create_event']!,
        {'start_iso': '2026-12-05T15:00:00Z'},
      );
      expect(missingTitle, startsWith('Error:'));

      final missingStart = await registry.executeTool(
        byName['device_calendar_create_event']!,
        {'title': 'Test'},
      );
      expect(missingStart, startsWith('Error:'));
      expect(recordedCalls, isEmpty);
    });
  });
}
