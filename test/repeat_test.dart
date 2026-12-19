import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/data/app_database.dart';
import 'package:lets_get_it_done/data/task_store.dart';
import 'package:lets_get_it_done/logic/repeat.dart';
import 'package:lets_get_it_done/logic/sections.dart';
import 'package:lets_get_it_done/models/recurrence.dart';
import 'package:lets_get_it_done/models/reminder.dart';
import 'package:lets_get_it_done/models/task.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final sat = DateTime(2026, 12, 19, 14, 30); // Saturday

DateTime d(int y, int m, int day) => DateTime(y, m, day);

Task dueTask(DateTime due, Recurrence r, {bool hasTime = false, DateTime? start}) => Task(
      id: 'x',
      title: 'Take out trash',
      schedule: Schedule.due,
      dueAt: due,
      hasTime: hasTime,
      startAt: start,
      recurrence: r,
      createdAt: sat,
      updatedAt: sat,
    );

void main() {
  group('nextDay', () {
    test('daily / every 3 days', () {
      expect(nextDay(const Recurrence(freq: Freq.daily), d(2026, 12, 19), notBefore: sat),
          d(2026, 12, 20));
      expect(nextDay(const Recurrence(freq: Freq.daily, interval: 3), d(2026, 12, 19), notBefore: sat),
          d(2026, 12, 22));
    });

    test('weekly on Mon, Thu; every other week', () {
      const r = Recurrence(freq: Freq.weekly, weekdays: {1, 4});
      expect(nextDay(r, d(2026, 12, 21), notBefore: d(2026, 12, 21)), d(2026, 12, 24)); // Mon → Thu
      expect(nextDay(r, d(2026, 12, 24), notBefore: d(2026, 12, 24)), d(2026, 12, 28)); // Thu → Mon
      const r2 = Recurrence(freq: Freq.weekly, interval: 2, weekdays: {1, 4});
      expect(nextDay(r2, d(2026, 12, 24), notBefore: d(2026, 12, 24)), d(2027, 1, 4)); // skips a week
    });

    test('monthly keeps the 31st across short months', () {
      const r = Recurrence(freq: Freq.monthly, monthDay: 31);
      final feb = nextDay(r, d(2027, 1, 31), notBefore: d(2027, 1, 31))!;
      expect(feb, d(2027, 2, 28));
      expect(nextDay(r, feb, notBefore: feb), d(2027, 3, 31));
    });

    test('yearly on Feb 29', () {
      const r = Recurrence(freq: Freq.yearly, monthDay: 29);
      expect(nextDay(r, d(2028, 2, 29), notBefore: d(2028, 2, 29)), d(2029, 2, 28));
    });

    test('skips missed dates and stops at the end date', () {
      const r = Recurrence(freq: Freq.weekly);
      expect(nextDay(r, d(2026, 11, 28), notBefore: sat), d(2026, 12, 19));
      expect(nextDay(r.copyWith(until: d(2026, 12, 25)), d(2026, 12, 19), notBefore: d(2026, 12, 20)),
          isNull);
    });
  });

  group('nextOccurrence', () {
    test('keeps the time, start-early gap and moves fixed reminders', () {
      final t = dueTask(DateTime(2026, 12, 19, 20), const Recurrence(freq: Freq.weekly),
              hasTime: true, start: d(2026, 12, 17))
          .copyWith(reminders: [
        const Reminder.before(0),
        Reminder.at(DateTime(2026, 12, 19, 8), alarm: true),
      ]);
      final n = nextOccurrence(t, sat)!;
      expect(n.dueAt, DateTime(2026, 12, 26, 20));
      expect(n.startAt, d(2026, 12, 24));
      expect(n.reminders[0], const Reminder.before(0));
      expect(n.reminders[1], Reminder.at(DateTime(2026, 12, 26, 8), alarm: true));
    });

    test('counting from when it was finished', () {
      final t = dueTask(d(2026, 12, 25),
          const Recurrence(freq: Freq.daily, interval: 3, fromCompletion: true));
      expect(nextOccurrence(t, sat)!.dueAt, d(2026, 12, 22)); // finished early on the 19th
    });

    test('ranges shift as a block; one still open is not skipped', () {
      final t = Task(
        id: 'r', title: 'Pay bills', schedule: Schedule.range,
        rangeStart: d(2026, 12, 1), rangeEnd: d(2026, 12, 10),
        recurrence: const Recurrence(freq: Freq.monthly, monthDay: 1),
        createdAt: sat, updatedAt: sat,
      );
      final n = nextOccurrence(t, sat)!;
      expect([n.rangeStart, n.rangeEnd], [d(2027, 1, 1), d(2027, 1, 10)]);
    });
  });

  test('labels', () {
    expect(repeatLabel(const Recurrence(freq: Freq.daily)), 'Every day');
    expect(repeatLabel(const Recurrence(freq: Freq.weekly, weekdays: {1, 2, 3, 4, 5})), 'Every weekday');
    expect(repeatLabel(const Recurrence(freq: Freq.weekly, interval: 2, weekdays: {4, 1})),
        'Every 2 weeks on Mon, Thu');
    expect(repeatLabel(const Recurrence(freq: Freq.monthly, monthDay: 22)), 'Every month on the 22nd');
    expect(repeatLabel(const Recurrence(freq: Freq.daily, interval: 3, fromCompletion: true)),
        "3 days after it's done");
  });

  test('json round trip', () {
    final r = Recurrence(freq: Freq.weekly, interval: 2, weekdays: const {5, 1},
        fromCompletion: true, until: d(2027, 6, 1));
    expect(Recurrence.fromJson(r.toJson()), r);
  });

  test('store: checking a repeating task logs it and moves it on; undo restores', () async {
    sqfliteFfiInit();
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final store = TaskStore(
        await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
    await store.load();
    final t = await store.add(
        title: 'Gym', schedule: Schedule.due, dueAt: d(2026, 12, 19),
        recurrence: const Recurrence(freq: Freq.weekly, weekdays: {1, 3, 5}));

    final c = await store.toggleDone(t, at: sat);
    expect(c.next!.dueAt, d(2026, 12, 21));
    await store.load();
    expect(store.tasks.length, 2);
    final open = store.tasks.singleWhere((x) => !x.isDone);
    final done = store.tasks.singleWhere((x) => x.isDone);
    expect(open.id, t.id);
    expect(open.dueAt, d(2026, 12, 21));
    expect(done.seriesId, t.id);
    expect(done.dueAt, d(2026, 12, 19));
    expect(sectionFor(done, sat), SectionKind.done);

    await store.undo(c);
    await store.load();
    expect(store.tasks.single.dueAt, d(2026, 12, 19));

    final skipped = await store.skip(store.tasks.single, at: sat);
    expect(skipped!.dueAt, d(2026, 12, 21));
    expect(store.tasks.length, 1);
  });
}
