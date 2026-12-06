import 'package:noklyr/domain/models/noklyr_models.dart';

/// Kind of `ProxyCommand` recognised by [parseSshConfig].
///
/// Noklyr ne sait pas exécuter une commande locale arbitraire : seules les
/// formes équivalentes à un saut TCP direct sont signalées pour que l'appelant
/// puisse proposer un bastion à la place.
enum SshProxyCommandKind {
  /// `ProxyCommand nc %h %p` (netcat classique / OpenBSD).
  netcat,

  /// `ProxyCommand ssh -W %h:%p …` (stdio forward via un bastion).
  stdioForward,
}

/// `ProxyCommand` reconnue mais volontairement non traduite en connexion.
class SshProxyCommand {
  const SshProxyCommand({required this.kind, required this.command});

  final SshProxyCommandKind kind;

  /// Ligne d'origine, conservée pour l'affichage / l'export.
  final String command;
}

/// Un saut `ProxyJump` (`[user@]host[:port]`).
class SshConfigJump {
  const SshConfigJump({required this.host, this.user, this.port = 22});

  final String host;
  final String? user;
  final int port;

  String get display => user == null ? host : '$user@$host';

  @override
  String toString() => port == 22 ? display : '$display:$port';
}

/// Un bloc `Host` de `~/.ssh/config`, réduit aux directives que Noklyr sait
/// représenter (les autres sont ignorées avec un avertissement).
class SshConfigEntry {
  const SshConfigEntry({
    required this.aliases,
    this.hostName,
    this.user,
    this.port = 22,
    this.identityFile,
    this.proxyJumps = const [],
    this.proxyCommand,
    this.serverAliveInterval,
    this.serverAliveCountMax,
    this.setEnv = const {},
    this.forwards = const [],
    this.warnings = const [],
  });

  /// Alias déclarés sur la ligne `Host` (un bloc peut en lister plusieurs).
  final List<String> aliases;

  final String? hostName;
  final String? user;
  final int port;
  final String? identityFile;
  final List<SshConfigJump> proxyJumps;
  final SshProxyCommand? proxyCommand;
  final int? serverAliveInterval;
  final int? serverAliveCountMax;
  final Map<String, String> setEnv;

  /// `LocalForward`, `RemoteForward` et `DynamicForward`, dans l'ordre lu.
  final List<SshPortForward> forwards;

  /// Problèmes rencontrés dans ce bloc (directive non traduite, port invalide…).
  final List<String> warnings;

  /// Premier alias — pratique pour un affichage « Host ».
  String get alias => aliases.isEmpty ? '' : aliases.first;

  /// Hôte effectif (`HostName` sinon l'alias).
  String get host => (hostName == null || hostName!.isEmpty) ? alias : hostName!;
}

/// Lit un `~/.ssh/config` OpenSSH.
///
/// Gère `Host`, `HostName`, `User`, `Port`, `IdentityFile`, `ProxyJump`
/// (1..N sauts séparés par des virgules), `ProxyCommand` (`nc %h %p` et
/// `ssh -W %h:%p` sont détectées), `ServerAliveInterval`,
/// `ServerAliveCountMax`, `SetEnv` et `LocalForward` / `RemoteForward` /
/// `DynamicForward`.
///
/// Les blocs `Host` contenant un motif (`Host *`, `Host db-*`, `!bad`) et les
/// blocs `Match` sont ignorés. Les directives inconnues sont ignorées
/// silencieusement ; les directives connues mais non traduites (ProxyCommand
/// exotique, Include…) sont signalées dans [warnings] (ou dans `warnings` si
/// fourni).
///
/// Lève une [FormatException] si le texte ne contient aucune directive `Host`.
List<SshConfigEntry> parseSshConfig(String text, {List<String>? warnings}) {
  final entries = <SshConfigEntry>[];
  final rawLines = text.split(RegExp(r'\r?\n'));

  _MutableEntry? current;
  var sawHost = false;

  void collectWarnings() {
    final entry = current;
    if (entry == null) return;
    for (final w in entry.warnings) {
      _warn(warnings, w);
    }
  }

  void flush() {
    final entry = current;
    if (entry == null) return;
    collectWarnings();
    entries.add(entry.freeze());
    current = null;
  }

  for (final rawLine in rawLines) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;

    final sep = line.indexOf(RegExp(r'\s'));
    final key = (sep < 0 ? line : line.substring(0, sep)).toLowerCase();
    final value = sep < 0 ? '' : line.substring(sep + 1).trim();

    switch (key) {
      case 'host': {
        flush();
        sawHost = true;
        final aliases = _splitWords(value);
        final wildcard = aliases.isEmpty ||
            aliases.any((a) => a.contains('*') || a.contains('?') || a.contains('!'));
        if (wildcard) {
          _warn(
            warnings,
            'Bloc « Host ${value.isEmpty ? '*' : value} » ignoré (motif générique).',
          );
          current = null;
        } else {
          current = _MutableEntry(aliases);
        }
        break;
      }
      case 'match': {
        flush();
        _warn(warnings, 'Bloc « Match $value » ignoré (non pris en charge).');
        current = null;
        break;
      }
      case 'include':
        _warn(warnings, 'Directive « Include $value » ignorée.');
        break;
      default:
        final entry = current;
        if (entry == null) continue;
        entry.apply(key, value);
    }
  }
  flush();

  if (!sawHost) {
    throw const FormatException(
      'Configuration SSH vide : aucune directive « Host » trouvée.',
    );
  }
  return entries;
}

/// Exporte des nœuds Noklyr sous forme de `~/.ssh/config`.
///
/// Un bloc `Host <slug-du-label>` par nœud, avec `HostName`, `User`, `Port`
/// (si ≠ 22), `IdentityFile` (clé du vault désignée par le label), `ProxyJump`
/// (chaîne de bastions résolue par label), `ServerAliveInterval` /
/// `ServerAliveCountMax`, `SetEnv` et les forwards activés.
String exportSshConfig(Iterable<SshNode> nodes) {
  final list = nodes.toList();
  final byId = <String, SshNode>{for (final node in list) node.id: node};
  final slugs = <String, String>{};
  final used = <String>{};
  for (final node in list) {
    final base = _slugify(node.label);
    var candidate = base;
    var n = 2;
    while (!used.add(candidate)) {
      candidate = '$base-${n++}';
    }
    slugs[node.id] = candidate;
  }

  final buffer = StringBuffer()
    ..writeln('# Généré par Noklyr — export de ~/.ssh/config.')
    ..writeln('# Ne pas éditer à la main : le prochain export écrasera ce fichier.')
    ..writeln('# Les clés privées restent dans le vault Noklyr (Path IdentityFile indicatif).');

  for (final node in list) {
    final slug = slugs[node.id]!;
    buffer
      ..writeln()
      ..writeln('Host $slug')
      ..writeln('  HostName ${node.host}')
      ..writeln('  User ${node.username}');
    if (node.port != 22) {
      buffer.writeln('  Port ${node.port}');
    }
    if (node.sshKeyId != null && node.sshKeyId!.isNotEmpty) {
      buffer.writeln('  IdentityFile ~/.ssh/noklyr/$slug');
    }

    final jumps = <String>[];
    for (final id in node.jumpChain) {
      final jumpSlug = slugs[id];
      if (jumpSlug == null) {
        continue;
      }
      final jumpNode = byId[id];
      final hasPort = jumpNode != null && jumpNode.port != 22;
      jumps.add(hasPort ? '$jumpSlug:${jumpNode.port}' : jumpSlug);
    }
    if (jumps.isNotEmpty) {
      buffer.writeln('  ProxyJump ${jumps.join(',')}');
    }

    if (node.keepAliveSeconds > 0) {
      buffer
        ..writeln('  ServerAliveInterval ${node.keepAliveSeconds}')
        ..writeln('  ServerAliveCountMax 3');
    }

    if (node.env.isNotEmpty) {
      final pairs = node.env.entries
          .map((e) => '${e.key}=${_quoteEnvValue(e.value)}')
          .join(' ');
      buffer.writeln('  SetEnv $pairs');
    }

    for (final forward in node.forwards) {
      if (!forward.enabled) continue;
      switch (forward.type) {
        case SshForwardType.local:
          buffer.writeln('  LocalForward ${_forwardSpec(forward)}');
        case SshForwardType.remote:
          buffer.writeln('  RemoteForward ${_forwardSpec(forward)}');
        case SshForwardType.dynamic:
          buffer.writeln(
            '  DynamicForward ${forward.bindHost}:${forward.bindPort}',
          );
      }
    }
  }

  return buffer.toString();
}

class _MutableEntry {
  _MutableEntry(this.aliases);

  final List<String> aliases;
  String? hostName;
  String? user;
  int port = 22;
  String? identityFile;
  final List<SshConfigJump> proxyJumps = [];
  SshProxyCommand? proxyCommand;
  int? serverAliveInterval;
  int? serverAliveCountMax;
  final Map<String, String> setEnv = {};
  final List<SshPortForward> forwards = [];
  final List<String> warnings = [];

  void apply(String key, String value) {
    switch (key) {
      case 'hostname':
        hostName = _unquote(value);
        break;
      case 'user':
        user = _unquote(value);
        break;
      case 'port': {
        final parsed = int.tryParse(value);
        if (parsed == null || parsed < 1 || parsed > 65535) {
          warnings.add('Port invalide « $value » ignoré pour ${aliases.first}.');
        } else {
          port = parsed;
        }
        break;
      }
      case 'identityfile':
        identityFile = _unquote(value);
        break;
      case 'proxyjump':
        _applyProxyJump(value);
        break;
      case 'proxycommand':
        _applyProxyCommand(value);
        break;
      case 'serveraliveinterval': {
        final parsed = int.tryParse(value);
        if (parsed != null && parsed >= 0) serverAliveInterval = parsed;
        break;
      }
      case 'serveralivecountmax': {
        final parsed = int.tryParse(value);
        if (parsed != null && parsed >= 0) serverAliveCountMax = parsed;
        break;
      }
      case 'setenv':
        for (final word in _splitWords(value)) {
          final eq = word.indexOf('=');
          if (eq <= 0) {
            warnings.add('SetEnv « $word » ignoré (format KEY=VALUE attendu).');
            continue;
          }
          setEnv[word.substring(0, eq)] = word.substring(eq + 1);
        }
        break;
      case 'localforward':
        _applyForward(value, SshForwardType.local);
        break;
      case 'remoteforward':
        _applyForward(value, SshForwardType.remote);
        break;
      case 'dynamicforward':
        _applyForward(value, SshForwardType.dynamic);
        break;
    }
  }

  void _applyProxyJump(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'none') return;
    for (final rawHop in trimmed.split(',')) {
      final hop = rawHop.trim();
      if (hop.isEmpty) continue;
      final parsed = _parseJumpHop(hop);
      if (parsed == null) {
        warnings.add('ProxyJump « $hop » invalide, saut ignoré.');
      } else {
        proxyJumps.add(parsed);
      }
    }
  }

  void _applyProxyCommand(String value) {
    final lower = value.toLowerCase();
    final isNetcat = RegExp(r'(?:^|[\s/])(?:nc|netcat|ncat)\s').hasMatch(lower) &&
        lower.contains('%h') &&
        lower.contains('%p');
    final isStdio = RegExp(r'-w\s+%h:%p').hasMatch(lower);
    if (isNetcat) {
      proxyCommand = SshProxyCommand(
        kind: SshProxyCommandKind.netcat,
        command: value,
      );
    } else if (isStdio) {
      proxyCommand = SshProxyCommand(
        kind: SshProxyCommandKind.stdioForward,
        command: value,
      );
    } else {
      warnings.add(
        'ProxyCommand « $value » ignorée (seules « nc %h %p » et '
        '« ssh -W %h:%p » sont reconnues).',
      );
    }
  }

  void _applyForward(String value, SshForwardType type) {
    final parsed = _parseForward(value, type);
    if (parsed == null) {
      warnings.add('${type.label} « $value » invalide, ignorée.');
    } else {
      forwards.add(parsed);
    }
  }

  SshConfigEntry freeze() => SshConfigEntry(
        aliases: List.unmodifiable(aliases),
        hostName: hostName,
        user: user,
        port: port,
        identityFile: identityFile,
        proxyJumps: List.unmodifiable(proxyJumps),
        proxyCommand: proxyCommand,
        serverAliveInterval: serverAliveInterval,
        serverAliveCountMax: serverAliveCountMax,
        setEnv: Map.unmodifiable(setEnv),
        forwards: List.unmodifiable(forwards),
        warnings: List.unmodifiable(warnings),
      );
}

SshConfigJump? _parseJumpHop(String hop) {
  var rest = hop;
  String? user;
  final at = rest.indexOf('@');
  if (at >= 0) {
    user = rest.substring(0, at);
    rest = rest.substring(at + 1);
    if (user.isEmpty) user = null;
  }
  if (rest.isEmpty) return null;

  var host = rest;
  var port = 22;
  if (rest.startsWith('[')) {
    final close = rest.indexOf(']');
    if (close < 0) return null;
    host = rest.substring(1, close);
    final tail = rest.substring(close + 1);
    if (tail.startsWith(':')) {
      final parsed = int.tryParse(tail.substring(1));
      if (parsed == null || parsed < 1 || parsed > 65535) return null;
      port = parsed;
    } else if (tail.isNotEmpty) {
      return null;
    }
  } else {
    final colon = rest.lastIndexOf(':');
    if (colon >= 0 && rest.indexOf(':') == colon) {
      final maybePort = int.tryParse(rest.substring(colon + 1));
      if (maybePort != null && maybePort > 0 && maybePort <= 65535) {
        host = rest.substring(0, colon);
        port = maybePort;
      }
    }
  }
  if (host.isEmpty) return null;
  return SshConfigJump(host: host, user: user, port: port);
}

SshPortForward? _parseForward(String value, SshForwardType type) {
  final words = _splitWords(value);
  int? parsePort(String raw) {
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 1 || parsed > 65535) return null;
    return parsed;
  }

  // Forme canonique de `ssh_config` : `LocalForward [bind:]port host:port`.
  if (type != SshForwardType.dynamic && words.length == 2) {
    final listener = _splitForward(words[0]);
    final target = _splitForward(words[1]);
    if (listener.isEmpty || listener.length > 2 || target.length != 2) {
      return null;
    }
    final bindPort = parsePort(listener.last);
    final targetPort = parsePort(target[1]);
    if (bindPort == null || targetPort == null || target[0].isEmpty) {
      return null;
    }
    return SshPortForward(
      type: type,
      bindHost: listener.length == 2 && listener[0].isNotEmpty
          ? listener[0]
          : 'localhost',
      bindPort: bindPort,
      targetHost: target[0],
      targetPort: targetPort,
    );
  }

  // Variante `-L` en un seul argument : `[bind:]port:host:port`.
  final parts = _splitForward(value.trim());
  switch (type) {
    case SshForwardType.local:
    case SshForwardType.remote:
      if (parts.length == 3) {
        final bindPort = parsePort(parts[0]);
        final targetPort = parsePort(parts[2]);
        if (bindPort == null || targetPort == null) return null;
        return SshPortForward(
          type: type,
          bindHost: 'localhost',
          bindPort: bindPort,
          targetHost: parts[1],
          targetPort: targetPort,
        );
      }
      if (parts.length == 4) {
        final bindPort = parsePort(parts[1]);
        final targetPort = parsePort(parts[3]);
        if (bindPort == null || targetPort == null) return null;
        return SshPortForward(
          type: type,
          bindHost: parts[0].isEmpty ? 'localhost' : parts[0],
          bindPort: bindPort,
          targetHost: parts[2],
          targetPort: targetPort,
        );
      }
      return null;
    case SshForwardType.dynamic:
      if (parts.length == 2) {
        final bindPort = parsePort(parts[1]);
        if (bindPort == null) return null;
        return SshPortForward(
          type: type,
          bindHost: parts[0].isEmpty ? 'localhost' : parts[0],
          bindPort: bindPort,
        );
      }
      if (parts.length == 1) {
        final bindPort = parsePort(parts[0]);
        if (bindPort == null) return null;
        return SshPortForward(type: type, bindPort: bindPort);
      }
      return null;
  }
}

/// Découpe `[bind:]port:host:port` en respectant les `[ipv6]`.
List<String> _splitForward(String spec) {
  final parts = <String>[];
  final buffer = StringBuffer();
  var brackets = 0;
  for (final ch in spec.split('')) {
    if (ch == '[') {
      brackets++;
      buffer.write(ch);
    } else if (ch == ']') {
      if (brackets > 0) brackets--;
      buffer.write(ch);
    } else if (ch == ':' && brackets == 0) {
      parts.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(ch);
    }
  }
  parts.add(buffer.toString());
  return parts
      .map((p) => p.startsWith('[') && p.endsWith(']') ? p.substring(1, p.length - 1) : p)
      .toList();
}

/// Découpe une valeur OpenSSH en mots, en respectant `'…'`, `"…"` et `\"`.
List<String> _splitWords(String input) {
  final out = <String>[];
  final buffer = StringBuffer();
  String? quote;
  var started = false;

  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (quote != null) {
      if (ch == quote) {
        quote = null;
      } else if (ch == '\\' && quote == '"' && i + 1 < input.length) {
        buffer.write(input[++i]);
      } else {
        buffer.write(ch);
      }
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
      started = true;
    } else if (ch == ' ' || ch == '\t') {
      if (started || buffer.isNotEmpty) {
        out.add(buffer.toString());
        buffer.clear();
        started = false;
      }
    } else {
      buffer.write(ch);
    }
  }
  if (started || buffer.isNotEmpty) out.add(buffer.toString());
  return out;
}

String _unquote(String value) {
  final trimmed = value.trim();
  if (trimmed.length >= 2) {
    final first = trimmed[0];
    final last = trimmed[trimmed.length - 1];
    if (first == last && (first == '"' || first == "'")) {
      return trimmed.substring(1, trimmed.length - 1);
    }
  }
  return trimmed;
}

String _forwardSpec(SshPortForward forward) {
  final targetHost = forward.targetHost ?? 'localhost';
  final targetPort = forward.targetPort ?? forward.bindPort;
  return '${forward.bindHost}:${forward.bindPort} $targetHost:$targetPort';
}

String _quoteEnvValue(String value) {
  if (value.isEmpty || RegExp(r'[\s"]').hasMatch(value)) {
    final escaped = value.replaceAll('\\', r'\\').replaceAll('"', r'\"');
    return '"$escaped"';
  }
  return value;
}

String _slugify(String label) {
  const accents = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
    'ç': 'c',
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
    'ñ': 'n',
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
    'ý': 'y', 'ÿ': 'y',
    'ß': 'ss', 'œ': 'oe', 'æ': 'ae',
  };
  var value = label.toLowerCase();
  value = value.split('').map((c) => accents[c] ?? c).join();
  value = value.replaceAll(RegExp(r'[^a-z0-9._-]+'), '-');
  value = value.replaceAll(RegExp(r'-{2,}'), '-');
  value = value.replaceAll(RegExp(r'^-+|-+$'), '');
  if (value.isEmpty) value = 'hote';
  if (!RegExp(r'^[a-z0-9]').hasMatch(value)) value = 'h-$value';
  return value;
}

void _warn(List<String>? sink, String message) {
  if (sink == null) return;
  if (!sink.contains(message)) sink.add(message);
}
