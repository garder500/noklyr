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

abstract class _$NoklyrDatabase extends GeneratedDatabase {
  _$NoklyrDatabase(QueryExecutor e) : super(e);
  $NoklyrDatabaseManager get managers => $NoklyrDatabaseManager(this);
  late final $SshNodesTableTable sshNodesTable = $SshNodesTableTable(this);
  late final $SshKeysTableTable sshKeysTable = $SshKeysTableTable(this);
  late final $SshSnippetsTableTable sshSnippetsTable = $SshSnippetsTableTable(
    this,
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    sshNodesTable,
    sshKeysTable,
    sshSnippetsTable,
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

class $NoklyrDatabaseManager {
  final _$NoklyrDatabase _db;
  $NoklyrDatabaseManager(this._db);
  $$SshNodesTableTableTableManager get sshNodesTable =>
      $$SshNodesTableTableTableManager(_db, _db.sshNodesTable);
  $$SshKeysTableTableTableManager get sshKeysTable =>
      $$SshKeysTableTableTableManager(_db, _db.sshKeysTable);
  $$SshSnippetsTableTableTableManager get sshSnippetsTable =>
      $$SshSnippetsTableTableTableManager(_db, _db.sshSnippetsTable);
}
