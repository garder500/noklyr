import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/ssh_config_io.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

const _config = r'''
# ~/.ssh/config réaliste
Host prod-web
    HostName 10.10.0.10
    User deploy
    Port 2222
    IdentityFile "~/.ssh/id_ed25519_prod"
    ProxyJump bastion@jump1.example.com:2222,ops@jump2.example.com
    ServerAliveInterval 30
    ServerAliveCountMax 5
    SetEnv DEPLOY_ENV=production LOG_LEVEL="debug verbose"
    LocalForward 8080 db.internal:5432
    RemoteForward 9000 localhost:9000
    DynamicForward 1080

Host staging-db
    HostName db-staging.internal
    User root
    ProxyCommand nc %h %p

Host db-*
    User ignored

Host *
    ServerAliveInterval 60

Match host *.corp exec "test %r = root"
    User root
''';

SshNode _node({
  required String id,
  required String label,
  required String host,
  required String username,
  int port = 22,
  String? sshKeyId,
  List<String> jumpChain = const [],
  List<SshPortForward> forwards = const [],
  Map<String, String> env = const {},
  int keepAliveSeconds = 30,
}) {
  return SshNode(
    id: id,
    label: label,
    host: host,
    port: port,
    username: username,
    authKind: sshKeyId == null ? SshAuthKind.password : SshAuthKind.ed25519Key,
    sshKeyId: sshKeyId,
    jumpChainNodeIds: jumpChain,
    forwards: forwards,
    env: env,
    keepAliveSeconds: keepAliveSeconds,
    createdAt: DateTime.utc(2024, 1, 1),
  );
}

void main() {
  group('parseSshConfig', () {
    test('lit deux hôtes, ignore Host * / Match et garde les sauts', () {
      final warnings = <String>[];
      final entries = parseSshConfig(_config, warnings: warnings);

      expect(entries, hasLength(2));
      expect(entries.map((e) => e.alias), ['prod-web', 'staging-db']);

      final prod = entries.first;
      expect(prod.hostName, '10.10.0.10');
      expect(prod.host, '10.10.0.10');
      expect(prod.user, 'deploy');
      expect(prod.port, 2222);
      expect(prod.identityFile, '~/.ssh/id_ed25519_prod');
      expect(prod.proxyJumps, hasLength(2));
      expect(prod.proxyJumps[0].user, 'bastion');
      expect(prod.proxyJumps[0].host, 'jump1.example.com');
      expect(prod.proxyJumps[0].port, 2222);
      expect(prod.proxyJumps[1].user, 'ops');
      expect(prod.proxyJumps[1].host, 'jump2.example.com');
      expect(prod.proxyJumps[1].port, 22);
      expect(prod.serverAliveInterval, 30);
      expect(prod.serverAliveCountMax, 5);
      expect(prod.setEnv, {
        'DEPLOY_ENV': 'production',
        'LOG_LEVEL': 'debug verbose',
      });
      expect(prod.forwards, hasLength(3));

      final local =
          prod.forwards.firstWhere((f) => f.type == SshForwardType.local);
      expect(local.bindHost, 'localhost');
      expect(local.bindPort, 8080);
      expect(local.targetHost, 'db.internal');
      expect(local.targetPort, 5432);

      final remote =
          prod.forwards.firstWhere((f) => f.type == SshForwardType.remote);
      expect(remote.bindPort, 9000);
      expect(remote.targetHost, 'localhost');
      expect(remote.targetPort, 9000);

      final dynamic =
          prod.forwards.firstWhere((f) => f.type == SshForwardType.dynamic);
      expect(dynamic.bindPort, 1080);

      final staging = entries.last;
      expect(staging.hostName, 'db-staging.internal');
      expect(staging.user, 'root');
      expect(staging.port, 22);
      expect(staging.proxyCommand?.kind, SshProxyCommandKind.netcat);
      expect(staging.proxyCommand?.command, 'nc %h %p');

      expect(
        warnings.any((w) => w.contains('Host db-*')),
        isTrue,
        reason: 'les blocs à motif doivent être signalés',
      );
      expect(
        warnings.any((w) => w.contains('Match')),
        isTrue,
        reason: 'les blocs Match doivent être signalés',
      );
    });

    test('detecte ssh -W %h:%p et signale une ProxyCommand inconnue', () {
      final warnings = <String>[];
      final entries = parseSshConfig('''
Host via-bastion
    HostName 10.0.0.8
    ProxyCommand ssh -W %h:%p bastion.example.com

Host legacy
    HostName 10.0.0.9
    ProxyCommand corkscrew proxy.example.com 8080 %h %p
''', warnings: warnings);

      expect(entries[0].proxyCommand?.kind, SshProxyCommandKind.stdioForward);
      expect(entries[1].proxyCommand, isNull);
      expect(
        warnings.any((w) => w.contains('ProxyCommand')),
        isTrue,
        reason: 'une ProxyCommand exotique doit être signalée, pas silencieuse',
      );
    });

    test('refuse un fichier vide', () {
      expect(
        () => parseSshConfig('   \n\n# seulement des commentaires\n'),
        throwsFormatException,
      );
    });

    test('un config ne contenant que des motifs ne lève pas mais rend vide', () {
      expect(parseSshConfig('Host *\n    User root\n'), isEmpty);
    });
  });

  group('exportSshConfig', () {
    test('crit un bloc par nœud et le re-parse à l’identique', () {
      final bastion = _node(
        id: 'b1',
        label: 'Bastion EU',
        host: 'bastion.example.com',
        username: 'ops',
        port: 2200,
      );
      final prod = _node(
        id: 'n1',
        label: 'Prod Web',
        host: '10.0.0.5',
        username: 'deploy',
        port: 2222,
        sshKeyId: 'key-1',
        jumpChain: ['b1'],
        keepAliveSeconds: 45,
        env: {'APP_ENV': 'prod', 'MOTD': 'bonjour le monde'},
        forwards: const [
          SshPortForward(
            type: SshForwardType.local,
            bindHost: '127.0.0.1',
            bindPort: 8080,
            targetHost: 'db.internal',
            targetPort: 5432,
          ),
          SshPortForward(
            type: SshForwardType.remote,
            bindHost: '0.0.0.0',
            bindPort: 9001,
            targetHost: 'localhost',
            targetPort: 3000,
          ),
          SshPortForward(
            type: SshForwardType.dynamic,
            bindHost: '127.0.0.1',
            bindPort: 1080,
          ),
        ],
      );

      final exported = exportSshConfig([bastion, prod]);
      expect(exported, contains('Généré par Noklyr'));
      expect(exported, contains('Host bastion-eu'));
      expect(exported, contains('Host prod-web'));
      expect(exported, contains('HostName 10.0.0.5'));
      expect(exported, contains('ProxyJump bastion-eu:2200'));
      expect(exported, contains('ServerAliveInterval 45'));
      expect(exported, contains('LocalForward 127.0.0.1:8080 db.internal:5432'));
      expect(exported, isNot(contains('password')));

      final parsed = parseSshConfig(exported);
      final byAlias = {for (final entry in parsed) entry.alias: entry};

      final prodEntry = byAlias['prod-web']!;
      expect(prodEntry.hostName, '10.0.0.5');
      expect(prodEntry.user, 'deploy');
      expect(prodEntry.port, 2222);
      expect(prodEntry.identityFile, '~/.ssh/noklyr/prod-web');
      expect(prodEntry.proxyJumps.single.host, 'bastion-eu');
      expect(prodEntry.proxyJumps.single.port, 2200);
      expect(prodEntry.serverAliveInterval, 45);
      expect(prodEntry.setEnv, {'APP_ENV': 'prod', 'MOTD': 'bonjour le monde'});
      expect(prodEntry.forwards, hasLength(3));

      final local =
          prodEntry.forwards.firstWhere((f) => f.type == SshForwardType.local);
      expect(local.bindPort, 8080);
      expect(local.targetHost, 'db.internal');
      expect(local.targetPort, 5432);

      final remote = prodEntry.forwards
          .firstWhere((f) => f.type == SshForwardType.remote);
      expect(remote.bindHost, '0.0.0.0');
      expect(remote.bindPort, 9001);
      expect(remote.targetPort, 3000);

      final dynamic =
          prodEntry.forwards.firstWhere((f) => f.type == SshForwardType.dynamic);
      expect(dynamic.bindPort, 1080);
    });

    test('désambiguïse les labels identiques', () {
      final first = _node(
        id: 'a',
        label: 'Serveur',
        host: 'a.example.com',
        username: 'u',
      );
      final second = _node(
        id: 'b',
        label: 'Serveur',
        host: 'b.example.com',
        username: 'u',
      );

      final exported = exportSshConfig([first, second]);
      expect(exported, contains('Host serveur\n'));
      expect(exported, contains('Host serveur-2\n'));
      expect(parseSshConfig(exported), hasLength(2));
    });
  });
}
