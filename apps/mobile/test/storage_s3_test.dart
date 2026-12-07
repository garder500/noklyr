import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/s3_service.dart';
import 'package:noklyr/data/services/s3_sigv4.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/ui/core/theme/noklyr_theme.dart';
import 'package:noklyr/ui/features/storage/view_models/storage_view_model.dart';
import 'package:noklyr/ui/features/storage/views/storage_view.dart';

void main() {
  final sampleProfile = S3Profile(
    id: 'p1',
    label: 'r2-prod',
    provider: S3ProviderPreset.r2,
    endpoint: 'https://abc123.r2.cloudflarestorage.com',
    region: 'auto',
    bucket: 'noklyr-backups',
    accessKeyId: 'AKIAEXAMPLE',
    secretAccessKey: 'SECRETEXAMPLEKEY',
    pathStyle: true,
    createdAt: DateTime.utc(2026, 12, 3),
  );

  group('S3SigV4Signer', () {
    const signer = S3SigV4Signer();

    test('builds path-style and virtual-host URIs properly', () {
      final pathUri = signer.buildObjectUri(
        sampleProfile,
        objectKey: 'configs/agent.yaml',
      );
      expect(
        pathUri.toString(),
        'https://abc123.r2.cloudflarestorage.com/noklyr-backups/configs/agent.yaml',
      );

      final vhostProfile = sampleProfile.copyWith(
        endpoint: 'https://s3.eu-west-3.amazonaws.com',
        region: 'eu-west-3',
        pathStyle: false,
      );
      final vhostUri = signer.buildObjectUri(
        vhostProfile,
        objectKey: 'configs/agent.yaml',
      );
      expect(
        vhostUri.toString(),
        'https://noklyr-backups.s3.eu-west-3.amazonaws.com/configs/agent.yaml',
      );
    });

    test('produces valid deterministic SigV4 Authorization headers', () {
      final uri = signer.buildObjectUri(
        sampleProfile,
        objectKey: 'agent.yaml',
      );
      final fixedTime = DateTime.utc(2026, 12, 3, 12, 0, 0);
      final headers = signer.signHeaders(
        profile: sampleProfile,
        method: 'PUT',
        uri: uri,
        body: Uint8List.fromList('name: noklyr\n'.codeUnits),
        contentType: 'application/x-yaml; charset=utf-8',
        nowUtc: fixedTime,
      );

      expect(headers['x-amz-date'], '20261203T120000Z');
      expect(
        headers['Authorization'],
        startsWith(
          'AWS4-HMAC-SHA256 Credential=AKIAEXAMPLE/20261203/auto/s3/aws4_request, '
          'SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date, Signature=',
        ),
      );
      expect(headers['x-amz-content-sha256']!.length, 64);
    });

    test('generates a SigV4 presigned GET URL with signature and expiry', () {
      final fixedTime = DateTime.utc(2026, 12, 3, 12, 0, 0);
      final presigned = signer.presignGetUrl(
        profile: sampleProfile,
        objectKey: 'configs/agent.yaml',
        expires: const Duration(minutes: 15),
        nowUtc: fixedTime,
      );

      expect(presigned.queryParameters['X-Amz-Algorithm'], 'AWS4-HMAC-SHA256');
      expect(presigned.queryParameters['X-Amz-Expires'], '900');
      expect(presigned.queryParameters['X-Amz-Date'], '20261203T120000Z');
      expect(presigned.queryParameters['X-Amz-Signature']!.length, 64);
    });
  });

  group('S3Service.parseListObjectsV2Xml', () {
    test('parses CommonPrefixes and Contents sorted folders-first', () {
      const xml = '''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
  <Name>noklyr-backups</Name>
  <Prefix>configs/</Prefix>
  <CommonPrefixes>
    <Prefix>configs/prod/</Prefix>
  </CommonPrefixes>
  <Contents>
    <Key>configs/agent.yaml</Key>
    <LastModified>2026-12-03T10:00:00.000Z</LastModified>
    <ETag>"abc123"</ETag>
    <Size>1240</Size>
  </Contents>
  <Contents>
    <Key>configs/diagram.png</Key>
    <Size>204800</Size>
  </Contents>
</ListBucketResult>
''';
      final entries = S3Service.parseListObjectsV2Xml(
        xml,
        currentPrefix: 'configs/',
      );

      expect(entries.length, 3);
      expect(entries[0].isPrefix, isTrue);
      expect(entries[0].name, 'prod/');

      expect(entries[1].name, 'agent.yaml');
      expect(entries[1].isTextEditable, isTrue);
      expect(entries[1].isImage, isFalse);
      expect(entries[1].formattedSize, '1.2 KB');

      expect(entries[2].name, 'diagram.png');
      expect(entries[2].isImage, isTrue);
      expect(entries[2].isTextEditable, isFalse);
    });
  });

  group('StorageRepository (Drift in-memory)', () {
    late NoklyrDatabase db;
    late StorageRepository repo;

    setUp(() {
      db = NoklyrDatabase.memory();
      repo = StorageRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('creates, updates MCP policies, and deletes S3 profiles', () async {
      final created = await repo.createProfile(
        label: 'r2-prod',
        provider: S3ProviderPreset.r2,
        endpoint: 'https://acc.r2.cloudflarestorage.com',
        region: 'auto',
        bucket: 'noklyr-backups',
        accessKeyId: 'AKIA123',
        secretAccessKey: 'SECRET456',
      );

      expect((await repo.listProfiles()).length, 1);
      expect(created.shareWithMcp, isFalse);
      expect(created.mcpDeletePolicy, ToolPolicy.deny);

      await repo.updateProfile(
        created.copyWith(
          shareWithMcp: true,
          mcpPutPolicy: ToolPolicy.auto,
        ),
      );

      final updated = (await repo.listProfiles()).single;
      expect(updated.shareWithMcp, isTrue);
      expect(updated.mcpPutPolicy, ToolPolicy.auto);

      await repo.deleteProfile(created.id);
      expect(await repo.listProfiles(), isEmpty);
    });

    test('supports optional empty bucket for discovery mode', () async {
      final created = await repo.createProfile(
        label: 'r2-account',
        provider: S3ProviderPreset.r2,
        endpoint: 'https://acc.r2.cloudflarestorage.com',
        region: 'auto',
        accessKeyId: 'AKIA123',
        secretAccessKey: 'SECRET456',
      );
      expect(created.bucket, isEmpty);
      expect(created.isDiscoveryMode, isTrue);
      expect(created.hasPinnedBucket, isFalse);
      expect(created.forBucket('media').bucket, 'media');
      expect(created.forBucket('media').hasPinnedBucket, isTrue);
    });
  });

  group('S3 Discovery, Pagination & 2-level Navigation', () {
    const signer = S3SigV4Signer();

    test('buildServiceUri builds account-root URI without bucket prefix', () {
      final disc = sampleProfile.copyWith(bucket: '', pathStyle: false);
      expect(
        signer.buildServiceUri(disc).toString(),
        'https://abc123.r2.cloudflarestorage.com/',
      );
      expect(
        () => signer.buildObjectUri(disc),
        throwsArgumentError,
      );
      expect(
        signer.buildObjectUri(disc, bucketOverride: 'dynamic-bucket').toString(),
        'https://dynamic-bucket.abc123.r2.cloudflarestorage.com/',
      );
    });

    test('parseListBucketsXml & parseListObjectsV2PageXml parse discovery & cursors', () {
      const bucketsXml = '''
<?xml version="1.0" encoding="UTF-8"?>
<ListAllMyBucketsResult>
  <Buckets>
    <Bucket><Name>zeta-logs</Name><CreationDate>2026-12-01T10:00:00Z</CreationDate></Bucket>
    <Bucket><Name>alpha-media</Name><CreationDate>2026-11-10T08:30:00Z</CreationDate></Bucket>
  </Buckets>
</ListAllMyBucketsResult>
''';
      final buckets = S3Service.parseListBucketsXml(bucketsXml);
      expect(buckets.map((b) => b.name), ['alpha-media', 'zeta-logs']);
      expect(buckets.first.creationDate, DateTime.utc(2026, 11, 10, 8, 30));

      const pageXml = '''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult>
  <IsTruncated>true</IsTruncated>
  <NextContinuationToken>tok-page-2</NextContinuationToken>
  <Contents><Key>a.txt</Key><Size>12</Size></Contents>
</ListBucketResult>
''';
      final page = S3Service.parseListObjectsV2PageXml(pageXml);
      expect(page.isTruncated, isTrue);
      expect(page.nextContinuationToken, 'tok-page-2');
      expect(page.entries.single.key, 'a.txt');
    });

    test('StorageViewModel navigates Account -> Buckets -> Objects -> Back & Paginates', () async {
      final db = NoklyrDatabase.memory();
      addTearDown(db.close);
      final repo = StorageRepository(database: db);
      final mockClient = MockClient((req) async {
        if (req.url.path == '/' && req.url.query.isEmpty) {
          return http.Response('''
<?xml version="1.0" encoding="UTF-8"?>
<ListAllMyBucketsResult>
  <Buckets>
    <Bucket><Name>bucket-one</Name></Bucket>
    <Bucket><Name>bucket-two</Name></Bucket>
  </Buckets>
</ListAllMyBucketsResult>''', 200);
        }
        if (req.url.path == '/bucket-one' &&
            req.url.queryParameters['continuation-token'] == null) {
          return http.Response('''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult>
  <IsTruncated>true</IsTruncated>
  <NextContinuationToken>cur-2</NextContinuationToken>
  <CommonPrefixes><Prefix>logs/</Prefix></CommonPrefixes>
  <Contents><Key>file1.txt</Key><Size>5</Size></Contents>
</ListBucketResult>''', 200);
        }
        if (req.url.path == '/bucket-one' &&
            req.url.queryParameters['continuation-token'] == 'cur-2') {
          return http.Response('''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult>
  <IsTruncated>false</IsTruncated>
  <Contents><Key>file2.txt</Key><Size>9</Size></Contents>
</ListBucketResult>''', 200);
        }
        if (req.url.path == '/bucket-one' &&
            req.url.queryParameters['prefix'] == 'logs/') {
          return http.Response('''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult>
  <IsTruncated>false</IsTruncated>
  <Contents><Key>logs/app.log</Key><Size>120</Size></Contents>
</ListBucketResult>''', 200);
        }
        return http.Response('Not found ${req.url}', 404);
      });

      final vm = StorageViewModel(
        repository: repo,
        s3Service: S3Service(httpClient: mockClient),
      );
      await vm.addProfile(
        label: 'r2-account',
        provider: S3ProviderPreset.r2,
        endpoint: 'https://acc.r2.cloudflarestorage.com',
        region: 'auto',
        accessKeyId: 'AKIA',
        secretAccessKey: 'SECRET',
      );
      expect(vm.isBrowsingBuckets, isTrue);

      await vm.refresh();
      expect(vm.filteredBuckets.map((b) => b.name), ['bucket-one', 'bucket-two']);

      await vm.openBucket('bucket-one');
      expect(vm.isBrowsingBuckets, isFalse);
      expect(vm.activeBucket, 'bucket-one');
      expect(vm.filteredEntries.map((e) => e.name), ['logs/', 'file1.txt']);
      expect(vm.hasMoreObjects, isTrue);

      await vm.loadMoreObjects();
      expect(
        vm.filteredEntries.map((e) => e.name),
        ['logs/', 'file1.txt', 'file2.txt'],
      );
      expect(vm.hasMoreObjects, isFalse);

      await vm.navigateUp();
      expect(vm.isBrowsingBuckets, isTrue);
      expect(vm.activeBucket, isNull);
    });

    testWidgets(
      'AddS3ProfileView discovers buckets and allows saving with empty bucket, StorageView fits 360dp @ 1.3x',
      (tester) async {
        tester.view.physicalSize = const Size(360 * 3, 840 * 3);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = NoklyrDatabase.memory();
        addTearDown(db.close);
        final repo = StorageRepository(database: db);
        final mockClient = MockClient((req) async {
          if (req.url.path == '/' && req.url.query.isEmpty) {
            return http.Response('''
<?xml version="1.0" encoding="UTF-8"?>
<ListAllMyBucketsResult>
  <Buckets>
    <Bucket><Name>prod-assets</Name></Bucket>
    <Bucket><Name>backups</Name></Bucket>
  </Buckets>
</ListAllMyBucketsResult>''', 200);
          }
          return http.Response(
            '<ListBucketResult><IsTruncated>false</IsTruncated></ListBucketResult>',
            200,
          );
        });

        final vm = StorageViewModel(
          repository: repo,
          s3Service: S3Service(httpClient: mockClient),
        );
        await vm.initialize();

        await tester.pumpWidget(
          MaterialApp(
            theme: NoklyrTheme.dark(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.3),
              ),
              child: child!,
            ),
            home: StorageView(viewModel: vm),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('+ Ajouter un compte S3'));
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        await tester.enterText(
          fields.at(1),
          'https://acc.r2.cloudflarestorage.com',
        );
        await tester.enterText(fields.at(4), 'AKIAEXAMPLE');
        await tester.enterText(fields.at(5), 'SECRETEXAMPLE');

        await tester.drag(find.byType(ListView).last, const Offset(0, -300));
        await tester.pumpAndSettle();
        final discoverBtn = find.widgetWithText(
          OutlinedButton,
          'Tester & découvrir les buckets',
        );
        await tester.ensureVisible(discoverBtn);
        await tester.pumpAndSettle();
        await tester.tap(discoverBtn);
        await tester.pumpAndSettle();

        expect(find.text('2 bucket(s) découvert(s)'), findsOneWidget);
        expect(find.text('Tous (discovery)'), findsOneWidget);
        expect(find.text('prod-assets'), findsOneWidget);

        await tester.tap(find.text('Enregistrer'));
        await tester.pumpAndSettle();

        final saved = await repo.listProfiles();
        expect(saved, hasLength(1));
        expect(saved.single.bucket, isEmpty);
        expect(saved.single.isDiscoveryMode, isTrue);

        expect(find.text('prod-assets'), findsOneWidget);
        await tester.tap(find.text('prod-assets'));
        await tester.pumpAndSettle();
        expect(find.text('+ Dossier'), findsOneWidget);
        expect(find.text('+ Fichier'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
