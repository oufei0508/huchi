import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../app/app_state.dart';
import '../models/reminders.dart';
import 'day_boundary.dart';

/// One daily notification.
typedef DailyReminder = ({int id, int minutes, String title, String body});

/// Talks to the platform notification system.
abstract interface class ReminderScheduler {
  /// False on platforms without scheduled notifications here (desktop).
  bool get supported;

  /// Asks for notification permission (Android 13+). True when granted.
  Future<bool> requestPermission();

  /// Replaces every reminder with [items], repeating daily in [timeZone].
  Future<void> apply(List<DailyReminder> items, String timeZone);
}

/// Android: daily notifications via flutter_local_notifications. Inexact
/// timing (Android may deliver a few minutes late) so no exact-alarm
/// permission is needed; the plugin re-schedules after a reboot.
class LocalNotificationScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  @override
  bool get supported => Platform.isAndroid;

  Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _ready = true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> requestPermission() async {
    if (!supported) return false;
    await _init();
    return await _android?.requestNotificationsPermission() ?? true;
  }

  @override
  Future<void> apply(List<DailyReminder> items, String timeZone) async {
    if (!supported) return;
    await _init();
    for (final k in ReminderKind.values) {
      await _plugin.cancel(id: k.id);
    }
    final location = DayClock.locationOf(timeZone);
    final now = tz.TZDateTime.now(location);
    for (final r in items) {
      var at = tz.TZDateTime(location, now.year, now.month, now.day, r.minutes ~/ 60, r.minutes % 60);
      if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: at,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'huchi_reminders',
            '記錄提醒',
            channelDescription: '提醒記錄三餐與體重',
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }
  }
}

/// Keeps the scheduled notifications in line with the settings: whenever
/// the reminder times, the persona's names or the time zone change, every
/// reminder is scheduled again.
class ReminderService extends ChangeNotifier {
  ReminderService({required this.state, required this.scheduler});

  final AppState state;
  final ReminderScheduler scheduler;
  String? _applied;

  bool get supported => scheduler.supported;

  static List<DailyReminder> itemsFor(AppState s) {
    final p = s.settings.persona;
    final r = s.settings.reminders;
    return [
      for (final k in ReminderKind.values)
        if (r.isOn(k))
          (id: k.id, minutes: r.minutesOf(k), title: '${p.name}提醒你', body: p.fill(k.message)),
    ];
  }

  void start() {
    state.addListener(_sync);
    _sync();
  }

  void _sync() {
    if (!scheduler.supported) return;
    final items = itemsFor(state);
    final signature = '${state.settings.timeZone}|${items.map((i) => '${i.id}@${i.minutes}:${i.title}:${i.body}').join(';')}';
    if (signature == _applied) return;
    _applied = signature;
    scheduler.apply(items, state.settings.timeZone).catchError((Object e) {
      _applied = null; // try again on the next change
      debugPrint('reminder scheduling failed: $e');
    });
  }

  /// Turns one reminder on or off. Turning on asks for notification
  /// permission first; returns false when it was refused.
  Future<bool> set(ReminderKind kind, {required bool on, int? minutes}) async {
    if (on && !await scheduler.requestPermission()) return false;
    final r = state.settings.reminders.set(kind, on ? (minutes ?? state.settings.reminders.minutesOf(kind)) : null);
    await state.saveSettings(state.settings.copyWith(reminders: r));
    return true;
  }

  @override
  void dispose() {
    state.removeListener(_sync);
    super.dispose();
  }
}
