import 'package:noklyr/data/services/companion_service.dart';

/// Un PC appairé : ce qu'il faut pour joindre le compagnon (protocole v1).
///
/// Le jeton est un secret : il n'est persisté que dans le KV chiffré
/// (`AgentMemoryTable`, SQLCipher) et ne sort jamais vers l'interface.
class CompanionPeer {
  const CompanionPeer({
    required this.host,
    required this.port,
    required this.token,
    this.hostname,
    this.os,
    this.version,
    this.addedAt,
  });

  /// Construit depuis un lien `noklyr://pair?...` déjà validé.
  factory CompanionPeer.fromPairing(
    CompanionPairing pairing, {
    String? hostname,
    String? os,
    String? version,
  }) {
    return CompanionPeer(
      host: pairing.host,
      port: pairing.port,
      token: pairing.token,
      hostname: hostname ?? pairing.hostname,
      os: os ?? pairing.os,
      version: version,
      addedAt: DateTime.now().toUtc(),
    );
  }

  factory CompanionPeer.fromJson(Map<String, dynamic> json) {
    final host = '${json['host'] ?? ''}'.trim();
    final port = json['port'] is num
        ? (json['port'] as num).toInt()
        : int.tryParse('${json['port'] ?? ''}') ?? 8765;
    return CompanionPeer(
      host: host.isEmpty ? '127.0.0.1' : host,
      port: port < 1 || port > 65535 ? 8765 : port,
      token: '${json['token'] ?? ''}'.trim(),
      hostname: _nullable(json['hostname']),
      os: _nullable(json['os']),
      version: _nullable(json['version']),
      addedAt: DateTime.tryParse('${json['addedAt'] ?? ''}')?.toUtc(),
    );
  }

  final String host;
  final int port;
  final String token;
  final String? hostname;
  final String? os;
  final String? version;
  final DateTime? addedAt;

  /// Identité stable : réappairer le même PC remplace l'entrée au lieu
  /// d'empiler des doublons.
  String get id => '$host:$port';

  /// Libellé lisible ; c'est aussi le segment `/companion/<label>/…`.
  String get label {
    final name = (hostname ?? '').trim();
    return name.isEmpty ? host : name;
  }

  /// Racine HTTP du compagnon (sans barre finale).
  Uri get base {
    final authority = host.contains(':') && !host.startsWith('[')
        ? '[$host]'
        : host;
    return Uri.parse('http://$authority:$port');
  }

  CompanionService service() => CompanionService(base: base, token: token);

  bool get isComplete => host.isNotEmpty && token.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'host': host,
    'port': port,
    'token': token,
    if (hostname != null) 'hostname': hostname,
    if (os != null) 'os': os,
    if (version != null) 'version': version,
    if (addedAt != null) 'addedAt': addedAt!.toIso8601String(),
  };

  static String? _nullable(Object? value) {
    final text = '${value ?? ''}'.trim();
    return text.isEmpty ? null : text;
  }
}
