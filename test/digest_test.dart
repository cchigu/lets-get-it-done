import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/data/app_database.dart';
import 'package:lets_get_it_done/data/settings_store.dart';
import 'package:lets_get_it_done/logic/digest.dart';
import 'package:lets_get_it_done/logic/labels.dart';
import 'package:lets_get_it_done/models/task.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final created = DateTime(2026, 12, 1);
final sixAm = DateTime(2026, 12, 21, 6); // Monday

Task t(String title,
        {Schedule s = Schedule.due,
        DateTime? due,
        bool hasTime = false,
        DateTime? start,
        DateTime? end,
        DateTime? startEarly,
        bool nudge = false}) =>
    Task(
      id: title,
      title: title,
      schedule: s,
      dueAt: due,
      hasTime: hasTime,
      startAt: startEarly,
      rangeStart: start,
      rangeEnd: end,
      nudge: nudge,
      createdAt: created,
      updatedAt: created,
    );

void main() {
  test('morning summary lists today, overdue and pending', () {
    final d = buildDigest([
      t('Dentist', due: DateTime(2026, 12, 21, 15), hasTime: true),
      t('Pay rent', due: DateTime(2026, 12, 21)),
      t('Call mom', due: DateTime(2026, 12, 20)),
      t('Taxes', s: Schedule.range, start: DateTime(2026, 12, 15), end: DateTime(2026, 12, 24)),
      t('Next week thing', due: DateTime(2026, 12, 28)),
      t('Whenever', s: Schedule.none),
    ], sixAm)!;
    expect(d.title, '3 things to do today');
    expect(d.summary, '2 today · 1 pending · 1 overdue');
    expect(d.lines, [
      'Pay rent',
      '${timeLabel(DateTime(2026, 12, 21, 15))}  Dentist',
      'Overdue: Call mom',
      'Taxes (by Thu)',
    ]);
  });

  test('nothing to do -> no summary; only pending -> "N pending"', () {
    expect(buildDigest([t('Later', due: DateTime(2026, 12, 30))], sixAm), isNull);
    final d = buildDigest([
      t('Taxes', s: Schedule.range, start: DateTime(2026, 12, 15), end: DateTime(2026, 12, 21)),
    ], sixAm)!;
    expect(d.title, '1 pending');
    expect(d.lines.single, 'Taxes (last day)');
  });

  test('nudges: every day of a range, at the nudge time, from now on', () {
    final range = t('Taxes', s: Schedule.range, start: DateTime(2026, 12, 18),
        end: DateTime(2026, 12, 23), nudge: true);
    final times = nudgeTimes(range, DateTime(2026, 12, 21, 20), minuteOfDay: 19 * 60);
    expect(times, [DateTime(2026, 12, 22, 19), DateTime(2026, 12, 23, 19)]); // today's 7 PM passed
    expect(nudgeBody(range, times.last), 'Last day to do it');
    expect(nudgeTimes(range.copyWith(nudge: false), sixAm, minuteOfDay: 1140), isEmpty);
  });

  test('nudges: started-early task until the day before it is due', () {
    final early = t('Report', due: DateTime(2026, 12, 24, 17), hasTime: true,
        startEarly: DateTime(2026, 12, 21), nudge: true);
    final times = nudgeTimes(early, sixAm, minuteOfDay: 19 * 60);
    expect(times.map((x) => x.day), [21, 22, 23]);
    expect(nudgeBody(early, times.first),
        'Still pending · due Thu · ${timeLabel(DateTime(2026, 12, 24, 17))}');
    // No start-early day: no nudges.
    expect(nudgeTimes(t('x', due: DateTime(2026, 12, 24), nudge: true), sixAm, minuteOfDay: 0),
        isEmpty);
  });

  test('settings persist', () async {
    sqfliteFfiInit();
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final store = SettingsStore(db);
    expect((await store.load()).digestMinute, 360);
    await store.save(const Settings(digestOn: false, digestMinute: 390, nudgeMinute: 1200));
    final again = await SettingsStore(db).load();
    expect([again.digestOn, again.digestMinute, again.nudgeMinute], [false, 390, 1200]);
  });
}
