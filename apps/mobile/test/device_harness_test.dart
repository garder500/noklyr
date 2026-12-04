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
  group('Lot 1 & 2 — Play-Store-Safe Android Phone Harness', () {
    late NoklyrDatabase db;
    late AgentRepository agentRepo;
    late List<({String method, Map<String, dynamic>? args})> recordedCalls;
    late List<Map<String, dynamic>> safFoldersState;
    late bool calendarReadState;
    late bool calendarWriteState;
    late bool contactsReadState;
    late bool contactsWriteState;
    late bool locationState;
    late Map<String, bool> domainOverridesState;
    late DeviceHarnessService fakeDeviceHarness;
    late LocalToolsRegistry registry;

    const readTools = <String>[
      'device_audit_overview',
      'device_files_roots',
      'device_files_list',
      'device_files_search',
      'device_files_read_text',
      'device_calendar_list',
      'device_calendar_events',
      'device_calendar_search',
      'device_calendar_free_slots',
      'device_contacts_search',
      'device_location_current',
      'device_clipboard_read',
      'device_vision_ocr',
      'device_vision_scan_qr',
      'device_vision_extract_entities',
    ];

    const confirmTools = <String>[
      'device_files_write_text',
      'device_calendar_create_event',
      'device_calendar_update_event',
      'device_calendar_delete_event',
      'device_contacts_upsert',
      'device_clipboard_write',
      'device_set_alarm',
      'device_set_timer',
      'device_set_flashlight',
      'device_set_volume',
      'device_open_action',
      'device_vision_generate_qr',
    ];

    const allDeviceTools = <String>[...readTools, ...confirmTools];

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
      contactsReadState = true;
      contactsWriteState = true;
      locationState = true;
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
                'contactsRead': contactsReadState,
                'contactsWrite': contactsWriteState,
                'location': locationState,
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
                  'contactsRead': contactsReadState,
                  'contactsWrite': contactsWriteState,
                  'location': locationState,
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
                  'eventId': 42,
                  'title': 'Point Sécurité',
                  'startMs': DateTime(2026, 12, 5, 10, 0).millisecondsSinceEpoch,
                  'endMs': DateTime(2026, 12, 5, 11, 0).millisecondsSinceEpoch,
                  'allDay': false,
                },
              ],
            'searchCalendarEvents' => [
                {
                  'eventId': 42,
                  'title': 'Point Sécurité',
                },
              ],
            'createCalendarEvent' => {
                'status': 'created',
                'eventId': 99,
                'title': args?['title'],
                'startMs': args?['startMs'],
                'endMs': args?['endMs'],
              },
            'updateCalendarEvent' => {
                'status': 'updated',
                'eventId': args?['eventId'],
                'updatedRows': 1,
              },
            'deleteCalendarEvent' => {
                'status': 'deleted',
                'eventId': args?['eventId'],
                'deletedRows': 1,
              },
            'searchContacts' => [
                {
                  'contactId': 7,
                  'displayName': 'Alice Martin',
                  'phones': ['+33612345678'],
                  'emails': ['alice@example.com'],
                  'organization': 'Noklyr',
                },
              ],
            'upsertContact' => {
                'status': 'created',
                'contactId': 10,
                'displayName': args?['displayName'],
              },
            'getCurrentLocation' => {
                'lat': 48.8566,
                'lng': 2.3522,
                'city': 'Paris',
                'country': 'France',
              },
            'readClipboard' => {
                'text': 'https://noklyr.dev',
                'hasText': true,
              },
            'writeClipboard' => {
                'status': 'copied',
                'length': (args?['text']?.toString() ?? '').length,
              },
            'setAlarm' => {
                'status': 'launched',
                'hour': args?['hour'],
                'minutes': args?['minutes'],
              },
            'setTimer' => {
                'status': 'launched',
                'seconds': args?['seconds'],
              },
            'setFlashlight' => {
                'status': 'ok',
                'enabled': args?['enabled'],
              },
            'setVolume' => {
                'status': 'ok',
                'stream': args?['stream'],
                'percent': args?['percent'],
              },
            'openAction' => {
                'status': 'opened',
                'kind': args?['kind'],
                'target': args?['target'],
              },
            'visionOcr' => {
                'text': 'Facture #421 - Total 49.90 EUR',
                'blockCount': 2,
              },
            'visionScanQr' => [
                {
                  'rawValue': 'https://noklyr.dev/qr',
                  'displayValue': 'https://noklyr.dev/qr',
                },
              ],
            'visionExtractEntities' => [
                {
                  'type': 'email',
                  'text': 'contact@noklyr.dev',
                },
              ],
            'visionGenerateQr' => {
                'status': 'written',
                'path': args?['outputPath'] ?? 'Documents/qr.png',
                'sizeBytes': 1024,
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

    test('exposes all 27 Play-safe tools & Code Mode bindings (no device_list_apps)',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Anthropic',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final byName = {for (final t in catalog) t.name: t};

      expect(byName.containsKey('device_list_apps'), isFalse);

      for (final name in allDeviceTools) {
        expect(byName.containsKey(name), isTrue, reason: 'Missing $name');
        expect(byName[name]!.source, HarnessToolSource.localDevice);
      }

      final bindings = CodeModeCatalog.buildBindings(catalog);
      final routeTools = bindings
          .where((b) => b.namespace == 'noklyr.device')
          .map((b) => b.rawTool.name)
          .toSet();
      for (final name in allDeviceTools) {
        expect(
          routeTools.contains(name),
          isTrue,
          reason: 'Missing Code Mode route for $name',
        );
      }
    });

    test('Smart Defaults & kill-switch mask unpermitted or disabled domains',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'OpenAI',
        baseUrl: 'https://api.openai.com',
        kind: AgentBackendKind.openAiCompatible,
      );

      // Zero private permissions granted: non-private domains remain visible.
      safFoldersState = [];
      calendarReadState = false;
      calendarWriteState = false;
      contactsReadState = false;
      contactsWriteState = false;
      locationState = false;

      final minCatalog = await registry.buildToolCatalog(ep);
      final minNames = minCatalog.map((t) => t.name).toSet();
      expect(minNames.contains('device_audit_overview'), isTrue);
      expect(minNames.contains('device_set_alarm'), isTrue);
      expect(minNames.contains('device_vision_ocr'), isTrue);
      expect(minNames.contains('device_files_list'), isFalse);
      expect(minNames.contains('device_calendar_events'), isFalse);
      expect(minNames.contains('device_contacts_search'), isFalse);
      expect(minNames.contains('device_location_current'), isFalse);

      // Grant contacts & location, then cut system & contacts via kill-switch.
      contactsReadState = true;
      locationState = true;
      domainOverridesState['contacts'] = false;
      domainOverridesState['system'] = false;

      final maskedCatalog = await registry.buildToolCatalog(ep);
      final maskedNames = maskedCatalog.map((t) => t.name).toSet();
      expect(maskedNames.contains('device_location_current'), isTrue);
      expect(maskedNames.contains('device_contacts_search'), isFalse);
      expect(maskedNames.contains('device_set_alarm'), isFalse);
      expect(maskedNames.contains('device_vision_scan_qr'), isTrue);
    });

    test('balanced policy mode allows 15 reads and confirms 12 writes/actions',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'OpenAI',
        baseUrl: 'https://api.openai.com',
        kind: AgentBackendKind.openAiCompatible,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final byName = {for (final t in catalog) t.name: t};

      for (final name in readTools) {
        final decision = await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: byName[name]!,
          arguments: const {},
        );
        expect(decision, EffectiveToolDecision.allow, reason: name);
      }

      for (final name in confirmTools) {
        final decision = await registry.evaluatePolicy(
          mode: AgentExecutionMode.policy,
          tool: byName[name]!,
          arguments: const {},
        );
        expect(decision, EffectiveToolDecision.confirm, reason: name);
      }
    });

    test('computeFreeSlots skips busy/non-blocking all-day events and filters min duration',
        () {
      final dayStart = DateTime(2026, 12, 5, 8, 0);
      final dayEnd = DateTime(2026, 12, 5, 18, 0);
      final busyEvents = [
        {
          'title': 'All day holiday',
          'startMs': DateTime(2026, 12, 5, 0, 0).millisecondsSinceEpoch,
          'endMs': DateTime(2026, 12, 6, 0, 0).millisecondsSinceEpoch,
          'allDay': true,
        },
        {
          'title': 'Standup',
          'startMs': DateTime(2026, 12, 5, 9, 0).millisecondsSinceEpoch,
          'endMs': DateTime(2026, 12, 5, 9, 45).millisecondsSinceEpoch,
          'allDay': false,
        },
        {
          'title': 'Deep work',
          'startMs': DateTime(2026, 12, 5, 10, 0).millisecondsSinceEpoch,
          'endMs': DateTime(2026, 12, 5, 12, 0).millisecondsSinceEpoch,
          'allDay': false,
        },
      ];

      final slots = DeviceHarnessService.computeFreeSlots(
        rangeStart: dayStart,
        rangeEnd: dayEnd,
        busyEvents: busyEvents,
        minDurationMinutes: 30,
        dayStartHour: 8,
        dayEndHour: 18,
      );

      // 8:00-9:00 (60m), 9:45-10:00 (15m skipped < 30m), 12:00-18:00 (360m).
      expect(slots.length, 2);
      expect(slots[0]['durationMinutes'], 60);
      expect(slots[1]['durationMinutes'], 360);
    });

    test('executes Calendar CRUD, Contacts, GPS, System Actions & Vision tools',
        () async {
      final ep = await agentRepo.createEndpoint(
        label: 'Anthropic',
        baseUrl: 'https://api.anthropic.com',
        kind: AgentBackendKind.anthropic,
      );
      final catalog = await registry.buildToolCatalog(ep);
      final byName = {for (final t in catalog) t.name: t};

      final calSearch = jsonDecode(
        await registry.executeTool(byName['device_calendar_search']!, {
          'query': 'sécurité',
        }),
      ) as List<dynamic>;
      expect((calSearch.single as Map)['eventId'], 42);

      final freeSlots = jsonDecode(
        await registry.executeTool(byName['device_calendar_free_slots']!, {
          'start_iso': '2026-12-05T08:00:00',
          'end_iso': '2026-12-05T14:00:00',
          'min_duration_minutes': 30,
        }),
      ) as List<dynamic>;
      expect(freeSlots, isNotEmpty);

      final calUpdated = jsonDecode(
        await registry.executeTool(byName['device_calendar_update_event']!, {
          'event_id': 42,
          'title': 'Point Sécurité V2',
        }),
      ) as Map<String, dynamic>;
      expect(calUpdated['status'], 'updated');

      final calDeleted = jsonDecode(
        await registry.executeTool(byName['device_calendar_delete_event']!, {
          'event_id': 42,
        }),
      ) as Map<String, dynamic>;
      expect(calDeleted['status'], 'deleted');

      final contacts = jsonDecode(
        await registry.executeTool(byName['device_contacts_search']!, {
          'query': 'alice',
        }),
      ) as List<dynamic>;
      expect((contacts.single as Map)['displayName'], 'Alice Martin');

      final upserted = jsonDecode(
        await registry.executeTool(byName['device_contacts_upsert']!, {
          'display_name': 'Bob Durand',
          'phone': '+33699887766',
        }),
      ) as Map<String, dynamic>;
      expect(upserted['status'], 'created');

      final loc = jsonDecode(
        await registry.executeTool(byName['device_location_current']!, const {}),
      ) as Map<String, dynamic>;
      expect(loc['city'], 'Paris');

      final clipRead = jsonDecode(
        await registry.executeTool(byName['device_clipboard_read']!, const {}),
      ) as Map<String, dynamic>;
      expect(clipRead['text'], 'https://noklyr.dev');

      final clipWrite = jsonDecode(
        await registry.executeTool(byName['device_clipboard_write']!, {
          'text': 'Bonjour',
        }),
      ) as Map<String, dynamic>;
      expect(clipWrite['status'], 'copied');

      final alarm = jsonDecode(
        await registry.executeTool(byName['device_set_alarm']!, {
          'hour': 7,
          'minutes': 30,
          'message': 'Réveil',
        }),
      ) as Map<String, dynamic>;
      expect(alarm['hour'], 7);

      final timer = jsonDecode(
        await registry.executeTool(byName['device_set_timer']!, {
          'seconds': 180,
          'message': 'Thé',
        }),
      ) as Map<String, dynamic>;
      expect(timer['seconds'], 180);

      final torch = jsonDecode(
        await registry.executeTool(byName['device_set_flashlight']!, {
          'enabled': true,
        }),
      ) as Map<String, dynamic>;
      expect(torch['enabled'], isTrue);

      final vol = jsonDecode(
        await registry.executeTool(byName['device_set_volume']!, {
          'stream': 'media',
          'percent': 70,
        }),
      ) as Map<String, dynamic>;
      expect(vol['percent'], 70);

      final opened = jsonDecode(
        await registry.executeTool(byName['device_open_action']!, {
          'kind': 'maps',
          'target': 'Tour Eiffel, Paris',
        }),
      ) as Map<String, dynamic>;
      expect(opened['status'], 'opened');

      final ocr = jsonDecode(
        await registry.executeTool(byName['device_vision_ocr']!, {
          'path': 'Documents/facture.jpg',
        }),
      ) as Map<String, dynamic>;
      expect(ocr['text'], contains('Facture #421'));

      final qr = jsonDecode(
        await registry.executeTool(byName['device_vision_scan_qr']!, {
          'path': 'Documents/qr.png',
        }),
      ) as List<dynamic>;
      expect((qr.single as Map)['rawValue'], 'https://noklyr.dev/qr');

      final entities = jsonDecode(
        await registry.executeTool(byName['device_vision_extract_entities']!, {
          'text': 'Ecrire à contact@noklyr.dev',
        }),
      ) as List<dynamic>;
      expect((entities.single as Map)['type'], 'email');

      final genQr = jsonDecode(
        await registry.executeTool(byName['device_vision_generate_qr']!, {
          'content': 'https://noklyr.dev',
          'output_path': 'Documents/noklyr_qr.png',
        }),
      ) as Map<String, dynamic>;
      expect(genQr['status'], 'written');
      expect(genQr['path'], 'Documents/noklyr_qr.png');
    });
  });
}
