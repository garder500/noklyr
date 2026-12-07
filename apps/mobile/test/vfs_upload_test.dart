import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/sftp_browser_service.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/vfs/mounts/nodes_vfs_mount.dart';
import 'package:noklyr/data/vfs/noklyr_vfs.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/workspace_store.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

class _MemorySftp implements SftpBackend {
  final Map<String, List<int>> files = <String, List<int>>{};
  final Set<String> dirs = <String>{'/'};

  @override
  Future<List<SftpEntry>> list(String path) async => const [];

  @override
  Future<SftpEntry> stat(String path) async {
    if (dirs.contains(path)) {
      return SftpEntry(name: path, path: path, isDirectory: true);
    }
    final bytes = files[path];
    if (bytes == null) {
      throw SftpStatusError(SftpStatusCode.noSuchFile, 'no such file');
    }
    return SftpEntry(
      name: path,
      path: path,
      isDirectory: false,
      sizeBytes: bytes.length,
    );
  }

  @override
  Future<void> mkdir(String path) async {
    dirs.add(path);
  }

  @override
  Future<void> removeFile(String path) async {
    files.remove(path);
  }

  @override
  Future<void> removeDirectory(String path) async {
    dirs.remove(path);
  }

  @override
  Future<void> rename(String from, String to) async {}

  @override
  Future<void> writeFile(String remotePath, List<int> bytes) async {
    files[remotePath] = List<int>.from(bytes);
  }

  @override
  Future<List<int>> readFile(String remotePath) async =>
      files[remotePath] ?? const <int>[];

  @override
  Future<void> close() async {}
}

class _FailingSshService extends SshService {
  const _FailingSshService();

  @override
  Future<SnippetExecutionResult> execOneShot(
    SshNode node,
    String command, {
    SshKeyRecord? key,
    String? trustFingerprint,
    SshNode? jumpNode,
    SshKeyRecord? jumpKey,
    String? jumpTrustFingerprint,
  }) =>
      throw StateError('exec ne doit pas être utilisé dans ces tests');
}

void main() {
  late NoklyrDatabase db;
  late NodesRepository repo;
  late _MemorySftp sftp;
  late Directory tempRoot;
  late WorkspaceStore workspace;
  late String nodeId;

  setUp(() async {
    db = NoklyrDatabase.memory();
    repo = NodesRepository(database: db);
    sftp = _MemorySftp();
    tempRoot = await Directory.systemTemp.createTemp('noklyr_upload_');
    workspace = WorkspaceStore(rootDir: tempRoot);
    final node = await repo.createNode(
      label: 'vps',
      host: '10.0.0.10',
      username: 'ops',
      authKind: SshAuthKind.password,
      password: 'pw',
    );
    nodeId = node.id;
  });

  tearDown(() async {
    await db.close();
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  NoklyrVfs vfs() => NoklyrVfs(
        workspace: workspace,
        nodesMount: NodesVfsMount(
          nodesRepository: repo,
          sshService: const _FailingSshService(),
          sftpBackend: sftp,
        ),
      );

  Future<void> setPolicy(ToolPolicy policy) async {
    final node = (await repo.listNodes()).firstWhere((n) => n.id == nodeId);
    await repo.updateNode(node.copyWith(mcpExecPolicy: policy));
  }

  test('refuse writeBytes en Mode Plan hors /plans/<slug>.md', () async {
    final vfsLocked = vfs();
    vfsLocked.setAccessLock(
      VfsAccessLock.readOnlyExcept(
        allowedWritePaths: const [],
        allowedWritePrefixes: const ['/plans/'],
      ),
    );

    await expectLater(
      () => vfsLocked.writeBytes('/nodes/vps/tmp/x.bin', const [1, 2, 3]),
      throwsA(
        isA<VfsException>()
            .having((e) => e.code, 'code', VfsErrorCode.policyBlocked),
      ),
    );
    expect(sftp.files, isEmpty);
  });

  test('refuse writeBytes quand la politique du montage est deny', () async {
    await setPolicy(ToolPolicy.deny);

    await expectLater(
      () => vfs().writeBytes('/nodes/vps/tmp/x.bin', const [1, 2, 3]),
      throwsA(
        isA<VfsException>()
            .having((e) => e.code, 'code', VfsErrorCode.policyBlocked),
      ),
    );
    expect(sftp.files, isEmpty);
  });

  test('écrit les octets via le mount quand la politique est auto', () async {
    await setPolicy(ToolPolicy.auto);
    final bytes = <int>[0, 159, 146, 150, 255];

    final entry = await vfs().writeBytes('/nodes/vps/tmp/photo.jpg', bytes);

    expect(sftp.files['/tmp/photo.jpg'], bytes);
    expect(entry.sizeBytes, bytes.length);
    expect(entry.path, '/nodes/vps/tmp/photo.jpg');
  });

  test('uploadFile lit par blocs et transfère le fichier binaire', () async {
    await setPolicy(ToolPolicy.auto);
    final local = File('${tempRoot.path}/payload.bin');
    final payload = List<int>.generate(150 * 1024, (i) => i % 251);
    await local.writeAsBytes(payload, flush: true);

    final written = await vfs().uploadFile(local.path, '/nodes/vps/tmp/payload.bin');

    expect(written, payload.length);
    expect(sftp.files['/tmp/payload.bin'], payload);
  });

  test('le workspace accepte le binaire (import local)', () async {
    final entry = await vfs().writeBytes('/dump.bin', [0, 1, 2, 255]);
    expect(entry.sizeBytes, 4);
  });

  test('le montage Companion reste texte seul (unsupported)', () async {
    // `/companion/...` n'expose pas d'écriture binaire : refus explicite,
    // jamais une écriture silencieuse tronquée.
    await expectLater(
      () => vfs().writeBytes('/companion/peer-x/dump.bin', [1, 2, 3]),
      throwsA(
        isA<VfsException>().having(
          (e) => e.code,
          'code',
          anyOf(VfsErrorCode.unsupported, VfsErrorCode.invalidPath),
        ),
      ),
    );
  });
}