import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/ssh/ssh_connection_pool.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

SshNode _node() => SshNode(
      id: 'node-1',
      label: 'vps',
      host: '10.0.0.10',
      port: 22,
      username: 'ops',
      authKind: SshAuthKind.password,
      password: 'pw',
      createdAt: DateTime.utc(2026, 12, 7),
    );

SshConnection _connection(SSHClient client) => (
      client: client,
      fingerprint: 'SHA256:test',
      jumpClient: null,
      jumpFingerprint: null,
      jumpClients: const <SSHClient>[],
    );

class _FakeSshSession implements SSHSession {
  // Paramètres conservés pour les cas de test futurs (sortie en erreur).
  // ignore: unused_element_parameter
  _FakeSshSession({this.stdoutText = 'ok', this.exit = 0});

  final String stdoutText;
  final int exit;

  @override
  Stream<Uint8List> get stdout =>
      Stream<Uint8List>.value(Uint8List.fromList(utf8.encode(stdoutText)));

  @override
  Stream<Uint8List> get stderr => const Stream<Uint8List>.empty();

  @override
  Future<void> get done => Future<void>.value();

  @override
  int? get exitCode => exit;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSshClient implements SSHClient {
  // ignore: unused_element_parameter
  _FakeSshClient({this.onExecute, this.sftpClient});

  Future<SSHSession> Function(String command)? onExecute;
  final SftpClient? sftpClient;
  bool closed = false;
  int executions = 0;

  @override
  Future<SSHSession> execute(
    String command, {
    SSHPtyConfig? pty,
    SSHX11Config? x11,
    Map<String, String>? environment,
  }) {
    executions++;
    final handler = onExecute;
    if (handler != null) return handler(command);
    return Future<SSHSession>.value(_FakeSshSession());
  }

  @override
  Future<SftpClient> sftp() async =>
      sftpClient ?? (throw SSHStateError('SFTP indisponible'));

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  bool get isClosed => closed;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSftpClient implements SftpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('trois exec successifs ne créent qu’une seule connexion', () async {
    var created = 0;
    final clients = <_FakeSshClient>[];
    final pool = SshConnectionPool(
      service: const SshService(),
      connector: (node,
          {key,
          trustFingerprint,
          jumpNode,
          jumpKey,
          jumpTrustFingerprint}) async {
        created++;
        final client = _FakeSshClient(
          onExecute: (cmd) async => _FakeSshSession(stdoutText: 'out:$cmd'),
        );
        clients.add(client);
        return _connection(client);
      },
    );

    final first = await pool.exec(_node(), 'ls');
    await pool.exec(_node(), 'ls');
    final third = await pool.exec(_node(), 'cat');

    expect(created, 1);
    expect(pool.openConnections, 1);
    expect(first.stdout, 'out:ls');
    expect(third.stdout, 'out:cat');
    expect(clients.single.executions, 3);

    await pool.closeAll();
    expect(pool.openConnections, 0);
    expect(clients.single.closed, isTrue);
  });

  test('une erreur de socket déclenche une seule reconnexion', () async {
    var created = 0;
    final pool = SshConnectionPool(
      service: const SshService(),
      connector: (node,
          {key,
          trustFingerprint,
          jumpNode,
          jumpKey,
          jumpTrustFingerprint}) async {
        created++;
        final attempt = created;
        return _connection(
          _FakeSshClient(
            onExecute: (cmd) async {
              if (attempt == 1) throw SSHStateError('channel closed');
              return _FakeSshSession(stdoutText: 'recovered');
            },
          ),
        );
      },
    );

    final result = await pool.exec(_node(), 'uname -a');
    expect(result.stdout, 'recovered');
    expect(created, 2);

    await pool.closeAll();

    var failing = 0;
    final failingPool = SshConnectionPool(
      service: const SshService(),
      connector: (node,
          {key,
          trustFingerprint,
          jumpNode,
          jumpKey,
          jumpTrustFingerprint}) async {
        failing++;
        return _connection(
          _FakeSshClient(
            onExecute: (_) async => throw SSHStateError('channel closed'),
          ),
        );
      },
    );

    await expectLater(failingPool.exec(_node(), 'ls'), throwsA(isA<SSHStateError>()));
    expect(failing, 2, reason: 'un seul retry, jamais de boucle');
    await failingPool.closeAll();
  });

  test('idleTimeout écoulé ferme la session et force une reconnexion', () async {
    var created = 0;
    final pool = SshConnectionPool(
      service: const SshService(),
      idleTimeout: Duration.zero,
      connector: (node,
          {key,
          trustFingerprint,
          jumpNode,
          jumpKey,
          jumpTrustFingerprint}) async {
        created++;
        return _connection(_FakeSshClient());
      },
    );

    await pool.exec(_node(), 'ls');
    expect(created, 1);
    await Future<void>.delayed(Duration.zero);
    expect(pool.openConnections, 0);

    await pool.exec(_node(), 'ls');
    expect(created, 2);
  });

  test('withSftp réutilise le même SftpClient entre deux appels', () async {
    var opened = 0;
    final sftp = _FakeSftpClient();
    final pool = SshConnectionPool(
      service: const SshService(),
      sftpOpener: (client) async {
        opened++;
        return sftp;
      },
      connector: (node,
          {key,
          trustFingerprint,
          jumpNode,
          jumpKey,
          jumpTrustFingerprint}) async {
        return _connection(_FakeSshClient());
      },
    );

    final first = await pool.withSftp(_node(), (channel) async => channel);
    final second = await pool.withSftp(_node(), (channel) async => channel);

    expect(opened, 1);
    expect(identical(first, second), isTrue);
    await pool.closeAll();
  });

  test('les commandes concurrentes d’un même nœud sont sérialisées', () async {
    var inFlight = 0;
    var maxInFlight = 0;
    final pool = SshConnectionPool(
      service: const SshService(),
      connector: (node,
          {key,
          trustFingerprint,
          jumpNode,
          jumpKey,
          jumpTrustFingerprint}) async {
        return _connection(
          _FakeSshClient(
            onExecute: (_) async {
              inFlight++;
              if (inFlight > maxInFlight) maxInFlight = inFlight;
              await Future<void>.delayed(const Duration(milliseconds: 5));
              inFlight--;
              return _FakeSshSession();
            },
          ),
        );
      },
    );

    await Future.wait([
      pool.exec(_node(), 'a'),
      pool.exec(_node(), 'b'),
      pool.exec(_node(), 'c'),
    ]);
    expect(maxInFlight, 1);
    await pool.closeAll();
  });
}