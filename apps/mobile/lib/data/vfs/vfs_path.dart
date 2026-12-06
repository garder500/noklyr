import 'package:noklyr/data/vfs/vfs_models.dart';

/// Validated, normalized POSIX-style VFS path (`/SOUL.md`, `/s3/...`, `/nodes/...`).
class VfsPath {
  const VfsPath._({
    required this.normalized,
    required this.segments,
    required this.mountKind,
  });

  final String normalized;
  final List<String> segments;
  final VfsMountKind mountKind;

  bool get isRoot => segments.isEmpty;

  /// Path segments after the mount prefix (`/s3`, `/nodes`, `/companion`),
  /// or all segments for the local workspace.
  List<String> get mountSegments => mountKind == VfsMountKind.workspace
      ? segments
      : (segments.length <= 1 ? const [] : segments.sublist(1));

  /// Parses and validates [rawPath], rejecting control bytes, percent-encoded
  /// separators/traversal (`%2e%2e`, `%252e%252e`, `%2f`, `%5c`, `%00`), and `..`.
  static VfsPath parse(String rawPath) {
    final trimmed = rawPath.trim();
    if (_containsControlChar(trimmed)) {
      throw VfsException(
        VfsErrorCode.invalidPath,
        'Path contains control or null character.',
        path: rawPath,
      );
    }

    var current = trimmed;
    for (var pass = 0; pass < 3; pass++) {
      if (_containsEncodedControlOrNull(current)) {
        throw VfsException(
          VfsErrorCode.invalidPath,
          'Path contains encoded control or null character.',
          path: rawPath,
        );
      }
      if (_containsEncodedSeparator(current)) {
        throw VfsException(
          VfsErrorCode.pathTraversal,
          'Encoded path separator is forbidden in Noklyr VFS.',
          path: rawPath,
        );
      }
      _rejectTraversalSegments(current, rawPath);

      final decoded = _decodePercentSafe(current);
      if (decoded == current) break;
      if (_containsControlChar(decoded)) {
        throw VfsException(
          VfsErrorCode.invalidPath,
          'Path contains decoded control or null character.',
          path: rawPath,
        );
      }
      _rejectTraversalSegments(decoded, rawPath);
      current = decoded;
    }

    final normalizedSlashes = trimmed.replaceAll('\\', '/');
    final rawParts = normalizedSlashes.split('/');
    final segments = <String>[];
    for (final part in rawParts) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        throw VfsException(
          VfsErrorCode.pathTraversal,
          'Path traversal ("..") is forbidden in Noklyr VFS.',
          path: rawPath,
        );
      }
      segments.add(part);
    }

    final normalized = segments.isEmpty ? '/' : '/${segments.join('/')}';
    final VfsMountKind mountKind;
    if (segments.isEmpty) {
      mountKind = VfsMountKind.workspace;
    } else {
      mountKind = switch (segments.first) {
        's3' => VfsMountKind.s3,
        'nodes' => VfsMountKind.node,
        'companion' => VfsMountKind.companion,
        _ => VfsMountKind.workspace,
      };
    }

    return VfsPath._(
      normalized: normalized,
      segments: List<String>.unmodifiable(segments),
      mountKind: mountKind,
    );
  }

  static bool _containsControlChar(String s) {
    for (final code in s.codeUnits) {
      if (code <= 0x1F || code == 0x7F) return true;
    }
    return false;
  }

  static final RegExp _encodedControlRe = RegExp(
    r'%(?:0[0-9a-fA-F]|1[0-9a-fA-F]|7[fF])',
  );
  static final RegExp _encodedSeparatorRe = RegExp(
    r'%(?:2[fF]|5[cC])',
  );
  static final RegExp _hexByteRe = RegExp(r'%([0-9a-fA-F]{2})');

  static bool _containsEncodedControlOrNull(String s) =>
      _encodedControlRe.hasMatch(s);

  static bool _containsEncodedSeparator(String s) =>
      _encodedSeparatorRe.hasMatch(s);

  static void _rejectTraversalSegments(String candidate, String rawPath) {
    final normalized = candidate.replaceAll('\\', '/');
    for (final part in normalized.split('/')) {
      if (part == '..') {
        throw VfsException(
          VfsErrorCode.pathTraversal,
          'Path traversal ("..") is forbidden in Noklyr VFS.',
          path: rawPath,
        );
      }
    }
  }

  static String _decodePercentSafe(String s) {
    return s.replaceAllMapped(_hexByteRe, (m) {
      final code = int.parse(m.group(1)!, radix: 16);
      return String.fromCharCode(code);
    });
  }

  /// Matches simple glob patterns (`**`, `*`, `?`) against a normalized path.
  static bool matchGlob(String pattern, String candidatePath) {
    var cleanPat = pattern.trim().replaceAll('\\', '/');
    if (cleanPat.isEmpty || cleanPat == '*') return true;
    final cleanPath = parse(candidatePath).normalized;

    // If the pattern contains no slash, match against the basename as well.
    final target = cleanPat.contains('/')
        ? (cleanPat.startsWith('/') ? cleanPath : cleanPath.substring(1))
        : (cleanPath == '/' ? '' : cleanPath.split('/').last);

    if (cleanPat.startsWith('/')) {
      cleanPat = cleanPat;
    }

    final regexBuf = StringBuffer('^');
    for (var i = 0; i < cleanPat.length; i++) {
      final c = cleanPat[i];
      if (c == '*') {
        final isDouble =
            i + 1 < cleanPat.length && cleanPat[i + 1] == '*';
        if (isDouble) {
          final hasSlashAfter =
              i + 2 < cleanPat.length && cleanPat[i + 2] == '/';
          if (hasSlashAfter) {
            regexBuf.write('(?:.*/)?');
            i += 2;
          } else {
            regexBuf.write('.*');
            i += 1;
          }
        } else {
          regexBuf.write('[^/]*');
        }
      } else if (c == '?') {
        regexBuf.write('[^/]');
      } else {
        regexBuf.write(RegExp.escape(c));
      }
    }
    regexBuf.write(r'$');

    return RegExp(regexBuf.toString()).hasMatch(target);
  }
}
