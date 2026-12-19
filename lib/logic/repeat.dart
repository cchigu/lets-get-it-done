import '../models/recurrence.dart';
import '../models/reminder.dart';
import '../models/task.dart';
import 'sections.dart';

const _weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

int _daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// [year]/[month] on [day], or the month's last day if it's shorter.
DateTime _clampedDay(int year, int month, int day) {
  final m = DateTime(year, month); // normalises month overflow
  return DateTime(m.year, m.month, day.clamp(1, _daysInMonth(m.year, m.month)));
}

DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// Monday of the week [d] is in.
DateTime _weekStart(DateTime d) => _addDays(dayOf(d), -(d.weekday - 1));

/// One step of the pattern after [from] (a day), ignoring weekday lists.
DateTime _step(Recurrence r, DateTime from, {required int monthDay}) {
  final n = r.interval;
  return switch (r.freq) {
    Freq.daily => _addDays(from, n),
    Freq.weekly => _addDays(from, 7 * n),
    Freq.monthly => _clampedDay(from.year, from.month + n, monthDay),
    Freq.yearly => _clampedDay(from.year + n, from.month, monthDay),
  };
}

/// The next day the pattern lands on after [current] (the task's current
/// day), that is also on or after [notBefore]. Null if past [Recurrence.until].
DateTime? nextDay(Recurrence r, DateTime current, {required DateTime notBefore}) {
  final cur = dayOf(current);
  final floor = dayOf(notBefore);
  final monthDay = r.monthDay ?? cur.day;
  DateTime? next;

  if (r.freq == Freq.weekly && r.weekdays.isNotEmpty) {
    // Walk forward day by day; "on" weeks are every interval-th week
    // counted from the current day's week.
    final base = _weekStart(cur);
    var d = _addDays(cur, 1);
    for (var guard = 0; guard < 366 * 8; guard++, d = _addDays(d, 1)) {
      final weeks = _weekStart(d).difference(base).inDays ~/ 7;
      if (weeks % r.interval == 0 && r.weekdays.contains(d.weekday) && !d.isBefore(floor)) {
        next = d;
        break;
      }
    }
  } else {
    var d = _step(r, cur, monthDay: monthDay);
    for (var guard = 0; d.isBefore(floor) && guard < 100000; guard++) {
      d = _step(r, d, monthDay: monthDay);
    }
    next = d;
  }

  final until = r.until;
  if (next == null || (until != null && next.isAfter(dayOf(until)))) return null;
  return next;
}

/// The day a task's repeat pattern counts from.
DateTime? _taskDay(Task t) => switch (t.schedule) {
      Schedule.due => t.dueAt,
      Schedule.range => t.rangeStart,
      Schedule.none => null,
    };

/// The same task moved to its next occurrence, after being finished (or
/// skipped) on [finishedOn]. Null if it doesn't repeat any more.
Task? nextOccurrence(Task t, DateTime finishedOn) {
  final r = t.recurrence;
  final day = _taskDay(t);
  if (r == null || day == null) return null;
  final today = dayOf(finishedOn);

  DateTime? next;
  if (r.fromCompletion) {
    // e.g. "water the plants 3 days after I last did".
    next = _step(r.copyWith(weekdays: const {}), today, monthDay: today.day);
    final until = r.until;
    if (until != null && next.isAfter(dayOf(until))) next = null;
  } else {
    // Skip dates that were missed: land on today or later.
    var floor = today;
    if (t.schedule == Schedule.range) {
      // A range is still worth doing if its end hasn't passed.
      final length = dayOf(t.rangeEnd!).difference(dayOf(t.rangeStart!)).inDays;
      floor = _addDays(today, -length);
    }
    next = nextDay(r, day, notBefore: floor);
  }
  if (next == null) return null;

  final shift = next.difference(dayOf(day)).inDays;
  DateTime move(DateTime d) => DateTime(d.year, d.month, d.day + shift, d.hour, d.minute);

  return t.copyWith(
    dueAt: t.dueAt == null ? null : move(t.dueAt!),
    startAt: t.startAt == null ? null : move(t.startAt!),
    rangeStart: t.rangeStart == null ? null : move(t.rangeStart!),
    rangeEnd: t.rangeEnd == null ? null : move(t.rangeEnd!),
    // Fixed-time reminders move along with the task.
    reminders: [
      for (final rem in t.reminders)
        rem.isRelative ? rem : Reminder.at(move(rem.at!), alarm: rem.alarm),
    ],
  );
}

String _ordinal(int n) {
  if (n >= 11 && n <= 13) return '${n}th';
  return switch (n % 10) { 1 => '${n}st', 2 => '${n}nd', 3 => '${n}rd', _ => '${n}th' };
}

/// e.g. "Every day", "Every 2 weeks on Mon, Thu", "Every month on the 15th".
String repeatLabel(Recurrence r) {
  final n = r.interval;
  final unit = switch (r.freq) {
    Freq.daily => 'day',
    Freq.weekly => 'week',
    Freq.monthly => 'month',
    Freq.yearly => 'year',
  };
  if (r.fromCompletion) return '$n $unit${n == 1 ? '' : 's'} after it\'s done';
  var s = n == 1 ? 'Every $unit' : 'Every $n ${unit}s';
  if (r.freq == Freq.weekly && r.weekdays.isNotEmpty) {
    final days = r.weekdays.toList()..sort();
    final weekdays = days.length == 5 && days.every((d) => d <= 5);
    if (weekdays && n == 1) {
      s = 'Every weekday';
    } else {
      s = '$s on ${days.map((d) => _weekdayShort[d - 1]).join(', ')}';
    }
  } else if (r.freq == Freq.monthly && r.monthDay != null) {
    s = '$s on the ${_ordinal(r.monthDay!)}';
  }
  return s;
}
