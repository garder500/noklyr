/// Execution policy for tools exposed to a paired `noklyr-mcp` node.
enum ToolPolicy {
  auto,
  confirm,
  deny;

  String get label => name.toUpperCase();

  ToolPolicy get next => switch (this) {
        ToolPolicy.auto => ToolPolicy.confirm,
        ToolPolicy.confirm => ToolPolicy.deny,
        ToolPolicy.deny => ToolPolicy.auto,
      };

  static ToolPolicy fromName(String raw) => ToolPolicy.values.firstWhere(
        (v) => v.name == raw.toLowerCase(),
        orElse: () => ToolPolicy.confirm,
      );
}

/// Authentication method for an SSH node.
enum SshAuthKind {
  ed25519Key,
  rsaKey,
  password;

  String get label => switch (this) {
        SshAuthKind.ed25519Key => 'Ed25519',
        SshAuthKind.rsaKey => 'RSA',
        SshAuthKind.password => 'Password',
      };

  static SshAuthKind fromName(String raw) => SshAuthKind.values.firstWhere(
        (v) => v.name == raw,
        orElse: () => SshAuthKind.ed25519Key,
      );
}

/// Supported AI Agent backend protocols in v0.1.
enum AgentBackendKind {
  remoteGateway,
  openAiCompatible,
}

/// Immutable domain model for an SSH server node.
class SshNode {
  const SshNode({
    required this.id,
    required this.label,
    required this.host,
    this.port = 22,
    required this.username,
    required this.authKind,
    this.sshKeyId,
    this.password,
    this.tags = const [],
    this.hostKeyFingerprint,
    this.shareWithMcp = false,
    this.mcpReadonlyPolicy = ToolPolicy.auto,
    this.mcpExecPolicy = ToolPolicy.confirm,
    required this.createdAt,
  });

  final String id;
  final String label;
  final String host;
  final int port;
  final String username;
  final SshAuthKind authKind;
  final String? sshKeyId;
  final String? password;
  final List<String> tags;
  final String? hostKeyFingerprint;
  final bool shareWithMcp;
  final ToolPolicy mcpReadonlyPolicy;
  final ToolPolicy mcpExecPolicy;
  final DateTime createdAt;

  String get endpointDisplay =>
      port == 22 ? '$username@$host' : '$username@$host:$port';

  SshNode copyWith({
    String? label,
    String? host,
    int? port,
    String? username,
    SshAuthKind? authKind,
    String? sshKeyId,
    String? password,
    List<String>? tags,
    String? hostKeyFingerprint,
    bool clearFingerprint = false,
    bool? shareWithMcp,
    ToolPolicy? mcpReadonlyPolicy,
    ToolPolicy? mcpExecPolicy,
  }) {
    return SshNode(
      id: id,
      label: label ?? this.label,
      host: host ?? this.host,
      port: port ?? this.port,
      username: username ?? this.username,
      authKind: authKind ?? this.authKind,
      sshKeyId: sshKeyId ?? this.sshKeyId,
      password: password ?? this.password,
      tags: tags ?? this.tags,
      hostKeyFingerprint: clearFingerprint
          ? null
          : (hostKeyFingerprint ?? this.hostKeyFingerprint),
      shareWithMcp: shareWithMcp ?? this.shareWithMcp,
      mcpReadonlyPolicy: mcpReadonlyPolicy ?? this.mcpReadonlyPolicy,
      mcpExecPolicy: mcpExecPolicy ?? this.mcpExecPolicy,
      createdAt: createdAt,
    );
  }
}

/// Immutable domain model for an SSH private/public key stored in the Vault.
class SshKeyRecord {
  const SshKeyRecord({
    required this.id,
    required this.label,
    required this.algorithm,
    required this.privateKeyPem,
    this.publicKeyOpenSsh,
    this.fingerprint,
    required this.createdAt,
  });

  final String id;
  final String label;
  final String algorithm;
  final String privateKeyPem;
  final String? publicKeyOpenSsh;
  final String? fingerprint;
  final DateTime createdAt;
}

/// Immutable domain model for a quick SSH command snippet.
/// When [nodeId] is `null`, the snippet is global across all nodes.
class SshSnippet {
  const SshSnippet({
    required this.id,
    this.nodeId,
    required this.name,
    required this.command,
    this.confirmBeforeRun = false,
    required this.createdAt,
  });

  final String id;
  final String? nodeId;
  final String name;
  final String command;
  final bool confirmBeforeRun;
  final DateTime createdAt;

  bool get isGlobal => nodeId == null;
}

/// Agentless server health metrics collected via a single SSH probe command.
class NodeMetrics {
  const NodeMetrics({
    required this.uptime,
    required this.loadAvg,
    required this.ramUsedMb,
    required this.ramTotalMb,
    required this.diskUsedPercent,
    required this.diskSummary,
    required this.fetchedAt,
  });

  final String uptime;
  final String loadAvg;
  final int ramUsedMb;
  final int ramTotalMb;
  final int diskUsedPercent;
  final String diskSummary;
  final DateTime fetchedAt;

  int get ramUsedPercent =>
      ramTotalMb <= 0 ? 0 : ((ramUsedMb / ramTotalMb) * 100).round().clamp(0, 100);

  String get ramSummary {
    if (ramTotalMb <= 0) return '—';
    final usedGb = (ramUsedMb / 1024).toStringAsFixed(1);
    final totalGb = (ramTotalMb / 1024).toStringAsFixed(1);
    return '$usedGb / $totalGb GB';
  }
}

/// Output of a one-shot SSH snippet execution.
class SnippetExecutionResult {
  const SnippetExecutionResult({
    required this.command,
    required this.stdout,
    required this.stderr,
    required this.exitCode,
    required this.durationMs,
  });

  final String command;
  final String stdout;
  final String stderr;
  final int exitCode;
  final int durationMs;

  String get combinedOutput {
    final out = stdout.trimRight();
    final err = stderr.trimRight();
    if (out.isEmpty && err.isEmpty) return '(no output)';
    if (err.isEmpty) return out;
    if (out.isEmpty) return err;
    return '$out\n$err';
  }
}

/// Immutable domain model for an S3-compatible object storage profile.
class S3Profile {
  const S3Profile({
    required this.id,
    required this.label,
    required this.endpoint,
    required this.region,
    this.defaultBucket,
    this.pathStyle = true,
    this.shareWithMcp = false,
  });

  final String id;
  final String label;
  final String endpoint;
  final String region;
  final String? defaultBucket;
  final bool pathStyle;
  final bool shareWithMcp;
}

/// Immutable domain model for an AI Agent endpoint.
class AgentEndpoint {
  const AgentEndpoint({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.kind,
    this.model,
  });

  final String id;
  final String label;
  final String baseUrl;
  final AgentBackendKind kind;
  final String? model;
}

/// Immutable domain model for a paired `noklyr-mcp` companion node.
class McpPeer {
  const McpPeer({
    required this.id,
    required this.label,
    required this.endpoint,
    required this.publicKeyFingerprint,
    this.lastSyncedAt,
  });

  final String id;
  final String label;
  final String endpoint;
  final String publicKeyFingerprint;
  final DateTime? lastSyncedAt;
}
