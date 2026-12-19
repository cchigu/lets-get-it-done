import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/data/app_database.dart';
import 'package:lets_get_it_done/data/list_store.dart';
import 'package:lets_get_it_done/data/sync_engine.dart';
import 'package:lets_get_it_done/data/task_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The cloud, in memory: what Firestore does for the sync engine.
class FakeRemote implements Remote {
  final docs = <String, Map<String, Map<String, Object?>>>{};
  final _watchers = <String, List<StreamController<List<RemoteDoc>>>>{};
  int puts = 0;

  @override
  Future<void> put(String table, Map<String, Map<String, Object?>> batch) async {
    puts++;
    final t = docs.putIfAbsent(table, () => {});
    final changed = <RemoteDoc>[];
    for (final e in batch.entries) {
      t[e.key] = {...e.value};
      changed.add(RemoteDoc(e.key, {...e.value}));
    }
    for (final w in _watchers[table] ?? const <StreamController<List<RemoteDoc>>>[]) {
      w.add(changed);
    }
  }

  @override
  Stream<List<RemoteDoc>> watch(String table) {
    late final StreamController<List<RemoteDoc>> c;
    c = StreamController<List<RemoteDoc>>(
      onListen: () => c.add([
        for (final e in (docs[table] ?? const <String, Map<String, Object?>>{}).entries)
          RemoteDoc(e.key, {...e.value}),
      ]),
      onCancel: () => _watchers[table]!.remove(c),
    );
    _watchers.putIfAbsent(table, () => []).add(c);
    return c.stream;
  }
}

/// One phone: its own database, stores and sync engine.
class Phone {
  Phone._(this.db, this.tasks, this.lists, this.sync);
  final Database db;
  final TaskStore tasks;
  final ListStore lists;
  final SyncEngine sync;

  static Future<Phone> make(Directory dir, String name) async {
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: '${dir.path}/$name.db');
    final lists = ListStore(db);
    final tasks = TaskStore(db, listMemory: lists);
    await lists.load();
    await tasks.load();
    final sync = SyncEngine(db);
    sync.onPulled = (tables) async {
      await tasks.load();
      await lists.load();
    };
    return Phone._(db, tasks, lists, sync);
  }

  Future<int> unsent(String table) async =>
      (await db.rawQuery('SELECT count(*) AS n FROM $table WHERE synced = 0')).first['n'] as int;
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 500));

void main() {
  late Directory dir;
  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('lgid_sync');
  });
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {
      // Windows may still hold the files open; the temp folder is cleaned later.
    }
  });

  test('everything on one phone reaches the other', () async {
    final cloud = FakeRemote();
    final a = await Phone.make(dir, 'a');
    final b = await Phone.make(dir, 'b');
    final groceries = a.lists.children(null).first;
    final milk = await a.tasks.add(title: 'Milk', listId: groceries.id);
    await a.tasks.add(title: 'Call mom');
    await a.tasks.toggleDone(milk);
    await a.tasks.clearChecked(groceries.id); // makes a past list
    final shelf = await a.lists.add('Shelf', parentId: groceries.id);

    await a.sync.start(cloud, 'me');
    expect(await a.unsent('tasks'), 0);
    expect(cloud.docs['tasks']!.length, 2);

    await b.sync.start(cloud, 'me');
    await settle();
    expect(b.tasks.history.map((t) => t.title).toSet(), {'Milk', 'Call mom'});
    expect(b.tasks.tasks.map((t) => t.title), ['Call mom']); // Milk was cleared on A
    expect(b.lists.byId(shelf.id)?.name, 'Shelf');
    expect(b.lists.pastLists(groceries.id).single.items.single.title, 'Milk');
    expect(b.lists.remembered(groceries.id).map((m) => m.title), ['Milk']);
    // B's own two starter lists went up too, and nothing is left to send.
    expect(await b.unsent('lists'), 0);
  });

  test('edits and deletions travel both ways; the newest change wins', () async {
    final cloud = FakeRemote();
    final a = await Phone.make(dir, 'a');
    final b = await Phone.make(dir, 'b');
    final task = await a.tasks.add(title: 'Dentist');
    await a.sync.start(cloud, 'me');
    await b.sync.start(cloud, 'me');
    await settle();

    // B renames it; A sees the new name.
    await b.tasks.save(b.tasks.byId(task.id)!.copyWith(title: 'Dentist at 3'));
    expect(await b.unsent('tasks'), 1); // the trigger marked it
    await b.sync.pushNow();
    await settle();
    expect(a.tasks.byId(task.id)!.title, 'Dentist at 3');

    // A deletes it; it disappears on B.
    await a.tasks.delete(a.tasks.byId(task.id)!);
    await a.sync.pushNow();
    await settle();
    expect(b.tasks.byId(task.id), isNull);
    expect(b.tasks.history, isEmpty);
  });

  test('signing in on a phone that already has tasks keeps both sides', () async {
    final cloud = FakeRemote();
    final a = await Phone.make(dir, 'a');
    final b = await Phone.make(dir, 'b');
    await a.tasks.add(title: 'From A');
    await b.tasks.add(title: 'From B');
    await a.sync.start(cloud, 'me');
    await b.sync.start(cloud, 'me');
    await settle();
    await a.sync.pushNow();
    await settle();
    expect(a.tasks.tasks.map((t) => t.title).toSet(), {'From A', 'From B'});
    expect(b.tasks.tasks.map((t) => t.title).toSet(), {'From A', 'From B'});
  });

  test('an unsent newer change here is kept over an older one from the cloud', () async {
    final cloud = FakeRemote();
    final a = await Phone.make(dir, 'a');
    final task = await a.tasks.add(title: 'Old');
    await a.sync.start(cloud, 'me');
    // The cloud gets a stale copy (older updated_at) after A edits offline.
    await a.sync.stop();
    await a.tasks.save(a.tasks.byId(task.id)!.copyWith(title: 'New'));
    final stale = {...cloud.docs['tasks']![task.id]!, 'title': 'Stale'};
    cloud.docs['tasks']![task.id] = stale;
    await a.sync.start(cloud, 'me');
    await settle();
    expect(a.tasks.byId(task.id)!.title, 'New');
    expect(cloud.docs['tasks']![task.id]!['title'], 'New');
  });

  test('stopping (sign out) keeps everything on the phone', () async {
    final cloud = FakeRemote();
    final a = await Phone.make(dir, 'a');
    await a.tasks.add(title: 'Keep me');
    await a.sync.start(cloud, 'me');
    await a.sync.stop();
    expect(a.sync.state, SyncState.off);
    await a.tasks.load();
    expect(a.tasks.tasks.single.title, 'Keep me');
    final puts = cloud.puts;
    await a.tasks.add(title: 'Offline');
    await a.sync.pushNow(); // not signed in: nothing sent
    expect(cloud.puts, puts);
  });
}
