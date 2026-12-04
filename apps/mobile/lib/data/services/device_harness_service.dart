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
