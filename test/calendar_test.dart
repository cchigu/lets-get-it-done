import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/data/app_database.dart';
import 'package:lets_get_it_done/data/task_store.dart';
import 'package:lets_get_it_done/logic/calendar.dart';
import 'package:lets_get_it_done/main.dart';
import 'package:lets_get_it_done/models/recurrence.dart';
import 'package:lets_get_it_done/models/task.dart';
import 'package:lets_get_it_done/services/export.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final now = DateTime(2026, 12, 19, 14, 30); // Saturday
DateTime d(int m, int day) => DateTime(2026, m, day);

Task t(String title,
        {Schedule s = Schedule.due,
        DateTime? due,
        bool hasTime = false,
        DateTime? start,
        DateTime? end,
        Recurrence? r,
        DateTime? done}) =>
    Task(
      id: title,
      title: title,
      schedule: s,
      dueAt: due,
      hasTime: hasTime,
      rangeStart: start,
      rangeEnd: end,
      recurrence: r,
      completedAt: done,
      createdAt: d(12, 1),
      updatedAt: d(12, 1),
    );

Future<Database> freshDb() async {
  sqfliteFfiInit();
  await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
  return AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
}

void main() {
  final tasks = [
    t('Dentist', due: DateTime(2026, 12, 22, 15), hasTime: true),
    t('Call mom', due: d(12, 17)),
    t('Taxes', s: Schedule.range, start: d(12, 21), end: d(12, 24)),
    t('Gym', due: d(12, 21), r: const Recurrence(freq: Freq.weekly)),
    t('Groceries', s: Schedule.none, done: DateTime(2026, 12, 18, 18, 5)),
    t('Whenever', s: Schedule.none),
  ];

  test('a day lists due, pending, repeats and done', () {
    List<(String, CalendarKind)> on(DateTime day) =>
        [for (final i in itemsOn(day, tasks, now)) (i.task.title, i.kind)];
    expect(on(d(12, 22)), [('Dentist', CalendarKind.due), ('Taxes', CalendarKind.pending)]);
    expect(on(d(12, 24)), [('Taxes', CalendarKind.due)]);
    expect(on(d(12, 17)), [('Call mom', CalendarKind.overdue)]);
    expect(on(d(12, 28)), [('Gym', CalendarKind.repeat)]);
    expect(on(d(12, 18)), [('Groceries', CalendarKind.done)]);
    expect(on(d(12, 20)), isEmpty);
  });

  test('dots: due day only, overdue red, done grey; repeats into next month', () {
    final m = marksBetween(d(12, 1), DateTime(2027, 1, 31), tasks, now);
    expect(m[d(12, 17)]!.overdue, isTrue);
    expect(m[d(12, 18)]!.done, isTrue);
    expect(m[d(12, 22)]!.open, isTrue);
    expect(m[d(12, 23)], isNull); // inside the Taxes range: no dot
    expect(m[d(12, 24)]!.open, isTrue);
    expect(m[DateTime(2027, 1, 25)]!.open, isTrue); // Gym, weekly
  });

  test('CSV export', () {
    final csv = buildCsv([
      ...tasks,
      t('Note, with "quotes"', s: Schedule.none),
    ], now);
    final lines = csv.substring(1).split('\r\n'); // skip the BOM
    expect(lines.first, csvColumns.join(','));
    final dentist = lines.firstWhere((l) => l.startsWith('Dentist'));
    expect(dentist, contains('Open,Due,2026-12-22,15:00'));
    expect(lines.firstWhere((l) => l.startsWith('Gym')), contains('Every week'));
    expect(lines.firstWhere((l) => l.startsWith('Groceries')), contains('Done,No date'));
    expect(csv, contains('"Note, with ""quotes"""'));
  });

  test('Clear keeps finished tasks in the history', () async {
    final store = TaskStore(await freshDb());
    await store.load();
    final a = await store.add(title: 'Done thing');
    await store.toggleDone(a);
    await store.clearDone();
    expect(store.tasks, isEmpty);
    expect(store.history.single.title, 'Done thing');
    await store.load();
    expect(store.history.single.archived, isTrue);
    // Un-checking it brings it back to the list.
    await store.toggleDone(store.history.single);
    expect(store.tasks.single.isDone, isFalse);
  });

  testWidgets('calendar tab shows the selected day', (tester) async {
    final db = await tester.runAsync(freshDb);
    final store = TaskStore(db!);
    await tester.runAsync(() => store.add(
        title: 'Today thing', schedule: Schedule.due, dueAt: DateTime.now()));
    await tester.pumpWidget(LetsGetItDoneApp(store: store));
    await tester.pump();
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Today · '), findsOneWidget);
    expect(find.text('Today thing'), findsOneWidget);
    expect(find.byTooltip('Export to CSV'), findsOneWidget);
  });
}
