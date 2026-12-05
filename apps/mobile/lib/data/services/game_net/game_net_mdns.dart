/// Répondeur mDNS minimal pour le multijoueur local.
///
/// Le port HTTP de l'hôte reste 8766 : les ports < 1024 sont privilégiés sur
/// Android, donc impossible d'écouter sur 80. On résout donc le NOM plutôt que
/// le port : les invités tapent `http://noklyr.local:8766`. `NsdManager` ne
/// convient pas (il publie des services DNS-SD, pas des enregistrements A
/// interrogeables par le navigateur) : d'où ce répondeur qui parle le protocole
/// DNS sur UDP 5353, groupe multicast 224.0.0.251.
///
/// Aucune dépendance externe : `dart:io` seul.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const _groupAddress = '224.0.0.251';
const _mdnsPort = 5353;
const _ttlSeconds = 120;
const _sharedName = 'noklyr.local';

/// Répond aux requêtes A/ANY pour `noklyr.local` et `<baseName>.local`.
///
/// Cycle de vie : [start] (idempotent tant que la socket vit), puis [stop].
/// Un paquet malformé est ignoré silencieusement : le répondeur ne lève jamais
/// depuis sa boucle de lecture, sinon une seule trame absurde tuerait le nom.
class GameNetMdnsResponder {
  GameNetMdnsResponder({
    String? baseName,
    this.addressOverride,
    this.port = _mdnsPort,
    this.joinMulticastGroup = true,
  }) : baseName = _normalizeName(baseName) ?? _randomName() {
    _host = '${this.baseName}.local';
  }

  /// Nom unique sans suffixe (ex. `noklyr-ab12`), réponse à `<nom>.local`.
  final String baseName;

  /// IP annoncée en dur. Sans elle, on prend l'IPv4 locale de l'interface qui
  /// reçoit la requête (même /24 que l'émetteur, sinon la première non-loopback).
  final String? addressOverride;

  /// Port d'écoute DNS. En test : 0 (port éphémère) et [joinMulticastGroup]
  /// désactivé pour rester sur la loopback.
  final int port;

  /// Faux en test : pas de join multicast, ni d'annonce spontanée.
  final bool joinMulticastGroup;

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _sub;
  Timer? _timer;
  List<InternetAddress> _locals = const <InternetAddress>[];
  late String _host;

  /// Vrai tant que la socket écoute.
  bool get isRunning => _socket != null;

  /// Nom utilisable par les invités (ex. `noklyr-ab12.local`), connu avant [start].
  String get hostname => _host;

  /// Port réellement lié (utile quand [port] vaut 0).
  int get boundPort => _socket?.port ?? 0;

  /// Démarre l'écoute et renvoie [hostname].
  Future<String> start() async {
    if (_socket != null) return _host;
    _locals = await _localAddresses();
    final socket = await RawDatagramSocket.bind(
      joinMulticastGroup ? InternetAddress.anyIPv4 : InternetAddress.loopbackIPv4,
      port,
      reuseAddress: true,
      reusePort: true,
    );
    try {
      socket.multicastHops = 255;
      if (joinMulticastGroup) {
        socket.joinMulticast(InternetAddress(_groupAddress));
      }
    } on SocketException {
      // Réseau sans multicast : la socket reste utile en unicast.
    }
    _socket = socket;
    _sub = socket.listen(_onEvent, onError: (Object _) {});
    if (joinMulticastGroup && socket.port == _mdnsPort) {
      // Annonce immédiate puis périodique : les caches mDNS des invités
      // n'attendent pas qu'on leur pose la question.
      _announce();
      _timer = Timer.periodic(const Duration(seconds: 60), (_) => _announce());
    }
    return _host;
  }

  /// Ferme la socket et arrête l'annonce. Idempotent.
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    final sub = _sub;
    _sub = null;
    try {
      await sub?.cancel();
    } on StateError {
      // Déjà annulé.
    }
    final socket = _socket;
    _socket = null;
    try {
      socket?.close();
    } on SocketException {
      // Socket déjà fermée par la plateforme.
    }
  }

  void _onEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final socket = _socket;
    if (socket == null) return;
    for (var dg = socket.receive(); dg != null; dg = socket.receive()) {
      try {
        final reply = _buildResponse(dg.data, dg.address);
        if (reply != null) socket.send(reply, dg.address, dg.port);
      } catch (_) {
        // Une trame hostile ne doit jamais interrompre la boucle de lecture.
      }
    }
  }

  /// Construit une réponse DNS complète, ou `null` si la requête ne nous vise pas.
  Uint8List? _buildResponse(Uint8List data, InternetAddress sender) {
    if (data.length < 12) return null;
    final requestId = (data[0] << 8) | data[1];
    final flags = (data[2] << 8) | data[3];
    if (flags & 0x8000 != 0) return null; // déjà une réponse
    if ((flags >> 11) & 0x0F != 0) return null; // opcode non standard
    if (((data[4] << 8) | data[5]) < 1) return null; // QDCOUNT nul

    final offset = _skipQuestionName(data);
    if (offset == null || offset + 4 > data.length) return null;
    final qtype = (data[offset] << 8) | data[offset + 1];
    final qclass = (data[offset + 2] << 8) | data[offset + 3];
    final questionEnd = offset + 4;
    final name = _nameAt(data, 12);
    if (name == null) return null;
    if (name != _sharedName && name != _host) return null;
    if (qtype != 1 && qtype != 255) return null; // A ou ANY uniquement
    if (qclass != 1 && qclass != 255) return null; // IN ou ANY

    final ip = _pickAddress(sender)?.rawAddress;
    if (ip == null || ip.length != 4) return null;

    final header = ByteData(12)
      ..setUint16(0, requestId)
      ..setUint16(2, 0x8400) // QR=1, AA=1, RCODE=0
      ..setUint16(4, 1) // QDCOUNT : la question est recopiée
      ..setUint16(6, 1) // ANCOUNT : un seul A
      ..setUint16(8, 0)
      ..setUint16(10, 0);
    final out = BytesBuilder(copy: false)
      ..add(header.buffer.asUint8List())
      ..add(Uint8List.sublistView(data, 12, questionEnd));
    _addAnswer(out, ip, unique: name == _host);
    return out.takeBytes();
  }

  /// Longueur des labels du premier QNAME, ou `null` si la trame est tronquée.
  int? _skipQuestionName(Uint8List data) {
    var offset = 12;
    var total = 0;
    while (true) {
      if (offset >= data.length) return null;
      final length = data[offset];
      if (length == 0) return offset + 1;
      if (length & 0xC0 != 0) return null; // pointeur de compression : refusé
      if (length > 63) return null;
      offset += 1 + length;
      total += 1 + length;
      if (offset > data.length || total > 254) return null;
    }
  }

  String? _nameAt(Uint8List data, int start) {
    final labels = <String>[];
    var offset = start;
    while (true) {
      if (offset >= data.length) return null;
      final length = data[offset];
      if (length == 0) break;
      if (length & 0xC0 != 0 || length > 63) return null;
      if (offset + 1 + length > data.length) return null;
      labels.add(String.fromCharCodes(data, offset + 1, offset + 1 + length).toLowerCase());
      offset += 1 + length;
    }
    return labels.join('.');
  }

  /// RR A : type 1, classe IN, TTL 120, 4 octets. En réponse le nom est le
  /// pointeur vers le QNAME (0xC00C) ; en annonce, il est déjà écrit avant.
  void _addAnswer(
    BytesBuilder out,
    List<int> ip, {
    required bool unique,
    bool pointer = true,
  }) {
    out.add(<int>[
      if (pointer) ...<int>[0xC0, 0x0C], // nom = pointeur vers la question
      0x00, 0x01, // TYPE A
      // Bit cache-flush réservé à l'enregistrement unique de cet hôte.
      if (unique) 0x80 else 0x00,
      0x01, // classe IN
      0x00, 0x00, 0x00, _ttlSeconds, // TTL
      0x00, 0x04, // RDLENGTH
      ...ip,
    ]);
  }

  /// Paquet d'annonce spontanée : QDCOUNT=0, ANCOUNT=2, un A par nom, chaque
  /// RR portant son nom complet (pas de pointeur : il n'y a pas de question).
  Uint8List? announcementPacket() {
    final ip = _pickAddress(null)?.rawAddress;
    if (ip == null || ip.length != 4) return null;
    final header = ByteData(12)
      ..setUint16(2, 0x8400)
      ..setUint16(6, 2);
    final out = BytesBuilder(copy: false)..add(header.buffer.asUint8List());
    for (final name in <String>[_sharedName, _host]) {
      for (final label in name.split('.')) {
        out.addByte(label.length);
        out.add(label.codeUnits);
      }
      out.addByte(0);
      _addAnswer(out, ip, unique: name == _host, pointer: false);
    }
    return out.takeBytes();
  }

  void _announce() {
    final packet = announcementPacket();
    final socket = _socket;
    if (socket == null || packet == null) return;
    try {
      socket.send(packet, InternetAddress(_groupAddress), _mdnsPort);
    } on SocketException {
      // Multicast indisponible : l'annonce est un bonus, pas une condition.
    }
  }

  /// IPv4 à annoncer : override, sinon interface du même /24 que l'émetteur.
  InternetAddress? _pickAddress(InternetAddress? sender) {
    final forced = addressOverride == null ? null : InternetAddress.tryParse(addressOverride!);
    if (forced != null) return forced.type == InternetAddressType.IPv4 ? forced : null;
    if (_locals.isEmpty) return null;
    final source = sender?.rawAddress;
    if (source != null && source.length == 4) {
      for (final candidate in _locals) {
        final raw = candidate.rawAddress;
        if (raw.length == 4 && raw[0] == source[0] && raw[1] == source[1] && raw[2] == source[2]) {
          return candidate;
        }
      }
    }
    return _locals.first;
  }

  Future<List<InternetAddress>> _localAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      return <InternetAddress>[
        for (final interface in interfaces)
          for (final address in interface.addresses)
            if (address.type == InternetAddressType.IPv4) address,
      ];
    } on SocketException {
      return const <InternetAddress>[];
    }
  }

  static String? _normalizeName(String? raw) {
    var name = (raw ?? '').trim().toLowerCase();
    if (name.endsWith('.')) name = name.substring(0, name.length - 1);
    if (name.endsWith('.local')) name = name.substring(0, name.length - '.local'.length);
    final valid = RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$');
    return valid.hasMatch(name) ? name : null;
  }

  static String _randomName() {
    final random = Random.secure();
    final suffix = List<String>.generate(
      4,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    return 'noklyr-$suffix';
  }
}
