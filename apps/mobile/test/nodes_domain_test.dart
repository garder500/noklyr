import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';
import 'package:noklyr/domain/models/ssh_quick_import.dart';

void main() {
  group('parseSshQuickImport', () {
    test('parses standard ssh CLI command with custom port', () {
      final res = parseSshQuickImport('ssh deploy@100.64.0.12 -p 2222');
      expect(res.username, 'deploy');
      expect(res.host, '100.64.0.12');
      expect(res.port, 2222);
      expect(res.label, '100');
    });

    test('parses ssh:// URI', () {
      final res = parseSshQuickImport('ssh://pi@homelab.local:2200');
      expect(res.username, 'pi');
      expect(res.host, 'homelab.local');
      expect(res.port, 2200);
      expect(res.label, 'homelab');
    });

    test('parses ~/.ssh/config Host block', () {
      const configBlock = '''
Host vps-prod
  HostName 100.64.0.12
  User deploy
  Port 2222
''';
      final res = parseSshQuickImport(configBlock);
      expect(res.label, 'vps-prod');
      expect(res.host, '100.64.0.12');
      expect(res.username, 'deploy');
      expect(res.port, 2222);
    });
  });

  group('SshService.parseMetricsOutput', () {
    test('parses agentless SSH probe output', () {
      const raw = '''
---UPTIME---
up 42 days, 6 hours, 14 minutes
---LOAD---
0.18
---RAM---
1430 3900
---DISK---
84% 33.6G 40G
''';
      final metrics = SshService.parseMetricsOutput(raw);
      expect(metrics.uptime, '42 days, 6 hours, 14 minutes');
      expect(metrics.loadAvg, '0.18');
      expect(metrics.ramUsedMb, 1430);
      expect(metrics.ramTotalMb, 3900);
      expect(metrics.ramUsedPercent, 37);
      expect(metrics.diskUsedPercent, 84);
      expect(metrics.diskSummary, '33.6G / 40G');
    });
  });

  group('NodesRepository (Drift in-memory)', () {
    late NoklyrDatabase db;
    late NodesRepository repo;

    setUp(() {
      db = NoklyrDatabase.memory();
      repo = NodesRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('persists nodes, global & per-node snippets, and SSH keys', () async {
      await repo.ensureDefaultGlobalSnippets();

      final key = await repo.saveKey(
        label: 'id_ed25519_noklyr',
        algorithm: 'Ed25519',
        privateKeyPem: '-----BEGIN OPENSSH PRIVATE KEY-----\ntest\n-----END OPENSSH PRIVATE KEY-----',
      );
      expect((await repo.listKeys()).length, 1);

      final node = await repo.createNode(
        label: 'vps-prod',
        host: '100.64.0.12',
        port: 2222,
        username: 'deploy',
        authKind: SshAuthKind.ed25519Key,
        sshKeyId: key.id,
        tags: ['Prod', 'Tailscale'],
      );

      final loaded = await repo.getNode(node.id);
      expect(loaded, isNotNull);
      expect(loaded!.endpointDisplay, 'deploy@100.64.0.12:2222');
      expect(loaded.tags, ['Prod', 'Tailscale']);
      expect(loaded.shareWithMcp, isFalse);

      await repo.createSnippet(
        nodeId: node.id,
        name: 'Restart Caddy',
        command: 'sudo systemctl restart caddy',
        confirmBeforeRun: true,
      );

      final snippets = await repo.listSnippetsForNode(node.id);
      // 3 default global snippets + 1 node-specific snippet
      expect(snippets.length, 4);
      expect(snippets.where((s) => s.isGlobal).length, 3);
      expect(snippets.where((s) => !s.isGlobal).single.confirmBeforeRun, isTrue);
    });
  });
}
