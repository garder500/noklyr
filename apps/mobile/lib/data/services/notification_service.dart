import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Local-first Android notification engine for Noklyr reminders & background loop alerts.
class NotificationService {
  NotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    this._enabled = true,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const _channelId = 'noklyr_automations';
  static const _channelName = 'Noklyr Reminders & Loops';
  static const _channelDesc =
      'Local reminders, SSH health alerts, and scheduled AI assistant runs.';

  final FlutterLocalNotificationsPlugin _plugin;
  final bool _enabled;
  bool _initialized = false;

  Future<void> initialize() async {
    if (!_enabled || _initialized) return;
    tzdata.initializeTimeZones();

    if (!Platform.isAndroid) {
      _initialized = true;
      return;
    }

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidSettings);
    await _plugin.initialize(settings: settings);

    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();

    _initialized = true;
  }

  Future<void> showNow({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!_enabled || !Platform.isAndroid) return;
    if (!_initialized) await initialize();

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }

  Future<void> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
  }) async {
    if (!_enabled || !Platform.isAndroid) return;
    if (!_initialized) await initialize();

    final target = scheduledAt.isAfter(DateTime.now())
        ? scheduledAt
        : DateTime.now().add(const Duration(seconds: 5));

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(target.toUtc(), tz.UTC),
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  Future<void> cancel(int id) async {
    if (!_enabled || !Platform.isAndroid) return;
    await _plugin.cancel(id: id);
  }
}
