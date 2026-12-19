import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/app_database.dart';
import '../data/settings_store.dart';
import '../data/task_store.dart';
import '../logic/digest.dart';
import '../logic/reminder_times.dart';
import '../models/task.dart';

const _snoozeMinutes = 10;

// Each task owns 32 notification ids: 0-14 reminders, 15 snooze, 16-29 nudges.
const _slots = 32;
const _snoozeIndex = kMaxReminders;
const _nudgeFirst = 16;
const _nudgeDays = 14;

// The morning summary uses its own ids, one per day ahead.
const _digestFirstId = -1000;
const _digestDays = 14;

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
  Timer? _digestTimer;

  /// Summary and nudge times. Set by the app (and the background handler).
  Settings settings = const Settings();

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

  /// A stable id for each (task, slot): [_slots] ids per task.
  static int idFor(String taskId, int index) {
    var h = 0x811c9dc5;
    for (final c in taskId.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return (h & 0x03ffffff) * _slots + index;
  }

  /// Everything that should be scheduled for one task: id -> what to send.
  Map<int, _Planned> _plan(Task task, DateTime now) => {
        for (final f in upcomingFireTimes(task, now))
          idFor(task.id, f.index): _Planned(task, f.at, alarm: f.alarm),
        for (final (i, at)
            in nudgeTimes(task, now, minuteOfDay: settings.nudgeMinute, maxDays: _nudgeDays).indexed)
          idFor(task.id, _nudgeFirst + i): _Planned(task, at, nudge: true),
      };

  @override
  Future<void> sync(Task task) async {
    if (!_ready) return;
    for (var i = 0; i < _slots; i++) {
      if (i == _snoozeIndex && !(task.isDone || task.deleted)) continue;
      await _plugin.cancel(id: idFor(task.id, i));
    }
    for (final e in _plan(task, DateTime.now()).entries) {
      await _send(e.key, e.value);
    }
  }

  /// Makes the phone's scheduled notifications match all tasks. Runs at
  /// start and when settings change.
  Future<void> resyncAll(Iterable<Task> tasks) async {
    if (!_ready) return;
    final now = DateTime.now();
    final wanted = <int, _Planned>{};
    final snoozes = <int>{};
    for (final t in tasks) {
      if (!t.isDone && !t.deleted) snoozes.add(idFor(t.id, _snoozeIndex));
      wanted.addAll(_plan(t, now));
    }
    final pending = await _plugin.pendingNotificationRequests();
    for (final p in pending) {
      final isDigest = p.id <= _digestFirstId && p.id > _digestFirstId - _digestDays;
      if (!wanted.containsKey(p.id) && !snoozes.contains(p.id) && !isDigest) {
        await _plugin.cancel(id: p.id);
      }
    }
    for (final e in wanted.entries) {
      await _send(e.key, e.value);
    }
    await syncDigest(tasks);
  }

  @override
  void tasksChanged(Iterable<Task> all) {
    final snapshot = all.toList();
    _digestTimer?.cancel();
    _digestTimer = Timer(const Duration(milliseconds: 400), () => syncDigest(snapshot));
  }

  /// Schedules the next two weeks of morning summaries with what each day
  /// would show. Rescheduled whenever tasks change, so they stay current.
  Future<void> syncDigest(Iterable<Task> tasks) async {
    if (!_ready) return;
    _digestTimer?.cancel();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final m = settings.digestMinute;
    for (var d = 0; d < _digestDays; d++) {
      final id = _digestFirstId - d;
      await _plugin.cancel(id: id);
      if (!settings.digestOn) continue;
      final at = DateTime(today.year, today.month, today.day + d, m ~/ 60, m % 60);
      if (!at.isAfter(now)) continue;
      final digest = buildDigest(tasks, at);
      if (digest == null) continue;
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'digest',
            'Morning summary',
            channelDescription: "Each morning: what's due today and what's pending",
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(
              digest.lines.join('\n'),
              contentTitle: digest.title,
              summaryText: digest.summary,
            ),
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        title: digest.title,
        body: digest.lines.take(3).join(' · '),
      );
    }
  }

  /// Settings screen helpers: a reminder now, or an alarm in 10 seconds.
  Future<void> test({required bool alarm}) async {
    final now = DateTime.now();
    final fake = Task(
      id: 'test-notification',
      title: alarm ? 'Test alarm' : 'Test reminder',
      notes: alarm ? 'Lock your phone to see it full screen' : '',
      createdAt: now,
      updatedAt: now,
    );
    await _send(
      idFor(fake.id, 0),
      _Planned(fake, now.add(Duration(seconds: alarm ? 10 : 2)), alarm: alarm),
    );
  }

  /// Rings / reminds again in 10 minutes.
  Future<void> snooze(Task task, {required bool alarm}) => _send(
        idFor(task.id, _snoozeIndex),
        _Planned(task, DateTime.now().add(const Duration(minutes: _snoozeMinutes)), alarm: alarm),
      );

  Future<void> cancel(int id) => _plugin.cancel(id: id);

  Future<void> _send(int id, _Planned p) async {
    final details = NotificationDetails(
      android: p.nudge ? _nudgeDetails : _details(p.task, alarm: p.alarm),
    );
    final body = p.nudge ? nudgeBody(p.task, p.at) : notificationBody(p.task, p.at);
    final payload = NotificationPayload(p.task.id, alarm: p.alarm).encode();
    final when = tz.TZDateTime.from(p.at, tz.local);
    try {
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: when,
        notificationDetails: details,
        androidScheduleMode:
            p.alarm ? AndroidScheduleMode.alarmClock : AndroidScheduleMode.exactAllowWhileIdle,
        title: p.task.title,
        body: body,
        payload: payload,
      );
    } on Object {
      // Exact alarms not allowed: fall back to roughly-on-time.
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: when,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: p.task.title,
        body: body,
        payload: payload,
      );
    }
  }

  static const _nudgeDetails = AndroidNotificationDetails(
    'nudges',
    'Pending nudges',
    channelDescription: 'A daily nudge for tasks that are pending',
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
    category: AndroidNotificationCategory.reminder,
    actions: [_doneAction],
  );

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

class _Planned {
  _Planned(this.task, this.at, {this.alarm = false, this.nudge = false});
  final Task task;
  final DateTime at;
  final bool alarm;
  final bool nudge;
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
  final db = await AppDatabase.open();
  notifications.settings = await SettingsStore(db).load();
  final store = TaskStore(db, reminders: notifications);
  await store.load();
  final task = store.byId(p.taskId);
  if (task == null) return;

  if (r.actionId == 'done' && !task.isDone) {
    await store.toggleDone(task);
  } else if (r.actionId == 'snooze') {
    await notifications.snooze(task, alarm: p.alarm);
  }
  await notifications.syncDigest(store.tasks);
}
