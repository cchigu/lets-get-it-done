import '../models/reminder.dart';
import '../models/task.dart';
import 'labels.dart';
import 'sections.dart';

/// Tasks without a set time get their reminders at this hour.
const kDefaultReminderHour = 9;

/// Up to this many reminders per task (one notification slot is kept for snooze).
const kMaxReminders = 15;

/// The moment relative reminders count back from, or null if the task has
/// no date (then only fixed date-and-time reminders make sense).
DateTime? anchorFor(Schedule schedule, {DateTime? dueAt, bool hasTime = false, DateTime? rangeEnd}) {
  switch (schedule) {
    case Schedule.none:
      return null;
    case Schedule.due:
      if (dueAt == null) return null;
      return hasTime ? dueAt : _atDefaultHour(dueAt);
    case Schedule.range:
      return rangeEnd == null ? null : _atDefaultHour(rangeEnd);
  }
}

DateTime _atDefaultHour(DateTime d) => DateTime(d.year, d.month, d.day, kDefaultReminderHour);

DateTime? taskAnchor(Task t) =>
    anchorFor(t.schedule, dueAt: t.dueAt, hasTime: t.hasTime, rangeEnd: t.rangeEnd);

class FireTime {
  FireTime(this.index, this.at, this.alarm);
  final int index;
  final DateTime at;
  final bool alarm;
}

/// When each of the task's reminders goes off (past ones included).
List<FireTime> fireTimes(Task t) {
  final anchor = taskAnchor(t);
  final out = <FireTime>[];
  for (var i = 0; i < t.reminders.length && i < kMaxReminders; i++) {
    final r = t.reminders[i];
    final at = r.isRelative
        ? anchor?.subtract(Duration(minutes: r.minutesBefore!))
        : r.at;
    if (at != null) out.add(FireTime(i, at, r.alarm));
  }
  return out;
}

/// Reminders that still need to go off for this task.
List<FireTime> upcomingFireTimes(Task t, DateTime now) {
  if (t.isDone || t.deleted) return const [];
  return fireTimes(t).where((f) => f.at.isAfter(now)).toList();
}

/// Relative reminder choices offered for a schedule.
List<int> presetMinutes(Schedule schedule, {required bool hasTime}) {
  if (schedule == Schedule.none) return const [];
  if (schedule == Schedule.due && hasTime) return const [0, 10, 30, 60, 1440, 2880, 10080];
  return const [0, 1440, 2880, 10080];
}

String _span(int m) {
  if (m % 10080 == 0) return m == 10080 ? '1 week' : '${m ~/ 10080} weeks';
  if (m % 1440 == 0) return m == 1440 ? '1 day' : '${m ~/ 1440} days';
  if (m % 60 == 0) return m == 60 ? '1 hour' : '${m ~/ 60} hours';
  return '$m min';
}

/// e.g. "At due time", "1 day before", "On the day · 9 AM", "Dec 24 · 6:00 PM".
String reminderLabel(Reminder r, Schedule schedule, {required bool hasTime, required DateTime now}) {
  if (!r.isRelative) {
    return '${dayLabel(r.at!, now)} · ${timeLabel(r.at!)}';
  }
  final m = r.minutesBefore!;
  final timed = schedule == Schedule.due && hasTime;
  if (timed) return m == 0 ? 'At due time' : '${_span(m)} before';
  final hour = timeLabel(DateTime(2000, 1, 1, kDefaultReminderHour));
  final range = schedule == Schedule.range;
  if (m == 0) return '${range ? 'On the last day' : 'On the day'} · $hour';
  return '${_span(m)} before${range ? ' the last day' : ''} · $hour';
}

/// Notification body: what's due and when, as seen at [at].
String notificationBody(Task t, DateTime at) {
  String when(DateTime d) {
    final label = dayLabel(d, at);
    return switch (label) {
      'Today' => 'today',
      'Tomorrow' => 'tomorrow',
      'Yesterday' => 'yesterday',
      _ => 'on $label',
    };
  }

  final String line;
  switch (t.schedule) {
    case Schedule.none:
      line = 'Reminder';
    case Schedule.due:
      final due = t.dueAt!;
      line = t.hasTime ? 'Due ${when(due)} at ${timeLabel(due)}' : 'Due ${when(due)}';
    case Schedule.range:
      final end = t.rangeEnd!;
      line = dayOf(end) == dayOf(at) ? 'Last day to do it' : 'Due by ${dayLabel(end, at)}';
  }
  return t.notes.isEmpty ? line : '$line · ${t.notes}';
}
