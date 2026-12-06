/// Transport multijoueur « À distance (relais) » conforme à `docs/relay-protocol.md`.
///
/// L'hôte crée une salle via `POST /v1/rooms`, publie la page du mini-jeu via
/// `PUT /v1/rooms/{id}/page`, puis ouvre un WebSocket sortant sur
/// `/v1/rooms/{id}/ws?ht=<hostToken>`. Aucun port entrant n'est ouvert sur le
/// téléphone ; les modes locaux n'utilisent jamais ce transport.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'game_net_transport.dart';
import 'relay_preferences.dart';

/// Construit la page HTML envoyée au relais pour les invités navigateur.
typedef RelayPageBuilder = String Function(String roomId, String guestToken);

/// Ouvre la connexion WebSocket (injectable dans les tests).
typedef RelayWebSocketConnector = Future<WebSocket> Function(Uri uri);

const _httpTimeout = Duration(seconds: 10);
const _wsTimeout = Duration(seconds: 8);
const _hostPeerId = 'host';

/// Session distante via `noklyr-relay` : hôte ou invité (via URL `/r/{id}?t=`).
class RelayGameTransport implements GameNetTransport {
  RelayGameTransport({
    this.baseUrl,
    this.pageBuilder,
    this.httpClient,
    RelayWebSocketConnector? webSocketConnector,
    this.pingInterval = const Duration(seconds: 15),
    this.reconnectDelays = const [
      Duration(milliseconds: 500),
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 3),
      Duration(seconds: 5),
      Duration(seconds: 6),
      Duration(seconds: 6),
    ],
  }) : _connectWs = webSocketConnector ?? _defaultConnectWs;

  static Future<WebSocket> _defaultConnectWs(Uri uri) =>
      WebSocket.connect(uri.toString());

  final String? baseUrl;
  final RelayPageBuilder? pageBuilder;
  final http.Client? httpClient;
  final RelayWebSocketConnector _connectWs;
  final Duration? pingInterval;
  final List<Duration> reconnectDelays;

  final _events = StreamController<GameNetEvent>.broadcast();
  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  Uri? _hostWsUri;
  Completer<void>? _resumeNudge;
  bool _reconnecting = false;
  int _reconnectGen = 0;
  List<GameNetPeer> _peers = const <GameNetPeer>[];
  String _myId = '';
  String _hostName = '';
  bool _hosting = false;
  bool _connected = false;
  bool _left = true;

  /// Triggers an immediate host reconnect retry when returning from background.
  void reconnectNow() {
    if (!_reconnecting || _left) return;
    final nudge = _resumeNudge;
    if (nudge != null && !nudge.isCompleted) {
      nudge.complete();
    }
  }

  @override
  GameNetKind get kind => GameNetKind.relay;

  @override
  bool get isHost => _hosting;

  @override
  String get hostName => _hostName;

  @override
  bool get isConnected => _connected && !_left;

  @override
  List<GameNetPeer> get peers => _peers;

  @override
  Stream<GameNetEvent> get events => _events.stream;

  @override
  Future<GameNetInvite> host({
    required String gameId,
    required String playerName,
    int? port,
  }) async {
    await leave();
    final normalized = _requireBaseUrl(baseUrl);
    final baseUri = Uri.parse(normalized);

    final created = await _createRoom(
      baseUri: baseUri,
      hostName: playerName,
      gameId: gameId,
    );
    if (pageBuilder != null) {
      final html = pageBuilder!(created.roomId, created.guestToken);
      await _publishPage(
        baseUri: baseUri,
        roomId: created.roomId,
        hostToken: created.hostToken,
        html: html,
      );
    }

    final wsUri = _wsUriFromBase(
      baseUri,
      path: '/v1/rooms/${Uri.encodeComponent(created.roomId)}/ws',
      query: {'ht': created.hostToken},
    );
    await _openSocket(
      wsUri: wsUri,
      isHost: true,
      hostName: playerName,
    );

    return GameNetInvite(
      kind: GameNetKind.relay,
      code: created.joinUrl,
      hostName: playerName,
      gameId: gameId,
    );
  }

  @override
  Future<void> join(GameNetInvite invite, {required String playerName}) async {
    await leave();
    if (invite.kind != GameNetKind.relay) {
      throw const GameNetException('bad_invite', 'Invitation non distante.');
    }
    final parsed = _parseGuestJoinUrl(invite.code);
    final wsUri = _wsUriFromBase(
      parsed.baseUri,
      path: '/v1/rooms/${Uri.encodeComponent(parsed.roomId)}/ws',
      query: {'t': parsed.guestToken},
    );
    await _openSocket(
      wsUri: wsUri,
      isHost: false,
      hostName: invite.hostName,
      hello: {'t': 'hello', 'name': playerName, 'game': invite.gameId},
    );
  }

  @override
  Future<void> send(Map<String, dynamic> payload, {String? toPeerId}) async {
    final socket = _socket;
    if (_left || socket == null || !_connected) {
      throw const GameNetException('not_connected', 'Session relais fermée.');
    }
    socket.add(encodeJson({
      't': 'msg',
      'from': _myId,
      'payload': payload,
      'to': ?toPeerId,
    }));
  }

  @override
  Future<void> leave() async {
    if (_left) return;
    _left = true;
    _reconnecting = false;
    _reconnectGen++;
    _hostWsUri = null;
    final nudge = _resumeNudge;
    _resumeNudge = null;
    if (nudge != null && !nudge.isCompleted) nudge.complete();
    _connected = false;
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      try {
        socket.add(encodeJson({
          't': 'bye',
          'reason': _hosting ? 'host_left' : 'left',
        }));
      } catch (_) {
        // socket déjà fermée
      }
      _closeQuietly(socket);
    }
    final sub = _socketSub;
    _socketSub = null;
    await sub?.cancel();
    _hosting = false;
    _myId = '';
    _peers = const <GameNetPeer>[];
    _emit(const GameNetClosed(reason: 'left'));
  }

  // --------------------------------------------------------------- interne

  static String _requireBaseUrl(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      throw const GameNetException(
        'relay_no_url',
        "Indiquez l'adresse du relais public avant d'héberger à distance.",
      );
    }
    final normalized = RelayPreferences.normalizeBaseUrl(trimmed);
    if (normalized == null) {
      throw const GameNetException(
        'relay_bad_url',
        'Adresse du relais invalide (attendu http:// ou https://).',
      );
    }
    return normalized;
  }

  Future<({String roomId, String hostToken, String guestToken, String joinUrl})>
      _createRoom({
    required Uri baseUri,
    required String hostName,
    required String gameId,
  }) async {
    final uri = _httpUriFromBase(baseUri, '/v1/rooms');
    final response = await _withClient((client) {
      return client
          .post(
            uri,
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({'hostName': hostName, 'gameId': gameId}),
          )
          .timeout(_httpTimeout);
    });
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _mapHttpError(response);
    }
    final decoded = tryDecodeJson(response.body);
    final roomId = decoded?['roomId']?.toString().trim() ?? '';
    final hostToken = decoded?['hostToken']?.toString().trim() ?? '';
    final guestToken = decoded?['guestToken']?.toString().trim() ?? '';
    final joinUrl = decoded?['joinUrl']?.toString().trim() ?? '';
    if (roomId.isEmpty ||
        hostToken.isEmpty ||
        guestToken.isEmpty ||
        joinUrl.isEmpty) {
      throw const GameNetException(
        'relay_error',
        'Réponse incomplète du relais lors de la création de salle.',
      );
    }
    return (
      roomId: roomId,
      hostToken: hostToken,
      guestToken: guestToken,
      joinUrl: joinUrl,
    );
  }

  Future<void> _publishPage({
    required Uri baseUri,
    required String roomId,
    required String hostToken,
    required String html,
  }) async {
    final uri = _httpUriFromBase(
      baseUri,
      '/v1/rooms/${Uri.encodeComponent(roomId)}/page',
    );
    final response = await _withClient((client) {
      return client
          .put(
            uri,
            headers: <String, String>{
              'authorization': 'Bearer $hostToken',
              'content-type': 'text/html; charset=utf-8',
            },
            body: utf8.encode(html),
          )
          .timeout(_httpTimeout);
    });
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw _mapHttpError(response);
    }
  }

  Future<T> _withClient<T>(Future<T> Function(http.Client client) action) async {
    final owned = httpClient == null;
    final client = httpClient ?? http.Client();
    try {
      return await action(client);
    } on SocketException catch (error) {
      throw GameNetException('relay_unreachable', 'Relais injoignable : $error');
    } on TimeoutException {
      throw const GameNetException(
        'relay_unreachable',
        'Le relais met trop de temps à répondre.',
      );
    } on HandshakeException catch (error) {
      throw GameNetException('relay_unreachable', 'Erreur TLS du relais : $error');
    } on http.ClientException catch (error) {
      throw GameNetException('relay_unreachable', 'Relais injoignable : $error');
    } finally {
      if (owned) client.close();
    }
  }

  Future<void> _openSocket({
    required Uri wsUri,
    required bool isHost,
    required String hostName,
    Map<String, dynamic>? hello,
  }) async {
    final WebSocket socket;
    try {
      socket = await _connectWs(wsUri).timeout(_wsTimeout);
    } catch (error) {
      throw GameNetException('relay_unreachable', 'Connexion WebSocket impossible : $error');
    }

    _hosting = isHost;
    _hostWsUri = isHost ? wsUri : null;
    _left = false;
    _reconnecting = false;
    _reconnectGen++;
    _connected = false;
    _socket = socket;
    _hostName = hostName;
    _peers = const <GameNetPeer>[];
    _applyPingInterval(socket);

    final ready = Completer<GameNetException?>();
    _socketSub = _listenSocket(socket: socket, isHost: isHost, ready: ready);

    if (hello != null) {
      socket.add(encodeJson(hello));
    }

    final failure = await ready.future.timeout(
      _wsTimeout,
      onTimeout: () => const GameNetException(
        'relay_unreachable',
        'Le relais WebSocket ne répond pas.',
      ),
    );
    if (failure != null) {
      await _cleanupFailedOpen();
      throw failure;
    }
  }

  void _applyPingInterval(WebSocket socket) {
    final interval = pingInterval;
    if (interval == null) return;
    try {
      socket.pingInterval = interval;
    } catch (_) {
      // Ignore if test mock WebSocket does not support pingInterval.
    }
  }

  StreamSubscription<dynamic> _listenSocket({
    required WebSocket socket,
    required bool isHost,
    required Completer<GameNetException?> ready,
  }) {
    return socket.listen(
      (dynamic data) {
        final frame = data is String ? tryDecodeJson(data) : null;
        if (frame == null) return;
        if (!ready.isCompleted) {
          if (frame['t'] == 'welcome') {
            _myId = frame['id']?.toString() ?? (isHost ? _hostPeerId : '');
            if (_myId.isEmpty) {
              ready.complete(const GameNetException(
                'relay_error',
                'Identifiant de session manquant dans welcome.',
              ));
              return;
            }
            _connected = true;
            ready.complete(null);
            return;
          }
          if (frame['t'] == 'bye') {
            final reason = frame['reason']?.toString() ?? 'peer_refused';
            ready.complete(_exceptionForClose(1008, reason));
            return;
          }
          return;
        }
        _onRelayFrame(frame);
      },
      onDone: () {
        if (!ready.isCompleted) {
          ready.complete(_exceptionForClose(socket.closeCode, socket.closeReason));
          return;
        }
        if (!identical(_socket, socket)) return;
        final reason = socket.closeCode == 1009
            ? 'message_too_large'
            : (socket.closeReason?.isNotEmpty == true
                ? socket.closeReason!
                : 'closed');
        if (isHost &&
            !_left &&
            _hostWsUri != null &&
            _isRecoverableClose(socket.closeCode, reason)) {
          unawaited(_reconnectHost(reason, _reconnectGen));
          return;
        }
        _shutdown(reason);
      },
      onError: (Object error) {
        debugPrint('[game_net] relais ws: $error');
        if (!ready.isCompleted) {
          ready.complete(GameNetException('relay_unreachable', 'Erreur WebSocket : $error'));
          return;
        }
        if (!identical(_socket, socket)) return;
        if (isHost && !_left && _hostWsUri != null) {
          unawaited(_reconnectHost('network_error', _reconnectGen));
          return;
        }
        _shutdown('network_error');
      },
    );
  }

  static bool _isRecoverableClose(int? code, String reason) {
    if (code == 1008 || code == 1009) return false;
    return switch (reason) {
      'peer_refused' ||
      'room_expired' ||
      'room_full' ||
      'host_left' ||
      'message_too_large' =>
        false,
      _ => true,
    };
  }

  Future<void> _reconnectHost(String initialReason, int generation) async {
    if (_reconnecting || _left || !_hosting || generation != _reconnectGen) {
      return;
    }
    final wsUri = _hostWsUri;
    if (wsUri == null) {
      _shutdown(initialReason);
      return;
    }

    _reconnecting = true;
    _connected = false;
    final oldSocket = _socket;
    _socket = null;
    if (oldSocket != null) _closeQuietly(oldSocket);
    final oldSub = _socketSub;
    _socketSub = null;
    await oldSub?.cancel();

    for (final delay in reconnectDelays) {
      if (_left || !_hosting || generation != _reconnectGen) {
        _reconnecting = false;
        return;
      }
      final nudge = Completer<void>();
      _resumeNudge = nudge;
      if (delay > Duration.zero) {
        await Future.any<void>([Future<void>.delayed(delay), nudge.future]);
      }
      if (identical(_resumeNudge, nudge)) _resumeNudge = null;
      if (_left || !_hosting || generation != _reconnectGen) {
        _reconnecting = false;
        return;
      }

      WebSocket? candidate;
      StreamSubscription<dynamic>? candidateSub;
      try {
        candidate = await _connectWs(wsUri).timeout(_wsTimeout);
        if (_left || !_hosting || generation != _reconnectGen) {
          _closeQuietly(candidate);
          _reconnecting = false;
          return;
        }
        _applyPingInterval(candidate);
        _socket = candidate;
        final ready = Completer<GameNetException?>();
        candidateSub = _listenSocket(
          socket: candidate,
          isHost: true,
          ready: ready,
        );
        _socketSub = candidateSub;

        final failure = await ready.future.timeout(
          _wsTimeout,
          onTimeout: () => const GameNetException(
            'relay_unreachable',
            'Reconnexion au relais expirée.',
          ),
        );
        if (failure == null) {
          _reconnecting = false;
          return;
        }
        if (identical(_socket, candidate)) _socket = null;
        if (identical(_socketSub, candidateSub)) _socketSub = null;
        await candidateSub.cancel();
        _closeQuietly(candidate);
        if (failure.code == 'peer_refused' || failure.code == 'room_full') {
          _reconnecting = false;
          _shutdown(failure.code);
          return;
        }
      } catch (error) {
        debugPrint('[game_net] reconnexion hôte: $error');
        if (candidate != null && identical(_socket, candidate)) _socket = null;
        if (candidateSub != null && identical(_socketSub, candidateSub)) {
          _socketSub = null;
        }
        await candidateSub?.cancel();
        if (candidate != null) _closeQuietly(candidate);
      }
    }

    if (!_left && _hosting && generation == _reconnectGen) {
      _reconnecting = false;
      _shutdown(initialReason);
    } else {
      _reconnecting = false;
    }
  }

  Future<void> _cleanupFailedOpen() async {
    _left = true;
    _reconnecting = false;
    _reconnectGen++;
    _hostWsUri = null;
    _connected = false;
    _hosting = false;
    _myId = '';
    _peers = const <GameNetPeer>[];
    final socket = _socket;
    _socket = null;
    if (socket != null) _closeQuietly(socket);
    final sub = _socketSub;
    _socketSub = null;
    await sub?.cancel();
  }

  void _onRelayFrame(Map<String, dynamic> frame) {
    switch (frame['t']) {
      case 'players':
        final raw = frame['players'];
        if (raw is! List) return;
        final next = <GameNetPeer>[];
        for (final entry in raw.whereType<Map>()) {
          final id = entry['id']?.toString() ?? '';
          final name = entry['name']?.toString().trim() ?? '';
          if (id == _hostPeerId && name.isNotEmpty) {
            _hostName = name;
          }
          if (id.isNotEmpty && id != _myId) {
            next.add(GameNetPeer(id: id, name: name.isEmpty ? 'joueur' : name));
          }
        }
        _peers = List<GameNetPeer>.unmodifiable(next);
        _emit(GameNetPeersChanged(_peers));
      case 'msg':
        final payload = frame['payload'];
        if (payload is Map<String, dynamic>) {
          _emit(GameNetMessageReceived(
            fromPeerId: frame['from']?.toString() ?? _hostPeerId,
            payload: payload,
          ));
        }
      case 'bye':
        _shutdown(frame['reason']?.toString() ?? 'host_left');
    }
  }

  void _shutdown(String reason) {
    if (_left) return;
    _left = true;
    _reconnecting = false;
    _reconnectGen++;
    _hostWsUri = null;
    final nudge = _resumeNudge;
    _resumeNudge = null;
    if (nudge != null && !nudge.isCompleted) nudge.complete();
    _connected = false;
    _hosting = false;
    _myId = '';
    _peers = const <GameNetPeer>[];
    final socket = _socket;
    _socket = null;
    if (socket != null) _closeQuietly(socket);
    _emit(GameNetClosed(reason: reason));
  }

  void _emit(GameNetEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  static void _closeQuietly(WebSocket socket) {
    try {
      unawaited(socket.close(WebSocketStatus.normalClosure));
    } catch (_) {
      // déjà fermé
    }
  }

  static GameNetException _mapHttpError(http.Response response) {
    final decoded = tryDecodeJson(response.body);
    final err = decoded?['error'];
    final code = err is Map ? err['code']?.toString() ?? '' : '';
    final message = err is Map ? err['message']?.toString().trim() ?? '' : '';

    if (response.statusCode == 503 || code == 'room_capacity') {
      return GameNetException(
        'relay_capacity',
        message.isNotEmpty ? message : 'Le relais a atteint sa capacité maximale.',
      );
    }
    if (response.statusCode == 429 || code == 'rate_limited') {
      return GameNetException(
        'relay_rate_limited',
        message.isNotEmpty ? message : 'Trop de salles créées, réessayez dans une minute.',
      );
    }
    if (response.statusCode == 413 || code == 'page_too_large') {
      return GameNetException(
        'relay_page_too_large',
        message.isNotEmpty ? message : 'La page du jeu dépasse la taille maximale du relais.',
      );
    }
    if (response.statusCode == 401 ||
        response.statusCode == 403 ||
        code == 'room_forbidden' ||
        code == 'unauthorized') {
      return GameNetException(
        'peer_refused',
        message.isNotEmpty ? message : 'Accès refusé par le relais.',
      );
    }
    return GameNetException(
      'relay_error',
      message.isNotEmpty
          ? message
          : 'Erreur du relais (HTTP ${response.statusCode}).',
    );
  }

  static GameNetException _exceptionForClose(int? code, String? reason) {
    final cleanReason = reason?.trim() ?? '';
    if (code == 1008) {
      if (cleanReason == 'room_full') {
        return const GameNetException(
          'room_full',
          'La salle est pleine.',
        );
      }
      return const GameNetException(
        'peer_refused',
        "Le relais a refusé la connexion (jeton invalide ou salle expirée).",
      );
    }
    if (cleanReason == 'room_full') {
      return const GameNetException('room_full', 'La salle est pleine.');
    }
    if (cleanReason == 'peer_refused') {
      return const GameNetException(
        'peer_refused',
        "Le relais a refusé la connexion (jeton invalide ou salle expirée).",
      );
    }
    return const GameNetException(
      'relay_unreachable',
      'Connexion fermée avant validation par le relais.',
    );
  }

  static ({Uri baseUri, String roomId, String guestToken}) _parseGuestJoinUrl(
    String raw,
  ) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const GameNetException('bad_invite', 'URL de salle invalide.');
    }
    if (uri.host.isEmpty) {
      throw const GameNetException('bad_invite', 'Hôte manquant dans l\'URL.');
    }
    final token = (uri.queryParameters['t'] ?? '').trim();
    if (token.isEmpty) {
      throw const GameNetException('bad_invite', 'Jeton d\'invité manquant.');
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length < 2 || segments[segments.length - 2] != 'r') {
      throw const GameNetException('bad_invite', 'Chemin de salle invalide.');
    }
    final roomId = segments.last.trim();
    if (roomId.isEmpty) {
      throw const GameNetException('bad_invite', 'Identifiant de salle manquant.');
    }
    final prefixSegments = segments.sublist(0, segments.length - 2);
    final basePath =
        prefixSegments.isEmpty ? '' : '/${prefixSegments.join('/')}';
    final baseUri = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: basePath,
    );
    return (baseUri: baseUri, roomId: roomId, guestToken: token);
  }

  static Uri _httpUriFromBase(Uri baseUri, String suffix) {
    final basePath = baseUri.path.replaceAll(RegExp(r'/+$'), '');
    return Uri(
      scheme: baseUri.scheme,
      host: baseUri.host,
      port: baseUri.hasPort ? baseUri.port : null,
      path: '$basePath$suffix',
    );
  }

  static Uri _wsUriFromBase(
    Uri baseUri, {
    required String path,
    required Map<String, String> query,
  }) {
    final basePath = baseUri.path.replaceAll(RegExp(r'/+$'), '');
    return Uri(
      scheme: baseUri.scheme == 'https' ? 'wss' : 'ws',
      host: baseUri.host,
      port: baseUri.hasPort ? baseUri.port : null,
      path: '$basePath$path',
      queryParameters: query,
    );
  }
}
