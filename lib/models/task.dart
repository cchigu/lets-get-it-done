import 'dart:convert';

import 'recurrence.dart';
import 'reminder.dart';

/// How a task is scheduled.
enum Schedule {
  /// No date: do it whenever.
  none,

  /// Due on a day, optionally at a specific time.
  due,

  /// Must be done somewhere between a start day and an end day.
  range,
}

class Task {
  Task({
    required this.id,
    required this.title,
    this.notes = '',
    this.listId,
    this.schedule = Schedule.none,
    this.dueAt,
    this.hasTime = false,
    this.startAt,
    this.rangeStart,
    this.rangeEnd,
    this.reminders = const [],
    this.alarmTone,
    this.alarmToneTitle,
    this.recurrence,
    this.seriesId,
    this.nudge = false,
    this.completedAt,
    required this.createdAt,
    required this.updatedAt,
    this.deleted = false,
    this.archived = false,
  });

  final String id;
  final String title;
  final String notes;

  /// The list this task lives in (Milestone 5). Null = main task list.
  final String? listId;

  final Schedule schedule;

  /// For [Schedule.due]: the day (and time, if [hasTime]) it is due.
  final DateTime? dueAt;
  final bool hasTime;

  /// For [Schedule.due]: optional first day it can be done. From then until
  /// the due day it shows as Pending.
  final DateTime? startAt;

  /// For [Schedule.range]: first and last day it can be done (inclusive).
  final DateTime? rangeStart;
  final DateTime? rangeEnd;

  final List<Reminder> reminders;

  /// Ringtone URI (Android content://) for alarm reminders, and its name.
  /// Null = the phone's default alarm tone.
  final String? alarmTone;
  final String? alarmToneTitle;

  /// How it repeats (due and range tasks only). Null = one-off.
  final Recurrence? recurrence;

  /// For a finished copy of a repeating task: the repeating task's id.
  final String? seriesId;

  /// Send a daily nudge while the task is pending (range, or started early).
  final bool nudge;

  final DateTime? completedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Soft delete, so undo works and cloud sync can see deletions later.
  final bool deleted;

  /// Finished and cleared from the Done list; still part of the history.
  final bool archived;

  bool get isDone => completedAt != null;
  bool get hasAlarm => reminders.any((r) => r.alarm);
  bool get repeats => recurrence != null && schedule != Schedule.none;

  /// Undated items in a list (like groceries) only show inside their list;
  /// everything else also shows on the Tasks tab and the calendar.
  bool get showsOutsideList => listId == null || schedule != Schedule.none;

  Task copyWith({
    String? title,
    String? notes,
    String? listId,
    bool clearList = false,
    Schedule? schedule,
    DateTime? dueAt,
    bool? hasTime,
    DateTime? startAt,
    DateTime? rangeStart,
    DateTime? rangeEnd,
    List<Reminder>? reminders,
    String? alarmTone,
    String? alarmToneTitle,
    Recurrence? recurrence,
    bool clearRecurrence = false,
    String? seriesId,
    bool? nudge,
    DateTime? completedAt,
    bool clearCompleted = false,
    bool clearDates = false,
    DateTime? updatedAt,
    bool? deleted,
    bool? archived,
  }) {
    return Task(
      id: id,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      listId: clearList ? null : (listId ?? this.listId),
      schedule: schedule ?? this.schedule,
      dueAt: clearDates ? dueAt : (dueAt ?? this.dueAt),
      hasTime: hasTime ?? this.hasTime,
      startAt: clearDates ? startAt : (startAt ?? this.startAt),
      rangeStart: clearDates ? rangeStart : (rangeStart ?? this.rangeStart),
      rangeEnd: clearDates ? rangeEnd : (rangeEnd ?? this.rangeEnd),
      reminders: reminders ?? this.reminders,
      alarmTone: alarmTone ?? this.alarmTone,
      alarmToneTitle: alarmToneTitle ?? this.alarmToneTitle,
      recurrence: clearRecurrence ? null : (recurrence ?? this.recurrence),
      seriesId: seriesId ?? this.seriesId,
      nudge: nudge ?? this.nudge,
      completedAt: clearCompleted ? null : (completedAt ?? this.completedAt),
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      deleted: deleted ?? this.deleted,
      archived: archived ?? this.archived,
    );
  }

  Map<String, Object?> toRow() => {
        'id': id,
        'title': title,
        'notes': notes,
        'list_id': listId,
        'schedule': schedule.name,
        'due_at': dueAt?.millisecondsSinceEpoch,
        'has_time': hasTime ? 1 : 0,
        'start_at': startAt?.millisecondsSinceEpoch,
        'range_start': rangeStart?.millisecondsSinceEpoch,
        'range_end': rangeEnd?.millisecondsSinceEpoch,
        'reminders': jsonEncode([for (final r in reminders) r.toJson()]),
        'alarm_tone': alarmTone,
        'alarm_tone_title': alarmToneTitle,
        'recurrence': recurrence == null ? null : jsonEncode(recurrence!.toJson()),
        'series_id': seriesId,
        'nudge': nudge ? 1 : 0,
        'completed_at': completedAt?.millisecondsSinceEpoch,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'deleted': deleted ? 1 : 0,
        'archived': archived ? 1 : 0,
      };

  static Task fromRow(Map<String, Object?> r) {
    DateTime? ms(Object? v) =>
        v == null ? null : DateTime.fromMillisecondsSinceEpoch(v as int);
    final reminderJson = (r['reminders'] as String?) ?? '[]';
    return Task(
      id: r['id'] as String,
      title: r['title'] as String,
      notes: (r['notes'] as String?) ?? '',
      listId: r['list_id'] as String?,
      schedule: Schedule.values.byName(r['schedule'] as String),
      dueAt: ms(r['due_at']),
      hasTime: r['has_time'] == 1,
      startAt: ms(r['start_at']),
      rangeStart: ms(r['range_start']),
      rangeEnd: ms(r['range_end']),
      reminders: [
        for (final j in jsonDecode(reminderJson) as List)
          Reminder.fromJson(j as Map<String, dynamic>),
      ],
      alarmTone: r['alarm_tone'] as String?,
      alarmToneTitle: r['alarm_tone_title'] as String?,
      recurrence: r['recurrence'] == null
          ? null
          : Recurrence.fromJson(jsonDecode(r['recurrence'] as String) as Map<String, dynamic>),
      seriesId: r['series_id'] as String?,
      nudge: r['nudge'] == 1,
      completedAt: ms(r['completed_at']),
      createdAt: ms(r['created_at'])!,
      updatedAt: ms(r['updated_at'])!,
      deleted: r['deleted'] == 1,
      archived: r['archived'] == 1,
    );
  }
}
