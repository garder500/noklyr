import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:noklyr/domain/models/noklyr_models.dart';

/// Erreur de transport vers un proxy SSH (HTTP CONNECT / SOCKS5).
///
/// Le message est rédigé en français : il est destiné à être affiché tel quel
/// dans l'UI ou renvoyé à l'agent (`Error: …`).
class SshProxyException implements Exception {
  const SshProxyException(this.message);

  /// Message lisible (français) décrivant la cause exacte du refus.
  final String message;

  @override
  String toString() => message;
}

/// Ouvre une connexion TCP vers [host]:[port] en passant éventuellement par le
/// proxy décrit par [proxy].
///
/// * proxy nul ou non configuré → `Socket.connect` direct ;
/// * [SshProxyKind.http] → `CONNECT host:port HTTP/1.1` (+ Basic auth) et
///   vérification d'une réponse `200` ;
/// * [SshProxyKind.socks5] → handshake RFC 1928 (méthode `0x00` ou `0x02`
///   user/pass RFC 1929), adressage par nom de domaine (`0x03`).
///
/// [timeout] borne la connexion TCP **et** le handshake : à expiration, le
/// socket est détruit puis une [SshProxyException] est levée.
///
/// Le socket renvoyé « rejoue » les octets déjà consommés pendant le handshake
/// (le serveur SSH peut envoyer sa bannière avant même que l'on ait fini de
/// lire la réponse du proxy) : aucun octet n'est perdu.
Future<Socket> openSshSocket({
  required String host,
  required int port,
  SshProxyConfig? proxy,
  Duration timeout = const Duration(seconds: 15),
}) async {
  final targetHost = host.trim();
  if (targetHost.isEmpty) {
    throw const SshProxyException('Hôte SSH vide : connexion impossible.');
  }
  if (port <= 0 || port > 65535) {
    throw SshProxyException('Port SSH invalide ($port).');
  }

  final config = proxy;
  if (config == null || !config.isConfigured) {
    try {
      return await Socket.connect(targetHost, port, timeout: timeout);
    } on TimeoutException {
      throw SshProxyException(
        'Connexion directe à $targetHost:$port expirée après '
        '${timeout.inSeconds}s.',
      );
    } on SocketException catch (e) {
      throw SshProxyException(
        'Connexion directe à $targetHost:$port impossible : ${e.message}.',
      );
    }
  }

  final proxyHost = config.host!.trim();
  final proxyPort = config.effectivePort;
  final label = config.kind.label;

  final Socket socket;
  try {
    socket = await Socket.connect(proxyHost, proxyPort, timeout: timeout);
  } on TimeoutException {
    throw SshProxyException(
      'Proxy $label injoignable : $proxyHost:$proxyPort expiré après '
      '${timeout.inSeconds}s.',
    );
  } on SocketException catch (e) {
    throw SshProxyException(
      'Proxy $label injoignable ($proxyHost:$proxyPort) : ${e.message}.',
    );
  }

  final pump = _SocketPump(socket);
  try {
    final Future<void> handshake = switch (config.kind) {
      SshProxyKind.socks5 => _socks5Handshake(pump, config, targetHost, port),
      SshProxyKind.http => _httpConnectHandshake(
        pump,
        config,
        targetHost,
        port,
      ),
      SshProxyKind.none => throw const SshProxyException(
        'Configuration proxy invalide.',
      ),
    };
    await handshake.timeout(timeout);
    return pump.detach(socket);
  } on TimeoutException {
    pump.destroy();
    throw SshProxyException(
      'Proxy $label : délai de handshake dépassé (${timeout.inSeconds}s) '
      'pour $targetHost:$port.',
    );
  } on SshProxyException {
    pump.destroy();
    rethrow;
  } on SocketException catch (e) {
    pump.destroy();
    throw SshProxyException('Proxy $label : connexion interrompue (${e.message}).');
  } catch (e) {
    pump.destroy();
    throw SshProxyException('Proxy $label : échec du handshake ($e).');
  }
}

// ---------------------------------------------------------------------------
// SOCKS5 (RFC 1928 / RFC 1929)
// ---------------------------------------------------------------------------

Future<void> _socks5Handshake(
  _SocketPump pump,
  SshProxyConfig proxy,
  String host,
  int port,
) async {
  final username = proxy.username?.trim() ?? '';
  final hasCredentials = username.isNotEmpty;
  final methods = hasCredentials ? const [0x00, 0x02] : const [0x00];

  pump.write(<int>[0x05, methods.length, ...methods]);
  final greeting = await pump.read(2);
  if (greeting[0] != 0x05) {
    throw SshProxyException(
      'Le proxy SOCKS5 ne parle pas SOCKS5 (version ${greeting[0]}).',
    );
  }
  final method = greeting[1];
  if (method == 0xFF) {
    throw const SshProxyException(
      'Le proxy SOCKS5 refuse toutes les méthodes d\'authentification '
      'proposées.',
    );
  }
  if (method == 0x02) {
    if (!hasCredentials) {
      throw const SshProxyException(
        'Le proxy SOCKS5 exige un utilisateur/mot de passe : aucun n\'est '
        'configuré.',
      );
    }
    final userBytes = utf8.encode(username);
    final passBytes = utf8.encode(proxy.password ?? '');
    if (userBytes.length > 255 || passBytes.length > 255) {
      throw const SshProxyException(
        'Identifiants SOCKS5 trop longs (255 octets maximum).',
      );
    }
    pump.write(<int>[
      0x01,
      userBytes.length,
      ...userBytes,
      passBytes.length,
      ...passBytes,
    ]);
    final authReply = await pump.read(2);
    if (authReply[0] != 0x01 || authReply[1] != 0x00) {
      throw const SshProxyException(
        'Authentification SOCKS5 refusée par le proxy (utilisateur ou mot de '
        'passe invalide).',
      );
    }
  } else if (method != 0x00) {
    throw SshProxyException(
      'Méthode d\'authentification SOCKS5 non supportée '
      '(0x${method.toRadixString(16)}).',
    );
  }

  final hostBytes = utf8.encode(host);
  if (hostBytes.length > 255) {
    throw const SshProxyException('Nom d\'hôte trop long pour SOCKS5.');
  }
  pump.write(<int>[
    0x05,
    0x01, // CONNECT
    0x00,
    0x03, // adressage par nom de domaine
    hostBytes.length,
    ...hostBytes,
    (port >> 8) & 0xFF,
    port & 0xFF,
  ]);

  final reply = await pump.read(4);
  if (reply[0] != 0x05) {
    throw const SshProxyException('Réponse SOCKS5 invalide (version).');
  }
  if (reply[1] != 0x00) {
    throw SshProxyException(
      'Le proxy SOCKS5 a refusé $host:$port (${_socksReplyLabel(reply[1])}).',
    );
  }

  // Consomme l'adresse de rebond renvoyée par le proxy (BND.ADDR/BND.PORT).
  switch (reply[3]) {
    case 0x01:
      await pump.read(4 + 2);
    case 0x04:
      await pump.read(16 + 2);
    case 0x03:
      final length = (await pump.read(1))[0];
      await pump.read(length + 2);
    default:
      throw SshProxyException(
        'Réponse SOCKS5 illisible (type d\'adresse ${reply[3]}).',
      );
  }
}

String _socksReplyLabel(int code) => switch (code) {
  0x01 => 'erreur générale du serveur',
  0x02 => 'connexion non autorisée par les règles',
  0x03 => 'réseau injoignable',
  0x04 => 'hôte injoignable',
  0x05 => 'connexion refusée',
  0x06 => 'TTL expiré',
  0x07 => 'commande non supportée',
  0x08 => 'type d\'adresse non supporté',
  _ => 'code $code',
};

// ---------------------------------------------------------------------------
// HTTP CONNECT
// ---------------------------------------------------------------------------

Future<void> _httpConnectHandshake(
  _SocketPump pump,
  SshProxyConfig proxy,
  String host,
  int port,
) async {
  final username = proxy.username?.trim() ?? '';
  final authHeader = username.isEmpty
      ? ''
      : 'Proxy-Authorization: Basic '
            '${base64Encode(utf8.encode('$username:${proxy.password ?? ''}'))}\r\n';

  pump.write(
    utf8.encode(
      'CONNECT $host:$port HTTP/1.1\r\n'
      'Host: $host:$port\r\n'
      '$authHeader'
      'Proxy-Connection: Keep-Alive\r\n'
      '\r\n',
    ),
  );

  final headerBytes = await pump.readUntil(const [0x0D, 0x0A, 0x0D, 0x0A]);
  final header = latin1.decode(headerBytes, allowInvalid: true);
  final statusLine = header.split('\r\n').first.trim();
  final match = RegExp(r'^HTTP/\d(?:\.\d)?\s+(\d{3})').firstMatch(statusLine);
  if (match == null) {
    throw SshProxyException('Réponse HTTP du proxy illisible : "$statusLine".');
  }
  final code = int.parse(match.group(1)!);
  if (code == 200) return;

  throw SshProxyException(
    code == 407
        ? 'Le proxy HTTP refuse l\'authentification (407) : vérifie '
              'utilisateur et mot de passe du proxy.'
        : 'Le proxy HTTP a refusé CONNECT $host:$port (code $code'
              '${code == 403 ? ' · destination interdite' : ''}).',
  );
}

// ---------------------------------------------------------------------------
// Pompage du socket pendant le handshake
// ---------------------------------------------------------------------------

/// Consomme le socket **une seule fois** (un `Socket` Dart ne peut être écouté
/// qu'une fois) et permet :
/// * de lire des blocs de taille fixe / jusqu'à un terminateur ;
/// * de « rendre » le socket avec les octets excédentaires rejoués au
///   consommateur suivant (le client SSH).
class _SocketPump {
  _SocketPump(this._socket) {
    _sub = _socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: false,
    );
  }

  final Socket _socket;
  late final StreamSubscription<Uint8List> _sub;
  final List<int> _buffer = <int>[];
  StreamController<Uint8List>? _out;
  Completer<void>? _waiter;
  Object? _error;
  bool _done = false;

  void write(List<int> bytes) => _socket.add(bytes);

  void _onData(Uint8List data) {
    final out = _out;
    if (out != null) {
      out.add(data);
      return;
    }
    _buffer.addAll(data);
    _wake();
  }

  void _onError(Object error, StackTrace stack) {
    _error = error;
    _wake();
  }

  void _onDone() {
    _done = true;
    _wake();
  }

  void _wake() {
    final waiter = _waiter;
    if (waiter != null && !waiter.isCompleted) {
      _waiter = null;
      waiter.complete();
    }
  }

  Future<void> _awaitMore() {
    if (_error != null) {
      throw SshProxyException('Proxy : connexion interrompue ($_error).');
    }
    if (_done) {
      throw const SshProxyException(
        'Proxy : connexion fermée prématurément pendant le handshake.',
      );
    }
    final waiter = Completer<void>();
    _waiter = waiter;
    return waiter.future;
  }

  /// Lit exactement [count] octets.
  Future<List<int>> read(int count) async {
    while (_buffer.length < count) {
      await _awaitMore();
    }
    final chunk = _buffer.sublist(0, count);
    _buffer.removeRange(0, count);
    return chunk;
  }

  /// Lit jusqu'au terminateur [terminator] (inclus), avec une borne stricte.
  Future<List<int>> readUntil(
    List<int> terminator, {
    int limit = 16384,
  }) async {
    while (true) {
      final index = _indexOfTerminator(terminator);
      if (index >= 0) {
        final end = index + terminator.length;
        final chunk = _buffer.sublist(0, end);
        _buffer.removeRange(0, end);
        return chunk;
      }
      if (_buffer.length > limit) {
        throw const SshProxyException(
          'Proxy HTTP : en-tête de réponse trop volumineux.',
        );
      }
      await _awaitMore();
    }
  }

  int _indexOfTerminator(List<int> terminator) {
    final limit = _buffer.length - terminator.length;
    for (var i = 0; i <= limit; i++) {
      var matched = true;
      for (var j = 0; j < terminator.length; j++) {
        if (_buffer[i + j] != terminator[j]) {
          matched = false;
          break;
        }
      }
      if (matched) return i;
    }
    return -1;
  }

  /// Rend un [Socket] qui rejoue les octets déjà lus puis relaie le reste.
  Socket detach(Socket inner) => _PrefixedSocket(this, inner);

  void destroy() {
    _out?.close();
    _out = null;
    _sub.cancel();
    _socket.destroy();
  }

  Stream<Uint8List> _attach() {
    final controller = StreamController<Uint8List>(sync: true);
    controller.onListen = () {
      if (_buffer.isNotEmpty) {
        controller.add(Uint8List.fromList(_buffer));
        _buffer.clear();
      }
      _out = controller;
      _sub.resume();
    };
    controller.onPause = () => _sub.pause();
    controller.onResume = () => _sub.resume();
    controller.onCancel = () async {
      _out = null;
      await _sub.cancel();
    };
    return controller.stream;
  }
}

/// Socket qui préfixe le flux avec les octets consommés par le handshake.
///
/// Seuls les membres réellement utilisés par `dartssh2` (`listen`, `add`,
/// `close`, `done`, `destroy`, `flush`) sont délégués explicitement ; le reste
/// passe par [noSuchMethod].
class _PrefixedSocket implements Socket {
  _PrefixedSocket(this._pump, this._inner);

  final _SocketPump _pump;
  final Socket _inner;
  Stream<Uint8List>? _stream;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final stream = _stream ??= _pump._attach();
    return stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  void add(List<int> data) => _inner.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<List<int>> stream) => _inner.addStream(stream);

  @override
  Future<void> close() => _inner.close();

  @override
  Future<void> get done => _inner.done;

  @override
  void destroy() => _inner.destroy();

  @override
  Future<void> flush() => _inner.flush();

  @override
  void write(Object? object) => _inner.write(object);

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _inner.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _inner.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _inner.writeln(object);

  @override
  Encoding get encoding => _inner.encoding;

  @override
  set encoding(Encoding value) => _inner.encoding = value;

  @override
  InternetAddress get address => _inner.address;

  @override
  int get port => _inner.port;

  @override
  InternetAddress get remoteAddress => _inner.remoteAddress;

  @override
  int get remotePort => _inner.remotePort;

  @override
  bool setOption(SocketOption option, bool enabled) =>
      _inner.setOption(option, enabled);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}
