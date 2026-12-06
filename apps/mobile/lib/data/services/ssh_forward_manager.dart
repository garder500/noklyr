import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// État d'exécution d'une règle de forwarding (`-L` / `-R` / `-D`).
enum SshForwardState { idle, starting, active, failed, stopped }

/// Vue immuable-en-lecture d'une règle en cours d'exécution.
///
/// L'UI (WS-E) lit [listenAddress] pour afficher « 127.0.0.1:8080 → db:5432 »
/// et [error] quand [state] vaut [SshForwardState.failed].
class SshForwardRuntime {
  SshForwardRuntime(this.rule);

  final SshPortForward rule;
  SshForwardState state = SshForwardState.idle;
  String? listenAddress;
  String? error;

  bool get isActive => state == SshForwardState.active;

  /// Résumé lisible : spec `ssh` + état.
  String get summary =>
      '${rule.spec} · ${switch (state) {
        SshForwardState.idle => 'en attente',
        SshForwardState.starting => 'ouverture…',
        SshForwardState.active => listenAddress ?? 'actif',
        SshForwardState.failed => 'échec : ${error ?? 'inconnu'}',
        SshForwardState.stopped => 'arrêté',
      }}';
}

/// Canal duplex minimal : un canal SSH forwardé ou un socket TCP local.
///
/// Cette abstraction permet de tester tout le pont de forwarding **sans SSH**
/// (le dialer de test renvoie un duplex branché sur un serveur echo local).
abstract class ForwardDuplex {
  Stream<Uint8List> get stream;

  void add(List<int> data);

  Future<void> close();

  void destroy();

  /// Duplex au-dessus d'un canal SSH (`forwardLocal`, `-R`, …).
  factory ForwardDuplex.fromChannel(SSHForwardChannel channel) =
      _ChannelDuplex;

  /// Duplex au-dessus d'un socket TCP (dialers de test, cibles locales).
  factory ForwardDuplex.fromSocket(Socket socket) = _SocketDuplex;
}

/// Ouvre un canal SSH vers `host:port` (implémentation `-L` par défaut).
typedef SshForwardDialer =
    Future<ForwardDuplex> Function(String host, int port);

/// Dialer adossé à une session SSH réelle.
SshForwardDialer sshClientDialer(SSHClient client) =>
    (host, port) async =>
        ForwardDuplex.fromChannel(await client.forwardLocal(host, port));

/// Gère les forwards (`-L`, `-R`, `-D`) d'une session SSH active.
///
/// * `-L` : `ServerSocket.bind(bindHost, bindPort)` puis, pour chaque client,
///   un canal [SshForwardDialer] vers `targetHost:targetPort` et un pont
///   bidirectionnel.
/// * `-R` : `client.forwardRemote(...)` ; chaque connexion entrante est
///   raccordée à `targetHost:targetPort` **côté téléphone**.
/// * `-D` : serveur SOCKS5 local via `client.forwardDynamic(...)` (signature
///   réelle de dartssh2 4.2 : `bindHost`/`bindPort`, pas `localAddress`).
///
/// Aucune exception ne fuit de [startAll] : chaque règle est isolée et son
/// échec est exposé dans [runtimes].
class SshForwardManager {
  SshForwardManager({SSHClient? client, SshForwardDialer? dialer})
    : _client = client,
      _dialer = dialer ?? (client == null ? null : sshClientDialer(client));

  final SSHClient? _client;
  final SshForwardDialer? _dialer;
  final List<SshForwardRuntime> _runtimes = [];
  final Map<SshForwardRuntime, _RunningForward> _running = {};

  /// Règles connues (actives, en échec ou arrêtées), dans l'ordre d'ouverture.
  List<SshForwardRuntime> get runtimes => List.unmodifiable(_runtimes);

  /// Règles actuellement ouvertes.
  List<SshForwardRuntime> get activeRuntimes =>
      _runtimes.where((r) => r.isActive).toList(growable: false);

  /// Ouvre toutes les règles [rules] ; une règle en échec n'empêche pas les
  /// autres. Les règles `enabled: false` sont enregistrées « arrêtées ».
  Future<void> startAll(Iterable<SshPortForward> rules) async {
    for (final rule in rules) {
      if (!rule.enabled) {
        _runtimes.add(SshForwardRuntime(rule)..state = SshForwardState.stopped);
        continue;
      }
      try {
        await start(rule);
      } catch (_) {
        // Déjà journalisé dans le runtime correspondant : on continue.
      }
    }
  }

  /// Ouvre une règle. Lève l'exception d'origine après avoir renseigné
  /// [SshForwardRuntime.error] sur le runtime créé.
  Future<void> start(SshPortForward rule) async {
    final runtime = SshForwardRuntime(rule);
    _runtimes.add(runtime);
    if (!rule.enabled) {
      runtime.state = SshForwardState.stopped;
      return;
    }
    runtime.state = SshForwardState.starting;
    final running = _RunningForward();
    try {
      switch (rule.type) {
        case SshForwardType.local:
          await _startLocal(runtime, running);
        case SshForwardType.remote:
          await _startRemote(runtime, running);
        case SshForwardType.dynamic:
          await _startDynamic(runtime, running);
      }
      _running[runtime] = running;
      runtime.state = SshForwardState.active;
    } catch (e) {
      runtime.state = SshForwardState.failed;
      runtime.error = describeForwardError(e);
      await running.close();
      rethrow;
    }
  }

  /// Ferme la ou les règles correspondant à [rule] (comparaison par `spec`).
  Future<void> stop(SshPortForward rule) async {
    final matches = _runtimes
        .where((r) => r.rule.spec == rule.spec)
        .toList(growable: false);
    for (final runtime in matches) {
      final running = _running.remove(runtime);
      await running?.close();
      runtime.state = SshForwardState.stopped;
      runtime.listenAddress = null;
    }
  }

  /// Ferme tous les forwards ouverts (ports libérés).
  Future<void> stopAll() async {
    final entries = _running.entries.toList(growable: false);
    _running.clear();
    for (final entry in entries) {
      await entry.value.close();
      entry.key.state = SshForwardState.stopped;
      entry.key.listenAddress = null;
    }
  }

  Future<void> _startLocal(
    SshForwardRuntime runtime,
    _RunningForward running,
  ) async {
    final dialer = _dialer;
    if (dialer == null) {
      throw StateError(
        'Forwarding local (-L) impossible : aucune session SSH (dialer) '
        'fournie.',
      );
    }
    final rule = runtime.rule;
    final targetHost = rule.targetHost ?? 'localhost';
    final targetPort = rule.targetPort ?? rule.bindPort;

    final server = await ServerSocket.bind(rule.bindHost, rule.bindPort);
    running.server = server;
    runtime.listenAddress = '${server.address.address}:${server.port}';

    running.subs.add(
      server.listen((socket) async {
        try {
          final duplex = await dialer(targetHost, targetPort);
          _bridge(socket, duplex, running);
        } catch (_) {
          socket.destroy();
        }
      }),
    );
  }

  Future<void> _startRemote(
    SshForwardRuntime runtime,
    _RunningForward running,
  ) async {
    final client = _client;
    if (client == null) {
      throw StateError(
        'Forwarding distant (-R) impossible : aucune session SSH active.',
      );
    }
    final rule = runtime.rule;
    final targetHost = rule.targetHost ?? 'localhost';
    final targetPort = rule.targetPort ?? rule.bindPort;

    final forward = await client.forwardRemote(
      host: rule.bindHost,
      port: rule.bindPort,
    );
    if (forward == null) {
      throw StateError(
        'Le serveur SSH a refusé le forwarding distant '
        '${rule.bindHost}:${rule.bindPort}.',
      );
    }
    running.remote = forward;
    runtime.listenAddress = '${forward.host}:${forward.port} (distant)';

    running.subs.add(
      forward.connections.listen((channel) async {
        try {
          final socket = await Socket.connect(targetHost, targetPort);
          _bridge(socket, ForwardDuplex.fromChannel(channel), running);
        } catch (_) {
          channel.destroy();
        }
      }),
    );
  }

  Future<void> _startDynamic(
    SshForwardRuntime runtime,
    _RunningForward running,
  ) async {
    final client = _client;
    if (client == null) {
      throw StateError(
        'Proxy SOCKS5 dynamique (-D) impossible : aucune session SSH active.',
      );
    }
    final rule = runtime.rule;
    final bindHost = rule.bindHost.trim().isEmpty ? '127.0.0.1' : rule.bindHost;
    final forward = await client.forwardDynamic(
      bindHost: bindHost,
      bindPort: rule.bindPort,
    );
    running.dynamicForward = forward;
    runtime.listenAddress = '${forward.host}:${forward.port}';
  }

  /// Pont bidirectionnel socket TCP ↔ canal [duplex] (SSH ou autre).
  void _bridge(Socket socket, ForwardDuplex duplex, _RunningForward running) {
    socket.setOption(SocketOption.tcpNoDelay, true);
    running.sockets.add(socket);

    running.subs.add(
      socket.listen(
        duplex.add,
        onError: (_, _) => duplex.destroy(),
        onDone: () => duplex.close(),
        cancelOnError: true,
      ),
    );
    running.subs.add(
      duplex.stream.listen(
        socket.add,
        onError: (_, _) => socket.destroy(),
        onDone: () => socket.close(),
        cancelOnError: true,
      ),
    );
  }
}

/// Message français prêt à afficher pour une erreur de forwarding.
String describeForwardError(Object error) {
  if (error is SocketException) {
    return 'Erreur réseau : ${error.message}.';
  }
  if (error is StateError) return error.message;
  return error.toString();
}

class _RunningForward {
  ServerSocket? server;
  SSHRemoteForward? remote;
  SSHDynamicForward? dynamicForward;
  final List<StreamSubscription<dynamic>> subs = [];
  final List<Socket> sockets = [];

  Future<void> close() async {
    for (final sub in subs) {
      await sub.cancel();
    }
    subs.clear();
    for (final socket in sockets) {
      socket.destroy();
    }
    sockets.clear();
    final serverRef = server;
    server = null;
    await serverRef?.close();
    final dynamicRef = dynamicForward;
    dynamicForward = null;
    await dynamicRef?.close();
    remote?.close();
    remote = null;
  }
}

class _ChannelDuplex implements ForwardDuplex {
  _ChannelDuplex(this._channel);

  final SSHForwardChannel _channel;

  @override
  Stream<Uint8List> get stream => _channel.stream;

  @override
  void add(List<int> data) => _channel.sink.add(data);

  @override
  Future<void> close() => _channel.close();

  @override
  void destroy() => _channel.destroy();
}

class _SocketDuplex implements ForwardDuplex {
  _SocketDuplex(this._socket);

  final Socket _socket;

  @override
  Stream<Uint8List> get stream => _socket;

  @override
  void add(List<int> data) => _socket.add(data);

  @override
  Future<void> close() => _socket.close();

  @override
  void destroy() => _socket.destroy();
}
