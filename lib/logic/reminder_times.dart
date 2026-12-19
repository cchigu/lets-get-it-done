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

/// The day "N days before" counts back from: the due day, or a range's last day.
DateTime? dueDayFor(Schedule schedule, {DateTime? dueAt, DateTime? rangeEnd}) =>
    switch (schedule) {
      Schedule.due => dueAt == null ? null : dayOf(dueAt),
      Schedule.range => rangeEnd == null ? null : dayOf(rangeEnd),
      Schedule.none => null,
    };

/// When one reminder goes off for a task with these dates, or null if it
/// can't (a relative reminder on a task with no date).
DateTime? fireAt(Reminder r, Schedule schedule,
    {DateTime? dueAt, bool hasTime = false, DateTime? rangeEnd}) {
  if (r.at != null) return r.at;
  if (r.isOnDay) {
    final day = dueDayFor(schedule, dueAt: dueAt, rangeEnd: rangeEnd);
    if (day == null) return null;
    final m = r.minuteOfDay!;
    return DateTime(day.year, day.month, day.day - r.daysBefore!, m ~/ 60, m % 60);
  }
  final anchor = anchorFor(schedule, dueAt: dueAt, hasTime: hasTime, rangeEnd: rangeEnd);
  return anchor?.subtract(Duration(minutes: r.minutesBefore!));
}

class FireTime {
  FireTime(this.index, this.at, this.alarm);
  final int index;
  final DateTime at;
  final bool alarm;
}

/// When each of the task's reminders goes off (past ones included).
List<FireTime> fireTimes(Task t) {
  final out = <FireTime>[];
  for (var i = 0; i < t.reminders.length && i < kMaxReminders; i++) {
    final r = t.reminders[i];
    final at = fireAt(r, t.schedule, dueAt: t.dueAt, hasTime: t.hasTime, rangeEnd: t.rangeEnd);
    if (at != null) out.add(FireTime(i, at, r.alarm));
  }
  return out;
}

/// Reminders that still need to go off for this task.
List<FireTime> upcomingFireTimes(Task t, DateTime now) {
  if (t.isDone || t.deleted) return const [];
  return fireTimes(t).where((f) => f.at.isAfter(now)).toList();
}

/// Quick reminder choices offered for a schedule (more under "Custom").
List<Reminder> presetReminders(Schedule schedule, {required bool hasTime}) {
  if (schedule == Schedule.none) return const [];
  if (schedule == Schedule.due && hasTime) {
    return const [
      Reminder.before(0),
      Reminder.before(10),
      Reminder.before(30),
      Reminder.before(60),
      Reminder.before(1440),
    ];
  }
  const nine = kDefaultReminderHour * 60;
  return const [Reminder.onDay(0, nine), Reminder.onDay(1, nine), Reminder.onDay(7, nine)];
}

/// "1 day 2 hours", "45 min", "1 week".
String spanLabel(int minutes) {
  if (minutes > 0 && minutes % 10080 == 0) {
    final w = minutes ~/ 10080;
    return w == 1 ? '1 week' : '$w weeks';
  }
  final d = minutes ~/ 1440, h = (minutes % 1440) ~/ 60, m = minutes % 60;
  return [
    if (d > 0) d == 1 ? '1 day' : '$d days',
    if (h > 0) h == 1 ? '1 hour' : '$h hours',
    if (m > 0) '$m min',
  ].join(' ');
}

String _clock(int minuteOfDay) =>
    timeLabel(DateTime(2000, 1, 1, minuteOfDay ~/ 60, minuteOfDay % 60));

/// e.g. "At due time", "1 day 2 hours before", "Day before · 8:00 PM",
/// "Dec 24 · 6:00 PM".
String reminderLabel(Reminder r, Schedule schedule, {required bool hasTime, required DateTime now}) {
  if (r.at != null) return '${dayLabel(r.at!, now)} · ${timeLabel(r.at!)}';
  final range = schedule == Schedule.range;
  if (r.isOnDay) {
    final d = r.daysBefore!;
    final time = _clock(r.minuteOfDay!);
    if (d == 0) return '${range ? 'On the last day' : 'On the day'} · $time';
    final days = d == 1 ? (range ? '1 day' : 'Day') : (d % 7 == 0 ? spanLabel(d * 1440) : '$d days');
    return '$days before${range ? ' the last day' : ''} · $time';
  }
  final m = r.minutesBefore!;
  if (schedule == Schedule.due && hasTime) return m == 0 ? 'At due time' : '${spanLabel(m)} before';
  // Older all-day reminders (Milestone 2) counted back from 9 AM.
  final time = _clock(kDefaultReminderHour * 60);
  if (m == 0) return '${range ? 'On the last day' : 'On the day'} · $time';
  return '${spanLabel(m)} before${range ? ' the last day' : ''} · $time';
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
