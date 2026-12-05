/// Contrat du multijoueur local de Noklyr (Mini-Tools).
///
/// Trois backends implémentent [GameNetTransport] :
/// - `LanGameTransport`        : WebSocket sur le Wi-Fi local / hotspot ;
/// - `WifiDirectGameTransport` : Wi-Fi Direct natif (WifiP2pManager), sans routeur ;
/// - `RelayGameTransport`      : relais public HTTPS/WSS pour jouer à distance.
///
/// L'app fait office de relais opaque : la page HTML du mini-jeu n'a accès qu'à
/// `window.NoklyrMultiplayer` (shim injecté) et n'ouvre aucune connexion réseau
/// elle-même. Le protocole entre joueurs est donc entièrement du ressort du jeu.
library;

import 'dart:convert';

/// Transport d'une partie multijoueur.
enum GameNetKind { lan, wifiDirect, relay }

/// Ce qu'un invité doit saisir ou scanner pour rejoindre une partie hébergée.
///
/// Sérialisé en JSON compact puis encodé en QR. Le `code` porte le secret
/// d'appairage : un port ouvert à l'aveugle n'accepte personne.
class GameNetInvite {
  const GameNetInvite({
    required this.kind,
    required this.code,
    required this.hostName,
    required this.gameId,
  });

  final GameNetKind kind;

  /// LAN : `hote:port#jeton` (ex. `192.168.1.20:8766#a1b2c3`).
  /// Wi-Fi Direct : identifiant du groupe annoncé par l'hôte.
  final String code;
  final String hostName;
  final String gameId;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'kind': kind.name,
    'code': code,
    'host': hostName,
    'game': gameId,
  };

  String encode() => 'noklyr-mp:${encodeJson(toMap())}';

  /// Tolérant par construction : un QR d'une autre app renvoie `null` plutôt
  /// qu'une exception. Accepte le texte brut `noklyr-mp:{json}` ou une URL
  /// de salle relais (`https://…/r/<roomId>?t=<guestToken>`).
  static GameNetInvite? tryParse(String raw) {
    final text = raw.trim();
    const prefix = 'noklyr-mp:';
    if (text.startsWith(prefix)) {
      final decoded = tryDecodeJson(text.substring(prefix.length));
      if (decoded == null) return null;
      GameNetKind? kind;
      for (final value in GameNetKind.values) {
        if (value.name == decoded['kind']) kind = value;
      }
      final code = decoded['code']?.toString().trim() ?? '';
      if (kind == null || code.isEmpty) return null;
      return GameNetInvite(
        kind: kind,
        code: code,
        hostName: decoded['host']?.toString() ?? 'hote',
        gameId: decoded['game']?.toString() ?? '',
      );
    }
    return _tryParseRelayUrl(text);
  }

  static GameNetInvite? _tryParseRelayUrl(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    if (uri.host.isEmpty) return null;
    final token = (uri.queryParameters['t'] ?? '').trim();
    if (token.isEmpty) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length < 2 || segments[segments.length - 2] != 'r') {
      return null;
    }
    final roomId = segments.last.trim();
    if (roomId.isEmpty) return null;
    return GameNetInvite(
      kind: GameNetKind.relay,
      code: raw,
      hostName: uri.host,
      gameId: '',
    );
  }
}

/// Un autre téléphone présent dans la partie.
class GameNetPeer {
  const GameNetPeer({required this.id, required this.name});

  final String id;
  final String name;

  /// L'hôte n'apparaît pas dans les listes de pairs : il est connu par
  /// [GameNetTransport.isHost] et [GameNetTransport.hostName].
  Map<String, dynamic> toMap() => {'id': id, 'name': name};
}

/// Événements émis par un transport, dans l'ordre du réseau.
sealed class GameNetEvent {
  const GameNetEvent();
}

/// Liste des pairs à jour (arrivée, départ, renommage).
class GameNetPeersChanged extends GameNetEvent {
  const GameNetPeersChanged(this.peers);

  final List<GameNetPeer> peers;
}

/// Message applicatif reçu d'un pair (payload = ce que le jeu a envoyé).
class GameNetMessageReceived extends GameNetEvent {
  const GameNetMessageReceived({required this.fromPeerId, required this.payload});

  final String fromPeerId;
  final Map<String, dynamic> payload;
}

/// La partie est terminée : départ de l'hôte côté invité, ou réseau coupé.
class GameNetClosed extends GameNetEvent {
  const GameNetClosed({this.reason});

  final String? reason;
}

/// Échec de transport, typé pour que l'UI affiche une cause actionnable.
class GameNetException implements Exception {
  const GameNetException(this.code, this.message);

  /// `port_busy`, `not_connected`, `bad_invite`, `peer_refused`,
  /// `wifi_direct_unavailable`, `wifi_direct_denied`, ...
  final String code;
  final String message;

  @override
  String toString() => 'GameNetException($code): $message';
}

/// Une session multijoueur locale : héberger ou rejoindre, puis échanger.
///
/// Cycle de vie : [host] OU [join], puis [send] tant que la partie vit, enfin
/// [leave] (idempotent). Toute erreur réseau remonte en [GameNetException] ou
/// en [GameNetClosed] ; jamais d'exception avalée.
abstract class GameNetTransport {
  GameNetKind get kind;

  /// Vrai si ce téléphone a créé la partie.
  bool get isHost;

  /// Nom d'hôte annoncé (l'hôte lui-même, ou celui qu'on a rejoint).
  String get hostName;

  /// Vrai quand la connexion est établie et que [send] peut être appelé.
  bool get isConnected;

  /// Pairs actuellement présents (hors soi-même et hors hôte vu par un invité).
  List<GameNetPeer> get peers;

  /// Flux unique d'événements (pairs, messages, fermeture).
  Stream<GameNetEvent> get events;

  /// Ouvre une partie. Renvoie l'invitation à afficher en QR (LAN) ou le
  /// groupe à sélectionner (Wi-Fi Direct). `port` n'a de sens que pour LAN.
  Future<GameNetInvite> host({
    required String gameId,
    required String playerName,
    int? port,
  });

  /// Rejoint une partie existante à partir d'une invitation scannée/saisie.
  Future<void> join(GameNetInvite invite, {required String playerName});

  /// Envoie un message JSON aux autres joueurs (`toPeerId` pour un seul).
  Future<void> send(Map<String, dynamic> payload, {String? toPeerId});

  /// Ferme la session (hôte : les invités reçoivent [GameNetClosed]).
  Future<void> leave();
}

/// Sérialisation tolérante partagée par les transports et l'UI.
String encodeJson(Map<String, dynamic> map) => jsonEncode(map);

/// Décodage tolérant : une charge mal formée renvoie `null`, jamais une
/// exception qui remonterait jusqu'à la WebView.
Map<String, dynamic>? tryDecodeJson(String raw) {
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : null;
  } on FormatException {
    return null;
  }
}
