import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/data/app_database.dart';
import 'package:lets_get_it_done/data/list_store.dart';
import 'package:lets_get_it_done/data/task_store.dart';
import 'package:lets_get_it_done/main.dart';
import 'package:lets_get_it_done/models/task.dart';
import 'package:lets_get_it_done/services/export.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> freshDb() async {
  sqfliteFfiInit();
  await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
  return AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
}

void main() {
  test('starts with Groceries and To buy; nesting, paths and delete', () async {
    final db = await freshDb();
    final lists = ListStore(db);
    final tasks = TaskStore(db);
    await lists.load();
    await tasks.load();
    expect(lists.children(null).map((l) => l.name), ['Groceries', 'To buy']);

    final toBuy = lists.children(null)[1];
    final electronics = await lists.add('Electronics', parentId: toBuy.id);
    final cables = await lists.add('Cables', parentId: electronics.id);
    expect(lists.path(cables.id), 'To buy › Electronics › Cables');
    expect(lists.withDescendants(toBuy.id), {toBuy.id, electronics.id, cables.id});

    await tasks.add(title: 'USB-C cable', listId: cables.id);
    await tasks.add(title: 'Gift for dad', listId: toBuy.id);
    expect(tasks.openCount(lists.withDescendants(toBuy.id)), 2);

    await lists.delete(toBuy, tasks);
    expect(lists.children(null).map((l) => l.name), ['Groceries']);
    expect(tasks.tasks, isEmpty);
    await lists.load();
    expect(lists.all.length, 1); // deletion was saved
  });

  test('undated list items stay in their list; dated ones show everywhere', () {
    final now = DateTime(2026, 12, 19);
    Task t(String? list, Schedule s) => Task(
        id: '$list$s', title: 'x', listId: list, schedule: s,
        dueAt: s == Schedule.due ? now : null, createdAt: now, updatedAt: now);
    expect(t(null, Schedule.none).showsOutsideList, isTrue);
    expect(t('groceries', Schedule.none).showsOutsideList, isFalse);
    expect(t('groceries', Schedule.due).showsOutsideList, isTrue);
  });

  test('clear checked only touches that list; CSV shows the list path', () async {
    final db = await freshDb();
    final lists = ListStore(db);
    final tasks = TaskStore(db);
    await lists.load();
    final groceries = lists.children(null).first;
    final milk = await tasks.add(title: 'Milk', listId: groceries.id);
    final other = await tasks.add(title: 'Other');
    await tasks.toggleDone(milk);
    await tasks.toggleDone(other);
    await tasks.clearDone(); // Tasks tab "Clear": leaves the grocery item alone
    expect(tasks.tasks.map((t) => t.title), ['Milk']);
    await tasks.clearChecked(groceries.id);
    expect(tasks.tasks, isEmpty);
    expect(tasks.history.length, 2);

    final csv = buildCsv(tasks.history, DateTime.now(), listPath: lists.path);
    expect(csv.split('\r\n').firstWhere((l) => l.startsWith('Milk')), startsWith('Milk,,Groceries,Done'));
  });

  testWidgets('Lists tab: open Groceries, quick-add items, they stay off the Tasks tab',
      (tester) async {
    final db = await tester.runAsync(freshDb);
    final tasks = TaskStore(db!);
    final lists = ListStore(db);
    await tester.runAsync(lists.load);
    await tester.pumpWidget(LetsGetItDoneApp(store: tasks, lists: lists));
    await tester.pump();

    await tester.tap(find.text('Lists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();

    for (final item in ['Milk', 'Eggs']) {
      await tester.enterText(find.byType(TextField), item);
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    }
    expect(find.text('Milk'), findsOneWidget);
    expect(find.text('Eggs'), findsOneWidget);

    // Check off Milk: it moves under "Checked".
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Mark done').first);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.text('Checked  1'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget); // Groceries: 1 open item
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(find.text('Eggs'), findsNothing);
  });
}
