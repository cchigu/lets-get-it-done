import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/task_list.dart';
import 'task_store.dart';

/// All lists, kept in memory and saved to the database.
class ListStore extends ChangeNotifier {
  ListStore(this._db);

  final Database _db;
  static const _uuid = Uuid();
  List<TaskList> _lists = [];

  List<TaskList> get all => List.unmodifiable(_lists.where((l) => !l.deleted));

  Future<void> load() async {
    final rows = await _db.query('lists', orderBy: 'position, created_at');
    _lists = rows.map(TaskList.fromRow).toList();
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
  }
}
