import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/list_memory.dart';
import '../models/task.dart';
import '../models/task_list.dart';
import 'task_store.dart';

/// All lists, kept in memory and saved to the database, along with what has
/// been on each list before: remembered items and past lists.
class ListStore extends ChangeNotifier implements ListMemory {
  ListStore(this._db);

  final Database _db;
  static const _uuid = Uuid();
  List<TaskList> _lists = [];

  /// list id → item key → remembered item.
  final Map<String, Map<String, RememberedItem>> _remembered = {};
  List<PastList> _past = [];

  List<TaskList> get all => List.unmodifiable(_lists.where((l) => !l.deleted));

  Future<void> load() async {
    final rows = await _db.query('lists', orderBy: 'position, created_at');
    _lists = rows.map(TaskList.fromRow).toList();
    _remembered.clear();
    for (final m in (await _db.query('list_items', where: 'deleted = 0'))
        .map(RememberedItem.fromRow)) {
      final forList = _remembered.putIfAbsent(m.listId, () => {});
      final had = forList[m.key];
      if (had == null || m.uses > had.uses) forList[m.key] = m;
    }
    _past = (await _db.query('past_lists', where: 'deleted = 0', orderBy: 'created_at DESC'))
        .map(PastList.fromRow)
        .toList();
    notifyListeners();
  }

  /// Everything that has been on [listId], for suggestions.
  Iterable<RememberedItem> remembered(String listId) => _remembered[listId]?.values ?? const [];

  @override
  Future<void> remember(String listId, String title, {DateTime? at}) async {
    final key = itemKey(title);
    if (key.isEmpty) return;
    final now = at ?? DateTime.now();
    final forList = _remembered.putIfAbsent(listId, () => {});
    final item = forList[key]?.used(title, now) ??
        RememberedItem(listId: listId, title: title.trim(), uses: 1, lastUsed: now);
    forList[key] = item;
    await _db.insert('list_items', item.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    notifyListeners();
  }

  /// Stops suggesting an item (e.g. a typo).
  Future<void> forget(String listId, String title) async {
    final key = itemKey(title);
    final item = _remembered[listId]?.remove(key);
    if (item != null) {
      await _db.insert('list_items', item.toRow(deleted: true),
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    notifyListeners();
  }

  /// Puts back an item removed with [forget] (Undo).
  Future<void> restoreRemembered(RememberedItem item) async {
    _remembered.putIfAbsent(item.listId, () => {})[item.key] = item;
    await _db.insert('list_items', item.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    notifyListeners();
  }

  /// Past lists of [listId], newest first.
  List<PastList> pastLists(String listId) =>
      _past.where((p) => p.listId == listId).toList();

  @override
  Future<PastList?> savePastList(String listId, List<Task> items, {DateTime? at}) async {
    if (items.isEmpty) return null;
    final sorted = [...items]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final past = PastList(
      id: _uuid.v4(),
      listId: listId,
      createdAt: at ?? DateTime.now(),
      items: [for (final t in sorted) PastItem(t.title, checked: t.isDone)],
    );
    await _db.insert('past_lists', past.toRow());
    _past.insert(0, past);
    notifyListeners();
    return past;
  }

  Future<void> deletePastList(PastList past) async {
    await _db.insert('past_lists', past.toRow(deleted: true),
        conflictAlgorithm: ConflictAlgorithm.replace);
    _past.removeWhere((p) => p.id == past.id);
    notifyListeners();
  }

  /// Puts back a past list removed with [deletePastList] (Undo).
  Future<void> restorePastList(PastList past) async {
    await _db.insert('past_lists', past.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    _past
      ..add(past)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    notifyListeners();
  }

  TaskList? byId(String? id) =>
      id == null ? null : all.where((l) => l.id == id).firstOrNull;

  /// Lists directly inside [parentId] (null = top level), in order.
  List<TaskList> children(String? parentId) =>
      all.where((l) => l.parentId == parentId).toList();

  /// [id] and every list inside it, at any depth.
  Set<String> withDescendants(String id) {
    final out = {id};
    var frontier = [id];
    while (frontier.isNotEmpty) {
      final next = [
        for (final l in all)
          if (frontier.contains(l.parentId) && !out.contains(l.id)) l.id,
      ];
      out.addAll(next);
      frontier = next;
    }
    return out;
  }

  /// The lists from the top down to [id]: [To buy, Electronics].
  List<TaskList> trail(String id) {
    final out = <TaskList>[];
    var l = byId(id);
    for (var guard = 0; l != null && guard < 50; guard++) {
      out.insert(0, l);
      l = byId(l.parentId);
    }
    return out;
  }

  /// "To buy › Electronics".
  String path(String id) => trail(id).map((l) => l.name).join(' › ');

  Future<TaskList> add(String name, {String? parentId, String icon = 'list'}) async {
    final now = DateTime.now();
    final siblings = children(parentId);
    final list = TaskList(
      id: _uuid.v4(),
      name: name.trim(),
      parentId: parentId,
      icon: icon,
      position: siblings.isEmpty ? 0 : siblings.map((l) => l.position).reduce((a, b) => a > b ? a : b) + 1,
      createdAt: now,
      updatedAt: now,
    );
    await _db.insert('lists', list.toRow());
    _lists.add(list);
    notifyListeners();
    return list;
  }

  Future<void> save(TaskList list) async {
    await _db.update('lists', list.toRow(), where: 'id = ?', whereArgs: [list.id]);
    final i = _lists.indexWhere((l) => l.id == list.id);
    if (i >= 0) _lists[i] = list;
    notifyListeners();
  }

  /// Deletes a list, the lists inside it, and everything in them.
  Future<void> delete(TaskList list, TaskStore tasks) async {
    final ids = withDescendants(list.id);
    for (final t in tasks.history.where((t) => ids.contains(t.listId)).toList()) {
      await tasks.delete(t);
    }
    for (final l in all.where((l) => ids.contains(l.id)).toList()) {
      await save(l.copyWith(deleted: true));
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final id in ids) {
      _remembered.remove(id);
      for (final table in ['list_items', 'past_lists']) {
        await _db.update(table, {'deleted': 1, 'updated_at': now},
            where: 'list_id = ? AND deleted = 0', whereArgs: [id]);
      }
    }
    _past.removeWhere((p) => ids.contains(p.listId));
    notifyListeners();
  }
}
