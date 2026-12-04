import 'dart:io';

import 'package:flutter/services.dart';

/// Permission domains exposed by the Play-Store-compliant Phone Harness.
/// Non-private domains (`audit`, `system`, `vision`) are active by default;
/// private domains (`files`, `calendar`, `contacts`, `location`) activate
/// automatically once the user grants the corresponding OS permission / SAF
/// folder (unless toggled off in Vault).
enum DeviceHarnessDomain {
  audit('audit', 'Audit système', 'État OS, batterie, RAM, réseau VPN', false),
  files(
    'files',
    'Fichiers (SAF)',
    'Dossiers choisis via le sélecteur Android',
    true,
  ),
  calendar(
    'calendar',
    'Calendrier',
    'Lecture, recherche, créneaux et événements',
    true,
  ),
  contacts(
    'contacts',
    'Contacts',
    'Recherche et fiche contact (ContactsContract)',
    true,
  ),
  location(
    'location',
    'Localisation GPS',
    'Position avant-plan et adresse / ville',
    true,
  ),
  system(
    'system',
    'Actions système',
    'Alarmes, minuteur, torche, volume, presse-papier, intents',
    false,
  ),
  vision(
    'vision',
    'Vision / OCR & QR',
    'OCR local, lecture/génération QR, entités ML Kit',
    false,
  );

  const DeviceHarnessDomain(
    this.key,
    this.label,
    this.description,
    this.isPrivate,
  );

  final String key;
  final String label;
  final String description;
  final bool isPrivate;
}

/// Persisted Storage Access Framework (SAF) directory grant.
class SafFolderGrant {
  const SafFolderGrant({
    required this.uri,
    required this.label,
    this.docId = '',
    this.writable = false,
  });

  factory SafFolderGrant.fromMap(Map<dynamic, dynamic> raw) {
    return SafFolderGrant(
      uri: raw['uri']?.toString() ?? '',
      label: raw['label']?.toString() ?? 'Dossier',
      docId: raw['docId']?.toString() ?? '',
      writable: raw['writable'] == true,
    );
  }

  final String uri;
  final String label;
  final String docId;
  final bool writable;
}

/// Current Android runtime permissions & domain toggles for the Phone Harness.
class DevicePermissionsStatus {
  const DevicePermissionsStatus({
    this.safFolders = const [],
    this.calendarRead = false,
    this.calendarWrite = false,
    this.contactsRead = false,
    this.contactsWrite = false,
    this.location = false,
    this.microphone = false,
    this.camera = false,
    this.notifications = false,
    this.isDefaultAssistant = false,
    this.domainOverrides = const {},
  });

  factory DevicePermissionsStatus.fromMap(Map<dynamic, dynamic>? raw) {
    if (raw == null) return const DevicePermissionsStatus();
    final rawFolders = raw['safFolders'];
    final folders = rawFolders is List
        ? [
            for (final item in rawFolders.whereType<Map>())
              SafFolderGrant.fromMap(item),
          ]
        : const <SafFolderGrant>[];

    final rawOverrides = raw['domainOverrides'];
    final overrides = <String, bool>{};
    if (rawOverrides is Map) {
      for (final entry in rawOverrides.entries) {
        final k = entry.key?.toString();
        if (k != null && k.isNotEmpty) {
          overrides[k] = entry.value == true;
        }
      }
    }

    return DevicePermissionsStatus(
      safFolders: folders,
      calendarRead: raw['calendarRead'] == true,
      calendarWrite: raw['calendarWrite'] == true,
      contactsRead: raw['contactsRead'] == true,
      contactsWrite: raw['contactsWrite'] == true,
      location: raw['location'] == true,
      microphone: raw['microphone'] == true,
      camera: raw['camera'] == true,
      notifications: raw['notifications'] == true,
      isDefaultAssistant: raw['isDefaultAssistant'] == true,
      domainOverrides: overrides,
    );
  }

  final List<SafFolderGrant> safFolders;
  final bool calendarRead;
  final bool calendarWrite;
  final bool contactsRead;
  final bool contactsWrite;
  final bool location;
  final bool microphone;
  final bool camera;
  final bool notifications;
  final bool isDefaultAssistant;
  final Map<String, bool> domainOverrides;

  bool isUserEnabled(DeviceHarnessDomain domain) =>
      domainOverrides[domain.key] ?? true;

  bool hasPermissionFor(DeviceHarnessDomain domain) => switch (domain) {
        DeviceHarnessDomain.audit => true,
        DeviceHarnessDomain.system => true,
        DeviceHarnessDomain.vision => true,
        DeviceHarnessDomain.files => safFolders.isNotEmpty,
        DeviceHarnessDomain.calendar => calendarRead,
        DeviceHarnessDomain.contacts => contactsRead,
        DeviceHarnessDomain.location => location,
      };

  bool isDomainActive(DeviceHarnessDomain domain) =>
      isUserEnabled(domain) && hasPermissionFor(domain);
}

/// Dart interface to [DeviceHarnessBridge] (`com.noklyr.app/device_harness`)
/// for device telemetry/security audit, scoped SAF multi-folder storage,
/// Android Calendar, and modular domain preferences.
class DeviceHarnessService {
  DeviceHarnessService({
    MethodChannel? channel,
    this.invoker,
  }) : _channel = channel ?? const MethodChannel('com.noklyr.app/device_harness');

  final MethodChannel _channel;
  final Future<dynamic> Function(String method, Map<String, dynamic>? args)?
      invoker;

  Future<dynamic> _call(String method, [Map<String, dynamic>? args]) async {
    final fn = invoker;
    if (fn != null) return fn(method, args);
    if (!Platform.isAndroid) {
      throw UnsupportedError('DeviceHarness requires Android');
    }
    return _channel.invokeMethod<dynamic>(method, args);
  }

  Future<DevicePermissionsStatus> getPermissionsStatus() async {
    try {
      final raw = await _call('getPermissionsStatus');
      return DevicePermissionsStatus.fromMap(raw as Map<dynamic, dynamic>?);
    } on MissingPluginException {
      return const DevicePermissionsStatus();
    } on UnsupportedError {
      return const DevicePermissionsStatus();
    } catch (_) {
      return const DevicePermissionsStatus();
    }
  }

  Future<DevicePermissionsStatus> setDomainEnabled(
    DeviceHarnessDomain domain,
    bool enabled,
  ) async {
    try {
      final raw = await _call('setDomainEnabled', {
        'domain': domain.key,
        'enabled': enabled,
      });
      return DevicePermissionsStatus.fromMap(raw as Map<dynamic, dynamic>?);
    } on MissingPluginException {
      return DevicePermissionsStatus(domainOverrides: {domain.key: enabled});
    } on UnsupportedError {
      return DevicePermissionsStatus(domainOverrides: {domain.key: enabled});
    }
  }

  Future<DevicePermissionsStatus> pickSafFolder() async {
    try {
      final raw = await _call('pickSafFolder');
      return DevicePermissionsStatus.fromMap(raw as Map<dynamic, dynamic>?);
    } on MissingPluginException {
      return const DevicePermissionsStatus();
    } on UnsupportedError {
      return const DevicePermissionsStatus();
    }
  }

  Future<DevicePermissionsStatus> removeSafFolder(String uri) async {
    try {
      final raw = await _call('removeSafFolder', {'uri': uri});
      return DevicePermissionsStatus.fromMap(raw as Map<dynamic, dynamic>?);
    } on MissingPluginException {
      return const DevicePermissionsStatus();
    } on UnsupportedError {
      return const DevicePermissionsStatus();
    }
  }

  Future<List<Map<String, dynamic>>> listSafFolders() async {
    try {
      final raw = await _call('listSafFolders');
      if (raw is! List) return const [];
      return [
        for (final item in raw.whereType<Map>()) Map<String, dynamic>.from(item),
      ];
    } on MissingPluginException {
      return const [];
    } on UnsupportedError {
      return const [];
    }
  }

  Future<({bool read, bool write})> requestCalendarPermissions() async {
    try {
      final raw = await _call('requestCalendarPermissions');
      if (raw is Map) {
        return (read: raw['read'] == true, write: raw['write'] == true);
      }
    } on MissingPluginException {
      // Non-Android / unit tests.
    } on UnsupportedError {
      // Non-Android / unit tests.
    }
    return (read: false, write: false);
  }

  Future<({bool read, bool write})> requestContactsPermissions() async {
    try {
      final raw = await _call('requestContactsPermissions');
      if (raw is Map) {
        return (read: raw['read'] == true, write: raw['write'] == true);
      }
    } on MissingPluginException {
      // Non-Android / unit tests.
    } on UnsupportedError {
      // Non-Android / unit tests.
    }
    return (read: false, write: false);
  }

  Future<bool> requestLocationPermission() async {
    try {
      final raw = await _call('requestLocationPermission');
      if (raw is Map) {
        return raw['granted'] == true;
      }
    } on MissingPluginException {
      // Non-Android / unit tests.
    } on UnsupportedError {
      // Non-Android / unit tests.
    }
    return false;
  }

  Future<void> openDefaultAssistantSettings() async {
    try {
      await _call('openDefaultAssistantSettings');
    } on MissingPluginException {
      // Non-Android / unit tests.
    } on UnsupportedError {
      // Non-Android / unit tests.
    }
  }

  Future<Map<String, dynamic>> getDeviceAudit() async {
    final raw = await _call('getDeviceAudit');
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> listFiles({
    String path = '',
    int maxEntries = 80,
  }) async {
    final raw = await _call('listFiles', {
      'path': path,
      'maxEntries': maxEntries,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<List<Map<String, dynamic>>> searchFiles({
    String rootPath = '',
    String query = '',
    String extension = '',
    int minSizeBytes = 0,
    int limit = 40,
  }) async {
    final raw = await _call('searchFiles', {
      'rootPath': rootPath,
      'query': query,
      'extension': extension,
      'minSizeBytes': minSizeBytes,
      'limit': limit,
    });
    if (raw is! List) return const [];
    return [for (final item in raw.whereType<Map>()) Map<String, dynamic>.from(item)];
  }

  Future<Map<String, dynamic>> readTextFile({
    required String path,
    int maxChars = 16000,
  }) async {
    final raw = await _call('readTextFile', {
      'path': path,
      'maxChars': maxChars,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> writeTextFile({
    required String path,
    required String content,
    bool append = false,
  }) async {
    final raw = await _call('writeTextFile', {
      'path': path,
      'content': content,
      'append': append,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<List<Map<String, dynamic>>> listCalendars() async {
    final raw = await _call('listCalendars');
    if (raw is! List) return const [];
    return [for (final item in raw.whereType<Map>()) Map<String, dynamic>.from(item)];
  }

  Future<List<Map<String, dynamic>>> listCalendarEvents({
    required int startMs,
    required int endMs,
    int limit = 50,
  }) async {
    final raw = await _call('listCalendarEvents', {
      'startMs': startMs,
      'endMs': endMs,
      'limit': limit,
    });
    if (raw is! List) return const [];
    return [for (final item in raw.whereType<Map>()) Map<String, dynamic>.from(item)];
  }

  Future<Map<String, dynamic>> createCalendarEvent({
    int? calendarId,
    required String title,
    required int startMs,
    int? endMs,
    String description = '',
    String location = '',
    bool allDay = false,
    int? reminderMinutes,
  }) async {
    final raw = await _call('createCalendarEvent', {
      'calendarId': calendarId,
      'title': title,
      'startMs': startMs,
      'endMs': endMs,
      'description': description,
      'location': location,
      'allDay': allDay,
      'reminderMinutes': reminderMinutes,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<List<Map<String, dynamic>>> searchCalendarEvents({
    String query = '',
    required int startMs,
    required int endMs,
    int limit = 40,
  }) async {
    final raw = await _call('searchCalendarEvents', {
      'query': query,
      'startMs': startMs,
      'endMs': endMs,
      'limit': limit,
    });
    if (raw is! List) return const [];
    return [for (final item in raw.whereType<Map>()) Map<String, dynamic>.from(item)];
  }

  Future<Map<String, dynamic>> updateCalendarEvent({
    required int eventId,
    String? title,
    int? startMs,
    int? endMs,
    String? description,
    String? location,
  }) async {
    final raw = await _call('updateCalendarEvent', {
      'eventId': eventId,
      'title': title,
      'startMs': startMs,
      'endMs': endMs,
      'description': description,
      'location': location,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> deleteCalendarEvent({
    required int eventId,
  }) async {
    final raw = await _call('deleteCalendarEvent', {'eventId': eventId});
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<List<Map<String, dynamic>>> searchContacts({
    String query = '',
    int limit = 25,
  }) async {
    final raw = await _call('searchContacts', {
      'query': query,
      'limit': limit,
    });
    if (raw is! List) return const [];
    return [for (final item in raw.whereType<Map>()) Map<String, dynamic>.from(item)];
  }

  Future<Map<String, dynamic>> upsertContact({
    int? contactId,
    String displayName = '',
    String? phone,
    String? email,
    String? organization,
    String? note,
  }) async {
    final raw = await _call('upsertContact', {
      'contactId': contactId,
      'displayName': displayName,
      'phone': phone,
      'email': email,
      'organization': organization,
      'note': note,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> getCurrentLocation() async {
    final raw = await _call('getCurrentLocation');
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> readClipboard() async {
    final raw = await _call('readClipboard');
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> writeClipboard(String text) async {
    final raw = await _call('writeClipboard', {'text': text});
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> setAlarm({
    required int hour,
    required int minutes,
    String message = 'Alarme Noklyr',
    List<int>? days,
  }) async {
    final raw = await _call('setAlarm', {
      'hour': hour,
      'minutes': minutes,
      'message': message,
      'days': ?days,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> setTimer({
    required int seconds,
    String message = 'Minuteur Noklyr',
  }) async {
    final raw = await _call('setTimer', {
      'seconds': seconds,
      'message': message,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> setFlashlight(bool enabled) async {
    final raw = await _call('setFlashlight', {'enabled': enabled});
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> setVolume({
    required String stream,
    required int percent,
  }) async {
    final raw = await _call('setVolume', {
      'stream': stream,
      'percent': percent,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> openAction({
    required String kind,
    required String target,
    String subject = '',
    String body = '',
  }) async {
    final raw = await _call('openAction', {
      'kind': kind,
      'target': target,
      'subject': subject,
      'body': body,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<Map<String, dynamic>> visionOcr({
    required String path,
    String script = 'latin',
  }) async {
    final raw = await _call('visionOcr', {
      'path': path,
      'script': script,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<List<Map<String, dynamic>>> visionScanQr({
    required String path,
  }) async {
    final raw = await _call('visionScanQr', {'path': path});
    if (raw is! List) return const [];
    return [for (final item in raw.whereType<Map>()) Map<String, dynamic>.from(item)];
  }

  Future<List<Map<String, dynamic>>> visionExtractEntities({
    required String text,
  }) async {
    final raw = await _call('visionExtractEntities', {'text': text});
    if (raw is! List) return const [];
    return [for (final item in raw.whereType<Map>()) Map<String, dynamic>.from(item)];
  }

  Future<Map<String, dynamic>> visionGenerateQr({
    required String content,
    int size = 512,
    String? outputPath,
  }) async {
    final raw = await _call('visionGenerateQr', {
      'content': content,
      'size': size,
      'outputPath': outputPath,
    });
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  /// Computes free availability slots within daily working hours [dayStartHour..dayEndHour]
  /// between [rangeStart] and [rangeEnd], subtracting non-all-day [busyEvents].
  static List<Map<String, dynamic>> computeFreeSlots({
    required DateTime rangeStart,
    required DateTime rangeEnd,
    required List<Map<String, dynamic>> busyEvents,
    int minDurationMinutes = 30,
    int dayStartHour = 8,
    int dayEndHour = 20,
    int limit = 20,
  }) {
    if (!rangeEnd.isAfter(rangeStart) || dayEndHour <= dayStartHour) {
      return const [];
    }
    final minMs = minDurationMinutes.clamp(5, 720) * 60 * 1000;
    final busyIntervals = <({int start, int end})>[];
    for (final ev in busyEvents) {
      if (ev['allDay'] == true) continue;
      final s = (ev['startMs'] as num?)?.toInt();
      final e = (ev['endMs'] as num?)?.toInt();
      if (s != null && e != null && e > s) {
        busyIntervals.add((start: s, end: e));
      }
    }
    busyIntervals.sort((a, b) => a.start.compareTo(b.start));

    final slots = <Map<String, dynamic>>[];
    final startDay = DateTime(rangeStart.year, rangeStart.month, rangeStart.day);
    final endDay = DateTime(rangeEnd.year, rangeEnd.month, rangeEnd.day);
    var day = startDay;

    while (!day.isAfter(endDay) && slots.length < limit) {
      final rawWinStart = DateTime(day.year, day.month, day.day, dayStartHour);
      final rawWinEnd = DateTime(day.year, day.month, day.day, dayEndHour);
      final winStartMs = rawWinStart.isBefore(rangeStart)
          ? rangeStart.millisecondsSinceEpoch
          : rawWinStart.millisecondsSinceEpoch;
      final winEndMs = rawWinEnd.isAfter(rangeEnd)
          ? rangeEnd.millisecondsSinceEpoch
          : rawWinEnd.millisecondsSinceEpoch;

      if (winEndMs - winStartMs >= minMs) {
        // Clip & merge overlapping busy intervals within today's window.
        final merged = <({int start, int end})>[];
        for (final iv in busyIntervals) {
          if (iv.end <= winStartMs || iv.start >= winEndMs) continue;
          final s = iv.start < winStartMs ? winStartMs : iv.start;
          final e = iv.end > winEndMs ? winEndMs : iv.end;
          if (merged.isEmpty || s > merged.last.end) {
            merged.add((start: s, end: e));
          } else if (e > merged.last.end) {
            merged[merged.length - 1] = (start: merged.last.start, end: e);
          }
        }

        var cursor = winStartMs;
        for (final iv in merged) {
          if (slots.length >= limit) break;
          if (iv.start - cursor >= minMs) {
            final gap = iv.start - cursor;
            slots.add({
              'startIso':
                  DateTime.fromMillisecondsSinceEpoch(cursor).toIso8601String(),
              'endIso': DateTime.fromMillisecondsSinceEpoch(
                iv.start,
              ).toIso8601String(),
              'durationMinutes': (gap / 60000).floor(),
            });
          }
          if (iv.end > cursor) cursor = iv.end;
        }
        if (slots.length < limit && winEndMs - cursor >= minMs) {
          final gap = winEndMs - cursor;
          slots.add({
            'startIso':
                DateTime.fromMillisecondsSinceEpoch(cursor).toIso8601String(),
            'endIso':
                DateTime.fromMillisecondsSinceEpoch(winEndMs).toIso8601String(),
            'durationMinutes': (gap / 60000).floor(),
          });
        }
      }
      day = DateTime(day.year, day.month, day.day + 1);
    }

    return slots;
  }

  /// Parses ISO-8601 datetime strings (or epoch ms numbers/strings) into
  /// local epoch milliseconds for Android CalendarContract queries/inserts.
  static int? parseIsoToEpochMs(dynamic value) {
    if (value == null) return null;
    if (value is num) {
      final n = value.toInt();
      return n > 100000000000 ? n : n * 1000;
    }
    final s = value.toString().trim();
    if (s.isEmpty) return null;
    final numeric = int.tryParse(s);
    if (numeric != null) {
      return numeric > 100000000000 ? numeric : numeric * 1000;
    }
    return DateTime.tryParse(s)?.millisecondsSinceEpoch;
  }
}
