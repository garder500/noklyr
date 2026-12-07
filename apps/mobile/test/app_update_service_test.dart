import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/api_connectors_repository.dart';
import 'package:noklyr/data/repositories/automations_repository.dart';
import 'package:noklyr/data/repositories/mcp_peers_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/app_update_service.dart';
import 'package:noklyr/data/services/background_loop_service.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/notification_service.dart';
import 'package:noklyr/ui/core/l10n/locale_controller.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/agent/view_models/agent_view_model.dart';
import 'package:noklyr/ui/features/nodes/view_models/nodes_view_model.dart';
import 'package:noklyr/ui/features/settings/views/settings_view.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/automations_view_model.dart';
import 'package:noklyr/ui/features/vault/view_models/vault_view_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppUpdateService', () {
    test('detects available Play Store update, tracks flexible download, and completes', () async {
      const ch = MethodChannel('com.noklyr.app/app_update_test_1');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'getAppVersion':
            return {'versionName': '1.1.0', 'versionCode': 2};
          case 'checkUpdate':
            return {
              'supported': true,
              'available': true,
              'downloaded': false,
              'inProgress': false,
              'availableVersionCode': 3,
              'flexibleAllowed': true,
            };
          case 'startUpdate':
            return true;
          case 'completeUpdate':
            return true;
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(ch, null),
      );

      final service = AppUpdateService(channel: ch, isAndroidOverride: true);
      addTearDown(service.dispose);

      final status = await service.checkForUpdate();
      expect(status, AppUpdateStatus.available);
      expect(service.installedVersionName, '1.1.0');
      expect(service.installedVersionCode, 2);
      expect(service.availableVersionCode, 3);

      final started = await service.startFlexibleUpdate();
      expect(started, isTrue);
      expect(service.status, AppUpdateStatus.downloading);

      // Simulate Play Core downloading & downloaded callbacks
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        ch.name,
        ch.codec.encodeMethodCall(
          const MethodCall('onInstallState', {
            'status': 'downloading',
            'bytesDownloaded': 50,
            'totalBytesToDownload': 100,
          }),
        ),
        (_) {},
      );
      expect(service.status, AppUpdateStatus.downloading);
      expect(service.downloadProgress, 0.5);

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        ch.name,
        ch.codec.encodeMethodCall(
          const MethodCall('onInstallState', {'status': 'downloaded'}),
        ),
        (_) {},
      );
      expect(service.status, AppUpdateStatus.downloaded);

      await service.completeUpdate();
      expect(calls, containsAll(['checkUpdate', 'startUpdate', 'completeUpdate']));
    });

    test('handles sideloaded / unsupported Play Store cleanly', () async {
      const ch = MethodChannel('com.noklyr.app/app_update_test_2');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, (call) async {
        if (call.method == 'getAppVersion') {
          return {'versionName': '1.1.0', 'versionCode': 2};
        }
        if (call.method == 'checkUpdate') {
          return {'supported': false, 'available': false, 'error': 'ERROR_APP_NOT_OWNED'};
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(ch, null),
      );

      final service = AppUpdateService(channel: ch, isAndroidOverride: true);
      addTearDown(service.dispose);

      expect(await service.checkForUpdate(), AppUpdateStatus.unsupported);
    });

    test('returns unsupported cleanly on non-Android platforms', () async {
      const ch = MethodChannel('com.noklyr.app/app_update_test_3');
      final service = AppUpdateService(channel: ch, isAndroidOverride: false);
      addTearDown(service.dispose);

      expect(await service.checkForUpdate(), AppUpdateStatus.unsupported);
      expect(await service.startFlexibleUpdate(), isFalse);
    });
  });

  group('Settings About update card — 360x780 FR & EN (zero overflow)', () {
    for (final locale in [const Locale('fr'), const Locale('en')]) {
      testWidgets('displays version & update card without overflow (${locale.languageCode})', (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = NoklyrDatabase.memory();
        addTearDown(db.close);
        final nodesRepo = NodesRepository(database: db);
        final storageRepo = StorageRepository(database: db);
        final agentRepo = AgentRepository(database: db);
        final automationsRepo = AutomationsRepository(database: db);
        final apiRepo = ApiConnectorsRepository(database: db);
        final toolsRegistry = LocalToolsRegistry(
          nodesRepository: nodesRepo,
          storageRepository: storageRepo,
          agentRepository: agentRepo,
        );

        const ch = MethodChannel('com.noklyr.app/app_update_widget_test');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(ch, (call) async {
          if (call.method == 'getAppVersion') {
            return {'versionName': '1.1.0', 'versionCode': 2};
          }
          if (call.method == 'checkUpdate') {
            return {
              'supported': true,
              'available': true,
              'downloaded': false,
              'availableVersionCode': 3,
              'flexibleAllowed': true,
            };
          }
          return true;
        });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(ch, null),
        );

        final updateService = AppUpdateService(
          channel: ch,
          isAndroidOverride: true,
        );
        addTearDown(updateService.dispose);
        await updateService.checkForUpdate();

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: LocaleController.supportedLocales,
            localizationsDelegates: LocaleController.localizationsDelegates,
            theme: NoklyrTheme.dark(),
            home: SettingsView(
              themeController: ThemeController(),
              agentViewModel: AgentViewModel(
                repository: agentRepo,
                toolsRegistry: toolsRegistry,
              ),
              nodesViewModel: NodesViewModel(repository: nodesRepo),
              storageViewModel: StorageViewModel(repository: storageRepo),
              vaultViewModel: VaultViewModel(
                repository: McpPeersRepository(database: db),
              ),
              automationsViewModel: AutomationsViewModel(
                repository: automationsRepo,
                notificationService: NotificationService(enabled: false),
                loopService: BackgroundLoopService(
                  automationsRepository: automationsRepo,
                  nodesRepository: nodesRepo,
                  agentRepository: agentRepo,
                  notificationService: NotificationService(enabled: false),
                ),
              ),
              apiConnectorsRepository: apiRepo,
              appUpdateService: updateService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final aboutTile = find.byKey(const Key('settings-about-tile'));
        await tester.scrollUntilVisible(
          aboutTile,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(aboutTile);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining('v1.1.0'), findsOneWidget);
        final updateBtn = locale.languageCode == 'fr'
            ? 'Mettre à jour'
            : 'Update';
        expect(find.text(updateBtn), findsOneWidget);
      });
    }
  });
}
