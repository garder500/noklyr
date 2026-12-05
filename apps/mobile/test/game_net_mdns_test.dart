/// Preuves binaires du répondeur mDNS local : aucune dépendance réseau externe.
///
/// Le répondeur écoute sur un port éphémère de la loopback (pas de join
/// multicast), et le test forge lui-même les paquets DNS : on vérifie les
/// octets de la réponse, pas seulement qu'« un truc » revient.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/game_net/game_net_mdns.dart';

const _expectedIp = '192.168.77.42';
const _replyTimeout = Duration(seconds: 2);
const _silenceTimeout = Duration(milliseconds: 300);

Uint8List _query(
  String name, {
  int id = 0x4E4B,
  int qtype = 1,
  int qclass = 1,
}) {
  final out = BytesBuilder()
    ..add(<int>[
      id >> 8, id & 0xFF,
      0x00, 0x00, // flags : requête standard
      0x00, 0x01, // QDCOUNT
      0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    ]);
  for (final label in name.split('.')) {
    out.addByte(label.length);
    out.add(label.codeUnits);
  }
  out.add(<int>[0x00, qtype >> 8, qtype & 0xFF, qclass >> 8, qclass & 0xFF]);
  return out.toBytes();
}

/// Sonde UDP sur la loopback : un seul abonnement au flux, réponses mises en
/// file (une socket RawDatagramSocket ne s'écoute qu'une fois).
class _Probe {
  _Probe(this.socket) {
    _sub = socket.listen(_onEvent);
  }

  final RawDatagramSocket socket;
  final _queue = <Uint8List>[];
  late final StreamSubscription<RawSocketEvent> _sub;
  Completer<Uint8List?>? _waiter;

  void _onEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final datagram = socket.receive();
    if (datagram == null) return;
    final bytes = Uint8List.fromList(datagram.data);
    final waiter = _waiter;
    if (waiter != null && !waiter.isCompleted) {
      _waiter = null;
      waiter.complete(bytes);
    } else {
      _queue.add(bytes);
    }
  }

  /// Prochaine réponse, ou `null` si le silence dépasse [timeout].
  Future<Uint8List?> next(Duration timeout) async {
    if (_queue.isNotEmpty) return _queue.removeAt(0);
    final waiter = Completer<Uint8List?>();
    _waiter = waiter;
    final timer = Timer(timeout, () {
      if (!waiter.isCompleted) {
        _waiter = null;
        waiter.complete(null);
      }
    });
    try {
      return await waiter.future;
    } finally {
      timer.cancel();
    }
  }

  Future<void> close() async {
    await _sub.cancel();
    socket.close();
  }
}

/// Envoie [packet] et attend la réponse ; lève [TimeoutException] si silence.
Future<Uint8List> _exchange(
  _Probe probe,
  int port,
  List<int> packet, {
  Duration timeout = _replyTimeout,
}) async {
  probe.socket.send(packet, InternetAddress.loopbackIPv4, port);
  final reply = await probe.next(timeout);
  if (reply == null) throw TimeoutException('aucune réponse mDNS', timeout);
  return reply;
}

/// Vue de lecture indépendante de l'implémentation (parseur du test).
class _Reply {
  _Reply(this.bytes);

  final Uint8List bytes;

  int _u16(int offset) => (bytes[offset] << 8) | bytes[offset + 1];

  int get id => _u16(0);
  int get flags => _u16(2);
  bool get isResponse => flags & 0x8000 != 0;
  bool get isAuthoritative => flags & 0x0400 != 0;
  int get rcode => flags & 0x000F;
  int get qdcount => _u16(4);
  int get ancount => _u16(6);

  int get questionEnd {
    var offset = 12;
    while (bytes[offset] != 0) {
      offset += 1 + bytes[offset];
    }
    return offset + 1 + 4;
  }

  int get answerOffset => questionEnd;
  bool get answerIsPointer => bytes[answerOffset] == 0xC0;
  int get type => _u16(answerOffset + 2);
  int get klass => _u16(answerOffset + 4);
  int get ttl => ByteData.sublistView(bytes).getUint32(answerOffset + 6);
  int get rdlength => _u16(answerOffset + 10);
  List<int> get address => bytes.sublist(answerOffset + 12, answerOffset + 12 + rdlength);
}

void main() {
  late GameNetMdnsResponder responder;
  late _Probe client;

  setUp(() async {
    responder = GameNetMdnsResponder(
      baseName: 'noklyr-ab12',
      addressOverride: _expectedIp,
      port: 0,
      joinMulticastGroup: false,
    );
    await responder.start();
    client = _Probe(await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0));
  });

  tearDown(() async {
    await responder.stop();
    await client.close();
  });

  test('répond à noklyr.local, octet par octet, avec l\'IP annoncée', () async {
    expect(responder.isRunning, isTrue);
    expect(responder.hostname, 'noklyr-ab12.local');
    expect(responder.boundPort, greaterThan(0));

    final packet = _query('noklyr.local', id: 0xBEEF);
    final raw = await _exchange(client, responder.boundPort, packet);
    final reply = _Reply(raw);

    expect(reply.id, 0xBEEF, reason: 'l\'ID de la requête doit être préservé');
    expect(reply.isResponse, isTrue);
    expect(reply.isAuthoritative, isTrue);
    expect(reply.rcode, 0);
    expect(reply.qdcount, 1);
    expect(reply.ancount, 1);
    expect(reply.answerIsPointer, isTrue, reason: 'le RR pointe le QNAME');
    expect(reply.type, 1, reason: 'TYPE A');
    expect(reply.klass & 0x7FFF, 1, reason: 'classe IN');
    expect(reply.ttl, 120);
    expect(reply.rdlength, 4);
    expect(reply.address, <int>[192, 168, 77, 42]);
    expect(raw.length, reply.answerOffset + 16, reason: 'aucun octet superflu');
    expect(
      raw.sublist(12, reply.questionEnd),
      packet.sublist(12),
      reason: 'la question est recopiée telle quelle',
    );
  });

  test('répond au nom unique et à QTYPE ANY', () async {
    final unique = _Reply(
      await _exchange(client, responder.boundPort, _query('noklyr-ab12.local', id: 0x0102)),
    );
    expect(unique.id, 0x0102);
    expect(unique.ancount, 1);
    expect(unique.klass & 0x8000, 0x8000, reason: 'bit cache-flush sur le nom unique');
    expect(unique.address, <int>[192, 168, 77, 42]);

    final any = _Reply(
      await _exchange(client, responder.boundPort, _query('noklyr.local', id: 0x0304, qtype: 255)),
    );
    expect(any.id, 0x0304);
    expect(any.ancount, 1);
    expect(any.address, <int>[192, 168, 77, 42]);
  });

  test('nom par défaut : noklyr-<4 hex>.local et répond dessus', () async {
    final auto = GameNetMdnsResponder(
      addressOverride: _expectedIp,
      port: 0,
      joinMulticastGroup: false,
    );
    expect(auto.hostname, matches(RegExp(r'^noklyr-[0-9a-f]{4}\.local$')));
    await auto.start();
    try {
      final reply = _Reply(
        await _exchange(client, auto.boundPort, _query(auto.hostname, id: 0x77)),
      );
      expect(reply.id, 0x77);
      expect(reply.address, <int>[192, 168, 77, 42]);
    } finally {
      await auto.stop();
    }
  });

  test('paquets malformés : silence et aucun crash, puis le responder vit', () async {
    // 5 octets : en-tête tronqué.
    await expectLater(
      _exchange(client, responder.boundPort, <int>[0x4E, 0x4B, 0x01, 0x02, 0x03],
          timeout: _silenceTimeout),
      throwsA(isA<TimeoutException>()),
    );
    // En-tête complet annonçant une question absente.
    await expectLater(
      _exchange(
        client,
        responder.boundPort,
        <int>[0x4E, 0x4B, 0x00, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0],
        timeout: _silenceTimeout,
      ),
      throwsA(isA<TimeoutException>()),
    );
    // QNAME compressé (pointeur 0xC0) : refusé sans suivre le pointeur.
    await expectLater(
      _exchange(
        client,
        responder.boundPort,
        <int>[0x4E, 0x4B, 0x00, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0, 0xC0, 0x0C, 0, 1, 0, 1],
        timeout: _silenceTimeout,
      ),
      throwsA(isA<TimeoutException>()),
    );
    // QTYPE MX (15) : nous ne sommes pas un serveur de messagerie.
    await expectLater(
      _exchange(client, responder.boundPort, _query('noklyr.local', qtype: 15),
          timeout: _silenceTimeout),
      throwsA(isA<TimeoutException>()),
    );

    // Preuve de survie : une requête valide est encore servie.
    final alive = _Reply(
      await _exchange(client, responder.boundPort, _query('noklyr.local', id: 0x5151)),
    );
    expect(alive.id, 0x5151);
    expect(alive.ancount, 1);
    expect(responder.isRunning, isTrue);
  });

  test('annonce spontanée : deux RR A nommés, TTL 120, sans question', () async {
    final packet = responder.announcementPacket();
    expect(packet, isNotNull);
    final bytes = packet!;
    expect((bytes[4] << 8) | bytes[5], 0, reason: 'QDCOUNT=0 : annonce non sollicitée');
    expect((bytes[6] << 8) | bytes[7], 2, reason: 'un RR pour chaque nom');

    var offset = 12;
    final names = <String>[];
    final addresses = <List<int>>[];
    for (var record = 0; record < 2; record++) {
      final labels = <String>[];
      while (bytes[offset] != 0) {
        final length = bytes[offset];
        labels.add(String.fromCharCodes(bytes, offset + 1, offset + 1 + length));
        offset += 1 + length;
      }
      offset += 1;
      final type = (bytes[offset] << 8) | bytes[offset + 1];
      final ttl = ByteData.sublistView(bytes).getUint32(offset + 4);
      final rdlength = (bytes[offset + 8] << 8) | bytes[offset + 9];
      offset += 10;
      expect(type, 1);
      expect(ttl, 120);
      expect(rdlength, 4);
      names.add(labels.join('.'));
      addresses.add(bytes.sublist(offset, offset + rdlength));
      offset += rdlength;
    }
    expect(names, <String>['noklyr.local', 'noklyr-ab12.local']);
    expect(addresses, <List<int>>[
      <int>[192, 168, 77, 42],
      <int>[192, 168, 77, 42],
    ]);
    expect(offset, bytes.length, reason: 'la trame se termine proprement');
  });

  test('stop() ferme la socket et reste idempotent', () async {
    final port = responder.boundPort;
    await responder.stop();
    expect(responder.isRunning, isFalse);
    expect(responder.boundPort, 0);
    await responder.stop(); // second appel : sans exception

    await expectLater(
      _exchange(client, port, _query('noklyr.local'), timeout: _silenceTimeout),
      throwsA(isA<TimeoutException>()),
    );
  });
}
