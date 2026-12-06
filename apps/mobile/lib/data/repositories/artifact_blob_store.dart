import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:noklyr/domain/models/noklyr_models.dart';

/// Builds a safe, collision-free blob filename `<id>.<ext>` under the app's
/// artifacts directory using a strictly sanitized extension from [artifactName].
String artifactBlobFilename(String id, String artifactName) {
  final dot = artifactName.lastIndexOf('.');
  var ext = 'bin';
  if (dot >= 0 && dot < artifactName.length - 1) {
    final candidate = artifactName.substring(dot + 1).trim().toLowerCase();
    if (RegExp(r'^[a-z0-9]{1,8}$').hasMatch(candidate)) {
      ext = candidate;
    }
  }
  return '$id.$ext';
}

/// Reads raw bytes for [artifact], preferring its direct file on disk when
/// file-backed and falling back transparently to legacy inline content.
Uint8List? readArtifactBytesSync(AppArtifact artifact) {
  final path = artifact.storagePath?.trim();
  if (path != null && path.isNotEmpty) {
    try {
      final file = File(path);
      if (file.existsSync()) {
        return file.readAsBytesSync();
      }
    } catch (_) {
      return null;
    }
    if (artifact.content.isEmpty) return null;
  }
  if (!artifact.isBase64) {
    return Uint8List.fromList(utf8.encode(artifact.content));
  }
  try {
    return base64Decode(artifact.content.replaceAll(RegExp(r'\s+'), ''));
  } catch (_) {
    return null;
  }
}

/// Reads raw bytes asynchronously for [artifact], preferring its disk blob.
Future<Uint8List?> readArtifactBytes(AppArtifact artifact) async {
  final path = artifact.storagePath?.trim();
  if (path != null && path.isNotEmpty) {
    try {
      final file = File(path);
      if (file.existsSync()) {
        return await file.readAsBytes();
      }
    } catch (_) {
      return null;
    }
    if (artifact.content.isEmpty) return null;
  }
  if (!artifact.isBase64) {
    return Uint8List.fromList(utf8.encode(artifact.content));
  }
  try {
    return base64Decode(artifact.content.replaceAll(RegExp(r'\s+'), ''));
  } catch (_) {
    return null;
  }
}

/// Returns compact base64 for binary [artifact]s, encoding directly from disk
/// on demand when file-backed.
String readArtifactBase64Sync(AppArtifact artifact) {
  if (artifact.isFileBacked) {
    final bytes = readArtifactBytesSync(artifact);
    if (bytes != null) return base64Encode(bytes);
  }
  return artifact.content.replaceAll(RegExp(r'\s+'), '');
}

/// Asynchronous counterpart to [readArtifactBase64Sync].
Future<String> readArtifactBase64(AppArtifact artifact) async {
  if (artifact.isFileBacked) {
    final bytes = await readArtifactBytes(artifact);
    if (bytes != null) return base64Encode(bytes);
  }
  return artifact.content.replaceAll(RegExp(r'\s+'), '');
}

/// Atomically writes raw [bytes] to `targetPath` via a sibling temporary file.
Future<void> writeArtifactBlobAtomically(
  String targetPath,
  Uint8List bytes,
) async {
  final target = File(targetPath);
  await target.parent.create(recursive: true);
  final tmp = File('$targetPath.tmp-${DateTime.now().microsecondsSinceEpoch}');
  await tmp.writeAsBytes(bytes, flush: true);
  if (target.existsSync()) {
    try {
      await target.delete();
    } catch (_) {}
  }
  await tmp.rename(target.path);
}

/// Deletes an external artifact blob if present, ignoring IO errors.
Future<void> deleteArtifactBlobQuietly(String? storagePath) async {
  final clean = storagePath?.trim();
  if (clean == null || clean.isEmpty) return;
  try {
    final f = File(clean);
    if (f.existsSync()) {
      await f.delete();
    }
  } catch (_) {}
}
