import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noklyr/data/services/sftp_browser_service.dart';

SftpEntry _entry(
  String path, {
  required bool isDirectory,
  int size = 0,
}) {
  final name = path == '/' ? '/' : path.substring(path.lastIndexOf('/') + 1);
  return SftpEntry(
    name: name,
    path: path,
    isDirectory: isDirectory,
    sizeBytes: size,
    modifiedAt: DateTime.utc(2024, 6, 1, 12, 30),
  );
}

/// Doublure en mémoire : aucun serveur SSH n'est démarré.
class _FakeSftpBackend implements SftpBackend {
  _FakeSftpBackend({
    Map<String, List<SftpEntry>>? directories,
    Map<String, List<int>>? files,
  })  : directories = directories ?? {},
        files = files ?? {};

  final Map<String, List<SftpEntry>> directories;
  final Map<String, List<int>> files;
  final List<String> calls = [];

  /// Erreur renvoyée par toutes les opérations quand elle est non nulle.
  Object? failure;

  bool closed = false;

  void _check() {
    final error = failure;
    if (error != null) throw error;
  }

  @override
  Future<List<SftpEntry>> list(String path) async {
    calls.add('list:$path');
    _check();
    final entries = directories[path];
    if (entries == null) {
      throw SftpStatusError(SftpStatusCode.noSuchFile, 'No such file');
    }
    return entries;
  }

  @override
  Future<SftpEntry> stat(String path) async {
    calls.add('stat:$path');
    _check();
    if (directories.containsKey(path)) {
      return _entry(path, isDirectory: true);
    }
    if (files.containsKey(path)) {
      return _entry(path, isDirectory: false, size: files[path]!.length);
    }
    throw SftpStatusError(SftpStatusCode.noSuchFile, 'No such file');
  }

  @override
  Future<void> mkdir(String path) async {
    calls.add('mkdir:$path');
    _check();
    directories[path] = [];
  }

  @override
  Future<void> removeFile(String path) async {
    calls.add('removeFile:$path');
    _check();
    files.remove(path);
  }

  @override
  Future<void> removeDirectory(String path) async {
    calls.add('removeDirectory:$path');
    _check();
    directories.remove(path);
  }

  @override
  Future<void> rename(String from, String to) async {
    calls.add('rename:$from->$to');
    _check();
    final entries = directories.remove(from);
    if (entries != null) directories[to] = entries;
    final bytes = files.remove(from);
    if (bytes != null) files[to] = bytes;
  }

  @override
  Future<void> writeFile(String remotePath, List<int> bytes) async {
    calls.add('write:$remotePath:${bytes.length}');
    _check();
    files[remotePath] = List.of(bytes);
  }

  @override
  Future<List<int>> readFile(String remotePath) async {
    calls.add('read:$remotePath');
    _check();
    final bytes = files[remotePath];
    if (bytes == null) {
      throw SftpStatusError(SftpStatusCode.noSuchFile, 'No such file');
    }
    return bytes;
  }

  @override
  Future<void> close() async {
    calls.add('close');
    closed = true;
  }
}

void main() {
  group('list', () {
    test('normalise le chemin et trie dossiers puis noms', () async {
      final backend = _FakeSftpBackend(
        directories: {
          '/home/user': [
            _entry('/home/user/b.txt', isDirectory: false, size: 12),
            _entry('/home/user/zdir', isDirectory: true),
            _entry('/home/user/a.txt', isDirectory: false, size: 3),
            _entry('/home/user/Adir', isDirectory: true),
            _entry('/home/user/.', isDirectory: true),
            _entry('/home/user/..', isDirectory: true),
          ],
        },
      );
      final service = SftpBrowserService(backend: backend);

      final entries = await service.list('/home//user/./');

      expect(
        entries.map((e) => e.name),
        ['Adir', 'zdir', 'a.txt', 'b.txt'],
      );
      expect(backend.calls, ['list:/home/user']);
    });
  });

  group('opérations', () {
    test('rename envoie les deux chemins normalisés', () async {
      final backend = _FakeSftpBackend();
      final service = SftpBrowserService(backend: backend);

      await service.rename('/data//old.txt', '/data/new.txt');

      expect(backend.calls, ['rename:/data/old.txt->/data/new.txt']);
    });

    test('mkdir normalise le chemin', () async {
      final backend = _FakeSftpBackend();
      final service = SftpBrowserService(backend: backend);

      await service.mkdir('/data/new dir/');

      expect(backend.calls, ['mkdir:/data/new dir']);
    });

    test('remove fichier ne fait qu’un removeFile', () async {
      final backend = _FakeSftpBackend(
        files: {'/data/a.txt': [1, 2, 3]},
      );
      final service = SftpBrowserService(backend: backend);

      await service.remove('/data/a.txt', recursive: false);

      expect(backend.calls, ['stat:/data/a.txt', 'removeFile:/data/a.txt']);
      expect(backend.files.containsKey('/data/a.txt'), isFalse);
    });

    test('remove récursif vide l’arbre avant le dossier', () async {
      final backend = _FakeSftpBackend(
        directories: {
          '/data': [
            _entry('/data/y.txt', isDirectory: false),
            _entry('/data/sub', isDirectory: true),
          ],
          '/data/sub': [
            _entry('/data/sub/x.txt', isDirectory: false),
          ],
        },
        files: {
          '/data/y.txt': [1],
          '/data/sub/x.txt': [2],
        },
      );
      final service = SftpBrowserService(backend: backend);

      await service.remove('/data/', recursive: true);

      expect(backend.calls, [
        'stat:/data',
        'list:/data',
        'removeFile:/data/y.txt',
        'list:/data/sub',
        'removeFile:/data/sub/x.txt',
        'removeDirectory:/data/sub',
        'removeDirectory:/data',
      ]);
    });

    test('refuse la suppression de la racine sans appeler le backend', () async {
      final backend = _FakeSftpBackend();
      final service = SftpBrowserService(backend: backend);

      expect(
        () => service.remove('/', recursive: true),
        throwsA(
          isA<SftpBrowserException>()
              .having((e) => e.kind, 'kind', SftpErrorKind.permissionDenied),
        ),
      );
      expect(backend.calls, isEmpty);
    });
  });

  group('transferts', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('noklyr_sftp_test');
    });

    tearDown(() async {
      if (temp.existsSync()) await temp.delete(recursive: true);
    });

    test('upload lit le fichier local et écrit le chemin distant', () async {
      final local = File('${temp.path}/rapport.txt')
        ..writeAsBytesSync([104, 105]);
      final backend = _FakeSftpBackend();
      final service = SftpBrowserService(backend: backend);

      await service.upload(local.path, '/drop//rapport.txt');

      expect(backend.calls, ['write:/drop/rapport.txt:2']);
      expect(backend.files['/drop/rapport.txt'], [104, 105]);
    });

    test('download écrit le contenu distant et crée le parent local', () async {
      final backend = _FakeSftpBackend(
        files: {
          '/drop/rapport.txt': [104, 105, 106],
        },
      );
      final service = SftpBrowserService(backend: backend);
      final local = '${temp.path}/sous/dossier/rapport.txt';

      await service.download('/drop/rapport.txt', local);

      expect(File(local).readAsBytesSync(), [104, 105, 106]);
    });

    test('upload d’un fichier local absent donne un message FR', () async {
      final backend = _FakeSftpBackend();
      final service = SftpBrowserService(backend: backend);

      expect(
        () => service.upload('${temp.path}/absent.txt', '/drop/x.txt'),
        throwsA(
          isA<SftpBrowserException>()
              .having((e) => e.kind, 'kind', SftpErrorKind.localIo)
              .having((e) => e.message, 'message', contains('introuvable')),
        ),
      );
      expect(backend.calls, isEmpty);
    });
  });

  group('erreurs traduites', () {
    test('permission refusée', () async {
      final backend = _FakeSftpBackend()
        ..failure = SftpStatusError(
          SftpStatusCode.permissionDenied,
          'Permission denied',
        );
      final service = SftpBrowserService(backend: backend);

      expect(
        () => service.list('/root'),
        throwsA(
          isA<SftpBrowserException>()
              .having((e) => e.kind, 'kind', SftpErrorKind.permissionDenied)
              .having((e) => e.message, 'message', contains('Permission refusée'))
              .having((e) => e.message, 'message', contains('/root')),
        ),
      );
    });

    test('chemin inexistant', () async {
      final backend = _FakeSftpBackend()
        ..failure = SftpStatusError(
          SftpStatusCode.noSuchFile,
          'No such file',
        );
      final service = SftpBrowserService(backend: backend);

      expect(
        () => service.mkdir('/absent'),
        throwsA(
          isA<SftpBrowserException>()
              .having((e) => e.kind, 'kind', SftpErrorKind.notFound)
              .having((e) => e.message, 'message', contains('introuvable')),
        ),
      );
    });

    test('disque plein', () async {
      final backend = _FakeSftpBackend()
        ..failure = SftpStatusError(
          SftpStatusCode.failure,
          'No space left on device',
        );
      final service = SftpBrowserService(backend: backend);
      final local = File('${Directory.systemTemp.path}/noklyr-plein.txt')
        ..writeAsStringSync('x');
      try {
        await expectLater(
          service.upload(local.path, '/drop/x.txt'),
          throwsA(
            isA<SftpBrowserException>()
                .having((e) => e.kind, 'kind', SftpErrorKind.noSpace)
                .having((e) => e.message, 'message', contains('Disque plein')),
          ),
        );
      } finally {
        if (local.existsSync()) local.deleteSync();
      }
    });

    test('connexion perdue', () async {
      final backend = _FakeSftpBackend()
        ..failure = SftpAbortError('SFTP channel closed');
      final service = SftpBrowserService(backend: backend);

      expect(
        () => service.list('/data'),
        throwsA(
          isA<SftpBrowserException>()
              .having((e) => e.kind, 'kind', SftpErrorKind.connectionLost)
              .having((e) => e.message, 'message', contains('interrompue')),
        ),
      );
    });
  });

  group('formatSize', () {
    final service = SftpBrowserService(backend: _FakeSftpBackend());

    test('octets et unités françaises', () {
      expect(service.formatSize(0), '0 o');
      expect(service.formatSize(1023), '1023 o');
      expect(service.formatSize(1024), '1 Ko');
      expect(service.formatSize(1536), '1,5 Ko');
      expect(service.formatSize(1024 * 1024), '1 Mo');
      expect(service.formatSize(5 * 1024 * 1024 * 1024), '5 Go');
      expect(service.formatSize(1024 * 1024 * 1024 * 1024), '1 To');
    });

    test('taille négative ramenée à zéro', () {
      expect(service.formatSize(-42), '0 o');
    });
  });

  group('cycle de vie', () {
    test('close ferme le backend', () async {
      final backend = _FakeSftpBackend();
      final service = SftpBrowserService(backend: backend);

      await service.close();

      expect(backend.closed, isTrue);
      expect(backend.calls, ['close']);
    });
  });

  group('chemins', () {
    test('normalize / join / parent', () {
      expect(SftpBrowserService.normalizePath(''), '/');
      expect(SftpBrowserService.normalizePath('a/../b//c'), '/b/c');
      expect(SftpBrowserService.normalizePath('/../..'), '/');
      expect(SftpBrowserService.joinPath('/', 'x'), '/x');
      expect(SftpBrowserService.joinPath('/a/', '/b//c'), '/b/c');
      expect(SftpBrowserService.parentPath('/a/b'), '/a');
      expect(SftpBrowserService.parentPath('/'), '/');
    });
  });
}
