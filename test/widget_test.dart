import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/data/app_database.dart';
import 'package:lets_get_it_done/data/task_store.dart';
import 'package:lets_get_it_done/logic/labels.dart';
import 'package:lets_get_it_done/logic/sections.dart';
import 'package:lets_get_it_done/main.dart';
import 'package:lets_get_it_done/models/recurrence.dart';
import 'package:lets_get_it_done/models/reminder.dart';
import 'package:lets_get_it_done/models/task.dart';
import 'package:lets_get_it_done/screens/task_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final now = DateTime(2026, 12, 19, 14, 30); // Saturday

Task task(String title,
    {Schedule s = Schedule.none,
    DateTime? due,
    bool hasTime = false,
    DateTime? start,
    DateTime? end,
    DateTime? done}) {
  return Task(
    id: title,
    title: title,
    schedule: s,
    dueAt: due,
    hasTime: hasTime,
    rangeStart: start,
    rangeEnd: end,
    completedAt: done,
    createdAt: now,
    updatedAt: now,
  );
}

/// A brand-new empty database for each test.
Future<Database> freshDb() async {
  sqfliteFfiInit();
  await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
  return AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
}

void main() {
  group('sections', () {
    test('due tasks', () {
      expect(sectionFor(task('a', s: Schedule.due, due: DateTime(2026, 12, 19)), now),
          SectionKind.today);
      expect(
          sectionFor(
              task('b', s: Schedule.due, due: DateTime(2026, 12, 19, 9), hasTime: true), now),
          SectionKind.overdue);
      expect(
          sectionFor(
              task('c', s: Schedule.due, due: DateTime(2026, 12, 19, 18), hasTime: true), now),
          SectionKind.today);
      expect(sectionFor(task('d', s: Schedule.due, due: DateTime(2026, 12, 18)), now),
          SectionKind.overdue);
      expect(sectionFor(task('e', s: Schedule.due, due: DateTime(2026, 12, 22)), now),
          SectionKind.upcoming);
    });

    test('range tasks show as pending inside the range', () {
      final pending = task('r',
          s: Schedule.range, start: DateTime(2026, 12, 15), end: DateTime(2026, 12, 21));
      expect(sectionFor(pending, now), SectionKind.pending);
      expect(subtitleFor(pending, now), 'Pending · due by Mon');
      expect(
          sectionFor(
              task('f', s: Schedule.range, start: DateTime(2026, 12, 20), end: DateTime(2026, 12, 25)),
              now),
          SectionKind.upcoming);
      expect(
          sectionFor(
              task('g', s: Schedule.range, start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 18)),
              now),
          SectionKind.overdue);
    });

    test('order and empty sections', () {
      final s = buildSections([
        task('later', s: Schedule.due, due: DateTime(2026, 12, 19, 20), hasTime: true),
        task('sooner', s: Schedule.due, due: DateTime(2026, 12, 19, 16), hasTime: true),
        task('whenever'),
        task('finished', done: now),
      ], now);
      expect(s.map((x) => x.kind),
          [SectionKind.today, SectionKind.anytime, SectionKind.done]);
      expect(s.first.tasks.map((t) => t.title), ['sooner', 'later']);
    });
  });

  group('store', () {
    late TaskStore store;
    setUp(() async {
      sqfliteFfiInit();
      final db = await freshDb();
      store = TaskStore(db);
      await store.load();
    });

    test('add, complete, delete, undo, persists', () async {
      final t = await store.add(title: '  Buy milk ');
      expect(store.tasks.single.title, 'Buy milk');
      await store.toggleDone(store.tasks.single);
      expect(store.tasks.single.isDone, isTrue);
      await store.delete(store.tasks.single);
      expect(store.tasks, isEmpty);
      await store.restore(t.copyWith(completedAt: now));
      await store.load(); // re-read from the database
      expect(store.tasks.single.isDone, isTrue);
    });
  });

  testWidgets('add a task from the home screen', (tester) async {
    sqfliteFfiInit();
    final db = await tester.runAsync(freshDb);
    final store = TaskStore(db!);
    await tester.runAsync(store.load);

    await tester.pumpWidget(LetsGetItDoneApp(store: store));
    await tester.pump();
    expect(find.text("Let's get it done."), findsWidgets);
    expect(find.textContaining('Nothing to do yet'), findsOneWidget);

    await tester.tap(find.byTooltip('Add task'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Call mom');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(find.text('Call mom'), findsOneWidget);
    expect(find.text('Anytime  1'), findsOneWidget);
  });

  testWidgets('editor: reminders turn into alarms and show the tone', (tester) async {
    final db = await tester.runAsync(freshDb);
    final store = TaskStore(db!);
    final t = await tester.runAsync(() => store.add(
          title: 'Dentist',
          schedule: Schedule.due,
          dueAt: DateTime(2026, 12, 22, 15),
          hasTime: true,
          reminderList: const [Reminder.before(0), Reminder.before(60)],
        ));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TaskEditor(store: store, task: t, now: now)),
    ));
    expect(find.text('At due time'), findsOneWidget);
    expect(find.text('1 hour before'), findsOneWidget);
    expect(find.text('Alarm tone'), findsNothing);

    // Tap a reminder: change it to 1 day 2 hours before, ringing as an alarm.
    await tester.tap(find.text('At due time'));
    await tester.pumpAndSettle();
    expect(find.text('Reminder'), findsOneWidget);
    for (final i in [0, 1, 1]) {
      await tester.tap(find.byTooltip('More').at(i)); // +1 day, +1 hour, +1 hour
      await tester.pump();
    }
    expect(find.textContaining('Goes off Mon, Dec 21'), findsOneWidget);
    await tester.tap(find.text('Ring as alarm'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save').last); // the reminder sheet's
    await tester.pumpAndSettle();
    expect(find.text('1 day 2 hours before'), findsOneWidget);
    expect(find.byIcon(Icons.alarm), findsOneWidget);
    expect(find.text('Alarm tone'), findsOneWidget);
    expect(find.text('Phone default'), findsOneWidget);

    // Switching to "No date" hides relative reminders (nothing to count from).
    await tester.tap(find.text('No date'));
    await tester.pumpAndSettle();
    expect(find.text('1 day 2 hours before'), findsNothing);
  });

  testWidgets('editor: pick a repeat and see square checkboxes', (tester) async {
    final db = await tester.runAsync(freshDb);
    final store = TaskStore(db!);
    final t = await tester.runAsync(() => store.add(
          title: 'Standup', schedule: Schedule.due, dueAt: DateTime(2026, 12, 21)));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TaskEditor(store: store, task: t, now: now)),
    ));
    await tester.tap(find.text('Repeat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekdays'));
    await tester.pumpAndSettle();
    expect(find.text('Every weekday'), findsOneWidget); // summary line in the sheet
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    expect(find.text('Every weekday'), findsOneWidget); // now on the chip

    await tester.pumpWidget(LetsGetItDoneApp(store: store));
    await tester.pump();
    expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
  });

  testWidgets('the Undo message goes away by itself', (tester) async {
    final db = await tester.runAsync(freshDb);
    final store = TaskStore(db!);
    await tester.runAsync(() => store.add(
          title: 'Water plants',
          schedule: Schedule.due,
          dueAt: DateTime.now(),
          recurrence: const Recurrence(freq: Freq.daily),
        ));
    await tester.pumpWidget(LetsGetItDoneApp(store: store));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Mark done'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.textContaining('Done · next'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // slide-in finishes, timer starts
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('Done · next'), findsNothing);
  });
}
