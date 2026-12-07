import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Ouvre une connexion SSH (fabrique injectable pour tester sans réseau).
typedef SshConnector = Future<SshConnection> Function(
  SshNode node, {
  SshKeyRecord? key,
  String? trustFingerprint,
  SshNode? jumpNode,
  SshKeyRecord? jumpKey,
  String? jumpTrustFingerprint,
});

/// Ouvre le sous-système SFTP d'un client déjà authentifié.
typedef SftpChannelOpener = Future<SftpClient> Function(SSHClient client);

/// Pool de connexions SSH réutilisables.
///
/// Une seule connexion vivante par clé `(node.id, key.id, jumpNode.id)`.
/// Les commandes et les opérations SFTP d'une même clé sont **sérialisées**
/// (jamais deux opérations en vol sur le même [SSHClient]), une panne de
/// socket déclenche **une** reconnexion, et une session inactive depuis
/// [idleTimeout] est fermée automatiquement.
class SshConnectionPool {
  SshConnectionPool({
    required this.service,
    SshConnector? connector,
    SftpChannelOpener? sftpOpener,
    this.idleTimeout = const Duration(seconds: 90),
    this.commandTimeout = const Duration(seconds: 25),
  })  : _connector = connector ?? service.connect,
        _sftpOpener = sftpOpener ?? _openSftpChannel;

  /// Service utilisé par le connecteur par défaut.
  final SshService service;

  /// Délai d'inactivité avant fermeture d'une session.
  final Duration idleTimeout;

  /// Délai maximal d'une commande (et de l'ouverture d'un canal SFTP).
  final Duration commandTimeout;

  final SshConnector _connector;
  final SftpChannelOpener _sftpOpener;
  final Map<String, _PooledSession> _sessions = <String, _PooledSession>{};

  /// Nombre de sessions actuellement ouvertes (utile aux tests).
  int get openConnections => _sessions.length;

  static Future<SftpClient> _openSftpChannel(SSHClient client) => client.sftp();

  /// Exécute [command] sur une connexion réutilisée.
  ///
  /// Même sémantique de retour que [SshService.execOneShot] (stdout/stderr/
  /// exitCode), sans nouveau TCP + handshake + auth à chaque appel.
  Future<SnippetExecutionResult> exec(
    SshNode node,
    String command, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) async {
    final args = _ConnectArgs(
      node: node,
      key: key,
      trustFingerprint: trustFingerprint,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
      jumpTrustFingerprint: jumpTrustFingerprint,
    );
    final session = await _sessionFor(args);
    return _serialize(session, () async {
      _touch(session);
      try {
        return await _runCommand(session, command);
      } catch (error) {
        if (!_looksDisconnected(error)) rethrow;
        await _reconnect(session, args);
        return _runCommand(session, command);
      }
    });
  }

  /// Exécute [action] avec le canal SFTP de la session [node].
  ///
  /// Le [SftpClient] est ouvert **une fois par session** puis réutilisé.
  /// L'appelant ne doit pas fermer le canal : [evict] et [closeAll] s'en
  /// chargent.
  Future<T> withSftp<T>(
    SshNode node,
    Future<T> Function(SftpClient sftp) action, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) async {
    final args = _ConnectArgs(
      node: node,
      key: key,
      trustFingerprint: trustFingerprint,
      jumpNode: jumpNode,
      jumpKey: jumpKey,
      jumpTrustFingerprint: jumpTrustFingerprint,
    );
    final session = await _sessionFor(args);
    return _serialize(session, () async {
      _touch(session);
      final sftp = await _sftpFor(session, args);
      try {
        return await action(sftp);
      } catch (error) {
        // Canal mort : ne pas le garder en cache pour l'appel suivant.
        if (_looksDisconnected(error)) session.sftp = null;
        rethrow;
      }
    });
  }

  /// Ferme toutes les sessions du nœud [nodeId].
  Future<void> evict(String nodeId) async {
    final prefix = '$nodeId\u0000';
    final targets = [
      for (final session in _sessions.values)
        if (session.key.startsWith(prefix)) session,
    ];
    for (final session in targets) {
      await _closeSession(session);
    }
  }

  /// Ferme toutes les sessions ouvertes.
  Future<void> closeAll() async {
    final targets = _sessions.values.toList(growable: false);
    for (final session in targets) {
      await _closeSession(session);
    }
  }

  Future<_PooledSession> _sessionFor(_ConnectArgs args) async {
    final key = args.poolKey;
    final existing = _sessions[key];
    if (existing != null) return existing;
    final session = _PooledSession(
      key: key,
      connection: _connector(
        args.node,
        key: args.key,
        trustFingerprint: args.trustFingerprint,
        jumpNode: args.jumpNode,
        jumpKey: args.jumpKey,
        jumpTrustFingerprint: args.jumpTrustFingerprint,
      ),
    );
    _sessions[key] = session;
    // Échec de connexion : ne pas laisser une session morte dans le pool.
    try {
      await session.connection;
    } catch (_) {
      if (identical(_sessions[key], session)) _sessions.remove(key);
      session.closed = true;
      rethrow;
    }
    return session;
  }

  Future<T> _serialize<T>(
    _PooledSession session,
    Future<T> Function() action,
  ) {
    final previous = session.tail;
    final release = Completer<void>();
    session.tail = release.future;
    return previous.then((_) async {
      if (session.closed) {
        release.complete();
        throw SSHStateError('Connexion SSH déjà fermée pour « ${session.key} ».');
      }
      session.inFlight++;
      try {
        return await action();
      } finally {
        session.inFlight--;
        if (!release.isCompleted) release.complete();
      }
    });
  }

  Future<SnippetExecutionResult> _runCommand(
    _PooledSession session,
    String command,
  ) async {
    final watch = Stopwatch()..start();
    final connection = await session.connection.timeout(commandTimeout);
    final shell = await connection.client.execute(command).timeout(commandTimeout);
    final buffers = await Future.wait<List<int>>([
      shell.stdout.fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk)),
      shell.stderr.fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk)),
    ]).timeout(commandTimeout);
    await shell.done.timeout(commandTimeout);
    watch.stop();
    return SnippetExecutionResult(
      command: command,
      stdout: utf8.decode(buffers[0], allowMalformed: true),
      stderr: utf8.decode(buffers[1], allowMalformed: true),
      exitCode: shell.exitCode ?? 0,
      durationMs: watch.elapsedMilliseconds,
      verifiedFingerprint: connection.fingerprint,
    );
  }

  Future<SftpClient> _sftpFor(
    _PooledSession session,
    _ConnectArgs args,
  ) async {
    final cached = session.sftp;
    if (cached != null) return cached;
    try {
      final connection = await session.connection.timeout(commandTimeout);
      return session.sftp =
          await _sftpOpener(connection.client).timeout(commandTimeout);
    } catch (error) {
      if (!_looksDisconnected(error)) rethrow;
      await _reconnect(session, args);
      final connection = await session.connection.timeout(commandTimeout);
      return session.sftp =
          await _sftpOpener(connection.client).timeout(commandTimeout);
    }
  }

  Future<void> _reconnect(_PooledSession session, _ConnectArgs args) async {
    try {
      await session.sftp?.close();
    } catch (_) {
      // Canal déjà tombé avec la connexion.
    }
    session.sftp = null;
    try {
      _closeConnection(await session.connection);
    } catch (_) {
      // La connexion précédente n'a jamais abouti.
    }
    session.connection = _connector(
      args.node,
      key: args.key,
      trustFingerprint: args.trustFingerprint,
      jumpNode: args.jumpNode,
      jumpKey: args.jumpKey,
      jumpTrustFingerprint: args.jumpTrustFingerprint,
    );
    // Échoue vite si la reconnexion échoue (un seul retry, pas de boucle).
    await session.connection.timeout(commandTimeout);
  }

  void _touch(_PooledSession session) {
    session.idleTimer?.cancel();
    session.idleTimer = Timer(idleTimeout, () {
      if (session.inFlight > 0) {
        _touch(session);
        return;
      }
      unawaited(_closeSession(session));
    });
  }

  Future<void> _closeSession(_PooledSession session) async {
    if (session.closed) return;
    session.closed = true;
    session.idleTimer?.cancel();
    if (identical(_sessions[session.key], session)) {
      _sessions.remove(session.key);
    }
    await session.tail;
    try {
      await session.sftp?.close();
    } catch (_) {
      // Canal déjà fermé.
    }
    session.sftp = null;
    try {
      _closeConnection(await session.connection);
    } catch (_) {
      // Jamais connectée.
    }
  }

  static void _closeConnection(SshConnection connection) {
    connection.client.close();
    connection.jumpClient?.close();
    for (final client in connection.jumpClients) {
      if (identical(client, connection.jumpClient)) continue;
      client.close();
    }
  }

  /// Panne réseau / socket / canal fermé : seule cause de reconnexion.
  static bool _looksDisconnected(Object error) {
    if (error is SSHStateError ||
        error is SSHSocketError ||
        error is SSHDisconnectError ||
        error is SocketException) {
      return true;
    }
    final text = error.toString().toLowerCase();
    return text.contains('socket') ||
        text.contains('connection closed') ||
        text.contains('channel closed') ||
        text.contains('broken pipe');
  }
}

class _ConnectArgs {
  const _ConnectArgs({
    required this.node,
    this.key,
    this.trustFingerprint,
    this.jumpNode,
    this.jumpKey,
    this.jumpTrustFingerprint,
  });

  final SshNode node;
  final SshKeyRecord? key;
  final String? trustFingerprint;
  final SshNode? jumpNode;
  final SshKeyRecord? jumpKey;
  final String? jumpTrustFingerprint;

  String get poolKey =>
      '${node.id}\u0000${key?.id ?? ''}\u0000${jumpNode?.id ?? ''}';
}

class _PooledSession {
  _PooledSession({required this.key, required this.connection});

  final String key;

  /// Connexion courante (remplacée lors d'une reconnexion).
  Future<SshConnection> connection;
  SftpClient? sftp;
  Timer? idleTimer;
  Future<void> tail = Future<void>.value();
  bool closed = false;
  int inFlight = 0;
}
