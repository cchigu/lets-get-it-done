import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/data/app_database.dart';
import 'package:lets_get_it_done/data/list_store.dart';
import 'package:lets_get_it_done/data/task_store.dart';
import 'package:lets_get_it_done/main.dart';
import 'package:lets_get_it_done/models/list_memory.dart';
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

  test('items are remembered per list and suggested, most used first', () async {
    final db = await freshDb();
    final lists = ListStore(db);
    final tasks = TaskStore(db, listMemory: lists);
    await lists.load();
    final groceries = lists.children(null).first;
    final toBuy = lists.children(null)[1];
    for (final t in ['Milk', 'Eggs', 'milk ', 'Oat milk', 'Bread']) {
      await tasks.add(title: t, listId: groceries.id);
    }
    await tasks.add(title: 'Lamp', listId: toBuy.id);
    await tasks.add(title: 'Not in a list');

    final g = lists.remembered(groceries.id);
    expect(g.length, 4); // "milk " counts as Milk
    expect(suggestItems(g, '').first.title, 'milk'); // used twice, latest spelling
    expect(suggestItems(g, 'mi').map((m) => m.title), ['milk', 'Oat milk']);
    expect(suggestItems(g, 'mi', exclude: {'milk'}).map((m) => m.title), ['Oat milk']);
    expect(lists.remembered(toBuy.id).map((m) => m.title), ['Lamp']);

    // Saved: a fresh load sees the same memory.
    final again = ListStore(db);
    await again.load();
    expect(again.remembered(groceries.id).length, 4);

    await lists.forget(groceries.id, 'Bread');
    expect(suggestItems(lists.remembered(groceries.id), 'br'), isEmpty);
  });

  test('clear checked saves the whole list as a past list', () async {
    final db = await freshDb();
    final lists = ListStore(db);
    final tasks = TaskStore(db, listMemory: lists);
    await lists.load();
    final groceries = lists.children(null).first;
    final milk = await tasks.add(title: 'Milk', listId: groceries.id);
    final eggs = await tasks.add(title: 'Eggs', listId: groceries.id);
    await tasks.add(title: 'Saffron', listId: groceries.id);
    await tasks.toggleDone(milk);
    await tasks.toggleDone(eggs);
    await tasks.clearChecked(groceries.id);

    final past = lists.pastLists(groceries.id);
    expect(past.length, 1);
    expect(past.single.items.map((i) => (i.title, i.checked)),
        [('Milk', true), ('Eggs', true), ('Saffron', false)]);

    // Nothing checked: Clear does nothing, no empty past list.
    await tasks.clearChecked(groceries.id);
    expect(lists.pastLists(groceries.id).length, 1);

    final again = ListStore(db);
    await again.load();
    expect(again.pastLists(groceries.id).single.items.length, 3);

    await lists.deletePastList(past.single);
    expect(lists.pastLists(groceries.id), isEmpty);
    await lists.restorePastList(past.single);
    expect(lists.pastLists(groceries.id).length, 1);
  });

  test('upgrading fills the memory from items already on lists', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('lgid');
    final path = '${dir.path}/upgrade.db';
    var db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    // Turn it back into a version 6 database with a few list items.
    for (final t in AppDatabase.syncedTables) {
      await db.execute('DROP TRIGGER ${t}_changed');
    }
    await db.execute('DROP TABLE list_items');
    await db.execute('DROP TABLE past_lists');
    await db.execute('ALTER TABLE tasks DROP COLUMN synced');
    await db.execute('ALTER TABLE lists DROP COLUMN synced');
    await db.setVersion(6);
    final tasks = TaskStore(db);
    final groceryId = (await db.query('lists', where: "name = 'Groceries'")).single['id'] as String;
    await tasks.add(title: 'Milk', listId: groceryId);
    await tasks.add(title: 'milk', listId: groceryId);
    await tasks.add(title: 'Eggs', listId: groceryId);
    await tasks.add(title: 'Not in a list');
    await db.close();

    db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    final upgraded = ListStore(db);
    await upgraded.load();
    final memory = upgraded.remembered(groceryId).toList()..sort((a, b) => b.uses - a.uses);
    expect(memory.map((m) => (m.title, m.uses)), [('milk', 2), ('Eggs', 1)]);
    await db.close();
    await dir.delete(recursive: true);
  });

  testWidgets('Groceries: tap a suggestion to add it again; past list adds items back',
      (tester) async {
    final db = await tester.runAsync(freshDb);
    final lists = ListStore(db!);
    final tasks = TaskStore(db, listMemory: lists);
    await tester.runAsync(() async {
      await lists.load();
      final g = lists.children(null).first;
      final milk = await tasks.add(title: 'Milk', listId: g.id);
      final eggs = await tasks.add(title: 'Eggs', listId: g.id);
      await tasks.toggleDone(milk);
      await tasks.toggleDone(eggs);
      await tasks.clearChecked(g.id);
    });
    await tester.pumpWidget(LetsGetItDoneApp(store: tasks, lists: lists));
    await tester.pump();
    await tester.tap(find.text('Lists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();

    // Empty list, but Milk and Eggs are offered.
    final chips = find.descendant(of: find.byKey(const Key('suggestions')), matching: find.byType(ActionChip));
    expect(chips, findsNWidgets(2));
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(ActionChip, 'Eggs'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(chips, findsOneWidget); // Eggs is on the list now, only Milk offered
    expect(tasks.tasks.where((t) => !t.isDone).map((t) => t.title), ['Eggs']);

    // Past lists: Eggs is already there, so only Milk gets added.
    await tester.tap(find.byTooltip('Past lists'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('2 items'));
    await tester.pumpAndSettle();
    expect(find.text('Already on the list'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Add 1 to Groceries'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text('Added 1 item to Groceries'), findsOneWidget);
    expect(tasks.tasks.where((t) => !t.isDone).map((t) => t.title).toSet(), {'Eggs', 'Milk'});
    expect(chips, findsNothing); // both open, nothing left to suggest
  });
}
