/// Parsed fields extracted from a pasted SSH command or `~/.ssh/config` block.
class SshQuickImportResult {
  const SshQuickImportResult({
    this.label,
    this.host,
    this.port,
    this.username,
  });

  final String? label;
  final String? host;
  final int? port;
  final String? username;

  bool get hasAnyField =>
      (label != null && label!.isNotEmpty) ||
      (host != null && host!.isNotEmpty) ||
      port != null ||
      (username != null && username!.isNotEmpty);
}

/// Parses either:
/// - a CLI command such as `ssh deploy@100.64.0.12 -p 2222`
/// - a `ssh://deploy@100.64.0.12:2222` URI
/// - or a `~/.ssh/config` `Host` block.
SshQuickImportResult parseSshQuickImport(String raw) {
  final input = raw.trim();
  if (input.isEmpty) return const SshQuickImportResult();

  // 1. Check for `~/.ssh/config` style block (contains HostName / User / Port lines)
  if (input.contains('\n') || RegExp(r'^\s*Host\s+', caseSensitive: false).hasMatch(input)) {
    String? label;
    String? host;
    String? user;
    int? port;

    for (final rawLine in input.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final parts = line.split(RegExp(r'\s+'));
      if (parts.length < 2) continue;
      final key = parts[0].toLowerCase();
      final value = parts.sublist(1).join(' ').trim();
      switch (key) {
        case 'host':
          if (value != '*') label = value.split(RegExp(r'\s+')).first;
        case 'hostname':
          host = value;
        case 'user':
          user = value;
        case 'port':
          port = int.tryParse(value);
      }
    }

    if (host != null || label != null) {
      return SshQuickImportResult(
        label: label ?? host?.split('.').first,
        host: host ?? label,
        port: port ?? 22,
        username: user,
      );
    }
  }

  // 2. Check for `ssh://user@host:port` URI
  if (input.toLowerCase().startsWith('ssh://')) {
    final uri = Uri.tryParse(input);
    if (uri != null && uri.host.isNotEmpty) {
      return SshQuickImportResult(
        label: uri.host.split('.').first,
        host: uri.host,
        port: uri.hasPort ? uri.port : 22,
        username: uri.userInfo.isNotEmpty ? uri.userInfo.split(':').first : null,
      );
    }
  }

  // 3. Parse CLI command: `ssh [flags] [user@]host [flags]`
  final tokens = input.split(RegExp(r'\s+'));
  String? user;
  String? host;
  int? port;

  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    if (i == 0 && token.toLowerCase() == 'ssh') continue;

    if (token == '-p' && i + 1 < tokens.length) {
      port = int.tryParse(tokens[++i]);
      continue;
    }
    if (token.startsWith('-p') && token.length > 2) {
      port = int.tryParse(token.substring(2));
      continue;
    }
    if (token == '-l' && i + 1 < tokens.length) {
      user = tokens[++i];
      continue;
    }
    if (token.startsWith('-')) {
      // Skip flag argument for common flags with values (-i, -J, -o, -F)
      if (const {'-i', '-J', '-o', '-F', '-b', '-c', '-m'}.contains(token) &&
          i + 1 < tokens.length) {
        i++;
      }
      continue;
    }

    // First positional token is [user@]host
    if (host == null) {
      if (token.contains('@')) {
        final idx = token.indexOf('@');
        user = token.substring(0, idx);
        host = token.substring(idx + 1);
      } else {
        host = token;
      }
    }
  }

  if (host == null || host.isEmpty) {
    return const SshQuickImportResult();
  }

  return SshQuickImportResult(
    label: host.split('.').first,
    host: host,
    port: port ?? 22,
    username: user,
  );
}
