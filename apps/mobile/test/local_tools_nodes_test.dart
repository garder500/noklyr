import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/agent_repository.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/repositories/storage_repository.dart';
import 'package:noklyr/data/services/local_tools_registry.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// The agent must reach every node field the manual form reaches.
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
    );
  });

  tearDown(() async {
    await db.close();
  });

  HarnessToolDefinition tool(String name) => HarnessToolDefinition(
        name: name,
        description: '',
        inputSchema: const {},
        source: HarnessToolSource.localSsh,
      );

  Future<String> run(String name, Map<String, dynamic> args) =>
      registry.executeTool(tool(name), args);

  test('add node with password stores the credential', () async {
    final raw = await run('noklyr_add_node', {
      'label': 'VPS',
      'host': '10.0.0.5',
      'username': 'deploy',
      'auth': 'password',
      'password': 's3cret',
    });
    final result = jsonDecode(raw) as Map<String, dynamic>;
    expect(result['auth'], 'password');

    final created = (await nodes.listNodes()).single;
    expect(created.label, 'VPS');
    expect(created.authKind, SshAuthKind.password);
    expect(created.password, 's3cret');
    expect(created.sshKeyId, isNull);
  });

  test('password auth without a password is refused', () async {
    final raw = await run('noklyr_add_node', {
      'label': 'VPS',
      'host': '10.0.0.5',
      'auth': 'password',
    });
    expect(raw, contains('requires a non-empty'));
    expect(await nodes.listNodes(), isEmpty);
  });

  test('an imported key is selected by label', () async {
    final keyRaw = await run('noklyr_save_key', {
      'label': 'ops',
      'private_key_pem': '-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n'
          '-----END OPENSSH PRIVATE KEY-----',
      'algorithm': 'ed25519',
    });
    final keyId = (jsonDecode(keyRaw) as Map<String, dynamic>)['id'] as String;

    final raw = await run('noklyr_add_node', {
      'label': 'Prod',
      'host': '10.0.0.9',
      'key': 'ops',
    });
    final result = jsonDecode(raw) as Map<String, dynamic>;
    expect(result['auth'], 'ed25519Key');
    expect(result['key'], keyId);

    final created = (await nodes.listNodes()).single;
    expect(created.sshKeyId, keyId);
    expect(created.authKind, SshAuthKind.ed25519Key);
  });

  test('bastion requires a jump host', () async {
    final raw = await run('noklyr_add_node', {
      'label': 'Behind',
      'host': '10.0.0.20',
      'auth': 'password',
      'password': 'x',
      'access_mode': 'bastion',
    });
    expect(raw, contains('requires "jump_host"'));
    expect(await nodes.listNodes(), isEmpty);
  });

  test('tunnel requires a remote port', () async {
    final raw = await run('noklyr_add_node', {
      'label': 'Tun',
      'host': '10.0.0.21',
      'auth': 'password',
      'password': 'x',
      'access_mode': 'tunnel',
    });
    expect(raw, contains('tunnel_remote_port'));
  });

  test('jump host and tunnel settings persist', () async {
    await run('noklyr_add_node', {
      'label': 'Bastion',
      'host': '10.0.0.1',
      'auth': 'password',
      'password': 'x',
    });
    final raw = await run('noklyr_add_node', {
      'label': 'Inner',
      'host': '10.0.0.30',
      'auth': 'password',
      'password': 'x',
      'access_mode': 'tunnel',
      'tunnel_remote_port': 2222,
      'jump_host': 'Bastion',
      'share_with_mcp': true,
    });
    expect(jsonDecode(raw)['tunnel_remote_port'], 2222);

    final inner = (await nodes.listNodes())
        .firstWhere((n) => n.label == 'Inner');
    final bastion = (await nodes.listNodes())
        .firstWhere((n) => n.label == 'Bastion');
    expect(inner.accessMode, SshAccessMode.reverseTunnel);
    expect(inner.jumpHostNodeId, bastion.id);
    expect(inner.tunnelRemotePort, 2222);
    expect(inner.shareWithMcp, isTrue);
  });

  test('update node changes fields and keeps the untold ones', () async {
    await run('noklyr_add_node', {
      'label': 'Old',
      'host': '10.0.0.40',
      'username': 'root',
      'auth': 'password',
      'password': 'keepme',
      'tags': 'a,b',
    });

    final raw = await run('noklyr_update_node', {
      'node': 'Old',
      'label': 'New',
      'host': '10.0.0.41',
      'tags': 'c',
    });
    expect(jsonDecode(raw)['label'], 'New');

    final updated = (await nodes.listNodes()).single;
    expect(updated.label, 'New');
    expect(updated.host, '10.0.0.41');
    expect(updated.tags, ['c']);
    expect(updated.username, 'root');
    expect(updated.password, 'keepme');
  });

  test('accepting a host key pins the fingerprint', () async {
    await run('noklyr_add_node', {
      'label': 'Pin',
      'host': '10.0.0.50',
      'auth': 'password',
      'password': 'x',
    });

    final raw = await run('noklyr_accept_host_key', {
      'node': 'Pin',
      'fingerprint': 'SHA256:abc123',
    });
    expect(jsonDecode(raw)['accepted'], 'SHA256:abc123');

    final node = (await nodes.listNodes()).single;
    expect(node.hostKeyFingerprint, 'SHA256:abc123');
  });

  test('deleting a node removes it', () async {
    await run('noklyr_add_node', {
      'label': 'Gone',
      'host': '10.0.0.60',
      'auth': 'password',
      'password': 'x',
    });
    final raw = await run('noklyr_delete_node', {'node': 'Gone'});
    expect(jsonDecode(raw)['label'], 'Gone');
    expect(await nodes.listNodes(), isEmpty);
  });

  test('deleting a key removes it from the vault', () async {
    await run('noklyr_save_key', {
      'label': 'temp',
      'private_key_pem': '-----BEGIN OPENSSH PRIVATE KEY-----\nzz\n'
          '-----END OPENSSH PRIVATE KEY-----',
    });
    expect((await nodes.listKeys()).length, 1);

    await run('noklyr_delete_key', {'label': 'temp'});
    expect(await nodes.listKeys(), isEmpty);
  });
}
