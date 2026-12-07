import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/noklyr_database.dart';
import 'package:noklyr/data/services/sftp_browser_service.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/data/vfs/mounts/nodes_vfs_mount.dart';
import 'package:noklyr/data/vfs/vfs_models.dart';
import 'package:noklyr/data/vfs/vfs_path.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Backend SFTP en mémoire : aucun réseau, aucun serveur SSH.
class _MemorySftp implements SftpBackend, SftpLimitedReader {
  final Map<String, List<int>> files = <String, List<int>>{};
  final Set<String> dirs = <String>{'/'};
  final List<String> removedDirs = <String>[];

  int listCalls = 0;
  bool failure = false;
  DateTime? modifiedAt;

  void _check() {
    if (failure) {
      throw SftpStatusError(SftpStatusCode.failure, 'subsystem unavailable');
    }
  }

  @override
  Future<List<SftpEntry>> list(String path) async {
    listCalls++;
    _check();
    final prefix = path == '/' ? '/' : '$path/';
    final out = <SftpEntry>[];
    for (final dir in dirs) {
      if (dir == path || !dir.startsWith(prefix)) continue;
      final rest = dir.substring(prefix.length);
      if (rest.isEmpty || rest.contains('/')) continue;
      out.add(
        SftpEntry(
          name: rest,
          path: dir,
          isDirectory: true,
          modifiedAt: modifiedAt,
        ),
      );
    }
    files.forEach((filePath, bytes) {
      if (!filePath.startsWith(prefix)) return;
      final rest = filePath.substring(prefix.length);
      if (rest.isEmpty || rest.contains('/')) return;
      out.add(
        SftpEntry(
          name: rest,
          path: filePath,
          isDirectory: false,
          sizeBytes: bytes.length,
          modifiedAt: modifiedAt,
        ),
      );
    });
    return out;
  }

  @override
  Future<SftpEntry> stat(String path) async {
    _check();
    if (dirs.contains(path)) {
      return SftpEntry(name: _leaf(path), path: path, isDirectory: true);
    }
    final bytes = files[path];
    if (bytes == null) {
      throw SftpStatusError(SftpStatusCode.noSuchFile, 'no such file: $path');
    }
    return SftpEntry(
      name: _leaf(path),
      path: path,
      isDirectory: false,
      sizeBytes: bytes.length,
    );
  }

  @override
  Future<void> mkdir(String path) async {
    _check();
    dirs.add(path);
  }

  @override
  Future<void> removeFile(String path) async {
    _check();
    files.remove(path);
  }

  @override
  Future<void> removeDirectory(String path) async {
    _check();
    removedDirs.add(path);
    dirs.remove(path);
  }

  @override
  Future<void> rename(String from, String to) async {}

  @override
  Future<void> writeFile(String remotePath, List<int> bytes) async {
    _check();
    files[remotePath] = List<int>.from(bytes);
  }

  @override
  Future<List<int>> readFile(String remotePath) async {
    _check();
    final bytes = files[remotePath];
    if (bytes == null) {
      throw SftpStatusError(SftpStatusCode.noSuchFile, 'no such file');
    }
    return List<int>.from(bytes);
  }

  @override
  Future<List<int>> readFileUpTo(
    String remotePath,
    int maxBytes, {
    int chunkSize = sftpTransferChunkSize,
  }) async {
    final bytes = await readFile(remotePath);
    final limit = maxBytes + 1;
    return bytes.length > limit ? bytes.sublist(0, limit) : bytes;
  }

  @override
  Future<void> close() async {}

  static String _leaf(String path) =>
      path == '/' ? '/' : path.substring(path.lastIndexOf('/') + 1);
}

class _FakeSshService extends SshService {
  const _FakeSshService(this.handler);

  final Future<SnippetExecutionResult> Function(String command) handler;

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
      handler(command);
}

SnippetExecutionResult _stdout(String command, String out) =>
    SnippetExecutionResult(
      command: command,
      stdout: out,
      stderr: '',
      exitCode: 0,
      durationMs: 1,
    );

void main() {
  late NoklyrDatabase db;
  late NodesRepository repo;
  late _MemorySftp sftp;
  late List<String> execCommands;

  setUp(() async {
    db = NoklyrDatabase.memory();
    repo = NodesRepository(database: db);
    sftp = _MemorySftp();
    execCommands = <String>[];
    await repo.createNode(
      label: 'vps',
      host: '10.0.0.10',
      username: 'ops',
      authKind: SshAuthKind.password,
      password: 'pw',
    );
  });

  tearDown(() => db.close());

  NodesVfsMount mount({
    int maxReadBytes = 524288,
    int maxSshListCalls = 15,
  }) =>
      NodesVfsMount(
        nodesRepository: repo,
        sshService: _FakeSshService((command) async {
          execCommands.add(command);
          return _stdout(command, 'sub/\nnotes.txt\n');
        }),
        sftpBackend: sftp,
        maxReadBytes: maxReadBytes,
        maxSshListCalls: maxSshListCalls,
      );

  test('list mappe taille, date et isDir depuis SFTP', () async {
    sftp.files['/etc/app.conf'] = utf8.encode('port=8080\n');
    sftp.dirs.add('/etc/sub');
    sftp.modifiedAt = DateTime.utc(2026, 1, 2, 3, 4, 5);

    final entries = await mount().list(VfsPath.parse('/nodes/vps/etc'));

    final file = entries.firstWhere((e) => e.name == 'app.conf');
    expect(file.isDir, isFalse);
    expect(file.sizeBytes, 10);
    expect(file.modifiedAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
    expect(file.path, '/nodes/vps/etc/app.conf');

    final dir = entries.firstWhere((e) => e.name == 'sub');
    expect(dir.isDir, isTrue);
    expect(execCommands, isEmpty, reason: 'aucun `ls` quand SFTP fonctionne');
  });

  test('read lit 200 Ko et refuse au-delà de maxReadBytes', () async {
    sftp.files['/var/big.log'] = List<int>.filled(200 * 1024, 65);

    final res = await mount(maxReadBytes: 300 * 1024).read(
      VfsPath.parse('/nodes/vps/var/big.log'),
      maxChars: 300 * 1024,
    );
    expect(utf8.encode(res.content).length, 200 * 1024);

    await expectLater(
      () => mount(maxReadBytes: 64 * 1024)
          .read(VfsPath.parse('/nodes/vps/var/big.log')),
      throwsA(
        isA<VfsException>()
            .having((e) => e.code, 'code', VfsErrorCode.fileTooLarge),
      ),
    );
  });

  test('writeBytes écrit exactement les octets fournis', () async {
    final bytes = <int>[0, 1, 2, 3, 254, 255, 0, 42];

    final entry = await mount()
        .writeBytes(VfsPath.parse('/nodes/vps/tmp/upload.bin'), bytes);

    expect(sftp.files['/tmp/upload.bin'], bytes);
    expect(entry.sizeBytes, bytes.length);
    expect(entry.isDir, isFalse);
    expect(execCommands, isEmpty, reason: 'plus de base64 shell');
  });

  test('repli exec quand le sous-système SFTP échoue, mémorisé', () async {
    sftp.failure = true;
    final nodesMount = mount();

    final first = await nodesMount.list(VfsPath.parse('/nodes/vps/etc'));
    expect(first.map((e) => e.name), containsAll(['sub', 'notes.txt']));
    expect(execCommands, hasLength(1));
    expect(execCommands.single, contains('ls -1pA'));

    final second = await nodesMount.list(VfsPath.parse('/nodes/vps/etc'));
    expect(second.map((e) => e.name), contains('notes.txt'));
    expect(sftp.listCalls, 1, reason: 'SFTP mémorisé indisponible');
    expect(execCommands, hasLength(2));
  });

  test('delete supprime un dossier vide via SFTP', () async {
    sftp.dirs.add('/tmp/vide');

    expect(await mount().delete(VfsPath.parse('/nodes/vps/tmp/vide')), isTrue);
    expect(sftp.removedDirs, ['/tmp/vide']);
    expect(sftp.dirs, isNot(contains('/tmp/vide')));
  });

  test('delete est idempotent sur un fichier absent', () async {
    expect(
      await mount().delete(VfsPath.parse('/nodes/vps/tmp/absent.bin')),
      isTrue,
    );
  });
}
