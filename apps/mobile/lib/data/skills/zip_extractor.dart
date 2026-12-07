import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Security-hardened pure-Dart ZIP extractor (no external dependencies).
/// Supports Stored (method 0) and Raw Deflate (method 8), rejecting Zip-Slip,
/// absolute paths, excessive entry counts, and decompression bombs.
class ZipExtractor {
  static const int maxEntries = 100;
  static const int maxTotalUncompressedBytes = 10 * 1024 * 1024;

  static Map<String, Uint8List> extract(Uint8List bytes) {
    final eocdOffset = _findEocd(bytes);
    if (eocdOffset < 0) {
      throw const FormatException('Archive ZIP invalide (EOCD introuvable).');
    }

    final bd = ByteData.sublistView(bytes);
    final totalEntries = bd.getUint16(eocdOffset + 10, Endian.little);
    final cdSize = bd.getUint32(eocdOffset + 12, Endian.little);
    final cdOffset = bd.getUint32(eocdOffset + 16, Endian.little);

    if (totalEntries > maxEntries) {
      throw FormatException(
        'Archive ZIP trop volumineuse ($totalEntries entrées, max $maxEntries).',
      );
    }
    if (cdOffset + cdSize > bytes.length) {
      throw const FormatException('Répertoire central ZIP hors limites.');
    }

    final files = <String, Uint8List>{};
    var cursor = cdOffset;
    var totalOutBytes = 0;

    for (var i = 0; i < totalEntries; i++) {
      if (cursor + 46 > bytes.length ||
          bd.getUint32(cursor, Endian.little) != 0x02014b50) {
        throw const FormatException('Entrée de répertoire central ZIP corrompue.');
      }

      final method = bd.getUint16(cursor + 10, Endian.little);
      final compressedSize = bd.getUint32(cursor + 20, Endian.little);
      final uncompressedSize = bd.getUint32(cursor + 24, Endian.little);
      final nameLen = bd.getUint16(cursor + 28, Endian.little);
      final extraLen = bd.getUint16(cursor + 30, Endian.little);
      final commentLen = bd.getUint16(cursor + 32, Endian.little);
      final localHeaderOffset = bd.getUint32(cursor + 42, Endian.little);

      final nameStart = cursor + 46;
      if (nameStart + nameLen > bytes.length) {
        throw const FormatException('Nom de fichier ZIP tronqué.');
      }
      final rawName = utf8.decode(
        bytes.sublist(nameStart, nameStart + nameLen),
        allowMalformed: true,
      );
      cursor = nameStart + nameLen + extraLen + commentLen;

      final cleanPath = _sanitizeEntryPath(rawName);
      if (cleanPath == null) continue; // Directory or macOS metadata

      if (uncompressedSize > maxTotalUncompressedBytes ||
          totalOutBytes + uncompressedSize > maxTotalUncompressedBytes) {
        throw const FormatException(
          'Archive ZIP rejetée : taille décompressée maximale (10 Mo) dépassée.',
        );
      }

      if (localHeaderOffset + 30 > bytes.length ||
          bd.getUint32(localHeaderOffset, Endian.little) != 0x04034b50) {
        throw FormatException('En-tête local invalide pour $cleanPath.');
      }

      final localNameLen = bd.getUint16(localHeaderOffset + 26, Endian.little);
      final localExtraLen = bd.getUint16(localHeaderOffset + 28, Endian.little);
      final dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen;
      final dataEnd = dataStart + compressedSize;
      if (dataEnd > bytes.length) {
        throw FormatException('Données ZIP tronquées pour $cleanPath.');
      }

      final compressed = bytes.sublist(dataStart, dataEnd);
      final Uint8List decoded;
      if (method == 0) {
        decoded = Uint8List.fromList(compressed);
      } else if (method == 8) {
        final rawOut = ZLibDecoder(raw: true).convert(compressed);
        decoded = Uint8List.fromList(rawOut);
      } else {
        throw FormatException(
          'Méthode de compression ZIP non supportée ($method) pour $cleanPath.',
        );
      }

      totalOutBytes += decoded.length;
      if (totalOutBytes > maxTotalUncompressedBytes) {
        throw const FormatException(
          'Archive ZIP rejetée : taille décompressée réelle > 10 Mo.',
        );
      }
      files[cleanPath] = decoded;
    }

    return files;
  }

  /// Builds a valid uncompressed (Stored) ZIP byte array for unit tests.
  static Uint8List buildStoredZip(Map<String, List<int>> entries) {
    final body = BytesBuilder(copy: false);
    final central = BytesBuilder(copy: false);
    var count = 0;

    for (final entry in entries.entries) {
      final nameBytes = utf8.encode(entry.key);
      final data = Uint8List.fromList(entry.value);
      final crc = _crc32(data);
      final localOffset = body.length;

      final local = ByteData(30);
      local.setUint32(0, 0x04034b50, Endian.little);
      local.setUint16(4, 20, Endian.little);
      local.setUint16(6, 0x0800, Endian.little); // UTF-8
      local.setUint16(8, 0, Endian.little); // Store
      local.setUint32(14, crc, Endian.little);
      local.setUint32(18, data.length, Endian.little);
      local.setUint32(22, data.length, Endian.little);
      local.setUint16(26, nameBytes.length, Endian.little);
      body.add(local.buffer.asUint8List());
      body.add(nameBytes);
      body.add(data);

      final cd = ByteData(46);
      cd.setUint32(0, 0x02014b50, Endian.little);
      cd.setUint16(4, 20, Endian.little);
      cd.setUint16(6, 20, Endian.little);
      cd.setUint16(8, 0x0800, Endian.little);
      cd.setUint16(10, 0, Endian.little);
      cd.setUint32(16, crc, Endian.little);
      cd.setUint32(20, data.length, Endian.little);
      cd.setUint32(24, data.length, Endian.little);
      cd.setUint16(28, nameBytes.length, Endian.little);
      cd.setUint32(42, localOffset, Endian.little);
      central.add(cd.buffer.asUint8List());
      central.add(nameBytes);
      count++;
    }

    final cdOffset = body.length;
    final cdBytes = central.takeBytes();
    body.add(cdBytes);

    final eocd = ByteData(22);
    eocd.setUint32(0, 0x06054b50, Endian.little);
    eocd.setUint16(8, count, Endian.little);
    eocd.setUint16(10, count, Endian.little);
    eocd.setUint32(12, cdBytes.length, Endian.little);
    eocd.setUint32(16, cdOffset, Endian.little);
    body.add(eocd.buffer.asUint8List());

    return body.takeBytes();
  }

  /// Builds a pure-Dart ZIP archive using Raw Deflate (method 8) when smaller,
  /// or Stored (method 0) otherwise. Rejects traversal/absolute entry paths.
  static Uint8List buildZip(
    Map<String, List<int>> entries, {
    bool compress = true,
  }) {
    final body = BytesBuilder(copy: false);
    final central = BytesBuilder(copy: false);
    var count = 0;

    for (final entry in entries.entries) {
      final cleanKey = _sanitizeEntryPath(entry.key);
      if (cleanKey == null) continue;
      final nameBytes = utf8.encode(cleanKey);
      final rawData = Uint8List.fromList(entry.value);
      final crc = _crc32(rawData);

      var method = 0;
      var payload = rawData;
      if (compress && rawData.isNotEmpty) {
        final deflated = Uint8List.fromList(
          ZLibEncoder(raw: true).convert(rawData),
        );
        if (deflated.length < rawData.length) {
          method = 8;
          payload = deflated;
        }
      }

      final localOffset = body.length;

      final local = ByteData(30);
      local.setUint32(0, 0x04034b50, Endian.little);
      local.setUint16(4, 20, Endian.little);
      local.setUint16(6, 0x0800, Endian.little); // UTF-8
      local.setUint16(8, method, Endian.little);
      local.setUint32(14, crc, Endian.little);
      local.setUint32(18, payload.length, Endian.little);
      local.setUint32(22, rawData.length, Endian.little);
      local.setUint16(26, nameBytes.length, Endian.little);
      body.add(local.buffer.asUint8List());
      body.add(nameBytes);
      body.add(payload);

      final cd = ByteData(46);
      cd.setUint32(0, 0x02014b50, Endian.little);
      cd.setUint16(4, 20, Endian.little);
      cd.setUint16(6, 20, Endian.little);
      cd.setUint16(8, 0x0800, Endian.little);
      cd.setUint16(10, method, Endian.little);
      cd.setUint32(16, crc, Endian.little);
      cd.setUint32(20, payload.length, Endian.little);
      cd.setUint32(24, rawData.length, Endian.little);
      cd.setUint16(28, nameBytes.length, Endian.little);
      cd.setUint32(42, localOffset, Endian.little);
      central.add(cd.buffer.asUint8List());
      central.add(nameBytes);
      count++;
    }

    final cdOffset = body.length;
    final cdBytes = central.takeBytes();
    body.add(cdBytes);

    final eocd = ByteData(22);
    eocd.setUint32(0, 0x06054b50, Endian.little);
    eocd.setUint16(8, count, Endian.little);
    eocd.setUint16(10, count, Endian.little);
    eocd.setUint32(12, cdBytes.length, Endian.little);
    eocd.setUint32(16, cdOffset, Endian.little);
    body.add(eocd.buffer.asUint8List());

    return body.takeBytes();
  }

  static int _findEocd(Uint8List bytes) {
    if (bytes.length < 22) return -1;
    final minOffset = (bytes.length - 65557).clamp(0, bytes.length - 22);
    for (var i = bytes.length - 22; i >= minOffset; i--) {
      if (bytes[i] == 0x50 &&
          bytes[i + 1] == 0x4b &&
          bytes[i + 2] == 0x05 &&
          bytes[i + 3] == 0x06) {
        return i;
      }
    }
    return -1;
  }

  static String? _sanitizeEntryPath(String rawName) {
    if (rawName.contains('\x00')) {
      throw const FormatException('Chemin ZIP invalide (octet nul).');
    }
    final normalized = rawName.replaceAll('\\', '/');
    if (normalized.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
      throw FormatException('Chemin absolu interdit dans ZIP: $rawName');
    }
    final isDir = normalized.endsWith('/');
    final parts = <String>[];
    for (final seg in normalized.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        throw FormatException('Zip-Slip ("..") détecté: $rawName');
      }
      parts.add(seg);
    }
    if (parts.isEmpty || isDir) return null;
    if (parts.first == '__MACOSX') return null;
    return parts.join('/');
  }

  static int _crc32(Uint8List bytes) {
    var crc = 0xFFFFFFFF;
    for (final b in bytes) {
      crc ^= b;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xEDB88320 : crc >>> 1;
      }
    }
    return (~crc) & 0xFFFFFFFF;
  }
}
