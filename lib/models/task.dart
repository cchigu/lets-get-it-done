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
    this.rangeStart,
    this.rangeEnd,
    this.completedAt,
    required this.createdAt,
    required this.updatedAt,
    this.deleted = false,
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

  /// For [Schedule.range]: first and last day it can be done (inclusive).
  final DateTime? rangeStart;
  final DateTime? rangeEnd;

  final DateTime? completedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Soft delete, so undo works and cloud sync can see deletions later.
  final bool deleted;

  bool get isDone => completedAt != null;

  Task copyWith({
    String? title,
    String? notes,
    String? listId,
    Schedule? schedule,
    DateTime? dueAt,
    bool? hasTime,
    DateTime? rangeStart,
    DateTime? rangeEnd,
    DateTime? completedAt,
    bool clearCompleted = false,
    bool clearDates = false,
    DateTime? updatedAt,
    bool? deleted,
  }) {
    return Task(
      id: id,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      listId: listId ?? this.listId,
      schedule: schedule ?? this.schedule,
      dueAt: clearDates ? dueAt : (dueAt ?? this.dueAt),
      hasTime: hasTime ?? this.hasTime,
      rangeStart: clearDates ? rangeStart : (rangeStart ?? this.rangeStart),
      rangeEnd: clearDates ? rangeEnd : (rangeEnd ?? this.rangeEnd),
      completedAt: clearCompleted ? null : (completedAt ?? this.completedAt),
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      deleted: deleted ?? this.deleted,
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
        'range_start': rangeStart?.millisecondsSinceEpoch,
        'range_end': rangeEnd?.millisecondsSinceEpoch,
        'completed_at': completedAt?.millisecondsSinceEpoch,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'deleted': deleted ? 1 : 0,
      };

  static Task fromRow(Map<String, Object?> r) {
    DateTime? ms(Object? v) =>
        v == null ? null : DateTime.fromMillisecondsSinceEpoch(v as int);
    return Task(
      id: r['id'] as String,
      title: r['title'] as String,
      notes: (r['notes'] as String?) ?? '',
      listId: r['list_id'] as String?,
      schedule: Schedule.values.byName(r['schedule'] as String),
      dueAt: ms(r['due_at']),
      hasTime: r['has_time'] == 1,
      rangeStart: ms(r['range_start']),
      rangeEnd: ms(r['range_end']),
      completedAt: ms(r['completed_at']),
      createdAt: ms(r['created_at'])!,
      updatedAt: ms(r['updated_at'])!,
      deleted: r['deleted'] == 1,
    );
  }
}
