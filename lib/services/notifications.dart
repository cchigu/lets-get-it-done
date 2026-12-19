import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/app_database.dart';
import '../data/task_store.dart';
import '../logic/reminder_times.dart';
import '../models/task.dart';

const _snoozeMinutes = 10;
const _snoozeIndex = kMaxReminders; // last slot of each task's 16 ids
const _defaultAlarmUri = 'content://settings/system/alarm_alert';

/// What a notification carries so a tap or button knows which task it's for.
class NotificationPayload {
  NotificationPayload(this.taskId, {this.alarm = false});
  final String taskId;
  final bool alarm;

  String encode() => jsonEncode({'task': taskId, 'alarm': alarm});

  static NotificationPayload? decode(String? s) {
    if (s == null || s.isEmpty) return null;
    try {
      final m = jsonDecode(s) as Map<String, dynamic>;
      return NotificationPayload(m['task'] as String, alarm: m['alarm'] == true);
    } on Object {
      return null;
    }
  }
}

/// An alarm the app should show full screen.
class AlarmEvent {
  AlarmEvent(this.taskId, this.notificationId);
  final String taskId;
  final int? notificationId;
}

/// Schedules each task's reminders as Android notifications.
class Notifications implements ReminderSync {
  Notifications._();
  static final instance = Notifications._();

  final _plugin = FlutterLocalNotificationsPlugin();
  final _alarms = StreamController<AlarmEvent>.broadcast();
  bool _ready = false;

  /// Fires when an alarm notification is tapped or goes full screen.
  Stream<AlarmEvent> get alarms => _alarms.stream;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final local = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(local.identifier));
    } on Object {
      // Keep UTC; times are converted from the phone's local DateTime anyway.
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_notification'),
      ),
      onDidReceiveNotificationResponse: _onTap,
      onDidReceiveBackgroundNotificationResponse: onNotificationActionInBackground,
    );
    _ready = true;
  }

  /// If the app was opened by an alarm (e.g. full screen on the lock screen).
  Future<AlarmEvent?> launchAlarm() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    final r = details.notificationResponse;
    final p = NotificationPayload.decode(r?.payload);
    if (p == null || !p.alarm) return null;
    return AlarmEvent(p.taskId, r?.id);
  }

  void _onTap(NotificationResponse r) {
    final p = NotificationPayload.decode(r.payload);
    if (p != null && p.alarm) _alarms.add(AlarmEvent(p.taskId, r.id));
  }

  /// Asks for what reminders need. Returns false if notifications are off.
  Future<bool> ensurePermissions({required bool alarm}) async {
    final android = _android;
    if (android == null) return true;
    final allowed = await android.requestNotificationsPermission() ?? true;
    if (!(await android.canScheduleExactNotifications() ?? true)) {
      await android.requestExactAlarmsPermission();
    }
    if (alarm) await android.requestFullScreenIntentPermission();
    return allowed;
  }

  /// A stable id for each (task, reminder slot): 16 slots per task.
  static int idFor(String taskId, int index) {
    var h = 0x811c9dc5;
    for (final c in taskId.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return (h & 0x07ffffff) * 16 + index;
  }

  @override
  Future<void> sync(Task task) async {
    if (!_ready) return;
    for (var i = 0; i < kMaxReminders; i++) {
      await _plugin.cancel(id: idFor(task.id, i));
    }
    if (task.isDone || task.deleted) {
      await _plugin.cancel(id: idFor(task.id, _snoozeIndex));
    }
    for (final f in upcomingFireTimes(task, DateTime.now())) {
      await _schedule(task, idFor(task.id, f.index), f.at, alarm: f.alarm);
    }
  }

  /// Makes the phone's scheduled notifications match all tasks. Runs at start.
  Future<void> resyncAll(Iterable<Task> tasks) async {
    if (!_ready) return;
    final now = DateTime.now();
    final wanted = <int, (Task, FireTime)>{};
    final known = <int>{};
    for (final t in tasks) {
      for (var i = 0; i <= _snoozeIndex; i++) {
        known.add(idFor(t.id, i));
      }
      for (final f in upcomingFireTimes(t, now)) {
        wanted[idFor(t.id, f.index)] = (t, f);
      }
    }
    final pending = await _plugin.pendingNotificationRequests();
    for (final p in pending) {
      final isSnooze = p.id % 16 == _snoozeIndex && known.contains(p.id);
      if (!wanted.containsKey(p.id) && !isSnooze) await _plugin.cancel(id: p.id);
    }
    for (final e in wanted.entries) {
      await _schedule(e.value.$1, e.key, e.value.$2.at, alarm: e.value.$2.alarm);
    }
  }

  /// Rings / reminds again in 10 minutes.
  Future<void> snooze(Task task, {required bool alarm}) => _schedule(
        task,
        idFor(task.id, _snoozeIndex),
        DateTime.now().add(const Duration(minutes: _snoozeMinutes)),
        alarm: alarm,
      );

  Future<void> cancel(int id) => _plugin.cancel(id: id);

  Future<void> _schedule(Task task, int id, DateTime at, {required bool alarm}) async {
    try {
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: NotificationDetails(android: _details(task, alarm: alarm)),
        androidScheduleMode: alarm
            ? AndroidScheduleMode.alarmClock
            : AndroidScheduleMode.exactAllowWhileIdle,
        title: task.title,
        body: notificationBody(task, at),
        payload: NotificationPayload(task.id, alarm: alarm).encode(),
      );
    } on Object {
      // Exact alarms not allowed: fall back to roughly-on-time.
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: NotificationDetails(android: _details(task, alarm: alarm)),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: task.title,
        body: notificationBody(task, at),
        payload: NotificationPayload(task.id, alarm: alarm).encode(),
      );
    }
  }

  static const _doneAction = AndroidNotificationAction('done', 'Done');
  static const _snoozeAction = AndroidNotificationAction('snooze', 'Snooze $_snoozeMinutes min');
  static const _dismissAction = AndroidNotificationAction('dismiss', 'Dismiss');

  AndroidNotificationDetails _details(Task task, {required bool alarm}) {
    if (!alarm) {
      return const AndroidNotificationDetails(
        'reminders',
        'Reminders',
        channelDescription: 'Task reminders',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        actions: [_doneAction, _snoozeAction],
      );
    }
    // Android fixes a channel's sound when it's created, so each tone gets
    // its own channel.
    final tone = task.alarmTone ?? _defaultAlarmUri;
    return AndroidNotificationDetails(
      'alarm_${idFor(tone, 0)}',
      'Alarm · ${task.alarmToneTitle ?? 'Default tone'}',
      channelDescription: 'Alarm reminders that ring until you respond',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      sound: UriAndroidNotificationSound(tone),
      playSound: true,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 800, 600, 800, 600, 800]),
      fullScreenIntent: true,
      ongoing: true,
      autoCancel: false,
      visibility: NotificationVisibility.public,
      timeoutAfter: 10 * 60 * 1000, // stop ringing after 10 minutes
      additionalFlags: Int32List.fromList([4]), // FLAG_INSISTENT: keep ringing
      actions: const [_doneAction, _snoozeAction, _dismissAction],
    );
  }
}

/// Done / Snooze tapped on a notification while the app may not be running.
/// Runs in a background isolate, so it opens its own database connection.
@pragma('vm:entry-point')
Future<void> onNotificationActionInBackground(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  final p = NotificationPayload.decode(r.payload);
  if (p == null || r.actionId == null || r.actionId == 'dismiss') return;

  final notifications = Notifications.instance;
  await notifications.init();
  final store = TaskStore(await AppDatabase.open(), reminders: notifications);
  await store.load();
  final task = store.byId(p.taskId);
  if (task == null) return;

  if (r.actionId == 'done' && !task.isDone) {
    await store.toggleDone(task);
  } else if (r.actionId == 'snooze') {
    await notifications.snooze(task, alarm: p.alarm);
  }
}
