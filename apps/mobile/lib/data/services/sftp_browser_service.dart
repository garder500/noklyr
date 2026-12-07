// ignore_for_file: prefer_initializing_formals

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:noklyr/data/repositories/nodes_repository.dart';
import 'package:noklyr/data/services/ssh_service.dart';
import 'package:noklyr/domain/models/noklyr_models.dart';

/// Nature d'une erreur SFTP, utilisée pour choisir un message FR actionnable.
enum SftpErrorKind {
  permissionDenied,
  notFound,
  noSpace,
  connectionLost,
  unsupported,
  localIo,
  other,
}

/// Erreur SFTP déjà traduite en français, prête à afficher.
class SftpBrowserException implements Exception {
  const SftpBrowserException(this.kind, this.message, {this.path});

  final SftpErrorKind kind;
  final String message;
  final String? path;

  @override
  String toString() => message;
}

/// Une entrée de répertoire distante.
class SftpEntry {
  const SftpEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.sizeBytes = 0,
    this.modifiedAt,
    this.isSymlink = false,
  });

  final String name;
  final String path;
  final bool isDirectory;
  final int sizeBytes;
  final DateTime? modifiedAt;
  final bool isSymlink;
}

/// Transport SFTP minimal dont dépend [SftpBrowserService].
///
/// L'abstraction permet de tester le service avec une doublure en mémoire,
/// sans serveur SSH. [DartSshSftpBackend] est l'implémentation réelle au-dessus
/// de `dartssh2`.
abstract interface class SftpBackend {
  Future<List<SftpEntry>> list(String path);

  Future<SftpEntry> stat(String path);

  Future<void> mkdir(String path);

  Future<void> removeFile(String path);

  Future<void> removeDirectory(String path);

  Future<void> rename(String from, String to);

  Future<void> writeFile(String remotePath, List<int> bytes);

  Future<List<int>> readFile(String remotePath);

  Future<void> close();
}

/// Taille de bloc utilisée pour les transferts SFTP du VFS.
const int sftpTransferChunkSize = 64 * 1024;

/// Capacité optionnelle : lecture bornée d'un fichier distant, en flux.
///
/// Les doublures de test qui n'implémentent que [SftpBackend] restent valides :
/// le VFS retombe alors sur `stat` + [SftpBackend.readFile].
abstract interface class SftpLimitedReader implements SftpBackend {
  /// Lit au plus [maxBytes] + 1 octets (le +1 signale un dépassement) par
  /// blocs de [chunkSize].
  Future<List<int>> readFileUpTo(
    String remotePath,
    int maxBytes, {
    int chunkSize = sftpTransferChunkSize,
  });
}

/// Implémentation de [SftpBackend] au-dessus d'un [SftpClient] dartssh2.
class DartSshSftpBackend implements SftpBackend, SftpLimitedReader {
  DartSshSftpBackend(this.client);

  final SftpClient client;

  @override
  Future<List<SftpEntry>> list(String path) async {
    final names = await client.listdir(path);
    final out = <SftpEntry>[];
    for (final name in names) {
      if (name.filename == '.' || name.filename == '..') continue;
      out.add(_entry(path, name.filename, name.attr));
    }
    return out;
  }

  @override
  Future<SftpEntry> stat(String path) async {
    final attrs = await client.stat(path);
    final name = path == '/'
        ? '/'
        : path.substring(path.lastIndexOf('/') + 1);
    return _entry(SftpBrowserService.parentPath(path), name, attrs);
  }

  SftpEntry _entry(String parent, String name, SftpFileAttrs attrs) {
    final modified = attrs.modifyTime;
    return SftpEntry(
      name: name,
      path: SftpBrowserService.joinPath(parent, name),
      isDirectory: attrs.isDirectory,
      sizeBytes: attrs.size ?? 0,
      isSymlink: attrs.isSymbolicLink,
      modifiedAt: modified == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(modified * 1000),
    );
  }

  @override
  Future<void> mkdir(String path) => client.mkdir(path);

  @override
  Future<void> removeFile(String path) => client.remove(path);

  @override
  Future<void> removeDirectory(String path) => client.rmdir(path);

  @override
  Future<void> rename(String from, String to) => client.rename(from, to);

  @override
  Future<void> writeFile(String remotePath, List<int> bytes) async {
    final file = await client.open(
      remotePath,
      mode: SftpFileOpenMode.create |
          SftpFileOpenMode.write |
          SftpFileOpenMode.truncate,
    );
    try {
      for (var offset = 0; offset < bytes.length; offset += sftpTransferChunkSize) {
        final end = math.min(offset + sftpTransferChunkSize, bytes.length);
        await file.writeBytes(
          Uint8List.fromList(bytes.sublist(offset, end)),
          offset: offset,
        );
      }
    } finally {
      await file.close();
    }
  }

  @override
  Future<List<int>> readFile(String remotePath) async {
    final file = await client.open(remotePath);
    try {
      final bytes = await file.readBytes();
      return bytes;
    } finally {
      await file.close();
    }
  }

  @override
  Future<List<int>> readFileUpTo(
    String remotePath,
    int maxBytes, {
    int chunkSize = sftpTransferChunkSize,
  }) async {
    final file = await client.open(remotePath);
    try {
      final builder = BytesBuilder(copy: false);
      await for (final chunk in file.read(
        length: maxBytes + 1,
        chunkSize: chunkSize,
      )) {
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      await file.close();
    }
  }

  @override
  Future<void> close() => client.close();
}

/// Façade testable de navigation/transfert SFTP.
///
/// Le [backend] est injecté : les tests utilisent une doublure, la production
/// [SftpBrowserService.forClient] ou [connectSftpBrowserService].
class SftpBrowserService {
  SftpBrowserService({
    required SftpBackend backend,
    Future<void> Function()? onClose,
  })  : _backend = backend,
        _onClose = onClose;

  /// Construit un service directement depuis un [SftpClient] dartssh2.
  factory SftpBrowserService.forClient(
    SftpClient client, {
    Future<void> Function()? onClose,
  }) {
    return SftpBrowserService(
      backend: DartSshSftpBackend(client),
      onClose: () async {
        await client.close();
        if (onClose != null) await onClose();
      },
    );
  }

  final SftpBackend _backend;
  final Future<void> Function()? _onClose;

  // ---------------------------------------------------------------------------
  // Navigation
  // ---------------------------------------------------------------------------

  /// Liste [path] (normalisé), dossiers d'abord puis ordre alphabétique.
  Future<List<SftpEntry>> list(String path) async {
    final target = normalizePath(path);
    return _guard(target, () async {
      final entries = await _backend.list(target);
      final visible = entries
          .where((e) => e.name != '.' && e.name != '..')
          .toList(growable: false);
      final sorted = visible.toList()
        ..sort((a, b) {
          if (a.isDirectory != b.isDirectory) {
            return a.isDirectory ? -1 : 1;
          }
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      return sorted;
    });
  }

  /// Téléverse le fichier local [localPath] vers [remotePath].
  Future<void> upload(String localPath, String remotePath) async {
    final target = normalizePath(remotePath);
    List<int> bytes;
    try {
      bytes = await File(localPath).readAsBytes();
    } on FileSystemException catch (e) {
      throw SftpBrowserException(
        SftpErrorKind.localIo,
        'Fichier local introuvable ou illisible : « $localPath ». '
        '${e.message}',
        path: localPath,
      );
    }
    await _guard(target, () => _backend.writeFile(target, bytes));
  }

  /// Télécharge [remotePath] vers le fichier local [localPath].
  Future<void> download(String remotePath, String localPath) async {
    final target = normalizePath(remotePath);
    final bytes = await _guard(target, () => _backend.readFile(target));
    try {
      final file = File(localPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    } on FileSystemException catch (e) {
      throw SftpBrowserException(
        SftpErrorKind.localIo,
        'Impossible d’écrire le fichier local « $localPath ». ${e.message}',
        path: localPath,
      );
    }
  }

  Future<void> mkdir(String path) async {
    final target = normalizePath(path);
    await _guard(target, () => _backend.mkdir(target));
  }

  Future<void> rename(String from, String to) async {
    final source = normalizePath(from);
    final destination = normalizePath(to);
    await _guard(source, () => _backend.rename(source, destination));
  }

  /// Supprime [path]. Un dossier n'est vidé récursivement que si [recursive].
  Future<void> remove(String path, {required bool recursive}) async {
    final target = normalizePath(path);
    if (target == '/') {
      throw const SftpBrowserException(
        SftpErrorKind.permissionDenied,
        'Suppression du répertoire racine refusée.',
        path: '/',
      );
    }
    await _guard(target, () async {
      final entry = await _backend.stat(target);
      if (!entry.isDirectory) {
        await _backend.removeFile(target);
        return;
      }
      if (!recursive) {
        await _backend.removeDirectory(target);
        return;
      }
      await _removeTree(target);
    });
  }

  Future<void> _removeTree(String path) async {
    final children = await _backend.list(path);
    for (final child in children) {
      if (child.name == '.' || child.name == '..') continue;
      final childPath = joinPath(path, child.name);
      if (child.isDirectory) {
        await _removeTree(childPath);
      } else {
        await _backend.removeFile(childPath);
      }
    }
    await _backend.removeDirectory(path);
  }

  Future<void> close() async {
    try {
      await _backend.close();
    } finally {
      if (_onClose != null) await _onClose();
    }
  }

  // ---------------------------------------------------------------------------
  // Formatage / chemins
  // ---------------------------------------------------------------------------

  /// Taille lisible en français : `512 o`, `1,5 Ko`, `3 Mo`, `1,2 Go`.
  String formatSize(int bytes) {
    final safe = bytes < 0 ? 0 : bytes;
    if (safe < 1024) return '$safe o';
    const units = ['Ko', 'Mo', 'Go', 'To', 'Po'];
    var value = safe / 1024;
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final fixed = value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
    final trimmed = fixed.endsWith('.0')
        ? fixed.substring(0, fixed.length - 2)
        : fixed;
    return '${trimmed.replaceAll('.', ',')} ${units[unit]}';
  }

  /// Normalise un chemin distant POSIX (absolu, sans `//`, `.` ni `..`).
  static String normalizePath(String path) {
    final raw = path.trim();
    final absolute = raw.isEmpty
        ? '/'
        : (raw.startsWith('/') ? raw : '/$raw');
    final segments = <String>[];
    for (final segment in absolute.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (segments.isNotEmpty) segments.removeLast();
        continue;
      }
      segments.add(segment);
    }
    return segments.isEmpty ? '/' : '/${segments.join('/')}';
  }

  /// Concatène [name] à [directory] (chemins absolus normalisés).
  static String joinPath(String directory, String name) {
    final dir = normalizePath(directory);
    final clean = name.trim();
    if (clean.isEmpty) return dir;
    if (clean.startsWith('/')) return normalizePath(clean);
    return dir == '/' ? '/$clean' : '$dir/$clean';
  }

  /// Dossier parent (`/` pour la racine).
  static String parentPath(String path) {
    final target = normalizePath(path);
    if (target == '/') return '/';
    final slash = target.lastIndexOf('/');
    return slash <= 0 ? '/' : target.substring(0, slash);
  }

  // ---------------------------------------------------------------------------
  // Erreurs
  // ---------------------------------------------------------------------------

  Future<T> _guard<T>(String path, Future<T> Function() body) async {
    try {
      return await body();
    } on SftpBrowserException {
      rethrow;
    } on SftpStatusError catch (e) {
      throw _translateStatus(e, path);
    } on SftpAbortError catch (e) {
      throw SftpBrowserException(
        SftpErrorKind.connectionLost,
        'Connexion SFTP interrompue pendant l’opération sur « $path ». '
        'Reconnectez-vous puis réessayez. (${e.message})',
        path: path,
      );
    } on SftpError catch (e) {
      throw SftpBrowserException(
        SftpErrorKind.other,
        'Échec SFTP sur « $path » : ${e.message}',
        path: path,
      );
    } on SocketException catch (e) {
      throw SftpBrowserException(
        SftpErrorKind.connectionLost,
        'Connexion SFTP perdue pendant l’opération sur « $path ». '
        'Vérifiez le réseau puis réessayez. (${e.message})',
        path: path,
      );
    } on FileSystemException catch (e) {
      throw SftpBrowserException(
        SftpErrorKind.localIo,
        'Erreur de fichier local pour « $path » : ${e.message}',
        path: path,
      );
    }
  }

  SftpBrowserException _translateStatus(SftpStatusError error, String path) {
    switch (error.code) {
      case SftpStatusCode.permissionDenied:
        return SftpBrowserException(
          SftpErrorKind.permissionDenied,
          'Permission refusée sur « $path » : le compte distant n’a pas les '
          'droits nécessaires. Vérifiez les permissions du dossier.',
          path: path,
        );
      case SftpStatusCode.noSuchFile:
        return SftpBrowserException(
          SftpErrorKind.notFound,
          'Chemin introuvable : « $path » n’existe pas sur le serveur distant.',
          path: path,
        );
      case SftpStatusCode.noConnection:
      case SftpStatusCode.connectionLost:
        return SftpBrowserException(
          SftpErrorKind.connectionLost,
          'Connexion SFTP perdue pendant l’opération sur « $path ». '
          'Reconnectez-vous puis réessayez.',
          path: path,
        );
      case SftpStatusCode.opUnsupported:
        return SftpBrowserException(
          SftpErrorKind.unsupported,
          'Opération non prise en charge par ce serveur SFTP sur « $path ».',
          path: path,
        );
      case SftpStatusCode.failure:
        final lower = error.message.toLowerCase();
        if (lower.contains('no space') ||
            lower.contains('quota') ||
            lower.contains('disk full') ||
            lower.contains('espace')) {
          return SftpBrowserException(
            SftpErrorKind.noSpace,
            'Disque plein sur le serveur distant : impossible d’écrire '
            '« $path ». Libérez de l’espace puis réessayez.',
            path: path,
          );
        }
        return SftpBrowserException(
          SftpErrorKind.other,
          'Échec SFTP sur « $path » : ${error.message}',
          path: path,
        );
      default:
        return SftpBrowserException(
          SftpErrorKind.other,
          'Échec SFTP sur « $path » : ${error.message} '
          '(code ${error.code}).',
          path: path,
        );
    }
  }
}

/// Ouvre une session SSH puis un canal SFTP pour [node].
///
/// Résout la clé du vault, la chaîne de bastions et le proxy exactement comme
/// le terminal SSH. L'appelant doit fermer le service retourné (`close()`) :
/// cela ferme le canal SFTP et les clients SSH ouverts.
Future<SftpBrowserService> connectSftpBrowserService({
  required NodesRepository repository,
  required SshNode node,
  SshService sshService = const SshService(),
  Duration timeout = const Duration(seconds: 20),
}) async {
  final context = await repository.resolveConnectionContext(node);
  final chain = await repository.resolveJumpChain(node);
  final connection = await sshService.connect(
    context.node,
    key: context.key,
    trustFingerprint: context.node.hostKeyFingerprint,
    jumpNode: context.jumpNode,
    jumpKey: context.jumpKey,
    jumpTrustFingerprint: context.jumpNode?.hostKeyFingerprint,
    jumpChain: chain,
    proxy: context.node.proxy,
    timeout: timeout,
  );

  final client = connection.client;
  final clients = <SSHClient>[
    client,
    ...connection.jumpClients,
    if (connection.jumpClient != null &&
        !connection.jumpClients.contains(connection.jumpClient))
      connection.jumpClient!,
  ];
  final sftp = await client.sftp();
  return SftpBrowserService.forClient(
    sftp,
    onClose: () async {
      for (final opened in clients) {
        try {
          await opened.close();
        } catch (_) {
          // Client déjà fermé par le canal SFTP : rien à faire.
        }
      }
    },
  );
}
