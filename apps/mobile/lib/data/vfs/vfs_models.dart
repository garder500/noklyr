import 'package:noklyr/data/vfs/vfs_path.dart';

/// Target filesystem backend for a VFS path.
enum VfsMountKind {
  workspace,
  s3,
  node,
  companion,
}

/// Operation evaluated against mount/workspace security policies.
enum VfsOperation {
  list,
  read,
  write,
  edit,
  delete,
}

/// Typed VFS failure codes surfaced consistently to UI and LLM tools.
enum VfsErrorCode {
  notFound,
  permissionDenied,
  pathTraversal,
  readOnly,
  invalidPath,
  unavailable,
  mountDisconnected,
  fileTooLarge,
  policyBlocked,
  unsupported,
}

/// Centralized safety budgets & timeouts shared across local and remote VFS mounts.
class VfsLimits {
  const VfsLimits._();

  static const int defaultMaxReadBytes = 2 * 1024 * 1024;
  static const int defaultMaxRemoteListEntries = 500;
  static const int defaultMaxRemoteListPages = 5;
  static const int defaultMaxRemoteGrepFiles = 30;
  static const int defaultMaxGlobResults = 250;
  static const int defaultMaxGrepLineChars = 300;
  static const int defaultMaxGrepOutputChars = 24000;
  static const Duration defaultRemoteTimeout = Duration(seconds: 15);
}

/// Write/side-effect lock enforced across VFS and sandbox/tool execution
/// (used e.g. for Lot 3 Plan Mode where only `/plans/<slug>.md` is writable).
class VfsAccessLock {
  const VfsAccessLock.unrestricted()
      : readOnly = false,
        allowedWritePaths = const <String>{},
        allowedWritePrefixes = const <String>{},
        allowDeleteAllowedPaths = false,
        allowReadOnlySandboxEval = true;

  /// [allowedWritePrefixes] entries must end with `/` and match every path
  /// below them (e.g. `/plans/` lets Plan Mode write any `/plans/<slug>.md`).
  factory VfsAccessLock.readOnlyExcept({
    required Iterable<String> allowedWritePaths,
    Iterable<String> allowedWritePrefixes = const [],
    bool allowDeleteAllowedPaths = false,
    bool allowReadOnlySandboxEval = false,
  }) {
    final normalized = <String>{};
    for (final raw in allowedWritePaths) {
      final parsed = VfsPath.parse(raw);
      if (parsed.mountKind != VfsMountKind.workspace || parsed.isRoot) {
        throw VfsException(
          VfsErrorCode.policyBlocked,
          'Allowlisted write path must be a non-root local workspace path.',
          path: parsed.normalized,
        );
      }
      normalized.add(parsed.normalized);
    }
    final prefixes = <String>{};
    for (final raw in allowedWritePrefixes) {
      final trimmed = raw.trim();
      if (!trimmed.endsWith('/')) {
        throw VfsException(
          VfsErrorCode.policyBlocked,
          'Allowlisted write prefix must end with "/" (e.g. "/plans/").',
          path: trimmed,
        );
      }
      final parsed = VfsPath.parse(trimmed);
      if (parsed.mountKind != VfsMountKind.workspace || parsed.isRoot) {
        throw VfsException(
          VfsErrorCode.policyBlocked,
          'Allowlisted write prefix must be a local workspace path.',
          path: parsed.normalized,
        );
      }
      final normalizedPrefix = parsed.normalized.endsWith('/')
          ? parsed.normalized
          : '${parsed.normalized}/';
      prefixes.add(normalizedPrefix);
    }
    return VfsAccessLock._(
      readOnly: true,
      allowedWritePaths: Set<String>.unmodifiable(normalized),
      allowedWritePrefixes: Set<String>.unmodifiable(prefixes),
      allowDeleteAllowedPaths: allowDeleteAllowedPaths,
      allowReadOnlySandboxEval: allowReadOnlySandboxEval,
    );
  }

  const VfsAccessLock._({
    required this.readOnly,
    required this.allowedWritePaths,
    required this.allowedWritePrefixes,
    required this.allowDeleteAllowedPaths,
    required this.allowReadOnlySandboxEval,
  });

  final bool readOnly;
  final Set<String> allowedWritePaths;
  final Set<String> allowedWritePrefixes;
  final bool allowDeleteAllowedPaths;
  final bool allowReadOnlySandboxEval;

  bool isWriteAllowed(VfsPath path) {
    if (!readOnly) return true;
    if (path.mountKind != VfsMountKind.workspace || path.isRoot) return false;
    final normalized = path.normalized;
    if (allowedWritePaths.contains(normalized)) return true;
    for (final prefix in allowedWritePrefixes) {
      if (normalized.startsWith(prefix) && normalized.length > prefix.length) {
        return true;
      }
    }
    return false;
  }

  bool isDeleteAllowed(VfsPath path) {
    if (!readOnly) return true;
    return allowDeleteAllowedPaths && isWriteAllowed(path);
  }
}

class VfsException implements Exception {
  const VfsException(this.code, this.message, {this.path});

  final VfsErrorCode code;
  final String message;
  final String? path;

  @override
  String toString() =>
      path == null ? 'VfsException(${code.name}): $message' : 'VfsException(${code.name}, $path): $message';
}

/// Metadata for one file or directory entry inside [NoklyrVfs].
class VfsEntry {
  const VfsEntry({
    required this.path,
    required this.name,
    required this.isDir,
    this.sizeBytes = 0,
    this.modifiedAt,
    this.mountKind = VfsMountKind.workspace,
    this.readOnly = false,
  });

  final String path;
  final String name;
  final bool isDir;
  final int sizeBytes;
  final DateTime? modifiedAt;
  final VfsMountKind mountKind;
  final bool readOnly;

  Map<String, dynamic> toJson() => {
        'path': path,
        'name': name,
        'kind': isDir ? 'dir' : 'file',
        if (!isDir) 'size_bytes': sizeBytes,
        if (modifiedAt != null) 'modified_at': modifiedAt!.toUtc().toIso8601String(),
        'mount': mountKind.name,
        if (readOnly) 'read_only': true,
      };
}

/// Result of reading a VFS file (with optional line slicing and truncation).
class VfsReadResult {
  const VfsReadResult({
    required this.path,
    required this.content,
    this.isBinary = false,
    this.totalLines = 0,
    this.startLine = 1,
    this.endLine = 0,
    this.truncated = false,
    this.omittedLines = 0,
    this.omittedBytes = 0,
    this.totalBytes = 0,
  });

  final String path;
  final String content;
  final bool isBinary;
  final int totalLines;
  final int startLine;
  final int endLine;
  final bool truncated;
  final int omittedLines;
  final int omittedBytes;
  final int totalBytes;

  Map<String, dynamic> toJson() => {
        'path': path,
        'is_binary': isBinary,
        'total_lines': totalLines,
        'start_line': startLine,
        'end_line': endLine,
        'total_bytes': totalBytes,
        'truncated': truncated,
        if (truncated) 'omitted_lines': omittedLines,
        if (truncated) 'omitted_bytes': omittedBytes,
        'content': content,
      };
}

/// Result of applying an exact search/replace edit on a VFS text file.
class VfsEditResult {
  const VfsEditResult({
    required this.path,
    required this.replacements,
    required this.diff,
  });

  final String path;
  final int replacements;
  final String diff;

  Map<String, dynamic> toJson() => {
        'path': path,
        'replacements': replacements,
        'diff': diff,
      };
}

/// Structured directory listing result with truncation guardrails.
class VfsListResult {
  const VfsListResult({
    required this.entries,
    this.truncated = false,
    this.scannedEntries = 0,
    this.note,
  });

  final List<VfsEntry> entries;
  final bool truncated;
  final int scannedEntries;
  final String? note;
}

/// Structured `fs_glob` result with match cap guardrails.
class VfsGlobResult {
  const VfsGlobResult({
    required this.entries,
    this.truncated = false,
    this.omittedEntries = 0,
    this.note,
  });

  final List<VfsEntry> entries;
  final bool truncated;
  final int omittedEntries;
  final String? note;
}

/// Structured `fs_grep` result tracking omitted matches/bytes and remote caps.
class VfsGrepResult {
  const VfsGrepResult({
    required this.matches,
    this.truncated = false,
    this.omittedMatches = 0,
    this.omittedBytes = 0,
    this.filesScanned = 0,
    this.skippedLargeFiles = 0,
    this.scanCapped = false,
    this.note,
  });

  final List<VfsSearchMatch> matches;
  final bool truncated;
  final int omittedMatches;
  final int omittedBytes;
  final int filesScanned;
  final int skippedLargeFiles;
  final bool scanCapped;
  final String? note;
}

/// One line match returned by `fs_grep`.
class VfsSearchMatch {
  const VfsSearchMatch({
    required this.path,
    required this.lineNumber,
    required this.line,
  });

  final String path;
  final int lineNumber;
  final String line;

  Map<String, dynamic> toJson() => {
        'path': path,
        'line': lineNumber,
        'text': line,
      };
}
