import 'package:flutter/services.dart';

/// Current Android runtime permissions relevant to the Local Phone Harness.
class DevicePermissionsStatus {
  const DevicePermissionsStatus({
    this.storageAllFiles = false,
    this.calendarRead = false,
    this.calendarWrite = false,
    this.microphone = false,
    this.notifications = false,
    this.isDefaultAssistant = false,
  });

  factory DevicePermissionsStatus.fromMap(Map<dynamic, dynamic>? raw) {
    if (raw == null) return const DevicePermissionsStatus();
    return DevicePermissionsStatus(
      storageAllFiles: raw['storageAllFiles'] == true,
      calendarRead: raw['calendarRead'] == true,
      calendarWrite: raw['calendarWrite'] == true,
      microphone: raw['microphone'] == true,
      notifications: raw['notifications'] == true,
      isDefaultAssistant: raw['isDefaultAssistant'] == true,
    );
  }

  final bool storageAllFiles;
  final bool calendarRead;
  final bool calendarWrite;
  final bool microphone;
  final bool notifications;
  final bool isDefaultAssistant;
}

/// Dart interface to [DeviceHarnessBridge] (`com.noklyr.app/device_harness`)
/// for device telemetry/security audit, installed apps, user storage files,
/// and Android Calendar access.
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
    return _channel.invokeMethod<dynamic>(method, args);
  }

  Future<DevicePermissionsStatus> getPermissionsStatus() async {
    try {
      final raw = await _call('getPermissionsStatus');
      return DevicePermissionsStatus.fromMap(raw as Map<dynamic, dynamic>?);
    } on MissingPluginException {
      return const DevicePermissionsStatus();
    } catch (_) {
      return const DevicePermissionsStatus();
    }
  }

  Future<void> requestStorageAllFiles() async {
    try {
      await _call('requestStorageAllFiles');
    } on MissingPluginException {
      // Non-Android / unit tests.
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
    }
    return (read: false, write: false);
  }

  Future<void> openDefaultAssistantSettings() async {
    try {
      await _call('openDefaultAssistantSettings');
    } on MissingPluginException {
      // Non-Android / unit tests.
    }
  }

  Future<Map<String, dynamic>> getDeviceAudit() async {
    final raw = await _call('getDeviceAudit');
    return Map<String, dynamic>.from((raw as Map?) ?? const {});
  }

  Future<List<Map<String, dynamic>>> listInstalledApps({
    bool includeSystem = false,
    String query = '',
    int limit = 60,
  }) async {
    final raw = await _call('listInstalledApps', {
      'includeSystem': includeSystem,
      'query': query,
      'limit': limit,
    });
    if (raw is! List) return const [];
    return [for (final item in raw.whereType<Map>()) Map<String, dynamic>.from(item)];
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
