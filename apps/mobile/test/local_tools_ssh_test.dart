import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/cockpit_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Lot 4.1 parity: the agent must reach groups, proxies, forwards, env,
/// terminal settings, multi-hop chains and keyboard-interactive auth.
void main() {
  late NoklyrDatabase db;
  late NodesRepository nodes;
  late LocalToolsRegistry registry;

  setUp(() {
    db = NoklyrDatabase.memory();
    nodes = NodesRepository(database: db);
    registry = LocalToolsRegistry(
      nodesRepository: nodes,
      storageRepository: StorageRepository(database: db),
      agentRepository: AgentRepository(database: db),
      cockpitRepository: CockpitRepository(database: db),
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<String> run(String name, Map<String, dynamic> args) =>
      registry.executeTool(
        HarnessToolDefinition(
          name: name,
          description: '',
          inputSchema: const {},
          source: HarnessToolSource.localSsh,
        ),
        args,
      );

  Map<String, dynamic> decode(String raw) =>
      jsonDecode(raw) as Map<String, dynamic>;

  Map<String, dynamic> baseNode(String label, String host) => {
    'label': label,
    'host': host,
    'username': 'deploy',
    'auth': 'password',
    'password': 's3cret',
  };

  test('add node persists proxy, forwards, env and terminal settings', () async {
    final raw = await run('noklyr_add_node', {
      ...baseNode('Edge', '10.0.0.70'),
      'proxy': {
        'kind': 'socks5',
        'host': '127.0.0.1',
        'port': 1080,
        'username': 'proxyuser',
        'password': 'proxypass',
      },
      'forwards': [
        {
          'type': 'local',
          'bind_host': '127.0.0.1',
          'bind_port': 8080,
          'target_host': 'db.internal',
          'target_port': 5432,
        },
        {
          'type': 'dynamic',
          'bind_host': '127.0.0.1',
          'bind_port': 1081,
          // A dynamic (-D) forward has no target: both fields must be ignored.
          'target_host': 'ignored.example',
          'target_port': 1,
        },
      ],
      'env': {'FOO': 'bar', 'DEPLOY_ENV': 'prod'},
      'start_command': 'tmux attach || htop',
      'term_type': 'screen-256color',
      'keep_alive_seconds': 45,
      'connect_timeout_seconds': 20,
      'agent_forwarding': true,
    });
    expect(raw, isNot(startsWith('Error:')));

    final node = (await nodes.listNodes()).single;
    expect(node.proxy, isNotNull);
    expect(node.proxy!.kind, SshProxyKind.socks5);
    expect(node.proxy!.host, '127.0.0.1');
    expect(node.proxy!.port, 1080);
    expect(node.proxy!.username, 'proxyuser');
    expect(node.proxy!.password, 'proxypass');

    expect(node.forwards, hasLength(2));
    final local = node.forwards.first;
    expect(local.type, SshForwardType.local);
    expect(local.bindHost, '127.0.0.1');
    expect(local.bindPort, 8080);
    expect(local.targetHost, 'db.internal');
    expect(local.targetPort, 5432);
    expect(local.enabled, isTrue);

    final dynamicForward = node.forwards.last;
    expect(dynamicForward.type, SshForwardType.dynamic);
    expect(dynamicForward.bindPort, 1081);
    expect(dynamicForward.targetHost, isNull);
    expect(dynamicForward.targetPort, isNull);

    expect(node.env, {'FOO': 'bar', 'DEPLOY_ENV': 'prod'});
    expect(node.startCommand, 'tmux attach || htop');
    expect(node.termType, 'screen-256color');
    expect(node.keepAliveSeconds, 45);
    expect(node.connectTimeoutSeconds, 20);
    expect(node.agentForwarding, isTrue);
  });

  test('jump_chain resolves two hops to ordered ids', () async {
    final first =
        decode(
              await run('noklyr_add_node', baseNode('Hop A', '10.0.0.71')),
            )['id']
            as String;
    final second =
        decode(
              await run('noklyr_add_node', baseNode('Hop B', '10.0.0.72')),
            )['id']
            as String;

    final raw = await run('noklyr_add_node', {
      ...baseNode('Inner', '10.0.0.73'),
      'jump_chain': ['Hop A', second],
    });
    expect(raw, isNot(startsWith('Error:')));

    final inner = (await nodes.listNodes()).firstWhere(
      (n) => n.label == 'Inner',
    );
    expect(inner.jumpChainNodeIds, [first, second]);
    expect(inner.jumpChain, [first, second]);

    final resolved = await nodes.resolveJumpChain(inner);
    expect(resolved.map((h) => h.node.id).toList(), [first, second]);
  });

  test('unknown jump chain node is refused and nothing is created', () async {
    final raw = await run('noklyr_add_node', {
      ...baseNode('Ghost', '10.0.0.74'),
      'jump_chain': ['does-not-exist'],
    });
    expect(raw, startsWith('Error:'));
    expect(raw, contains('jump chain'));
    expect(await nodes.listNodes(), isEmpty);
  });

  test(
    'group lifecycle: create, assign, list node_count, delete reassigns',
    () async {
      final created = decode(
        await run('noklyr_create_ssh_group', {
          'name': 'Prod',
          'defaults': {
            'env': {'STAGE': 'prod'},
            'term_type': 'screen-256color',
          },
        }),
      );
      final groupId = created['id'] as String;

      var groups = jsonDecode(await run('noklyr_list_ssh_groups', {})) as List;
      expect(groups, hasLength(1));
      expect(groups.single['name'], 'Prod');
      expect(groups.single['node_count'], 0);
      expect(
        (groups.single['defaults'] as Map)['term_type'],
        'screen-256color',
      );

      await run('noklyr_add_node', {
        ...baseNode('Web', '10.0.0.75'),
        'group': 'Prod',
      });

      groups = jsonDecode(await run('noklyr_list_ssh_groups', {})) as List;
      expect(groups.single['node_count'], 1);

      var node = (await nodes.listNodes()).single;
      expect(node.groupId, groupId);

      // Defaults inherited from the group reach the effective node.
      final effective = await nodes.resolveEffectiveNode(node);
      expect(effective.env['STAGE'], 'prod');
      expect(effective.termType, 'screen-256color');

      final updated = decode(
        await run('noklyr_update_ssh_group', {
          'id_or_name': 'Prod',
          'name': 'Production',
          'defaults': {'username': 'ops'},
        }),
      );
      expect(updated['name'], 'Production');
      final mergedDefaults = updated['defaults'] as Map;
      expect(mergedDefaults['username'], 'ops');
      expect(mergedDefaults['term_type'], 'screen-256color');

      final deleted = decode(
        await run('noklyr_delete_ssh_group', {'id_or_name': 'Production'}),
      );
      expect(deleted['deleted'], groupId);

      node = (await nodes.listNodes()).single;
      expect(node.groupId, isNull);
      expect(await nodes.listGroups(), isEmpty);
    },
  );

  test('invalid forward ports are refused and nothing is persisted', () async {
    for (final badPort in [0, 70000]) {
      final raw = await run('noklyr_add_node', {
        ...baseNode('Bad-$badPort', '10.0.0.76'),
        'forwards': [
          {
            'type': 'local',
            'bind_port': badPort,
            'target_host': 'db',
            'target_port': 5432,
          },
        ],
      });
      expect(raw, startsWith('Error:'));
      expect(raw, contains('bind_port'));
      expect(await nodes.listNodes(), isEmpty);
    }
  });

  test('proxy without host and out-of-range proxy port are refused', () async {
    final noHost = await run('noklyr_add_node', {
      ...baseNode('NoProxyHost', '10.0.0.77'),
      'proxy': {'kind': 'socks5', 'port': 1080},
    });
    expect(noHost, startsWith('Error:'));
    expect(noHost, contains('host'));

    final badPort = await run('noklyr_add_node', {
      ...baseNode('BadProxyPort', '10.0.0.78'),
      'proxy': {'kind': 'http', 'host': 'proxy.test', 'port': 70000},
    });
    expect(badPort, startsWith('Error:'));
    expect(badPort, contains('proxy.port'));

    expect(await nodes.listNodes(), isEmpty);
  });

  test(
    'keyboard-interactive auth is accepted and extra_password stored',
    () async {
      final raw = await run('noklyr_add_node', {
        'label': 'OTP',
        'host': '10.0.0.79',
        'username': 'admin',
        'auth_kind': 'keyboard_interactive',
        'password': 'first-factor',
        'extra_password': '123456',
      });
      expect(raw, isNot(startsWith('Error:')));
      expect(decode(raw)['auth'], 'keyboardInteractive');

      final node = (await nodes.listNodes()).single;
      expect(node.authKind, SshAuthKind.keyboardInteractive);
      expect(node.sshKeyId, isNull);
      expect(node.password, 'first-factor');
      expect(node.extraPassword, '123456');
    },
  );

  test('update node accepts forwards, env merge and jumps chain', () async {
    await run('noklyr_add_node', baseNode('A', '10.0.0.80'));
    final hop =
        decode(await run('noklyr_add_node', baseNode('Hop', '10.0.0.81')))['id']
            as String;

    final raw = await run('noklyr_update_node', {
      'node': 'A',
      'env': {'LATE': 'yes'},
      'forwards': [
        {
          'type': 'remote',
          'bind_host': '127.0.0.1',
          'bind_port': 9000,
          'target_host': 'localhost',
          'target_port': 9001,
          'enabled': false,
        },
      ],
      'jump_chain': ['Hop'],
      'agent_forwarding': true,
      'keep_alive_seconds': 5,
    });
    expect(raw, isNot(startsWith('Error:')));

    final node = (await nodes.listNodes()).firstWhere((n) => n.label == 'A');
    expect(node.env, {'LATE': 'yes'});
    expect(node.forwards.single.type, SshForwardType.remote);
    expect(node.forwards.single.bindPort, 9000);
    expect(node.forwards.single.enabled, isFalse);
    expect(node.jumpChainNodeIds, [hop]);
    expect(node.agentForwarding, isTrue);
    expect(node.keepAliveSeconds, 5);
    // Untold fields are preserved.
    expect(node.host, '10.0.0.80');
    expect(node.username, 'deploy');
    expect(node.password, 's3cret');
  });
}
