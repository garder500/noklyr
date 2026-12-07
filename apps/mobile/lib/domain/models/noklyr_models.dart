import 'dart:convert';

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
  password,

  /// Password-less interactive challenge/response (2FA / OTP / RADIUS).
  keyboardInteractive;

  String get label => switch (this) {
    SshAuthKind.ed25519Key => 'Ed25519',
    SshAuthKind.rsaKey => 'RSA',
    SshAuthKind.password => 'Password',
    SshAuthKind.keyboardInteractive => 'Keyboard-Interactive (2FA)',
  };

  bool get usesKey =>
      this == SshAuthKind.ed25519Key || this == SshAuthKind.rsaKey;

  static SshAuthKind fromName(String raw) => SshAuthKind.values.firstWhere(
    (v) => v.name == raw,
    orElse: () => SshAuthKind.ed25519Key,
  );
}

/// Network transport strategy for reaching an SSH host (Direct/Overlay, Bastion, Reverse Tunnel).
enum SshAccessMode {
  direct,
  bastion,
  reverseTunnel;

  String get label => switch (this) {
    SshAccessMode.direct => 'Direct / Overlay',
    SshAccessMode.bastion => 'Bastion / Jump Host',
    SshAccessMode.reverseTunnel => 'Tunnel / Relay sortant',
  };

  static SshAccessMode fromName(String? raw) => SshAccessMode.values.firstWhere(
    (v) => v.name == raw,
    orElse: () => SshAccessMode.direct,
  );
}

/// Supported AI Agent backend protocols.
enum AgentBackendKind {
  anthropic,
  openAiCompatible,
  localOnDevice,
  remoteGateway;

  String get label => switch (this) {
    AgentBackendKind.anthropic => 'Anthropic-Compatible API',
    AgentBackendKind.openAiCompatible => 'OpenAI-Compatible API',
    AgentBackendKind.localOnDevice => 'On-Device LLM (Gemma / LiteRT)',
    AgentBackendKind.remoteGateway => 'Agent Gateway (WS)',
  };

  String get shortTag => switch (this) {
    AgentBackendKind.anthropic => 'ANTHROPIC',
    AgentBackendKind.openAiCompatible => 'OPENAI-API',
    AgentBackendKind.localOnDevice => 'LOCAL',
    AgentBackendKind.remoteGateway => 'WS',
  };

  static AgentBackendKind fromName(String raw) =>
      AgentBackendKind.values.firstWhere(
        (v) => v.name == raw,
        orElse: () => AgentBackendKind.openAiCompatible,
      );
}

/// Execution mode for the mobile Agent Harness (Antigravity-style mode selector).
enum AgentExecutionMode {
  policy,
  ask,
  auto;

  String get label => switch (this) {
    AgentExecutionMode.policy => 'Policy',
    AgentExecutionMode.ask => 'Ask',
    AgentExecutionMode.auto => 'Auto',
  };

  AgentExecutionMode get next => switch (this) {
    AgentExecutionMode.policy => AgentExecutionMode.ask,
    AgentExecutionMode.ask => AgentExecutionMode.auto,
    AgentExecutionMode.auto => AgentExecutionMode.policy,
  };

  static AgentExecutionMode fromName(String raw) =>
      AgentExecutionMode.values.firstWhere(
        (v) => v.name == raw,
        orElse: () => AgentExecutionMode.policy,
      );
}

/// Tool-calling architecture for remote assistants (`File` = file-driven VFS,
/// `Code` = search_tools + execute_code JS sandbox, `Classic` = direct per-tool
/// schemas, `Plan` = file-driven read-only exploration that only writes
/// `/plans/<slug>.md` and asks the user before executing anything).
enum ToolCallingMode {
  fileDriven,
  code,
  classic,
  plan;

  String get label => switch (this) {
    ToolCallingMode.fileDriven => 'File',
    ToolCallingMode.code => 'Code',
    ToolCallingMode.classic => 'Classic',
    ToolCallingMode.plan => 'Plan',
  };

  ToolCallingMode get toggled => switch (this) {
    ToolCallingMode.fileDriven => ToolCallingMode.code,
    ToolCallingMode.code => ToolCallingMode.classic,
    ToolCallingMode.classic => ToolCallingMode.plan,
    ToolCallingMode.plan => ToolCallingMode.fileDriven,
  };

  static ToolCallingMode fromName(String raw) {
    final normalized = raw.trim().toLowerCase();
    if (normalized == 'filedriven' ||
        normalized == 'file_driven' ||
        normalized == 'file') {
      return ToolCallingMode.fileDriven;
    }
    if (normalized == 'plan' || normalized == 'planmode') {
      return ToolCallingMode.plan;
    }
    return ToolCallingMode.values.firstWhere(
      (v) => v.name.toLowerCase() == normalized,
      orElse: () => ToolCallingMode.code,
    );
  }
}

/// Output verbosity directive injected into remote assistants' cached system prompt.
enum ResponseStyle {
  concise,
  normal,
  detailed;

  String get label => switch (this) {
    ResponseStyle.concise => 'Concise',
    ResponseStyle.normal => 'Normal',
    ResponseStyle.detailed => 'Detailed',
  };

  static ResponseStyle fromName(String? raw) => ResponseStyle.values.firstWhere(
    (v) => v.name == raw?.toLowerCase(),
    orElse: () => ResponseStyle.concise,
  );
}

/// Role of a message in the Agent chat timeline.
enum AgentMessageRole {
  user,
  assistant,
  tool,
  approval,

  /// Summary of the older turns (context compaction). Older rows are kept for
  /// display; the transcript sent to the model starts at the last compaction.
  compaction;

  static AgentMessageRole fromName(String raw) =>
      AgentMessageRole.values.firstWhere(
        (v) => v.name == raw,
        orElse: () => AgentMessageRole.assistant,
      );
}

/// State of an interactive MCP/Gateway tool approval card.
enum ApprovalStatus {
  pending,
  approved,
  denied;

  static ApprovalStatus fromName(String raw) => ApprovalStatus.values
      .firstWhere((v) => v.name == raw, orElse: () => ApprovalStatus.pending);
}

/// Outbound proxy kind used to reach the SSH endpoint (Termius-like).
enum SshProxyKind {
  none,
  http,
  socks5;

  String get label => switch (this) {
    SshProxyKind.none => 'Aucun',
    SshProxyKind.http => 'HTTP CONNECT',
    SshProxyKind.socks5 => 'SOCKS5',
  };

  static SshProxyKind fromName(String? raw) => SshProxyKind.values.firstWhere(
    (v) => v.name == raw,
    orElse: () => SshProxyKind.none,
  );
}

/// Proxy credentials & endpoint applied before the SSH handshake.
class SshProxyConfig {
  const SshProxyConfig({
    this.kind = SshProxyKind.none,
    this.host,
    this.port,
    this.username,
    this.password,
  });

  static const SshProxyConfig none = SshProxyConfig();

  final SshProxyKind kind;
  final String? host;
  final int? port;
  final String? username;
  final String? password;

  bool get isConfigured =>
      kind != SshProxyKind.none && (host?.trim().isNotEmpty ?? false);

  int get effectivePort => port ?? (kind == SshProxyKind.http ? 3128 : 1080);

  SshProxyConfig copyWith({
    SshProxyKind? kind,
    String? host,
    int? port,
    String? username,
    String? password,
  }) => SshProxyConfig(
    kind: kind ?? this.kind,
    host: host ?? this.host,
    port: port ?? this.port,
    username: username ?? this.username,
    password: password ?? this.password,
  );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (host != null) 'host': host,
    if (port != null) 'port': port,
    if (username != null) 'username': username,
    if (password != null) 'password': password,
  };

  static SshProxyConfig fromJson(Object? raw) {
    if (raw is! Map) return none;
    return SshProxyConfig(
      kind: SshProxyKind.fromName(raw['kind'] as String?),
      host: raw['host'] as String?,
      port: (raw['port'] as num?)?.toInt(),
      username: raw['username'] as String?,
      password: raw['password'] as String?,
    );
  }

  static SshProxyConfig? fromJsonOrNull(Object? raw) {
    final parsed = fromJson(raw);
    return parsed.isConfigured ? parsed : null;
  }
}

/// Direction of a persisted port-forwarding rule (`-L`, `-R`, `-D`).
enum SshForwardType {
  local,
  remote,
  dynamic;

  String get label => switch (this) {
    SshForwardType.local => 'Local (-L)',
    SshForwardType.remote => 'Remote (-R)',
    SshForwardType.dynamic => 'SOCKS5 (-D)',
  };

  static SshForwardType fromName(String? raw) => SshForwardType.values
      .firstWhere((v) => v.name == raw, orElse: () => SshForwardType.local);
}

/// One persisted forwarding rule attached to a node or an SSH group.
class SshPortForward {
  const SshPortForward({
    required this.type,
    this.bindHost = '127.0.0.1',
    required this.bindPort,
    this.targetHost,
    this.targetPort,
    this.enabled = true,
  });

  final SshForwardType type;
  final String bindHost;
  final int bindPort;
  final String? targetHost;
  final int? targetPort;
  final bool enabled;

  /// `ssh`-style specification, e.g. `-L 127.0.0.1:8080:db:5432`.
  String get spec => switch (type) {
    SshForwardType.local =>
      '-L $bindHost:$bindPort:${targetHost ?? 'localhost'}:${targetPort ?? bindPort}',
    SshForwardType.remote =>
      '-R $bindHost:$bindPort:${targetHost ?? 'localhost'}:${targetPort ?? bindPort}',
    SshForwardType.dynamic => '-D $bindHost:$bindPort',
  };

  SshPortForward copyWith({
    SshForwardType? type,
    String? bindHost,
    int? bindPort,
    String? targetHost,
    int? targetPort,
    bool? enabled,
  }) => SshPortForward(
    type: type ?? this.type,
    bindHost: bindHost ?? this.bindHost,
    bindPort: bindPort ?? this.bindPort,
    targetHost: targetHost ?? this.targetHost,
    targetPort: targetPort ?? this.targetPort,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'bind_host': bindHost,
    'bind_port': bindPort,
    if (targetHost != null) 'target_host': targetHost,
    if (targetPort != null) 'target_port': targetPort,
    'enabled': enabled,
  };

  static SshPortForward fromJson(Map<dynamic, dynamic> raw) => SshPortForward(
    type: SshForwardType.fromName(raw['type'] as String?),
    bindHost: (raw['bind_host'] as String?) ?? '127.0.0.1',
    bindPort: (raw['bind_port'] as num?)?.toInt() ?? 0,
    targetHost: raw['target_host'] as String?,
    targetPort: (raw['target_port'] as num?)?.toInt(),
    enabled: raw['enabled'] as bool? ?? true,
  );

  static List<SshPortForward> listFromJson(Object? raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map(SshPortForward.fromJson)
        .where((f) => f.bindPort > 0)
        .toList(growable: false);
  }

  static String encodeList(Iterable<SshPortForward> forwards) =>
      jsonEncode(forwards.map((f) => f.toJson()).toList());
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
    this.accessMode = SshAccessMode.direct,
    this.jumpHostNodeId,
    this.tunnelRemotePort,
    this.groupId,
    this.jumpChainNodeIds = const [],
    this.proxy,
    this.forwards = const [],
    this.env = const {},
    this.startCommand,
    this.termType = 'xterm-256color',
    this.keepAliveSeconds = 30,
    this.connectTimeoutSeconds = 15,
    this.agentForwarding = false,
    this.extraPassword,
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
  final SshAccessMode accessMode;
  final String? jumpHostNodeId;
  final int? tunnelRemotePort;
  final DateTime createdAt;

  /// Owning folder/group (Termius-style groups with inherited defaults).
  final String? groupId;

  /// Ordered bastion chain (multi-hop). Empty = direct, unless
  /// [jumpHostNodeId] carries a legacy single hop.
  final List<String> jumpChainNodeIds;

  /// Outbound proxy applied before the SSH handshake.
  final SshProxyConfig? proxy;

  /// Persisted `-L` / `-R` / `-D` rules opened on connect.
  final List<SshPortForward> forwards;

  /// Extra `env` variables exported for the remote shell.
  final Map<String, String> env;

  /// Command executed right after the connection is established.
  final String? startCommand;

  /// Terminal type requested via `pty` (`TERM`).
  final String termType;

  final int keepAliveSeconds;
  final int connectTimeoutSeconds;

  /// Request `auth-agent-req@openssh.com` forwarding.
  final bool agentForwarding;

  /// Optional second secret for keyboard-interactive (OTP/2FA) authentication.
  final String? extraPassword;

  /// Effective bastion chain, normalising the legacy single [jumpHostNodeId].
  List<String> get jumpChain =>
      jumpChainNodeIds.isNotEmpty
      ? jumpChainNodeIds
      : (jumpHostNodeId == null ? const <String>[] : [jumpHostNodeId!]);

  bool get hasProxy => proxy?.isConfigured ?? false;

  String get endpointDisplay {
    final effectivePort =
        accessMode == SshAccessMode.reverseTunnel && tunnelRemotePort != null
        ? tunnelRemotePort!
        : port;
    return effectivePort == 22
        ? '$username@$host'
        : '$username@$host:$effectivePort';
  }

  SshNode copyWith({
    String? label,
    String? host,
    int? port,
    String? username,
    SshAuthKind? authKind,
    String? sshKeyId,
    bool clearSshKey = false,
    String? password,
    List<String>? tags,
    String? hostKeyFingerprint,
    bool clearFingerprint = false,
    bool? shareWithMcp,
    ToolPolicy? mcpReadonlyPolicy,
    ToolPolicy? mcpExecPolicy,
    SshAccessMode? accessMode,
    String? jumpHostNodeId,
    bool clearJumpHost = false,
    int? tunnelRemotePort,
    bool clearTunnelRemotePort = false,
    String? groupId,
    bool clearGroup = false,
    List<String>? jumpChainNodeIds,
    SshProxyConfig? proxy,
    bool clearProxy = false,
    List<SshPortForward>? forwards,
    Map<String, String>? env,
    String? startCommand,
    bool clearStartCommand = false,
    String? termType,
    int? keepAliveSeconds,
    int? connectTimeoutSeconds,
    bool? agentForwarding,
    String? extraPassword,
    bool clearExtraPassword = false,
  }) {
    return SshNode(
      id: id,
      label: label ?? this.label,
      host: host ?? this.host,
      port: port ?? this.port,
      username: username ?? this.username,
      authKind: authKind ?? this.authKind,
      sshKeyId: clearSshKey ? null : (sshKeyId ?? this.sshKeyId),
      password: password ?? this.password,
      tags: tags ?? this.tags,
      hostKeyFingerprint: clearFingerprint
          ? null
          : (hostKeyFingerprint ?? this.hostKeyFingerprint),
      shareWithMcp: shareWithMcp ?? this.shareWithMcp,
      mcpReadonlyPolicy: mcpReadonlyPolicy ?? this.mcpReadonlyPolicy,
      mcpExecPolicy: mcpExecPolicy ?? this.mcpExecPolicy,
      accessMode: accessMode ?? this.accessMode,
      jumpHostNodeId: clearJumpHost
          ? null
          : (jumpHostNodeId ?? this.jumpHostNodeId),
      tunnelRemotePort: clearTunnelRemotePort
          ? null
          : (tunnelRemotePort ?? this.tunnelRemotePort),
      groupId: clearGroup ? null : (groupId ?? this.groupId),
      jumpChainNodeIds: jumpChainNodeIds ?? this.jumpChainNodeIds,
      proxy: clearProxy ? null : (proxy ?? this.proxy),
      forwards: forwards ?? this.forwards,
      env: env ?? this.env,
      startCommand: clearStartCommand
          ? null
          : (startCommand ?? this.startCommand),
      termType: termType ?? this.termType,
      keepAliveSeconds: keepAliveSeconds ?? this.keepAliveSeconds,
      connectTimeoutSeconds:
          connectTimeoutSeconds ?? this.connectTimeoutSeconds,
      agentForwarding: agentForwarding ?? this.agentForwarding,
      extraPassword: clearExtraPassword
          ? null
          : (extraPassword ?? this.extraPassword),
      createdAt: createdAt,
    );
  }
}

/// Defaults inherited by nodes living inside an SSH folder/group.
class SshGroupDefaults {
  const SshGroupDefaults({
    this.username,
    this.authKind,
    this.sshKeyId,
    this.port,
    this.termType,
    this.keepAliveSeconds,
    this.connectTimeoutSeconds,
    this.env = const {},
    this.startCommand,
    this.jumpChainNodeIds = const [],
    this.proxy,
    this.forwards = const [],
  });

  static const SshGroupDefaults empty = SshGroupDefaults();

  final String? username;
  final SshAuthKind? authKind;
  final String? sshKeyId;
  final int? port;
  final String? termType;
  final int? keepAliveSeconds;
  final int? connectTimeoutSeconds;
  final Map<String, String> env;
  final String? startCommand;
  final List<String> jumpChainNodeIds;
  final SshProxyConfig? proxy;
  final List<SshPortForward> forwards;

  bool get isEmpty =>
      username == null &&
      authKind == null &&
      sshKeyId == null &&
      port == null &&
      termType == null &&
      keepAliveSeconds == null &&
      connectTimeoutSeconds == null &&
      env.isEmpty &&
      startCommand == null &&
      jumpChainNodeIds.isEmpty &&
      (proxy?.isConfigured != true) &&
      forwards.isEmpty;

  /// Nearest-wins merge: values defined in [child] override [this].
  SshGroupDefaults merge(SshGroupDefaults child) => SshGroupDefaults(
    username: child.username ?? username,
    authKind: child.authKind ?? authKind,
    sshKeyId: child.sshKeyId ?? sshKeyId,
    port: child.port ?? port,
    termType: child.termType ?? termType,
    keepAliveSeconds: child.keepAliveSeconds ?? keepAliveSeconds,
    connectTimeoutSeconds:
        child.connectTimeoutSeconds ?? connectTimeoutSeconds,
    env: {...env, ...child.env},
    startCommand: child.startCommand ?? startCommand,
    jumpChainNodeIds: child.jumpChainNodeIds.isNotEmpty
        ? child.jumpChainNodeIds
        : jumpChainNodeIds,
    proxy: child.proxy?.isConfigured == true ? child.proxy : proxy,
    forwards: child.forwards.isNotEmpty ? child.forwards : forwards,
  );

  Map<String, dynamic> toJson() => {
    if (username != null) 'username': username,
    if (authKind != null) 'auth_kind': authKind!.name,
    if (sshKeyId != null) 'ssh_key_id': sshKeyId,
    if (port != null) 'port': port,
    if (termType != null) 'term_type': termType,
    if (keepAliveSeconds != null) 'keep_alive_seconds': keepAliveSeconds,
    if (connectTimeoutSeconds != null)
      'connect_timeout_seconds': connectTimeoutSeconds,
    if (env.isNotEmpty) 'env': env,
    if (startCommand != null) 'start_command': startCommand,
    if (jumpChainNodeIds.isNotEmpty)
      'jump_chain_node_ids': jumpChainNodeIds,
    if (proxy?.isConfigured == true) 'proxy': proxy!.toJson(),
    if (forwards.isNotEmpty)
      'forwards': forwards.map((f) => f.toJson()).toList(),
  };

  static SshGroupDefaults fromJson(Object? raw) {
    if (raw is! Map) return empty;
    final envRaw = raw['env'];
    return SshGroupDefaults(
      username: raw['username'] as String?,
      authKind: raw['auth_kind'] == null
          ? null
          : SshAuthKind.fromName(raw['auth_kind'] as String),
      sshKeyId: raw['ssh_key_id'] as String?,
      port: (raw['port'] as num?)?.toInt(),
      termType: raw['term_type'] as String?,
      keepAliveSeconds: (raw['keep_alive_seconds'] as num?)?.toInt(),
      connectTimeoutSeconds: (raw['connect_timeout_seconds'] as num?)?.toInt(),
      env: envRaw is Map
          ? envRaw.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
      startCommand: raw['start_command'] as String?,
      jumpChainNodeIds: (raw['jump_chain_node_ids'] as List?)
              ?.map((e) => e.toString())
              .toList(growable: false) ??
          const [],
      proxy: SshProxyConfig.fromJsonOrNull(raw['proxy']),
      forwards: SshPortForward.listFromJson(raw['forwards']),
    );
  }
}

/// A folder grouping SSH nodes, with defaults inherited by its children.
class SshGroup {
  const SshGroup({
    required this.id,
    required this.name,
    this.parentId,
    this.sortOrder = 0,
    this.defaults = SshGroupDefaults.empty,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String? parentId;
  final int sortOrder;
  final SshGroupDefaults defaults;
  final DateTime createdAt;

  SshGroup copyWith({
    String? name,
    String? parentId,
    bool clearParent = false,
    int? sortOrder,
    SshGroupDefaults? defaults,
  }) => SshGroup(
    id: id,
    name: name ?? this.name,
    parentId: clearParent ? null : (parentId ?? this.parentId),
    sortOrder: sortOrder ?? this.sortOrder,
    defaults: defaults ?? this.defaults,
    createdAt: createdAt,
  );
}

/// Input kind of a persisted Plan-Mode question (`ask_user`).
enum PlanQuestionKind {
  singleChoice,
  multiChoice,
  freeText;

  static PlanQuestionKind fromName(String? raw) => PlanQuestionKind.values
      .firstWhere((v) => v.name == raw, orElse: () => PlanQuestionKind.freeText);
}

enum PlanQuestionStatus {
  pending,
  answered,
  dismissed;

  static PlanQuestionStatus fromName(String? raw) => PlanQuestionStatus.values
      .firstWhere((v) => v.name == raw, orElse: () => PlanQuestionStatus.pending);
}

/// A question the Plan-Mode agent asked the user; persisted so it survives
/// app restarts and can be answered later from the timeline.
class PlanQuestion {
  const PlanQuestion({
    required this.id,
    required this.conversationId,
    required this.prompt,
    this.kind = PlanQuestionKind.freeText,
    this.options = const [],
    this.allowOther = true,
    this.answerOptions = const [],
    this.answerText,
    this.status = PlanQuestionStatus.pending,
    required this.createdAt,
    this.answeredAt,
  });

  final String id;
  final String conversationId;
  final String prompt;
  final PlanQuestionKind kind;
  final List<String> options;
  final bool allowOther;
  final List<String> answerOptions;
  final String? answerText;
  final PlanQuestionStatus status;
  final DateTime createdAt;
  final DateTime? answeredAt;

  bool get isPending => status == PlanQuestionStatus.pending;

  /// Human-readable answer summary used in the transcript and the plan file.
  String get answerSummary {
    final parts = <String>[
      ...answerOptions,
      if (answerText != null && answerText!.trim().isNotEmpty) answerText!.trim(),
    ];
    return parts.isEmpty ? '—' : parts.join(', ');
  }

  PlanQuestion copyWith({
    List<String>? answerOptions,
    String? answerText,
    PlanQuestionStatus? status,
    DateTime? answeredAt,
  }) => PlanQuestion(
    id: id,
    conversationId: conversationId,
    prompt: prompt,
    kind: kind,
    options: options,
    allowOther: allowOther,
    answerOptions: answerOptions ?? this.answerOptions,
    answerText: answerText ?? this.answerText,
    status: status ?? this.status,
    createdAt: createdAt,
    answeredAt: answeredAt ?? this.answeredAt,
  );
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
    this.passphrase,
    required this.createdAt,
  });

  final String id;
  final String label;
  final String algorithm;
  final String privateKeyPem;
  final String? publicKeyOpenSsh;
  final String? fingerprint;

  /// Passphrase protecting [privateKeyPem], or `null` for unencrypted keys.
  /// Stored in the Vault and replayed as `SSHKeyPair.fromPem(pem, passphrase)`.
  final String? passphrase;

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
    this.load1m,
    this.load5m,
    this.load15m,
    this.cpuCores = 0,
    this.cpuUsedPercent,
    this.ramCachedMb = 0,
    this.swapUsedMb = 0,
    this.swapTotalMb = 0,
  });

  final String uptime;
  final String loadAvg;
  final double? load1m;
  final double? load5m;
  final double? load15m;
  final int cpuCores;
  final int? cpuUsedPercent;
  final int ramUsedMb;
  final int ramTotalMb;
  final int ramCachedMb;
  final int swapUsedMb;
  final int swapTotalMb;
  final int diskUsedPercent;
  final String diskSummary;
  final DateTime fetchedAt;

  int get ramUsedPercent => ramTotalMb <= 0
      ? 0
      : ((ramUsedMb / ramTotalMb) * 100).round().clamp(0, 100);

  String get ramSummary {
    if (ramTotalMb <= 0) return '—';
    final usedGb = (ramUsedMb / 1024).toStringAsFixed(1);
    final totalGb = (ramTotalMb / 1024).toStringAsFixed(1);
    return '$usedGb / $totalGb GB';
  }

  int get swapUsedPercent => swapTotalMb <= 0
      ? 0
      : ((swapUsedMb / swapTotalMb) * 100).round().clamp(0, 100);

  String get swapSummary {
    if (swapTotalMb <= 0) return '—';
    final usedGb = (swapUsedMb / 1024).toStringAsFixed(1);
    final totalGb = (swapTotalMb / 1024).toStringAsFixed(1);
    return '$usedGb / $totalGb GB';
  }

  /// Normalized CPU load/usage % using real `/proc/stat` delta when available,
  /// falling back to 1-minute load relative to core count.
  int get effectiveCpuPercent {
    if (cpuUsedPercent != null) return cpuUsedPercent!.clamp(0, 100);
    final l1 = load1m ?? double.tryParse(loadAvg) ?? 0.0;
    final denom = cpuCores > 0 ? cpuCores : 1;
    return ((l1 / denom) * 100).round().clamp(0, 100);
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
    this.verifiedFingerprint,
  });

  final String command;
  final String stdout;
  final String stderr;
  final int exitCode;
  final int durationMs;

  /// Host key actually presented by the server, so callers can pin it (TOFU)
  /// without opening a second connection.
  final String? verifiedFingerprint;

  String get combinedOutput {
    final out = stdout.trimRight();
    final err = stderr.trimRight();
    if (out.isEmpty && err.isEmpty) return '(no output)';
    if (err.isEmpty) return out;
    if (out.isEmpty) return err;
    return '$out\n$err';
  }
}

/// Provider preset for S3-compatible object storage.
enum S3ProviderPreset {
  r2,
  aws,
  minio,
  ovh,
  scaleway,
  custom;

  String get label => switch (this) {
    S3ProviderPreset.r2 => 'Cloudflare R2',
    S3ProviderPreset.aws => 'AWS S3',
    S3ProviderPreset.minio => 'MinIO',
    S3ProviderPreset.ovh => 'OVH Object Storage',
    S3ProviderPreset.scaleway => 'Scaleway',
    S3ProviderPreset.custom => 'Custom S3',
  };

  String get defaultRegion => switch (this) {
    S3ProviderPreset.r2 => 'auto',
    S3ProviderPreset.aws => 'eu-west-3',
    S3ProviderPreset.minio => 'us-east-1',
    S3ProviderPreset.ovh => 'gra',
    S3ProviderPreset.scaleway => 'fr-par',
    S3ProviderPreset.custom => 'us-east-1',
  };

  String get endpointHint => switch (this) {
    S3ProviderPreset.r2 => 'https://<account-id>.r2.cloudflarestorage.com',
    S3ProviderPreset.aws => 'https://s3.eu-west-3.amazonaws.com',
    S3ProviderPreset.minio => 'http://100.64.0.10:9000',
    S3ProviderPreset.ovh => 'https://s3.gra.io.cloud.ovh.net',
    S3ProviderPreset.scaleway => 'https://s3.fr-par.scw.cloud',
    S3ProviderPreset.custom => 'https://s3.example.com',
  };

  bool get defaultPathStyle => switch (this) {
    S3ProviderPreset.aws => false,
    _ => true,
  };

  static S3ProviderPreset fromName(String raw) => S3ProviderPreset.values
      .firstWhere((v) => v.name == raw, orElse: () => S3ProviderPreset.custom);
}

/// Immutable domain model for an S3-compatible object storage profile.
/// When [bucket] is empty, the profile acts as an account-level connection
/// supporting dynamic `ListAllMyBuckets` discovery.
class S3Profile {
  const S3Profile({
    required this.id,
    required this.label,
    this.provider = S3ProviderPreset.r2,
    required this.endpoint,
    required this.region,
    this.bucket = '',
    required this.accessKeyId,
    required this.secretAccessKey,
    this.pathStyle = true,
    this.shareWithMcp = false,
    this.mcpListPolicy = ToolPolicy.auto,
    this.mcpGetPolicy = ToolPolicy.auto,
    this.mcpPutPolicy = ToolPolicy.confirm,
    this.mcpDeletePolicy = ToolPolicy.deny,
    required this.createdAt,
  });

  final String id;
  final String label;
  final S3ProviderPreset provider;
  final String endpoint;
  final String region;
  final String bucket;
  final String accessKeyId;
  final String secretAccessKey;
  final bool pathStyle;
  final bool shareWithMcp;
  final ToolPolicy mcpListPolicy;
  final ToolPolicy mcpGetPolicy;
  final ToolPolicy mcpPutPolicy;
  final ToolPolicy mcpDeletePolicy;
  final DateTime createdAt;

  bool get hasPinnedBucket => bucket.trim().isNotEmpty;
  bool get isDiscoveryMode => !hasPinnedBucket;

  S3Profile forBucket(String bucketName) =>
      copyWith(bucket: bucketName.trim());

  S3Profile copyWith({
    String? label,
    S3ProviderPreset? provider,
    String? endpoint,
    String? region,
    String? bucket,
    String? accessKeyId,
    String? secretAccessKey,
    bool? pathStyle,
    bool? shareWithMcp,
    ToolPolicy? mcpListPolicy,
    ToolPolicy? mcpGetPolicy,
    ToolPolicy? mcpPutPolicy,
    ToolPolicy? mcpDeletePolicy,
  }) {
    return S3Profile(
      id: id,
      label: label ?? this.label,
      provider: provider ?? this.provider,
      endpoint: endpoint ?? this.endpoint,
      region: region ?? this.region,
      bucket: bucket ?? this.bucket,
      accessKeyId: accessKeyId ?? this.accessKeyId,
      secretAccessKey: secretAccessKey ?? this.secretAccessKey,
      pathStyle: pathStyle ?? this.pathStyle,
      shareWithMcp: shareWithMcp ?? this.shareWithMcp,
      mcpListPolicy: mcpListPolicy ?? this.mcpListPolicy,
      mcpGetPolicy: mcpGetPolicy ?? this.mcpGetPolicy,
      mcpPutPolicy: mcpPutPolicy ?? this.mcpPutPolicy,
      mcpDeletePolicy: mcpDeletePolicy ?? this.mcpDeletePolicy,
      createdAt: createdAt,
    );
  }
}

/// Bucket discovered via S3 `ListAllMyBuckets`.
class S3BucketInfo {
  const S3BucketInfo({
    required this.name,
    this.creationDate,
  });

  final String name;
  final DateTime? creationDate;
}

/// Paginated `ListObjectsV2` result including continuation cursor.
class S3ListObjectsPage {
  const S3ListObjectsPage({
    required this.entries,
    this.nextContinuationToken,
    this.isTruncated = false,
  });

  final List<S3ObjectEntry> entries;
  final String? nextContinuationToken;
  final bool isTruncated;
}

/// Entry returned by S3 `ListObjectsV2` (either a folder prefix or an object).
class S3ObjectEntry {
  const S3ObjectEntry({
    required this.key,
    required this.name,
    required this.isPrefix,
    this.sizeBytes = 0,
    this.lastModified,
    this.etag,
  });

  final String key;
  final String name;
  final bool isPrefix;
  final int sizeBytes;
  final DateTime? lastModified;
  final String? etag;

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot == -1 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  bool get isTextEditable =>
      !isPrefix &&
      const {
        'yaml',
        'yml',
        'json',
        'txt',
        'md',
        'toml',
        'ini',
        'env',
        'log',
        'conf',
        'cfg',
        'xml',
        'csv',
        'sh',
        'py',
        'dart',
        'rs',
        'js',
        'ts',
        'html',
        'css',
        'sql',
      }.contains(extension);

  bool get isImage =>
      !isPrefix &&
      const {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'}.contains(extension);

  String get formattedSize {
    if (isPrefix) return 'prefix';
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Immutable domain model for an AI Agent / Assistant endpoint.
class AgentEndpoint {
  const AgentEndpoint({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.kind,
    this.model,
    this.apiKey,
    this.systemPrompt,
    this.executionMode = AgentExecutionMode.policy,
    this.toolCallingMode = ToolCallingMode.code,
    this.maxSteps = 0,
    this.enableLocalSshTools = true,
    this.enableLocalS3Tools = true,
    this.enableLocalMemoryTools = true,
    this.enabledMcpServerIds = const [],
    this.contextWindow,
    this.autoCompactEnabled = true,
    this.autoCompactThresholdPercent = 80,
    this.responseStyle = ResponseStyle.concise,
    this.compactionModel,
    this.extraHeaders = const {},
    this.providerOrder = const [],
    this.projectId,
    this.visionEndpointId,
    this.visionModel,
    this.enableVisualPreview = true,
    this.enableTools = true,
    required this.createdAt,
  });

  final String id;
  final String label;
  final String baseUrl;

  /// User-set model context window in tokens; null or 0 = automatic.
  final int? contextWindow;
  final bool autoCompactEnabled;
  final int autoCompactThresholdPercent;
  final ResponseStyle responseStyle;
  final String? compactionModel;
  final AgentBackendKind kind;
  final String? model;
  final String? apiKey;
  final String? systemPrompt;
  final AgentExecutionMode executionMode;
  final ToolCallingMode toolCallingMode;
  final int maxSteps;
  final bool enableLocalSshTools;
  final bool enableLocalS3Tools;
  final bool enableLocalMemoryTools;
  final List<String> enabledMcpServerIds;

  /// Extra HTTP headers sent verbatim on every request to this endpoint
  /// (e.g. `cf-aig-authorization` for an authenticated Cloudflare gateway,
  /// or `HTTP-Referer`/`X-Title` for OpenRouter).
  final Map<String, String> extraHeaders;

  /// OpenRouter provider routing order. When non-empty the request body
  /// carries `provider.order` with `allow_fallbacks: false`.
  final List<String> providerOrder;

  /// Id of the Cockpit project this assistant belongs to; null = no project.
  final String? projectId;

  /// Optional dedicated assistant used as an isolated Vision sub-agent to
  /// inspect WebView screenshots; null = reuse this assistant.
  final String? visionEndpointId;

  /// Optional vision-capable model ID override when inspecting WebView renders.
  final String? visionModel;

  /// Whether the `noklyr_preview_render` WebView visual QA tool is exposed.
  final bool enableVisualPreview;

  /// Master switch: `false` disables all tools for this assistant (pure chat).
  final bool enableTools;

  final DateTime createdAt;

  bool get usesFileDrivenMode =>
      toolCallingMode == ToolCallingMode.fileDriven &&
      (kind == AgentBackendKind.anthropic ||
          kind == AgentBackendKind.openAiCompatible);

  bool get usesCodeMode =>
      toolCallingMode == ToolCallingMode.code &&
      (kind == AgentBackendKind.anthropic ||
          kind == AgentBackendKind.openAiCompatible);

  AgentEndpoint copyWith({
    String? label,
    String? baseUrl,
    AgentBackendKind? kind,
    String? model,
    String? apiKey,
    String? systemPrompt,
    AgentExecutionMode? executionMode,
    ToolCallingMode? toolCallingMode,
    int? maxSteps,
    bool? enableLocalSshTools,
    bool? enableLocalS3Tools,
    bool? enableLocalMemoryTools,
    List<String>? enabledMcpServerIds,
    int? contextWindow,
    bool? autoCompactEnabled,
    int? autoCompactThresholdPercent,
    ResponseStyle? responseStyle,
    String? compactionModel,
    bool clearCompactionModel = false,
    Map<String, String>? extraHeaders,
    List<String>? providerOrder,
    String? projectId,
    bool clearProjectId = false,
    String? visionEndpointId,
    bool clearVisionEndpointId = false,
    String? visionModel,
    bool clearVisionModel = false,
    bool? enableVisualPreview,
    bool? enableTools,
  }) {
    return AgentEndpoint(
      contextWindow: contextWindow ?? this.contextWindow,
      autoCompactEnabled: autoCompactEnabled ?? this.autoCompactEnabled,
      autoCompactThresholdPercent:
          autoCompactThresholdPercent ?? this.autoCompactThresholdPercent,
      responseStyle: responseStyle ?? this.responseStyle,
      compactionModel: clearCompactionModel
          ? null
          : (compactionModel ?? this.compactionModel),
      id: id,
      label: label ?? this.label,
      baseUrl: baseUrl ?? this.baseUrl,
      kind: kind ?? this.kind,
      model: model ?? this.model,
      apiKey: apiKey ?? this.apiKey,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      executionMode: executionMode ?? this.executionMode,
      toolCallingMode: toolCallingMode ?? this.toolCallingMode,
      maxSteps: maxSteps ?? this.maxSteps,
      enableLocalSshTools: enableLocalSshTools ?? this.enableLocalSshTools,
      enableLocalS3Tools: enableLocalS3Tools ?? this.enableLocalS3Tools,
      enableLocalMemoryTools:
          enableLocalMemoryTools ?? this.enableLocalMemoryTools,
      enabledMcpServerIds: enabledMcpServerIds ?? this.enabledMcpServerIds,
      extraHeaders: extraHeaders ?? this.extraHeaders,
      providerOrder: providerOrder ?? this.providerOrder,
      projectId: clearProjectId ? null : (projectId ?? this.projectId),
      visionEndpointId: clearVisionEndpointId
          ? null
          : (visionEndpointId ?? this.visionEndpointId),
      visionModel: clearVisionModel
          ? null
          : (visionModel ?? this.visionModel),
      enableVisualPreview: enableVisualPreview ?? this.enableVisualPreview,
      enableTools: enableTools ?? this.enableTools,
      createdAt: createdAt,
    );
  }
}

/// Saved multi-turn conversation thread with token/cache accounting and deterministic tool snapshot.
class AgentConversation {
  const AgentConversation({
    required this.id,
    required this.endpointId,
    required this.title,
    this.toolSnapshotJson,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cacheReadTokens = 0,
    this.cacheCreationTokens = 0,
    this.contextPromptTokens = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String endpointId;
  final String title;

  /// Prompt size (incl. cache) of the last request = current context usage.
  /// The 4 other counters are cumulative BILLING totals; [inputTokens] is the
  /// uncached part only (cache reads/writes are counted separately).
  final int contextPromptTokens;
  final String? toolSnapshotJson;
  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheCreationTokens;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get cacheHitPercent {
    final totalInput = inputTokens + cacheReadTokens + cacheCreationTokens;
    if (totalInput <= 0) return 0;
    return ((cacheReadTokens / totalInput) * 100).round().clamp(0, 100);
  }

  AgentConversation copyWith({
    String? endpointId,
    String? title,
    String? toolSnapshotJson,
    int? inputTokens,
    int? outputTokens,
    int? cacheReadTokens,
    int? cacheCreationTokens,
    int? contextPromptTokens,
    DateTime? updatedAt,
  }) {
    return AgentConversation(
      contextPromptTokens: contextPromptTokens ?? this.contextPromptTokens,
      id: id,
      endpointId: endpointId ?? this.endpointId,
      title: title ?? this.title,
      toolSnapshotJson: toolSnapshotJson ?? this.toolSnapshotJson,
      inputTokens: inputTokens ?? this.inputTokens,
      outputTokens: outputTokens ?? this.outputTokens,
      cacheReadTokens: cacheReadTokens ?? this.cacheReadTokens,
      cacheCreationTokens: cacheCreationTokens ?? this.cacheCreationTokens,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// Immutable chat timeline entry (user prompt, streaming assistant reply,
/// structured tool call, or interactive approval request).
class AgentMessage {
  const AgentMessage({
    required this.id,
    required this.endpointId,
    required this.conversationId,
    required this.role,
    required this.content,
    this.toolCallId,
    this.toolName,
    this.toolTarget,
    this.toolInput,
    this.toolOutput,
    this.approvalId,
    this.approvalStatus,
    this.stepId,
    this.reasoningJson,
    required this.createdAt,
  });

  final String id;
  final String endpointId;
  final String conversationId;
  final AgentMessageRole role;

  /// Rows of one model response share a step id (null = legacy row).
  final String? stepId;

  /// Reasoning replayed with this step's tool calls: {"field","text"}.
  final String? reasoningJson;
  final String content;
  final String? toolCallId;
  final String? toolName;
  final String? toolTarget;
  final String? toolInput;
  final String? toolOutput;
  final String? approvalId;
  final ApprovalStatus? approvalStatus;
  final DateTime createdAt;

  AgentMessage copyWith({
    String? content,
    String? toolOutput,
    ApprovalStatus? approvalStatus,
    String? reasoningJson,
  }) {
    return AgentMessage(
      id: id,
      endpointId: endpointId,
      conversationId: conversationId,
      role: role,
      content: content ?? this.content,
      toolCallId: toolCallId,
      toolName: toolName,
      toolTarget: toolTarget,
      toolInput: toolInput,
      toolOutput: toolOutput ?? this.toolOutput,
      approvalId: approvalId,
      approvalStatus: approvalStatus ?? this.approvalStatus,
      stepId: stepId,
      reasoningJson: reasoningJson ?? this.reasoningJson,
      createdAt: createdAt,
    );
  }
}

/// OAuth 2.1 state of one external MCP server: the registered client, the
/// token endpoint it refreshes against, the RFC 8707 resource, and the tokens.
class McpOAuthCredentials {
  const McpOAuthCredentials({
    required this.clientId,
    this.clientSecret,
    required this.tokenEndpoint,
    required this.resource,
    this.scopes = const [],
    required this.accessToken,
    this.refreshToken,
    this.expiresAt,
    required this.connectedAt,
  });

  final String clientId;

  /// Null for the public client Noklyr registers (`token_endpoint_auth_method`
  /// `none`); some servers still issue a secret, which must be sent on refresh.
  final String? clientSecret;
  final String tokenEndpoint;
  final String resource;
  final List<String> scopes;
  final String accessToken;
  final String? refreshToken;

  /// Null when the server omitted `expires_in`.
  final DateTime? expiresAt;
  final DateTime connectedAt;

  bool get isExpired => expiresAt != null && !expiresAt!.isAfter(DateTime.now());

  /// True when a non-empty refresh token is available.
  bool get hasRefreshToken =>
      refreshToken != null && refreshToken!.trim().isNotEmpty;

  /// True when the token can be renewed silently without prompting the user.
  bool get canAutoRefresh =>
      hasRefreshToken && tokenEndpoint.trim().isNotEmpty;

  /// True when the token expires within [skew], i.e. it is not worth using.
  bool isExpiredWithSkew(Duration skew) =>
      expiresAt != null && !expiresAt!.isAfter(DateTime.now().add(skew));

  McpOAuthCredentials copyWith({
    String? clientId,
    String? clientSecret,
    String? tokenEndpoint,
    String? resource,
    List<String>? scopes,
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    DateTime? connectedAt,
  }) {
    return McpOAuthCredentials(
      clientId: clientId ?? this.clientId,
      clientSecret: clientSecret ?? this.clientSecret,
      tokenEndpoint: tokenEndpoint ?? this.tokenEndpoint,
      resource: resource ?? this.resource,
      scopes: scopes ?? this.scopes,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAt: expiresAt ?? this.expiresAt,
      connectedAt: connectedAt ?? this.connectedAt,
    );
  }
}

/// External Streamable HTTP MCP server configured directly inside Noklyr mobile.
class ExternalMcpServer {
  const ExternalMcpServer({
    required this.id,
    required this.label,
    required this.url,
    this.authHeader,
    this.defaultPolicy = ToolPolicy.confirm,
    this.cachedToolsJson = '[]',
    this.lastSyncedAt,
    required this.createdAt,
    this.enabled = true,
    this.oauth,
  });

  final String id;
  final String label;
  final String url;
  final String? authHeader;

  /// Global switch: enabled servers are exposed to every assistant.
  final bool enabled;
  final ToolPolicy defaultPolicy;
  final String cachedToolsJson;
  final DateTime? lastSyncedAt;
  final DateTime createdAt;

  /// OAuth 2.1 credentials; null for a server trusted by header or by network.
  final McpOAuthCredentials? oauth;

  bool get isOAuthConnected => oauth != null;

  ExternalMcpServer copyWith({
    String? label,
    String? url,
    String? authHeader,
    ToolPolicy? defaultPolicy,
    String? cachedToolsJson,
    DateTime? lastSyncedAt,
    bool? enabled,
    McpOAuthCredentials? oauth,
  }) {
    return ExternalMcpServer(
      enabled: enabled ?? this.enabled,
      id: id,
      label: label ?? this.label,
      url: url ?? this.url,
      authHeader: authHeader ?? this.authHeader,
      defaultPolicy: defaultPolicy ?? this.defaultPolicy,
      cachedToolsJson: cachedToolsJson ?? this.cachedToolsJson,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      createdAt: createdAt,
      oauth: oauth ?? this.oauth,
    );
  }
}

/// Persistent encrypted key-value memory entry for the personal mobile assistant.
class AgentMemoryEntry {
  const AgentMemoryEntry({
    required this.key,
    required this.value,
    required this.updatedAt,
  });

  final String key;
  final String value;
  final DateTime updatedAt;
}

/// Source of a tool exposed to the LLM by the Noklyr mobile harness.
enum HarnessToolSource {
  localVfs,
  localSsh,
  localS3,
  localMemory,
  localAutomation,
  localCockpit,
  localBusinessApi,
  localWeb,
  localDevice,
  dynamicScript,
  externalMcp,
}

/// Type of local background automation or reminder.
enum AutomationKind {
  reminder,
  sshCheck,
  agentPrompt;

  String get label => switch (this) {
    AutomationKind.reminder => 'REMINDER',
    AutomationKind.sshCheck => 'SSH LOOP',
    AutomationKind.agentPrompt => 'AGENT LOOP',
  };

  static AutomationKind fromName(String raw) => AutomationKind.values
      .firstWhere((v) => v.name == raw, orElse: () => AutomationKind.reminder);
}

/// Notification trigger rule for background checks.
enum NotifyCondition {
  always,
  onFailure;

  static NotifyCondition fromName(String raw) => NotifyCondition.values
      .firstWhere((v) => v.name == raw, orElse: () => NotifyCondition.always);
}

/// Persistent reminder or periodic background loop task stored in the encrypted Vault.
class AutomationTask {
  const AutomationTask({
    required this.id,
    required this.title,
    required this.kind,
    this.enabled = true,
    this.intervalMinutes,
    required this.nextRunAt,
    this.targetNodeId,
    this.targetEndpointId,
    required this.commandOrPrompt,
    this.notifyCondition = NotifyCondition.always,
    this.lastRunAt,
    this.lastStatus,
    required this.createdAt,
  });

  final String id;
  final String title;
  final AutomationKind kind;
  final bool enabled;
  final int? intervalMinutes;
  final DateTime nextRunAt;
  final String? targetNodeId;
  final String? targetEndpointId;
  final String commandOrPrompt;
  final NotifyCondition notifyCondition;
  final DateTime? lastRunAt;
  final String? lastStatus;
  final DateTime createdAt;

  bool get isRecurring => intervalMinutes != null && intervalMinutes! > 0;

  int get notificationId => id.hashCode & 0x7FFFFFFF;

  AutomationTask copyWith({
    String? title,
    bool? enabled,
    int? intervalMinutes,
    DateTime? nextRunAt,
    String? targetNodeId,
    String? targetEndpointId,
    String? commandOrPrompt,
    NotifyCondition? notifyCondition,
    DateTime? lastRunAt,
    String? lastStatus,
  }) {
    return AutomationTask(
      id: id,
      title: title ?? this.title,
      kind: kind,
      enabled: enabled ?? this.enabled,
      intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      nextRunAt: nextRunAt ?? this.nextRunAt,
      targetNodeId: targetNodeId ?? this.targetNodeId,
      targetEndpointId: targetEndpointId ?? this.targetEndpointId,
      commandOrPrompt: commandOrPrompt ?? this.commandOrPrompt,
      notifyCondition: notifyCondition ?? this.notifyCondition,
      lastRunAt: lastRunAt ?? this.lastRunAt,
      lastStatus: lastStatus ?? this.lastStatus,
      createdAt: createdAt,
    );
  }
}

/// Workspace / Business Project grouping related panels, infra, and APIs.
class NoklyrProject {
  const NoklyrProject({
    required this.id,
    required this.name,
    this.description,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String? description;
  final DateTime createdAt;
}

/// Supported native declarative panel types generated by the AI in Cockpit.
enum DashboardPanelKind {
  kpi,
  lineChart,
  barChart,
  table,
  statusList,
  keyValue,
  markdown,
  artifact;

  String get label => switch (this) {
    DashboardPanelKind.kpi => 'KPI',
    DashboardPanelKind.lineChart => 'COURBE',
    DashboardPanelKind.barChart => 'BARRES',
    DashboardPanelKind.table => 'TABLEAU',
    DashboardPanelKind.statusList => 'ÉTATS',
    DashboardPanelKind.keyValue => 'CHAMPS',
    DashboardPanelKind.markdown => 'TEXTE',
    DashboardPanelKind.artifact => 'ARTIFACT',
  };

  /// Resolves a kind from its wire name. Case, spaces, `_` and `-` are
  /// ignored so `status_list`, `statuslist` and `status-list` all match.
  /// Unknown values fall back to [DashboardPanelKind.kpi] for backward
  /// compatibility with panels generated by older agent tools.
  static DashboardPanelKind fromName(String raw) {
    final key = raw.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return switch (key) {
      'kpi' || 'metric' => DashboardPanelKind.kpi,
      'linechart' || 'line' => DashboardPanelKind.lineChart,
      'barchart' || 'bar' => DashboardPanelKind.barChart,
      'table' || 'grid' => DashboardPanelKind.table,
      'statuslist' || 'status' || 'services' => DashboardPanelKind.statusList,
      'keyvalue' || 'kv' || 'fields' => DashboardPanelKind.keyValue,
      'markdown' || 'md' || 'text' => DashboardPanelKind.markdown,
      'artifact' || 'asset' || 'svg' || 'html' => DashboardPanelKind.artifact,
      _ => DashboardPanelKind.kpi,
    };
  }
}

/// Declarative dashboard panel persisted in the Vault and rendered natively in Cockpit.
class DashboardPanel {
  const DashboardPanel({
    required this.id,
    this.projectId,
    required this.title,
    this.subtitle,
    required this.kind,
    required this.payloadJson,
    this.dataSourceJson,
    required this.updatedAt,
    required this.createdAt,
  });

  final String id;
  final String? projectId;
  final String title;
  final String? subtitle;
  final DashboardPanelKind kind;

  /// Declarative JSON payload:
  /// - `kpi`: `{"value": "$4,820", "delta": "+14.2%", "note": "MRR"}`
  ///   (`value` falls back to the first scalar found in the payload,
  ///   `delta` to `change` / `variation`)
  /// - `lineChart` / `barChart`: `{"unit": "€", "points": [{"label": "Mon", "value": 120}, ...]}`
  ///   (`points` also accepts `[{"x": …, "y": …}]`, `[{"label": …, "count": …}]`
  ///   and a flat list of numbers)
  /// - `table`: `{"columns": ["Repo", "CI"], "rows": [["noklyr", "PASS"], ...]}`
  ///   (`rows` also accepts objects; columns then default to their keys)
  /// - `statusList`: `{"services": [{"name": "API", "status": "ok", "latency": "120 ms", "detail": "…"}]}`
  ///   (`status` ∈ `ok` / `degraded` / `down`, `items` accepted instead of `services`)
  /// - `keyValue`: `{"entries": [{"key": "Version", "value": "2.3.0"}]}` or a flat
  ///   object such as `{"Version": "2.3.0", "Env": "prod"}`
  /// - `markdown`: `{"markdown": "…"}` (`text` accepted; rendered as plain text)
  final String payloadJson;

  /// Optional live data source binding (API connector / URL / JSONPath).
  final String? dataSourceJson;
  final DateTime updatedAt;
  final DateTime createdAt;

  DashboardPanel copyWith({
    String? projectId,
    String? title,
    String? subtitle,
    DashboardPanelKind? kind,
    String? payloadJson,
    String? dataSourceJson,
    DateTime? updatedAt,
  }) {
    return DashboardPanel(
      id: id,
      projectId: projectId ?? this.projectId,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      kind: kind ?? this.kind,
      payloadJson: payloadJson ?? this.payloadJson,
      dataSourceJson: dataSourceJson ?? this.dataSourceJson,
      updatedAt: updatedAt ?? this.updatedAt,
      createdAt: createdAt,
    );
  }
}

/// Preset kind for encrypted Business / Dev API connectors stored in Vault.
enum ApiConnectorPreset {
  github,
  stripe,
  paypal,
  custom;

  String get label => switch (this) {
    ApiConnectorPreset.github => 'GitHub',
    ApiConnectorPreset.stripe => 'Stripe',
    ApiConnectorPreset.paypal => 'PayPal',
    ApiConnectorPreset.custom => 'Custom REST API',
  };

  String get defaultBaseUrl => switch (this) {
    ApiConnectorPreset.github => 'https://api.github.com',
    ApiConnectorPreset.stripe => 'https://api.stripe.com/v1',
    ApiConnectorPreset.paypal => 'https://api-m.paypal.com/v1',
    ApiConnectorPreset.custom => 'https://api.example.com',
  };

  static ApiConnectorPreset fromName(String raw) =>
      ApiConnectorPreset.values.firstWhere(
        (v) => v.name == raw,
        orElse: () => ApiConnectorPreset.custom,
      );
}

/// Encrypted Business / Dev REST API connector (GitHub, Stripe, PayPal, Custom).
class ApiConnector {
  const ApiConnector({
    required this.id,
    required this.label,
    required this.preset,
    required this.baseUrl,
    required this.secretToken,
    this.defaultPolicy = ToolPolicy.confirm,
    required this.createdAt,
  });

  final String id;
  final String label;
  final ApiConnectorPreset preset;
  final String baseUrl;
  final String secretToken;
  final ToolPolicy defaultPolicy;
  final DateTime createdAt;

  ApiConnector copyWith({
    String? label,
    String? baseUrl,
    String? secretToken,
    ToolPolicy? defaultPolicy,
  }) {
    return ApiConnector(
      id: id,
      label: label ?? this.label,
      preset: preset,
      baseUrl: baseUrl ?? this.baseUrl,
      secretToken: secretToken ?? this.secretToken,
      defaultPolicy: defaultPolicy ?? this.defaultPolicy,
      createdAt: createdAt,
    );
  }
}

/// Optional multimodal attachment (image or text file) attached to an Agent prompt.
class AgentAttachment {
  const AgentAttachment({
    required this.name,
    required this.mimeType,
    required this.base64Data,
    required this.isImage,
  });

  final String name;
  final String mimeType;
  final String base64Data;
  final bool isImage;
}

/// Canonical tool definition sent to Anthropic or OpenAI APIs (sorted deterministically).
class HarnessToolDefinition {
  const HarnessToolDefinition({
    required this.name,
    required this.description,
    required this.inputSchema,
    required this.source,
    this.mcpServerId,
    this.remoteToolName,
  });

  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;
  final HarnessToolSource source;
  final String? mcpServerId;
  final String? remoteToolName;

  Map<String, dynamic> toAnthropicJson({bool withCacheControl = false}) => {
    'name': name,
    'description': description,
    'input_schema': inputSchema,
    if (withCacheControl) 'cache_control': {'type': 'ephemeral'},
  };

  Map<String, dynamic> toOpenAiJson() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': inputSchema,
    },
  };
}

/// Immutable domain model for a paired `noklyr-mcp` companion node.
class McpPeer {
  const McpPeer({
    required this.id,
    required this.label,
    required this.endpoint,
    required this.serverPublicKeyB64,
    required this.publicKeyFingerprint,
    required this.devicePrivateKeyB64,
    this.lastSyncedAt,
    required this.createdAt,
  });

  final String id;
  final String label;
  final String endpoint;
  final String serverPublicKeyB64;
  final String publicKeyFingerprint;
  final String devicePrivateKeyB64;
  final DateTime? lastSyncedAt;
  final DateTime createdAt;

  McpPeer copyWith({String? label, DateTime? lastSyncedAt}) {
    return McpPeer(
      id: id,
      label: label ?? this.label,
      endpoint: endpoint,
      serverPublicKeyB64: serverPublicKeyB64,
      publicKeyFingerprint: publicKeyFingerprint,
      devicePrivateKeyB64: devicePrivateKeyB64,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      createdAt: createdAt,
    );
  }
}

/// Supported runtimes for `invoke_script` & persisted `DynamicTool` entries.
enum DynamicToolRuntime {
  js,
  python,
  sh,
  ssh;

  String get label => switch (this) {
    DynamicToolRuntime.js => 'JS',
    DynamicToolRuntime.python => 'PY',
    DynamicToolRuntime.sh => 'SH',
    DynamicToolRuntime.ssh => 'SSH',
  };

  static DynamicToolRuntime fromName(String raw) {
    final normalized = raw.trim().toLowerCase();
    if (normalized == 'py' || normalized == 'python') {
      return DynamicToolRuntime.python;
    }
    return DynamicToolRuntime.values.firstWhere(
      (v) => v.name.toLowerCase() == normalized,
      orElse: () => DynamicToolRuntime.js,
    );
  }
}

/// Dynamic tool created by the AI Agent or user and persisted in the Vault.
class DynamicTool {
  const DynamicTool({
    required this.id,
    required this.name,
    required this.description,
    required this.runtime,
    this.nodeId,
    required this.script,
    required this.inputSchemaJson,
    this.policy = ToolPolicy.confirm,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String description;
  final DynamicToolRuntime runtime;
  final String? nodeId;
  final String script;
  final String inputSchemaJson;
  final ToolPolicy policy;
  final DateTime createdAt;

  DynamicTool copyWith({
    String? name,
    String? description,
    DynamicToolRuntime? runtime,
    String? nodeId,
    String? script,
    String? inputSchemaJson,
    ToolPolicy? policy,
  }) {
    return DynamicTool(
      id: id,
      name: name ?? this.name,
      description: description ?? this.description,
      runtime: runtime ?? this.runtime,
      nodeId: nodeId ?? this.nodeId,
      script: script ?? this.script,
      inputSchemaJson: inputSchemaJson ?? this.inputSchemaJson,
      policy: policy ?? this.policy,
      createdAt: createdAt,
    );
  }
}

/// Saved geographic pin for the Mini-Map tool.
class MapPin {
  const MapPin({
    required this.id,
    required this.label,
    required this.lat,
    required this.lng,
    this.note,
    required this.createdAt,
  });

  final String id;
  final String label;
  final double lat;
  final double lng;
  final String? note;
  final DateTime createdAt;
}

/// Transport mode for computed and offline-saved Mini-Map routes.
enum MapRouteProfile {
  driving,
  walking,
  cycling;

  static MapRouteProfile fromName(String? raw) => MapRouteProfile.values.firstWhere(
    (v) => v.name == (raw ?? '').trim().toLowerCase(),
    orElse: () => MapRouteProfile.driving,
  );

  String get labelFr => switch (this) {
    MapRouteProfile.driving => 'Voiture',
    MapRouteProfile.walking => 'À pied',
    MapRouteProfile.cycling => 'Vélo',
  };

  String get osrmServerPath => switch (this) {
    MapRouteProfile.driving => 'routed-car/route/v1/driving',
    MapRouteProfile.walking => 'routed-foot/route/v1/walking',
    MapRouteProfile.cycling => 'routed-bike/route/v1/cycling',
  };
}

/// Geographic coordinate with an optional display label.
class MapPoint {
  const MapPoint({
    required this.lat,
    required this.lng,
    this.label,
  });

  final double lat;
  final double lng;
  final String? label;

  Map<String, dynamic> toJson() => {
    'lat': lat,
    'lng': lng,
    'label': ?label,
  };

  static MapPoint fromJson(Map<String, dynamic> json) => MapPoint(
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
    label: json['label'] as String?,
  );

  List<double> toPair() => [lat, lng];

  static MapPoint fromPair(List<dynamic> pair) => MapPoint(
    lat: (pair[0] as num).toDouble(),
    lng: (pair[1] as num).toDouble(),
  );
}

/// Turn-by-turn maneuver step along an [OfflineMapRoute].
class MapRouteStep {
  const MapRouteStep({
    required this.instruction,
    required this.roadName,
    required this.maneuverType,
    this.maneuverModifier,
    this.exitNumber,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.lat,
    required this.lng,
  });

  final String instruction;
  final String roadName;
  final String maneuverType;
  final String? maneuverModifier;
  final int? exitNumber;
  final double distanceMeters;
  final double durationSeconds;
  final double lat;
  final double lng;

  Map<String, dynamic> toJson() => {
    'instruction': instruction,
    'roadName': roadName,
    'maneuverType': maneuverType,
    'maneuverModifier': ?maneuverModifier,
    'exitNumber': ?exitNumber,
    'distanceMeters': distanceMeters,
    'durationSeconds': durationSeconds,
    'lat': lat,
    'lng': lng,
  };

  static MapRouteStep fromJson(Map<String, dynamic> json) => MapRouteStep(
    instruction: json['instruction']?.toString() ?? '',
    roadName: json['roadName']?.toString() ?? '',
    maneuverType: json['maneuverType']?.toString() ?? 'continue',
    maneuverModifier: json['maneuverModifier'] as String?,
    exitNumber: (json['exitNumber'] as num?)?.toInt(),
    distanceMeters: (json['distanceMeters'] as num?)?.toDouble() ?? 0.0,
    durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 0.0,
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
  );
}

/// Persisted route with geometry, turn-by-turn steps, and offline tile metadata.
class OfflineMapRoute {
  const OfflineMapRoute({
    required this.id,
    required this.name,
    required this.profile,
    required this.origin,
    required this.destination,
    this.waypoints = const [],
    required this.distanceMeters,
    required this.durationSeconds,
    required this.geometry,
    required this.steps,
    this.tileKeys = const [],
    this.tileBytes = 0,
    this.tileStatus = 'none',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final MapRouteProfile profile;
  final MapPoint origin;
  final MapPoint destination;
  final List<MapPoint> waypoints;
  final double distanceMeters;
  final double durationSeconds;
  final List<MapPoint> geometry;
  final List<MapRouteStep> steps;
  final List<String> tileKeys;
  final int tileBytes;
  final String tileStatus;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get tileCount => tileKeys.length;
  bool get isOfflineMapReady => tileStatus == 'ready' && tileKeys.isNotEmpty;

  ({double minLat, double maxLat, double minLng, double maxLng}) get bounds {
    final pts = geometry.isNotEmpty
        ? geometry
        : [origin, ...waypoints, destination];
    var minLat = pts.first.lat;
    var maxLat = pts.first.lat;
    var minLng = pts.first.lng;
    var maxLng = pts.first.lng;
    for (final pt in pts) {
      if (pt.lat < minLat) minLat = pt.lat;
      if (pt.lat > maxLat) maxLat = pt.lat;
      if (pt.lng < minLng) minLng = pt.lng;
      if (pt.lng > maxLng) maxLng = pt.lng;
    }
    return (
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
    );
  }

  OfflineMapRoute copyWith({
    String? id,
    String? name,
    MapRouteProfile? profile,
    MapPoint? origin,
    MapPoint? destination,
    List<MapPoint>? waypoints,
    double? distanceMeters,
    double? durationSeconds,
    List<MapPoint>? geometry,
    List<MapRouteStep>? steps,
    List<String>? tileKeys,
    int? tileBytes,
    String? tileStatus,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => OfflineMapRoute(
    id: id ?? this.id,
    name: name ?? this.name,
    profile: profile ?? this.profile,
    origin: origin ?? this.origin,
    destination: destination ?? this.destination,
    waypoints: waypoints ?? this.waypoints,
    distanceMeters: distanceMeters ?? this.distanceMeters,
    durationSeconds: durationSeconds ?? this.durationSeconds,
    geometry: geometry ?? this.geometry,
    steps: steps ?? this.steps,
    tileKeys: tileKeys ?? this.tileKeys,
    tileBytes: tileBytes ?? this.tileBytes,
    tileStatus: tileStatus ?? this.tileStatus,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// AI-generated or starter HTML5/Canvas/JS Mini-Game or interactive Mini-App.
class MiniGame {
  const MiniGame({
    required this.id,
    required this.title,
    required this.description,
    this.category = 'game',
    required this.htmlCode,
    this.highScore = 0,
    this.stateJson = '{}',
    this.configJson = '{}',
    this.createdBy = 'AI',
    required this.updatedAt,
    required this.createdAt,
  });

  final String id;
  final String title;
  final String description;
  final String category; // 'game' or 'app'
  final String htmlCode;
  final int highScore;
  final String stateJson;
  final String configJson;
  final String createdBy;
  final DateTime updatedAt;
  final DateTime createdAt;

  MiniGame copyWith({
    String? title,
    String? description,
    String? category,
    String? htmlCode,
    int? highScore,
    String? stateJson,
    String? configJson,
    String? createdBy,
    DateTime? updatedAt,
  }) {
    return MiniGame(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      category: category ?? this.category,
      htmlCode: htmlCode ?? this.htmlCode,
      highScore: highScore ?? this.highScore,
      stateJson: stateJson ?? this.stateJson,
      configJson: configJson ?? this.configJson,
      createdBy: createdBy ?? this.createdBy,
      updatedAt: updatedAt ?? this.updatedAt,
      createdAt: createdAt,
    );
  }
}

/// Persisted match / save-slot instance for a [MiniGame] ("plusieurs parties").
class MiniGameMatch {
  const MiniGameMatch({
    required this.id,
    required this.gameId,
    required this.name,
    this.status = 'active',
    this.configJson = '{}',
    this.stateJson = '{}',
    this.summary = '',
    this.score = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String gameId;
  final String name;
  final String status; // 'active' | 'finished' | 'archived'
  final String configJson;
  final String stateJson;
  final String summary;
  final int score;
  final DateTime createdAt;
  final DateTime updatedAt;

  MiniGameMatch copyWith({
    String? name,
    String? status,
    String? configJson,
    String? stateJson,
    String? summary,
    int? score,
    DateTime? updatedAt,
  }) {
    return MiniGameMatch(
      id: id,
      gameId: gameId,
      name: name ?? this.name,
      status: status ?? this.status,
      configJson: configJson ?? this.configJson,
      stateJson: stateJson ?? this.stateJson,
      summary: summary ?? this.summary,
      score: score ?? this.score,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Decoded payload exposed to `window.NoklyrGame.matches` and `NOKLYR_ACTIVE_MATCH`.
  Map<String, dynamic> toBridgeMap({bool includeState = true}) => {
    'id': id,
    'gameId': gameId,
    'name': name,
    'status': status,
    'config': _decodeObjectJson(configJson),
    if (includeState) 'state': _decodeObjectJson(stateJson),
    'summary': summary,
    'score': score,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  static Map<String, dynamic> _decodeObjectJson(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const <String, dynamic>{};
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return const <String, dynamic>{};
  }
}

/// Scope determining where an [AppArtifact] lives and who owns its lifecycle.
enum ArtifactScope {
  global,
  game,
  project,
  conversation;

  String get label => switch (this) {
    ArtifactScope.global => 'Global',
    ArtifactScope.game => 'Mini-Jeu',
    ArtifactScope.project => 'Projet',
    ArtifactScope.conversation => 'Agent',
  };

  static ArtifactScope fromName(String? raw) {
    final key = (raw ?? '').trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return switch (key) {
      'game' || 'minigame' || 'minigames' => ArtifactScope.game,
      'project' || 'cockpit' => ArtifactScope.project,
      'conversation' || 'chat' || 'agent' => ArtifactScope.conversation,
      'global' || 'app' || 'shared' || '' => ArtifactScope.global,
      _ => ArtifactScope.global,
    };
  }
}

/// Reusable vault-persisted artifact (SVG, HTML, Markdown, JSON, CSS/JS, media)
/// usable globally across Noklyr or scoped to a Mini-Game, Project, or Chat.
class AppArtifact {
  const AppArtifact({
    required this.id,
    this.scope = ArtifactScope.global,
    this.scopeId = '',
    required this.name,
    this.title = '',
    this.description = '',
    required this.mimeType,
    required this.content,
    this.isBase64 = false,
    this.storagePath,
    this.sizeBytes = 0,
    this.sha256 = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final ArtifactScope scope;
  final String scopeId;
  final String name;
  final String title;
  final String description;
  final String mimeType;
  final String content;
  final bool isBase64;
  final String? storagePath;
  final int sizeBytes;
  final String sha256;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isGlobal => scope == ArtifactScope.global;
  bool get isFileBacked => storagePath != null && storagePath!.trim().isNotEmpty;
  String get gameId => scope == ArtifactScope.game ? scopeId : '';
  String get displayTitle => title.trim().isNotEmpty ? title.trim() : name;
  String get refUri => isGlobal ? 'artifact:@global/$name' : 'artifact:$name';
  bool get isSvg => mimeType == 'image/svg+xml';
  bool get isHtml => mimeType == 'text/html';
  bool get isMarkdown => mimeType == 'text/markdown';
  bool get isJson => mimeType == 'application/json';
  bool get isRasterImage => isBase64 && mimeType.startsWith('image/') && !isSvg;

  static final RegExp _validNameRe = RegExp(r'^[a-zA-Z0-9._/\-]+$');

  static String normalizeScopeId(ArtifactScope scope, String? scopeId) =>
      scope == ArtifactScope.global ? '' : (scopeId?.trim() ?? '');

  static String normalizeName(String raw) {
    var clean = raw.trim().replaceAll('\\', '/');
    while (clean.startsWith('./')) {
      clean = clean.substring(2);
    }
    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    if (clean.isEmpty || clean.length > 120 || !_validNameRe.hasMatch(clean)) {
      throw const FormatException(
        'Nom d\'artifact invalide (attendu ex. "sprites/hero.svg").',
      );
    }
    final segments = clean.split('/');
    for (final seg in segments) {
      if (seg.isEmpty || seg == '.' || seg == '..') {
        throw const FormatException(
          'Nom d\'artifact invalide : segment vide ou "."/".." interdit.',
        );
      }
    }
    return clean;
  }

  static String inferMimeType(String name) {
    final lower = name.trim().toLowerCase();
    if (lower.endsWith('.svg')) return 'image/svg+xml';
    if (lower.endsWith('.json')) return 'application/json';
    if (lower.endsWith('.css')) return 'text/css';
    if (lower.endsWith('.js') || lower.endsWith('.mjs')) {
      return 'application/javascript';
    }
    if (lower.endsWith('.html') || lower.endsWith('.htm')) return 'text/html';
    if (lower.endsWith('.md') || lower.endsWith('.markdown')) {
      return 'text/markdown';
    }
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.xml')) return 'application/xml';
    if (lower.endsWith('.yaml') || lower.endsWith('.yml')) return 'text/yaml';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.mp3')) return 'audio/mpeg';
    if (lower.endsWith('.wav')) return 'audio/wav';
    if (lower.endsWith('.ogg')) return 'audio/ogg';
    return 'text/plain';
  }

  static bool inferIsBase64(String mimeType) {
    final lower = mimeType.trim().toLowerCase();
    if (lower == 'image/svg+xml') return false;
    if (lower.startsWith('image/') ||
        lower.startsWith('audio/') ||
        lower.startsWith('font/')) {
      return true;
    }
    return lower == 'application/octet-stream';
  }

  Map<String, dynamic> toMetaMap() => {
    'id': id,
    'scope': scope.name,
    if (scopeId.isNotEmpty) 'scope_id': scopeId,
    'name': name,
    if (title.isNotEmpty) 'title': title,
    if (description.isNotEmpty) 'description': description,
    'mime_type': mimeType,
    'is_base64': isBase64,
    'storage_mode': isFileBacked
        ? 'file'
        : (isBase64 ? 'inline_base64' : 'inline_text'),
    'size_bytes': sizeBytes,
    'sha256': sha256,
    'ref': refUri,
    'updated_at': updatedAt.toIso8601String(),
  };
}
