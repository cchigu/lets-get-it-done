import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../logic/repeat.dart';
import '../models/recurrence.dart';
import '../models/reminder.dart';
import '../models/task.dart';

/// Keeps a task's scheduled notifications in step with the task.
abstract interface class ReminderSync {
  Future<void> sync(Task task);

  /// Called after any change, with every task (for the morning summary).
  void tasksChanged(Iterable<Task> all);
}

/// Remembers what has been on lists: each item added, and the whole list
/// whenever its checked items are cleared.
abstract interface class ListMemory {
  Future<void> remember(String listId, String title);
  Future<Object?> savePastList(String listId, List<Task> items);
}

/// What checking off a task did, so it can be undone.
class Completion {
  Completion(this.before, {this.logged, this.next});

  /// The task as it was.
  final Task before;

  /// For a repeating task: the finished copy shown under Done.
  final Task? logged;

  /// For a repeating task: the task moved to its next date.
  final Task? next;
}

/// Holds every task in memory and writes changes to the database.
class TaskStore extends ChangeNotifier {
  TaskStore(this._db, {this.reminders, this.listMemory});

  final Database _db;

  /// Null in tests and before notifications are set up.
  ReminderSync? reminders;

  /// Null when lists aren't set up.
  ListMemory? listMemory;
  static const _uuid = Uuid();

  List<Task> _tasks = [];

  /// Tasks shown in the list: not deleted, not cleared.
  List<Task> get tasks => List.unmodifiable(_tasks.where((t) => !t.deleted && !t.archived));

  /// Everything that wasn't deleted, cleared finished tasks included: what the
  /// calendar and the CSV export show.
  List<Task> get history => List.unmodifiable(_tasks.where((t) => !t.deleted));

  Future<void> load() async {
    final rows = await _db.query('tasks');
    _tasks = rows.map(Task.fromRow).toList();
    notifyListeners();
  }

  Future<Task> add({
    required String title,
    String notes = '',
    String? listId,
    Schedule schedule = Schedule.none,
    DateTime? dueAt,
    bool hasTime = false,
    DateTime? rangeStart,
    DateTime? rangeEnd,
    DateTime? startAt,
    List<Reminder> reminderList = const [],
    String? alarmTone,
    String? alarmToneTitle,
    Recurrence? recurrence,
    bool nudge = false,
  }) async {
    final now = DateTime.now();
    final task = Task(
      id: _uuid.v4(),
      title: title.trim(),
      notes: notes.trim(),
      listId: listId,
      schedule: schedule,
      dueAt: dueAt,
      hasTime: hasTime,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
      startAt: startAt,
      reminders: reminderList,
      alarmTone: alarmTone,
      alarmToneTitle: alarmToneTitle,
      recurrence: recurrence,
      nudge: nudge,
      createdAt: now,
      updatedAt: now,
    );
    await _db.insert('tasks', task.toRow());
    _tasks.add(task);
    notifyListeners();
    if (listId != null) await listMemory?.remember(listId, task.title);
    await reminders?.sync(task);
    reminders?.tasksChanged(tasks);
    return task;
  }

  Future<void> save(Task task) async {
    await _db.update('tasks', task.toRow(), where: 'id = ?', whereArgs: [task.id]);
    final i = _tasks.indexWhere((t) => t.id == task.id);
    final before = i >= 0 ? _tasks[i] : null;
    if (i >= 0) _tasks[i] = task;
    notifyListeners();
    // Moved into a list, or renamed while in one: remember the new name.
    final listId = task.listId;
    if (listId != null &&
        !task.deleted &&
        (before == null || before.listId != listId || before.title != task.title)) {
      await listMemory?.remember(listId, task.title);
    }
    await reminders?.sync(task);
    reminders?.tasksChanged(tasks);
  }

  Task? byId(String id) => _tasks.where((t) => t.id == id && !t.deleted).firstOrNull;

  /// Checks a task off, or un-checks it if it was done.
  Future<Completion> toggleDone(Task task, {DateTime? at}) async {
    if (task.isDone) {
      await save(task.copyWith(clearCompleted: true, archived: false));
      return Completion(task);
    }
    return complete(task, at: at);
  }

  /// Marks a task done. A repeating task leaves a finished copy under Done
  /// and moves on to its next date.
  Future<Completion> complete(Task task, {DateTime? at}) async {
    final now = at ?? DateTime.now();
    final next = task.repeats ? nextOccurrence(task, now) : null;
    if (next == null) {
      await save(task.copyWith(completedAt: now));
      return Completion(task);
    }
    final logged = Task(
      id: _uuid.v4(),
      title: task.title,
      notes: task.notes,
      listId: task.listId,
      schedule: task.schedule,
      dueAt: task.dueAt,
      hasTime: task.hasTime,
      startAt: task.startAt,
      rangeStart: task.rangeStart,
      rangeEnd: task.rangeEnd,
      seriesId: task.id,
      completedAt: now,
      createdAt: now,
      updatedAt: now,
    );
    await _db.insert('tasks', logged.toRow());
    _tasks.add(logged);
    // (the save below tells the scheduler)
    await save(next);
    return Completion(task, logged: logged, next: next);
  }

  /// Moves a repeating task to its next date without marking it done.
  Future<Task?> skip(Task task, {DateTime? at}) async {
    final next = task.repeats ? nextOccurrence(task, at ?? DateTime.now()) : null;
    if (next != null) await save(next);
    return next;
  }

  Future<void> undo(Completion c) async {
    final logged = c.logged;
    if (logged != null) await save(logged.copyWith(deleted: true));
    await save(c.before.copyWith()); // as it was, stamped now so it syncs
  }

  Future<void> delete(Task task) => save(task.copyWith(deleted: true));

  Future<void> restore(Task task) => save(task.copyWith(deleted: false));

  /// Tasks in any of these lists that aren't done.
  int openCount(Set<String> listIds) =>
      tasks.where((t) => !t.isDone && listIds.contains(t.listId)).length;

  /// Hides finished items of one list (and only those) from view, first
  /// keeping a copy of the whole list as a past list.
  Future<void> clearChecked(String listId) async {
    final items = tasks.where((t) => t.listId == listId).toList();
    if (!items.any((t) => t.isDone)) return;
    await listMemory?.savePastList(listId, items);
    for (final t in tasks.where((t) => t.isDone && t.listId == listId).toList()) {
      await save(t.copyWith(archived: true));
    }
  }

  /// Hides finished tasks from the list. They stay in the history.
  Future<void> clearDone() async {
    for (final t in tasks.where((t) => t.isDone && t.showsOutsideList).toList()) {
      await save(t.copyWith(archived: true));
    }
  }
}
