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
  final DateTime createdAt;
  const SshKeysTableData({
    required this.id,
    required this.label,
    required this.algorithm,
    required this.privateKeyPem,
    this.publicKeyOpenSsh,
    this.fingerprint,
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
          other.createdAt == this.createdAt);
}

class SshKeysTableCompanion extends UpdateCompanion<SshKeysTableData> {
  final Value<String> id;
  final Value<String> label;
  final Value<String> algorithm;
  final Value<String> privateKeyPem;
  final Value<String?> publicKeyOpenSsh;
  final Value<String?> fingerprint;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const SshKeysTableCompanion({
    this.id = const Value.absent(),
    this.label = const Value.absent(),
    this.algorithm = const Value.absent(),
    this.privateKeyPem = const Value.absent(),
    this.publicKeyOpenSsh = const Value.absent(),
    this.fingerprint = const Value.absent(),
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
  final DateTime createdAt;
  const AgentEndpointsTableData({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.kind,
    this.model,
    this.apiKey,
    this.systemPrompt,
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
    DateTime? createdAt,
  }) => AgentEndpointsTableData(
    id: id ?? this.id,
    label: label ?? this.label,
    baseUrl: baseUrl ?? this.baseUrl,
    kind: kind ?? this.kind,
    model: model.present ? model.value : this.model,
    apiKey: apiKey.present ? apiKey.value : this.apiKey,
    systemPrompt: systemPrompt.present ? systemPrompt.value : this.systemPrompt,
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
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    label,
    baseUrl,
    kind,
    model,
    apiKey,
    systemPrompt,
    createdAt,
  );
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
          ..write('createdAt: $createdAt, ')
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
    role,
    content,
    toolName,
    toolTarget,
    toolInput,
    toolOutput,
    approvalId,
    approvalStatus,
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
      role: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}role'],
      )!,
      content: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content'],
      )!,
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
  final String role;
  final String content;
  final String? toolName;
  final String? toolTarget;
  final String? toolInput;
  final String? toolOutput;
  final String? approvalId;
  final String? approvalStatus;
  final DateTime createdAt;
  const AgentMessagesTableData({
    required this.id,
    required this.endpointId,
    required this.role,
    required this.content,
    this.toolName,
    this.toolTarget,
    this.toolInput,
    this.toolOutput,
    this.approvalId,
    this.approvalStatus,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['endpoint_id'] = Variable<String>(endpointId);
    map['role'] = Variable<String>(role);
    map['content'] = Variable<String>(content);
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
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  AgentMessagesTableCompanion toCompanion(bool nullToAbsent) {
    return AgentMessagesTableCompanion(
      id: Value(id),
      endpointId: Value(endpointId),
      role: Value(role),
      content: Value(content),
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
      role: serializer.fromJson<String>(json['role']),
      content: serializer.fromJson<String>(json['content']),
      toolName: serializer.fromJson<String?>(json['toolName']),
      toolTarget: serializer.fromJson<String?>(json['toolTarget']),
      toolInput: serializer.fromJson<String?>(json['toolInput']),
      toolOutput: serializer.fromJson<String?>(json['toolOutput']),
      approvalId: serializer.fromJson<String?>(json['approvalId']),
      approvalStatus: serializer.fromJson<String?>(json['approvalStatus']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'endpointId': serializer.toJson<String>(endpointId),
      'role': serializer.toJson<String>(role),
      'content': serializer.toJson<String>(content),
      'toolName': serializer.toJson<String?>(toolName),
      'toolTarget': serializer.toJson<String?>(toolTarget),
      'toolInput': serializer.toJson<String?>(toolInput),
      'toolOutput': serializer.toJson<String?>(toolOutput),
      'approvalId': serializer.toJson<String?>(approvalId),
      'approvalStatus': serializer.toJson<String?>(approvalStatus),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  AgentMessagesTableData copyWith({
    String? id,
    String? endpointId,
    String? role,
    String? content,
    Value<String?> toolName = const Value.absent(),
    Value<String?> toolTarget = const Value.absent(),
    Value<String?> toolInput = const Value.absent(),
    Value<String?> toolOutput = const Value.absent(),
    Value<String?> approvalId = const Value.absent(),
    Value<String?> approvalStatus = const Value.absent(),
    DateTime? createdAt,
  }) => AgentMessagesTableData(
    id: id ?? this.id,
    endpointId: endpointId ?? this.endpointId,
    role: role ?? this.role,
    content: content ?? this.content,
    toolName: toolName.present ? toolName.value : this.toolName,
    toolTarget: toolTarget.present ? toolTarget.value : this.toolTarget,
    toolInput: toolInput.present ? toolInput.value : this.toolInput,
    toolOutput: toolOutput.present ? toolOutput.value : this.toolOutput,
    approvalId: approvalId.present ? approvalId.value : this.approvalId,
    approvalStatus: approvalStatus.present
        ? approvalStatus.value
        : this.approvalStatus,
    createdAt: createdAt ?? this.createdAt,
  );
  AgentMessagesTableData copyWithCompanion(AgentMessagesTableCompanion data) {
    return AgentMessagesTableData(
      id: data.id.present ? data.id.value : this.id,
      endpointId: data.endpointId.present
          ? data.endpointId.value
          : this.endpointId,
      role: data.role.present ? data.role.value : this.role,
      content: data.content.present ? data.content.value : this.content,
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
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AgentMessagesTableData(')
          ..write('id: $id, ')
          ..write('endpointId: $endpointId, ')
          ..write('role: $role, ')
          ..write('content: $content, ')
          ..write('toolName: $toolName, ')
          ..write('toolTarget: $toolTarget, ')
          ..write('toolInput: $toolInput, ')
          ..write('toolOutput: $toolOutput, ')
          ..write('approvalId: $approvalId, ')
          ..write('approvalStatus: $approvalStatus, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    endpointId,
    role,
    content,
    toolName,
    toolTarget,
    toolInput,
    toolOutput,
    approvalId,
    approvalStatus,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AgentMessagesTableData &&
          other.id == this.id &&
          other.endpointId == this.endpointId &&
          other.role == this.role &&
          other.content == this.content &&
          other.toolName == this.toolName &&
          other.toolTarget == this.toolTarget &&
          other.toolInput == this.toolInput &&
          other.toolOutput == this.toolOutput &&
          other.approvalId == this.approvalId &&
          other.approvalStatus == this.approvalStatus &&
          other.createdAt == this.createdAt);
}

class AgentMessagesTableCompanion
    extends UpdateCompanion<AgentMessagesTableData> {
  final Value<String> id;
  final Value<String> endpointId;
  final Value<String> role;
  final Value<String> content;
  final Value<String?> toolName;
  final Value<String?> toolTarget;
  final Value<String?> toolInput;
  final Value<String?> toolOutput;
  final Value<String?> approvalId;
  final Value<String?> approvalStatus;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const AgentMessagesTableCompanion({
    this.id = const Value.absent(),
    this.endpointId = const Value.absent(),
    this.role = const Value.absent(),
    this.content = const Value.absent(),
    this.toolName = const Value.absent(),
    this.toolTarget = const Value.absent(),
    this.toolInput = const Value.absent(),
    this.toolOutput = const Value.absent(),
    this.approvalId = const Value.absent(),
    this.approvalStatus = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AgentMessagesTableCompanion.insert({
    required String id,
    required String endpointId,
    required String role,
    required String content,
    this.toolName = const Value.absent(),
    this.toolTarget = const Value.absent(),
    this.toolInput = const Value.absent(),
    this.toolOutput = const Value.absent(),
    this.approvalId = const Value.absent(),
    this.approvalStatus = const Value.absent(),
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
    Expression<String>? role,
    Expression<String>? content,
    Expression<String>? toolName,
    Expression<String>? toolTarget,
    Expression<String>? toolInput,
    Expression<String>? toolOutput,
    Expression<String>? approvalId,
    Expression<String>? approvalStatus,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (endpointId != null) 'endpoint_id': endpointId,
      if (role != null) 'role': role,
      if (content != null) 'content': content,
      if (toolName != null) 'tool_name': toolName,
      if (toolTarget != null) 'tool_target': toolTarget,
      if (toolInput != null) 'tool_input': toolInput,
      if (toolOutput != null) 'tool_output': toolOutput,
      if (approvalId != null) 'approval_id': approvalId,
      if (approvalStatus != null) 'approval_status': approvalStatus,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AgentMessagesTableCompanion copyWith({
    Value<String>? id,
    Value<String>? endpointId,
    Value<String>? role,
    Value<String>? content,
    Value<String?>? toolName,
    Value<String?>? toolTarget,
    Value<String?>? toolInput,
    Value<String?>? toolOutput,
    Value<String?>? approvalId,
    Value<String?>? approvalStatus,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return AgentMessagesTableCompanion(
      id: id ?? this.id,
      endpointId: endpointId ?? this.endpointId,
      role: role ?? this.role,
      content: content ?? this.content,
      toolName: toolName ?? this.toolName,
      toolTarget: toolTarget ?? this.toolTarget,
      toolInput: toolInput ?? this.toolInput,
      toolOutput: toolOutput ?? this.toolOutput,
      approvalId: approvalId ?? this.approvalId,
      approvalStatus: approvalStatus ?? this.approvalStatus,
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
    if (role.present) {
      map['role'] = Variable<String>(role.value);
    }
    if (content.present) {
      map['content'] = Variable<String>(content.value);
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
          ..write('role: $role, ')
          ..write('content: $content, ')
          ..write('toolName: $toolName, ')
          ..write('toolTarget: $toolTarget, ')
          ..write('toolInput: $toolInput, ')
          ..write('toolOutput: $toolOutput, ')
          ..write('approvalId: $approvalId, ')
          ..write('approvalStatus: $approvalStatus, ')
          ..write('createdAt: $createdAt, ')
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
  late final $AgentMessagesTableTable agentMessagesTable =
      $AgentMessagesTableTable(this);
  late final $McpPeersTableTable mcpPeersTable = $McpPeersTableTable(this);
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
    agentMessagesTable,
    mcpPeersTable,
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
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SshKeysTableCompanion(
                id: id,
                label: label,
                algorithm: algorithm,
                privateKeyPem: privateKeyPem,
                publicKeyOpenSsh: publicKeyOpenSsh,
                fingerprint: fingerprint,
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
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => SshKeysTableCompanion.insert(
                id: id,
                label: label,
                algorithm: algorithm,
                privateKeyPem: privateKeyPem,
                publicKeyOpenSsh: publicKeyOpenSsh,
                fingerprint: fingerprint,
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
typedef $$AgentMessagesTableTableCreateCompanionBuilder =
    AgentMessagesTableCompanion Function({
      required String id,
      required String endpointId,
      required String role,
      required String content,
      Value<String?> toolName,
      Value<String?> toolTarget,
      Value<String?> toolInput,
      Value<String?> toolOutput,
      Value<String?> approvalId,
      Value<String?> approvalStatus,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$AgentMessagesTableTableUpdateCompanionBuilder =
    AgentMessagesTableCompanion Function({
      Value<String> id,
      Value<String> endpointId,
      Value<String> role,
      Value<String> content,
      Value<String?> toolName,
      Value<String?> toolTarget,
      Value<String?> toolInput,
      Value<String?> toolOutput,
      Value<String?> approvalId,
      Value<String?> approvalStatus,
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

  ColumnFilters<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get content => $composableBuilder(
    column: $table.content,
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

  ColumnOrderings<String> get role => $composableBuilder(
    column: $table.role,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get content => $composableBuilder(
    column: $table.content,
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

  GeneratedColumn<String> get role =>
      $composableBuilder(column: $table.role, builder: (column) => column);

  GeneratedColumn<String> get content =>
      $composableBuilder(column: $table.content, builder: (column) => column);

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
                Value<String> role = const Value.absent(),
                Value<String> content = const Value.absent(),
                Value<String?> toolName = const Value.absent(),
                Value<String?> toolTarget = const Value.absent(),
                Value<String?> toolInput = const Value.absent(),
                Value<String?> toolOutput = const Value.absent(),
                Value<String?> approvalId = const Value.absent(),
                Value<String?> approvalStatus = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AgentMessagesTableCompanion(
                id: id,
                endpointId: endpointId,
                role: role,
                content: content,
                toolName: toolName,
                toolTarget: toolTarget,
                toolInput: toolInput,
                toolOutput: toolOutput,
                approvalId: approvalId,
                approvalStatus: approvalStatus,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String endpointId,
                required String role,
                required String content,
                Value<String?> toolName = const Value.absent(),
                Value<String?> toolTarget = const Value.absent(),
                Value<String?> toolInput = const Value.absent(),
                Value<String?> toolOutput = const Value.absent(),
                Value<String?> approvalId = const Value.absent(),
                Value<String?> approvalStatus = const Value.absent(),
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => AgentMessagesTableCompanion.insert(
                id: id,
                endpointId: endpointId,
                role: role,
                content: content,
                toolName: toolName,
                toolTarget: toolTarget,
                toolInput: toolInput,
                toolOutput: toolOutput,
                approvalId: approvalId,
                approvalStatus: approvalStatus,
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
  $$AgentMessagesTableTableTableManager get agentMessagesTable =>
      $$AgentMessagesTableTableTableManager(_db, _db.agentMessagesTable);
  $$McpPeersTableTableTableManager get mcpPeersTable =>
      $$McpPeersTableTableTableManager(_db, _db.mcpPeersTable);
}
