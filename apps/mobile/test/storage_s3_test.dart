import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/s3_service.dart';
import 'package:noklyr/data/services/s3_sigv4.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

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
  });
}
