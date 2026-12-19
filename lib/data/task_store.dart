import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/reminder.dart';
import '../models/task.dart';

/// Keeps a task's scheduled notifications in step with the task.
abstract interface class ReminderSync {
  Future<void> sync(Task task);
}

/// Holds every task in memory and writes changes to the database.
class TaskStore extends ChangeNotifier {
  TaskStore(this._db, {this.reminders});

  final Database _db;

  /// Null in tests and before notifications are set up.
  ReminderSync? reminders;
  static const _uuid = Uuid();

  List<Task> _tasks = [];

  /// All tasks that are not deleted.
  List<Task> get tasks => List.unmodifiable(_tasks.where((t) => !t.deleted));

  Future<void> load() async {
    final rows = await _db.query('tasks');
    _tasks = rows.map(Task.fromRow).toList();
    notifyListeners();
  }

  Future<Task> add({
    required String title,
    String notes = '',
    Schedule schedule = Schedule.none,
    DateTime? dueAt,
    bool hasTime = false,
    DateTime? rangeStart,
    DateTime? rangeEnd,
    DateTime? startAt,
    List<Reminder> reminderList = const [],
    String? alarmTone,
    String? alarmToneTitle,
  }) async {
    final now = DateTime.now();
    final task = Task(
      id: _uuid.v4(),
      title: title.trim(),
      notes: notes.trim(),
      schedule: schedule,
      dueAt: dueAt,
      hasTime: hasTime,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
      startAt: startAt,
      reminders: reminderList,
      alarmTone: alarmTone,
      alarmToneTitle: alarmToneTitle,
      createdAt: now,
      updatedAt: now,
    );
    await _db.insert('tasks', task.toRow());
    _tasks.add(task);
    notifyListeners();
    await reminders?.sync(task);
    return task;
  }

  Future<void> save(Task task) async {
    await _db.update('tasks', task.toRow(), where: 'id = ?', whereArgs: [task.id]);
    final i = _tasks.indexWhere((t) => t.id == task.id);
    if (i >= 0) _tasks[i] = task;
    notifyListeners();
    await reminders?.sync(task);
  }

  Task? byId(String id) => _tasks.where((t) => t.id == id).firstOrNull;

  Future<void> toggleDone(Task task) => save(task.isDone
      ? task.copyWith(clearCompleted: true)
      : task.copyWith(completedAt: DateTime.now()));

  Future<void> delete(Task task) => save(task.copyWith(deleted: true));

  Future<void> restore(Task task) => save(task.copyWith(deleted: false));

  /// Removes completed tasks from view.
  Future<void> clearDone() async {
    for (final t in tasks.where((t) => t.isDone).toList()) {
      await delete(t);
    }
  }
}
