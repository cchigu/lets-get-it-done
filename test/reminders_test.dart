import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/data/app_database.dart';
import 'package:lets_get_it_done/data/task_store.dart';
import 'package:lets_get_it_done/logic/labels.dart';
import 'package:lets_get_it_done/logic/reminder_times.dart';
import 'package:lets_get_it_done/logic/sections.dart';
import 'package:lets_get_it_done/models/reminder.dart';
import 'package:lets_get_it_done/models/task.dart';
import 'package:lets_get_it_done/services/notifications.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final now = DateTime(2026, 12, 19, 14, 30); // Saturday

Task due(DateTime at,
        {bool hasTime = true, List<Reminder> reminders = const [], DateTime? start}) =>
    Task(
      id: 't1',
      title: 'Submit report',
      schedule: Schedule.due,
      dueAt: at,
      hasTime: hasTime,
      startAt: start,
      reminders: reminders,
      createdAt: now,
      updatedAt: now,
    );

class FakeSync implements ReminderSync {
  final synced = <Task>[];
  @override
  Future<void> sync(Task task) async => synced.add(task);
  @override
  void tasksChanged(Iterable<Task> all) {}
}

void main() {
  test('relative reminders count back from the due time', () {
    final t = due(DateTime(2026, 12, 22, 17), reminders: const [
      Reminder.before(0, alarm: true),
      Reminder.before(1440),
      Reminder.before(10080), // a week before: already past
    ]);
    final f = fireTimes(t);
    expect(f.map((x) => x.at), [
      DateTime(2026, 12, 22, 17),
      DateTime(2026, 12, 21, 17),
      DateTime(2026, 12, 15, 17),
    ]);
    expect(f.first.alarm, isTrue);
    expect(upcomingFireTimes(t, now).length, 2);
    expect(upcomingFireTimes(t.copyWith(completedAt: now), now), isEmpty);
  });

  test('all-day and range reminders go off at 9 AM', () {
    final allDay = due(DateTime(2026, 12, 22), hasTime: false,
        reminders: const [Reminder.before(0), Reminder.before(1440)]);
    expect(fireTimes(allDay).map((x) => x.at),
        [DateTime(2026, 12, 22, 9), DateTime(2026, 12, 21, 9)]);
    final range = Task(
      id: 'r', title: 'r', schedule: Schedule.range,
      rangeStart: DateTime(2026, 12, 15), rangeEnd: DateTime(2026, 12, 24),
      reminders: const [Reminder.before(1440)], createdAt: now, updatedAt: now,
    );
    expect(fireTimes(range).single.at, DateTime(2026, 12, 23, 9));
  });

  test('labels', () {
    String l(Reminder r, {bool hasTime = true, Schedule s = Schedule.due}) =>
        reminderLabel(r, s, hasTime: hasTime, now: now);
    expect(l(const Reminder.before(0)), 'At due time');
    expect(l(const Reminder.before(60)), '1 hour before');
    expect(l(const Reminder.before(2880)), '2 days before');
    expect(l(const Reminder.before(10080)), '1 week before');
    expect(l(const Reminder.before(0), hasTime: false), 'On the day · ${timeLabel(DateTime(2000, 1, 1, 9))}');
    expect(l(const Reminder.before(1440), s: Schedule.range), '1 day before the last day · ${timeLabel(DateTime(2000, 1, 1, 9))}');
    expect(l(Reminder.at(DateTime(2026, 12, 20, 18))), 'Tomorrow · ${timeLabel(DateTime(2000, 1, 1, 18))}');
    expect(notificationBody(due(DateTime(2026, 12, 22, 17)), DateTime(2026, 12, 21, 17)),
        'Due tomorrow at ${timeLabel(DateTime(2000, 1, 1, 17))}');
  });

  test('can start early: pending from the start day until due', () {
    final t = due(DateTime(2026, 12, 24, 17), start: DateTime(2026, 12, 18));
    expect(sectionFor(t, now), SectionKind.pending);
    expect(subtitleFor(t, now), 'Pending · due Thu · ${timeLabel(DateTime(2000, 1, 1, 17))}');
    final notYet = due(DateTime(2026, 12, 24, 17), start: DateTime(2026, 12, 21));
    expect(sectionFor(notYet, now), SectionKind.upcoming);
  });

  test('notification ids are stable and keep 16 slots per task', () {
    final a = Notifications.idFor('3f2a-uuid', 0);
    expect(Notifications.idFor('3f2a-uuid', 0), a);
    expect(Notifications.idFor('3f2a-uuid', 15), a + 15);
    expect(a % 16, 0);
    expect(a, lessThan(1 << 31));
  });

  test('payload round trip; alarm flag is what MainActivity looks for', () {
    final s = NotificationPayload('abc', alarm: true).encode();
    expect(s, contains('"alarm":true'));
    expect(NotificationPayload.decode(s)!.taskId, 'abc');
  });

  test('store saves reminders and tells the scheduler; v1 database upgrades', () async {
    sqfliteFfiInit();
    final path = '${Directory.systemTemp.path}/lgid_upgrade_test.db';
    await databaseFactoryFfi.deleteDatabase(path);
    // A Milestone 1 database with one task in it.
    final v1 = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE tasks (id TEXT PRIMARY KEY, title TEXT NOT NULL,
          notes TEXT NOT NULL DEFAULT '', list_id TEXT, schedule TEXT NOT NULL, due_at INTEGER,
          has_time INTEGER NOT NULL DEFAULT 0, range_start INTEGER, range_end INTEGER,
          completed_at INTEGER, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
          deleted INTEGER NOT NULL DEFAULT 0)''');
      await db.insert('tasks', {'id': 'old', 'title': 'Old task', 'schedule': 'none',
          'created_at': 0, 'updated_at': 0});
    }));
    await v1.close();

    final sync = FakeSync();
    final store = TaskStore(await AppDatabase.open(factory: databaseFactoryFfi, path: path),
        reminders: sync);
    await store.load();
    expect(store.tasks.single.title, 'Old task');
    expect(store.tasks.single.reminders, isEmpty);

    await store.add(title: 'Pay rent', schedule: Schedule.due, dueAt: DateTime(2027, 1, 1),
        reminderList: const [Reminder.before(1440, alarm: true)], alarmTone: 'content://x');
    await store.load();
    final rent = store.tasks.firstWhere((t) => t.title == 'Pay rent');
    expect(rent.reminders.single, const Reminder.before(1440, alarm: true));
    expect(rent.alarmTone, 'content://x');
    await store.toggleDone(rent);
    expect(sync.synced.map((t) => t.isDone), [false, true]);
  });

  test('time-of-day reminders and combined spans', () {
    final allDay = due(DateTime(2026, 12, 22), hasTime: false, reminders: const [
      Reminder.onDay(0, 7 * 60 + 30), // on the day at 7:30 AM
      Reminder.onDay(1, 20 * 60), // day before at 8 PM
    ]);
    expect(fireTimes(allDay).map((f) => f.at),
        [DateTime(2026, 12, 22, 7, 30), DateTime(2026, 12, 21, 20)]);
    // Works on timed tasks too: the morning of a 5 PM task.
    final timed = due(DateTime(2026, 12, 22, 17), reminders: const [Reminder.onDay(0, 8 * 60)]);
    expect(fireTimes(timed).single.at, DateTime(2026, 12, 22, 8));
    // And moves with a repeating task (dates are relative).
    expect(const Reminder.onDay(1, 600).isRelative, isTrue);

    String l(Reminder r, {bool hasTime = true, Schedule s = Schedule.due}) =>
        reminderLabel(r, s, hasTime: hasTime, now: now);
    String t(int h, [int m = 0]) => timeLabel(DateTime(2000, 1, 1, h, m));
    expect(l(const Reminder.before(1440 + 120)), '1 day 2 hours before');
    expect(l(const Reminder.before(150)), '2 hours 30 min before');
    expect(l(const Reminder.onDay(0, 450), hasTime: false), 'On the day · ${t(7, 30)}');
    expect(l(const Reminder.onDay(1, 1200), hasTime: false), 'Day before · ${t(20)}');
    expect(l(const Reminder.onDay(3, 540), hasTime: false), '3 days before · ${t(9)}');
    expect(l(const Reminder.onDay(7, 540), s: Schedule.range), '1 week before the last day · ${t(9)}');
    expect(Reminder.fromJson(const Reminder.onDay(2, 75, alarm: true).toJson()),
        const Reminder.onDay(2, 75, alarm: true));
  });
}
