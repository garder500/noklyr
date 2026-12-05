// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'noklyr_database.dart';

// ignore_for_file: type=lint
class $SshNodesTableTable extends SshNodesTable
    with TableInfo<$SshNodesTableTable, SshNodesTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SshNodesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hostMeta = const VerificationMeta('host');
  @override
  late final GeneratedColumn<String> host = GeneratedColumn<String>(
    'host',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _portMeta = const VerificationMeta('port');
  @override
  late final GeneratedColumn<int> port = GeneratedColumn<int>(
    'port',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(22),
  );
  static const VerificationMeta _usernameMeta = const VerificationMeta(
    'username',
  );
  @override
  late final GeneratedColumn<String> username = GeneratedColumn<String>(
    'username',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authKindMeta = const VerificationMeta(
    'authKind',
  );
  @override
  late final GeneratedColumn<String> authKind = GeneratedColumn<String>(
    'auth_kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sshKeyIdMeta = const VerificationMeta(
    'sshKeyId',
  );
  @override
  late final GeneratedColumn<String> sshKeyId = GeneratedColumn<String>(
    'ssh_key_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _passwordMeta = const VerificationMeta(
    'password',
  );
  @override
  late final GeneratedColumn<String> password = GeneratedColumn<String>(
    'password',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _tagsJsonMeta = const VerificationMeta(
    'tagsJson',
  );
  @override
  late final GeneratedColumn<String> tagsJson = GeneratedColumn<String>(
    'tags_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _hostKeyFingerprintMeta =
      const VerificationMeta('hostKeyFingerprint');
  @override
  late final GeneratedColumn<String> hostKeyFingerprint =
      GeneratedColumn<String>(
        'host_key_fingerprint',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _shareWithMcpMeta = const VerificationMeta(
    'shareWithMcp',
  );
  @override
  late final GeneratedColumn<bool> shareWithMcp = GeneratedColumn<bool>(
    'share_with_mcp',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("share_with_mcp" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _mcpReadonlyPolicyMeta = const VerificationMeta(
    'mcpReadonlyPolicy',
  );
  @override
  late final GeneratedColumn<String> mcpReadonlyPolicy =
      GeneratedColumn<String>(
        'mcp_readonly_policy',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant('auto'),
      );
  static const VerificationMeta _mcpExecPolicyMeta = const VerificationMeta(
    'mcpExecPolicy',
  );
  @override
  late final GeneratedColumn<String> mcpExecPolicy = GeneratedColumn<String>(
    'mcp_exec_policy',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('confirm'),
  );
  static const VerificationMeta _accessModeMeta = const VerificationMeta(
    'accessMode',
  );
  @override
  late final GeneratedColumn<String> accessMode = GeneratedColumn<String>(
    'access_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('direct'),
  );
  static const VerificationMeta _jumpHostNodeIdMeta = const VerificationMeta(
    'jumpHostNodeId',
  );
  @override
  late final GeneratedColumn<String> jumpHostNodeId = GeneratedColumn<String>(
    'jump_host_node_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _tunnelRemotePortMeta = const VerificationMeta(
    'tunnelRemotePort',
  );
  @override
  late final GeneratedColumn<int> tunnelRemotePort = GeneratedColumn<int>(
    'tunnel_remote_port',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    label,
    host,
    port,
    username,
    authKind,
    sshKeyId,
    password,
    tagsJson,
    hostKeyFingerprint,
    shareWithMcp,
    mcpReadonlyPolicy,
    mcpExecPolicy,
    accessMode,
    jumpHostNodeId,
    tunnelRemotePort,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ssh_nodes_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<SshNodesTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('label')) {
      context.handle(
        _labelMeta,
        label.isAcceptableOrUnknown(data['label']!, _labelMeta),
      );
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('host')) {
      context.handle(
        _hostMeta,
        host.isAcceptableOrUnknown(data['host']!, _hostMeta),
      );
    } else if (isInserting) {
      context.missing(_hostMeta);
    }
    if (data.containsKey('port')) {
      context.handle(
        _portMeta,
        port.isAcceptableOrUnknown(data['port']!, _portMeta),
      );
    }
    if (data.containsKey('username')) {
      context.handle(
        _usernameMeta,
        username.isAcceptableOrUnknown(data['username']!, _usernameMeta),
      );
    } else if (isInserting) {
      context.missing(_usernameMeta);
    }
    if (data.containsKey('auth_kind')) {
      context.handle(
        _authKindMeta,
        authKind.isAcceptableOrUnknown(data['auth_kind']!, _authKindMeta),
      );
    } else if (isInserting) {
      context.missing(_authKindMeta);
    }
    if (data.containsKey('ssh_key_id')) {
      context.handle(
        _sshKeyIdMeta,
        sshKeyId.isAcceptableOrUnknown(data['ssh_key_id']!, _sshKeyIdMeta),
      );
    }
    if (data.containsKey('password')) {
      context.handle(
        _passwordMeta,
        password.isAcceptableOrUnknown(data['password']!, _passwordMeta),
      );
    }
    if (data.containsKey('tags_json')) {
      context.handle(
        _tagsJsonMeta,
        tagsJson.isAcceptableOrUnknown(data['tags_json']!, _tagsJsonMeta),
      );
    }
    if (data.containsKey('host_key_fingerprint')) {
      context.handle(
        _hostKeyFingerprintMeta,
        hostKeyFingerprint.isAcceptableOrUnknown(
          data['host_key_fingerprint']!,
          _hostKeyFingerprintMeta,
        ),
      );
    }
    if (data.containsKey('share_with_mcp')) {
      context.handle(
        _shareWithMcpMeta,
        shareWithMcp.isAcceptableOrUnknown(
          data['share_with_mcp']!,
          _shareWithMcpMeta,
        ),
      );
    }
    if (data.containsKey('mcp_readonly_policy')) {
      context.handle(
        _mcpReadonlyPolicyMeta,
        mcpReadonlyPolicy.isAcceptableOrUnknown(
          data['mcp_readonly_policy']!,
          _mcpReadonlyPolicyMeta,
        ),
      );
    }
    if (data.containsKey('mcp_exec_policy')) {
      context.handle(
        _mcpExecPolicyMeta,
        mcpExecPolicy.isAcceptableOrUnknown(
          data['mcp_exec_policy']!,
          _mcpExecPolicyMeta,
        ),
      );
    }
    if (data.containsKey('access_mode')) {
      context.handle(
        _accessModeMeta,
        accessMode.isAcceptableOrUnknown(data['access_mode']!, _accessModeMeta),
      );
    }
    if (data.containsKey('jump_host_node_id')) {
      context.handle(
        _jumpHostNodeIdMeta,
        jumpHostNodeId.isAcceptableOrUnknown(
          data['jump_host_node_id']!,
          _jumpHostNodeIdMeta,
        ),
      );
    }
    if (data.containsKey('tunnel_remote_port')) {
      context.handle(
        _tunnelRemotePortMeta,
        tunnelRemotePort.isAcceptableOrUnknown(
          data['tunnel_remote_port']!,
          _tunnelRemotePortMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SshNodesTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SshNodesTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      label: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}label'],
      )!,
      host: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}host'],
      )!,
      port: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}port'],
      )!,
      username: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}username'],
      )!,
      authKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}auth_kind'],
      )!,
      sshKeyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}ssh_key_id'],
      ),
      password: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}password'],
      ),
      tagsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tags_json'],
      )!,
      hostKeyFingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}host_key_fingerprint'],
      ),
      shareWithMcp: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}share_with_mcp'],
      )!,
      mcpReadonlyPolicy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mcp_readonly_policy'],
      )!,
      mcpExecPolicy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mcp_exec_policy'],
      )!,
      accessMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}access_mode'],
      )!,
      jumpHostNodeId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}jump_host_node_id'],
      ),
      tunnelRemotePort: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}tunnel_remote_port'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SshNodesTableTable createAlias(String alias) {
    return $SshNodesTableTable(attachedDatabase, alias);
  }
}

class SshNodesTableData extends DataClass
    implements Insertable<SshNodesTableData> {
  final String id;
  final String label;
  final String host;
  final int port;
  final String username;
  final String authKind;
  final String? sshKeyId;
  final String? password;
  final String tagsJson;
  final String? hostKeyFingerprint;
  final bool shareWithMcp;
  final String mcpReadonlyPolicy;
  final String mcpExecPolicy;
  final String accessMode;
  final String? jumpHostNodeId;
  final int? tunnelRemotePort;
  final DateTime createdAt;
  const SshNodesTableData({
    required this.id,
    required this.label,
    required this.host,
    required this.port,
    required this.username,
    required this.authKind,
    this.sshKeyId,
    this.password,
    required this.tagsJson,
    this.hostKeyFingerprint,
    required this.shareWithMcp,
    required this.mcpReadonlyPolicy,
    required this.mcpExecPolicy,
    required this.accessMode,
    this.jumpHostNodeId,
    this.tunnelRemotePort,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['label'] = Variable<String>(label);
    map['host'] = Variable<String>(host);
    map['port'] = Variable<int>(port);
    map['username'] = Variable<String>(username);
    map['auth_kind'] = Variable<String>(authKind);
    if (!nullToAbsent || sshKeyId != null) {
      map['ssh_key_id'] = Variable<String>(sshKeyId);
    }
    if (!nullToAbsent || password != null) {
      map['password'] = Variable<String>(password);
    }
    map['tags_json'] = Variable<String>(tagsJson);
    if (!nullToAbsent || hostKeyFingerprint != null) {
      map['host_key_fingerprint'] = Variable<String>(hostKeyFingerprint);
    }
    map['share_with_mcp'] = Variable<bool>(shareWithMcp);
    map['mcp_readonly_policy'] = Variable<String>(mcpReadonlyPolicy);
    map['mcp_exec_policy'] = Variable<String>(mcpExecPolicy);
    map['access_mode'] = Variable<String>(accessMode);
    if (!nullToAbsent || jumpHostNodeId != null) {
      map['jump_host_node_id'] = Variable<String>(jumpHostNodeId);
    }
    if (!nullToAbsent || tunnelRemotePort != null) {
      map['tunnel_remote_port'] = Variable<int>(tunnelRemotePort);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  SshNodesTableCompanion toCompanion(bool nullToAbsent) {
    return SshNodesTableCompanion(
      id: Value(id),
      label: Value(label),
      host: Value(host),
      port: Value(port),
      username: Value(username),
      authKind: Value(authKind),
      sshKeyId: sshKeyId == null && nullToAbsent
          ? const Value.absent()
          : Value(sshKeyId),
      password: password == null && nullToAbsent
          ? const Value.absent()
          : Value(password),
      tagsJson: Value(tagsJson),
      hostKeyFingerprint: hostKeyFingerprint == null && nullToAbsent
          ? const Value.absent()
          : Value(hostKeyFingerprint),
      shareWithMcp: Value(shareWithMcp),
      mcpReadonlyPolicy: Value(mcpReadonlyPolicy),
      mcpExecPolicy: Value(mcpExecPolicy),
      accessMode: Value(accessMode),
      jumpHostNodeId: jumpHostNodeId == null && nullToAbsent
          ? const Value.absent()
          : Value(jumpHostNodeId),
      tunnelRemotePort: tunnelRemotePort == null && nullToAbsent
          ? const Value.absent()
          : Value(tunnelRemotePort),
      createdAt: Value(createdAt),
    );
  }

  factory SshNodesTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SshNodesTableData(
      id: serializer.fromJson<String>(json['id']),
      label: serializer.fromJson<String>(json['label']),
      host: serializer.fromJson<String>(json['host']),
      port: serializer.fromJson<int>(json['port']),
      username: serializer.fromJson<String>(json['username']),
      authKind: serializer.fromJson<String>(json['authKind']),
      sshKeyId: serializer.fromJson<String?>(json['sshKeyId']),
      password: serializer.fromJson<String?>(json['password']),
      tagsJson: serializer.fromJson<String>(json['tagsJson']),
      hostKeyFingerprint: serializer.fromJson<String?>(
        json['hostKeyFingerprint'],
      ),
      shareWithMcp: serializer.fromJson<bool>(json['shareWithMcp']),
      mcpReadonlyPolicy: serializer.fromJson<String>(json['mcpReadonlyPolicy']),
      mcpExecPolicy: serializer.fromJson<String>(json['mcpExecPolicy']),
      accessMode: serializer.fromJson<String>(json['accessMode']),
      jumpHostNodeId: serializer.fromJson<String?>(json['jumpHostNodeId']),
      tunnelRemotePort: serializer.fromJson<int?>(json['tunnelRemotePort']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'label': serializer.toJson<String>(label),
      'host': serializer.toJson<String>(host),
      'port': serializer.toJson<int>(port),
      'username': serializer.toJson<String>(username),
      'authKind': serializer.toJson<String>(authKind),
      'sshKeyId': serializer.toJson<String?>(sshKeyId),
      'password': serializer.toJson<String?>(password),
      'tagsJson': serializer.toJson<String>(tagsJson),
      'hostKeyFingerprint': serializer.toJson<String?>(hostKeyFingerprint),
      'shareWithMcp': serializer.toJson<bool>(shareWithMcp),
      'mcpReadonlyPolicy': serializer.toJson<String>(mcpReadonlyPolicy),
      'mcpExecPolicy': serializer.toJson<String>(mcpExecPolicy),
      'accessMode': serializer.toJson<String>(accessMode),
      'jumpHostNodeId': serializer.toJson<String?>(jumpHostNodeId),
      'tunnelRemotePort': serializer.toJson<int?>(tunnelRemotePort),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  SshNodesTableData copyWith({
    String? id,
    String? label,
    String? host,
    int? port,
    String? username,
    String? authKind,
    Value<String?> sshKeyId = const Value.absent(),
    Value<String?> password = const Value.absent(),
    String? tagsJson,
    Value<String?> hostKeyFingerprint = const Value.absent(),
    bool? shareWithMcp,
    String? mcpReadonlyPolicy,
    String? mcpExecPolicy,
    String? accessMode,
    Value<String?> jumpHostNodeId = const Value.absent(),
    Value<int?> tunnelRemotePort = const Value.absent(),
    DateTime? createdAt,
  }) => SshNodesTableData(
    id: id ?? this.id,
    label: label ?? this.label,
    host: host ?? this.host,
    port: port ?? this.port,
    username: username ?? this.username,
    authKind: authKind ?? this.authKind,
    sshKeyId: sshKeyId.present ? sshKeyId.value : this.sshKeyId,
    password: password.present ? password.value : this.password,
    tagsJson: tagsJson ?? this.tagsJson,
    hostKeyFingerprint: hostKeyFingerprint.present
        ? hostKeyFingerprint.value
        : this.hostKeyFingerprint,
    shareWithMcp: shareWithMcp ?? this.shareWithMcp,
    mcpReadonlyPolicy: mcpReadonlyPolicy ?? this.mcpReadonlyPolicy,
    mcpExecPolicy: mcpExecPolicy ?? this.mcpExecPolicy,
    accessMode: accessMode ?? this.accessMode,
    jumpHostNodeId: jumpHostNodeId.present
        ? jumpHostNodeId.value
        : this.jumpHostNodeId,
    tunnelRemotePort: tunnelRemotePort.present
        ? tunnelRemotePort.value
        : this.tunnelRemotePort,
    createdAt: createdAt ?? this.createdAt,
  );
  SshNodesTableData copyWithCompanion(SshNodesTableCompanion data) {
    return SshNodesTableData(
      id: data.id.present ? data.id.value : this.id,
      label: data.label.present ? data.label.value : this.label,
      host: data.host.present ? data.host.value : this.host,
      port: data.port.present ? data.port.value : this.port,
      username: data.username.present ? data.username.value : this.username,
      authKind: data.authKind.present ? data.authKind.value : this.authKind,
      sshKeyId: data.sshKeyId.present ? data.sshKeyId.value : this.sshKeyId,
      password: data.password.present ? data.password.value : this.password,
      tagsJson: data.tagsJson.present ? data.tagsJson.value : this.tagsJson,
      hostKeyFingerprint: data.hostKeyFingerprint.present
          ? data.hostKeyFingerprint.value
          : this.hostKeyFingerprint,
      shareWithMcp: data.shareWithMcp.present
          ? data.shareWithMcp.value
          : this.shareWithMcp,
      mcpReadonlyPolicy: data.mcpReadonlyPolicy.present
          ? data.mcpReadonlyPolicy.value
          : this.mcpReadonlyPolicy,
      mcpExecPolicy: data.mcpExecPolicy.present
          ? data.mcpExecPolicy.value
          : this.mcpExecPolicy,
      accessMode: data.accessMode.present
          ? data.accessMode.value
          : this.accessMode,
      jumpHostNodeId: data.jumpHostNodeId.present
          ? data.jumpHostNodeId.value
          : this.jumpHostNodeId,
      tunnelRemotePort: data.tunnelRemotePort.present
          ? data.tunnelRemotePort.value
          : this.tunnelRemotePort,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SshNodesTableData(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('host: $host, ')
          ..write('port: $port, ')
          ..write('username: $username, ')
          ..write('authKind: $authKind, ')
          ..write('sshKeyId: $sshKeyId, ')
          ..write('password: $password, ')
          ..write('tagsJson: $tagsJson, ')
          ..write('hostKeyFingerprint: $hostKeyFingerprint, ')
          ..write('shareWithMcp: $shareWithMcp, ')
          ..write('mcpReadonlyPolicy: $mcpReadonlyPolicy, ')
          ..write('mcpExecPolicy: $mcpExecPolicy, ')
          ..write('accessMode: $accessMode, ')
          ..write('jumpHostNodeId: $jumpHostNodeId, ')
          ..write('tunnelRemotePort: $tunnelRemotePort, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    label,
    host,
    port,
    username,
    authKind,
    sshKeyId,
    password,
    tagsJson,
    hostKeyFingerprint,
    shareWithMcp,
    mcpReadonlyPolicy,
    mcpExecPolicy,
    accessMode,
    jumpHostNodeId,
    tunnelRemotePort,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SshNodesTableData &&
          other.id == this.id &&
          other.label == this.label &&
          other.host == this.host &&
          other.port == this.port &&
          other.username == this.username &&
          other.authKind == this.authKind &&
          other.sshKeyId == this.sshKeyId &&
          other.password == this.password &&
          other.tagsJson == this.tagsJson &&
          other.hostKeyFingerprint == this.hostKeyFingerprint &&
          other.shareWithMcp == this.shareWithMcp &&
          other.mcpReadonlyPolicy == this.mcpReadonlyPolicy &&
          other.mcpExecPolicy == this.mcpExecPolicy &&
          other.accessMode == this.accessMode &&
          other.jumpHostNodeId == this.jumpHostNodeId &&
          other.tunnelRemotePort == this.tunnelRemotePort &&
          other.createdAt == this.createdAt);
}

class SshNodesTableCompanion extends UpdateCompanion<SshNodesTableData> {
  final Value<String> id;
  final Value<String> label;
  final Value<String> host;
  final Value<int> port;
  final Value<String> username;
  final Value<String> authKind;
  final Value<String?> sshKeyId;
  final Value<String?> password;
  final Value<String> tagsJson;
  final Value<String?> hostKeyFingerprint;
  final Value<bool> shareWithMcp;
  final Value<String> mcpReadonlyPolicy;
  final Value<String> mcpExecPolicy;
  final Value<String> accessMode;
  final Value<String?> jumpHostNodeId;
  final Value<int?> tunnelRemotePort;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const SshNodesTableCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.host = const Value.absent(),
    this.port = const Value.absent(),
    this.username = const Value.absent(),
    this.authKind = const Value.absent(),
    this.sshKeyId = const Value.absent(),
    this.password = const Value.absent(),
    this.tagsJson = const Value.absent(),
    this.hostKeyFingerprint = const Value.absent(),
    this.shareWithMcp = const Value.absent(),
    this.mcpReadonlyPolicy = const Value.absent(),
    this.mcpExecPolicy = const Value.absent(),
    this.accessMode = const Value.absent(),
    this.jumpHostNodeId = const Value.absent(),
    this.tunnelRemotePort = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SshNodesTableCompanion.insert({
    required String id,
    required String label,
    required String host,
    this.port = const Value.absent(),
    required String username,
    required String authKind,
    this.sshKeyId = const Value.absent(),
    this.password = const Value.absent(),
    this.tagsJson = const Value.absent(),
    this.hostKeyFingerprint = const Value.absent(),
    this.shareWithMcp = const Value.absent(),
    this.mcpReadonlyPolicy = const Value.absent(),
    this.mcpExecPolicy = const Value.absent(),
    this.accessMode = const Value.absent(),
    this.jumpHostNodeId = const Value.absent(),
    this.tunnelRemotePort = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       label = Value(label),
       host = Value(host),
       username = Value(username),
       authKind = Value(authKind),
       createdAt = Value(createdAt);
  static Insertable<SshNodesTableData> custom({
    Expression<String>? id,
    Expression<String>? label,
    Expression<String>? host,
    Expression<int>? port,
    Expression<String>? username,
    Expression<String>? authKind,
    Expression<String>? sshKeyId,
    Expression<String>? password,
    Expression<String>? tagsJson,
    Expression<String>? hostKeyFingerprint,
    Expression<bool>? shareWithMcp,
    Expression<String>? mcpReadonlyPolicy,
    Expression<String>? mcpExecPolicy,
    Expression<String>? accessMode,
    Expression<String>? jumpHostNodeId,
    Expression<int>? tunnelRemotePort,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (label != null) 'label': label,
      if (host != null) 'host': host,
      if (port != null) 'port': port,
      if (username != null) 'username': username,
      if (authKind != null) 'auth_kind': authKind,
      if (sshKeyId != null) 'ssh_key_id': sshKeyId,
      if (password != null) 'password': password,
      if (tagsJson != null) 'tags_json': tagsJson,
      if (hostKeyFingerprint != null)
        'host_key_fingerprint': hostKeyFingerprint,
      if (shareWithMcp != null) 'share_with_mcp': shareWithMcp,
      if (mcpReadonlyPolicy != null) 'mcp_readonly_policy': mcpReadonlyPolicy,
      if (mcpExecPolicy != null) 'mcp_exec_policy': mcpExecPolicy,
      if (accessMode != null) 'access_mode': accessMode,
      if (jumpHostNodeId != null) 'jump_host_node_id': jumpHostNodeId,
      if (tunnelRemotePort != null) 'tunnel_remote_port': tunnelRemotePort,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SshNodesTableCompanion copyWith({
    Value<String>? id,
    Value<String>? label,
    Value<String>? host,
    Value<int>? port,
    Value<String>? username,
    Value<String>? authKind,
    Value<String?>? sshKeyId,
    Value<String?>? password,
    Value<String>? tagsJson,
    Value<String?>? hostKeyFingerprint,
    Value<bool>? shareWithMcp,
    Value<String>? mcpReadonlyPolicy,
    Value<String>? mcpExecPolicy,
    Value<String>? accessMode,
    Value<String?>? jumpHostNodeId,
    Value<int?>? tunnelRemotePort,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return SshNodesTableCompanion(
      id: id ?? this.id,
      label: label ?? this.label,
      host: host ?? this.host,
      port: port ?? this.port,
      username: username ?? this.username,
      authKind: authKind ?? this.authKind,
      sshKeyId: sshKeyId ?? this.sshKeyId,
      password: password ?? this.password,
      tagsJson: tagsJson ?? this.tagsJson,
      hostKeyFingerprint: hostKeyFingerprint ?? this.hostKeyFingerprint,
      shareWithMcp: shareWithMcp ?? this.shareWithMcp,
      mcpReadonlyPolicy: mcpReadonlyPolicy ?? this.mcpReadonlyPolicy,
      mcpExecPolicy: mcpExecPolicy ?? this.mcpExecPolicy,
      accessMode: accessMode ?? this.accessMode,
      jumpHostNodeId: jumpHostNodeId ?? this.jumpHostNodeId,
      tunnelRemotePort: tunnelRemotePort ?? this.tunnelRemotePort,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (host.present) {
      map['host'] = Variable<String>(host.value);
    }
    if (port.present) {
      map['port'] = Variable<int>(port.value);
    }
    if (username.present) {
      map['username'] = Variable<String>(username.value);
    }
    if (authKind.present) {
      map['auth_kind'] = Variable<String>(authKind.value);
    }
    if (sshKeyId.present) {
      map['ssh_key_id'] = Variable<String>(sshKeyId.value);
    }
    if (password.present) {
      map['password'] = Variable<String>(password.value);
    }
    if (tagsJson.present) {
      map['tags_json'] = Variable<String>(tagsJson.value);
    }
    if (hostKeyFingerprint.present) {
      map['host_key_fingerprint'] = Variable<String>(hostKeyFingerprint.value);
    }
    if (shareWithMcp.present) {
      map['share_with_mcp'] = Variable<bool>(shareWithMcp.value);
    }
    if (mcpReadonlyPolicy.present) {
      map['mcp_readonly_policy'] = Variable<String>(mcpReadonlyPolicy.value);
    }
    if (mcpExecPolicy.present) {
      map['mcp_exec_policy'] = Variable<String>(mcpExecPolicy.value);
    }
    if (accessMode.present) {
      map['access_mode'] = Variable<String>(accessMode.value);
    }
    if (jumpHostNodeId.present) {
      map['jump_host_node_id'] = Variable<String>(jumpHostNodeId.value);
    }
    if (tunnelRemotePort.present) {
      map['tunnel_remote_port'] = Variable<int>(tunnelRemotePort.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SshNodesTableCompanion(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('host: $host, ')
          ..write('port: $port, ')
          ..write('username: $username, ')
          ..write('authKind: $authKind, ')
          ..write('sshKeyId: $sshKeyId, ')
          ..write('password: $password, ')
          ..write('tagsJson: $tagsJson, ')
          ..write('hostKeyFingerprint: $hostKeyFingerprint, ')
          ..write('shareWithMcp: $shareWithMcp, ')
          ..write('mcpReadonlyPolicy: $mcpReadonlyPolicy, ')
          ..write('mcpExecPolicy: $mcpExecPolicy, ')
          ..write('accessMode: $accessMode, ')
          ..write('jumpHostNodeId: $jumpHostNodeId, ')
          ..write('tunnelRemotePort: $tunnelRemotePort, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SshKeysTableTable extends SshKeysTable
    with TableInfo<$SshKeysTableTable, SshKeysTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SshKeysTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _algorithmMeta = const VerificationMeta(
    'algorithm',
  );
  @override
  late final GeneratedColumn<String> algorithm = GeneratedColumn<String>(
    'algorithm',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _privateKeyPemMeta = const VerificationMeta(
    'privateKeyPem',
  );
  @override
  late final GeneratedColumn<String> privateKeyPem = GeneratedColumn<String>(
    'private_key_pem',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _publicKeyOpenSshMeta = const VerificationMeta(
    'publicKeyOpenSsh',
  );
  @override
  late final GeneratedColumn<String> publicKeyOpenSsh = GeneratedColumn<String>(
    'public_key_open_ssh',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fingerprintMeta = const VerificationMeta(
    'fingerprint',
  );
  @override
  late final GeneratedColumn<String> fingerprint = GeneratedColumn<String>(
    'fingerprint',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _passphraseMeta = const VerificationMeta(
    'passphrase',
  );
  @override
  late final GeneratedColumn<String> passphrase = GeneratedColumn<String>(
    'passphrase',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    label,
    algorithm,
    privateKeyPem,
    publicKeyOpenSsh,
    fingerprint,
    passphrase,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ssh_keys_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<SshKeysTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('label')) {
      context.handle(
        _labelMeta,
        label.isAcceptableOrUnknown(data['label']!, _labelMeta),
      );
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('algorithm')) {
      context.handle(
        _algorithmMeta,
        algorithm.isAcceptableOrUnknown(data['algorithm']!, _algorithmMeta),
      );
    } else if (isInserting) {
      context.missing(_algorithmMeta);
    }
    if (data.containsKey('private_key_pem')) {
      context.handle(
        _privateKeyPemMeta,
        privateKeyPem.isAcceptableOrUnknown(
          data['private_key_pem']!,
          _privateKeyPemMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_privateKeyPemMeta);
    }
    if (data.containsKey('public_key_open_ssh')) {
      context.handle(
        _publicKeyOpenSshMeta,
        publicKeyOpenSsh.isAcceptableOrUnknown(
          data['public_key_open_ssh']!,
          _publicKeyOpenSshMeta,
        ),
      );
    }
    if (data.containsKey('fingerprint')) {
      context.handle(
        _fingerprintMeta,
        fingerprint.isAcceptableOrUnknown(
          data['fingerprint']!,
          _fingerprintMeta,
        ),
      );
    }
    if (data.containsKey('passphrase')) {
      context.handle(
        _passphraseMeta,
        passphrase.isAcceptableOrUnknown(data['passphrase']!, _passphraseMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SshKeysTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SshKeysTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      label: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}label'],
      )!,
      algorithm: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}algorithm'],
      )!,
      privateKeyPem: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}private_key_pem'],
      )!,
      publicKeyOpenSsh: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}public_key_open_ssh'],
      ),
      fingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fingerprint'],
      ),
      passphrase: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}passphrase'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SshKeysTableTable createAlias(String alias) {
    return $SshKeysTableTable(attachedDatabase, alias);
  }
}

class SshKeysTableData extends DataClass
    implements Insertable<SshKeysTableData> {
  final String id;
  final String label;
  final String algorithm;
  final String privateKeyPem;
  final String? publicKeyOpenSsh;
  final String? fingerprint;
  final String? passphrase;
  final DateTime createdAt;
  const SshKeysTableData({
    required this.id,
    required this.label,
    required this.algorithm,
    required this.privateKeyPem,
    this.publicKeyOpenSsh,
    this.fingerprint,
    this.passphrase,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['label'] = Variable<String>(label);
    map['algorithm'] = Variable<String>(algorithm);
    map['private_key_pem'] = Variable<String>(privateKeyPem);
    if (!nullToAbsent || publicKeyOpenSsh != null) {
      map['public_key_open_ssh'] = Variable<String>(publicKeyOpenSsh);
    }
    if (!nullToAbsent || fingerprint != null) {
      map['fingerprint'] = Variable<String>(fingerprint);
    }
    if (!nullToAbsent || passphrase != null) {
      map['passphrase'] = Variable<String>(passphrase);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  SshKeysTableCompanion toCompanion(bool nullToAbsent) {
    return SshKeysTableCompanion(
      id: Value(id),
      label: Value(label),
      algorithm: Value(algorithm),
      privateKeyPem: Value(privateKeyPem),
      publicKeyOpenSsh: publicKeyOpenSsh == null && nullToAbsent
          ? const Value.absent()
          : Value(publicKeyOpenSsh),
      fingerprint: fingerprint == null && nullToAbsent
          ? const Value.absent()
          : Value(fingerprint),
      passphrase: passphrase == null && nullToAbsent
          ? const Value.absent()
          : Value(passphrase),
      createdAt: Value(createdAt),
    );
  }

  factory SshKeysTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SshKeysTableData(
      id: serializer.fromJson<String>(json['id']),
      label: serializer.fromJson<String>(json['label']),
      algorithm: serializer.fromJson<String>(json['algorithm']),
      privateKeyPem: serializer.fromJson<String>(json['privateKeyPem']),
      publicKeyOpenSsh: serializer.fromJson<String?>(json['publicKeyOpenSsh']),
      fingerprint: serializer.fromJson<String?>(json['fingerprint']),
      passphrase: serializer.fromJson<String?>(json['passphrase']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'label': serializer.toJson<String>(label),
      'algorithm': serializer.toJson<String>(algorithm),
      'privateKeyPem': serializer.toJson<String>(privateKeyPem),
      'publicKeyOpenSsh': serializer.toJson<String?>(publicKeyOpenSsh),
      'fingerprint': serializer.toJson<String?>(fingerprint),
      'passphrase': serializer.toJson<String?>(passphrase),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  SshKeysTableData copyWith({
    String? id,
    String? label,
    String? algorithm,
    String? privateKeyPem,
    Value<String?> publicKeyOpenSsh = const Value.absent(),
    Value<String?> fingerprint = const Value.absent(),
    Value<String?> passphrase = const Value.absent(),
    DateTime? createdAt,
  }) => SshKeysTableData(
    id: id ?? this.id,
    label: label ?? this.label,
    algorithm: algorithm ?? this.algorithm,
    privateKeyPem: privateKeyPem ?? this.privateKeyPem,
    publicKeyOpenSsh: publicKeyOpenSsh.present
        ? publicKeyOpenSsh.value
        : this.publicKeyOpenSsh,
    fingerprint: fingerprint.present ? fingerprint.value : this.fingerprint,
    passphrase: passphrase.present ? passphrase.value : this.passphrase,
    createdAt: createdAt ?? this.createdAt,
  );
  SshKeysTableData copyWithCompanion(SshKeysTableCompanion data) {
    return SshKeysTableData(
      id: data.id.present ? data.id.value : this.id,
      label: data.label.present ? data.label.value : this.label,
      algorithm: data.algorithm.present ? data.algorithm.value : this.algorithm,
      privateKeyPem: data.privateKeyPem.present
          ? data.privateKeyPem.value
          : this.privateKeyPem,
      publicKeyOpenSsh: data.publicKeyOpenSsh.present
          ? data.publicKeyOpenSsh.value
          : this.publicKeyOpenSsh,
      fingerprint: data.fingerprint.present
          ? data.fingerprint.value
          : this.fingerprint,
      passphrase: data.passphrase.present
          ? data.passphrase.value
          : this.passphrase,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SshKeysTableData(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('algorithm: $algorithm, ')
          ..write('privateKeyPem: $privateKeyPem, ')
          ..write('publicKeyOpenSsh: $publicKeyOpenSsh, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('passphrase: $passphrase, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    label,
    algorithm,
    privateKeyPem,
    publicKeyOpenSsh,
    fingerprint,
    passphrase,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SshKeysTableData &&
          other.id == this.id &&
          other.label == this.label &&
          other.algorithm == this.algorithm &&
          other.privateKeyPem == this.privateKeyPem &&
          other.publicKeyOpenSsh == this.publicKeyOpenSsh &&
          other.fingerprint == this.fingerprint &&
          other.passphrase == this.passphrase &&
          other.createdAt == this.createdAt);
}

class SshKeysTableCompanion extends UpdateCompanion<SshKeysTableData> {
  final Value<String> id;
  final Value<String> label;
  final Value<String> algorithm;
  final Value<String> privateKeyPem;
  final Value<String?> publicKeyOpenSsh;
  final Value<String?> fingerprint;
  final Value<String?> passphrase;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const SshKeysTableCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.algorithm = const Value.absent(),
    this.privateKeyPem = const Value.absent(),
    this.publicKeyOpenSsh = const Value.absent(),
    this.fingerprint = const Value.absent(),
    this.passphrase = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SshKeysTableCompanion.insert({
    required String id,
    required String label,
    required String algorithm,
    required String privateKeyPem,
    this.publicKeyOpenSsh = const Value.absent(),
    this.fingerprint = const Value.absent(),
    this.passphrase = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       label = Value(label),
       algorithm = Value(algorithm),
       privateKeyPem = Value(privateKeyPem),
       createdAt = Value(createdAt);
  static Insertable<SshKeysTableData> custom({
    Expression<String>? id,
    Expression<String>? label,
    Expression<String>? algorithm,
    Expression<String>? privateKeyPem,
    Expression<String>? publicKeyOpenSsh,
    Expression<String>? fingerprint,
    Expression<String>? passphrase,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (label != null) 'label': label,
      if (algorithm != null) 'algorithm': algorithm,
      if (privateKeyPem != null) 'private_key_pem': privateKeyPem,
      if (publicKeyOpenSsh != null) 'public_key_open_ssh': publicKeyOpenSsh,
      if (fingerprint != null) 'fingerprint': fingerprint,
      if (passphrase != null) 'passphrase': passphrase,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SshKeysTableCompanion copyWith({
    Value<String>? id,
    Value<String>? label,
    Value<String>? algorithm,
    Value<String>? privateKeyPem,
    Value<String?>? publicKeyOpenSsh,
    Value<String?>? fingerprint,
    Value<String?>? passphrase,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return SshKeysTableCompanion(
      id: id ?? this.id,
      label: label ?? this.label,
      algorithm: algorithm ?? this.algorithm,
      privateKeyPem: privateKeyPem ?? this.privateKeyPem,
      publicKeyOpenSsh: publicKeyOpenSsh ?? this.publicKeyOpenSsh,
      fingerprint: fingerprint ?? this.fingerprint,
      passphrase: passphrase ?? this.passphrase,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (algorithm.present) {
      map['algorithm'] = Variable<String>(algorithm.value);
    }
    if (privateKeyPem.present) {
      map['private_key_pem'] = Variable<String>(privateKeyPem.value);
    }
    if (publicKeyOpenSsh.present) {
      map['public_key_open_ssh'] = Variable<String>(publicKeyOpenSsh.value);
    }
    if (fingerprint.present) {
      map['fingerprint'] = Variable<String>(fingerprint.value);
    }
    if (passphrase.present) {
      map['passphrase'] = Variable<String>(passphrase.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SshKeysTableCompanion(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('algorithm: $algorithm, ')
          ..write('privateKeyPem: $privateKeyPem, ')
          ..write('publicKeyOpenSsh: $publicKeyOpenSsh, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('passphrase: $passphrase, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SshSnippetsTableTable extends SshSnippetsTable
    with TableInfo<$SshSnippetsTableTable, SshSnippetsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SshSnippetsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nodeIdMeta = const VerificationMeta('nodeId');
  @override
  late final GeneratedColumn<String> nodeId = GeneratedColumn<String>(
    'node_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _commandMeta = const VerificationMeta(
    'command',
  );
  @override
  late final GeneratedColumn<String> command = GeneratedColumn<String>(
    'command',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _confirmBeforeRunMeta = const VerificationMeta(
    'confirmBeforeRun',
  );
  @override
  late final GeneratedColumn<bool> confirmBeforeRun = GeneratedColumn<bool>(
    'confirm_before_run',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("confirm_before_run" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    nodeId,
    name,
    command,
    confirmBeforeRun,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'ssh_snippets_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<SshSnippetsTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('node_id')) {
      context.handle(
        _nodeIdMeta,
        nodeId.isAcceptableOrUnknown(data['node_id']!, _nodeIdMeta),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('command')) {
      context.handle(
        _commandMeta,
        command.isAcceptableOrUnknown(data['command']!, _commandMeta),
      );
    } else if (isInserting) {
      context.missing(_commandMeta);
    }
    if (data.containsKey('confirm_before_run')) {
      context.handle(
        _confirmBeforeRunMeta,
        confirmBeforeRun.isAcceptableOrUnknown(
          data['confirm_before_run']!,
          _confirmBeforeRunMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SshSnippetsTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SshSnippetsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      nodeId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}node_id'],
      ),
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      command: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}command'],
      )!,
      confirmBeforeRun: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}confirm_before_run'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SshSnippetsTableTable createAlias(String alias) {
    return $SshSnippetsTableTable(attachedDatabase, alias);
  }
}

class SshSnippetsTableData extends DataClass
    implements Insertable<SshSnippetsTableData> {
  final String id;
  final String? nodeId;
  final String name;
  final String command;
  final bool confirmBeforeRun;
  final DateTime createdAt;
  const SshSnippetsTableData({
    required this.id,
    this.nodeId,
    required this.name,
    required this.command,
    required this.confirmBeforeRun,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || nodeId != null) {
      map['node_id'] = Variable<String>(nodeId);
    }
    map['name'] = Variable<String>(name);
    map['command'] = Variable<String>(command);
    map['confirm_before_run'] = Variable<bool>(confirmBeforeRun);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  SshSnippetsTableCompanion toCompanion(bool nullToAbsent) {
    return SshSnippetsTableCompanion(
      id: Value(id),
      nodeId: nodeId == null && nullToAbsent
          ? const Value.absent()
          : Value(nodeId),
      name: Value(name),
      command: Value(command),
      confirmBeforeRun: Value(confirmBeforeRun),
      createdAt: Value(createdAt),
    );
  }

  factory SshSnippetsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SshSnippetsTableData(
      id: serializer.fromJson<String>(json['id']),
      nodeId: serializer.fromJson<String?>(json['nodeId']),
      name: serializer.fromJson<String>(json['name']),
      command: serializer.fromJson<String>(json['command']),
      confirmBeforeRun: serializer.fromJson<bool>(json['confirmBeforeRun']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'nodeId': serializer.toJson<String?>(nodeId),
      'name': serializer.toJson<String>(name),
      'command': serializer.toJson<String>(command),
      'confirmBeforeRun': serializer.toJson<bool>(confirmBeforeRun),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  SshSnippetsTableData copyWith({
    String? id,
    Value<String?> nodeId = const Value.absent(),
    String? name,
    String? command,
    bool? confirmBeforeRun,
    DateTime? createdAt,
  }) => SshSnippetsTableData(
    id: id ?? this.id,
    nodeId: nodeId.present ? nodeId.value : this.nodeId,
    name: name ?? this.name,
    command: command ?? this.command,
    confirmBeforeRun: confirmBeforeRun ?? this.confirmBeforeRun,
    createdAt: createdAt ?? this.createdAt,
  );
  SshSnippetsTableData copyWithCompanion(SshSnippetsTableCompanion data) {
    return SshSnippetsTableData(
      id: data.id.present ? data.id.value : this.id,
      nodeId: data.nodeId.present ? data.nodeId.value : this.nodeId,
      name: data.name.present ? data.name.value : this.name,
      command: data.command.present ? data.command.value : this.command,
      confirmBeforeRun: data.confirmBeforeRun.present
          ? data.confirmBeforeRun.value
          : this.confirmBeforeRun,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SshSnippetsTableData(')
          ..write('id: $id, ')
          ..write('nodeId: $nodeId, ')
          ..write('name: $name, ')
          ..write('command: $command, ')
          ..write('confirmBeforeRun: $confirmBeforeRun, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, nodeId, name, command, confirmBeforeRun, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SshSnippetsTableData &&
          other.id == this.id &&
          other.nodeId == this.nodeId &&
          other.name == this.name &&
          other.command == this.command &&
          other.confirmBeforeRun == this.confirmBeforeRun &&
          other.createdAt == this.createdAt);
}

class SshSnippetsTableCompanion extends UpdateCompanion<SshSnippetsTableData> {
  final Value<String> id;
  final Value<String?> nodeId;
  final Value<String> name;
  final Value<String> command;
  final Value<bool> confirmBeforeRun;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const SshSnippetsTableCompanion({
    this.id = const Value.absent(),
    this.nodeId = const Value.absent(),
    this.name = const Value.absent(),
    this.command = const Value.absent(),
    this.confirmBeforeRun = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SshSnippetsTableCompanion.insert({
    required String id,
    this.nodeId = const Value.absent(),
    required String name,
    required String command,
    this.confirmBeforeRun = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       command = Value(command),
       createdAt = Value(createdAt);
  static Insertable<SshSnippetsTableData> custom({
    Expression<String>? id,
    Expression<String>? nodeId,
    Expression<String>? name,
    Expression<String>? command,
    Expression<bool>? confirmBeforeRun,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (nodeId != null) 'node_id': nodeId,
      if (name != null) 'name': name,
      if (command != null) 'command': command,
      if (confirmBeforeRun != null) 'confirm_before_run': confirmBeforeRun,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SshSnippetsTableCompanion copyWith({
    Value<String>? id,
    Value<String?>? nodeId,
    Value<String>? name,
    Value<String>? command,
    Value<bool>? confirmBeforeRun,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return SshSnippetsTableCompanion(
      id: id ?? this.id,
      nodeId: nodeId ?? this.nodeId,
      name: name ?? this.name,
      command: command ?? this.command,
      confirmBeforeRun: confirmBeforeRun ?? this.confirmBeforeRun,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (nodeId.present) {
      map['node_id'] = Variable<String>(nodeId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (command.present) {
      map['command'] = Variable<String>(command.value);
    }
    if (confirmBeforeRun.present) {
      map['confirm_before_run'] = Variable<bool>(confirmBeforeRun.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SshSnippetsTableCompanion(')
          ..write('id: $id, ')
          ..write('nodeId: $nodeId, ')
          ..write('name: $name, ')
          ..write('command: $command, ')
          ..write('confirmBeforeRun: $confirmBeforeRun, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $S3ProfilesTableTable extends S3ProfilesTable
    with TableInfo<$S3ProfilesTableTable, S3ProfilesTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $S3ProfilesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _providerMeta = const VerificationMeta(
    'provider',
  );
  @override
  late final GeneratedColumn<String> provider = GeneratedColumn<String>(
    'provider',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('r2'),
  );
  static const VerificationMeta _endpointMeta = const VerificationMeta(
    'endpoint',
  );
  @override
  late final GeneratedColumn<String> endpoint = GeneratedColumn<String>(
    'endpoint',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _regionMeta = const VerificationMeta('region');
  @override
  late final GeneratedColumn<String> region = GeneratedColumn<String>(
    'region',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bucketMeta = const VerificationMeta('bucket');
  @override
  late final GeneratedColumn<String> bucket = GeneratedColumn<String>(
    'bucket',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _accessKeyIdMeta = const VerificationMeta(
    'accessKeyId',
  );
  @override
  late final GeneratedColumn<String> accessKeyId = GeneratedColumn<String>(
    'access_key_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _secretAccessKeyMeta = const VerificationMeta(
    'secretAccessKey',
  );
  @override
  late final GeneratedColumn<String> secretAccessKey = GeneratedColumn<String>(
    'secret_access_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pathStyleMeta = const VerificationMeta(
    'pathStyle',
  );
  @override
  late final GeneratedColumn<bool> pathStyle = GeneratedColumn<bool>(
    'path_style',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("path_style" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _shareWithMcpMeta = const VerificationMeta(
    'shareWithMcp',
  );
  @override
  late final GeneratedColumn<bool> shareWithMcp = GeneratedColumn<bool>(
    'share_with_mcp',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("share_with_mcp" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _mcpListPolicyMeta = const VerificationMeta(
    'mcpListPolicy',
  );
  @override
  late final GeneratedColumn<String> mcpListPolicy = GeneratedColumn<String>(
    'mcp_list_policy',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('auto'),
  );
  static const VerificationMeta _mcpGetPolicyMeta = const VerificationMeta(
    'mcpGetPolicy',
  );
  @override
  late final GeneratedColumn<String> mcpGetPolicy = GeneratedColumn<String>(
    'mcp_get_policy',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('auto'),
  );
  static const VerificationMeta _mcpPutPolicyMeta = const VerificationMeta(
    'mcpPutPolicy',
  );
  @override
  late final GeneratedColumn<String> mcpPutPolicy = GeneratedColumn<String>(
    'mcp_put_policy',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('confirm'),
  );
  static const VerificationMeta _mcpDeletePolicyMeta = const VerificationMeta(
    'mcpDeletePolicy',
  );
  @override
  late final GeneratedColumn<String> mcpDeletePolicy = GeneratedColumn<String>(
    'mcp_delete_policy',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('deny'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    label,
    provider,
    endpoint,
    region,
    bucket,
    accessKeyId,
    secretAccessKey,
    pathStyle,
    shareWithMcp,
    mcpListPolicy,
    mcpGetPolicy,
    mcpPutPolicy,
    mcpDeletePolicy,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 's3_profiles_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<S3ProfilesTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('label')) {
      context.handle(
        _labelMeta,
        label.isAcceptableOrUnknown(data['label']!, _labelMeta),
      );
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('provider')) {
      context.handle(
        _providerMeta,
        provider.isAcceptableOrUnknown(data['provider']!, _providerMeta),
      );
    }
    if (data.containsKey('endpoint')) {
      context.handle(
        _endpointMeta,
        endpoint.isAcceptableOrUnknown(data['endpoint']!, _endpointMeta),
      );
    } else if (isInserting) {
      context.missing(_endpointMeta);
    }
    if (data.containsKey('region')) {
      context.handle(
        _regionMeta,
        region.isAcceptableOrUnknown(data['region']!, _regionMeta),
      );
    } else if (isInserting) {
      context.missing(_regionMeta);
    }
    if (data.containsKey('bucket')) {
      context.handle(
        _bucketMeta,
        bucket.isAcceptableOrUnknown(data['bucket']!, _bucketMeta),
      );
    } else if (isInserting) {
      context.missing(_bucketMeta);
    }
    if (data.containsKey('access_key_id')) {
      context.handle(
        _accessKeyIdMeta,
        accessKeyId.isAcceptableOrUnknown(
          data['access_key_id']!,
          _accessKeyIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_accessKeyIdMeta);
    }
    if (data.containsKey('secret_access_key')) {
      context.handle(
        _secretAccessKeyMeta,
        secretAccessKey.isAcceptableOrUnknown(
          data['secret_access_key']!,
          _secretAccessKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_secretAccessKeyMeta);
    }
    if (data.containsKey('path_style')) {
      context.handle(
        _pathStyleMeta,
        pathStyle.isAcceptableOrUnknown(data['path_style']!, _pathStyleMeta),
      );
    }
    if (data.containsKey('share_with_mcp')) {
      context.handle(
        _shareWithMcpMeta,
        shareWithMcp.isAcceptableOrUnknown(
          data['share_with_mcp']!,
          _shareWithMcpMeta,
        ),
      );
    }
    if (data.containsKey('mcp_list_policy')) {
      context.handle(
        _mcpListPolicyMeta,
        mcpListPolicy.isAcceptableOrUnknown(
          data['mcp_list_policy']!,
          _mcpListPolicyMeta,
        ),
      );
    }
    if (data.containsKey('mcp_get_policy')) {
      context.handle(
        _mcpGetPolicyMeta,
        mcpGetPolicy.isAcceptableOrUnknown(
          data['mcp_get_policy']!,
          _mcpGetPolicyMeta,
        ),
      );
    }
    if (data.containsKey('mcp_put_policy')) {
      context.handle(
        _mcpPutPolicyMeta,
        mcpPutPolicy.isAcceptableOrUnknown(
          data['mcp_put_policy']!,
          _mcpPutPolicyMeta,
        ),
      );
    }
    if (data.containsKey('mcp_delete_policy')) {
      context.handle(
        _mcpDeletePolicyMeta,
        mcpDeletePolicy.isAcceptableOrUnknown(
          data['mcp_delete_policy']!,
          _mcpDeletePolicyMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  S3ProfilesTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return S3ProfilesTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      label: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}label'],
      )!,
      provider: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}provider'],
      )!,
      endpoint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}endpoint'],
      )!,
      region: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}region'],
      )!,
      bucket: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}bucket'],
      )!,
      accessKeyId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}access_key_id'],
      )!,
      secretAccessKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}secret_access_key'],
      )!,
      pathStyle: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}path_style'],
      )!,
      shareWithMcp: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}share_with_mcp'],
      )!,
      mcpListPolicy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mcp_list_policy'],
      )!,
      mcpGetPolicy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mcp_get_policy'],
      )!,
      mcpPutPolicy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mcp_put_policy'],
      )!,
      mcpDeletePolicy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mcp_delete_policy'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $S3ProfilesTableTable createAlias(String alias) {
    return $S3ProfilesTableTable(attachedDatabase, alias);
  }
}

class S3ProfilesTableData extends DataClass
    implements Insertable<S3ProfilesTableData> {
  final String id;
  final String label;
  final String provider;
  final String endpoint;
  final String region;
  final String bucket;
  final String accessKeyId;
  final String secretAccessKey;
  final bool pathStyle;
  final bool shareWithMcp;
  final String mcpListPolicy;
  final String mcpGetPolicy;
  final String mcpPutPolicy;
  final String mcpDeletePolicy;
  final DateTime createdAt;
  const S3ProfilesTableData({
    required this.id,
    required this.label,
    required this.provider,
    required this.endpoint,
    required this.region,
    required this.bucket,
    required this.accessKeyId,
    required this.secretAccessKey,
    required this.pathStyle,
    required this.shareWithMcp,
    required this.mcpListPolicy,
    required this.mcpGetPolicy,
    required this.mcpPutPolicy,
    required this.mcpDeletePolicy,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['label'] = Variable<String>(label);
    map['provider'] = Variable<String>(provider);
    map['endpoint'] = Variable<String>(endpoint);
    map['region'] = Variable<String>(region);
    map['bucket'] = Variable<String>(bucket);
    map['access_key_id'] = Variable<String>(accessKeyId);
    map['secret_access_key'] = Variable<String>(secretAccessKey);
    map['path_style'] = Variable<bool>(pathStyle);
    map['share_with_mcp'] = Variable<bool>(shareWithMcp);
    map['mcp_list_policy'] = Variable<String>(mcpListPolicy);
    map['mcp_get_policy'] = Variable<String>(mcpGetPolicy);
    map['mcp_put_policy'] = Variable<String>(mcpPutPolicy);
    map['mcp_delete_policy'] = Variable<String>(mcpDeletePolicy);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  S3ProfilesTableCompanion toCompanion(bool nullToAbsent) {
    return S3ProfilesTableCompanion(
      id: Value(id),
      label: Value(label),
      provider: Value(provider),
      endpoint: Value(endpoint),
      region: Value(region),
      bucket: Value(bucket),
      accessKeyId: Value(accessKeyId),
      secretAccessKey: Value(secretAccessKey),
      pathStyle: Value(pathStyle),
      shareWithMcp: Value(shareWithMcp),
      mcpListPolicy: Value(mcpListPolicy),
      mcpGetPolicy: Value(mcpGetPolicy),
      mcpPutPolicy: Value(mcpPutPolicy),
      mcpDeletePolicy: Value(mcpDeletePolicy),
      createdAt: Value(createdAt),
    );
  }

  factory S3ProfilesTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return S3ProfilesTableData(
      id: serializer.fromJson<String>(json['id']),
      label: serializer.fromJson<String>(json['label']),
      provider: serializer.fromJson<String>(json['provider']),
      endpoint: serializer.fromJson<String>(json['endpoint']),
      region: serializer.fromJson<String>(json['region']),
      bucket: serializer.fromJson<String>(json['bucket']),
      accessKeyId: serializer.fromJson<String>(json['accessKeyId']),
      secretAccessKey: serializer.fromJson<String>(json['secretAccessKey']),
      pathStyle: serializer.fromJson<bool>(json['pathStyle']),
      shareWithMcp: serializer.fromJson<bool>(json['shareWithMcp']),
      mcpListPolicy: serializer.fromJson<String>(json['mcpListPolicy']),
      mcpGetPolicy: serializer.fromJson<String>(json['mcpGetPolicy']),
      mcpPutPolicy: serializer.fromJson<String>(json['mcpPutPolicy']),
      mcpDeletePolicy: serializer.fromJson<String>(json['mcpDeletePolicy']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'label': serializer.toJson<String>(label),
      'provider': serializer.toJson<String>(provider),
      'endpoint': serializer.toJson<String>(endpoint),
      'region': serializer.toJson<String>(region),
      'bucket': serializer.toJson<String>(bucket),
      'accessKeyId': serializer.toJson<String>(accessKeyId),
      'secretAccessKey': serializer.toJson<String>(secretAccessKey),
      'pathStyle': serializer.toJson<bool>(pathStyle),
      'shareWithMcp': serializer.toJson<bool>(shareWithMcp),
      'mcpListPolicy': serializer.toJson<String>(mcpListPolicy),
      'mcpGetPolicy': serializer.toJson<String>(mcpGetPolicy),
      'mcpPutPolicy': serializer.toJson<String>(mcpPutPolicy),
      'mcpDeletePolicy': serializer.toJson<String>(mcpDeletePolicy),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  S3ProfilesTableData copyWith({
    String? id,
    String? label,
    String? provider,
    String? endpoint,
    String? region,
    String? bucket,
    String? accessKeyId,
    String? secretAccessKey,
    bool? pathStyle,
    bool? shareWithMcp,
    String? mcpListPolicy,
    String? mcpGetPolicy,
    String? mcpPutPolicy,
    String? mcpDeletePolicy,
    DateTime? createdAt,
  }) => S3ProfilesTableData(
    id: id ?? this.id,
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
    createdAt: createdAt ?? this.createdAt,
  );
  S3ProfilesTableData copyWithCompanion(S3ProfilesTableCompanion data) {
    return S3ProfilesTableData(
      id: data.id.present ? data.id.value : this.id,
      label: data.label.present ? data.label.value : this.label,
      provider: data.provider.present ? data.provider.value : this.provider,
      endpoint: data.endpoint.present ? data.endpoint.value : this.endpoint,
      region: data.region.present ? data.region.value : this.region,
      bucket: data.bucket.present ? data.bucket.value : this.bucket,
      accessKeyId: data.accessKeyId.present
          ? data.accessKeyId.value
          : this.accessKeyId,
      secretAccessKey: data.secretAccessKey.present
          ? data.secretAccessKey.value
          : this.secretAccessKey,
      pathStyle: data.pathStyle.present ? data.pathStyle.value : this.pathStyle,
      shareWithMcp: data.shareWithMcp.present
          ? data.shareWithMcp.value
          : this.shareWithMcp,
      mcpListPolicy: data.mcpListPolicy.present
          ? data.mcpListPolicy.value
          : this.mcpListPolicy,
      mcpGetPolicy: data.mcpGetPolicy.present
          ? data.mcpGetPolicy.value
          : this.mcpGetPolicy,
      mcpPutPolicy: data.mcpPutPolicy.present
          ? data.mcpPutPolicy.value
          : this.mcpPutPolicy,
      mcpDeletePolicy: data.mcpDeletePolicy.present
          ? data.mcpDeletePolicy.value
          : this.mcpDeletePolicy,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('S3ProfilesTableData(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('provider: $provider, ')
          ..write('endpoint: $endpoint, ')
          ..write('region: $region, ')
          ..write('bucket: $bucket, ')
          ..write('accessKeyId: $accessKeyId, ')
          ..write('secretAccessKey: $secretAccessKey, ')
          ..write('pathStyle: $pathStyle, ')
          ..write('shareWithMcp: $shareWithMcp, ')
          ..write('mcpListPolicy: $mcpListPolicy, ')
          ..write('mcpGetPolicy: $mcpGetPolicy, ')
          ..write('mcpPutPolicy: $mcpPutPolicy, ')
          ..write('mcpDeletePolicy: $mcpDeletePolicy, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    label,
    provider,
    endpoint,
    region,
    bucket,
    accessKeyId,
    secretAccessKey,
    pathStyle,
    shareWithMcp,
    mcpListPolicy,
    mcpGetPolicy,
    mcpPutPolicy,
    mcpDeletePolicy,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is S3ProfilesTableData &&
          other.id == this.id &&
          other.label == this.label &&
          other.provider == this.provider &&
          other.endpoint == this.endpoint &&
          other.region == this.region &&
          other.bucket == this.bucket &&
          other.accessKeyId == this.accessKeyId &&
          other.secretAccessKey == this.secretAccessKey &&
          other.pathStyle == this.pathStyle &&
          other.shareWithMcp == this.shareWithMcp &&
          other.mcpListPolicy == this.mcpListPolicy &&
          other.mcpGetPolicy == this.mcpGetPolicy &&
          other.mcpPutPolicy == this.mcpPutPolicy &&
          other.mcpDeletePolicy == this.mcpDeletePolicy &&
          other.createdAt == this.createdAt);
}

class S3ProfilesTableCompanion extends UpdateCompanion<S3ProfilesTableData> {
  final Value<String> id;
  final Value<String> label;
  final Value<String> provider;
  final Value<String> endpoint;
  final Value<String> region;
  final Value<String> bucket;
  final Value<String> accessKeyId;
  final Value<String> secretAccessKey;
  final Value<bool> pathStyle;
  final Value<bool> shareWithMcp;
  final Value<String> mcpListPolicy;
  final Value<String> mcpGetPolicy;
  final Value<String> mcpPutPolicy;
  final Value<String> mcpDeletePolicy;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const S3ProfilesTableCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.provider = const Value.absent(),
    this.endpoint = const Value.absent(),
    this.region = const Value.absent(),
    this.bucket = const Value.absent(),
    this.accessKeyId = const Value.absent(),
    this.secretAccessKey = const Value.absent(),
    this.pathStyle = const Value.absent(),
    this.shareWithMcp = const Value.absent(),
    this.mcpListPolicy = const Value.absent(),
    this.mcpGetPolicy = const Value.absent(),
    this.mcpPutPolicy = const Value.absent(),
    this.mcpDeletePolicy = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  S3ProfilesTableCompanion.insert({
    required String id,
    required String label,
    this.provider = const Value.absent(),
    required String endpoint,
    required String region,
    required String bucket,
    required String accessKeyId,
    required String secretAccessKey,
    this.pathStyle = const Value.absent(),
    this.shareWithMcp = const Value.absent(),
    this.mcpListPolicy = const Value.absent(),
    this.mcpGetPolicy = const Value.absent(),
    this.mcpPutPolicy = const Value.absent(),
    this.mcpDeletePolicy = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       label = Value(label),
       endpoint = Value(endpoint),
       region = Value(region),
       bucket = Value(bucket),
       accessKeyId = Value(accessKeyId),
       secretAccessKey = Value(secretAccessKey),
       createdAt = Value(createdAt);
  static Insertable<S3ProfilesTableData> custom({
    Expression<String>? id,
    Expression<String>? label,
    Expression<String>? provider,
    Expression<String>? endpoint,
    Expression<String>? region,
    Expression<String>? bucket,
    Expression<String>? accessKeyId,
    Expression<String>? secretAccessKey,
    Expression<bool>? pathStyle,
    Expression<bool>? shareWithMcp,
    Expression<String>? mcpListPolicy,
    Expression<String>? mcpGetPolicy,
    Expression<String>? mcpPutPolicy,
    Expression<String>? mcpDeletePolicy,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (label != null) 'label': label,
      if (provider != null) 'provider': provider,
      if (endpoint != null) 'endpoint': endpoint,
      if (region != null) 'region': region,
      if (bucket != null) 'bucket': bucket,
      if (accessKeyId != null) 'access_key_id': accessKeyId,
      if (secretAccessKey != null) 'secret_access_key': secretAccessKey,
      if (pathStyle != null) 'path_style': pathStyle,
      if (shareWithMcp != null) 'share_with_mcp': shareWithMcp,
      if (mcpListPolicy != null) 'mcp_list_policy': mcpListPolicy,
      if (mcpGetPolicy != null) 'mcp_get_policy': mcpGetPolicy,
      if (mcpPutPolicy != null) 'mcp_put_policy': mcpPutPolicy,
      if (mcpDeletePolicy != null) 'mcp_delete_policy': mcpDeletePolicy,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  S3ProfilesTableCompanion copyWith({
    Value<String>? id,
    Value<String>? label,
    Value<String>? provider,
    Value<String>? endpoint,
    Value<String>? region,
    Value<String>? bucket,
    Value<String>? accessKeyId,
    Value<String>? secretAccessKey,
    Value<bool>? pathStyle,
    Value<bool>? shareWithMcp,
    Value<String>? mcpListPolicy,
    Value<String>? mcpGetPolicy,
    Value<String>? mcpPutPolicy,
    Value<String>? mcpDeletePolicy,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return S3ProfilesTableCompanion(
      id: id ?? this.id,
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
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (provider.present) {
      map['provider'] = Variable<String>(provider.value);
    }
    if (endpoint.present) {
      map['endpoint'] = Variable<String>(endpoint.value);
    }
    if (region.present) {
      map['region'] = Variable<String>(region.value);
    }
    if (bucket.present) {
      map['bucket'] = Variable<String>(bucket.value);
    }
    if (accessKeyId.present) {
      map['access_key_id'] = Variable<String>(accessKeyId.value);
    }
    if (secretAccessKey.present) {
      map['secret_access_key'] = Variable<String>(secretAccessKey.value);
    }
    if (pathStyle.present) {
      map['path_style'] = Variable<bool>(pathStyle.value);
    }
    if (shareWithMcp.present) {
      map['share_with_mcp'] = Variable<bool>(shareWithMcp.value);
    }
    if (mcpListPolicy.present) {
      map['mcp_list_policy'] = Variable<String>(mcpListPolicy.value);
    }
    if (mcpGetPolicy.present) {
      map['mcp_get_policy'] = Variable<String>(mcpGetPolicy.value);
    }
    if (mcpPutPolicy.present) {
      map['mcp_put_policy'] = Variable<String>(mcpPutPolicy.value);
    }
    if (mcpDeletePolicy.present) {
      map['mcp_delete_policy'] = Variable<String>(mcpDeletePolicy.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('S3ProfilesTableCompanion(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('provider: $provider, ')
          ..write('endpoint: $endpoint, ')
          ..write('region: $region, ')
          ..write('bucket: $bucket, ')
          ..write('accessKeyId: $accessKeyId, ')
          ..write('secretAccessKey: $secretAccessKey, ')
          ..write('pathStyle: $pathStyle, ')
          ..write('shareWithMcp: $shareWithMcp, ')
          ..write('mcpListPolicy: $mcpListPolicy, ')
          ..write('mcpGetPolicy: $mcpGetPolicy, ')
          ..write('mcpPutPolicy: $mcpPutPolicy, ')
          ..write('mcpDeletePolicy: $mcpDeletePolicy, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AgentEndpointsTableTable extends AgentEndpointsTable
    with TableInfo<$AgentEndpointsTableTable, AgentEndpointsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AgentEndpointsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _baseUrlMeta = const VerificationMeta(
    'baseUrl',
  );
  @override
  late final GeneratedColumn<String> baseUrl = GeneratedColumn<String>(
    'base_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelMeta = const VerificationMeta('model');
  @override
  late final GeneratedColumn<String> model = GeneratedColumn<String>(
    'model',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _apiKeyMeta = const VerificationMeta('apiKey');
  @override
  late final GeneratedColumn<String> apiKey = GeneratedColumn<String>(
    'api_key',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _systemPromptMeta = const VerificationMeta(
    'systemPrompt',
  );
  @override
  late final GeneratedColumn<String> systemPrompt = GeneratedColumn<String>(
    'system_prompt',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _executionModeMeta = const VerificationMeta(
    'executionMode',
  );
  @override
  late final GeneratedColumn<String> executionMode = GeneratedColumn<String>(
    'execution_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('policy'),
  );
  static const VerificationMeta _toolCallingModeMeta = const VerificationMeta(
    'toolCallingMode',
  );
  @override
  late final GeneratedColumn<String> toolCallingMode = GeneratedColumn<String>(
    'tool_calling_mode',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('code'),
  );
  static const VerificationMeta _maxStepsMeta = const VerificationMeta(
    'maxSteps',
  );
  @override
  late final GeneratedColumn<int> maxSteps = GeneratedColumn<int>(
    'max_steps',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _enableLocalSshToolsMeta =
      const VerificationMeta('enableLocalSshTools');
  @override
  late final GeneratedColumn<bool> enableLocalSshTools = GeneratedColumn<bool>(
    'enable_local_ssh_tools',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enable_local_ssh_tools" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _enableLocalS3ToolsMeta =
      const VerificationMeta('enableLocalS3Tools');
  @override
  late final GeneratedColumn<bool> enableLocalS3Tools = GeneratedColumn<bool>(
    'enable_local_s3_tools',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enable_local_s3_tools" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _enableLocalMemoryToolsMeta =
      const VerificationMeta('enableLocalMemoryTools');
  @override
  late final GeneratedColumn<bool> enableLocalMemoryTools =
      GeneratedColumn<bool>(
        'enable_local_memory_tools',
        aliasedName,
        false,
        type: DriftSqlType.bool,
        requiredDuringInsert: false,
        defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("enable_local_memory_tools" IN (0, 1))',
        ),
        defaultValue: const Constant(true),
      );
  static const VerificationMeta _enabledMcpServerIdsJsonMeta =
      const VerificationMeta('enabledMcpServerIdsJson');
  @override
  late final GeneratedColumn<String> enabledMcpServerIdsJson =
      GeneratedColumn<String>(
        'enabled_mcp_server_ids_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant('[]'),
      );
  static const VerificationMeta _contextWindowMeta = const VerificationMeta(
    'contextWindow',
  );
  @override
  late final GeneratedColumn<int> contextWindow = GeneratedColumn<int>(
    'context_window',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _autoCompactEnabledMeta =
      const VerificationMeta('autoCompactEnabled');
  @override
  late final GeneratedColumn<bool> autoCompactEnabled = GeneratedColumn<bool>(
    'auto_compact_enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("auto_compact_enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _autoCompactThresholdPercentMeta =
      const VerificationMeta('autoCompactThresholdPercent');
  @override
  late final GeneratedColumn<int> autoCompactThresholdPercent =
      GeneratedColumn<int>(
        'auto_compact_threshold_percent',
        aliasedName,
        false,
        type: DriftSqlType.int,
        requiredDuringInsert: false,
        defaultValue: const Constant(80),
      );
  static const VerificationMeta _responseStyleMeta = const VerificationMeta(
    'responseStyle',
  );
  @override
  late final GeneratedColumn<String> responseStyle = GeneratedColumn<String>(
    'response_style',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('concise'),
  );
  static const VerificationMeta _compactionModelMeta = const VerificationMeta(
    'compactionModel',
  );
  @override
  late final GeneratedColumn<String> compactionModel = GeneratedColumn<String>(
    'compaction_model',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _extraHeadersJsonMeta = const VerificationMeta(
    'extraHeadersJson',
  );
  @override
  late final GeneratedColumn<String> extraHeadersJson = GeneratedColumn<String>(
    'extra_headers_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _providerOrderJsonMeta = const VerificationMeta(
    'providerOrderJson',
  );
  @override
  late final GeneratedColumn<String> providerOrderJson =
      GeneratedColumn<String>(
        'provider_order_json',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
        defaultValue: const Constant('[]'),
      );
  static const VerificationMeta _projectIdMeta = const VerificationMeta(
    'projectId',
  );
  @override
  late final GeneratedColumn<String> projectId = GeneratedColumn<String>(
    'project_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    label,
    baseUrl,
    kind,
    model,
    apiKey,
    systemPrompt,
    executionMode,
    toolCallingMode,
    maxSteps,
    enableLocalSshTools,
    enableLocalS3Tools,
    enableLocalMemoryTools,
    enabledMcpServerIdsJson,
    contextWindow,
    autoCompactEnabled,
    autoCompactThresholdPercent,
    responseStyle,
    compactionModel,
    extraHeadersJson,
    providerOrderJson,
    projectId,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agent_endpoints_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgentEndpointsTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('label')) {
      context.handle(
        _labelMeta,
        label.isAcceptableOrUnknown(data['label']!, _labelMeta),
      );
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('base_url')) {
      context.handle(
        _baseUrlMeta,
        baseUrl.isAcceptableOrUnknown(data['base_url']!, _baseUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_baseUrlMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    }
    if (data.containsKey('api_key')) {
      context.handle(
        _apiKeyMeta,
        apiKey.isAcceptableOrUnknown(data['api_key']!, _apiKeyMeta),
      );
    }
    if (data.containsKey('system_prompt')) {
      context.handle(
        _systemPromptMeta,
        systemPrompt.isAcceptableOrUnknown(
          data['system_prompt']!,
          _systemPromptMeta,
        ),
      );
    }
    if (data.containsKey('execution_mode')) {
      context.handle(
        _executionModeMeta,
        executionMode.isAcceptableOrUnknown(
          data['execution_mode']!,
          _executionModeMeta,
        ),
      );
    }
    if (data.containsKey('tool_calling_mode')) {
      context.handle(
        _toolCallingModeMeta,
        toolCallingMode.isAcceptableOrUnknown(
          data['tool_calling_mode']!,
          _toolCallingModeMeta,
        ),
      );
    }
    if (data.containsKey('max_steps')) {
      context.handle(
        _maxStepsMeta,
        maxSteps.isAcceptableOrUnknown(data['max_steps']!, _maxStepsMeta),
      );
    }
    if (data.containsKey('enable_local_ssh_tools')) {
      context.handle(
        _enableLocalSshToolsMeta,
        enableLocalSshTools.isAcceptableOrUnknown(
          data['enable_local_ssh_tools']!,
          _enableLocalSshToolsMeta,
        ),
      );
    }
    if (data.containsKey('enable_local_s3_tools')) {
      context.handle(
        _enableLocalS3ToolsMeta,
        enableLocalS3Tools.isAcceptableOrUnknown(
          data['enable_local_s3_tools']!,
          _enableLocalS3ToolsMeta,
        ),
      );
    }
    if (data.containsKey('enable_local_memory_tools')) {
      context.handle(
        _enableLocalMemoryToolsMeta,
        enableLocalMemoryTools.isAcceptableOrUnknown(
          data['enable_local_memory_tools']!,
          _enableLocalMemoryToolsMeta,
        ),
      );
    }
    if (data.containsKey('enabled_mcp_server_ids_json')) {
      context.handle(
        _enabledMcpServerIdsJsonMeta,
        enabledMcpServerIdsJson.isAcceptableOrUnknown(
          data['enabled_mcp_server_ids_json']!,
          _enabledMcpServerIdsJsonMeta,
        ),
      );
    }
    if (data.containsKey('context_window')) {
      context.handle(
        _contextWindowMeta,
        contextWindow.isAcceptableOrUnknown(
          data['context_window']!,
          _contextWindowMeta,
        ),
      );
    }
    if (data.containsKey('auto_compact_enabled')) {
      context.handle(
        _autoCompactEnabledMeta,
        autoCompactEnabled.isAcceptableOrUnknown(
          data['auto_compact_enabled']!,
          _autoCompactEnabledMeta,
        ),
      );
    }
    if (data.containsKey('auto_compact_threshold_percent')) {
      context.handle(
        _autoCompactThresholdPercentMeta,
        autoCompactThresholdPercent.isAcceptableOrUnknown(
          data['auto_compact_threshold_percent']!,
          _autoCompactThresholdPercentMeta,
        ),
      );
    }
    if (data.containsKey('response_style')) {
      context.handle(
        _responseStyleMeta,
        responseStyle.isAcceptableOrUnknown(
          data['response_style']!,
          _responseStyleMeta,
        ),
      );
    }
    if (data.containsKey('compaction_model')) {
      context.handle(
        _compactionModelMeta,
        compactionModel.isAcceptableOrUnknown(
          data['compaction_model']!,
          _compactionModelMeta,
        ),
      );
    }
    if (data.containsKey('extra_headers_json')) {
      context.handle(
        _extraHeadersJsonMeta,
        extraHeadersJson.isAcceptableOrUnknown(
          data['extra_headers_json']!,
          _extraHeadersJsonMeta,
        ),
      );
    }
    if (data.containsKey('provider_order_json')) {
      context.handle(
        _providerOrderJsonMeta,
        providerOrderJson.isAcceptableOrUnknown(
          data['provider_order_json']!,
          _providerOrderJsonMeta,
        ),
      );
    }
    if (data.containsKey('project_id')) {
      context.handle(
        _projectIdMeta,
        projectId.isAcceptableOrUnknown(data['project_id']!, _projectIdMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgentEndpointsTableData map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgentEndpointsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      label: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}label'],
      )!,
      baseUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}base_url'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      ),
      apiKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}api_key'],
      ),
      systemPrompt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}system_prompt'],
      ),
      executionMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}execution_mode'],
      )!,
      toolCallingMode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tool_calling_mode'],
      )!,
      maxSteps: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}max_steps'],
      )!,
      enableLocalSshTools: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enable_local_ssh_tools'],
      )!,
      enableLocalS3Tools: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enable_local_s3_tools'],
      )!,
      enableLocalMemoryTools: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enable_local_memory_tools'],
      )!,
      enabledMcpServerIdsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}enabled_mcp_server_ids_json'],
      )!,
      contextWindow: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}context_window'],
      ),
      autoCompactEnabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}auto_compact_enabled'],
      )!,
      autoCompactThresholdPercent: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}auto_compact_threshold_percent'],
      )!,
      responseStyle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}response_style'],
      )!,
      compactionModel: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}compaction_model'],
      ),
      extraHeadersJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}extra_headers_json'],
      )!,
      providerOrderJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}provider_order_json'],
      )!,
      projectId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}project_id'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $AgentEndpointsTableTable createAlias(String alias) {
    return $AgentEndpointsTableTable(attachedDatabase, alias);
  }
}

class AgentEndpointsTableData extends DataClass
    implements Insertable<AgentEndpointsTableData> {
  final String id;
  final String label;
  final String baseUrl;
  final String kind;
  final String? model;
  final String? apiKey;
  final String? systemPrompt;
  final String executionMode;
  final String toolCallingMode;
  final int maxSteps;
  final bool enableLocalSshTools;
  final bool enableLocalS3Tools;
  final bool enableLocalMemoryTools;
  final String enabledMcpServerIdsJson;

  /// Model context window in tokens (null = auto from the known-models table).
  final int? contextWindow;
  final bool autoCompactEnabled;
  final int autoCompactThresholdPercent;
  final String responseStyle;
  final String? compactionModel;

  /// JSON object of extra HTTP headers (OpenRouter metadata, CF gateway auth).
  final String extraHeadersJson;

  /// JSON array of provider ids for OpenRouter request-body routing.
  final String providerOrderJson;

  /// Owning Cockpit project; null = assistant not attached to a project.
  final String? projectId;
  final DateTime createdAt;
  const AgentEndpointsTableData({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.kind,
    this.model,
    this.apiKey,
    this.systemPrompt,
    required this.executionMode,
    required this.toolCallingMode,
    required this.maxSteps,
    required this.enableLocalSshTools,
    required this.enableLocalS3Tools,
    required this.enableLocalMemoryTools,
    required this.enabledMcpServerIdsJson,
    this.contextWindow,
    required this.autoCompactEnabled,
    required this.autoCompactThresholdPercent,
    required this.responseStyle,
    this.compactionModel,
    required this.extraHeadersJson,
    required this.providerOrderJson,
    this.projectId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['label'] = Variable<String>(label);
    map['base_url'] = Variable<String>(baseUrl);
    map['kind'] = Variable<String>(kind);
    if (!nullToAbsent || model != null) {
      map['model'] = Variable<String>(model);
    }
    if (!nullToAbsent || apiKey != null) {
      map['api_key'] = Variable<String>(apiKey);
    }
    if (!nullToAbsent || systemPrompt != null) {
      map['system_prompt'] = Variable<String>(systemPrompt);
    }
    map['execution_mode'] = Variable<String>(executionMode);
    map['tool_calling_mode'] = Variable<String>(toolCallingMode);
    map['max_steps'] = Variable<int>(maxSteps);
    map['enable_local_ssh_tools'] = Variable<bool>(enableLocalSshTools);
    map['enable_local_s3_tools'] = Variable<bool>(enableLocalS3Tools);
    map['enable_local_memory_tools'] = Variable<bool>(enableLocalMemoryTools);
    map['enabled_mcp_server_ids_json'] = Variable<String>(
      enabledMcpServerIdsJson,
    );
    if (!nullToAbsent || contextWindow != null) {
      map['context_window'] = Variable<int>(contextWindow);
    }
    map['auto_compact_enabled'] = Variable<bool>(autoCompactEnabled);
    map['auto_compact_threshold_percent'] = Variable<int>(
      autoCompactThresholdPercent,
    );
    map['response_style'] = Variable<String>(responseStyle);
    if (!nullToAbsent || compactionModel != null) {
      map['compaction_model'] = Variable<String>(compactionModel);
    }
    map['extra_headers_json'] = Variable<String>(extraHeadersJson);
    map['provider_order_json'] = Variable<String>(providerOrderJson);
    if (!nullToAbsent || projectId != null) {
      map['project_id'] = Variable<String>(projectId);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  AgentEndpointsTableCompanion toCompanion(bool nullToAbsent) {
    return AgentEndpointsTableCompanion(
      id: Value(id),
      label: Value(label),
      baseUrl: Value(baseUrl),
      kind: Value(kind),
      model: model == null && nullToAbsent
          ? const Value.absent()
          : Value(model),
      apiKey: apiKey == null && nullToAbsent
          ? const Value.absent()
          : Value(apiKey),
      systemPrompt: systemPrompt == null && nullToAbsent
          ? const Value.absent()
          : Value(systemPrompt),
      executionMode: Value(executionMode),
      toolCallingMode: Value(toolCallingMode),
      maxSteps: Value(maxSteps),
      enableLocalSshTools: Value(enableLocalSshTools),
      enableLocalS3Tools: Value(enableLocalS3Tools),
      enableLocalMemoryTools: Value(enableLocalMemoryTools),
      enabledMcpServerIdsJson: Value(enabledMcpServerIdsJson),
      contextWindow: contextWindow == null && nullToAbsent
          ? const Value.absent()
          : Value(contextWindow),
      autoCompactEnabled: Value(autoCompactEnabled),
      autoCompactThresholdPercent: Value(autoCompactThresholdPercent),
      responseStyle: Value(responseStyle),
      compactionModel: compactionModel == null && nullToAbsent
          ? const Value.absent()
          : Value(compactionModel),
      extraHeadersJson: Value(extraHeadersJson),
      providerOrderJson: Value(providerOrderJson),
      projectId: projectId == null && nullToAbsent
          ? const Value.absent()
          : Value(projectId),
      createdAt: Value(createdAt),
    );
  }

  factory AgentEndpointsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgentEndpointsTableData(
      id: serializer.fromJson<String>(json['id']),
      label: serializer.fromJson<String>(json['label']),
      baseUrl: serializer.fromJson<String>(json['baseUrl']),
      kind: serializer.fromJson<String>(json['kind']),
      model: serializer.fromJson<String?>(json['model']),
      apiKey: serializer.fromJson<String?>(json['apiKey']),
      systemPrompt: serializer.fromJson<String?>(json['systemPrompt']),
      executionMode: serializer.fromJson<String>(json['executionMode']),
      toolCallingMode: serializer.fromJson<String>(json['toolCallingMode']),
      maxSteps: serializer.fromJson<int>(json['maxSteps']),
      enableLocalSshTools: serializer.fromJson<bool>(
        json['enableLocalSshTools'],
      ),
      enableLocalS3Tools: serializer.fromJson<bool>(json['enableLocalS3Tools']),
      enableLocalMemoryTools: serializer.fromJson<bool>(
        json['enableLocalMemoryTools'],
      ),
      enabledMcpServerIdsJson: serializer.fromJson<String>(
        json['enabledMcpServerIdsJson'],
      ),
      contextWindow: serializer.fromJson<int?>(json['contextWindow']),
      autoCompactEnabled: serializer.fromJson<bool>(json['autoCompactEnabled']),
      autoCompactThresholdPercent: serializer.fromJson<int>(
        json['autoCompactThresholdPercent'],
      ),
      responseStyle: serializer.fromJson<String>(json['responseStyle']),
      compactionModel: serializer.fromJson<String?>(json['compactionModel']),
      extraHeadersJson: serializer.fromJson<String>(json['extraHeadersJson']),
      providerOrderJson: serializer.fromJson<String>(json['providerOrderJson']),
      projectId: serializer.fromJson<String?>(json['projectId']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'label': serializer.toJson<String>(label),
      'baseUrl': serializer.toJson<String>(baseUrl),
      'kind': serializer.toJson<String>(kind),
      'model': serializer.toJson<String?>(model),
      'apiKey': serializer.toJson<String?>(apiKey),
      'systemPrompt': serializer.toJson<String?>(systemPrompt),
      'executionMode': serializer.toJson<String>(executionMode),
      'toolCallingMode': serializer.toJson<String>(toolCallingMode),
      'maxSteps': serializer.toJson<int>(maxSteps),
      'enableLocalSshTools': serializer.toJson<bool>(enableLocalSshTools),
      'enableLocalS3Tools': serializer.toJson<bool>(enableLocalS3Tools),
      'enableLocalMemoryTools': serializer.toJson<bool>(enableLocalMemoryTools),
      'enabledMcpServerIdsJson': serializer.toJson<String>(
        enabledMcpServerIdsJson,
      ),
      'contextWindow': serializer.toJson<int?>(contextWindow),
      'autoCompactEnabled': serializer.toJson<bool>(autoCompactEnabled),
      'autoCompactThresholdPercent': serializer.toJson<int>(
        autoCompactThresholdPercent,
      ),
      'responseStyle': serializer.toJson<String>(responseStyle),
      'compactionModel': serializer.toJson<String?>(compactionModel),
      'extraHeadersJson': serializer.toJson<String>(extraHeadersJson),
      'providerOrderJson': serializer.toJson<String>(providerOrderJson),
      'projectId': serializer.toJson<String?>(projectId),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  AgentEndpointsTableData copyWith({
    String? id,
    String? label,
    String? baseUrl,
    String? kind,
    Value<String?> model = const Value.absent(),
    Value<String?> apiKey = const Value.absent(),
    Value<String?> systemPrompt = const Value.absent(),
    String? executionMode,
    String? toolCallingMode,
    int? maxSteps,
    bool? enableLocalSshTools,
    bool? enableLocalS3Tools,
    bool? enableLocalMemoryTools,
    String? enabledMcpServerIdsJson,
    Value<int?> contextWindow = const Value.absent(),
    bool? autoCompactEnabled,
    int? autoCompactThresholdPercent,
    String? responseStyle,
    Value<String?> compactionModel = const Value.absent(),
    String? extraHeadersJson,
    String? providerOrderJson,
    Value<String?> projectId = const Value.absent(),
    DateTime? createdAt,
  }) => AgentEndpointsTableData(
    id: id ?? this.id,
    label: label ?? this.label,
    baseUrl: baseUrl ?? this.baseUrl,
    kind: kind ?? this.kind,
    model: model.present ? model.value : this.model,
    apiKey: apiKey.present ? apiKey.value : this.apiKey,
    systemPrompt: systemPrompt.present ? systemPrompt.value : this.systemPrompt,
    executionMode: executionMode ?? this.executionMode,
    toolCallingMode: toolCallingMode ?? this.toolCallingMode,
    maxSteps: maxSteps ?? this.maxSteps,
    enableLocalSshTools: enableLocalSshTools ?? this.enableLocalSshTools,
    enableLocalS3Tools: enableLocalS3Tools ?? this.enableLocalS3Tools,
    enableLocalMemoryTools:
        enableLocalMemoryTools ?? this.enableLocalMemoryTools,
    enabledMcpServerIdsJson:
        enabledMcpServerIdsJson ?? this.enabledMcpServerIdsJson,
    contextWindow: contextWindow.present
        ? contextWindow.value
        : this.contextWindow,
    autoCompactEnabled: autoCompactEnabled ?? this.autoCompactEnabled,
    autoCompactThresholdPercent:
        autoCompactThresholdPercent ?? this.autoCompactThresholdPercent,
    responseStyle: responseStyle ?? this.responseStyle,
    compactionModel: compactionModel.present
        ? compactionModel.value
        : this.compactionModel,
    extraHeadersJson: extraHeadersJson ?? this.extraHeadersJson,
    providerOrderJson: providerOrderJson ?? this.providerOrderJson,
    projectId: projectId.present ? projectId.value : this.projectId,
    createdAt: createdAt ?? this.createdAt,
  );
  AgentEndpointsTableData copyWithCompanion(AgentEndpointsTableCompanion data) {
    return AgentEndpointsTableData(
      id: data.id.present ? data.id.value : this.id,
      label: data.label.present ? data.label.value : this.label,
      baseUrl: data.baseUrl.present ? data.baseUrl.value : this.baseUrl,
      kind: data.kind.present ? data.kind.value : this.kind,
      model: data.model.present ? data.model.value : this.model,
      apiKey: data.apiKey.present ? data.apiKey.value : this.apiKey,
      systemPrompt: data.systemPrompt.present
          ? data.systemPrompt.value
          : this.systemPrompt,
      executionMode: data.executionMode.present
          ? data.executionMode.value
          : this.executionMode,
      toolCallingMode: data.toolCallingMode.present
          ? data.toolCallingMode.value
          : this.toolCallingMode,
      maxSteps: data.maxSteps.present ? data.maxSteps.value : this.maxSteps,
      enableLocalSshTools: data.enableLocalSshTools.present
          ? data.enableLocalSshTools.value
          : this.enableLocalSshTools,
      enableLocalS3Tools: data.enableLocalS3Tools.present
          ? data.enableLocalS3Tools.value
          : this.enableLocalS3Tools,
      enableLocalMemoryTools: data.enableLocalMemoryTools.present
          ? data.enableLocalMemoryTools.value
          : this.enableLocalMemoryTools,
      enabledMcpServerIdsJson: data.enabledMcpServerIdsJson.present
          ? data.enabledMcpServerIdsJson.value
          : this.enabledMcpServerIdsJson,
      contextWindow: data.contextWindow.present
          ? data.contextWindow.value
          : this.contextWindow,
      autoCompactEnabled: data.autoCompactEnabled.present
          ? data.autoCompactEnabled.value
          : this.autoCompactEnabled,
      autoCompactThresholdPercent: data.autoCompactThresholdPercent.present
          ? data.autoCompactThresholdPercent.value
          : this.autoCompactThresholdPercent,
      responseStyle: data.responseStyle.present
          ? data.responseStyle.value
          : this.responseStyle,
      compactionModel: data.compactionModel.present
          ? data.compactionModel.value
          : this.compactionModel,
      extraHeadersJson: data.extraHeadersJson.present
          ? data.extraHeadersJson.value
          : this.extraHeadersJson,
      providerOrderJson: data.providerOrderJson.present
          ? data.providerOrderJson.value
          : this.providerOrderJson,
      projectId: data.projectId.present ? data.projectId.value : this.projectId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgentEndpointsTableData(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('baseUrl: $baseUrl, ')
          ..write('kind: $kind, ')
          ..write('model: $model, ')
          ..write('apiKey: $apiKey, ')
          ..write('systemPrompt: $systemPrompt, ')
          ..write('executionMode: $executionMode, ')
          ..write('toolCallingMode: $toolCallingMode, ')
          ..write('maxSteps: $maxSteps, ')
          ..write('enableLocalSshTools: $enableLocalSshTools, ')
          ..write('enableLocalS3Tools: $enableLocalS3Tools, ')
          ..write('enableLocalMemoryTools: $enableLocalMemoryTools, ')
          ..write('enabledMcpServerIdsJson: $enabledMcpServerIdsJson, ')
          ..write('contextWindow: $contextWindow, ')
          ..write('autoCompactEnabled: $autoCompactEnabled, ')
          ..write('autoCompactThresholdPercent: $autoCompactThresholdPercent, ')
          ..write('responseStyle: $responseStyle, ')
          ..write('compactionModel: $compactionModel, ')
          ..write('extraHeadersJson: $extraHeadersJson, ')
          ..write('providerOrderJson: $providerOrderJson, ')
          ..write('projectId: $projectId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    label,
    baseUrl,
    kind,
    model,
    apiKey,
    systemPrompt,
    executionMode,
    toolCallingMode,
    maxSteps,
    enableLocalSshTools,
    enableLocalS3Tools,
    enableLocalMemoryTools,
    enabledMcpServerIdsJson,
    contextWindow,
    autoCompactEnabled,
    autoCompactThresholdPercent,
    responseStyle,
    compactionModel,
    extraHeadersJson,
    providerOrderJson,
    projectId,
    createdAt,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgentEndpointsTableData &&
          other.id == this.id &&
          other.label == this.label &&
          other.baseUrl == this.baseUrl &&
          other.kind == this.kind &&
          other.model == this.model &&
          other.apiKey == this.apiKey &&
          other.systemPrompt == this.systemPrompt &&
          other.executionMode == this.executionMode &&
          other.toolCallingMode == this.toolCallingMode &&
          other.maxSteps == this.maxSteps &&
          other.enableLocalSshTools == this.enableLocalSshTools &&
          other.enableLocalS3Tools == this.enableLocalS3Tools &&
          other.enableLocalMemoryTools == this.enableLocalMemoryTools &&
          other.enabledMcpServerIdsJson == this.enabledMcpServerIdsJson &&
          other.contextWindow == this.contextWindow &&
          other.autoCompactEnabled == this.autoCompactEnabled &&
          other.autoCompactThresholdPercent ==
              this.autoCompactThresholdPercent &&
          other.responseStyle == this.responseStyle &&
          other.compactionModel == this.compactionModel &&
          other.extraHeadersJson == this.extraHeadersJson &&
          other.providerOrderJson == this.providerOrderJson &&
          other.projectId == this.projectId &&
          other.createdAt == this.createdAt);
}

class AgentEndpointsTableCompanion
    extends UpdateCompanion<AgentEndpointsTableData> {
  final Value<String> id;
  final Value<String> label;
  final Value<String> baseUrl;
  final Value<String> kind;
  final Value<String?> model;
  final Value<String?> apiKey;
  final Value<String?> systemPrompt;
  final Value<String> executionMode;
  final Value<String> toolCallingMode;
  final Value<int> maxSteps;
  final Value<bool> enableLocalSshTools;
  final Value<bool> enableLocalS3Tools;
  final Value<bool> enableLocalMemoryTools;
  final Value<String> enabledMcpServerIdsJson;
  final Value<int?> contextWindow;
  final Value<bool> autoCompactEnabled;
  final Value<int> autoCompactThresholdPercent;
  final Value<String> responseStyle;
  final Value<String?> compactionModel;
  final Value<String> extraHeadersJson;
  final Value<String> providerOrderJson;
  final Value<String?> projectId;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const AgentEndpointsTableCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.baseUrl = const Value.absent(),
    this.kind = const Value.absent(),
    this.model = const Value.absent(),
    this.apiKey = const Value.absent(),
    this.systemPrompt = const Value.absent(),
    this.executionMode = const Value.absent(),
    this.toolCallingMode = const Value.absent(),
    this.maxSteps = const Value.absent(),
    this.enableLocalSshTools = const Value.absent(),
    this.enableLocalS3Tools = const Value.absent(),
    this.enableLocalMemoryTools = const Value.absent(),
    this.enabledMcpServerIdsJson = const Value.absent(),
    this.contextWindow = const Value.absent(),
    this.autoCompactEnabled = const Value.absent(),
    this.autoCompactThresholdPercent = const Value.absent(),
    this.responseStyle = const Value.absent(),
    this.compactionModel = const Value.absent(),
    this.extraHeadersJson = const Value.absent(),
    this.providerOrderJson = const Value.absent(),
    this.projectId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgentEndpointsTableCompanion.insert({
    required String id,
    required String label,
    required String baseUrl,
    required String kind,
    this.model = const Value.absent(),
    this.apiKey = const Value.absent(),
    this.systemPrompt = const Value.absent(),
    this.executionMode = const Value.absent(),
    this.toolCallingMode = const Value.absent(),
    this.maxSteps = const Value.absent(),
    this.enableLocalSshTools = const Value.absent(),
    this.enableLocalS3Tools = const Value.absent(),
    this.enableLocalMemoryTools = const Value.absent(),
    this.enabledMcpServerIdsJson = const Value.absent(),
    this.contextWindow = const Value.absent(),
    this.autoCompactEnabled = const Value.absent(),
    this.autoCompactThresholdPercent = const Value.absent(),
    this.responseStyle = const Value.absent(),
    this.compactionModel = const Value.absent(),
    this.extraHeadersJson = const Value.absent(),
    this.providerOrderJson = const Value.absent(),
    this.projectId = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       label = Value(label),
       baseUrl = Value(baseUrl),
       kind = Value(kind),
       createdAt = Value(createdAt);
  static Insertable<AgentEndpointsTableData> custom({
    Expression<String>? id,
    Expression<String>? label,
    Expression<String>? baseUrl,
    Expression<String>? kind,
    Expression<String>? model,
    Expression<String>? apiKey,
    Expression<String>? systemPrompt,
    Expression<String>? executionMode,
    Expression<String>? toolCallingMode,
    Expression<int>? maxSteps,
    Expression<bool>? enableLocalSshTools,
    Expression<bool>? enableLocalS3Tools,
    Expression<bool>? enableLocalMemoryTools,
    Expression<String>? enabledMcpServerIdsJson,
    Expression<int>? contextWindow,
    Expression<bool>? autoCompactEnabled,
    Expression<int>? autoCompactThresholdPercent,
    Expression<String>? responseStyle,
    Expression<String>? compactionModel,
    Expression<String>? extraHeadersJson,
    Expression<String>? providerOrderJson,
    Expression<String>? projectId,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (label != null) 'label': label,
      if (baseUrl != null) 'base_url': baseUrl,
      if (kind != null) 'kind': kind,
      if (model != null) 'model': model,
      if (apiKey != null) 'api_key': apiKey,
      if (systemPrompt != null) 'system_prompt': systemPrompt,
      if (executionMode != null) 'execution_mode': executionMode,
      if (toolCallingMode != null) 'tool_calling_mode': toolCallingMode,
      if (maxSteps != null) 'max_steps': maxSteps,
      if (enableLocalSshTools != null)
        'enable_local_ssh_tools': enableLocalSshTools,
      if (enableLocalS3Tools != null)
        'enable_local_s3_tools': enableLocalS3Tools,
      if (enableLocalMemoryTools != null)
        'enable_local_memory_tools': enableLocalMemoryTools,
      if (enabledMcpServerIdsJson != null)
        'enabled_mcp_server_ids_json': enabledMcpServerIdsJson,
      if (contextWindow != null) 'context_window': contextWindow,
      if (autoCompactEnabled != null)
        'auto_compact_enabled': autoCompactEnabled,
      if (autoCompactThresholdPercent != null)
        'auto_compact_threshold_percent': autoCompactThresholdPercent,
      if (responseStyle != null) 'response_style': responseStyle,
      if (compactionModel != null) 'compaction_model': compactionModel,
      if (extraHeadersJson != null) 'extra_headers_json': extraHeadersJson,
      if (providerOrderJson != null) 'provider_order_json': providerOrderJson,
      if (projectId != null) 'project_id': projectId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgentEndpointsTableCompanion copyWith({
    Value<String>? id,
    Value<String>? label,
    Value<String>? baseUrl,
    Value<String>? kind,
    Value<String?>? model,
    Value<String?>? apiKey,
    Value<String?>? systemPrompt,
    Value<String>? executionMode,
    Value<String>? toolCallingMode,
    Value<int>? maxSteps,
    Value<bool>? enableLocalSshTools,
    Value<bool>? enableLocalS3Tools,
    Value<bool>? enableLocalMemoryTools,
    Value<String>? enabledMcpServerIdsJson,
    Value<int?>? contextWindow,
    Value<bool>? autoCompactEnabled,
    Value<int>? autoCompactThresholdPercent,
    Value<String>? responseStyle,
    Value<String?>? compactionModel,
    Value<String>? extraHeadersJson,
    Value<String>? providerOrderJson,
    Value<String?>? projectId,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return AgentEndpointsTableCompanion(
      id: id ?? this.id,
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
      enabledMcpServerIdsJson:
          enabledMcpServerIdsJson ?? this.enabledMcpServerIdsJson,
      contextWindow: contextWindow ?? this.contextWindow,
      autoCompactEnabled: autoCompactEnabled ?? this.autoCompactEnabled,
      autoCompactThresholdPercent:
          autoCompactThresholdPercent ?? this.autoCompactThresholdPercent,
      responseStyle: responseStyle ?? this.responseStyle,
      compactionModel: compactionModel ?? this.compactionModel,
      extraHeadersJson: extraHeadersJson ?? this.extraHeadersJson,
      providerOrderJson: providerOrderJson ?? this.providerOrderJson,
      projectId: projectId ?? this.projectId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (baseUrl.present) {
      map['base_url'] = Variable<String>(baseUrl.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (apiKey.present) {
      map['api_key'] = Variable<String>(apiKey.value);
    }
    if (systemPrompt.present) {
      map['system_prompt'] = Variable<String>(systemPrompt.value);
    }
    if (executionMode.present) {
      map['execution_mode'] = Variable<String>(executionMode.value);
    }
    if (toolCallingMode.present) {
      map['tool_calling_mode'] = Variable<String>(toolCallingMode.value);
    }
    if (maxSteps.present) {
      map['max_steps'] = Variable<int>(maxSteps.value);
    }
    if (enableLocalSshTools.present) {
      map['enable_local_ssh_tools'] = Variable<bool>(enableLocalSshTools.value);
    }
    if (enableLocalS3Tools.present) {
      map['enable_local_s3_tools'] = Variable<bool>(enableLocalS3Tools.value);
    }
    if (enableLocalMemoryTools.present) {
      map['enable_local_memory_tools'] = Variable<bool>(
        enableLocalMemoryTools.value,
      );
    }
    if (enabledMcpServerIdsJson.present) {
      map['enabled_mcp_server_ids_json'] = Variable<String>(
        enabledMcpServerIdsJson.value,
      );
    }
    if (contextWindow.present) {
      map['context_window'] = Variable<int>(contextWindow.value);
    }
    if (autoCompactEnabled.present) {
      map['auto_compact_enabled'] = Variable<bool>(autoCompactEnabled.value);
    }
    if (autoCompactThresholdPercent.present) {
      map['auto_compact_threshold_percent'] = Variable<int>(
        autoCompactThresholdPercent.value,
      );
    }
    if (responseStyle.present) {
      map['response_style'] = Variable<String>(responseStyle.value);
    }
    if (compactionModel.present) {
      map['compaction_model'] = Variable<String>(compactionModel.value);
    }
    if (extraHeadersJson.present) {
      map['extra_headers_json'] = Variable<String>(extraHeadersJson.value);
    }
    if (providerOrderJson.present) {
      map['provider_order_json'] = Variable<String>(providerOrderJson.value);
    }
    if (projectId.present) {
      map['project_id'] = Variable<String>(projectId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgentEndpointsTableCompanion(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('baseUrl: $baseUrl, ')
          ..write('kind: $kind, ')
          ..write('model: $model, ')
          ..write('apiKey: $apiKey, ')
          ..write('systemPrompt: $systemPrompt, ')
          ..write('executionMode: $executionMode, ')
          ..write('toolCallingMode: $toolCallingMode, ')
          ..write('maxSteps: $maxSteps, ')
          ..write('enableLocalSshTools: $enableLocalSshTools, ')
          ..write('enableLocalS3Tools: $enableLocalS3Tools, ')
          ..write('enableLocalMemoryTools: $enableLocalMemoryTools, ')
          ..write('enabledMcpServerIdsJson: $enabledMcpServerIdsJson, ')
          ..write('contextWindow: $contextWindow, ')
          ..write('autoCompactEnabled: $autoCompactEnabled, ')
          ..write('autoCompactThresholdPercent: $autoCompactThresholdPercent, ')
          ..write('responseStyle: $responseStyle, ')
          ..write('compactionModel: $compactionModel, ')
          ..write('extraHeadersJson: $extraHeadersJson, ')
          ..write('providerOrderJson: $providerOrderJson, ')
          ..write('projectId: $projectId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AgentConversationsTableTable extends AgentConversationsTable
    with TableInfo<$AgentConversationsTableTable, AgentConversationsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AgentConversationsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endpointIdMeta = const VerificationMeta(
    'endpointId',
  );
  @override
  late final GeneratedColumn<String> endpointId = GeneratedColumn<String>(
    'endpoint_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _toolSnapshotJsonMeta = const VerificationMeta(
    'toolSnapshotJson',
  );
  @override
  late final GeneratedColumn<String> toolSnapshotJson = GeneratedColumn<String>(
    'tool_snapshot_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _inputTokensMeta = const VerificationMeta(
    'inputTokens',
  );
  @override
  late final GeneratedColumn<int> inputTokens = GeneratedColumn<int>(
    'input_tokens',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _outputTokensMeta = const VerificationMeta(
    'outputTokens',
  );
  @override
  late final GeneratedColumn<int> outputTokens = GeneratedColumn<int>(
    'output_tokens',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _cacheReadTokensMeta = const VerificationMeta(
    'cacheReadTokens',
  );
  @override
  late final GeneratedColumn<int> cacheReadTokens = GeneratedColumn<int>(
    'cache_read_tokens',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _cacheCreationTokensMeta =
      const VerificationMeta('cacheCreationTokens');
  @override
  late final GeneratedColumn<int> cacheCreationTokens = GeneratedColumn<int>(
    'cache_creation_tokens',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _contextPromptTokensMeta =
      const VerificationMeta('contextPromptTokens');
  @override
  late final GeneratedColumn<int> contextPromptTokens = GeneratedColumn<int>(
    'context_prompt_tokens',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    endpointId,
    title,
    toolSnapshotJson,
    inputTokens,
    outputTokens,
    cacheReadTokens,
    cacheCreationTokens,
    contextPromptTokens,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agent_conversations_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgentConversationsTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('endpoint_id')) {
      context.handle(
        _endpointIdMeta,
        endpointId.isAcceptableOrUnknown(data['endpoint_id']!, _endpointIdMeta),
      );
    } else if (isInserting) {
      context.missing(_endpointIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('tool_snapshot_json')) {
      context.handle(
        _toolSnapshotJsonMeta,
        toolSnapshotJson.isAcceptableOrUnknown(
          data['tool_snapshot_json']!,
          _toolSnapshotJsonMeta,
        ),
      );
    }
    if (data.containsKey('input_tokens')) {
      context.handle(
        _inputTokensMeta,
        inputTokens.isAcceptableOrUnknown(
          data['input_tokens']!,
          _inputTokensMeta,
        ),
      );
    }
    if (data.containsKey('output_tokens')) {
      context.handle(
        _outputTokensMeta,
        outputTokens.isAcceptableOrUnknown(
          data['output_tokens']!,
          _outputTokensMeta,
        ),
      );
    }
    if (data.containsKey('cache_read_tokens')) {
      context.handle(
        _cacheReadTokensMeta,
        cacheReadTokens.isAcceptableOrUnknown(
          data['cache_read_tokens']!,
          _cacheReadTokensMeta,
        ),
      );
    }
    if (data.containsKey('cache_creation_tokens')) {
      context.handle(
        _cacheCreationTokensMeta,
        cacheCreationTokens.isAcceptableOrUnknown(
          data['cache_creation_tokens']!,
          _cacheCreationTokensMeta,
        ),
      );
    }
    if (data.containsKey('context_prompt_tokens')) {
      context.handle(
        _contextPromptTokensMeta,
        contextPromptTokens.isAcceptableOrUnknown(
          data['context_prompt_tokens']!,
          _contextPromptTokensMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgentConversationsTableData map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgentConversationsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      endpointId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}endpoint_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      toolSnapshotJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tool_snapshot_json'],
      ),
      inputTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}input_tokens'],
      )!,
      outputTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}output_tokens'],
      )!,
      cacheReadTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cache_read_tokens'],
      )!,
      cacheCreationTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}cache_creation_tokens'],
      )!,
      contextPromptTokens: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}context_prompt_tokens'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $AgentConversationsTableTable createAlias(String alias) {
    return $AgentConversationsTableTable(attachedDatabase, alias);
  }
}

class AgentConversationsTableData extends DataClass
    implements Insertable<AgentConversationsTableData> {
  final String id;
  final String endpointId;
  final String title;
  final String? toolSnapshotJson;
  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheCreationTokens;

  /// Prompt size (incl. cached tokens) of the LAST model request: what the
  /// conversation currently occupies in the context window (not a sum).
  final int contextPromptTokens;
  final DateTime createdAt;
  final DateTime updatedAt;
  const AgentConversationsTableData({
    required this.id,
    required this.endpointId,
    required this.title,
    this.toolSnapshotJson,
    required this.inputTokens,
    required this.outputTokens,
    required this.cacheReadTokens,
    required this.cacheCreationTokens,
    required this.contextPromptTokens,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['endpoint_id'] = Variable<String>(endpointId);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || toolSnapshotJson != null) {
      map['tool_snapshot_json'] = Variable<String>(toolSnapshotJson);
    }
    map['input_tokens'] = Variable<int>(inputTokens);
    map['output_tokens'] = Variable<int>(outputTokens);
    map['cache_read_tokens'] = Variable<int>(cacheReadTokens);
    map['cache_creation_tokens'] = Variable<int>(cacheCreationTokens);
    map['context_prompt_tokens'] = Variable<int>(contextPromptTokens);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  AgentConversationsTableCompanion toCompanion(bool nullToAbsent) {
    return AgentConversationsTableCompanion(
      id: Value(id),
      endpointId: Value(endpointId),
      title: Value(title),
      toolSnapshotJson: toolSnapshotJson == null && nullToAbsent
          ? const Value.absent()
          : Value(toolSnapshotJson),
      inputTokens: Value(inputTokens),
      outputTokens: Value(outputTokens),
      cacheReadTokens: Value(cacheReadTokens),
      cacheCreationTokens: Value(cacheCreationTokens),
      contextPromptTokens: Value(contextPromptTokens),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory AgentConversationsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgentConversationsTableData(
      id: serializer.fromJson<String>(json['id']),
      endpointId: serializer.fromJson<String>(json['endpointId']),
      title: serializer.fromJson<String>(json['title']),
      toolSnapshotJson: serializer.fromJson<String?>(json['toolSnapshotJson']),
      inputTokens: serializer.fromJson<int>(json['inputTokens']),
      outputTokens: serializer.fromJson<int>(json['outputTokens']),
      cacheReadTokens: serializer.fromJson<int>(json['cacheReadTokens']),
      cacheCreationTokens: serializer.fromJson<int>(
        json['cacheCreationTokens'],
      ),
      contextPromptTokens: serializer.fromJson<int>(
        json['contextPromptTokens'],
      ),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'endpointId': serializer.toJson<String>(endpointId),
      'title': serializer.toJson<String>(title),
      'toolSnapshotJson': serializer.toJson<String?>(toolSnapshotJson),
      'inputTokens': serializer.toJson<int>(inputTokens),
      'outputTokens': serializer.toJson<int>(outputTokens),
      'cacheReadTokens': serializer.toJson<int>(cacheReadTokens),
      'cacheCreationTokens': serializer.toJson<int>(cacheCreationTokens),
      'contextPromptTokens': serializer.toJson<int>(contextPromptTokens),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  AgentConversationsTableData copyWith({
    String? id,
    String? endpointId,
    String? title,
    Value<String?> toolSnapshotJson = const Value.absent(),
    int? inputTokens,
    int? outputTokens,
    int? cacheReadTokens,
    int? cacheCreationTokens,
    int? contextPromptTokens,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => AgentConversationsTableData(
    id: id ?? this.id,
    endpointId: endpointId ?? this.endpointId,
    title: title ?? this.title,
    toolSnapshotJson: toolSnapshotJson.present
        ? toolSnapshotJson.value
        : this.toolSnapshotJson,
    inputTokens: inputTokens ?? this.inputTokens,
    outputTokens: outputTokens ?? this.outputTokens,
    cacheReadTokens: cacheReadTokens ?? this.cacheReadTokens,
    cacheCreationTokens: cacheCreationTokens ?? this.cacheCreationTokens,
    contextPromptTokens: contextPromptTokens ?? this.contextPromptTokens,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  AgentConversationsTableData copyWithCompanion(
    AgentConversationsTableCompanion data,
  ) {
    return AgentConversationsTableData(
      id: data.id.present ? data.id.value : this.id,
      endpointId: data.endpointId.present
          ? data.endpointId.value
          : this.endpointId,
      title: data.title.present ? data.title.value : this.title,
      toolSnapshotJson: data.toolSnapshotJson.present
          ? data.toolSnapshotJson.value
          : this.toolSnapshotJson,
      inputTokens: data.inputTokens.present
          ? data.inputTokens.value
          : this.inputTokens,
      outputTokens: data.outputTokens.present
          ? data.outputTokens.value
          : this.outputTokens,
      cacheReadTokens: data.cacheReadTokens.present
          ? data.cacheReadTokens.value
          : this.cacheReadTokens,
      cacheCreationTokens: data.cacheCreationTokens.present
          ? data.cacheCreationTokens.value
          : this.cacheCreationTokens,
      contextPromptTokens: data.contextPromptTokens.present
          ? data.contextPromptTokens.value
          : this.contextPromptTokens,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgentConversationsTableData(')
          ..write('id: $id, ')
          ..write('endpointId: $endpointId, ')
          ..write('title: $title, ')
          ..write('toolSnapshotJson: $toolSnapshotJson, ')
          ..write('inputTokens: $inputTokens, ')
          ..write('outputTokens: $outputTokens, ')
          ..write('cacheReadTokens: $cacheReadTokens, ')
          ..write('cacheCreationTokens: $cacheCreationTokens, ')
          ..write('contextPromptTokens: $contextPromptTokens, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    endpointId,
    title,
    toolSnapshotJson,
    inputTokens,
    outputTokens,
    cacheReadTokens,
    cacheCreationTokens,
    contextPromptTokens,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgentConversationsTableData &&
          other.id == this.id &&
          other.endpointId == this.endpointId &&
          other.title == this.title &&
          other.toolSnapshotJson == this.toolSnapshotJson &&
          other.inputTokens == this.inputTokens &&
          other.outputTokens == this.outputTokens &&
          other.cacheReadTokens == this.cacheReadTokens &&
          other.cacheCreationTokens == this.cacheCreationTokens &&
          other.contextPromptTokens == this.contextPromptTokens &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class AgentConversationsTableCompanion
    extends UpdateCompanion<AgentConversationsTableData> {
  final Value<String> id;
  final Value<String> endpointId;
  final Value<String> title;
  final Value<String?> toolSnapshotJson;
  final Value<int> inputTokens;
  final Value<int> outputTokens;
  final Value<int> cacheReadTokens;
  final Value<int> cacheCreationTokens;
  final Value<int> contextPromptTokens;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const AgentConversationsTableCompanion({
    this.id = const Value.absent(),
    this.endpointId = const Value.absent(),
    this.title = const Value.absent(),
    this.toolSnapshotJson = const Value.absent(),
    this.inputTokens = const Value.absent(),
    this.outputTokens = const Value.absent(),
    this.cacheReadTokens = const Value.absent(),
    this.cacheCreationTokens = const Value.absent(),
    this.contextPromptTokens = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgentConversationsTableCompanion.insert({
    required String id,
    required String endpointId,
    required String title,
    this.toolSnapshotJson = const Value.absent(),
    this.inputTokens = const Value.absent(),
    this.outputTokens = const Value.absent(),
    this.cacheReadTokens = const Value.absent(),
    this.cacheCreationTokens = const Value.absent(),
    this.contextPromptTokens = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       endpointId = Value(endpointId),
       title = Value(title),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<AgentConversationsTableData> custom({
    Expression<String>? id,
    Expression<String>? endpointId,
    Expression<String>? title,
    Expression<String>? toolSnapshotJson,
    Expression<int>? inputTokens,
    Expression<int>? outputTokens,
    Expression<int>? cacheReadTokens,
    Expression<int>? cacheCreationTokens,
    Expression<int>? contextPromptTokens,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (endpointId != null) 'endpoint_id': endpointId,
      if (title != null) 'title': title,
      if (toolSnapshotJson != null) 'tool_snapshot_json': toolSnapshotJson,
      if (inputTokens != null) 'input_tokens': inputTokens,
      if (outputTokens != null) 'output_tokens': outputTokens,
      if (cacheReadTokens != null) 'cache_read_tokens': cacheReadTokens,
      if (cacheCreationTokens != null)
        'cache_creation_tokens': cacheCreationTokens,
      if (contextPromptTokens != null)
        'context_prompt_tokens': contextPromptTokens,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgentConversationsTableCompanion copyWith({
    Value<String>? id,
    Value<String>? endpointId,
    Value<String>? title,
    Value<String?>? toolSnapshotJson,
    Value<int>? inputTokens,
    Value<int>? outputTokens,
    Value<int>? cacheReadTokens,
    Value<int>? cacheCreationTokens,
    Value<int>? contextPromptTokens,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return AgentConversationsTableCompanion(
      id: id ?? this.id,
      endpointId: endpointId ?? this.endpointId,
      title: title ?? this.title,
      toolSnapshotJson: toolSnapshotJson ?? this.toolSnapshotJson,
      inputTokens: inputTokens ?? this.inputTokens,
      outputTokens: outputTokens ?? this.outputTokens,
      cacheReadTokens: cacheReadTokens ?? this.cacheReadTokens,
      cacheCreationTokens: cacheCreationTokens ?? this.cacheCreationTokens,
      contextPromptTokens: contextPromptTokens ?? this.contextPromptTokens,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (endpointId.present) {
      map['endpoint_id'] = Variable<String>(endpointId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (toolSnapshotJson.present) {
      map['tool_snapshot_json'] = Variable<String>(toolSnapshotJson.value);
    }
    if (inputTokens.present) {
      map['input_tokens'] = Variable<int>(inputTokens.value);
    }
    if (outputTokens.present) {
      map['output_tokens'] = Variable<int>(outputTokens.value);
    }
    if (cacheReadTokens.present) {
      map['cache_read_tokens'] = Variable<int>(cacheReadTokens.value);
    }
    if (cacheCreationTokens.present) {
      map['cache_creation_tokens'] = Variable<int>(cacheCreationTokens.value);
    }
    if (contextPromptTokens.present) {
      map['context_prompt_tokens'] = Variable<int>(contextPromptTokens.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgentConversationsTableCompanion(')
          ..write('id: $id, ')
          ..write('endpointId: $endpointId, ')
          ..write('title: $title, ')
          ..write('toolSnapshotJson: $toolSnapshotJson, ')
          ..write('inputTokens: $inputTokens, ')
          ..write('outputTokens: $outputTokens, ')
          ..write('cacheReadTokens: $cacheReadTokens, ')
          ..write('cacheCreationTokens: $cacheCreationTokens, ')
          ..write('contextPromptTokens: $contextPromptTokens, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AgentMessagesTableTable extends AgentMessagesTable
    with TableInfo<$AgentMessagesTableTable, AgentMessagesTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AgentMessagesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endpointIdMeta = const VerificationMeta(
    'endpointId',
  );
  @override
  late final GeneratedColumn<String> endpointId = GeneratedColumn<String>(
    'endpoint_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _conversationIdMeta = const VerificationMeta(
    'conversationId',
  );
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('default'),
  );
  static const VerificationMeta _roleMeta = const VerificationMeta('role');
  @override
  late final GeneratedColumn<String> role = GeneratedColumn<String>(
    'role',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _contentMeta = const VerificationMeta(
    'content',
  );
  @override
  late final GeneratedColumn<String> content = GeneratedColumn<String>(
    'content',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _toolCallIdMeta = const VerificationMeta(
    'toolCallId',
  );
  @override
  late final GeneratedColumn<String> toolCallId = GeneratedColumn<String>(
    'tool_call_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _toolNameMeta = const VerificationMeta(
    'toolName',
  );
  @override
  late final GeneratedColumn<String> toolName = GeneratedColumn<String>(
    'tool_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _toolTargetMeta = const VerificationMeta(
    'toolTarget',
  );
  @override
  late final GeneratedColumn<String> toolTarget = GeneratedColumn<String>(
    'tool_target',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _toolInputMeta = const VerificationMeta(
    'toolInput',
  );
  @override
  late final GeneratedColumn<String> toolInput = GeneratedColumn<String>(
    'tool_input',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _toolOutputMeta = const VerificationMeta(
    'toolOutput',
  );
  @override
  late final GeneratedColumn<String> toolOutput = GeneratedColumn<String>(
    'tool_output',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _approvalIdMeta = const VerificationMeta(
    'approvalId',
  );
  @override
  late final GeneratedColumn<String> approvalId = GeneratedColumn<String>(
    'approval_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _approvalStatusMeta = const VerificationMeta(
    'approvalStatus',
  );
  @override
  late final GeneratedColumn<String> approvalStatus = GeneratedColumn<String>(
    'approval_status',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _stepIdMeta = const VerificationMeta('stepId');
  @override
  late final GeneratedColumn<String> stepId = GeneratedColumn<String>(
    'step_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reasoningJsonMeta = const VerificationMeta(
    'reasoningJson',
  );
  @override
  late final GeneratedColumn<String> reasoningJson = GeneratedColumn<String>(
    'reasoning_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    endpointId,
    conversationId,
    role,
    content,
    toolCallId,
    toolName,
    toolTarget,
    toolInput,
    toolOutput,
    approvalId,
    approvalStatus,
    stepId,
    reasoningJson,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agent_messages_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgentMessagesTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('endpoint_id')) {
      context.handle(
        _endpointIdMeta,
        endpointId.isAcceptableOrUnknown(data['endpoint_id']!, _endpointIdMeta),
      );
    } else if (isInserting) {
      context.missing(_endpointIdMeta);
    }
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(
          data['conversation_id']!,
          _conversationIdMeta,
        ),
      );
    }
    if (data.containsKey('role')) {
      context.handle(
        _roleMeta,
        role.isAcceptableOrUnknown(data['role']!, _roleMeta),
      );
    } else if (isInserting) {
      context.missing(_roleMeta);
    }
    if (data.containsKey('content')) {
      context.handle(
        _contentMeta,
        content.isAcceptableOrUnknown(data['content']!, _contentMeta),
      );
    } else if (isInserting) {
      context.missing(_contentMeta);
    }
    if (data.containsKey('tool_call_id')) {
      context.handle(
        _toolCallIdMeta,
        toolCallId.isAcceptableOrUnknown(
          data['tool_call_id']!,
          _toolCallIdMeta,
        ),
      );
    }
    if (data.containsKey('tool_name')) {
      context.handle(
        _toolNameMeta,
        toolName.isAcceptableOrUnknown(data['tool_name']!, _toolNameMeta),
      );
    }
    if (data.containsKey('tool_target')) {
      context.handle(
        _toolTargetMeta,
        toolTarget.isAcceptableOrUnknown(data['tool_target']!, _toolTargetMeta),
      );
    }
    if (data.containsKey('tool_input')) {
      context.handle(
        _toolInputMeta,
        toolInput.isAcceptableOrUnknown(data['tool_input']!, _toolInputMeta),
      );
    }
    if (data.containsKey('tool_output')) {
      context.handle(
        _toolOutputMeta,
        toolOutput.isAcceptableOrUnknown(data['tool_output']!, _toolOutputMeta),
      );
    }
    if (data.containsKey('approval_id')) {
      context.handle(
        _approvalIdMeta,
        approvalId.isAcceptableOrUnknown(data['approval_id']!, _approvalIdMeta),
      );
    }
    if (data.containsKey('approval_status')) {
      context.handle(
        _approvalStatusMeta,
        approvalStatus.isAcceptableOrUnknown(
          data['approval_status']!,
          _approvalStatusMeta,
        ),
      );
    }
    if (data.containsKey('step_id')) {
      context.handle(
        _stepIdMeta,
        stepId.isAcceptableOrUnknown(data['step_id']!, _stepIdMeta),
      );
    }
    if (data.containsKey('reasoning_json')) {
      context.handle(
        _reasoningJsonMeta,
        reasoningJson.isAcceptableOrUnknown(
          data['reasoning_json']!,
          _reasoningJsonMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AgentMessagesTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgentMessagesTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      endpointId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}endpoint_id'],
      )!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      role: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role'],
      )!,
      content: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content'],
      )!,
      toolCallId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tool_call_id'],
      ),
      toolName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tool_name'],
      ),
      toolTarget: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tool_target'],
      ),
      toolInput: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tool_input'],
      ),
      toolOutput: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tool_output'],
      ),
      approvalId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}approval_id'],
      ),
      approvalStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}approval_status'],
      ),
      stepId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}step_id'],
      ),
      reasoningJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reasoning_json'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $AgentMessagesTableTable createAlias(String alias) {
    return $AgentMessagesTableTable(attachedDatabase, alias);
  }
}

class AgentMessagesTableData extends DataClass
    implements Insertable<AgentMessagesTableData> {
  final String id;
  final String endpointId;
  final String conversationId;
  final String role;
  final String content;
  final String? toolCallId;
  final String? toolName;
  final String? toolTarget;
  final String? toolInput;
  final String? toolOutput;
  final String? approvalId;
  final String? approvalStatus;

  /// Groups the rows produced by ONE model response (text + its tool calls)
  /// so the transcript replays them as one assistant turn. Null = legacy row.
  final String? stepId;

  /// Reasoning to replay with this step's tool calls (thinking models):
  /// {"field": "reasoning_content", "text": "..."}.
  final String? reasoningJson;
  final DateTime createdAt;
  const AgentMessagesTableData({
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
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['endpoint_id'] = Variable<String>(endpointId);
    map['conversation_id'] = Variable<String>(conversationId);
    map['role'] = Variable<String>(role);
    map['content'] = Variable<String>(content);
    if (!nullToAbsent || toolCallId != null) {
      map['tool_call_id'] = Variable<String>(toolCallId);
    }
    if (!nullToAbsent || toolName != null) {
      map['tool_name'] = Variable<String>(toolName);
    }
    if (!nullToAbsent || toolTarget != null) {
      map['tool_target'] = Variable<String>(toolTarget);
    }
    if (!nullToAbsent || toolInput != null) {
      map['tool_input'] = Variable<String>(toolInput);
    }
    if (!nullToAbsent || toolOutput != null) {
      map['tool_output'] = Variable<String>(toolOutput);
    }
    if (!nullToAbsent || approvalId != null) {
      map['approval_id'] = Variable<String>(approvalId);
    }
    if (!nullToAbsent || approvalStatus != null) {
      map['approval_status'] = Variable<String>(approvalStatus);
    }
    if (!nullToAbsent || stepId != null) {
      map['step_id'] = Variable<String>(stepId);
    }
    if (!nullToAbsent || reasoningJson != null) {
      map['reasoning_json'] = Variable<String>(reasoningJson);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  AgentMessagesTableCompanion toCompanion(bool nullToAbsent) {
    return AgentMessagesTableCompanion(
      id: Value(id),
      endpointId: Value(endpointId),
      conversationId: Value(conversationId),
      role: Value(role),
      content: Value(content),
      toolCallId: toolCallId == null && nullToAbsent
          ? const Value.absent()
          : Value(toolCallId),
      toolName: toolName == null && nullToAbsent
          ? const Value.absent()
          : Value(toolName),
      toolTarget: toolTarget == null && nullToAbsent
          ? const Value.absent()
          : Value(toolTarget),
      toolInput: toolInput == null && nullToAbsent
          ? const Value.absent()
          : Value(toolInput),
      toolOutput: toolOutput == null && nullToAbsent
          ? const Value.absent()
          : Value(toolOutput),
      approvalId: approvalId == null && nullToAbsent
          ? const Value.absent()
          : Value(approvalId),
      approvalStatus: approvalStatus == null && nullToAbsent
          ? const Value.absent()
          : Value(approvalStatus),
      stepId: stepId == null && nullToAbsent
          ? const Value.absent()
          : Value(stepId),
      reasoningJson: reasoningJson == null && nullToAbsent
          ? const Value.absent()
          : Value(reasoningJson),
      createdAt: Value(createdAt),
    );
  }

  factory AgentMessagesTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgentMessagesTableData(
      id: serializer.fromJson<String>(json['id']),
      endpointId: serializer.fromJson<String>(json['endpointId']),
      conversationId: serializer.fromJson<String>(json['conversationId']),
      role: serializer.fromJson<String>(json['role']),
      content: serializer.fromJson<String>(json['content']),
      toolCallId: serializer.fromJson<String?>(json['toolCallId']),
      toolName: serializer.fromJson<String?>(json['toolName']),
      toolTarget: serializer.fromJson<String?>(json['toolTarget']),
      toolInput: serializer.fromJson<String?>(json['toolInput']),
      toolOutput: serializer.fromJson<String?>(json['toolOutput']),
      approvalId: serializer.fromJson<String?>(json['approvalId']),
      approvalStatus: serializer.fromJson<String?>(json['approvalStatus']),
      stepId: serializer.fromJson<String?>(json['stepId']),
      reasoningJson: serializer.fromJson<String?>(json['reasoningJson']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'endpointId': serializer.toJson<String>(endpointId),
      'conversationId': serializer.toJson<String>(conversationId),
      'role': serializer.toJson<String>(role),
      'content': serializer.toJson<String>(content),
      'toolCallId': serializer.toJson<String?>(toolCallId),
      'toolName': serializer.toJson<String?>(toolName),
      'toolTarget': serializer.toJson<String?>(toolTarget),
      'toolInput': serializer.toJson<String?>(toolInput),
      'toolOutput': serializer.toJson<String?>(toolOutput),
      'approvalId': serializer.toJson<String?>(approvalId),
      'approvalStatus': serializer.toJson<String?>(approvalStatus),
      'stepId': serializer.toJson<String?>(stepId),
      'reasoningJson': serializer.toJson<String?>(reasoningJson),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  AgentMessagesTableData copyWith({
    String? id,
    String? endpointId,
    String? conversationId,
    String? role,
    String? content,
    Value<String?> toolCallId = const Value.absent(),
    Value<String?> toolName = const Value.absent(),
    Value<String?> toolTarget = const Value.absent(),
    Value<String?> toolInput = const Value.absent(),
    Value<String?> toolOutput = const Value.absent(),
    Value<String?> approvalId = const Value.absent(),
    Value<String?> approvalStatus = const Value.absent(),
    Value<String?> stepId = const Value.absent(),
    Value<String?> reasoningJson = const Value.absent(),
    DateTime? createdAt,
  }) => AgentMessagesTableData(
    id: id ?? this.id,
    endpointId: endpointId ?? this.endpointId,
    conversationId: conversationId ?? this.conversationId,
    role: role ?? this.role,
    content: content ?? this.content,
    toolCallId: toolCallId.present ? toolCallId.value : this.toolCallId,
    toolName: toolName.present ? toolName.value : this.toolName,
    toolTarget: toolTarget.present ? toolTarget.value : this.toolTarget,
    toolInput: toolInput.present ? toolInput.value : this.toolInput,
    toolOutput: toolOutput.present ? toolOutput.value : this.toolOutput,
    approvalId: approvalId.present ? approvalId.value : this.approvalId,
    approvalStatus: approvalStatus.present
        ? approvalStatus.value
        : this.approvalStatus,
    stepId: stepId.present ? stepId.value : this.stepId,
    reasoningJson: reasoningJson.present
        ? reasoningJson.value
        : this.reasoningJson,
    createdAt: createdAt ?? this.createdAt,
  );
  AgentMessagesTableData copyWithCompanion(AgentMessagesTableCompanion data) {
    return AgentMessagesTableData(
      id: data.id.present ? data.id.value : this.id,
      endpointId: data.endpointId.present
          ? data.endpointId.value
          : this.endpointId,
      conversationId: data.conversationId.present
          ? data.conversationId.value
          : this.conversationId,
      role: data.role.present ? data.role.value : this.role,
      content: data.content.present ? data.content.value : this.content,
      toolCallId: data.toolCallId.present
          ? data.toolCallId.value
          : this.toolCallId,
      toolName: data.toolName.present ? data.toolName.value : this.toolName,
      toolTarget: data.toolTarget.present
          ? data.toolTarget.value
          : this.toolTarget,
      toolInput: data.toolInput.present ? data.toolInput.value : this.toolInput,
      toolOutput: data.toolOutput.present
          ? data.toolOutput.value
          : this.toolOutput,
      approvalId: data.approvalId.present
          ? data.approvalId.value
          : this.approvalId,
      approvalStatus: data.approvalStatus.present
          ? data.approvalStatus.value
          : this.approvalStatus,
      stepId: data.stepId.present ? data.stepId.value : this.stepId,
      reasoningJson: data.reasoningJson.present
          ? data.reasoningJson.value
          : this.reasoningJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgentMessagesTableData(')
          ..write('id: $id, ')
          ..write('endpointId: $endpointId, ')
          ..write('conversationId: $conversationId, ')
          ..write('role: $role, ')
          ..write('content: $content, ')
          ..write('toolCallId: $toolCallId, ')
          ..write('toolName: $toolName, ')
          ..write('toolTarget: $toolTarget, ')
          ..write('toolInput: $toolInput, ')
          ..write('toolOutput: $toolOutput, ')
          ..write('approvalId: $approvalId, ')
          ..write('approvalStatus: $approvalStatus, ')
          ..write('stepId: $stepId, ')
          ..write('reasoningJson: $reasoningJson, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    endpointId,
    conversationId,
    role,
    content,
    toolCallId,
    toolName,
    toolTarget,
    toolInput,
    toolOutput,
    approvalId,
    approvalStatus,
    stepId,
    reasoningJson,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgentMessagesTableData &&
          other.id == this.id &&
          other.endpointId == this.endpointId &&
          other.conversationId == this.conversationId &&
          other.role == this.role &&
          other.content == this.content &&
          other.toolCallId == this.toolCallId &&
          other.toolName == this.toolName &&
          other.toolTarget == this.toolTarget &&
          other.toolInput == this.toolInput &&
          other.toolOutput == this.toolOutput &&
          other.approvalId == this.approvalId &&
          other.approvalStatus == this.approvalStatus &&
          other.stepId == this.stepId &&
          other.reasoningJson == this.reasoningJson &&
          other.createdAt == this.createdAt);
}

class AgentMessagesTableCompanion
    extends UpdateCompanion<AgentMessagesTableData> {
  final Value<String> id;
  final Value<String> endpointId;
  final Value<String> conversationId;
  final Value<String> role;
  final Value<String> content;
  final Value<String?> toolCallId;
  final Value<String?> toolName;
  final Value<String?> toolTarget;
  final Value<String?> toolInput;
  final Value<String?> toolOutput;
  final Value<String?> approvalId;
  final Value<String?> approvalStatus;
  final Value<String?> stepId;
  final Value<String?> reasoningJson;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const AgentMessagesTableCompanion({
    this.id = const Value.absent(),
    this.endpointId = const Value.absent(),
    this.conversationId = const Value.absent(),
    this.role = const Value.absent(),
    this.content = const Value.absent(),
    this.toolCallId = const Value.absent(),
    this.toolName = const Value.absent(),
    this.toolTarget = const Value.absent(),
    this.toolInput = const Value.absent(),
    this.toolOutput = const Value.absent(),
    this.approvalId = const Value.absent(),
    this.approvalStatus = const Value.absent(),
    this.stepId = const Value.absent(),
    this.reasoningJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgentMessagesTableCompanion.insert({
    required String id,
    required String endpointId,
    this.conversationId = const Value.absent(),
    required String role,
    required String content,
    this.toolCallId = const Value.absent(),
    this.toolName = const Value.absent(),
    this.toolTarget = const Value.absent(),
    this.toolInput = const Value.absent(),
    this.toolOutput = const Value.absent(),
    this.approvalId = const Value.absent(),
    this.approvalStatus = const Value.absent(),
    this.stepId = const Value.absent(),
    this.reasoningJson = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       endpointId = Value(endpointId),
       role = Value(role),
       content = Value(content),
       createdAt = Value(createdAt);
  static Insertable<AgentMessagesTableData> custom({
    Expression<String>? id,
    Expression<String>? endpointId,
    Expression<String>? conversationId,
    Expression<String>? role,
    Expression<String>? content,
    Expression<String>? toolCallId,
    Expression<String>? toolName,
    Expression<String>? toolTarget,
    Expression<String>? toolInput,
    Expression<String>? toolOutput,
    Expression<String>? approvalId,
    Expression<String>? approvalStatus,
    Expression<String>? stepId,
    Expression<String>? reasoningJson,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (endpointId != null) 'endpoint_id': endpointId,
      if (conversationId != null) 'conversation_id': conversationId,
      if (role != null) 'role': role,
      if (content != null) 'content': content,
      if (toolCallId != null) 'tool_call_id': toolCallId,
      if (toolName != null) 'tool_name': toolName,
      if (toolTarget != null) 'tool_target': toolTarget,
      if (toolInput != null) 'tool_input': toolInput,
      if (toolOutput != null) 'tool_output': toolOutput,
      if (approvalId != null) 'approval_id': approvalId,
      if (approvalStatus != null) 'approval_status': approvalStatus,
      if (stepId != null) 'step_id': stepId,
      if (reasoningJson != null) 'reasoning_json': reasoningJson,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgentMessagesTableCompanion copyWith({
    Value<String>? id,
    Value<String>? endpointId,
    Value<String>? conversationId,
    Value<String>? role,
    Value<String>? content,
    Value<String?>? toolCallId,
    Value<String?>? toolName,
    Value<String?>? toolTarget,
    Value<String?>? toolInput,
    Value<String?>? toolOutput,
    Value<String?>? approvalId,
    Value<String?>? approvalStatus,
    Value<String?>? stepId,
    Value<String?>? reasoningJson,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return AgentMessagesTableCompanion(
      id: id ?? this.id,
      endpointId: endpointId ?? this.endpointId,
      conversationId: conversationId ?? this.conversationId,
      role: role ?? this.role,
      content: content ?? this.content,
      toolCallId: toolCallId ?? this.toolCallId,
      toolName: toolName ?? this.toolName,
      toolTarget: toolTarget ?? this.toolTarget,
      toolInput: toolInput ?? this.toolInput,
      toolOutput: toolOutput ?? this.toolOutput,
      approvalId: approvalId ?? this.approvalId,
      approvalStatus: approvalStatus ?? this.approvalStatus,
      stepId: stepId ?? this.stepId,
      reasoningJson: reasoningJson ?? this.reasoningJson,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (endpointId.present) {
      map['endpoint_id'] = Variable<String>(endpointId.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (content.present) {
      map['content'] = Variable<String>(content.value);
    }
    if (toolCallId.present) {
      map['tool_call_id'] = Variable<String>(toolCallId.value);
    }
    if (toolName.present) {
      map['tool_name'] = Variable<String>(toolName.value);
    }
    if (toolTarget.present) {
      map['tool_target'] = Variable<String>(toolTarget.value);
    }
    if (toolInput.present) {
      map['tool_input'] = Variable<String>(toolInput.value);
    }
    if (toolOutput.present) {
      map['tool_output'] = Variable<String>(toolOutput.value);
    }
    if (approvalId.present) {
      map['approval_id'] = Variable<String>(approvalId.value);
    }
    if (approvalStatus.present) {
      map['approval_status'] = Variable<String>(approvalStatus.value);
    }
    if (stepId.present) {
      map['step_id'] = Variable<String>(stepId.value);
    }
    if (reasoningJson.present) {
      map['reasoning_json'] = Variable<String>(reasoningJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgentMessagesTableCompanion(')
          ..write('id: $id, ')
          ..write('endpointId: $endpointId, ')
          ..write('conversationId: $conversationId, ')
          ..write('role: $role, ')
          ..write('content: $content, ')
          ..write('toolCallId: $toolCallId, ')
          ..write('toolName: $toolName, ')
          ..write('toolTarget: $toolTarget, ')
          ..write('toolInput: $toolInput, ')
          ..write('toolOutput: $toolOutput, ')
          ..write('approvalId: $approvalId, ')
          ..write('approvalStatus: $approvalStatus, ')
          ..write('stepId: $stepId, ')
          ..write('reasoningJson: $reasoningJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ExternalMcpServersTableTable extends ExternalMcpServersTable
    with TableInfo<$ExternalMcpServersTableTable, ExternalMcpServersTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ExternalMcpServersTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _urlMeta = const VerificationMeta('url');
  @override
  late final GeneratedColumn<String> url = GeneratedColumn<String>(
    'url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authHeaderMeta = const VerificationMeta(
    'authHeader',
  );
  @override
  late final GeneratedColumn<String> authHeader = GeneratedColumn<String>(
    'auth_header',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _defaultPolicyMeta = const VerificationMeta(
    'defaultPolicy',
  );
  @override
  late final GeneratedColumn<String> defaultPolicy = GeneratedColumn<String>(
    'default_policy',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('confirm'),
  );
  static const VerificationMeta _cachedToolsJsonMeta = const VerificationMeta(
    'cachedToolsJson',
  );
  @override
  late final GeneratedColumn<String> cachedToolsJson = GeneratedColumn<String>(
    'cached_tools_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[]'),
  );
  static const VerificationMeta _lastSyncedAtMeta = const VerificationMeta(
    'lastSyncedAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastSyncedAt = GeneratedColumn<DateTime>(
    'last_synced_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _oauthClientIdMeta = const VerificationMeta(
    'oauthClientId',
  );
  @override
  late final GeneratedColumn<String> oauthClientId = GeneratedColumn<String>(
    'oauth_client_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _oauthClientSecretMeta = const VerificationMeta(
    'oauthClientSecret',
  );
  @override
  late final GeneratedColumn<String> oauthClientSecret =
      GeneratedColumn<String>(
        'oauth_client_secret',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _oauthTokenEndpointMeta =
      const VerificationMeta('oauthTokenEndpoint');
  @override
  late final GeneratedColumn<String> oauthTokenEndpoint =
      GeneratedColumn<String>(
        'oauth_token_endpoint',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _oauthResourceMeta = const VerificationMeta(
    'oauthResource',
  );
  @override
  late final GeneratedColumn<String> oauthResource = GeneratedColumn<String>(
    'oauth_resource',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _oauthScopesMeta = const VerificationMeta(
    'oauthScopes',
  );
  @override
  late final GeneratedColumn<String> oauthScopes = GeneratedColumn<String>(
    'oauth_scopes',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _oauthAccessTokenMeta = const VerificationMeta(
    'oauthAccessToken',
  );
  @override
  late final GeneratedColumn<String> oauthAccessToken = GeneratedColumn<String>(
    'oauth_access_token',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _oauthRefreshTokenMeta = const VerificationMeta(
    'oauthRefreshToken',
  );
  @override
  late final GeneratedColumn<String> oauthRefreshToken =
      GeneratedColumn<String>(
        'oauth_refresh_token',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _oauthExpiresAtMeta = const VerificationMeta(
    'oauthExpiresAt',
  );
  @override
  late final GeneratedColumn<DateTime> oauthExpiresAt =
      GeneratedColumn<DateTime>(
        'oauth_expires_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _oauthConnectedAtMeta = const VerificationMeta(
    'oauthConnectedAt',
  );
  @override
  late final GeneratedColumn<DateTime> oauthConnectedAt =
      GeneratedColumn<DateTime>(
        'oauth_connected_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    label,
    url,
    authHeader,
    defaultPolicy,
    cachedToolsJson,
    lastSyncedAt,
    createdAt,
    enabled,
    oauthClientId,
    oauthClientSecret,
    oauthTokenEndpoint,
    oauthResource,
    oauthScopes,
    oauthAccessToken,
    oauthRefreshToken,
    oauthExpiresAt,
    oauthConnectedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'external_mcp_servers_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<ExternalMcpServersTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('label')) {
      context.handle(
        _labelMeta,
        label.isAcceptableOrUnknown(data['label']!, _labelMeta),
      );
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('url')) {
      context.handle(
        _urlMeta,
        url.isAcceptableOrUnknown(data['url']!, _urlMeta),
      );
    } else if (isInserting) {
      context.missing(_urlMeta);
    }
    if (data.containsKey('auth_header')) {
      context.handle(
        _authHeaderMeta,
        authHeader.isAcceptableOrUnknown(data['auth_header']!, _authHeaderMeta),
      );
    }
    if (data.containsKey('default_policy')) {
      context.handle(
        _defaultPolicyMeta,
        defaultPolicy.isAcceptableOrUnknown(
          data['default_policy']!,
          _defaultPolicyMeta,
        ),
      );
    }
    if (data.containsKey('cached_tools_json')) {
      context.handle(
        _cachedToolsJsonMeta,
        cachedToolsJson.isAcceptableOrUnknown(
          data['cached_tools_json']!,
          _cachedToolsJsonMeta,
        ),
      );
    }
    if (data.containsKey('last_synced_at')) {
      context.handle(
        _lastSyncedAtMeta,
        lastSyncedAt.isAcceptableOrUnknown(
          data['last_synced_at']!,
          _lastSyncedAtMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('oauth_client_id')) {
      context.handle(
        _oauthClientIdMeta,
        oauthClientId.isAcceptableOrUnknown(
          data['oauth_client_id']!,
          _oauthClientIdMeta,
        ),
      );
    }
    if (data.containsKey('oauth_client_secret')) {
      context.handle(
        _oauthClientSecretMeta,
        oauthClientSecret.isAcceptableOrUnknown(
          data['oauth_client_secret']!,
          _oauthClientSecretMeta,
        ),
      );
    }
    if (data.containsKey('oauth_token_endpoint')) {
      context.handle(
        _oauthTokenEndpointMeta,
        oauthTokenEndpoint.isAcceptableOrUnknown(
          data['oauth_token_endpoint']!,
          _oauthTokenEndpointMeta,
        ),
      );
    }
    if (data.containsKey('oauth_resource')) {
      context.handle(
        _oauthResourceMeta,
        oauthResource.isAcceptableOrUnknown(
          data['oauth_resource']!,
          _oauthResourceMeta,
        ),
      );
    }
    if (data.containsKey('oauth_scopes')) {
      context.handle(
        _oauthScopesMeta,
        oauthScopes.isAcceptableOrUnknown(
          data['oauth_scopes']!,
          _oauthScopesMeta,
        ),
      );
    }
    if (data.containsKey('oauth_access_token')) {
      context.handle(
        _oauthAccessTokenMeta,
        oauthAccessToken.isAcceptableOrUnknown(
          data['oauth_access_token']!,
          _oauthAccessTokenMeta,
        ),
      );
    }
    if (data.containsKey('oauth_refresh_token')) {
      context.handle(
        _oauthRefreshTokenMeta,
        oauthRefreshToken.isAcceptableOrUnknown(
          data['oauth_refresh_token']!,
          _oauthRefreshTokenMeta,
        ),
      );
    }
    if (data.containsKey('oauth_expires_at')) {
      context.handle(
        _oauthExpiresAtMeta,
        oauthExpiresAt.isAcceptableOrUnknown(
          data['oauth_expires_at']!,
          _oauthExpiresAtMeta,
        ),
      );
    }
    if (data.containsKey('oauth_connected_at')) {
      context.handle(
        _oauthConnectedAtMeta,
        oauthConnectedAt.isAcceptableOrUnknown(
          data['oauth_connected_at']!,
          _oauthConnectedAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ExternalMcpServersTableData map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ExternalMcpServersTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      label: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}label'],
      )!,
      url: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}url'],
      )!,
      authHeader: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}auth_header'],
      ),
      defaultPolicy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}default_policy'],
      )!,
      cachedToolsJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cached_tools_json'],
      )!,
      lastSyncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_synced_at'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      oauthClientId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}oauth_client_id'],
      ),
      oauthClientSecret: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}oauth_client_secret'],
      ),
      oauthTokenEndpoint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}oauth_token_endpoint'],
      ),
      oauthResource: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}oauth_resource'],
      ),
      oauthScopes: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}oauth_scopes'],
      ),
      oauthAccessToken: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}oauth_access_token'],
      ),
      oauthRefreshToken: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}oauth_refresh_token'],
      ),
      oauthExpiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}oauth_expires_at'],
      ),
      oauthConnectedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}oauth_connected_at'],
      ),
    );
  }

  @override
  $ExternalMcpServersTableTable createAlias(String alias) {
    return $ExternalMcpServersTableTable(attachedDatabase, alias);
  }
}

class ExternalMcpServersTableData extends DataClass
    implements Insertable<ExternalMcpServersTableData> {
  final String id;
  final String label;
  final String url;
  final String? authHeader;
  final String defaultPolicy;
  final String cachedToolsJson;
  final DateTime? lastSyncedAt;
  final DateTime createdAt;

  /// Global on/off switch: an enabled server is exposed to every assistant.
  final bool enabled;

  /// Dynamically registered client id (RFC 7591); null until OAuth is set up.
  final String? oauthClientId;

  /// Client secret issued by the authorization server, if it is confidential.
  final String? oauthClientSecret;

  /// Token endpoint resolved from the RFC 9728 discovery document.
  final String? oauthTokenEndpoint;

  /// The MCP resource the tokens are scoped to (RFC 8707).
  final String? oauthResource;

  /// Space-delimited scopes granted with the tokens.
  final String? oauthScopes;
  final String? oauthAccessToken;
  final String? oauthRefreshToken;

  /// Absolute expiry of [oauthAccessToken]; null = non-expiring token.
  final DateTime? oauthExpiresAt;

  /// When the connection was last authorized; null = never connected.
  final DateTime? oauthConnectedAt;
  const ExternalMcpServersTableData({
    required this.id,
    required this.label,
    required this.url,
    this.authHeader,
    required this.defaultPolicy,
    required this.cachedToolsJson,
    this.lastSyncedAt,
    required this.createdAt,
    required this.enabled,
    this.oauthClientId,
    this.oauthClientSecret,
    this.oauthTokenEndpoint,
    this.oauthResource,
    this.oauthScopes,
    this.oauthAccessToken,
    this.oauthRefreshToken,
    this.oauthExpiresAt,
    this.oauthConnectedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['label'] = Variable<String>(label);
    map['url'] = Variable<String>(url);
    if (!nullToAbsent || authHeader != null) {
      map['auth_header'] = Variable<String>(authHeader);
    }
    map['default_policy'] = Variable<String>(defaultPolicy);
    map['cached_tools_json'] = Variable<String>(cachedToolsJson);
    if (!nullToAbsent || lastSyncedAt != null) {
      map['last_synced_at'] = Variable<DateTime>(lastSyncedAt);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['enabled'] = Variable<bool>(enabled);
    if (!nullToAbsent || oauthClientId != null) {
      map['oauth_client_id'] = Variable<String>(oauthClientId);
    }
    if (!nullToAbsent || oauthClientSecret != null) {
      map['oauth_client_secret'] = Variable<String>(oauthClientSecret);
    }
    if (!nullToAbsent || oauthTokenEndpoint != null) {
      map['oauth_token_endpoint'] = Variable<String>(oauthTokenEndpoint);
    }
    if (!nullToAbsent || oauthResource != null) {
      map['oauth_resource'] = Variable<String>(oauthResource);
    }
    if (!nullToAbsent || oauthScopes != null) {
      map['oauth_scopes'] = Variable<String>(oauthScopes);
    }
    if (!nullToAbsent || oauthAccessToken != null) {
      map['oauth_access_token'] = Variable<String>(oauthAccessToken);
    }
    if (!nullToAbsent || oauthRefreshToken != null) {
      map['oauth_refresh_token'] = Variable<String>(oauthRefreshToken);
    }
    if (!nullToAbsent || oauthExpiresAt != null) {
      map['oauth_expires_at'] = Variable<DateTime>(oauthExpiresAt);
    }
    if (!nullToAbsent || oauthConnectedAt != null) {
      map['oauth_connected_at'] = Variable<DateTime>(oauthConnectedAt);
    }
    return map;
  }

  ExternalMcpServersTableCompanion toCompanion(bool nullToAbsent) {
    return ExternalMcpServersTableCompanion(
      id: Value(id),
      label: Value(label),
      url: Value(url),
      authHeader: authHeader == null && nullToAbsent
          ? const Value.absent()
          : Value(authHeader),
      defaultPolicy: Value(defaultPolicy),
      cachedToolsJson: Value(cachedToolsJson),
      lastSyncedAt: lastSyncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastSyncedAt),
      createdAt: Value(createdAt),
      enabled: Value(enabled),
      oauthClientId: oauthClientId == null && nullToAbsent
          ? const Value.absent()
          : Value(oauthClientId),
      oauthClientSecret: oauthClientSecret == null && nullToAbsent
          ? const Value.absent()
          : Value(oauthClientSecret),
      oauthTokenEndpoint: oauthTokenEndpoint == null && nullToAbsent
          ? const Value.absent()
          : Value(oauthTokenEndpoint),
      oauthResource: oauthResource == null && nullToAbsent
          ? const Value.absent()
          : Value(oauthResource),
      oauthScopes: oauthScopes == null && nullToAbsent
          ? const Value.absent()
          : Value(oauthScopes),
      oauthAccessToken: oauthAccessToken == null && nullToAbsent
          ? const Value.absent()
          : Value(oauthAccessToken),
      oauthRefreshToken: oauthRefreshToken == null && nullToAbsent
          ? const Value.absent()
          : Value(oauthRefreshToken),
      oauthExpiresAt: oauthExpiresAt == null && nullToAbsent
          ? const Value.absent()
          : Value(oauthExpiresAt),
      oauthConnectedAt: oauthConnectedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(oauthConnectedAt),
    );
  }

  factory ExternalMcpServersTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ExternalMcpServersTableData(
      id: serializer.fromJson<String>(json['id']),
      label: serializer.fromJson<String>(json['label']),
      url: serializer.fromJson<String>(json['url']),
      authHeader: serializer.fromJson<String?>(json['authHeader']),
      defaultPolicy: serializer.fromJson<String>(json['defaultPolicy']),
      cachedToolsJson: serializer.fromJson<String>(json['cachedToolsJson']),
      lastSyncedAt: serializer.fromJson<DateTime?>(json['lastSyncedAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      oauthClientId: serializer.fromJson<String?>(json['oauthClientId']),
      oauthClientSecret: serializer.fromJson<String?>(
        json['oauthClientSecret'],
      ),
      oauthTokenEndpoint: serializer.fromJson<String?>(
        json['oauthTokenEndpoint'],
      ),
      oauthResource: serializer.fromJson<String?>(json['oauthResource']),
      oauthScopes: serializer.fromJson<String?>(json['oauthScopes']),
      oauthAccessToken: serializer.fromJson<String?>(json['oauthAccessToken']),
      oauthRefreshToken: serializer.fromJson<String?>(
        json['oauthRefreshToken'],
      ),
      oauthExpiresAt: serializer.fromJson<DateTime?>(json['oauthExpiresAt']),
      oauthConnectedAt: serializer.fromJson<DateTime?>(
        json['oauthConnectedAt'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'label': serializer.toJson<String>(label),
      'url': serializer.toJson<String>(url),
      'authHeader': serializer.toJson<String?>(authHeader),
      'defaultPolicy': serializer.toJson<String>(defaultPolicy),
      'cachedToolsJson': serializer.toJson<String>(cachedToolsJson),
      'lastSyncedAt': serializer.toJson<DateTime?>(lastSyncedAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'enabled': serializer.toJson<bool>(enabled),
      'oauthClientId': serializer.toJson<String?>(oauthClientId),
      'oauthClientSecret': serializer.toJson<String?>(oauthClientSecret),
      'oauthTokenEndpoint': serializer.toJson<String?>(oauthTokenEndpoint),
      'oauthResource': serializer.toJson<String?>(oauthResource),
      'oauthScopes': serializer.toJson<String?>(oauthScopes),
      'oauthAccessToken': serializer.toJson<String?>(oauthAccessToken),
      'oauthRefreshToken': serializer.toJson<String?>(oauthRefreshToken),
      'oauthExpiresAt': serializer.toJson<DateTime?>(oauthExpiresAt),
      'oauthConnectedAt': serializer.toJson<DateTime?>(oauthConnectedAt),
    };
  }

  ExternalMcpServersTableData copyWith({
    String? id,
    String? label,
    String? url,
    Value<String?> authHeader = const Value.absent(),
    String? defaultPolicy,
    String? cachedToolsJson,
    Value<DateTime?> lastSyncedAt = const Value.absent(),
    DateTime? createdAt,
    bool? enabled,
    Value<String?> oauthClientId = const Value.absent(),
    Value<String?> oauthClientSecret = const Value.absent(),
    Value<String?> oauthTokenEndpoint = const Value.absent(),
    Value<String?> oauthResource = const Value.absent(),
    Value<String?> oauthScopes = const Value.absent(),
    Value<String?> oauthAccessToken = const Value.absent(),
    Value<String?> oauthRefreshToken = const Value.absent(),
    Value<DateTime?> oauthExpiresAt = const Value.absent(),
    Value<DateTime?> oauthConnectedAt = const Value.absent(),
  }) => ExternalMcpServersTableData(
    id: id ?? this.id,
    label: label ?? this.label,
    url: url ?? this.url,
    authHeader: authHeader.present ? authHeader.value : this.authHeader,
    defaultPolicy: defaultPolicy ?? this.defaultPolicy,
    cachedToolsJson: cachedToolsJson ?? this.cachedToolsJson,
    lastSyncedAt: lastSyncedAt.present ? lastSyncedAt.value : this.lastSyncedAt,
    createdAt: createdAt ?? this.createdAt,
    enabled: enabled ?? this.enabled,
    oauthClientId: oauthClientId.present
        ? oauthClientId.value
        : this.oauthClientId,
    oauthClientSecret: oauthClientSecret.present
        ? oauthClientSecret.value
        : this.oauthClientSecret,
    oauthTokenEndpoint: oauthTokenEndpoint.present
        ? oauthTokenEndpoint.value
        : this.oauthTokenEndpoint,
    oauthResource: oauthResource.present
        ? oauthResource.value
        : this.oauthResource,
    oauthScopes: oauthScopes.present ? oauthScopes.value : this.oauthScopes,
    oauthAccessToken: oauthAccessToken.present
        ? oauthAccessToken.value
        : this.oauthAccessToken,
    oauthRefreshToken: oauthRefreshToken.present
        ? oauthRefreshToken.value
        : this.oauthRefreshToken,
    oauthExpiresAt: oauthExpiresAt.present
        ? oauthExpiresAt.value
        : this.oauthExpiresAt,
    oauthConnectedAt: oauthConnectedAt.present
        ? oauthConnectedAt.value
        : this.oauthConnectedAt,
  );
  ExternalMcpServersTableData copyWithCompanion(
    ExternalMcpServersTableCompanion data,
  ) {
    return ExternalMcpServersTableData(
      id: data.id.present ? data.id.value : this.id,
      label: data.label.present ? data.label.value : this.label,
      url: data.url.present ? data.url.value : this.url,
      authHeader: data.authHeader.present
          ? data.authHeader.value
          : this.authHeader,
      defaultPolicy: data.defaultPolicy.present
          ? data.defaultPolicy.value
          : this.defaultPolicy,
      cachedToolsJson: data.cachedToolsJson.present
          ? data.cachedToolsJson.value
          : this.cachedToolsJson,
      lastSyncedAt: data.lastSyncedAt.present
          ? data.lastSyncedAt.value
          : this.lastSyncedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      oauthClientId: data.oauthClientId.present
          ? data.oauthClientId.value
          : this.oauthClientId,
      oauthClientSecret: data.oauthClientSecret.present
          ? data.oauthClientSecret.value
          : this.oauthClientSecret,
      oauthTokenEndpoint: data.oauthTokenEndpoint.present
          ? data.oauthTokenEndpoint.value
          : this.oauthTokenEndpoint,
      oauthResource: data.oauthResource.present
          ? data.oauthResource.value
          : this.oauthResource,
      oauthScopes: data.oauthScopes.present
          ? data.oauthScopes.value
          : this.oauthScopes,
      oauthAccessToken: data.oauthAccessToken.present
          ? data.oauthAccessToken.value
          : this.oauthAccessToken,
      oauthRefreshToken: data.oauthRefreshToken.present
          ? data.oauthRefreshToken.value
          : this.oauthRefreshToken,
      oauthExpiresAt: data.oauthExpiresAt.present
          ? data.oauthExpiresAt.value
          : this.oauthExpiresAt,
      oauthConnectedAt: data.oauthConnectedAt.present
          ? data.oauthConnectedAt.value
          : this.oauthConnectedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ExternalMcpServersTableData(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('url: $url, ')
          ..write('authHeader: $authHeader, ')
          ..write('defaultPolicy: $defaultPolicy, ')
          ..write('cachedToolsJson: $cachedToolsJson, ')
          ..write('lastSyncedAt: $lastSyncedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('enabled: $enabled, ')
          ..write('oauthClientId: $oauthClientId, ')
          ..write('oauthClientSecret: $oauthClientSecret, ')
          ..write('oauthTokenEndpoint: $oauthTokenEndpoint, ')
          ..write('oauthResource: $oauthResource, ')
          ..write('oauthScopes: $oauthScopes, ')
          ..write('oauthAccessToken: $oauthAccessToken, ')
          ..write('oauthRefreshToken: $oauthRefreshToken, ')
          ..write('oauthExpiresAt: $oauthExpiresAt, ')
          ..write('oauthConnectedAt: $oauthConnectedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    label,
    url,
    authHeader,
    defaultPolicy,
    cachedToolsJson,
    lastSyncedAt,
    createdAt,
    enabled,
    oauthClientId,
    oauthClientSecret,
    oauthTokenEndpoint,
    oauthResource,
    oauthScopes,
    oauthAccessToken,
    oauthRefreshToken,
    oauthExpiresAt,
    oauthConnectedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ExternalMcpServersTableData &&
          other.id == this.id &&
          other.label == this.label &&
          other.url == this.url &&
          other.authHeader == this.authHeader &&
          other.defaultPolicy == this.defaultPolicy &&
          other.cachedToolsJson == this.cachedToolsJson &&
          other.lastSyncedAt == this.lastSyncedAt &&
          other.createdAt == this.createdAt &&
          other.enabled == this.enabled &&
          other.oauthClientId == this.oauthClientId &&
          other.oauthClientSecret == this.oauthClientSecret &&
          other.oauthTokenEndpoint == this.oauthTokenEndpoint &&
          other.oauthResource == this.oauthResource &&
          other.oauthScopes == this.oauthScopes &&
          other.oauthAccessToken == this.oauthAccessToken &&
          other.oauthRefreshToken == this.oauthRefreshToken &&
          other.oauthExpiresAt == this.oauthExpiresAt &&
          other.oauthConnectedAt == this.oauthConnectedAt);
}

class ExternalMcpServersTableCompanion
    extends UpdateCompanion<ExternalMcpServersTableData> {
  final Value<String> id;
  final Value<String> label;
  final Value<String> url;
  final Value<String?> authHeader;
  final Value<String> defaultPolicy;
  final Value<String> cachedToolsJson;
  final Value<DateTime?> lastSyncedAt;
  final Value<DateTime> createdAt;
  final Value<bool> enabled;
  final Value<String?> oauthClientId;
  final Value<String?> oauthClientSecret;
  final Value<String?> oauthTokenEndpoint;
  final Value<String?> oauthResource;
  final Value<String?> oauthScopes;
  final Value<String?> oauthAccessToken;
  final Value<String?> oauthRefreshToken;
  final Value<DateTime?> oauthExpiresAt;
  final Value<DateTime?> oauthConnectedAt;
  final Value<int> rowid;
  const ExternalMcpServersTableCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.url = const Value.absent(),
    this.authHeader = const Value.absent(),
    this.defaultPolicy = const Value.absent(),
    this.cachedToolsJson = const Value.absent(),
    this.lastSyncedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.enabled = const Value.absent(),
    this.oauthClientId = const Value.absent(),
    this.oauthClientSecret = const Value.absent(),
    this.oauthTokenEndpoint = const Value.absent(),
    this.oauthResource = const Value.absent(),
    this.oauthScopes = const Value.absent(),
    this.oauthAccessToken = const Value.absent(),
    this.oauthRefreshToken = const Value.absent(),
    this.oauthExpiresAt = const Value.absent(),
    this.oauthConnectedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ExternalMcpServersTableCompanion.insert({
    required String id,
    required String label,
    required String url,
    this.authHeader = const Value.absent(),
    this.defaultPolicy = const Value.absent(),
    this.cachedToolsJson = const Value.absent(),
    this.lastSyncedAt = const Value.absent(),
    required DateTime createdAt,
    this.enabled = const Value.absent(),
    this.oauthClientId = const Value.absent(),
    this.oauthClientSecret = const Value.absent(),
    this.oauthTokenEndpoint = const Value.absent(),
    this.oauthResource = const Value.absent(),
    this.oauthScopes = const Value.absent(),
    this.oauthAccessToken = const Value.absent(),
    this.oauthRefreshToken = const Value.absent(),
    this.oauthExpiresAt = const Value.absent(),
    this.oauthConnectedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       label = Value(label),
       url = Value(url),
       createdAt = Value(createdAt);
  static Insertable<ExternalMcpServersTableData> custom({
    Expression<String>? id,
    Expression<String>? label,
    Expression<String>? url,
    Expression<String>? authHeader,
    Expression<String>? defaultPolicy,
    Expression<String>? cachedToolsJson,
    Expression<DateTime>? lastSyncedAt,
    Expression<DateTime>? createdAt,
    Expression<bool>? enabled,
    Expression<String>? oauthClientId,
    Expression<String>? oauthClientSecret,
    Expression<String>? oauthTokenEndpoint,
    Expression<String>? oauthResource,
    Expression<String>? oauthScopes,
    Expression<String>? oauthAccessToken,
    Expression<String>? oauthRefreshToken,
    Expression<DateTime>? oauthExpiresAt,
    Expression<DateTime>? oauthConnectedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (label != null) 'label': label,
      if (url != null) 'url': url,
      if (authHeader != null) 'auth_header': authHeader,
      if (defaultPolicy != null) 'default_policy': defaultPolicy,
      if (cachedToolsJson != null) 'cached_tools_json': cachedToolsJson,
      if (lastSyncedAt != null) 'last_synced_at': lastSyncedAt,
      if (createdAt != null) 'created_at': createdAt,
      if (enabled != null) 'enabled': enabled,
      if (oauthClientId != null) 'oauth_client_id': oauthClientId,
      if (oauthClientSecret != null) 'oauth_client_secret': oauthClientSecret,
      if (oauthTokenEndpoint != null)
        'oauth_token_endpoint': oauthTokenEndpoint,
      if (oauthResource != null) 'oauth_resource': oauthResource,
      if (oauthScopes != null) 'oauth_scopes': oauthScopes,
      if (oauthAccessToken != null) 'oauth_access_token': oauthAccessToken,
      if (oauthRefreshToken != null) 'oauth_refresh_token': oauthRefreshToken,
      if (oauthExpiresAt != null) 'oauth_expires_at': oauthExpiresAt,
      if (oauthConnectedAt != null) 'oauth_connected_at': oauthConnectedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ExternalMcpServersTableCompanion copyWith({
    Value<String>? id,
    Value<String>? label,
    Value<String>? url,
    Value<String?>? authHeader,
    Value<String>? defaultPolicy,
    Value<String>? cachedToolsJson,
    Value<DateTime?>? lastSyncedAt,
    Value<DateTime>? createdAt,
    Value<bool>? enabled,
    Value<String?>? oauthClientId,
    Value<String?>? oauthClientSecret,
    Value<String?>? oauthTokenEndpoint,
    Value<String?>? oauthResource,
    Value<String?>? oauthScopes,
    Value<String?>? oauthAccessToken,
    Value<String?>? oauthRefreshToken,
    Value<DateTime?>? oauthExpiresAt,
    Value<DateTime?>? oauthConnectedAt,
    Value<int>? rowid,
  }) {
    return ExternalMcpServersTableCompanion(
      id: id ?? this.id,
      label: label ?? this.label,
      url: url ?? this.url,
      authHeader: authHeader ?? this.authHeader,
      defaultPolicy: defaultPolicy ?? this.defaultPolicy,
      cachedToolsJson: cachedToolsJson ?? this.cachedToolsJson,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      createdAt: createdAt ?? this.createdAt,
      enabled: enabled ?? this.enabled,
      oauthClientId: oauthClientId ?? this.oauthClientId,
      oauthClientSecret: oauthClientSecret ?? this.oauthClientSecret,
      oauthTokenEndpoint: oauthTokenEndpoint ?? this.oauthTokenEndpoint,
      oauthResource: oauthResource ?? this.oauthResource,
      oauthScopes: oauthScopes ?? this.oauthScopes,
      oauthAccessToken: oauthAccessToken ?? this.oauthAccessToken,
      oauthRefreshToken: oauthRefreshToken ?? this.oauthRefreshToken,
      oauthExpiresAt: oauthExpiresAt ?? this.oauthExpiresAt,
      oauthConnectedAt: oauthConnectedAt ?? this.oauthConnectedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (url.present) {
      map['url'] = Variable<String>(url.value);
    }
    if (authHeader.present) {
      map['auth_header'] = Variable<String>(authHeader.value);
    }
    if (defaultPolicy.present) {
      map['default_policy'] = Variable<String>(defaultPolicy.value);
    }
    if (cachedToolsJson.present) {
      map['cached_tools_json'] = Variable<String>(cachedToolsJson.value);
    }
    if (lastSyncedAt.present) {
      map['last_synced_at'] = Variable<DateTime>(lastSyncedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (oauthClientId.present) {
      map['oauth_client_id'] = Variable<String>(oauthClientId.value);
    }
    if (oauthClientSecret.present) {
      map['oauth_client_secret'] = Variable<String>(oauthClientSecret.value);
    }
    if (oauthTokenEndpoint.present) {
      map['oauth_token_endpoint'] = Variable<String>(oauthTokenEndpoint.value);
    }
    if (oauthResource.present) {
      map['oauth_resource'] = Variable<String>(oauthResource.value);
    }
    if (oauthScopes.present) {
      map['oauth_scopes'] = Variable<String>(oauthScopes.value);
    }
    if (oauthAccessToken.present) {
      map['oauth_access_token'] = Variable<String>(oauthAccessToken.value);
    }
    if (oauthRefreshToken.present) {
      map['oauth_refresh_token'] = Variable<String>(oauthRefreshToken.value);
    }
    if (oauthExpiresAt.present) {
      map['oauth_expires_at'] = Variable<DateTime>(oauthExpiresAt.value);
    }
    if (oauthConnectedAt.present) {
      map['oauth_connected_at'] = Variable<DateTime>(oauthConnectedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ExternalMcpServersTableCompanion(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('url: $url, ')
          ..write('authHeader: $authHeader, ')
          ..write('defaultPolicy: $defaultPolicy, ')
          ..write('cachedToolsJson: $cachedToolsJson, ')
          ..write('lastSyncedAt: $lastSyncedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('enabled: $enabled, ')
          ..write('oauthClientId: $oauthClientId, ')
          ..write('oauthClientSecret: $oauthClientSecret, ')
          ..write('oauthTokenEndpoint: $oauthTokenEndpoint, ')
          ..write('oauthResource: $oauthResource, ')
          ..write('oauthScopes: $oauthScopes, ')
          ..write('oauthAccessToken: $oauthAccessToken, ')
          ..write('oauthRefreshToken: $oauthRefreshToken, ')
          ..write('oauthExpiresAt: $oauthExpiresAt, ')
          ..write('oauthConnectedAt: $oauthConnectedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AgentMemoryTableTable extends AgentMemoryTable
    with TableInfo<$AgentMemoryTableTable, AgentMemoryTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AgentMemoryTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'agent_memory_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<AgentMemoryTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  AgentMemoryTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AgentMemoryTableData(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $AgentMemoryTableTable createAlias(String alias) {
    return $AgentMemoryTableTable(attachedDatabase, alias);
  }
}

class AgentMemoryTableData extends DataClass
    implements Insertable<AgentMemoryTableData> {
  final String key;
  final String value;
  final DateTime updatedAt;
  const AgentMemoryTableData({
    required this.key,
    required this.value,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  AgentMemoryTableCompanion toCompanion(bool nullToAbsent) {
    return AgentMemoryTableCompanion(
      key: Value(key),
      value: Value(value),
      updatedAt: Value(updatedAt),
    );
  }

  factory AgentMemoryTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AgentMemoryTableData(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  AgentMemoryTableData copyWith({
    String? key,
    String? value,
    DateTime? updatedAt,
  }) => AgentMemoryTableData(
    key: key ?? this.key,
    value: value ?? this.value,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  AgentMemoryTableData copyWithCompanion(AgentMemoryTableCompanion data) {
    return AgentMemoryTableData(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgentMemoryTableData(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgentMemoryTableData &&
          other.key == this.key &&
          other.value == this.value &&
          other.updatedAt == this.updatedAt);
}

class AgentMemoryTableCompanion extends UpdateCompanion<AgentMemoryTableData> {
  final Value<String> key;
  final Value<String> value;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const AgentMemoryTableCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgentMemoryTableCompanion.insert({
    required String key,
    required String value,
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value),
       updatedAt = Value(updatedAt);
  static Insertable<AgentMemoryTableData> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgentMemoryTableCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return AgentMemoryTableCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AgentMemoryTableCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $McpPeersTableTable extends McpPeersTable
    with TableInfo<$McpPeersTableTable, McpPeersTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $McpPeersTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endpointMeta = const VerificationMeta(
    'endpoint',
  );
  @override
  late final GeneratedColumn<String> endpoint = GeneratedColumn<String>(
    'endpoint',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _serverPublicKeyB64Meta =
      const VerificationMeta('serverPublicKeyB64');
  @override
  late final GeneratedColumn<String> serverPublicKeyB64 =
      GeneratedColumn<String>(
        'server_public_key_b64',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _publicKeyFingerprintMeta =
      const VerificationMeta('publicKeyFingerprint');
  @override
  late final GeneratedColumn<String> publicKeyFingerprint =
      GeneratedColumn<String>(
        'public_key_fingerprint',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _devicePrivateKeyB64Meta =
      const VerificationMeta('devicePrivateKeyB64');
  @override
  late final GeneratedColumn<String> devicePrivateKeyB64 =
      GeneratedColumn<String>(
        'device_private_key_b64',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _lastSyncedAtMeta = const VerificationMeta(
    'lastSyncedAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastSyncedAt = GeneratedColumn<DateTime>(
    'last_synced_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    label,
    endpoint,
    serverPublicKeyB64,
    publicKeyFingerprint,
    devicePrivateKeyB64,
    lastSyncedAt,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'mcp_peers_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<McpPeersTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('label')) {
      context.handle(
        _labelMeta,
        label.isAcceptableOrUnknown(data['label']!, _labelMeta),
      );
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('endpoint')) {
      context.handle(
        _endpointMeta,
        endpoint.isAcceptableOrUnknown(data['endpoint']!, _endpointMeta),
      );
    } else if (isInserting) {
      context.missing(_endpointMeta);
    }
    if (data.containsKey('server_public_key_b64')) {
      context.handle(
        _serverPublicKeyB64Meta,
        serverPublicKeyB64.isAcceptableOrUnknown(
          data['server_public_key_b64']!,
          _serverPublicKeyB64Meta,
        ),
      );
    } else if (isInserting) {
      context.missing(_serverPublicKeyB64Meta);
    }
    if (data.containsKey('public_key_fingerprint')) {
      context.handle(
        _publicKeyFingerprintMeta,
        publicKeyFingerprint.isAcceptableOrUnknown(
          data['public_key_fingerprint']!,
          _publicKeyFingerprintMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_publicKeyFingerprintMeta);
    }
    if (data.containsKey('device_private_key_b64')) {
      context.handle(
        _devicePrivateKeyB64Meta,
        devicePrivateKeyB64.isAcceptableOrUnknown(
          data['device_private_key_b64']!,
          _devicePrivateKeyB64Meta,
        ),
      );
    } else if (isInserting) {
      context.missing(_devicePrivateKeyB64Meta);
    }
    if (data.containsKey('last_synced_at')) {
      context.handle(
        _lastSyncedAtMeta,
        lastSyncedAt.isAcceptableOrUnknown(
          data['last_synced_at']!,
          _lastSyncedAtMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  McpPeersTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return McpPeersTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      label: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}label'],
      )!,
      endpoint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}endpoint'],
      )!,
      serverPublicKeyB64: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}server_public_key_b64'],
      )!,
      publicKeyFingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}public_key_fingerprint'],
      )!,
      devicePrivateKeyB64: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_private_key_b64'],
      )!,
      lastSyncedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_synced_at'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $McpPeersTableTable createAlias(String alias) {
    return $McpPeersTableTable(attachedDatabase, alias);
  }
}

class McpPeersTableData extends DataClass
    implements Insertable<McpPeersTableData> {
  final String id;
  final String label;
  final String endpoint;
  final String serverPublicKeyB64;
  final String publicKeyFingerprint;
  final String devicePrivateKeyB64;
  final DateTime? lastSyncedAt;
  final DateTime createdAt;
  const McpPeersTableData({
    required this.id,
    required this.label,
    required this.endpoint,
    required this.serverPublicKeyB64,
    required this.publicKeyFingerprint,
    required this.devicePrivateKeyB64,
    this.lastSyncedAt,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['label'] = Variable<String>(label);
    map['endpoint'] = Variable<String>(endpoint);
    map['server_public_key_b64'] = Variable<String>(serverPublicKeyB64);
    map['public_key_fingerprint'] = Variable<String>(publicKeyFingerprint);
    map['device_private_key_b64'] = Variable<String>(devicePrivateKeyB64);
    if (!nullToAbsent || lastSyncedAt != null) {
      map['last_synced_at'] = Variable<DateTime>(lastSyncedAt);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  McpPeersTableCompanion toCompanion(bool nullToAbsent) {
    return McpPeersTableCompanion(
      id: Value(id),
      label: Value(label),
      endpoint: Value(endpoint),
      serverPublicKeyB64: Value(serverPublicKeyB64),
      publicKeyFingerprint: Value(publicKeyFingerprint),
      devicePrivateKeyB64: Value(devicePrivateKeyB64),
      lastSyncedAt: lastSyncedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastSyncedAt),
      createdAt: Value(createdAt),
    );
  }

  factory McpPeersTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return McpPeersTableData(
      id: serializer.fromJson<String>(json['id']),
      label: serializer.fromJson<String>(json['label']),
      endpoint: serializer.fromJson<String>(json['endpoint']),
      serverPublicKeyB64: serializer.fromJson<String>(
        json['serverPublicKeyB64'],
      ),
      publicKeyFingerprint: serializer.fromJson<String>(
        json['publicKeyFingerprint'],
      ),
      devicePrivateKeyB64: serializer.fromJson<String>(
        json['devicePrivateKeyB64'],
      ),
      lastSyncedAt: serializer.fromJson<DateTime?>(json['lastSyncedAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'label': serializer.toJson<String>(label),
      'endpoint': serializer.toJson<String>(endpoint),
      'serverPublicKeyB64': serializer.toJson<String>(serverPublicKeyB64),
      'publicKeyFingerprint': serializer.toJson<String>(publicKeyFingerprint),
      'devicePrivateKeyB64': serializer.toJson<String>(devicePrivateKeyB64),
      'lastSyncedAt': serializer.toJson<DateTime?>(lastSyncedAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  McpPeersTableData copyWith({
    String? id,
    String? label,
    String? endpoint,
    String? serverPublicKeyB64,
    String? publicKeyFingerprint,
    String? devicePrivateKeyB64,
    Value<DateTime?> lastSyncedAt = const Value.absent(),
    DateTime? createdAt,
  }) => McpPeersTableData(
    id: id ?? this.id,
    label: label ?? this.label,
    endpoint: endpoint ?? this.endpoint,
    serverPublicKeyB64: serverPublicKeyB64 ?? this.serverPublicKeyB64,
    publicKeyFingerprint: publicKeyFingerprint ?? this.publicKeyFingerprint,
    devicePrivateKeyB64: devicePrivateKeyB64 ?? this.devicePrivateKeyB64,
    lastSyncedAt: lastSyncedAt.present ? lastSyncedAt.value : this.lastSyncedAt,
    createdAt: createdAt ?? this.createdAt,
  );
  McpPeersTableData copyWithCompanion(McpPeersTableCompanion data) {
    return McpPeersTableData(
      id: data.id.present ? data.id.value : this.id,
      label: data.label.present ? data.label.value : this.label,
      endpoint: data.endpoint.present ? data.endpoint.value : this.endpoint,
      serverPublicKeyB64: data.serverPublicKeyB64.present
          ? data.serverPublicKeyB64.value
          : this.serverPublicKeyB64,
      publicKeyFingerprint: data.publicKeyFingerprint.present
          ? data.publicKeyFingerprint.value
          : this.publicKeyFingerprint,
      devicePrivateKeyB64: data.devicePrivateKeyB64.present
          ? data.devicePrivateKeyB64.value
          : this.devicePrivateKeyB64,
      lastSyncedAt: data.lastSyncedAt.present
          ? data.lastSyncedAt.value
          : this.lastSyncedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('McpPeersTableData(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('endpoint: $endpoint, ')
          ..write('serverPublicKeyB64: $serverPublicKeyB64, ')
          ..write('publicKeyFingerprint: $publicKeyFingerprint, ')
          ..write('devicePrivateKeyB64: $devicePrivateKeyB64, ')
          ..write('lastSyncedAt: $lastSyncedAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    label,
    endpoint,
    serverPublicKeyB64,
    publicKeyFingerprint,
    devicePrivateKeyB64,
    lastSyncedAt,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is McpPeersTableData &&
          other.id == this.id &&
          other.label == this.label &&
          other.endpoint == this.endpoint &&
          other.serverPublicKeyB64 == this.serverPublicKeyB64 &&
          other.publicKeyFingerprint == this.publicKeyFingerprint &&
          other.devicePrivateKeyB64 == this.devicePrivateKeyB64 &&
          other.lastSyncedAt == this.lastSyncedAt &&
          other.createdAt == this.createdAt);
}

class McpPeersTableCompanion extends UpdateCompanion<McpPeersTableData> {
  final Value<String> id;
  final Value<String> label;
  final Value<String> endpoint;
  final Value<String> serverPublicKeyB64;
  final Value<String> publicKeyFingerprint;
  final Value<String> devicePrivateKeyB64;
  final Value<DateTime?> lastSyncedAt;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const McpPeersTableCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.endpoint = const Value.absent(),
    this.serverPublicKeyB64 = const Value.absent(),
    this.publicKeyFingerprint = const Value.absent(),
    this.devicePrivateKeyB64 = const Value.absent(),
    this.lastSyncedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  McpPeersTableCompanion.insert({
    required String id,
    required String label,
    required String endpoint,
    required String serverPublicKeyB64,
    required String publicKeyFingerprint,
    required String devicePrivateKeyB64,
    this.lastSyncedAt = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       label = Value(label),
       endpoint = Value(endpoint),
       serverPublicKeyB64 = Value(serverPublicKeyB64),
       publicKeyFingerprint = Value(publicKeyFingerprint),
       devicePrivateKeyB64 = Value(devicePrivateKeyB64),
       createdAt = Value(createdAt);
  static Insertable<McpPeersTableData> custom({
    Expression<String>? id,
    Expression<String>? label,
    Expression<String>? endpoint,
    Expression<String>? serverPublicKeyB64,
    Expression<String>? publicKeyFingerprint,
    Expression<String>? devicePrivateKeyB64,
    Expression<DateTime>? lastSyncedAt,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (label != null) 'label': label,
      if (endpoint != null) 'endpoint': endpoint,
      if (serverPublicKeyB64 != null)
        'server_public_key_b64': serverPublicKeyB64,
      if (publicKeyFingerprint != null)
        'public_key_fingerprint': publicKeyFingerprint,
      if (devicePrivateKeyB64 != null)
        'device_private_key_b64': devicePrivateKeyB64,
      if (lastSyncedAt != null) 'last_synced_at': lastSyncedAt,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  McpPeersTableCompanion copyWith({
    Value<String>? id,
    Value<String>? label,
    Value<String>? endpoint,
    Value<String>? serverPublicKeyB64,
    Value<String>? publicKeyFingerprint,
    Value<String>? devicePrivateKeyB64,
    Value<DateTime?>? lastSyncedAt,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return McpPeersTableCompanion(
      id: id ?? this.id,
      label: label ?? this.label,
      endpoint: endpoint ?? this.endpoint,
      serverPublicKeyB64: serverPublicKeyB64 ?? this.serverPublicKeyB64,
      publicKeyFingerprint: publicKeyFingerprint ?? this.publicKeyFingerprint,
      devicePrivateKeyB64: devicePrivateKeyB64 ?? this.devicePrivateKeyB64,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (endpoint.present) {
      map['endpoint'] = Variable<String>(endpoint.value);
    }
    if (serverPublicKeyB64.present) {
      map['server_public_key_b64'] = Variable<String>(serverPublicKeyB64.value);
    }
    if (publicKeyFingerprint.present) {
      map['public_key_fingerprint'] = Variable<String>(
        publicKeyFingerprint.value,
      );
    }
    if (devicePrivateKeyB64.present) {
      map['device_private_key_b64'] = Variable<String>(
        devicePrivateKeyB64.value,
      );
    }
    if (lastSyncedAt.present) {
      map['last_synced_at'] = Variable<DateTime>(lastSyncedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('McpPeersTableCompanion(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('endpoint: $endpoint, ')
          ..write('serverPublicKeyB64: $serverPublicKeyB64, ')
          ..write('publicKeyFingerprint: $publicKeyFingerprint, ')
          ..write('devicePrivateKeyB64: $devicePrivateKeyB64, ')
          ..write('lastSyncedAt: $lastSyncedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AutomationsTableTable extends AutomationsTable
    with TableInfo<$AutomationsTableTable, AutomationsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AutomationsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _intervalMinutesMeta = const VerificationMeta(
    'intervalMinutes',
  );
  @override
  late final GeneratedColumn<int> intervalMinutes = GeneratedColumn<int>(
    'interval_minutes',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _nextRunAtMeta = const VerificationMeta(
    'nextRunAt',
  );
  @override
  late final GeneratedColumn<DateTime> nextRunAt = GeneratedColumn<DateTime>(
    'next_run_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetNodeIdMeta = const VerificationMeta(
    'targetNodeId',
  );
  @override
  late final GeneratedColumn<String> targetNodeId = GeneratedColumn<String>(
    'target_node_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _targetEndpointIdMeta = const VerificationMeta(
    'targetEndpointId',
  );
  @override
  late final GeneratedColumn<String> targetEndpointId = GeneratedColumn<String>(
    'target_endpoint_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _commandOrPromptMeta = const VerificationMeta(
    'commandOrPrompt',
  );
  @override
  late final GeneratedColumn<String> commandOrPrompt = GeneratedColumn<String>(
    'command_or_prompt',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _notifyConditionMeta = const VerificationMeta(
    'notifyCondition',
  );
  @override
  late final GeneratedColumn<String> notifyCondition = GeneratedColumn<String>(
    'notify_condition',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('always'),
  );
  static const VerificationMeta _lastRunAtMeta = const VerificationMeta(
    'lastRunAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastRunAt = GeneratedColumn<DateTime>(
    'last_run_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastStatusMeta = const VerificationMeta(
    'lastStatus',
  );
  @override
  late final GeneratedColumn<String> lastStatus = GeneratedColumn<String>(
    'last_status',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    kind,
    enabled,
    intervalMinutes,
    nextRunAt,
    targetNodeId,
    targetEndpointId,
    commandOrPrompt,
    notifyCondition,
    lastRunAt,
    lastStatus,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'automations_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<AutomationsTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('interval_minutes')) {
      context.handle(
        _intervalMinutesMeta,
        intervalMinutes.isAcceptableOrUnknown(
          data['interval_minutes']!,
          _intervalMinutesMeta,
        ),
      );
    }
    if (data.containsKey('next_run_at')) {
      context.handle(
        _nextRunAtMeta,
        nextRunAt.isAcceptableOrUnknown(data['next_run_at']!, _nextRunAtMeta),
      );
    } else if (isInserting) {
      context.missing(_nextRunAtMeta);
    }
    if (data.containsKey('target_node_id')) {
      context.handle(
        _targetNodeIdMeta,
        targetNodeId.isAcceptableOrUnknown(
          data['target_node_id']!,
          _targetNodeIdMeta,
        ),
      );
    }
    if (data.containsKey('target_endpoint_id')) {
      context.handle(
        _targetEndpointIdMeta,
        targetEndpointId.isAcceptableOrUnknown(
          data['target_endpoint_id']!,
          _targetEndpointIdMeta,
        ),
      );
    }
    if (data.containsKey('command_or_prompt')) {
      context.handle(
        _commandOrPromptMeta,
        commandOrPrompt.isAcceptableOrUnknown(
          data['command_or_prompt']!,
          _commandOrPromptMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_commandOrPromptMeta);
    }
    if (data.containsKey('notify_condition')) {
      context.handle(
        _notifyConditionMeta,
        notifyCondition.isAcceptableOrUnknown(
          data['notify_condition']!,
          _notifyConditionMeta,
        ),
      );
    }
    if (data.containsKey('last_run_at')) {
      context.handle(
        _lastRunAtMeta,
        lastRunAt.isAcceptableOrUnknown(data['last_run_at']!, _lastRunAtMeta),
      );
    }
    if (data.containsKey('last_status')) {
      context.handle(
        _lastStatusMeta,
        lastStatus.isAcceptableOrUnknown(data['last_status']!, _lastStatusMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AutomationsTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AutomationsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      intervalMinutes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}interval_minutes'],
      ),
      nextRunAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}next_run_at'],
      )!,
      targetNodeId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_node_id'],
      ),
      targetEndpointId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_endpoint_id'],
      ),
      commandOrPrompt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}command_or_prompt'],
      )!,
      notifyCondition: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}notify_condition'],
      )!,
      lastRunAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_run_at'],
      ),
      lastStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_status'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $AutomationsTableTable createAlias(String alias) {
    return $AutomationsTableTable(attachedDatabase, alias);
  }
}

class AutomationsTableData extends DataClass
    implements Insertable<AutomationsTableData> {
  final String id;
  final String title;
  final String kind;
  final bool enabled;
  final int? intervalMinutes;
  final DateTime nextRunAt;
  final String? targetNodeId;
  final String? targetEndpointId;
  final String commandOrPrompt;
  final String notifyCondition;
  final DateTime? lastRunAt;
  final String? lastStatus;
  final DateTime createdAt;
  const AutomationsTableData({
    required this.id,
    required this.title,
    required this.kind,
    required this.enabled,
    this.intervalMinutes,
    required this.nextRunAt,
    this.targetNodeId,
    this.targetEndpointId,
    required this.commandOrPrompt,
    required this.notifyCondition,
    this.lastRunAt,
    this.lastStatus,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['kind'] = Variable<String>(kind);
    map['enabled'] = Variable<bool>(enabled);
    if (!nullToAbsent || intervalMinutes != null) {
      map['interval_minutes'] = Variable<int>(intervalMinutes);
    }
    map['next_run_at'] = Variable<DateTime>(nextRunAt);
    if (!nullToAbsent || targetNodeId != null) {
      map['target_node_id'] = Variable<String>(targetNodeId);
    }
    if (!nullToAbsent || targetEndpointId != null) {
      map['target_endpoint_id'] = Variable<String>(targetEndpointId);
    }
    map['command_or_prompt'] = Variable<String>(commandOrPrompt);
    map['notify_condition'] = Variable<String>(notifyCondition);
    if (!nullToAbsent || lastRunAt != null) {
      map['last_run_at'] = Variable<DateTime>(lastRunAt);
    }
    if (!nullToAbsent || lastStatus != null) {
      map['last_status'] = Variable<String>(lastStatus);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  AutomationsTableCompanion toCompanion(bool nullToAbsent) {
    return AutomationsTableCompanion(
      id: Value(id),
      title: Value(title),
      kind: Value(kind),
      enabled: Value(enabled),
      intervalMinutes: intervalMinutes == null && nullToAbsent
          ? const Value.absent()
          : Value(intervalMinutes),
      nextRunAt: Value(nextRunAt),
      targetNodeId: targetNodeId == null && nullToAbsent
          ? const Value.absent()
          : Value(targetNodeId),
      targetEndpointId: targetEndpointId == null && nullToAbsent
          ? const Value.absent()
          : Value(targetEndpointId),
      commandOrPrompt: Value(commandOrPrompt),
      notifyCondition: Value(notifyCondition),
      lastRunAt: lastRunAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastRunAt),
      lastStatus: lastStatus == null && nullToAbsent
          ? const Value.absent()
          : Value(lastStatus),
      createdAt: Value(createdAt),
    );
  }

  factory AutomationsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AutomationsTableData(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      kind: serializer.fromJson<String>(json['kind']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      intervalMinutes: serializer.fromJson<int?>(json['intervalMinutes']),
      nextRunAt: serializer.fromJson<DateTime>(json['nextRunAt']),
      targetNodeId: serializer.fromJson<String?>(json['targetNodeId']),
      targetEndpointId: serializer.fromJson<String?>(json['targetEndpointId']),
      commandOrPrompt: serializer.fromJson<String>(json['commandOrPrompt']),
      notifyCondition: serializer.fromJson<String>(json['notifyCondition']),
      lastRunAt: serializer.fromJson<DateTime?>(json['lastRunAt']),
      lastStatus: serializer.fromJson<String?>(json['lastStatus']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'kind': serializer.toJson<String>(kind),
      'enabled': serializer.toJson<bool>(enabled),
      'intervalMinutes': serializer.toJson<int?>(intervalMinutes),
      'nextRunAt': serializer.toJson<DateTime>(nextRunAt),
      'targetNodeId': serializer.toJson<String?>(targetNodeId),
      'targetEndpointId': serializer.toJson<String?>(targetEndpointId),
      'commandOrPrompt': serializer.toJson<String>(commandOrPrompt),
      'notifyCondition': serializer.toJson<String>(notifyCondition),
      'lastRunAt': serializer.toJson<DateTime?>(lastRunAt),
      'lastStatus': serializer.toJson<String?>(lastStatus),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  AutomationsTableData copyWith({
    String? id,
    String? title,
    String? kind,
    bool? enabled,
    Value<int?> intervalMinutes = const Value.absent(),
    DateTime? nextRunAt,
    Value<String?> targetNodeId = const Value.absent(),
    Value<String?> targetEndpointId = const Value.absent(),
    String? commandOrPrompt,
    String? notifyCondition,
    Value<DateTime?> lastRunAt = const Value.absent(),
    Value<String?> lastStatus = const Value.absent(),
    DateTime? createdAt,
  }) => AutomationsTableData(
    id: id ?? this.id,
    title: title ?? this.title,
    kind: kind ?? this.kind,
    enabled: enabled ?? this.enabled,
    intervalMinutes: intervalMinutes.present
        ? intervalMinutes.value
        : this.intervalMinutes,
    nextRunAt: nextRunAt ?? this.nextRunAt,
    targetNodeId: targetNodeId.present ? targetNodeId.value : this.targetNodeId,
    targetEndpointId: targetEndpointId.present
        ? targetEndpointId.value
        : this.targetEndpointId,
    commandOrPrompt: commandOrPrompt ?? this.commandOrPrompt,
    notifyCondition: notifyCondition ?? this.notifyCondition,
    lastRunAt: lastRunAt.present ? lastRunAt.value : this.lastRunAt,
    lastStatus: lastStatus.present ? lastStatus.value : this.lastStatus,
    createdAt: createdAt ?? this.createdAt,
  );
  AutomationsTableData copyWithCompanion(AutomationsTableCompanion data) {
    return AutomationsTableData(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      kind: data.kind.present ? data.kind.value : this.kind,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      intervalMinutes: data.intervalMinutes.present
          ? data.intervalMinutes.value
          : this.intervalMinutes,
      nextRunAt: data.nextRunAt.present ? data.nextRunAt.value : this.nextRunAt,
      targetNodeId: data.targetNodeId.present
          ? data.targetNodeId.value
          : this.targetNodeId,
      targetEndpointId: data.targetEndpointId.present
          ? data.targetEndpointId.value
          : this.targetEndpointId,
      commandOrPrompt: data.commandOrPrompt.present
          ? data.commandOrPrompt.value
          : this.commandOrPrompt,
      notifyCondition: data.notifyCondition.present
          ? data.notifyCondition.value
          : this.notifyCondition,
      lastRunAt: data.lastRunAt.present ? data.lastRunAt.value : this.lastRunAt,
      lastStatus: data.lastStatus.present
          ? data.lastStatus.value
          : this.lastStatus,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AutomationsTableData(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('kind: $kind, ')
          ..write('enabled: $enabled, ')
          ..write('intervalMinutes: $intervalMinutes, ')
          ..write('nextRunAt: $nextRunAt, ')
          ..write('targetNodeId: $targetNodeId, ')
          ..write('targetEndpointId: $targetEndpointId, ')
          ..write('commandOrPrompt: $commandOrPrompt, ')
          ..write('notifyCondition: $notifyCondition, ')
          ..write('lastRunAt: $lastRunAt, ')
          ..write('lastStatus: $lastStatus, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    kind,
    enabled,
    intervalMinutes,
    nextRunAt,
    targetNodeId,
    targetEndpointId,
    commandOrPrompt,
    notifyCondition,
    lastRunAt,
    lastStatus,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AutomationsTableData &&
          other.id == this.id &&
          other.title == this.title &&
          other.kind == this.kind &&
          other.enabled == this.enabled &&
          other.intervalMinutes == this.intervalMinutes &&
          other.nextRunAt == this.nextRunAt &&
          other.targetNodeId == this.targetNodeId &&
          other.targetEndpointId == this.targetEndpointId &&
          other.commandOrPrompt == this.commandOrPrompt &&
          other.notifyCondition == this.notifyCondition &&
          other.lastRunAt == this.lastRunAt &&
          other.lastStatus == this.lastStatus &&
          other.createdAt == this.createdAt);
}

class AutomationsTableCompanion extends UpdateCompanion<AutomationsTableData> {
  final Value<String> id;
  final Value<String> title;
  final Value<String> kind;
  final Value<bool> enabled;
  final Value<int?> intervalMinutes;
  final Value<DateTime> nextRunAt;
  final Value<String?> targetNodeId;
  final Value<String?> targetEndpointId;
  final Value<String> commandOrPrompt;
  final Value<String> notifyCondition;
  final Value<DateTime?> lastRunAt;
  final Value<String?> lastStatus;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const AutomationsTableCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.kind = const Value.absent(),
    this.enabled = const Value.absent(),
    this.intervalMinutes = const Value.absent(),
    this.nextRunAt = const Value.absent(),
    this.targetNodeId = const Value.absent(),
    this.targetEndpointId = const Value.absent(),
    this.commandOrPrompt = const Value.absent(),
    this.notifyCondition = const Value.absent(),
    this.lastRunAt = const Value.absent(),
    this.lastStatus = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AutomationsTableCompanion.insert({
    required String id,
    required String title,
    required String kind,
    this.enabled = const Value.absent(),
    this.intervalMinutes = const Value.absent(),
    required DateTime nextRunAt,
    this.targetNodeId = const Value.absent(),
    this.targetEndpointId = const Value.absent(),
    required String commandOrPrompt,
    this.notifyCondition = const Value.absent(),
    this.lastRunAt = const Value.absent(),
    this.lastStatus = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       kind = Value(kind),
       nextRunAt = Value(nextRunAt),
       commandOrPrompt = Value(commandOrPrompt),
       createdAt = Value(createdAt);
  static Insertable<AutomationsTableData> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? kind,
    Expression<bool>? enabled,
    Expression<int>? intervalMinutes,
    Expression<DateTime>? nextRunAt,
    Expression<String>? targetNodeId,
    Expression<String>? targetEndpointId,
    Expression<String>? commandOrPrompt,
    Expression<String>? notifyCondition,
    Expression<DateTime>? lastRunAt,
    Expression<String>? lastStatus,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (kind != null) 'kind': kind,
      if (enabled != null) 'enabled': enabled,
      if (intervalMinutes != null) 'interval_minutes': intervalMinutes,
      if (nextRunAt != null) 'next_run_at': nextRunAt,
      if (targetNodeId != null) 'target_node_id': targetNodeId,
      if (targetEndpointId != null) 'target_endpoint_id': targetEndpointId,
      if (commandOrPrompt != null) 'command_or_prompt': commandOrPrompt,
      if (notifyCondition != null) 'notify_condition': notifyCondition,
      if (lastRunAt != null) 'last_run_at': lastRunAt,
      if (lastStatus != null) 'last_status': lastStatus,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AutomationsTableCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<String>? kind,
    Value<bool>? enabled,
    Value<int?>? intervalMinutes,
    Value<DateTime>? nextRunAt,
    Value<String?>? targetNodeId,
    Value<String?>? targetEndpointId,
    Value<String>? commandOrPrompt,
    Value<String>? notifyCondition,
    Value<DateTime?>? lastRunAt,
    Value<String?>? lastStatus,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return AutomationsTableCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      kind: kind ?? this.kind,
      enabled: enabled ?? this.enabled,
      intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      nextRunAt: nextRunAt ?? this.nextRunAt,
      targetNodeId: targetNodeId ?? this.targetNodeId,
      targetEndpointId: targetEndpointId ?? this.targetEndpointId,
      commandOrPrompt: commandOrPrompt ?? this.commandOrPrompt,
      notifyCondition: notifyCondition ?? this.notifyCondition,
      lastRunAt: lastRunAt ?? this.lastRunAt,
      lastStatus: lastStatus ?? this.lastStatus,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (intervalMinutes.present) {
      map['interval_minutes'] = Variable<int>(intervalMinutes.value);
    }
    if (nextRunAt.present) {
      map['next_run_at'] = Variable<DateTime>(nextRunAt.value);
    }
    if (targetNodeId.present) {
      map['target_node_id'] = Variable<String>(targetNodeId.value);
    }
    if (targetEndpointId.present) {
      map['target_endpoint_id'] = Variable<String>(targetEndpointId.value);
    }
    if (commandOrPrompt.present) {
      map['command_or_prompt'] = Variable<String>(commandOrPrompt.value);
    }
    if (notifyCondition.present) {
      map['notify_condition'] = Variable<String>(notifyCondition.value);
    }
    if (lastRunAt.present) {
      map['last_run_at'] = Variable<DateTime>(lastRunAt.value);
    }
    if (lastStatus.present) {
      map['last_status'] = Variable<String>(lastStatus.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AutomationsTableCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('kind: $kind, ')
          ..write('enabled: $enabled, ')
          ..write('intervalMinutes: $intervalMinutes, ')
          ..write('nextRunAt: $nextRunAt, ')
          ..write('targetNodeId: $targetNodeId, ')
          ..write('targetEndpointId: $targetEndpointId, ')
          ..write('commandOrPrompt: $commandOrPrompt, ')
          ..write('notifyCondition: $notifyCondition, ')
          ..write('lastRunAt: $lastRunAt, ')
          ..write('lastStatus: $lastStatus, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ProjectsTableTable extends ProjectsTable
    with TableInfo<$ProjectsTableTable, ProjectsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProjectsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, description, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'projects_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProjectsTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ProjectsTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProjectsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ProjectsTableTable createAlias(String alias) {
    return $ProjectsTableTable(attachedDatabase, alias);
  }
}

class ProjectsTableData extends DataClass
    implements Insertable<ProjectsTableData> {
  final String id;
  final String name;
  final String? description;
  final DateTime createdAt;
  const ProjectsTableData({
    required this.id,
    required this.name,
    this.description,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || description != null) {
      map['description'] = Variable<String>(description);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  ProjectsTableCompanion toCompanion(bool nullToAbsent) {
    return ProjectsTableCompanion(
      id: Value(id),
      name: Value(name),
      description: description == null && nullToAbsent
          ? const Value.absent()
          : Value(description),
      createdAt: Value(createdAt),
    );
  }

  factory ProjectsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProjectsTableData(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      description: serializer.fromJson<String?>(json['description']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'description': serializer.toJson<String?>(description),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  ProjectsTableData copyWith({
    String? id,
    String? name,
    Value<String?> description = const Value.absent(),
    DateTime? createdAt,
  }) => ProjectsTableData(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description.present ? description.value : this.description,
    createdAt: createdAt ?? this.createdAt,
  );
  ProjectsTableData copyWithCompanion(ProjectsTableCompanion data) {
    return ProjectsTableData(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      description: data.description.present
          ? data.description.value
          : this.description,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProjectsTableData(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, description, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProjectsTableData &&
          other.id == this.id &&
          other.name == this.name &&
          other.description == this.description &&
          other.createdAt == this.createdAt);
}

class ProjectsTableCompanion extends UpdateCompanion<ProjectsTableData> {
  final Value<String> id;
  final Value<String> name;
  final Value<String?> description;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const ProjectsTableCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.description = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProjectsTableCompanion.insert({
    required String id,
    required String name,
    this.description = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       createdAt = Value(createdAt);
  static Insertable<ProjectsTableData> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? description,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProjectsTableCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String?>? description,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return ProjectsTableCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProjectsTableCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DashboardPanelsTableTable extends DashboardPanelsTable
    with TableInfo<$DashboardPanelsTableTable, DashboardPanelsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DashboardPanelsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _projectIdMeta = const VerificationMeta(
    'projectId',
  );
  @override
  late final GeneratedColumn<String> projectId = GeneratedColumn<String>(
    'project_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subtitleMeta = const VerificationMeta(
    'subtitle',
  );
  @override
  late final GeneratedColumn<String> subtitle = GeneratedColumn<String>(
    'subtitle',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadJsonMeta = const VerificationMeta(
    'payloadJson',
  );
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
    'payload_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dataSourceJsonMeta = const VerificationMeta(
    'dataSourceJson',
  );
  @override
  late final GeneratedColumn<String> dataSourceJson = GeneratedColumn<String>(
    'data_source_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    projectId,
    title,
    subtitle,
    kind,
    payloadJson,
    dataSourceJson,
    updatedAt,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'dashboard_panels_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<DashboardPanelsTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('project_id')) {
      context.handle(
        _projectIdMeta,
        projectId.isAcceptableOrUnknown(data['project_id']!, _projectIdMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('subtitle')) {
      context.handle(
        _subtitleMeta,
        subtitle.isAcceptableOrUnknown(data['subtitle']!, _subtitleMeta),
      );
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
        _payloadJsonMeta,
        payloadJson.isAcceptableOrUnknown(
          data['payload_json']!,
          _payloadJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('data_source_json')) {
      context.handle(
        _dataSourceJsonMeta,
        dataSourceJson.isAcceptableOrUnknown(
          data['data_source_json']!,
          _dataSourceJsonMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DashboardPanelsTableData map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DashboardPanelsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      projectId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}project_id'],
      ),
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      subtitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subtitle'],
      ),
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      payloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_json'],
      )!,
      dataSourceJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data_source_json'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $DashboardPanelsTableTable createAlias(String alias) {
    return $DashboardPanelsTableTable(attachedDatabase, alias);
  }
}

class DashboardPanelsTableData extends DataClass
    implements Insertable<DashboardPanelsTableData> {
  final String id;
  final String? projectId;
  final String title;
  final String? subtitle;
  final String kind;
  final String payloadJson;
  final String? dataSourceJson;
  final DateTime updatedAt;
  final DateTime createdAt;
  const DashboardPanelsTableData({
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
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || projectId != null) {
      map['project_id'] = Variable<String>(projectId);
    }
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || subtitle != null) {
      map['subtitle'] = Variable<String>(subtitle);
    }
    map['kind'] = Variable<String>(kind);
    map['payload_json'] = Variable<String>(payloadJson);
    if (!nullToAbsent || dataSourceJson != null) {
      map['data_source_json'] = Variable<String>(dataSourceJson);
    }
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  DashboardPanelsTableCompanion toCompanion(bool nullToAbsent) {
    return DashboardPanelsTableCompanion(
      id: Value(id),
      projectId: projectId == null && nullToAbsent
          ? const Value.absent()
          : Value(projectId),
      title: Value(title),
      subtitle: subtitle == null && nullToAbsent
          ? const Value.absent()
          : Value(subtitle),
      kind: Value(kind),
      payloadJson: Value(payloadJson),
      dataSourceJson: dataSourceJson == null && nullToAbsent
          ? const Value.absent()
          : Value(dataSourceJson),
      updatedAt: Value(updatedAt),
      createdAt: Value(createdAt),
    );
  }

  factory DashboardPanelsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DashboardPanelsTableData(
      id: serializer.fromJson<String>(json['id']),
      projectId: serializer.fromJson<String?>(json['projectId']),
      title: serializer.fromJson<String>(json['title']),
      subtitle: serializer.fromJson<String?>(json['subtitle']),
      kind: serializer.fromJson<String>(json['kind']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      dataSourceJson: serializer.fromJson<String?>(json['dataSourceJson']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'projectId': serializer.toJson<String?>(projectId),
      'title': serializer.toJson<String>(title),
      'subtitle': serializer.toJson<String?>(subtitle),
      'kind': serializer.toJson<String>(kind),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'dataSourceJson': serializer.toJson<String?>(dataSourceJson),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  DashboardPanelsTableData copyWith({
    String? id,
    Value<String?> projectId = const Value.absent(),
    String? title,
    Value<String?> subtitle = const Value.absent(),
    String? kind,
    String? payloadJson,
    Value<String?> dataSourceJson = const Value.absent(),
    DateTime? updatedAt,
    DateTime? createdAt,
  }) => DashboardPanelsTableData(
    id: id ?? this.id,
    projectId: projectId.present ? projectId.value : this.projectId,
    title: title ?? this.title,
    subtitle: subtitle.present ? subtitle.value : this.subtitle,
    kind: kind ?? this.kind,
    payloadJson: payloadJson ?? this.payloadJson,
    dataSourceJson: dataSourceJson.present
        ? dataSourceJson.value
        : this.dataSourceJson,
    updatedAt: updatedAt ?? this.updatedAt,
    createdAt: createdAt ?? this.createdAt,
  );
  DashboardPanelsTableData copyWithCompanion(
    DashboardPanelsTableCompanion data,
  ) {
    return DashboardPanelsTableData(
      id: data.id.present ? data.id.value : this.id,
      projectId: data.projectId.present ? data.projectId.value : this.projectId,
      title: data.title.present ? data.title.value : this.title,
      subtitle: data.subtitle.present ? data.subtitle.value : this.subtitle,
      kind: data.kind.present ? data.kind.value : this.kind,
      payloadJson: data.payloadJson.present
          ? data.payloadJson.value
          : this.payloadJson,
      dataSourceJson: data.dataSourceJson.present
          ? data.dataSourceJson.value
          : this.dataSourceJson,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DashboardPanelsTableData(')
          ..write('id: $id, ')
          ..write('projectId: $projectId, ')
          ..write('title: $title, ')
          ..write('subtitle: $subtitle, ')
          ..write('kind: $kind, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('dataSourceJson: $dataSourceJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    projectId,
    title,
    subtitle,
    kind,
    payloadJson,
    dataSourceJson,
    updatedAt,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DashboardPanelsTableData &&
          other.id == this.id &&
          other.projectId == this.projectId &&
          other.title == this.title &&
          other.subtitle == this.subtitle &&
          other.kind == this.kind &&
          other.payloadJson == this.payloadJson &&
          other.dataSourceJson == this.dataSourceJson &&
          other.updatedAt == this.updatedAt &&
          other.createdAt == this.createdAt);
}

class DashboardPanelsTableCompanion
    extends UpdateCompanion<DashboardPanelsTableData> {
  final Value<String> id;
  final Value<String?> projectId;
  final Value<String> title;
  final Value<String?> subtitle;
  final Value<String> kind;
  final Value<String> payloadJson;
  final Value<String?> dataSourceJson;
  final Value<DateTime> updatedAt;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const DashboardPanelsTableCompanion({
    this.id = const Value.absent(),
    this.projectId = const Value.absent(),
    this.title = const Value.absent(),
    this.subtitle = const Value.absent(),
    this.kind = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.dataSourceJson = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DashboardPanelsTableCompanion.insert({
    required String id,
    this.projectId = const Value.absent(),
    required String title,
    this.subtitle = const Value.absent(),
    required String kind,
    required String payloadJson,
    this.dataSourceJson = const Value.absent(),
    required DateTime updatedAt,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       kind = Value(kind),
       payloadJson = Value(payloadJson),
       updatedAt = Value(updatedAt),
       createdAt = Value(createdAt);
  static Insertable<DashboardPanelsTableData> custom({
    Expression<String>? id,
    Expression<String>? projectId,
    Expression<String>? title,
    Expression<String>? subtitle,
    Expression<String>? kind,
    Expression<String>? payloadJson,
    Expression<String>? dataSourceJson,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (projectId != null) 'project_id': projectId,
      if (title != null) 'title': title,
      if (subtitle != null) 'subtitle': subtitle,
      if (kind != null) 'kind': kind,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (dataSourceJson != null) 'data_source_json': dataSourceJson,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DashboardPanelsTableCompanion copyWith({
    Value<String>? id,
    Value<String?>? projectId,
    Value<String>? title,
    Value<String?>? subtitle,
    Value<String>? kind,
    Value<String>? payloadJson,
    Value<String?>? dataSourceJson,
    Value<DateTime>? updatedAt,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return DashboardPanelsTableCompanion(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      kind: kind ?? this.kind,
      payloadJson: payloadJson ?? this.payloadJson,
      dataSourceJson: dataSourceJson ?? this.dataSourceJson,
      updatedAt: updatedAt ?? this.updatedAt,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (projectId.present) {
      map['project_id'] = Variable<String>(projectId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (subtitle.present) {
      map['subtitle'] = Variable<String>(subtitle.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (dataSourceJson.present) {
      map['data_source_json'] = Variable<String>(dataSourceJson.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DashboardPanelsTableCompanion(')
          ..write('id: $id, ')
          ..write('projectId: $projectId, ')
          ..write('title: $title, ')
          ..write('subtitle: $subtitle, ')
          ..write('kind: $kind, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('dataSourceJson: $dataSourceJson, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ApiConnectorsTableTable extends ApiConnectorsTable
    with TableInfo<$ApiConnectorsTableTable, ApiConnectorsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ApiConnectorsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _presetMeta = const VerificationMeta('preset');
  @override
  late final GeneratedColumn<String> preset = GeneratedColumn<String>(
    'preset',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _baseUrlMeta = const VerificationMeta(
    'baseUrl',
  );
  @override
  late final GeneratedColumn<String> baseUrl = GeneratedColumn<String>(
    'base_url',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _secretTokenMeta = const VerificationMeta(
    'secretToken',
  );
  @override
  late final GeneratedColumn<String> secretToken = GeneratedColumn<String>(
    'secret_token',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _defaultPolicyMeta = const VerificationMeta(
    'defaultPolicy',
  );
  @override
  late final GeneratedColumn<String> defaultPolicy = GeneratedColumn<String>(
    'default_policy',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('confirm'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    label,
    preset,
    baseUrl,
    secretToken,
    defaultPolicy,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'api_connectors_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<ApiConnectorsTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('label')) {
      context.handle(
        _labelMeta,
        label.isAcceptableOrUnknown(data['label']!, _labelMeta),
      );
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('preset')) {
      context.handle(
        _presetMeta,
        preset.isAcceptableOrUnknown(data['preset']!, _presetMeta),
      );
    } else if (isInserting) {
      context.missing(_presetMeta);
    }
    if (data.containsKey('base_url')) {
      context.handle(
        _baseUrlMeta,
        baseUrl.isAcceptableOrUnknown(data['base_url']!, _baseUrlMeta),
      );
    } else if (isInserting) {
      context.missing(_baseUrlMeta);
    }
    if (data.containsKey('secret_token')) {
      context.handle(
        _secretTokenMeta,
        secretToken.isAcceptableOrUnknown(
          data['secret_token']!,
          _secretTokenMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_secretTokenMeta);
    }
    if (data.containsKey('default_policy')) {
      context.handle(
        _defaultPolicyMeta,
        defaultPolicy.isAcceptableOrUnknown(
          data['default_policy']!,
          _defaultPolicyMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ApiConnectorsTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ApiConnectorsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      label: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}label'],
      )!,
      preset: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}preset'],
      )!,
      baseUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}base_url'],
      )!,
      secretToken: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}secret_token'],
      )!,
      defaultPolicy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}default_policy'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ApiConnectorsTableTable createAlias(String alias) {
    return $ApiConnectorsTableTable(attachedDatabase, alias);
  }
}

class ApiConnectorsTableData extends DataClass
    implements Insertable<ApiConnectorsTableData> {
  final String id;
  final String label;
  final String preset;
  final String baseUrl;
  final String secretToken;
  final String defaultPolicy;
  final DateTime createdAt;
  const ApiConnectorsTableData({
    required this.id,
    required this.label,
    required this.preset,
    required this.baseUrl,
    required this.secretToken,
    required this.defaultPolicy,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['label'] = Variable<String>(label);
    map['preset'] = Variable<String>(preset);
    map['base_url'] = Variable<String>(baseUrl);
    map['secret_token'] = Variable<String>(secretToken);
    map['default_policy'] = Variable<String>(defaultPolicy);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  ApiConnectorsTableCompanion toCompanion(bool nullToAbsent) {
    return ApiConnectorsTableCompanion(
      id: Value(id),
      label: Value(label),
      preset: Value(preset),
      baseUrl: Value(baseUrl),
      secretToken: Value(secretToken),
      defaultPolicy: Value(defaultPolicy),
      createdAt: Value(createdAt),
    );
  }

  factory ApiConnectorsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ApiConnectorsTableData(
      id: serializer.fromJson<String>(json['id']),
      label: serializer.fromJson<String>(json['label']),
      preset: serializer.fromJson<String>(json['preset']),
      baseUrl: serializer.fromJson<String>(json['baseUrl']),
      secretToken: serializer.fromJson<String>(json['secretToken']),
      defaultPolicy: serializer.fromJson<String>(json['defaultPolicy']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'label': serializer.toJson<String>(label),
      'preset': serializer.toJson<String>(preset),
      'baseUrl': serializer.toJson<String>(baseUrl),
      'secretToken': serializer.toJson<String>(secretToken),
      'defaultPolicy': serializer.toJson<String>(defaultPolicy),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  ApiConnectorsTableData copyWith({
    String? id,
    String? label,
    String? preset,
    String? baseUrl,
    String? secretToken,
    String? defaultPolicy,
    DateTime? createdAt,
  }) => ApiConnectorsTableData(
    id: id ?? this.id,
    label: label ?? this.label,
    preset: preset ?? this.preset,
    baseUrl: baseUrl ?? this.baseUrl,
    secretToken: secretToken ?? this.secretToken,
    defaultPolicy: defaultPolicy ?? this.defaultPolicy,
    createdAt: createdAt ?? this.createdAt,
  );
  ApiConnectorsTableData copyWithCompanion(ApiConnectorsTableCompanion data) {
    return ApiConnectorsTableData(
      id: data.id.present ? data.id.value : this.id,
      label: data.label.present ? data.label.value : this.label,
      preset: data.preset.present ? data.preset.value : this.preset,
      baseUrl: data.baseUrl.present ? data.baseUrl.value : this.baseUrl,
      secretToken: data.secretToken.present
          ? data.secretToken.value
          : this.secretToken,
      defaultPolicy: data.defaultPolicy.present
          ? data.defaultPolicy.value
          : this.defaultPolicy,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ApiConnectorsTableData(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('preset: $preset, ')
          ..write('baseUrl: $baseUrl, ')
          ..write('secretToken: $secretToken, ')
          ..write('defaultPolicy: $defaultPolicy, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    label,
    preset,
    baseUrl,
    secretToken,
    defaultPolicy,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ApiConnectorsTableData &&
          other.id == this.id &&
          other.label == this.label &&
          other.preset == this.preset &&
          other.baseUrl == this.baseUrl &&
          other.secretToken == this.secretToken &&
          other.defaultPolicy == this.defaultPolicy &&
          other.createdAt == this.createdAt);
}

class ApiConnectorsTableCompanion
    extends UpdateCompanion<ApiConnectorsTableData> {
  final Value<String> id;
  final Value<String> label;
  final Value<String> preset;
  final Value<String> baseUrl;
  final Value<String> secretToken;
  final Value<String> defaultPolicy;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const ApiConnectorsTableCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.preset = const Value.absent(),
    this.baseUrl = const Value.absent(),
    this.secretToken = const Value.absent(),
    this.defaultPolicy = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ApiConnectorsTableCompanion.insert({
    required String id,
    required String label,
    required String preset,
    required String baseUrl,
    required String secretToken,
    this.defaultPolicy = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       label = Value(label),
       preset = Value(preset),
       baseUrl = Value(baseUrl),
       secretToken = Value(secretToken),
       createdAt = Value(createdAt);
  static Insertable<ApiConnectorsTableData> custom({
    Expression<String>? id,
    Expression<String>? label,
    Expression<String>? preset,
    Expression<String>? baseUrl,
    Expression<String>? secretToken,
    Expression<String>? defaultPolicy,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (label != null) 'label': label,
      if (preset != null) 'preset': preset,
      if (baseUrl != null) 'base_url': baseUrl,
      if (secretToken != null) 'secret_token': secretToken,
      if (defaultPolicy != null) 'default_policy': defaultPolicy,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ApiConnectorsTableCompanion copyWith({
    Value<String>? id,
    Value<String>? label,
    Value<String>? preset,
    Value<String>? baseUrl,
    Value<String>? secretToken,
    Value<String>? defaultPolicy,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return ApiConnectorsTableCompanion(
      id: id ?? this.id,
      label: label ?? this.label,
      preset: preset ?? this.preset,
      baseUrl: baseUrl ?? this.baseUrl,
      secretToken: secretToken ?? this.secretToken,
      defaultPolicy: defaultPolicy ?? this.defaultPolicy,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (preset.present) {
      map['preset'] = Variable<String>(preset.value);
    }
    if (baseUrl.present) {
      map['base_url'] = Variable<String>(baseUrl.value);
    }
    if (secretToken.present) {
      map['secret_token'] = Variable<String>(secretToken.value);
    }
    if (defaultPolicy.present) {
      map['default_policy'] = Variable<String>(defaultPolicy.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ApiConnectorsTableCompanion(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('preset: $preset, ')
          ..write('baseUrl: $baseUrl, ')
          ..write('secretToken: $secretToken, ')
          ..write('defaultPolicy: $defaultPolicy, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DynamicToolsTableTable extends DynamicToolsTable
    with TableInfo<$DynamicToolsTableTable, DynamicToolsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DynamicToolsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _runtimeMeta = const VerificationMeta(
    'runtime',
  );
  @override
  late final GeneratedColumn<String> runtime = GeneratedColumn<String>(
    'runtime',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('js'),
  );
  static const VerificationMeta _nodeIdMeta = const VerificationMeta('nodeId');
  @override
  late final GeneratedColumn<String> nodeId = GeneratedColumn<String>(
    'node_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _scriptMeta = const VerificationMeta('script');
  @override
  late final GeneratedColumn<String> script = GeneratedColumn<String>(
    'script',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _inputSchemaJsonMeta = const VerificationMeta(
    'inputSchemaJson',
  );
  @override
  late final GeneratedColumn<String> inputSchemaJson = GeneratedColumn<String>(
    'input_schema_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{"type":"object","properties":{}}'),
  );
  static const VerificationMeta _policyMeta = const VerificationMeta('policy');
  @override
  late final GeneratedColumn<String> policy = GeneratedColumn<String>(
    'policy',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('confirm'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    name,
    description,
    runtime,
    nodeId,
    script,
    inputSchemaJson,
    policy,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'dynamic_tools_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<DynamicToolsTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_descriptionMeta);
    }
    if (data.containsKey('runtime')) {
      context.handle(
        _runtimeMeta,
        runtime.isAcceptableOrUnknown(data['runtime']!, _runtimeMeta),
      );
    }
    if (data.containsKey('node_id')) {
      context.handle(
        _nodeIdMeta,
        nodeId.isAcceptableOrUnknown(data['node_id']!, _nodeIdMeta),
      );
    }
    if (data.containsKey('script')) {
      context.handle(
        _scriptMeta,
        script.isAcceptableOrUnknown(data['script']!, _scriptMeta),
      );
    } else if (isInserting) {
      context.missing(_scriptMeta);
    }
    if (data.containsKey('input_schema_json')) {
      context.handle(
        _inputSchemaJsonMeta,
        inputSchemaJson.isAcceptableOrUnknown(
          data['input_schema_json']!,
          _inputSchemaJsonMeta,
        ),
      );
    }
    if (data.containsKey('policy')) {
      context.handle(
        _policyMeta,
        policy.isAcceptableOrUnknown(data['policy']!, _policyMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DynamicToolsTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DynamicToolsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      runtime: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}runtime'],
      )!,
      nodeId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}node_id'],
      ),
      script: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}script'],
      )!,
      inputSchemaJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}input_schema_json'],
      )!,
      policy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}policy'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $DynamicToolsTableTable createAlias(String alias) {
    return $DynamicToolsTableTable(attachedDatabase, alias);
  }
}

class DynamicToolsTableData extends DataClass
    implements Insertable<DynamicToolsTableData> {
  final String id;
  final String name;
  final String description;
  final String runtime;
  final String? nodeId;
  final String script;
  final String inputSchemaJson;
  final String policy;
  final DateTime createdAt;
  const DynamicToolsTableData({
    required this.id,
    required this.name,
    required this.description,
    required this.runtime,
    this.nodeId,
    required this.script,
    required this.inputSchemaJson,
    required this.policy,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['description'] = Variable<String>(description);
    map['runtime'] = Variable<String>(runtime);
    if (!nullToAbsent || nodeId != null) {
      map['node_id'] = Variable<String>(nodeId);
    }
    map['script'] = Variable<String>(script);
    map['input_schema_json'] = Variable<String>(inputSchemaJson);
    map['policy'] = Variable<String>(policy);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  DynamicToolsTableCompanion toCompanion(bool nullToAbsent) {
    return DynamicToolsTableCompanion(
      id: Value(id),
      name: Value(name),
      description: Value(description),
      runtime: Value(runtime),
      nodeId: nodeId == null && nullToAbsent
          ? const Value.absent()
          : Value(nodeId),
      script: Value(script),
      inputSchemaJson: Value(inputSchemaJson),
      policy: Value(policy),
      createdAt: Value(createdAt),
    );
  }

  factory DynamicToolsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DynamicToolsTableData(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      description: serializer.fromJson<String>(json['description']),
      runtime: serializer.fromJson<String>(json['runtime']),
      nodeId: serializer.fromJson<String?>(json['nodeId']),
      script: serializer.fromJson<String>(json['script']),
      inputSchemaJson: serializer.fromJson<String>(json['inputSchemaJson']),
      policy: serializer.fromJson<String>(json['policy']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'description': serializer.toJson<String>(description),
      'runtime': serializer.toJson<String>(runtime),
      'nodeId': serializer.toJson<String?>(nodeId),
      'script': serializer.toJson<String>(script),
      'inputSchemaJson': serializer.toJson<String>(inputSchemaJson),
      'policy': serializer.toJson<String>(policy),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  DynamicToolsTableData copyWith({
    String? id,
    String? name,
    String? description,
    String? runtime,
    Value<String?> nodeId = const Value.absent(),
    String? script,
    String? inputSchemaJson,
    String? policy,
    DateTime? createdAt,
  }) => DynamicToolsTableData(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    runtime: runtime ?? this.runtime,
    nodeId: nodeId.present ? nodeId.value : this.nodeId,
    script: script ?? this.script,
    inputSchemaJson: inputSchemaJson ?? this.inputSchemaJson,
    policy: policy ?? this.policy,
    createdAt: createdAt ?? this.createdAt,
  );
  DynamicToolsTableData copyWithCompanion(DynamicToolsTableCompanion data) {
    return DynamicToolsTableData(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      description: data.description.present
          ? data.description.value
          : this.description,
      runtime: data.runtime.present ? data.runtime.value : this.runtime,
      nodeId: data.nodeId.present ? data.nodeId.value : this.nodeId,
      script: data.script.present ? data.script.value : this.script,
      inputSchemaJson: data.inputSchemaJson.present
          ? data.inputSchemaJson.value
          : this.inputSchemaJson,
      policy: data.policy.present ? data.policy.value : this.policy,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DynamicToolsTableData(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('runtime: $runtime, ')
          ..write('nodeId: $nodeId, ')
          ..write('script: $script, ')
          ..write('inputSchemaJson: $inputSchemaJson, ')
          ..write('policy: $policy, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    runtime,
    nodeId,
    script,
    inputSchemaJson,
    policy,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DynamicToolsTableData &&
          other.id == this.id &&
          other.name == this.name &&
          other.description == this.description &&
          other.runtime == this.runtime &&
          other.nodeId == this.nodeId &&
          other.script == this.script &&
          other.inputSchemaJson == this.inputSchemaJson &&
          other.policy == this.policy &&
          other.createdAt == this.createdAt);
}

class DynamicToolsTableCompanion
    extends UpdateCompanion<DynamicToolsTableData> {
  final Value<String> id;
  final Value<String> name;
  final Value<String> description;
  final Value<String> runtime;
  final Value<String?> nodeId;
  final Value<String> script;
  final Value<String> inputSchemaJson;
  final Value<String> policy;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const DynamicToolsTableCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.description = const Value.absent(),
    this.runtime = const Value.absent(),
    this.nodeId = const Value.absent(),
    this.script = const Value.absent(),
    this.inputSchemaJson = const Value.absent(),
    this.policy = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DynamicToolsTableCompanion.insert({
    required String id,
    required String name,
    required String description,
    this.runtime = const Value.absent(),
    this.nodeId = const Value.absent(),
    required String script,
    this.inputSchemaJson = const Value.absent(),
    this.policy = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       description = Value(description),
       script = Value(script),
       createdAt = Value(createdAt);
  static Insertable<DynamicToolsTableData> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<String>? description,
    Expression<String>? runtime,
    Expression<String>? nodeId,
    Expression<String>? script,
    Expression<String>? inputSchemaJson,
    Expression<String>? policy,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (runtime != null) 'runtime': runtime,
      if (nodeId != null) 'node_id': nodeId,
      if (script != null) 'script': script,
      if (inputSchemaJson != null) 'input_schema_json': inputSchemaJson,
      if (policy != null) 'policy': policy,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DynamicToolsTableCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<String>? description,
    Value<String>? runtime,
    Value<String?>? nodeId,
    Value<String>? script,
    Value<String>? inputSchemaJson,
    Value<String>? policy,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return DynamicToolsTableCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      runtime: runtime ?? this.runtime,
      nodeId: nodeId ?? this.nodeId,
      script: script ?? this.script,
      inputSchemaJson: inputSchemaJson ?? this.inputSchemaJson,
      policy: policy ?? this.policy,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (runtime.present) {
      map['runtime'] = Variable<String>(runtime.value);
    }
    if (nodeId.present) {
      map['node_id'] = Variable<String>(nodeId.value);
    }
    if (script.present) {
      map['script'] = Variable<String>(script.value);
    }
    if (inputSchemaJson.present) {
      map['input_schema_json'] = Variable<String>(inputSchemaJson.value);
    }
    if (policy.present) {
      map['policy'] = Variable<String>(policy.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DynamicToolsTableCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('description: $description, ')
          ..write('runtime: $runtime, ')
          ..write('nodeId: $nodeId, ')
          ..write('script: $script, ')
          ..write('inputSchemaJson: $inputSchemaJson, ')
          ..write('policy: $policy, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MapPinsTableTable extends MapPinsTable
    with TableInfo<$MapPinsTableTable, MapPinsTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MapPinsTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _labelMeta = const VerificationMeta('label');
  @override
  late final GeneratedColumn<String> label = GeneratedColumn<String>(
    'label',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _latMeta = const VerificationMeta('lat');
  @override
  late final GeneratedColumn<double> lat = GeneratedColumn<double>(
    'lat',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lngMeta = const VerificationMeta('lng');
  @override
  late final GeneratedColumn<double> lng = GeneratedColumn<double>(
    'lng',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _noteMeta = const VerificationMeta('note');
  @override
  late final GeneratedColumn<String> note = GeneratedColumn<String>(
    'note',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, label, lat, lng, note, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'map_pins_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<MapPinsTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('label')) {
      context.handle(
        _labelMeta,
        label.isAcceptableOrUnknown(data['label']!, _labelMeta),
      );
    } else if (isInserting) {
      context.missing(_labelMeta);
    }
    if (data.containsKey('lat')) {
      context.handle(
        _latMeta,
        lat.isAcceptableOrUnknown(data['lat']!, _latMeta),
      );
    } else if (isInserting) {
      context.missing(_latMeta);
    }
    if (data.containsKey('lng')) {
      context.handle(
        _lngMeta,
        lng.isAcceptableOrUnknown(data['lng']!, _lngMeta),
      );
    } else if (isInserting) {
      context.missing(_lngMeta);
    }
    if (data.containsKey('note')) {
      context.handle(
        _noteMeta,
        note.isAcceptableOrUnknown(data['note']!, _noteMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  MapPinsTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MapPinsTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      label: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}label'],
      )!,
      lat: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}lat'],
      )!,
      lng: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}lng'],
      )!,
      note: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $MapPinsTableTable createAlias(String alias) {
    return $MapPinsTableTable(attachedDatabase, alias);
  }
}

class MapPinsTableData extends DataClass
    implements Insertable<MapPinsTableData> {
  final String id;
  final String label;
  final double lat;
  final double lng;
  final String? note;
  final DateTime createdAt;
  const MapPinsTableData({
    required this.id,
    required this.label,
    required this.lat,
    required this.lng,
    this.note,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['label'] = Variable<String>(label);
    map['lat'] = Variable<double>(lat);
    map['lng'] = Variable<double>(lng);
    if (!nullToAbsent || note != null) {
      map['note'] = Variable<String>(note);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  MapPinsTableCompanion toCompanion(bool nullToAbsent) {
    return MapPinsTableCompanion(
      id: Value(id),
      label: Value(label),
      lat: Value(lat),
      lng: Value(lng),
      note: note == null && nullToAbsent ? const Value.absent() : Value(note),
      createdAt: Value(createdAt),
    );
  }

  factory MapPinsTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MapPinsTableData(
      id: serializer.fromJson<String>(json['id']),
      label: serializer.fromJson<String>(json['label']),
      lat: serializer.fromJson<double>(json['lat']),
      lng: serializer.fromJson<double>(json['lng']),
      note: serializer.fromJson<String?>(json['note']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'label': serializer.toJson<String>(label),
      'lat': serializer.toJson<double>(lat),
      'lng': serializer.toJson<double>(lng),
      'note': serializer.toJson<String?>(note),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  MapPinsTableData copyWith({
    String? id,
    String? label,
    double? lat,
    double? lng,
    Value<String?> note = const Value.absent(),
    DateTime? createdAt,
  }) => MapPinsTableData(
    id: id ?? this.id,
    label: label ?? this.label,
    lat: lat ?? this.lat,
    lng: lng ?? this.lng,
    note: note.present ? note.value : this.note,
    createdAt: createdAt ?? this.createdAt,
  );
  MapPinsTableData copyWithCompanion(MapPinsTableCompanion data) {
    return MapPinsTableData(
      id: data.id.present ? data.id.value : this.id,
      label: data.label.present ? data.label.value : this.label,
      lat: data.lat.present ? data.lat.value : this.lat,
      lng: data.lng.present ? data.lng.value : this.lng,
      note: data.note.present ? data.note.value : this.note,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MapPinsTableData(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('lat: $lat, ')
          ..write('lng: $lng, ')
          ..write('note: $note, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, label, lat, lng, note, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MapPinsTableData &&
          other.id == this.id &&
          other.label == this.label &&
          other.lat == this.lat &&
          other.lng == this.lng &&
          other.note == this.note &&
          other.createdAt == this.createdAt);
}

class MapPinsTableCompanion extends UpdateCompanion<MapPinsTableData> {
  final Value<String> id;
  final Value<String> label;
  final Value<double> lat;
  final Value<double> lng;
  final Value<String?> note;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const MapPinsTableCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.lat = const Value.absent(),
    this.lng = const Value.absent(),
    this.note = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MapPinsTableCompanion.insert({
    required String id,
    required String label,
    required double lat,
    required double lng,
    this.note = const Value.absent(),
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       label = Value(label),
       lat = Value(lat),
       lng = Value(lng),
       createdAt = Value(createdAt);
  static Insertable<MapPinsTableData> custom({
    Expression<String>? id,
    Expression<String>? label,
    Expression<double>? lat,
    Expression<double>? lng,
    Expression<String>? note,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (label != null) 'label': label,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      if (note != null) 'note': note,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MapPinsTableCompanion copyWith({
    Value<String>? id,
    Value<String>? label,
    Value<double>? lat,
    Value<double>? lng,
    Value<String?>? note,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return MapPinsTableCompanion(
      id: id ?? this.id,
      label: label ?? this.label,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (label.present) {
      map['label'] = Variable<String>(label.value);
    }
    if (lat.present) {
      map['lat'] = Variable<double>(lat.value);
    }
    if (lng.present) {
      map['lng'] = Variable<double>(lng.value);
    }
    if (note.present) {
      map['note'] = Variable<String>(note.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MapPinsTableCompanion(')
          ..write('id: $id, ')
          ..write('label: $label, ')
          ..write('lat: $lat, ')
          ..write('lng: $lng, ')
          ..write('note: $note, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MiniGamesTableTable extends MiniGamesTable
    with TableInfo<$MiniGamesTableTable, MiniGamesTableData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MiniGamesTableTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _descriptionMeta = const VerificationMeta(
    'description',
  );
  @override
  late final GeneratedColumn<String> description = GeneratedColumn<String>(
    'description',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _categoryMeta = const VerificationMeta(
    'category',
  );
  @override
  late final GeneratedColumn<String> category = GeneratedColumn<String>(
    'category',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('game'),
  );
  static const VerificationMeta _htmlCodeMeta = const VerificationMeta(
    'htmlCode',
  );
  @override
  late final GeneratedColumn<String> htmlCode = GeneratedColumn<String>(
    'html_code',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _highScoreMeta = const VerificationMeta(
    'highScore',
  );
  @override
  late final GeneratedColumn<int> highScore = GeneratedColumn<int>(
    'high_score',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _stateJsonMeta = const VerificationMeta(
    'stateJson',
  );
  @override
  late final GeneratedColumn<String> stateJson = GeneratedColumn<String>(
    'state_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _createdByMeta = const VerificationMeta(
    'createdBy',
  );
  @override
  late final GeneratedColumn<String> createdBy = GeneratedColumn<String>(
    'created_by',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('AI'),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    description,
    category,
    htmlCode,
    highScore,
    stateJson,
    createdBy,
    updatedAt,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'mini_games_table';
  @override
  VerificationContext validateIntegrity(
    Insertable<MiniGamesTableData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('description')) {
      context.handle(
        _descriptionMeta,
        description.isAcceptableOrUnknown(
          data['description']!,
          _descriptionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_descriptionMeta);
    }
    if (data.containsKey('category')) {
      context.handle(
        _categoryMeta,
        category.isAcceptableOrUnknown(data['category']!, _categoryMeta),
      );
    }
    if (data.containsKey('html_code')) {
      context.handle(
        _htmlCodeMeta,
        htmlCode.isAcceptableOrUnknown(data['html_code']!, _htmlCodeMeta),
      );
    } else if (isInserting) {
      context.missing(_htmlCodeMeta);
    }
    if (data.containsKey('high_score')) {
      context.handle(
        _highScoreMeta,
        highScore.isAcceptableOrUnknown(data['high_score']!, _highScoreMeta),
      );
    }
    if (data.containsKey('state_json')) {
      context.handle(
        _stateJsonMeta,
        stateJson.isAcceptableOrUnknown(data['state_json']!, _stateJsonMeta),
      );
    }
    if (data.containsKey('created_by')) {
      context.handle(
        _createdByMeta,
        createdBy.isAcceptableOrUnknown(data['created_by']!, _createdByMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  MiniGamesTableData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MiniGamesTableData(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      description: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}description'],
      )!,
      category: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}category'],
      )!,
      htmlCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}html_code'],
      )!,
      highScore: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}high_score'],
      )!,
      stateJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state_json'],
      )!,
      createdBy: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}created_by'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $MiniGamesTableTable createAlias(String alias) {
    return $MiniGamesTableTable(attachedDatabase, alias);
  }
}

class MiniGamesTableData extends DataClass
    implements Insertable<MiniGamesTableData> {
  final String id;
  final String title;
  final String description;
  final String category;
  final String htmlCode;
  final int highScore;
  final String stateJson;
  final String createdBy;
  final DateTime updatedAt;
  final DateTime createdAt;
  const MiniGamesTableData({
    required this.id,
    required this.title,
    required this.description,
    required this.category,
    required this.htmlCode,
    required this.highScore,
    required this.stateJson,
    required this.createdBy,
    required this.updatedAt,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['description'] = Variable<String>(description);
    map['category'] = Variable<String>(category);
    map['html_code'] = Variable<String>(htmlCode);
    map['high_score'] = Variable<int>(highScore);
    map['state_json'] = Variable<String>(stateJson);
    map['created_by'] = Variable<String>(createdBy);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  MiniGamesTableCompanion toCompanion(bool nullToAbsent) {
    return MiniGamesTableCompanion(
      id: Value(id),
      title: Value(title),
      description: Value(description),
      category: Value(category),
      htmlCode: Value(htmlCode),
      highScore: Value(highScore),
      stateJson: Value(stateJson),
      createdBy: Value(createdBy),
      updatedAt: Value(updatedAt),
      createdAt: Value(createdAt),
    );
  }

  factory MiniGamesTableData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MiniGamesTableData(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      description: serializer.fromJson<String>(json['description']),
      category: serializer.fromJson<String>(json['category']),
      htmlCode: serializer.fromJson<String>(json['htmlCode']),
      highScore: serializer.fromJson<int>(json['highScore']),
      stateJson: serializer.fromJson<String>(json['stateJson']),
      createdBy: serializer.fromJson<String>(json['createdBy']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'description': serializer.toJson<String>(description),
      'category': serializer.toJson<String>(category),
      'htmlCode': serializer.toJson<String>(htmlCode),
      'highScore': serializer.toJson<int>(highScore),
      'stateJson': serializer.toJson<String>(stateJson),
      'createdBy': serializer.toJson<String>(createdBy),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  MiniGamesTableData copyWith({
    String? id,
    String? title,
    String? description,
    String? category,
    String? htmlCode,
    int? highScore,
    String? stateJson,
    String? createdBy,
    DateTime? updatedAt,
    DateTime? createdAt,
  }) => MiniGamesTableData(
    id: id ?? this.id,
    title: title ?? this.title,
    description: description ?? this.description,
    category: category ?? this.category,
    htmlCode: htmlCode ?? this.htmlCode,
    highScore: highScore ?? this.highScore,
    stateJson: stateJson ?? this.stateJson,
    createdBy: createdBy ?? this.createdBy,
    updatedAt: updatedAt ?? this.updatedAt,
    createdAt: createdAt ?? this.createdAt,
  );
  MiniGamesTableData copyWithCompanion(MiniGamesTableCompanion data) {
    return MiniGamesTableData(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      description: data.description.present
          ? data.description.value
          : this.description,
      category: data.category.present ? data.category.value : this.category,
      htmlCode: data.htmlCode.present ? data.htmlCode.value : this.htmlCode,
      highScore: data.highScore.present ? data.highScore.value : this.highScore,
      stateJson: data.stateJson.present ? data.stateJson.value : this.stateJson,
      createdBy: data.createdBy.present ? data.createdBy.value : this.createdBy,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MiniGamesTableData(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('description: $description, ')
          ..write('category: $category, ')
          ..write('htmlCode: $htmlCode, ')
          ..write('highScore: $highScore, ')
          ..write('stateJson: $stateJson, ')
          ..write('createdBy: $createdBy, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    description,
    category,
    htmlCode,
    highScore,
    stateJson,
    createdBy,
    updatedAt,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MiniGamesTableData &&
          other.id == this.id &&
          other.title == this.title &&
          other.description == this.description &&
          other.category == this.category &&
          other.htmlCode == this.htmlCode &&
          other.highScore == this.highScore &&
          other.stateJson == this.stateJson &&
          other.createdBy == this.createdBy &&
          other.updatedAt == this.updatedAt &&
          other.createdAt == this.createdAt);
}

class MiniGamesTableCompanion extends UpdateCompanion<MiniGamesTableData> {
  final Value<String> id;
  final Value<String> title;
  final Value<String> description;
  final Value<String> category;
  final Value<String> htmlCode;
  final Value<int> highScore;
  final Value<String> stateJson;
  final Value<String> createdBy;
  final Value<DateTime> updatedAt;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const MiniGamesTableCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.description = const Value.absent(),
    this.category = const Value.absent(),
    this.htmlCode = const Value.absent(),
    this.highScore = const Value.absent(),
    this.stateJson = const Value.absent(),
    this.createdBy = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MiniGamesTableCompanion.insert({
    required String id,
    required String title,
    required String description,
    this.category = const Value.absent(),
    required String htmlCode,
    this.highScore = const Value.absent(),
    this.stateJson = const Value.absent(),
    this.createdBy = const Value.absent(),
    required DateTime updatedAt,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       description = Value(description),
       htmlCode = Value(htmlCode),
       updatedAt = Value(updatedAt),
       createdAt = Value(createdAt);
  static Insertable<MiniGamesTableData> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? description,
    Expression<String>? category,
    Expression<String>? htmlCode,
    Expression<int>? highScore,
    Expression<String>? stateJson,
    Expression<String>? createdBy,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (description != null) 'description': description,
      if (category != null) 'category': category,
      if (htmlCode != null) 'html_code': htmlCode,
      if (highScore != null) 'high_score': highScore,
      if (stateJson != null) 'state_json': stateJson,
      if (createdBy != null) 'created_by': createdBy,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MiniGamesTableCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<String>? description,
    Value<String>? category,
    Value<String>? htmlCode,
    Value<int>? highScore,
    Value<String>? stateJson,
    Value<String>? createdBy,
    Value<DateTime>? updatedAt,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return MiniGamesTableCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      category: category ?? this.category,
      htmlCode: htmlCode ?? this.htmlCode,
      highScore: highScore ?? this.highScore,
      stateJson: stateJson ?? this.stateJson,
      createdBy: createdBy ?? this.createdBy,
      updatedAt: updatedAt ?? this.updatedAt,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (description.present) {
      map['description'] = Variable<String>(description.value);
    }
    if (category.present) {
      map['category'] = Variable<String>(category.value);
    }
    if (htmlCode.present) {
      map['html_code'] = Variable<String>(htmlCode.value);
    }
    if (highScore.present) {
      map['high_score'] = Variable<int>(highScore.value);
    }
    if (stateJson.present) {
      map['state_json'] = Variable<String>(stateJson.value);
    }
    if (createdBy.present) {
      map['created_by'] = Variable<String>(createdBy.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MiniGamesTableCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('description: $description, ')
          ..write('category: $category, ')
          ..write('htmlCode: $htmlCode, ')
          ..write('highScore: $highScore, ')
          ..write('stateJson: $stateJson, ')
          ..write('createdBy: $createdBy, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$NoklyrDatabase extends GeneratedDatabase {
  _$NoklyrDatabase(QueryExecutor e) : super(e);
  $NoklyrDatabaseManager get managers => $NoklyrDatabaseManager(this);
  late final $SshNodesTableTable sshNodesTable = $SshNodesTableTable(this);
  late final $SshKeysTableTable sshKeysTable = $SshKeysTableTable(this);
  late final $SshSnippetsTableTable sshSnippetsTable = $SshSnippetsTableTable(
    this,
  );
  late final $S3ProfilesTableTable s3ProfilesTable = $S3ProfilesTableTable(
    this,
  );
  late final $AgentEndpointsTableTable agentEndpointsTable =
      $AgentEndpointsTableTable(this);
  late final $AgentConversationsTableTable agentConversationsTable =
      $AgentConversationsTableTable(this);
  late final $AgentMessagesTableTable agentMessagesTable =
      $AgentMessagesTableTable(this);
  late final $ExternalMcpServersTableTable externalMcpServersTable =
      $ExternalMcpServersTableTable(this);
  late final $AgentMemoryTableTable agentMemoryTable = $AgentMemoryTableTable(
    this,
  );
  late final $McpPeersTableTable mcpPeersTable = $McpPeersTableTable(this);
  late final $AutomationsTableTable automationsTable = $AutomationsTableTable(
    this,
  );
  late final $ProjectsTableTable projectsTable = $ProjectsTableTable(this);
  late final $DashboardPanelsTableTable dashboardPanelsTable =
      $DashboardPanelsTableTable(this);
  late final $ApiConnectorsTableTable apiConnectorsTable =
      $ApiConnectorsTableTable(this);
  late final $DynamicToolsTableTable dynamicToolsTable =
      $DynamicToolsTableTable(this);
  late final $MapPinsTableTable mapPinsTable = $MapPinsTableTable(this);
  late final $MiniGamesTableTable miniGamesTable = $MiniGamesTableTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    sshNodesTable,
    sshKeysTable,
    sshSnippetsTable,
    s3ProfilesTable,
    agentEndpointsTable,
    agentConversationsTable,
    agentMessagesTable,
    externalMcpServersTable,
    agentMemoryTable,
    mcpPeersTable,
    automationsTable,
    projectsTable,
    dashboardPanelsTable,
    apiConnectorsTable,
    dynamicToolsTable,
    mapPinsTable,
    miniGamesTable,
  ];
}

typedef $$SshNodesTableTableCreateCompanionBuilder =
    SshNodesTableCompanion Function({
      required String id,
      required String label,
      required String host,
      Value<int> port,
      required String username,
      required String authKind,
      Value<String?> sshKeyId,
      Value<String?> password,
      Value<String> tagsJson,
      Value<String?> hostKeyFingerprint,
      Value<bool> shareWithMcp,
      Value<String> mcpReadonlyPolicy,
      Value<String> mcpExecPolicy,
      Value<String> accessMode,
      Value<String?> jumpHostNodeId,
      Value<int?> tunnelRemotePort,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$SshNodesTableTableUpdateCompanionBuilder =
    SshNodesTableCompanion Function({
      Value<String> id,
      Value<String> label,
      Value<String> host,
      Value<int> port,
      Value<String> username,
      Value<String> authKind,
      Value<String?> sshKeyId,
      Value<String?> password,
      Value<String> tagsJson,
      Value<String?> hostKeyFingerprint,
      Value<bool> shareWithMcp,
      Value<String> mcpReadonlyPolicy,
      Value<String> mcpExecPolicy,
      Value<String> accessMode,
      Value<String?> jumpHostNodeId,
      Value<int?> tunnelRemotePort,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$SshNodesTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $SshNodesTableTable> {
  $$SshNodesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get host => $composableBuilder(
    column: $table.host,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get port => $composableBuilder(
    column: $table.port,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get username => $composableBuilder(
    column: $table.username,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authKind => $composableBuilder(
    column: $table.authKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sshKeyId => $composableBuilder(
    column: $table.sshKeyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get password => $composableBuilder(
    column: $table.password,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tagsJson => $composableBuilder(
    column: $table.tagsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get hostKeyFingerprint => $composableBuilder(
    column: $table.hostKeyFingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get shareWithMcp => $composableBuilder(
    column: $table.shareWithMcp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mcpReadonlyPolicy => $composableBuilder(
    column: $table.mcpReadonlyPolicy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mcpExecPolicy => $composableBuilder(
    column: $table.mcpExecPolicy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accessMode => $composableBuilder(
    column: $table.accessMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get jumpHostNodeId => $composableBuilder(
    column: $table.jumpHostNodeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get tunnelRemotePort => $composableBuilder(
    column: $table.tunnelRemotePort,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SshNodesTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $SshNodesTableTable> {
  $$SshNodesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get host => $composableBuilder(
    column: $table.host,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get port => $composableBuilder(
    column: $table.port,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get username => $composableBuilder(
    column: $table.username,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authKind => $composableBuilder(
    column: $table.authKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sshKeyId => $composableBuilder(
    column: $table.sshKeyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get password => $composableBuilder(
    column: $table.password,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tagsJson => $composableBuilder(
    column: $table.tagsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get hostKeyFingerprint => $composableBuilder(
    column: $table.hostKeyFingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get shareWithMcp => $composableBuilder(
    column: $table.shareWithMcp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mcpReadonlyPolicy => $composableBuilder(
    column: $table.mcpReadonlyPolicy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mcpExecPolicy => $composableBuilder(
    column: $table.mcpExecPolicy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accessMode => $composableBuilder(
    column: $table.accessMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get jumpHostNodeId => $composableBuilder(
    column: $table.jumpHostNodeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get tunnelRemotePort => $composableBuilder(
    column: $table.tunnelRemotePort,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SshNodesTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $SshNodesTableTable> {
  $$SshNodesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<String> get host =>
      $composableBuilder(column: $table.host, builder: (column) => column);

  GeneratedColumn<int> get port =>
      $composableBuilder(column: $table.port, builder: (column) => column);

  GeneratedColumn<String> get username =>
      $composableBuilder(column: $table.username, builder: (column) => column);

  GeneratedColumn<String> get authKind =>
      $composableBuilder(column: $table.authKind, builder: (column) => column);

  GeneratedColumn<String> get sshKeyId =>
      $composableBuilder(column: $table.sshKeyId, builder: (column) => column);

  GeneratedColumn<String> get password =>
      $composableBuilder(column: $table.password, builder: (column) => column);

  GeneratedColumn<String> get tagsJson =>
      $composableBuilder(column: $table.tagsJson, builder: (column) => column);

  GeneratedColumn<String> get hostKeyFingerprint => $composableBuilder(
    column: $table.hostKeyFingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get shareWithMcp => $composableBuilder(
    column: $table.shareWithMcp,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mcpReadonlyPolicy => $composableBuilder(
    column: $table.mcpReadonlyPolicy,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mcpExecPolicy => $composableBuilder(
    column: $table.mcpExecPolicy,
    builder: (column) => column,
  );

  GeneratedColumn<String> get accessMode => $composableBuilder(
    column: $table.accessMode,
    builder: (column) => column,
  );

  GeneratedColumn<String> get jumpHostNodeId => $composableBuilder(
    column: $table.jumpHostNodeId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get tunnelRemotePort => $composableBuilder(
    column: $table.tunnelRemotePort,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SshNodesTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $SshNodesTableTable,
          SshNodesTableData,
          $$SshNodesTableTableFilterComposer,
          $$SshNodesTableTableOrderingComposer,
          $$SshNodesTableTableAnnotationComposer,
          $$SshNodesTableTableCreateCompanionBuilder,
          $$SshNodesTableTableUpdateCompanionBuilder,
          (
            SshNodesTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $SshNodesTableTable,
              SshNodesTableData
            >,
          ),
          SshNodesTableData,
          PrefetchHooks Function()
        > {
  $$SshNodesTableTableTableManager(
    _$NoklyrDatabase db,
    $SshNodesTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SshNodesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SshNodesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SshNodesTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<String> host = const Value.absent(),
                Value<int> port = const Value.absent(),
                Value<String> username = const Value.absent(),
                Value<String> authKind = const Value.absent(),
                Value<String?> sshKeyId = const Value.absent(),
                Value<String?> password = const Value.absent(),
                Value<String> tagsJson = const Value.absent(),
                Value<String?> hostKeyFingerprint = const Value.absent(),
                Value<bool> shareWithMcp = const Value.absent(),
                Value<String> mcpReadonlyPolicy = const Value.absent(),
                Value<String> mcpExecPolicy = const Value.absent(),
                Value<String> accessMode = const Value.absent(),
                Value<String?> jumpHostNodeId = const Value.absent(),
                Value<int?> tunnelRemotePort = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SshNodesTableCompanion(
                id: id,
                label: label,
                host: host,
                port: port,
                username: username,
                authKind: authKind,
                sshKeyId: sshKeyId,
                password: password,
                tagsJson: tagsJson,
                hostKeyFingerprint: hostKeyFingerprint,
                shareWithMcp: shareWithMcp,
                mcpReadonlyPolicy: mcpReadonlyPolicy,
                mcpExecPolicy: mcpExecPolicy,
                accessMode: accessMode,
                jumpHostNodeId: jumpHostNodeId,
                tunnelRemotePort: tunnelRemotePort,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String label,
                required String host,
                Value<int> port = const Value.absent(),
                required String username,
                required String authKind,
                Value<String?> sshKeyId = const Value.absent(),
                Value<String?> password = const Value.absent(),
                Value<String> tagsJson = const Value.absent(),
                Value<String?> hostKeyFingerprint = const Value.absent(),
                Value<bool> shareWithMcp = const Value.absent(),
                Value<String> mcpReadonlyPolicy = const Value.absent(),
                Value<String> mcpExecPolicy = const Value.absent(),
                Value<String> accessMode = const Value.absent(),
                Value<String?> jumpHostNodeId = const Value.absent(),
                Value<int?> tunnelRemotePort = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => SshNodesTableCompanion.insert(
                id: id,
                label: label,
                host: host,
                port: port,
                username: username,
                authKind: authKind,
                sshKeyId: sshKeyId,
                password: password,
                tagsJson: tagsJson,
                hostKeyFingerprint: hostKeyFingerprint,
                shareWithMcp: shareWithMcp,
                mcpReadonlyPolicy: mcpReadonlyPolicy,
                mcpExecPolicy: mcpExecPolicy,
                accessMode: accessMode,
                jumpHostNodeId: jumpHostNodeId,
                tunnelRemotePort: tunnelRemotePort,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SshNodesTableTable, SshNodesTableData>(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $SshNodesTableTable,
                    SshNodesTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SshNodesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $SshNodesTableTable,
      SshNodesTableData,
      $$SshNodesTableTableFilterComposer,
      $$SshNodesTableTableOrderingComposer,
      $$SshNodesTableTableAnnotationComposer,
      $$SshNodesTableTableCreateCompanionBuilder,
      $$SshNodesTableTableUpdateCompanionBuilder,
      (
        SshNodesTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $SshNodesTableTable,
          SshNodesTableData
        >,
      ),
      SshNodesTableData,
      PrefetchHooks Function()
    >;
typedef $$SshKeysTableTableCreateCompanionBuilder =
    SshKeysTableCompanion Function({
      required String id,
      required String label,
      required String algorithm,
      required String privateKeyPem,
      Value<String?> publicKeyOpenSsh,
      Value<String?> fingerprint,
      Value<String?> passphrase,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$SshKeysTableTableUpdateCompanionBuilder =
    SshKeysTableCompanion Function({
      Value<String> id,
      Value<String> label,
      Value<String> algorithm,
      Value<String> privateKeyPem,
      Value<String?> publicKeyOpenSsh,
      Value<String?> fingerprint,
      Value<String?> passphrase,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$SshKeysTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $SshKeysTableTable> {
  $$SshKeysTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get algorithm => $composableBuilder(
    column: $table.algorithm,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get privateKeyPem => $composableBuilder(
    column: $table.privateKeyPem,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publicKeyOpenSsh => $composableBuilder(
    column: $table.publicKeyOpenSsh,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get passphrase => $composableBuilder(
    column: $table.passphrase,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SshKeysTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $SshKeysTableTable> {
  $$SshKeysTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get algorithm => $composableBuilder(
    column: $table.algorithm,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get privateKeyPem => $composableBuilder(
    column: $table.privateKeyPem,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publicKeyOpenSsh => $composableBuilder(
    column: $table.publicKeyOpenSsh,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get passphrase => $composableBuilder(
    column: $table.passphrase,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SshKeysTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $SshKeysTableTable> {
  $$SshKeysTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<String> get algorithm =>
      $composableBuilder(column: $table.algorithm, builder: (column) => column);

  GeneratedColumn<String> get privateKeyPem => $composableBuilder(
    column: $table.privateKeyPem,
    builder: (column) => column,
  );

  GeneratedColumn<String> get publicKeyOpenSsh => $composableBuilder(
    column: $table.publicKeyOpenSsh,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<String> get passphrase => $composableBuilder(
    column: $table.passphrase,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SshKeysTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $SshKeysTableTable,
          SshKeysTableData,
          $$SshKeysTableTableFilterComposer,
          $$SshKeysTableTableOrderingComposer,
          $$SshKeysTableTableAnnotationComposer,
          $$SshKeysTableTableCreateCompanionBuilder,
          $$SshKeysTableTableUpdateCompanionBuilder,
          (
            SshKeysTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $SshKeysTableTable,
              SshKeysTableData
            >,
          ),
          SshKeysTableData,
          PrefetchHooks Function()
        > {
  $$SshKeysTableTableTableManager(_$NoklyrDatabase db, $SshKeysTableTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SshKeysTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SshKeysTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SshKeysTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<String> algorithm = const Value.absent(),
                Value<String> privateKeyPem = const Value.absent(),
                Value<String?> publicKeyOpenSsh = const Value.absent(),
                Value<String?> fingerprint = const Value.absent(),
                Value<String?> passphrase = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SshKeysTableCompanion(
                id: id,
                label: label,
                algorithm: algorithm,
                privateKeyPem: privateKeyPem,
                publicKeyOpenSsh: publicKeyOpenSsh,
                fingerprint: fingerprint,
                passphrase: passphrase,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String label,
                required String algorithm,
                required String privateKeyPem,
                Value<String?> publicKeyOpenSsh = const Value.absent(),
                Value<String?> fingerprint = const Value.absent(),
                Value<String?> passphrase = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => SshKeysTableCompanion.insert(
                id: id,
                label: label,
                algorithm: algorithm,
                privateKeyPem: privateKeyPem,
                publicKeyOpenSsh: publicKeyOpenSsh,
                fingerprint: fingerprint,
                passphrase: passphrase,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SshKeysTableTable, SshKeysTableData>(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $SshKeysTableTable,
                    SshKeysTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SshKeysTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $SshKeysTableTable,
      SshKeysTableData,
      $$SshKeysTableTableFilterComposer,
      $$SshKeysTableTableOrderingComposer,
      $$SshKeysTableTableAnnotationComposer,
      $$SshKeysTableTableCreateCompanionBuilder,
      $$SshKeysTableTableUpdateCompanionBuilder,
      (
        SshKeysTableData,
        BaseReferences<_$NoklyrDatabase, $SshKeysTableTable, SshKeysTableData>,
      ),
      SshKeysTableData,
      PrefetchHooks Function()
    >;
typedef $$SshSnippetsTableTableCreateCompanionBuilder =
    SshSnippetsTableCompanion Function({
      required String id,
      Value<String?> nodeId,
      required String name,
      required String command,
      Value<bool> confirmBeforeRun,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$SshSnippetsTableTableUpdateCompanionBuilder =
    SshSnippetsTableCompanion Function({
      Value<String> id,
      Value<String?> nodeId,
      Value<String> name,
      Value<String> command,
      Value<bool> confirmBeforeRun,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$SshSnippetsTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $SshSnippetsTableTable> {
  $$SshSnippetsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nodeId => $composableBuilder(
    column: $table.nodeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get command => $composableBuilder(
    column: $table.command,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get confirmBeforeRun => $composableBuilder(
    column: $table.confirmBeforeRun,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SshSnippetsTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $SshSnippetsTableTable> {
  $$SshSnippetsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nodeId => $composableBuilder(
    column: $table.nodeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get command => $composableBuilder(
    column: $table.command,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get confirmBeforeRun => $composableBuilder(
    column: $table.confirmBeforeRun,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SshSnippetsTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $SshSnippetsTableTable> {
  $$SshSnippetsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get nodeId =>
      $composableBuilder(column: $table.nodeId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get command =>
      $composableBuilder(column: $table.command, builder: (column) => column);

  GeneratedColumn<bool> get confirmBeforeRun => $composableBuilder(
    column: $table.confirmBeforeRun,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SshSnippetsTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $SshSnippetsTableTable,
          SshSnippetsTableData,
          $$SshSnippetsTableTableFilterComposer,
          $$SshSnippetsTableTableOrderingComposer,
          $$SshSnippetsTableTableAnnotationComposer,
          $$SshSnippetsTableTableCreateCompanionBuilder,
          $$SshSnippetsTableTableUpdateCompanionBuilder,
          (
            SshSnippetsTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $SshSnippetsTableTable,
              SshSnippetsTableData
            >,
          ),
          SshSnippetsTableData,
          PrefetchHooks Function()
        > {
  $$SshSnippetsTableTableTableManager(
    _$NoklyrDatabase db,
    $SshSnippetsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SshSnippetsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SshSnippetsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SshSnippetsTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String?> nodeId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> command = const Value.absent(),
                Value<bool> confirmBeforeRun = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SshSnippetsTableCompanion(
                id: id,
                nodeId: nodeId,
                name: name,
                command: command,
                confirmBeforeRun: confirmBeforeRun,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String?> nodeId = const Value.absent(),
                required String name,
                required String command,
                Value<bool> confirmBeforeRun = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => SshSnippetsTableCompanion.insert(
                id: id,
                nodeId: nodeId,
                name: name,
                command: command,
                confirmBeforeRun: confirmBeforeRun,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SshSnippetsTableTable, SshSnippetsTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $SshSnippetsTableTable,
                    SshSnippetsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SshSnippetsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $SshSnippetsTableTable,
      SshSnippetsTableData,
      $$SshSnippetsTableTableFilterComposer,
      $$SshSnippetsTableTableOrderingComposer,
      $$SshSnippetsTableTableAnnotationComposer,
      $$SshSnippetsTableTableCreateCompanionBuilder,
      $$SshSnippetsTableTableUpdateCompanionBuilder,
      (
        SshSnippetsTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $SshSnippetsTableTable,
          SshSnippetsTableData
        >,
      ),
      SshSnippetsTableData,
      PrefetchHooks Function()
    >;
typedef $$S3ProfilesTableTableCreateCompanionBuilder =
    S3ProfilesTableCompanion Function({
      required String id,
      required String label,
      Value<String> provider,
      required String endpoint,
      required String region,
      required String bucket,
      required String accessKeyId,
      required String secretAccessKey,
      Value<bool> pathStyle,
      Value<bool> shareWithMcp,
      Value<String> mcpListPolicy,
      Value<String> mcpGetPolicy,
      Value<String> mcpPutPolicy,
      Value<String> mcpDeletePolicy,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$S3ProfilesTableTableUpdateCompanionBuilder =
    S3ProfilesTableCompanion Function({
      Value<String> id,
      Value<String> label,
      Value<String> provider,
      Value<String> endpoint,
      Value<String> region,
      Value<String> bucket,
      Value<String> accessKeyId,
      Value<String> secretAccessKey,
      Value<bool> pathStyle,
      Value<bool> shareWithMcp,
      Value<String> mcpListPolicy,
      Value<String> mcpGetPolicy,
      Value<String> mcpPutPolicy,
      Value<String> mcpDeletePolicy,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$S3ProfilesTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $S3ProfilesTableTable> {
  $$S3ProfilesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get provider => $composableBuilder(
    column: $table.provider,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get endpoint => $composableBuilder(
    column: $table.endpoint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get region => $composableBuilder(
    column: $table.region,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get bucket => $composableBuilder(
    column: $table.bucket,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get accessKeyId => $composableBuilder(
    column: $table.accessKeyId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get secretAccessKey => $composableBuilder(
    column: $table.secretAccessKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get pathStyle => $composableBuilder(
    column: $table.pathStyle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get shareWithMcp => $composableBuilder(
    column: $table.shareWithMcp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mcpListPolicy => $composableBuilder(
    column: $table.mcpListPolicy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mcpGetPolicy => $composableBuilder(
    column: $table.mcpGetPolicy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mcpPutPolicy => $composableBuilder(
    column: $table.mcpPutPolicy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mcpDeletePolicy => $composableBuilder(
    column: $table.mcpDeletePolicy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$S3ProfilesTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $S3ProfilesTableTable> {
  $$S3ProfilesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get provider => $composableBuilder(
    column: $table.provider,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get endpoint => $composableBuilder(
    column: $table.endpoint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get region => $composableBuilder(
    column: $table.region,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bucket => $composableBuilder(
    column: $table.bucket,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get accessKeyId => $composableBuilder(
    column: $table.accessKeyId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get secretAccessKey => $composableBuilder(
    column: $table.secretAccessKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get pathStyle => $composableBuilder(
    column: $table.pathStyle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get shareWithMcp => $composableBuilder(
    column: $table.shareWithMcp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mcpListPolicy => $composableBuilder(
    column: $table.mcpListPolicy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mcpGetPolicy => $composableBuilder(
    column: $table.mcpGetPolicy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mcpPutPolicy => $composableBuilder(
    column: $table.mcpPutPolicy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mcpDeletePolicy => $composableBuilder(
    column: $table.mcpDeletePolicy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$S3ProfilesTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $S3ProfilesTableTable> {
  $$S3ProfilesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<String> get provider =>
      $composableBuilder(column: $table.provider, builder: (column) => column);

  GeneratedColumn<String> get endpoint =>
      $composableBuilder(column: $table.endpoint, builder: (column) => column);

  GeneratedColumn<String> get region =>
      $composableBuilder(column: $table.region, builder: (column) => column);

  GeneratedColumn<String> get bucket =>
      $composableBuilder(column: $table.bucket, builder: (column) => column);

  GeneratedColumn<String> get accessKeyId => $composableBuilder(
    column: $table.accessKeyId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get secretAccessKey => $composableBuilder(
    column: $table.secretAccessKey,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get pathStyle =>
      $composableBuilder(column: $table.pathStyle, builder: (column) => column);

  GeneratedColumn<bool> get shareWithMcp => $composableBuilder(
    column: $table.shareWithMcp,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mcpListPolicy => $composableBuilder(
    column: $table.mcpListPolicy,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mcpGetPolicy => $composableBuilder(
    column: $table.mcpGetPolicy,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mcpPutPolicy => $composableBuilder(
    column: $table.mcpPutPolicy,
    builder: (column) => column,
  );

  GeneratedColumn<String> get mcpDeletePolicy => $composableBuilder(
    column: $table.mcpDeletePolicy,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$S3ProfilesTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $S3ProfilesTableTable,
          S3ProfilesTableData,
          $$S3ProfilesTableTableFilterComposer,
          $$S3ProfilesTableTableOrderingComposer,
          $$S3ProfilesTableTableAnnotationComposer,
          $$S3ProfilesTableTableCreateCompanionBuilder,
          $$S3ProfilesTableTableUpdateCompanionBuilder,
          (
            S3ProfilesTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $S3ProfilesTableTable,
              S3ProfilesTableData
            >,
          ),
          S3ProfilesTableData,
          PrefetchHooks Function()
        > {
  $$S3ProfilesTableTableTableManager(
    _$NoklyrDatabase db,
    $S3ProfilesTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$S3ProfilesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$S3ProfilesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$S3ProfilesTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<String> provider = const Value.absent(),
                Value<String> endpoint = const Value.absent(),
                Value<String> region = const Value.absent(),
                Value<String> bucket = const Value.absent(),
                Value<String> accessKeyId = const Value.absent(),
                Value<String> secretAccessKey = const Value.absent(),
                Value<bool> pathStyle = const Value.absent(),
                Value<bool> shareWithMcp = const Value.absent(),
                Value<String> mcpListPolicy = const Value.absent(),
                Value<String> mcpGetPolicy = const Value.absent(),
                Value<String> mcpPutPolicy = const Value.absent(),
                Value<String> mcpDeletePolicy = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => S3ProfilesTableCompanion(
                id: id,
                label: label,
                provider: provider,
                endpoint: endpoint,
                region: region,
                bucket: bucket,
                accessKeyId: accessKeyId,
                secretAccessKey: secretAccessKey,
                pathStyle: pathStyle,
                shareWithMcp: shareWithMcp,
                mcpListPolicy: mcpListPolicy,
                mcpGetPolicy: mcpGetPolicy,
                mcpPutPolicy: mcpPutPolicy,
                mcpDeletePolicy: mcpDeletePolicy,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String label,
                Value<String> provider = const Value.absent(),
                required String endpoint,
                required String region,
                required String bucket,
                required String accessKeyId,
                required String secretAccessKey,
                Value<bool> pathStyle = const Value.absent(),
                Value<bool> shareWithMcp = const Value.absent(),
                Value<String> mcpListPolicy = const Value.absent(),
                Value<String> mcpGetPolicy = const Value.absent(),
                Value<String> mcpPutPolicy = const Value.absent(),
                Value<String> mcpDeletePolicy = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => S3ProfilesTableCompanion.insert(
                id: id,
                label: label,
                provider: provider,
                endpoint: endpoint,
                region: region,
                bucket: bucket,
                accessKeyId: accessKeyId,
                secretAccessKey: secretAccessKey,
                pathStyle: pathStyle,
                shareWithMcp: shareWithMcp,
                mcpListPolicy: mcpListPolicy,
                mcpGetPolicy: mcpGetPolicy,
                mcpPutPolicy: mcpPutPolicy,
                mcpDeletePolicy: mcpDeletePolicy,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$S3ProfilesTableTable, S3ProfilesTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $S3ProfilesTableTable,
                    S3ProfilesTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$S3ProfilesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $S3ProfilesTableTable,
      S3ProfilesTableData,
      $$S3ProfilesTableTableFilterComposer,
      $$S3ProfilesTableTableOrderingComposer,
      $$S3ProfilesTableTableAnnotationComposer,
      $$S3ProfilesTableTableCreateCompanionBuilder,
      $$S3ProfilesTableTableUpdateCompanionBuilder,
      (
        S3ProfilesTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $S3ProfilesTableTable,
          S3ProfilesTableData
        >,
      ),
      S3ProfilesTableData,
      PrefetchHooks Function()
    >;
typedef $$AgentEndpointsTableTableCreateCompanionBuilder =
    AgentEndpointsTableCompanion Function({
      required String id,
      required String label,
      required String baseUrl,
      required String kind,
      Value<String?> model,
      Value<String?> apiKey,
      Value<String?> systemPrompt,
      Value<String> executionMode,
      Value<String> toolCallingMode,
      Value<int> maxSteps,
      Value<bool> enableLocalSshTools,
      Value<bool> enableLocalS3Tools,
      Value<bool> enableLocalMemoryTools,
      Value<String> enabledMcpServerIdsJson,
      Value<int?> contextWindow,
      Value<bool> autoCompactEnabled,
      Value<int> autoCompactThresholdPercent,
      Value<String> responseStyle,
      Value<String?> compactionModel,
      Value<String> extraHeadersJson,
      Value<String> providerOrderJson,
      Value<String?> projectId,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$AgentEndpointsTableTableUpdateCompanionBuilder =
    AgentEndpointsTableCompanion Function({
      Value<String> id,
      Value<String> label,
      Value<String> baseUrl,
      Value<String> kind,
      Value<String?> model,
      Value<String?> apiKey,
      Value<String?> systemPrompt,
      Value<String> executionMode,
      Value<String> toolCallingMode,
      Value<int> maxSteps,
      Value<bool> enableLocalSshTools,
      Value<bool> enableLocalS3Tools,
      Value<bool> enableLocalMemoryTools,
      Value<String> enabledMcpServerIdsJson,
      Value<int?> contextWindow,
      Value<bool> autoCompactEnabled,
      Value<int> autoCompactThresholdPercent,
      Value<String> responseStyle,
      Value<String?> compactionModel,
      Value<String> extraHeadersJson,
      Value<String> providerOrderJson,
      Value<String?> projectId,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$AgentEndpointsTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $AgentEndpointsTableTable> {
  $$AgentEndpointsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get baseUrl => $composableBuilder(
    column: $table.baseUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get apiKey => $composableBuilder(
    column: $table.apiKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get systemPrompt => $composableBuilder(
    column: $table.systemPrompt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get executionMode => $composableBuilder(
    column: $table.executionMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toolCallingMode => $composableBuilder(
    column: $table.toolCallingMode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get maxSteps => $composableBuilder(
    column: $table.maxSteps,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enableLocalSshTools => $composableBuilder(
    column: $table.enableLocalSshTools,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enableLocalS3Tools => $composableBuilder(
    column: $table.enableLocalS3Tools,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enableLocalMemoryTools => $composableBuilder(
    column: $table.enableLocalMemoryTools,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get enabledMcpServerIdsJson => $composableBuilder(
    column: $table.enabledMcpServerIdsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get contextWindow => $composableBuilder(
    column: $table.contextWindow,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get autoCompactEnabled => $composableBuilder(
    column: $table.autoCompactEnabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get autoCompactThresholdPercent => $composableBuilder(
    column: $table.autoCompactThresholdPercent,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get responseStyle => $composableBuilder(
    column: $table.responseStyle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get compactionModel => $composableBuilder(
    column: $table.compactionModel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get extraHeadersJson => $composableBuilder(
    column: $table.extraHeadersJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get providerOrderJson => $composableBuilder(
    column: $table.providerOrderJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get projectId => $composableBuilder(
    column: $table.projectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AgentEndpointsTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $AgentEndpointsTableTable> {
  $$AgentEndpointsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get baseUrl => $composableBuilder(
    column: $table.baseUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get apiKey => $composableBuilder(
    column: $table.apiKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get systemPrompt => $composableBuilder(
    column: $table.systemPrompt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get executionMode => $composableBuilder(
    column: $table.executionMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toolCallingMode => $composableBuilder(
    column: $table.toolCallingMode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get maxSteps => $composableBuilder(
    column: $table.maxSteps,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enableLocalSshTools => $composableBuilder(
    column: $table.enableLocalSshTools,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enableLocalS3Tools => $composableBuilder(
    column: $table.enableLocalS3Tools,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enableLocalMemoryTools => $composableBuilder(
    column: $table.enableLocalMemoryTools,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get enabledMcpServerIdsJson => $composableBuilder(
    column: $table.enabledMcpServerIdsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get contextWindow => $composableBuilder(
    column: $table.contextWindow,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get autoCompactEnabled => $composableBuilder(
    column: $table.autoCompactEnabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get autoCompactThresholdPercent => $composableBuilder(
    column: $table.autoCompactThresholdPercent,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get responseStyle => $composableBuilder(
    column: $table.responseStyle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get compactionModel => $composableBuilder(
    column: $table.compactionModel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get extraHeadersJson => $composableBuilder(
    column: $table.extraHeadersJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get providerOrderJson => $composableBuilder(
    column: $table.providerOrderJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get projectId => $composableBuilder(
    column: $table.projectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AgentEndpointsTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $AgentEndpointsTableTable> {
  $$AgentEndpointsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<String> get baseUrl =>
      $composableBuilder(column: $table.baseUrl, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get apiKey =>
      $composableBuilder(column: $table.apiKey, builder: (column) => column);

  GeneratedColumn<String> get systemPrompt => $composableBuilder(
    column: $table.systemPrompt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get executionMode => $composableBuilder(
    column: $table.executionMode,
    builder: (column) => column,
  );

  GeneratedColumn<String> get toolCallingMode => $composableBuilder(
    column: $table.toolCallingMode,
    builder: (column) => column,
  );

  GeneratedColumn<int> get maxSteps =>
      $composableBuilder(column: $table.maxSteps, builder: (column) => column);

  GeneratedColumn<bool> get enableLocalSshTools => $composableBuilder(
    column: $table.enableLocalSshTools,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get enableLocalS3Tools => $composableBuilder(
    column: $table.enableLocalS3Tools,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get enableLocalMemoryTools => $composableBuilder(
    column: $table.enableLocalMemoryTools,
    builder: (column) => column,
  );

  GeneratedColumn<String> get enabledMcpServerIdsJson => $composableBuilder(
    column: $table.enabledMcpServerIdsJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get contextWindow => $composableBuilder(
    column: $table.contextWindow,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get autoCompactEnabled => $composableBuilder(
    column: $table.autoCompactEnabled,
    builder: (column) => column,
  );

  GeneratedColumn<int> get autoCompactThresholdPercent => $composableBuilder(
    column: $table.autoCompactThresholdPercent,
    builder: (column) => column,
  );

  GeneratedColumn<String> get responseStyle => $composableBuilder(
    column: $table.responseStyle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get compactionModel => $composableBuilder(
    column: $table.compactionModel,
    builder: (column) => column,
  );

  GeneratedColumn<String> get extraHeadersJson => $composableBuilder(
    column: $table.extraHeadersJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get providerOrderJson => $composableBuilder(
    column: $table.providerOrderJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get projectId =>
      $composableBuilder(column: $table.projectId, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$AgentEndpointsTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $AgentEndpointsTableTable,
          AgentEndpointsTableData,
          $$AgentEndpointsTableTableFilterComposer,
          $$AgentEndpointsTableTableOrderingComposer,
          $$AgentEndpointsTableTableAnnotationComposer,
          $$AgentEndpointsTableTableCreateCompanionBuilder,
          $$AgentEndpointsTableTableUpdateCompanionBuilder,
          (
            AgentEndpointsTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $AgentEndpointsTableTable,
              AgentEndpointsTableData
            >,
          ),
          AgentEndpointsTableData,
          PrefetchHooks Function()
        > {
  $$AgentEndpointsTableTableTableManager(
    _$NoklyrDatabase db,
    $AgentEndpointsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AgentEndpointsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AgentEndpointsTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AgentEndpointsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<String> baseUrl = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String?> model = const Value.absent(),
                Value<String?> apiKey = const Value.absent(),
                Value<String?> systemPrompt = const Value.absent(),
                Value<String> executionMode = const Value.absent(),
                Value<String> toolCallingMode = const Value.absent(),
                Value<int> maxSteps = const Value.absent(),
                Value<bool> enableLocalSshTools = const Value.absent(),
                Value<bool> enableLocalS3Tools = const Value.absent(),
                Value<bool> enableLocalMemoryTools = const Value.absent(),
                Value<String> enabledMcpServerIdsJson = const Value.absent(),
                Value<int?> contextWindow = const Value.absent(),
                Value<bool> autoCompactEnabled = const Value.absent(),
                Value<int> autoCompactThresholdPercent = const Value.absent(),
                Value<String> responseStyle = const Value.absent(),
                Value<String?> compactionModel = const Value.absent(),
                Value<String> extraHeadersJson = const Value.absent(),
                Value<String> providerOrderJson = const Value.absent(),
                Value<String?> projectId = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentEndpointsTableCompanion(
                id: id,
                label: label,
                baseUrl: baseUrl,
                kind: kind,
                model: model,
                apiKey: apiKey,
                systemPrompt: systemPrompt,
                executionMode: executionMode,
                toolCallingMode: toolCallingMode,
                maxSteps: maxSteps,
                enableLocalSshTools: enableLocalSshTools,
                enableLocalS3Tools: enableLocalS3Tools,
                enableLocalMemoryTools: enableLocalMemoryTools,
                enabledMcpServerIdsJson: enabledMcpServerIdsJson,
                contextWindow: contextWindow,
                autoCompactEnabled: autoCompactEnabled,
                autoCompactThresholdPercent: autoCompactThresholdPercent,
                responseStyle: responseStyle,
                compactionModel: compactionModel,
                extraHeadersJson: extraHeadersJson,
                providerOrderJson: providerOrderJson,
                projectId: projectId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String label,
                required String baseUrl,
                required String kind,
                Value<String?> model = const Value.absent(),
                Value<String?> apiKey = const Value.absent(),
                Value<String?> systemPrompt = const Value.absent(),
                Value<String> executionMode = const Value.absent(),
                Value<String> toolCallingMode = const Value.absent(),
                Value<int> maxSteps = const Value.absent(),
                Value<bool> enableLocalSshTools = const Value.absent(),
                Value<bool> enableLocalS3Tools = const Value.absent(),
                Value<bool> enableLocalMemoryTools = const Value.absent(),
                Value<String> enabledMcpServerIdsJson = const Value.absent(),
                Value<int?> contextWindow = const Value.absent(),
                Value<bool> autoCompactEnabled = const Value.absent(),
                Value<int> autoCompactThresholdPercent = const Value.absent(),
                Value<String> responseStyle = const Value.absent(),
                Value<String?> compactionModel = const Value.absent(),
                Value<String> extraHeadersJson = const Value.absent(),
                Value<String> providerOrderJson = const Value.absent(),
                Value<String?> projectId = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => AgentEndpointsTableCompanion.insert(
                id: id,
                label: label,
                baseUrl: baseUrl,
                kind: kind,
                model: model,
                apiKey: apiKey,
                systemPrompt: systemPrompt,
                executionMode: executionMode,
                toolCallingMode: toolCallingMode,
                maxSteps: maxSteps,
                enableLocalSshTools: enableLocalSshTools,
                enableLocalS3Tools: enableLocalS3Tools,
                enableLocalMemoryTools: enableLocalMemoryTools,
                enabledMcpServerIdsJson: enabledMcpServerIdsJson,
                contextWindow: contextWindow,
                autoCompactEnabled: autoCompactEnabled,
                autoCompactThresholdPercent: autoCompactThresholdPercent,
                responseStyle: responseStyle,
                compactionModel: compactionModel,
                extraHeadersJson: extraHeadersJson,
                providerOrderJson: providerOrderJson,
                projectId: projectId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $AgentEndpointsTableTable,
                    AgentEndpointsTableData
                  >(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $AgentEndpointsTableTable,
                    AgentEndpointsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AgentEndpointsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $AgentEndpointsTableTable,
      AgentEndpointsTableData,
      $$AgentEndpointsTableTableFilterComposer,
      $$AgentEndpointsTableTableOrderingComposer,
      $$AgentEndpointsTableTableAnnotationComposer,
      $$AgentEndpointsTableTableCreateCompanionBuilder,
      $$AgentEndpointsTableTableUpdateCompanionBuilder,
      (
        AgentEndpointsTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $AgentEndpointsTableTable,
          AgentEndpointsTableData
        >,
      ),
      AgentEndpointsTableData,
      PrefetchHooks Function()
    >;
typedef $$AgentConversationsTableTableCreateCompanionBuilder =
    AgentConversationsTableCompanion Function({
      required String id,
      required String endpointId,
      required String title,
      Value<String?> toolSnapshotJson,
      Value<int> inputTokens,
      Value<int> outputTokens,
      Value<int> cacheReadTokens,
      Value<int> cacheCreationTokens,
      Value<int> contextPromptTokens,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$AgentConversationsTableTableUpdateCompanionBuilder =
    AgentConversationsTableCompanion Function({
      Value<String> id,
      Value<String> endpointId,
      Value<String> title,
      Value<String?> toolSnapshotJson,
      Value<int> inputTokens,
      Value<int> outputTokens,
      Value<int> cacheReadTokens,
      Value<int> cacheCreationTokens,
      Value<int> contextPromptTokens,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$AgentConversationsTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $AgentConversationsTableTable> {
  $$AgentConversationsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get endpointId => $composableBuilder(
    column: $table.endpointId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toolSnapshotJson => $composableBuilder(
    column: $table.toolSnapshotJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get inputTokens => $composableBuilder(
    column: $table.inputTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get outputTokens => $composableBuilder(
    column: $table.outputTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cacheReadTokens => $composableBuilder(
    column: $table.cacheReadTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get cacheCreationTokens => $composableBuilder(
    column: $table.cacheCreationTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get contextPromptTokens => $composableBuilder(
    column: $table.contextPromptTokens,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AgentConversationsTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $AgentConversationsTableTable> {
  $$AgentConversationsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get endpointId => $composableBuilder(
    column: $table.endpointId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toolSnapshotJson => $composableBuilder(
    column: $table.toolSnapshotJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get inputTokens => $composableBuilder(
    column: $table.inputTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get outputTokens => $composableBuilder(
    column: $table.outputTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cacheReadTokens => $composableBuilder(
    column: $table.cacheReadTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get cacheCreationTokens => $composableBuilder(
    column: $table.cacheCreationTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get contextPromptTokens => $composableBuilder(
    column: $table.contextPromptTokens,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AgentConversationsTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $AgentConversationsTableTable> {
  $$AgentConversationsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get endpointId => $composableBuilder(
    column: $table.endpointId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get toolSnapshotJson => $composableBuilder(
    column: $table.toolSnapshotJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get inputTokens => $composableBuilder(
    column: $table.inputTokens,
    builder: (column) => column,
  );

  GeneratedColumn<int> get outputTokens => $composableBuilder(
    column: $table.outputTokens,
    builder: (column) => column,
  );

  GeneratedColumn<int> get cacheReadTokens => $composableBuilder(
    column: $table.cacheReadTokens,
    builder: (column) => column,
  );

  GeneratedColumn<int> get cacheCreationTokens => $composableBuilder(
    column: $table.cacheCreationTokens,
    builder: (column) => column,
  );

  GeneratedColumn<int> get contextPromptTokens => $composableBuilder(
    column: $table.contextPromptTokens,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$AgentConversationsTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $AgentConversationsTableTable,
          AgentConversationsTableData,
          $$AgentConversationsTableTableFilterComposer,
          $$AgentConversationsTableTableOrderingComposer,
          $$AgentConversationsTableTableAnnotationComposer,
          $$AgentConversationsTableTableCreateCompanionBuilder,
          $$AgentConversationsTableTableUpdateCompanionBuilder,
          (
            AgentConversationsTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $AgentConversationsTableTable,
              AgentConversationsTableData
            >,
          ),
          AgentConversationsTableData,
          PrefetchHooks Function()
        > {
  $$AgentConversationsTableTableTableManager(
    _$NoklyrDatabase db,
    $AgentConversationsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AgentConversationsTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AgentConversationsTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AgentConversationsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> endpointId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> toolSnapshotJson = const Value.absent(),
                Value<int> inputTokens = const Value.absent(),
                Value<int> outputTokens = const Value.absent(),
                Value<int> cacheReadTokens = const Value.absent(),
                Value<int> cacheCreationTokens = const Value.absent(),
                Value<int> contextPromptTokens = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentConversationsTableCompanion(
                id: id,
                endpointId: endpointId,
                title: title,
                toolSnapshotJson: toolSnapshotJson,
                inputTokens: inputTokens,
                outputTokens: outputTokens,
                cacheReadTokens: cacheReadTokens,
                cacheCreationTokens: cacheCreationTokens,
                contextPromptTokens: contextPromptTokens,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String endpointId,
                required String title,
                Value<String?> toolSnapshotJson = const Value.absent(),
                Value<int> inputTokens = const Value.absent(),
                Value<int> outputTokens = const Value.absent(),
                Value<int> cacheReadTokens = const Value.absent(),
                Value<int> cacheCreationTokens = const Value.absent(),
                Value<int> contextPromptTokens = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => AgentConversationsTableCompanion.insert(
                id: id,
                endpointId: endpointId,
                title: title,
                toolSnapshotJson: toolSnapshotJson,
                inputTokens: inputTokens,
                outputTokens: outputTokens,
                cacheReadTokens: cacheReadTokens,
                cacheCreationTokens: cacheCreationTokens,
                contextPromptTokens: contextPromptTokens,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $AgentConversationsTableTable,
                    AgentConversationsTableData
                  >(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $AgentConversationsTableTable,
                    AgentConversationsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AgentConversationsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $AgentConversationsTableTable,
      AgentConversationsTableData,
      $$AgentConversationsTableTableFilterComposer,
      $$AgentConversationsTableTableOrderingComposer,
      $$AgentConversationsTableTableAnnotationComposer,
      $$AgentConversationsTableTableCreateCompanionBuilder,
      $$AgentConversationsTableTableUpdateCompanionBuilder,
      (
        AgentConversationsTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $AgentConversationsTableTable,
          AgentConversationsTableData
        >,
      ),
      AgentConversationsTableData,
      PrefetchHooks Function()
    >;
typedef $$AgentMessagesTableTableCreateCompanionBuilder =
    AgentMessagesTableCompanion Function({
      required String id,
      required String endpointId,
      Value<String> conversationId,
      required String role,
      required String content,
      Value<String?> toolCallId,
      Value<String?> toolName,
      Value<String?> toolTarget,
      Value<String?> toolInput,
      Value<String?> toolOutput,
      Value<String?> approvalId,
      Value<String?> approvalStatus,
      Value<String?> stepId,
      Value<String?> reasoningJson,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$AgentMessagesTableTableUpdateCompanionBuilder =
    AgentMessagesTableCompanion Function({
      Value<String> id,
      Value<String> endpointId,
      Value<String> conversationId,
      Value<String> role,
      Value<String> content,
      Value<String?> toolCallId,
      Value<String?> toolName,
      Value<String?> toolTarget,
      Value<String?> toolInput,
      Value<String?> toolOutput,
      Value<String?> approvalId,
      Value<String?> approvalStatus,
      Value<String?> stepId,
      Value<String?> reasoningJson,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$AgentMessagesTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $AgentMessagesTableTable> {
  $$AgentMessagesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get endpointId => $composableBuilder(
    column: $table.endpointId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toolCallId => $composableBuilder(
    column: $table.toolCallId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toolName => $composableBuilder(
    column: $table.toolName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toolTarget => $composableBuilder(
    column: $table.toolTarget,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toolInput => $composableBuilder(
    column: $table.toolInput,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get toolOutput => $composableBuilder(
    column: $table.toolOutput,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get approvalId => $composableBuilder(
    column: $table.approvalId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get approvalStatus => $composableBuilder(
    column: $table.approvalStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get stepId => $composableBuilder(
    column: $table.stepId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reasoningJson => $composableBuilder(
    column: $table.reasoningJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AgentMessagesTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $AgentMessagesTableTable> {
  $$AgentMessagesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get endpointId => $composableBuilder(
    column: $table.endpointId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get content => $composableBuilder(
    column: $table.content,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toolCallId => $composableBuilder(
    column: $table.toolCallId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toolName => $composableBuilder(
    column: $table.toolName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toolTarget => $composableBuilder(
    column: $table.toolTarget,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toolInput => $composableBuilder(
    column: $table.toolInput,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get toolOutput => $composableBuilder(
    column: $table.toolOutput,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get approvalId => $composableBuilder(
    column: $table.approvalId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get approvalStatus => $composableBuilder(
    column: $table.approvalStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stepId => $composableBuilder(
    column: $table.stepId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reasoningJson => $composableBuilder(
    column: $table.reasoningJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AgentMessagesTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $AgentMessagesTableTable> {
  $$AgentMessagesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get endpointId => $composableBuilder(
    column: $table.endpointId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<String> get content =>
      $composableBuilder(column: $table.content, builder: (column) => column);

  GeneratedColumn<String> get toolCallId => $composableBuilder(
    column: $table.toolCallId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get toolName =>
      $composableBuilder(column: $table.toolName, builder: (column) => column);

  GeneratedColumn<String> get toolTarget => $composableBuilder(
    column: $table.toolTarget,
    builder: (column) => column,
  );

  GeneratedColumn<String> get toolInput =>
      $composableBuilder(column: $table.toolInput, builder: (column) => column);

  GeneratedColumn<String> get toolOutput => $composableBuilder(
    column: $table.toolOutput,
    builder: (column) => column,
  );

  GeneratedColumn<String> get approvalId => $composableBuilder(
    column: $table.approvalId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get approvalStatus => $composableBuilder(
    column: $table.approvalStatus,
    builder: (column) => column,
  );

  GeneratedColumn<String> get stepId =>
      $composableBuilder(column: $table.stepId, builder: (column) => column);

  GeneratedColumn<String> get reasoningJson => $composableBuilder(
    column: $table.reasoningJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$AgentMessagesTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $AgentMessagesTableTable,
          AgentMessagesTableData,
          $$AgentMessagesTableTableFilterComposer,
          $$AgentMessagesTableTableOrderingComposer,
          $$AgentMessagesTableTableAnnotationComposer,
          $$AgentMessagesTableTableCreateCompanionBuilder,
          $$AgentMessagesTableTableUpdateCompanionBuilder,
          (
            AgentMessagesTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $AgentMessagesTableTable,
              AgentMessagesTableData
            >,
          ),
          AgentMessagesTableData,
          PrefetchHooks Function()
        > {
  $$AgentMessagesTableTableTableManager(
    _$NoklyrDatabase db,
    $AgentMessagesTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AgentMessagesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AgentMessagesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AgentMessagesTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> endpointId = const Value.absent(),
                Value<String> conversationId = const Value.absent(),
                Value<String> role = const Value.absent(),
                Value<String> content = const Value.absent(),
                Value<String?> toolCallId = const Value.absent(),
                Value<String?> toolName = const Value.absent(),
                Value<String?> toolTarget = const Value.absent(),
                Value<String?> toolInput = const Value.absent(),
                Value<String?> toolOutput = const Value.absent(),
                Value<String?> approvalId = const Value.absent(),
                Value<String?> approvalStatus = const Value.absent(),
                Value<String?> stepId = const Value.absent(),
                Value<String?> reasoningJson = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentMessagesTableCompanion(
                id: id,
                endpointId: endpointId,
                conversationId: conversationId,
                role: role,
                content: content,
                toolCallId: toolCallId,
                toolName: toolName,
                toolTarget: toolTarget,
                toolInput: toolInput,
                toolOutput: toolOutput,
                approvalId: approvalId,
                approvalStatus: approvalStatus,
                stepId: stepId,
                reasoningJson: reasoningJson,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String endpointId,
                Value<String> conversationId = const Value.absent(),
                required String role,
                required String content,
                Value<String?> toolCallId = const Value.absent(),
                Value<String?> toolName = const Value.absent(),
                Value<String?> toolTarget = const Value.absent(),
                Value<String?> toolInput = const Value.absent(),
                Value<String?> toolOutput = const Value.absent(),
                Value<String?> approvalId = const Value.absent(),
                Value<String?> approvalStatus = const Value.absent(),
                Value<String?> stepId = const Value.absent(),
                Value<String?> reasoningJson = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => AgentMessagesTableCompanion.insert(
                id: id,
                endpointId: endpointId,
                conversationId: conversationId,
                role: role,
                content: content,
                toolCallId: toolCallId,
                toolName: toolName,
                toolTarget: toolTarget,
                toolInput: toolInput,
                toolOutput: toolOutput,
                approvalId: approvalId,
                approvalStatus: approvalStatus,
                stepId: stepId,
                reasoningJson: reasoningJson,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AgentMessagesTableTable, AgentMessagesTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $AgentMessagesTableTable,
                    AgentMessagesTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AgentMessagesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $AgentMessagesTableTable,
      AgentMessagesTableData,
      $$AgentMessagesTableTableFilterComposer,
      $$AgentMessagesTableTableOrderingComposer,
      $$AgentMessagesTableTableAnnotationComposer,
      $$AgentMessagesTableTableCreateCompanionBuilder,
      $$AgentMessagesTableTableUpdateCompanionBuilder,
      (
        AgentMessagesTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $AgentMessagesTableTable,
          AgentMessagesTableData
        >,
      ),
      AgentMessagesTableData,
      PrefetchHooks Function()
    >;
typedef $$ExternalMcpServersTableTableCreateCompanionBuilder =
    ExternalMcpServersTableCompanion Function({
      required String id,
      required String label,
      required String url,
      Value<String?> authHeader,
      Value<String> defaultPolicy,
      Value<String> cachedToolsJson,
      Value<DateTime?> lastSyncedAt,
      required DateTime createdAt,
      Value<bool> enabled,
      Value<String?> oauthClientId,
      Value<String?> oauthClientSecret,
      Value<String?> oauthTokenEndpoint,
      Value<String?> oauthResource,
      Value<String?> oauthScopes,
      Value<String?> oauthAccessToken,
      Value<String?> oauthRefreshToken,
      Value<DateTime?> oauthExpiresAt,
      Value<DateTime?> oauthConnectedAt,
      Value<int> rowid,
    });
typedef $$ExternalMcpServersTableTableUpdateCompanionBuilder =
    ExternalMcpServersTableCompanion Function({
      Value<String> id,
      Value<String> label,
      Value<String> url,
      Value<String?> authHeader,
      Value<String> defaultPolicy,
      Value<String> cachedToolsJson,
      Value<DateTime?> lastSyncedAt,
      Value<DateTime> createdAt,
      Value<bool> enabled,
      Value<String?> oauthClientId,
      Value<String?> oauthClientSecret,
      Value<String?> oauthTokenEndpoint,
      Value<String?> oauthResource,
      Value<String?> oauthScopes,
      Value<String?> oauthAccessToken,
      Value<String?> oauthRefreshToken,
      Value<DateTime?> oauthExpiresAt,
      Value<DateTime?> oauthConnectedAt,
      Value<int> rowid,
    });

class $$ExternalMcpServersTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $ExternalMcpServersTableTable> {
  $$ExternalMcpServersTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get url => $composableBuilder(
    column: $table.url,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authHeader => $composableBuilder(
    column: $table.authHeader,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get defaultPolicy => $composableBuilder(
    column: $table.defaultPolicy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get cachedToolsJson => $composableBuilder(
    column: $table.cachedToolsJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get oauthClientId => $composableBuilder(
    column: $table.oauthClientId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get oauthClientSecret => $composableBuilder(
    column: $table.oauthClientSecret,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get oauthTokenEndpoint => $composableBuilder(
    column: $table.oauthTokenEndpoint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get oauthResource => $composableBuilder(
    column: $table.oauthResource,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get oauthScopes => $composableBuilder(
    column: $table.oauthScopes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get oauthAccessToken => $composableBuilder(
    column: $table.oauthAccessToken,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get oauthRefreshToken => $composableBuilder(
    column: $table.oauthRefreshToken,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get oauthExpiresAt => $composableBuilder(
    column: $table.oauthExpiresAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get oauthConnectedAt => $composableBuilder(
    column: $table.oauthConnectedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ExternalMcpServersTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $ExternalMcpServersTableTable> {
  $$ExternalMcpServersTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get url => $composableBuilder(
    column: $table.url,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authHeader => $composableBuilder(
    column: $table.authHeader,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get defaultPolicy => $composableBuilder(
    column: $table.defaultPolicy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get cachedToolsJson => $composableBuilder(
    column: $table.cachedToolsJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get oauthClientId => $composableBuilder(
    column: $table.oauthClientId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get oauthClientSecret => $composableBuilder(
    column: $table.oauthClientSecret,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get oauthTokenEndpoint => $composableBuilder(
    column: $table.oauthTokenEndpoint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get oauthResource => $composableBuilder(
    column: $table.oauthResource,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get oauthScopes => $composableBuilder(
    column: $table.oauthScopes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get oauthAccessToken => $composableBuilder(
    column: $table.oauthAccessToken,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get oauthRefreshToken => $composableBuilder(
    column: $table.oauthRefreshToken,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get oauthExpiresAt => $composableBuilder(
    column: $table.oauthExpiresAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get oauthConnectedAt => $composableBuilder(
    column: $table.oauthConnectedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ExternalMcpServersTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $ExternalMcpServersTableTable> {
  $$ExternalMcpServersTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<String> get url =>
      $composableBuilder(column: $table.url, builder: (column) => column);

  GeneratedColumn<String> get authHeader => $composableBuilder(
    column: $table.authHeader,
    builder: (column) => column,
  );

  GeneratedColumn<String> get defaultPolicy => $composableBuilder(
    column: $table.defaultPolicy,
    builder: (column) => column,
  );

  GeneratedColumn<String> get cachedToolsJson => $composableBuilder(
    column: $table.cachedToolsJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<String> get oauthClientId => $composableBuilder(
    column: $table.oauthClientId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get oauthClientSecret => $composableBuilder(
    column: $table.oauthClientSecret,
    builder: (column) => column,
  );

  GeneratedColumn<String> get oauthTokenEndpoint => $composableBuilder(
    column: $table.oauthTokenEndpoint,
    builder: (column) => column,
  );

  GeneratedColumn<String> get oauthResource => $composableBuilder(
    column: $table.oauthResource,
    builder: (column) => column,
  );

  GeneratedColumn<String> get oauthScopes => $composableBuilder(
    column: $table.oauthScopes,
    builder: (column) => column,
  );

  GeneratedColumn<String> get oauthAccessToken => $composableBuilder(
    column: $table.oauthAccessToken,
    builder: (column) => column,
  );

  GeneratedColumn<String> get oauthRefreshToken => $composableBuilder(
    column: $table.oauthRefreshToken,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get oauthExpiresAt => $composableBuilder(
    column: $table.oauthExpiresAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get oauthConnectedAt => $composableBuilder(
    column: $table.oauthConnectedAt,
    builder: (column) => column,
  );
}

class $$ExternalMcpServersTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $ExternalMcpServersTableTable,
          ExternalMcpServersTableData,
          $$ExternalMcpServersTableTableFilterComposer,
          $$ExternalMcpServersTableTableOrderingComposer,
          $$ExternalMcpServersTableTableAnnotationComposer,
          $$ExternalMcpServersTableTableCreateCompanionBuilder,
          $$ExternalMcpServersTableTableUpdateCompanionBuilder,
          (
            ExternalMcpServersTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $ExternalMcpServersTableTable,
              ExternalMcpServersTableData
            >,
          ),
          ExternalMcpServersTableData,
          PrefetchHooks Function()
        > {
  $$ExternalMcpServersTableTableTableManager(
    _$NoklyrDatabase db,
    $ExternalMcpServersTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ExternalMcpServersTableTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$ExternalMcpServersTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$ExternalMcpServersTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<String> url = const Value.absent(),
                Value<String?> authHeader = const Value.absent(),
                Value<String> defaultPolicy = const Value.absent(),
                Value<String> cachedToolsJson = const Value.absent(),
                Value<DateTime?> lastSyncedAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<String?> oauthClientId = const Value.absent(),
                Value<String?> oauthClientSecret = const Value.absent(),
                Value<String?> oauthTokenEndpoint = const Value.absent(),
                Value<String?> oauthResource = const Value.absent(),
                Value<String?> oauthScopes = const Value.absent(),
                Value<String?> oauthAccessToken = const Value.absent(),
                Value<String?> oauthRefreshToken = const Value.absent(),
                Value<DateTime?> oauthExpiresAt = const Value.absent(),
                Value<DateTime?> oauthConnectedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ExternalMcpServersTableCompanion(
                id: id,
                label: label,
                url: url,
                authHeader: authHeader,
                defaultPolicy: defaultPolicy,
                cachedToolsJson: cachedToolsJson,
                lastSyncedAt: lastSyncedAt,
                createdAt: createdAt,
                enabled: enabled,
                oauthClientId: oauthClientId,
                oauthClientSecret: oauthClientSecret,
                oauthTokenEndpoint: oauthTokenEndpoint,
                oauthResource: oauthResource,
                oauthScopes: oauthScopes,
                oauthAccessToken: oauthAccessToken,
                oauthRefreshToken: oauthRefreshToken,
                oauthExpiresAt: oauthExpiresAt,
                oauthConnectedAt: oauthConnectedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String label,
                required String url,
                Value<String?> authHeader = const Value.absent(),
                Value<String> defaultPolicy = const Value.absent(),
                Value<String> cachedToolsJson = const Value.absent(),
                Value<DateTime?> lastSyncedAt = const Value.absent(),
                required DateTime createdAt,
                Value<bool> enabled = const Value.absent(),
                Value<String?> oauthClientId = const Value.absent(),
                Value<String?> oauthClientSecret = const Value.absent(),
                Value<String?> oauthTokenEndpoint = const Value.absent(),
                Value<String?> oauthResource = const Value.absent(),
                Value<String?> oauthScopes = const Value.absent(),
                Value<String?> oauthAccessToken = const Value.absent(),
                Value<String?> oauthRefreshToken = const Value.absent(),
                Value<DateTime?> oauthExpiresAt = const Value.absent(),
                Value<DateTime?> oauthConnectedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ExternalMcpServersTableCompanion.insert(
                id: id,
                label: label,
                url: url,
                authHeader: authHeader,
                defaultPolicy: defaultPolicy,
                cachedToolsJson: cachedToolsJson,
                lastSyncedAt: lastSyncedAt,
                createdAt: createdAt,
                enabled: enabled,
                oauthClientId: oauthClientId,
                oauthClientSecret: oauthClientSecret,
                oauthTokenEndpoint: oauthTokenEndpoint,
                oauthResource: oauthResource,
                oauthScopes: oauthScopes,
                oauthAccessToken: oauthAccessToken,
                oauthRefreshToken: oauthRefreshToken,
                oauthExpiresAt: oauthExpiresAt,
                oauthConnectedAt: oauthConnectedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $ExternalMcpServersTableTable,
                    ExternalMcpServersTableData
                  >(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $ExternalMcpServersTableTable,
                    ExternalMcpServersTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ExternalMcpServersTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $ExternalMcpServersTableTable,
      ExternalMcpServersTableData,
      $$ExternalMcpServersTableTableFilterComposer,
      $$ExternalMcpServersTableTableOrderingComposer,
      $$ExternalMcpServersTableTableAnnotationComposer,
      $$ExternalMcpServersTableTableCreateCompanionBuilder,
      $$ExternalMcpServersTableTableUpdateCompanionBuilder,
      (
        ExternalMcpServersTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $ExternalMcpServersTableTable,
          ExternalMcpServersTableData
        >,
      ),
      ExternalMcpServersTableData,
      PrefetchHooks Function()
    >;
typedef $$AgentMemoryTableTableCreateCompanionBuilder =
    AgentMemoryTableCompanion Function({
      required String key,
      required String value,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$AgentMemoryTableTableUpdateCompanionBuilder =
    AgentMemoryTableCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$AgentMemoryTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $AgentMemoryTableTable> {
  $$AgentMemoryTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AgentMemoryTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $AgentMemoryTableTable> {
  $$AgentMemoryTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AgentMemoryTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $AgentMemoryTableTable> {
  $$AgentMemoryTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$AgentMemoryTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $AgentMemoryTableTable,
          AgentMemoryTableData,
          $$AgentMemoryTableTableFilterComposer,
          $$AgentMemoryTableTableOrderingComposer,
          $$AgentMemoryTableTableAnnotationComposer,
          $$AgentMemoryTableTableCreateCompanionBuilder,
          $$AgentMemoryTableTableUpdateCompanionBuilder,
          (
            AgentMemoryTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $AgentMemoryTableTable,
              AgentMemoryTableData
            >,
          ),
          AgentMemoryTableData,
          PrefetchHooks Function()
        > {
  $$AgentMemoryTableTableTableManager(
    _$NoklyrDatabase db,
    $AgentMemoryTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AgentMemoryTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AgentMemoryTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AgentMemoryTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentMemoryTableCompanion(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => AgentMemoryTableCompanion.insert(
                key: key,
                value: value,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AgentMemoryTableTable, AgentMemoryTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $AgentMemoryTableTable,
                    AgentMemoryTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AgentMemoryTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $AgentMemoryTableTable,
      AgentMemoryTableData,
      $$AgentMemoryTableTableFilterComposer,
      $$AgentMemoryTableTableOrderingComposer,
      $$AgentMemoryTableTableAnnotationComposer,
      $$AgentMemoryTableTableCreateCompanionBuilder,
      $$AgentMemoryTableTableUpdateCompanionBuilder,
      (
        AgentMemoryTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $AgentMemoryTableTable,
          AgentMemoryTableData
        >,
      ),
      AgentMemoryTableData,
      PrefetchHooks Function()
    >;
typedef $$McpPeersTableTableCreateCompanionBuilder =
    McpPeersTableCompanion Function({
      required String id,
      required String label,
      required String endpoint,
      required String serverPublicKeyB64,
      required String publicKeyFingerprint,
      required String devicePrivateKeyB64,
      Value<DateTime?> lastSyncedAt,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$McpPeersTableTableUpdateCompanionBuilder =
    McpPeersTableCompanion Function({
      Value<String> id,
      Value<String> label,
      Value<String> endpoint,
      Value<String> serverPublicKeyB64,
      Value<String> publicKeyFingerprint,
      Value<String> devicePrivateKeyB64,
      Value<DateTime?> lastSyncedAt,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$McpPeersTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $McpPeersTableTable> {
  $$McpPeersTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get endpoint => $composableBuilder(
    column: $table.endpoint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get serverPublicKeyB64 => $composableBuilder(
    column: $table.serverPublicKeyB64,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get publicKeyFingerprint => $composableBuilder(
    column: $table.publicKeyFingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get devicePrivateKeyB64 => $composableBuilder(
    column: $table.devicePrivateKeyB64,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$McpPeersTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $McpPeersTableTable> {
  $$McpPeersTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get endpoint => $composableBuilder(
    column: $table.endpoint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get serverPublicKeyB64 => $composableBuilder(
    column: $table.serverPublicKeyB64,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get publicKeyFingerprint => $composableBuilder(
    column: $table.publicKeyFingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get devicePrivateKeyB64 => $composableBuilder(
    column: $table.devicePrivateKeyB64,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$McpPeersTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $McpPeersTableTable> {
  $$McpPeersTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<String> get endpoint =>
      $composableBuilder(column: $table.endpoint, builder: (column) => column);

  GeneratedColumn<String> get serverPublicKeyB64 => $composableBuilder(
    column: $table.serverPublicKeyB64,
    builder: (column) => column,
  );

  GeneratedColumn<String> get publicKeyFingerprint => $composableBuilder(
    column: $table.publicKeyFingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<String> get devicePrivateKeyB64 => $composableBuilder(
    column: $table.devicePrivateKeyB64,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastSyncedAt => $composableBuilder(
    column: $table.lastSyncedAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$McpPeersTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $McpPeersTableTable,
          McpPeersTableData,
          $$McpPeersTableTableFilterComposer,
          $$McpPeersTableTableOrderingComposer,
          $$McpPeersTableTableAnnotationComposer,
          $$McpPeersTableTableCreateCompanionBuilder,
          $$McpPeersTableTableUpdateCompanionBuilder,
          (
            McpPeersTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $McpPeersTableTable,
              McpPeersTableData
            >,
          ),
          McpPeersTableData,
          PrefetchHooks Function()
        > {
  $$McpPeersTableTableTableManager(
    _$NoklyrDatabase db,
    $McpPeersTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$McpPeersTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$McpPeersTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$McpPeersTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<String> endpoint = const Value.absent(),
                Value<String> serverPublicKeyB64 = const Value.absent(),
                Value<String> publicKeyFingerprint = const Value.absent(),
                Value<String> devicePrivateKeyB64 = const Value.absent(),
                Value<DateTime?> lastSyncedAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => McpPeersTableCompanion(
                id: id,
                label: label,
                endpoint: endpoint,
                serverPublicKeyB64: serverPublicKeyB64,
                publicKeyFingerprint: publicKeyFingerprint,
                devicePrivateKeyB64: devicePrivateKeyB64,
                lastSyncedAt: lastSyncedAt,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String label,
                required String endpoint,
                required String serverPublicKeyB64,
                required String publicKeyFingerprint,
                required String devicePrivateKeyB64,
                Value<DateTime?> lastSyncedAt = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => McpPeersTableCompanion.insert(
                id: id,
                label: label,
                endpoint: endpoint,
                serverPublicKeyB64: serverPublicKeyB64,
                publicKeyFingerprint: publicKeyFingerprint,
                devicePrivateKeyB64: devicePrivateKeyB64,
                lastSyncedAt: lastSyncedAt,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$McpPeersTableTable, McpPeersTableData>(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $McpPeersTableTable,
                    McpPeersTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$McpPeersTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $McpPeersTableTable,
      McpPeersTableData,
      $$McpPeersTableTableFilterComposer,
      $$McpPeersTableTableOrderingComposer,
      $$McpPeersTableTableAnnotationComposer,
      $$McpPeersTableTableCreateCompanionBuilder,
      $$McpPeersTableTableUpdateCompanionBuilder,
      (
        McpPeersTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $McpPeersTableTable,
          McpPeersTableData
        >,
      ),
      McpPeersTableData,
      PrefetchHooks Function()
    >;
typedef $$AutomationsTableTableCreateCompanionBuilder =
    AutomationsTableCompanion Function({
      required String id,
      required String title,
      required String kind,
      Value<bool> enabled,
      Value<int?> intervalMinutes,
      required DateTime nextRunAt,
      Value<String?> targetNodeId,
      Value<String?> targetEndpointId,
      required String commandOrPrompt,
      Value<String> notifyCondition,
      Value<DateTime?> lastRunAt,
      Value<String?> lastStatus,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$AutomationsTableTableUpdateCompanionBuilder =
    AutomationsTableCompanion Function({
      Value<String> id,
      Value<String> title,
      Value<String> kind,
      Value<bool> enabled,
      Value<int?> intervalMinutes,
      Value<DateTime> nextRunAt,
      Value<String?> targetNodeId,
      Value<String?> targetEndpointId,
      Value<String> commandOrPrompt,
      Value<String> notifyCondition,
      Value<DateTime?> lastRunAt,
      Value<String?> lastStatus,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$AutomationsTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $AutomationsTableTable> {
  $$AutomationsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get intervalMinutes => $composableBuilder(
    column: $table.intervalMinutes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get nextRunAt => $composableBuilder(
    column: $table.nextRunAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetNodeId => $composableBuilder(
    column: $table.targetNodeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetEndpointId => $composableBuilder(
    column: $table.targetEndpointId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get commandOrPrompt => $composableBuilder(
    column: $table.commandOrPrompt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get notifyCondition => $composableBuilder(
    column: $table.notifyCondition,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastRunAt => $composableBuilder(
    column: $table.lastRunAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastStatus => $composableBuilder(
    column: $table.lastStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AutomationsTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $AutomationsTableTable> {
  $$AutomationsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get intervalMinutes => $composableBuilder(
    column: $table.intervalMinutes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get nextRunAt => $composableBuilder(
    column: $table.nextRunAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetNodeId => $composableBuilder(
    column: $table.targetNodeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetEndpointId => $composableBuilder(
    column: $table.targetEndpointId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get commandOrPrompt => $composableBuilder(
    column: $table.commandOrPrompt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get notifyCondition => $composableBuilder(
    column: $table.notifyCondition,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastRunAt => $composableBuilder(
    column: $table.lastRunAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastStatus => $composableBuilder(
    column: $table.lastStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AutomationsTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $AutomationsTableTable> {
  $$AutomationsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<int> get intervalMinutes => $composableBuilder(
    column: $table.intervalMinutes,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get nextRunAt =>
      $composableBuilder(column: $table.nextRunAt, builder: (column) => column);

  GeneratedColumn<String> get targetNodeId => $composableBuilder(
    column: $table.targetNodeId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetEndpointId => $composableBuilder(
    column: $table.targetEndpointId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get commandOrPrompt => $composableBuilder(
    column: $table.commandOrPrompt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get notifyCondition => $composableBuilder(
    column: $table.notifyCondition,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastRunAt =>
      $composableBuilder(column: $table.lastRunAt, builder: (column) => column);

  GeneratedColumn<String> get lastStatus => $composableBuilder(
    column: $table.lastStatus,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$AutomationsTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $AutomationsTableTable,
          AutomationsTableData,
          $$AutomationsTableTableFilterComposer,
          $$AutomationsTableTableOrderingComposer,
          $$AutomationsTableTableAnnotationComposer,
          $$AutomationsTableTableCreateCompanionBuilder,
          $$AutomationsTableTableUpdateCompanionBuilder,
          (
            AutomationsTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $AutomationsTableTable,
              AutomationsTableData
            >,
          ),
          AutomationsTableData,
          PrefetchHooks Function()
        > {
  $$AutomationsTableTableTableManager(
    _$NoklyrDatabase db,
    $AutomationsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AutomationsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AutomationsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AutomationsTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<int?> intervalMinutes = const Value.absent(),
                Value<DateTime> nextRunAt = const Value.absent(),
                Value<String?> targetNodeId = const Value.absent(),
                Value<String?> targetEndpointId = const Value.absent(),
                Value<String> commandOrPrompt = const Value.absent(),
                Value<String> notifyCondition = const Value.absent(),
                Value<DateTime?> lastRunAt = const Value.absent(),
                Value<String?> lastStatus = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AutomationsTableCompanion(
                id: id,
                title: title,
                kind: kind,
                enabled: enabled,
                intervalMinutes: intervalMinutes,
                nextRunAt: nextRunAt,
                targetNodeId: targetNodeId,
                targetEndpointId: targetEndpointId,
                commandOrPrompt: commandOrPrompt,
                notifyCondition: notifyCondition,
                lastRunAt: lastRunAt,
                lastStatus: lastStatus,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String title,
                required String kind,
                Value<bool> enabled = const Value.absent(),
                Value<int?> intervalMinutes = const Value.absent(),
                required DateTime nextRunAt,
                Value<String?> targetNodeId = const Value.absent(),
                Value<String?> targetEndpointId = const Value.absent(),
                required String commandOrPrompt,
                Value<String> notifyCondition = const Value.absent(),
                Value<DateTime?> lastRunAt = const Value.absent(),
                Value<String?> lastStatus = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => AutomationsTableCompanion.insert(
                id: id,
                title: title,
                kind: kind,
                enabled: enabled,
                intervalMinutes: intervalMinutes,
                nextRunAt: nextRunAt,
                targetNodeId: targetNodeId,
                targetEndpointId: targetEndpointId,
                commandOrPrompt: commandOrPrompt,
                notifyCondition: notifyCondition,
                lastRunAt: lastRunAt,
                lastStatus: lastStatus,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AutomationsTableTable, AutomationsTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $AutomationsTableTable,
                    AutomationsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AutomationsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $AutomationsTableTable,
      AutomationsTableData,
      $$AutomationsTableTableFilterComposer,
      $$AutomationsTableTableOrderingComposer,
      $$AutomationsTableTableAnnotationComposer,
      $$AutomationsTableTableCreateCompanionBuilder,
      $$AutomationsTableTableUpdateCompanionBuilder,
      (
        AutomationsTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $AutomationsTableTable,
          AutomationsTableData
        >,
      ),
      AutomationsTableData,
      PrefetchHooks Function()
    >;
typedef $$ProjectsTableTableCreateCompanionBuilder =
    ProjectsTableCompanion Function({
      required String id,
      required String name,
      Value<String?> description,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$ProjectsTableTableUpdateCompanionBuilder =
    ProjectsTableCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String?> description,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$ProjectsTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $ProjectsTableTable> {
  $$ProjectsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ProjectsTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $ProjectsTableTable> {
  $$ProjectsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ProjectsTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $ProjectsTableTable> {
  $$ProjectsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$ProjectsTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $ProjectsTableTable,
          ProjectsTableData,
          $$ProjectsTableTableFilterComposer,
          $$ProjectsTableTableOrderingComposer,
          $$ProjectsTableTableAnnotationComposer,
          $$ProjectsTableTableCreateCompanionBuilder,
          $$ProjectsTableTableUpdateCompanionBuilder,
          (
            ProjectsTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $ProjectsTableTable,
              ProjectsTableData
            >,
          ),
          ProjectsTableData,
          PrefetchHooks Function()
        > {
  $$ProjectsTableTableTableManager(
    _$NoklyrDatabase db,
    $ProjectsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProjectsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProjectsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProjectsTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> description = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProjectsTableCompanion(
                id: id,
                name: name,
                description: description,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                Value<String?> description = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => ProjectsTableCompanion.insert(
                id: id,
                name: name,
                description: description,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProjectsTableTable, ProjectsTableData>(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $ProjectsTableTable,
                    ProjectsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ProjectsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $ProjectsTableTable,
      ProjectsTableData,
      $$ProjectsTableTableFilterComposer,
      $$ProjectsTableTableOrderingComposer,
      $$ProjectsTableTableAnnotationComposer,
      $$ProjectsTableTableCreateCompanionBuilder,
      $$ProjectsTableTableUpdateCompanionBuilder,
      (
        ProjectsTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $ProjectsTableTable,
          ProjectsTableData
        >,
      ),
      ProjectsTableData,
      PrefetchHooks Function()
    >;
typedef $$DashboardPanelsTableTableCreateCompanionBuilder =
    DashboardPanelsTableCompanion Function({
      required String id,
      Value<String?> projectId,
      required String title,
      Value<String?> subtitle,
      required String kind,
      required String payloadJson,
      Value<String?> dataSourceJson,
      required DateTime updatedAt,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$DashboardPanelsTableTableUpdateCompanionBuilder =
    DashboardPanelsTableCompanion Function({
      Value<String> id,
      Value<String?> projectId,
      Value<String> title,
      Value<String?> subtitle,
      Value<String> kind,
      Value<String> payloadJson,
      Value<String?> dataSourceJson,
      Value<DateTime> updatedAt,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$DashboardPanelsTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $DashboardPanelsTableTable> {
  $$DashboardPanelsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get projectId => $composableBuilder(
    column: $table.projectId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subtitle => $composableBuilder(
    column: $table.subtitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get dataSourceJson => $composableBuilder(
    column: $table.dataSourceJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DashboardPanelsTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $DashboardPanelsTableTable> {
  $$DashboardPanelsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get projectId => $composableBuilder(
    column: $table.projectId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subtitle => $composableBuilder(
    column: $table.subtitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get dataSourceJson => $composableBuilder(
    column: $table.dataSourceJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DashboardPanelsTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $DashboardPanelsTableTable> {
  $$DashboardPanelsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get projectId =>
      $composableBuilder(column: $table.projectId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get subtitle =>
      $composableBuilder(column: $table.subtitle, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
    column: $table.payloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get dataSourceJson => $composableBuilder(
    column: $table.dataSourceJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$DashboardPanelsTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $DashboardPanelsTableTable,
          DashboardPanelsTableData,
          $$DashboardPanelsTableTableFilterComposer,
          $$DashboardPanelsTableTableOrderingComposer,
          $$DashboardPanelsTableTableAnnotationComposer,
          $$DashboardPanelsTableTableCreateCompanionBuilder,
          $$DashboardPanelsTableTableUpdateCompanionBuilder,
          (
            DashboardPanelsTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $DashboardPanelsTableTable,
              DashboardPanelsTableData
            >,
          ),
          DashboardPanelsTableData,
          PrefetchHooks Function()
        > {
  $$DashboardPanelsTableTableTableManager(
    _$NoklyrDatabase db,
    $DashboardPanelsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DashboardPanelsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DashboardPanelsTableTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$DashboardPanelsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String?> projectId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> subtitle = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> payloadJson = const Value.absent(),
                Value<String?> dataSourceJson = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DashboardPanelsTableCompanion(
                id: id,
                projectId: projectId,
                title: title,
                subtitle: subtitle,
                kind: kind,
                payloadJson: payloadJson,
                dataSourceJson: dataSourceJson,
                updatedAt: updatedAt,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String?> projectId = const Value.absent(),
                required String title,
                Value<String?> subtitle = const Value.absent(),
                required String kind,
                required String payloadJson,
                Value<String?> dataSourceJson = const Value.absent(),
                required DateTime updatedAt,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => DashboardPanelsTableCompanion.insert(
                id: id,
                projectId: projectId,
                title: title,
                subtitle: subtitle,
                kind: kind,
                payloadJson: payloadJson,
                dataSourceJson: dataSourceJson,
                updatedAt: updatedAt,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $DashboardPanelsTableTable,
                    DashboardPanelsTableData
                  >(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $DashboardPanelsTableTable,
                    DashboardPanelsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DashboardPanelsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $DashboardPanelsTableTable,
      DashboardPanelsTableData,
      $$DashboardPanelsTableTableFilterComposer,
      $$DashboardPanelsTableTableOrderingComposer,
      $$DashboardPanelsTableTableAnnotationComposer,
      $$DashboardPanelsTableTableCreateCompanionBuilder,
      $$DashboardPanelsTableTableUpdateCompanionBuilder,
      (
        DashboardPanelsTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $DashboardPanelsTableTable,
          DashboardPanelsTableData
        >,
      ),
      DashboardPanelsTableData,
      PrefetchHooks Function()
    >;
typedef $$ApiConnectorsTableTableCreateCompanionBuilder =
    ApiConnectorsTableCompanion Function({
      required String id,
      required String label,
      required String preset,
      required String baseUrl,
      required String secretToken,
      Value<String> defaultPolicy,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$ApiConnectorsTableTableUpdateCompanionBuilder =
    ApiConnectorsTableCompanion Function({
      Value<String> id,
      Value<String> label,
      Value<String> preset,
      Value<String> baseUrl,
      Value<String> secretToken,
      Value<String> defaultPolicy,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$ApiConnectorsTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $ApiConnectorsTableTable> {
  $$ApiConnectorsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get preset => $composableBuilder(
    column: $table.preset,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get baseUrl => $composableBuilder(
    column: $table.baseUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get secretToken => $composableBuilder(
    column: $table.secretToken,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get defaultPolicy => $composableBuilder(
    column: $table.defaultPolicy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ApiConnectorsTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $ApiConnectorsTableTable> {
  $$ApiConnectorsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get preset => $composableBuilder(
    column: $table.preset,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get baseUrl => $composableBuilder(
    column: $table.baseUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get secretToken => $composableBuilder(
    column: $table.secretToken,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get defaultPolicy => $composableBuilder(
    column: $table.defaultPolicy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ApiConnectorsTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $ApiConnectorsTableTable> {
  $$ApiConnectorsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<String> get preset =>
      $composableBuilder(column: $table.preset, builder: (column) => column);

  GeneratedColumn<String> get baseUrl =>
      $composableBuilder(column: $table.baseUrl, builder: (column) => column);

  GeneratedColumn<String> get secretToken => $composableBuilder(
    column: $table.secretToken,
    builder: (column) => column,
  );

  GeneratedColumn<String> get defaultPolicy => $composableBuilder(
    column: $table.defaultPolicy,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$ApiConnectorsTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $ApiConnectorsTableTable,
          ApiConnectorsTableData,
          $$ApiConnectorsTableTableFilterComposer,
          $$ApiConnectorsTableTableOrderingComposer,
          $$ApiConnectorsTableTableAnnotationComposer,
          $$ApiConnectorsTableTableCreateCompanionBuilder,
          $$ApiConnectorsTableTableUpdateCompanionBuilder,
          (
            ApiConnectorsTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $ApiConnectorsTableTable,
              ApiConnectorsTableData
            >,
          ),
          ApiConnectorsTableData,
          PrefetchHooks Function()
        > {
  $$ApiConnectorsTableTableTableManager(
    _$NoklyrDatabase db,
    $ApiConnectorsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ApiConnectorsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ApiConnectorsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ApiConnectorsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<String> preset = const Value.absent(),
                Value<String> baseUrl = const Value.absent(),
                Value<String> secretToken = const Value.absent(),
                Value<String> defaultPolicy = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ApiConnectorsTableCompanion(
                id: id,
                label: label,
                preset: preset,
                baseUrl: baseUrl,
                secretToken: secretToken,
                defaultPolicy: defaultPolicy,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String label,
                required String preset,
                required String baseUrl,
                required String secretToken,
                Value<String> defaultPolicy = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => ApiConnectorsTableCompanion.insert(
                id: id,
                label: label,
                preset: preset,
                baseUrl: baseUrl,
                secretToken: secretToken,
                defaultPolicy: defaultPolicy,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ApiConnectorsTableTable, ApiConnectorsTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $ApiConnectorsTableTable,
                    ApiConnectorsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ApiConnectorsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $ApiConnectorsTableTable,
      ApiConnectorsTableData,
      $$ApiConnectorsTableTableFilterComposer,
      $$ApiConnectorsTableTableOrderingComposer,
      $$ApiConnectorsTableTableAnnotationComposer,
      $$ApiConnectorsTableTableCreateCompanionBuilder,
      $$ApiConnectorsTableTableUpdateCompanionBuilder,
      (
        ApiConnectorsTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $ApiConnectorsTableTable,
          ApiConnectorsTableData
        >,
      ),
      ApiConnectorsTableData,
      PrefetchHooks Function()
    >;
typedef $$DynamicToolsTableTableCreateCompanionBuilder =
    DynamicToolsTableCompanion Function({
      required String id,
      required String name,
      required String description,
      Value<String> runtime,
      Value<String?> nodeId,
      required String script,
      Value<String> inputSchemaJson,
      Value<String> policy,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$DynamicToolsTableTableUpdateCompanionBuilder =
    DynamicToolsTableCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<String> description,
      Value<String> runtime,
      Value<String?> nodeId,
      Value<String> script,
      Value<String> inputSchemaJson,
      Value<String> policy,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$DynamicToolsTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $DynamicToolsTableTable> {
  $$DynamicToolsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get runtime => $composableBuilder(
    column: $table.runtime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nodeId => $composableBuilder(
    column: $table.nodeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get script => $composableBuilder(
    column: $table.script,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get inputSchemaJson => $composableBuilder(
    column: $table.inputSchemaJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get policy => $composableBuilder(
    column: $table.policy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DynamicToolsTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $DynamicToolsTableTable> {
  $$DynamicToolsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get runtime => $composableBuilder(
    column: $table.runtime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nodeId => $composableBuilder(
    column: $table.nodeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get script => $composableBuilder(
    column: $table.script,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get inputSchemaJson => $composableBuilder(
    column: $table.inputSchemaJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get policy => $composableBuilder(
    column: $table.policy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DynamicToolsTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $DynamicToolsTableTable> {
  $$DynamicToolsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get runtime =>
      $composableBuilder(column: $table.runtime, builder: (column) => column);

  GeneratedColumn<String> get nodeId =>
      $composableBuilder(column: $table.nodeId, builder: (column) => column);

  GeneratedColumn<String> get script =>
      $composableBuilder(column: $table.script, builder: (column) => column);

  GeneratedColumn<String> get inputSchemaJson => $composableBuilder(
    column: $table.inputSchemaJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get policy =>
      $composableBuilder(column: $table.policy, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$DynamicToolsTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $DynamicToolsTableTable,
          DynamicToolsTableData,
          $$DynamicToolsTableTableFilterComposer,
          $$DynamicToolsTableTableOrderingComposer,
          $$DynamicToolsTableTableAnnotationComposer,
          $$DynamicToolsTableTableCreateCompanionBuilder,
          $$DynamicToolsTableTableUpdateCompanionBuilder,
          (
            DynamicToolsTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $DynamicToolsTableTable,
              DynamicToolsTableData
            >,
          ),
          DynamicToolsTableData,
          PrefetchHooks Function()
        > {
  $$DynamicToolsTableTableTableManager(
    _$NoklyrDatabase db,
    $DynamicToolsTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DynamicToolsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DynamicToolsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DynamicToolsTableTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String> runtime = const Value.absent(),
                Value<String?> nodeId = const Value.absent(),
                Value<String> script = const Value.absent(),
                Value<String> inputSchemaJson = const Value.absent(),
                Value<String> policy = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DynamicToolsTableCompanion(
                id: id,
                name: name,
                description: description,
                runtime: runtime,
                nodeId: nodeId,
                script: script,
                inputSchemaJson: inputSchemaJson,
                policy: policy,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required String description,
                Value<String> runtime = const Value.absent(),
                Value<String?> nodeId = const Value.absent(),
                required String script,
                Value<String> inputSchemaJson = const Value.absent(),
                Value<String> policy = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => DynamicToolsTableCompanion.insert(
                id: id,
                name: name,
                description: description,
                runtime: runtime,
                nodeId: nodeId,
                script: script,
                inputSchemaJson: inputSchemaJson,
                policy: policy,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DynamicToolsTableTable, DynamicToolsTableData>(
                    table,
                  ),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $DynamicToolsTableTable,
                    DynamicToolsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DynamicToolsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $DynamicToolsTableTable,
      DynamicToolsTableData,
      $$DynamicToolsTableTableFilterComposer,
      $$DynamicToolsTableTableOrderingComposer,
      $$DynamicToolsTableTableAnnotationComposer,
      $$DynamicToolsTableTableCreateCompanionBuilder,
      $$DynamicToolsTableTableUpdateCompanionBuilder,
      (
        DynamicToolsTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $DynamicToolsTableTable,
          DynamicToolsTableData
        >,
      ),
      DynamicToolsTableData,
      PrefetchHooks Function()
    >;
typedef $$MapPinsTableTableCreateCompanionBuilder =
    MapPinsTableCompanion Function({
      required String id,
      required String label,
      required double lat,
      required double lng,
      Value<String?> note,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$MapPinsTableTableUpdateCompanionBuilder =
    MapPinsTableCompanion Function({
      Value<String> id,
      Value<String> label,
      Value<double> lat,
      Value<double> lng,
      Value<String?> note,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$MapPinsTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $MapPinsTableTable> {
  $$MapPinsTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get lat => $composableBuilder(
    column: $table.lat,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get lng => $composableBuilder(
    column: $table.lng,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MapPinsTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $MapPinsTableTable> {
  $$MapPinsTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get label => $composableBuilder(
    column: $table.label,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get lat => $composableBuilder(
    column: $table.lat,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get lng => $composableBuilder(
    column: $table.lng,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get note => $composableBuilder(
    column: $table.note,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MapPinsTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $MapPinsTableTable> {
  $$MapPinsTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get label =>
      $composableBuilder(column: $table.label, builder: (column) => column);

  GeneratedColumn<double> get lat =>
      $composableBuilder(column: $table.lat, builder: (column) => column);

  GeneratedColumn<double> get lng =>
      $composableBuilder(column: $table.lng, builder: (column) => column);

  GeneratedColumn<String> get note =>
      $composableBuilder(column: $table.note, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$MapPinsTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $MapPinsTableTable,
          MapPinsTableData,
          $$MapPinsTableTableFilterComposer,
          $$MapPinsTableTableOrderingComposer,
          $$MapPinsTableTableAnnotationComposer,
          $$MapPinsTableTableCreateCompanionBuilder,
          $$MapPinsTableTableUpdateCompanionBuilder,
          (
            MapPinsTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $MapPinsTableTable,
              MapPinsTableData
            >,
          ),
          MapPinsTableData,
          PrefetchHooks Function()
        > {
  $$MapPinsTableTableTableManager(_$NoklyrDatabase db, $MapPinsTableTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MapPinsTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MapPinsTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MapPinsTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> label = const Value.absent(),
                Value<double> lat = const Value.absent(),
                Value<double> lng = const Value.absent(),
                Value<String?> note = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MapPinsTableCompanion(
                id: id,
                label: label,
                lat: lat,
                lng: lng,
                note: note,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String label,
                required double lat,
                required double lng,
                Value<String?> note = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => MapPinsTableCompanion.insert(
                id: id,
                label: label,
                lat: lat,
                lng: lng,
                note: note,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MapPinsTableTable, MapPinsTableData>(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $MapPinsTableTable,
                    MapPinsTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MapPinsTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $MapPinsTableTable,
      MapPinsTableData,
      $$MapPinsTableTableFilterComposer,
      $$MapPinsTableTableOrderingComposer,
      $$MapPinsTableTableAnnotationComposer,
      $$MapPinsTableTableCreateCompanionBuilder,
      $$MapPinsTableTableUpdateCompanionBuilder,
      (
        MapPinsTableData,
        BaseReferences<_$NoklyrDatabase, $MapPinsTableTable, MapPinsTableData>,
      ),
      MapPinsTableData,
      PrefetchHooks Function()
    >;
typedef $$MiniGamesTableTableCreateCompanionBuilder =
    MiniGamesTableCompanion Function({
      required String id,
      required String title,
      required String description,
      Value<String> category,
      required String htmlCode,
      Value<int> highScore,
      Value<String> stateJson,
      Value<String> createdBy,
      required DateTime updatedAt,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$MiniGamesTableTableUpdateCompanionBuilder =
    MiniGamesTableCompanion Function({
      Value<String> id,
      Value<String> title,
      Value<String> description,
      Value<String> category,
      Value<String> htmlCode,
      Value<int> highScore,
      Value<String> stateJson,
      Value<String> createdBy,
      Value<DateTime> updatedAt,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$MiniGamesTableTableFilterComposer
    extends Composer<_$NoklyrDatabase, $MiniGamesTableTable> {
  $$MiniGamesTableTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get htmlCode => $composableBuilder(
    column: $table.htmlCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get highScore => $composableBuilder(
    column: $table.highScore,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get stateJson => $composableBuilder(
    column: $table.stateJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MiniGamesTableTableOrderingComposer
    extends Composer<_$NoklyrDatabase, $MiniGamesTableTable> {
  $$MiniGamesTableTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get category => $composableBuilder(
    column: $table.category,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get htmlCode => $composableBuilder(
    column: $table.htmlCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get highScore => $composableBuilder(
    column: $table.highScore,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stateJson => $composableBuilder(
    column: $table.stateJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get createdBy => $composableBuilder(
    column: $table.createdBy,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MiniGamesTableTableAnnotationComposer
    extends Composer<_$NoklyrDatabase, $MiniGamesTableTable> {
  $$MiniGamesTableTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get description => $composableBuilder(
    column: $table.description,
    builder: (column) => column,
  );

  GeneratedColumn<String> get category =>
      $composableBuilder(column: $table.category, builder: (column) => column);

  GeneratedColumn<String> get htmlCode =>
      $composableBuilder(column: $table.htmlCode, builder: (column) => column);

  GeneratedColumn<int> get highScore =>
      $composableBuilder(column: $table.highScore, builder: (column) => column);

  GeneratedColumn<String> get stateJson =>
      $composableBuilder(column: $table.stateJson, builder: (column) => column);

  GeneratedColumn<String> get createdBy =>
      $composableBuilder(column: $table.createdBy, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$MiniGamesTableTableTableManager
    extends
        RootTableManager<
          _$NoklyrDatabase,
          $MiniGamesTableTable,
          MiniGamesTableData,
          $$MiniGamesTableTableFilterComposer,
          $$MiniGamesTableTableOrderingComposer,
          $$MiniGamesTableTableAnnotationComposer,
          $$MiniGamesTableTableCreateCompanionBuilder,
          $$MiniGamesTableTableUpdateCompanionBuilder,
          (
            MiniGamesTableData,
            BaseReferences<
              _$NoklyrDatabase,
              $MiniGamesTableTable,
              MiniGamesTableData
            >,
          ),
          MiniGamesTableData,
          PrefetchHooks Function()
        > {
  $$MiniGamesTableTableTableManager(
    _$NoklyrDatabase db,
    $MiniGamesTableTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MiniGamesTableTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MiniGamesTableTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MiniGamesTableTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> description = const Value.absent(),
                Value<String> category = const Value.absent(),
                Value<String> htmlCode = const Value.absent(),
                Value<int> highScore = const Value.absent(),
                Value<String> stateJson = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MiniGamesTableCompanion(
                id: id,
                title: title,
                description: description,
                category: category,
                htmlCode: htmlCode,
                highScore: highScore,
                stateJson: stateJson,
                createdBy: createdBy,
                updatedAt: updatedAt,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String title,
                required String description,
                Value<String> category = const Value.absent(),
                required String htmlCode,
                Value<int> highScore = const Value.absent(),
                Value<String> stateJson = const Value.absent(),
                Value<String> createdBy = const Value.absent(),
                required DateTime updatedAt,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => MiniGamesTableCompanion.insert(
                id: id,
                title: title,
                description: description,
                category: category,
                htmlCode: htmlCode,
                highScore: highScore,
                stateJson: stateJson,
                createdBy: createdBy,
                updatedAt: updatedAt,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MiniGamesTableTable, MiniGamesTableData>(table),
                  BaseReferences<
                    _$NoklyrDatabase,
                    $MiniGamesTableTable,
                    MiniGamesTableData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MiniGamesTableTableProcessedTableManager =
    ProcessedTableManager<
      _$NoklyrDatabase,
      $MiniGamesTableTable,
      MiniGamesTableData,
      $$MiniGamesTableTableFilterComposer,
      $$MiniGamesTableTableOrderingComposer,
      $$MiniGamesTableTableAnnotationComposer,
      $$MiniGamesTableTableCreateCompanionBuilder,
      $$MiniGamesTableTableUpdateCompanionBuilder,
      (
        MiniGamesTableData,
        BaseReferences<
          _$NoklyrDatabase,
          $MiniGamesTableTable,
          MiniGamesTableData
        >,
      ),
      MiniGamesTableData,
      PrefetchHooks Function()
    >;

class $NoklyrDatabaseManager {
  final _$NoklyrDatabase _db;
  $NoklyrDatabaseManager(this._db);
  $$SshNodesTableTableTableManager get sshNodesTable =>
      $$SshNodesTableTableTableManager(_db, _db.sshNodesTable);
  $$SshKeysTableTableTableManager get sshKeysTable =>
      $$SshKeysTableTableTableManager(_db, _db.sshKeysTable);
  $$SshSnippetsTableTableTableManager get sshSnippetsTable =>
      $$SshSnippetsTableTableTableManager(_db, _db.sshSnippetsTable);
  $$S3ProfilesTableTableTableManager get s3ProfilesTable =>
      $$S3ProfilesTableTableTableManager(_db, _db.s3ProfilesTable);
  $$AgentEndpointsTableTableTableManager get agentEndpointsTable =>
      $$AgentEndpointsTableTableTableManager(_db, _db.agentEndpointsTable);
  $$AgentConversationsTableTableTableManager get agentConversationsTable =>
      $$AgentConversationsTableTableTableManager(
        _db,
        _db.agentConversationsTable,
      );
  $$AgentMessagesTableTableTableManager get agentMessagesTable =>
      $$AgentMessagesTableTableTableManager(_db, _db.agentMessagesTable);
  $$ExternalMcpServersTableTableTableManager get externalMcpServersTable =>
      $$ExternalMcpServersTableTableTableManager(
        _db,
        _db.externalMcpServersTable,
      );
  $$AgentMemoryTableTableTableManager get agentMemoryTable =>
      $$AgentMemoryTableTableTableManager(_db, _db.agentMemoryTable);
  $$McpPeersTableTableTableManager get mcpPeersTable =>
      $$McpPeersTableTableTableManager(_db, _db.mcpPeersTable);
  $$AutomationsTableTableTableManager get automationsTable =>
      $$AutomationsTableTableTableManager(_db, _db.automationsTable);
  $$ProjectsTableTableTableManager get projectsTable =>
      $$ProjectsTableTableTableManager(_db, _db.projectsTable);
  $$DashboardPanelsTableTableTableManager get dashboardPanelsTable =>
      $$DashboardPanelsTableTableTableManager(_db, _db.dashboardPanelsTable);
  $$ApiConnectorsTableTableTableManager get apiConnectorsTable =>
      $$ApiConnectorsTableTableTableManager(_db, _db.apiConnectorsTable);
  $$DynamicToolsTableTableTableManager get dynamicToolsTable =>
      $$DynamicToolsTableTableTableManager(_db, _db.dynamicToolsTable);
  $$MapPinsTableTableTableManager get mapPinsTable =>
      $$MapPinsTableTableTableManager(_db, _db.mapPinsTable);
  $$MiniGamesTableTableTableManager get miniGamesTable =>
      $$MiniGamesTableTableTableManager(_db, _db.miniGamesTable);
}
