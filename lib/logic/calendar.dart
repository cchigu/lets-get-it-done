import '../models/recurrence.dart';
import '../models/task.dart';
import 'repeat.dart';
import 'sections.dart';

enum CalendarKind {
  /// Due that day (or a range's last day).
  due,

  /// Open and due that day, but that day has passed.
  overdue,

  /// Inside a range (or started early) but not the last day.
  pending,

  /// A future date of a repeating task (not a separate task yet).
  repeat,

  /// Finished that day.
  done,
}

class CalendarItem {
  CalendarItem(this.task, this.kind, {this.time});
  final Task task;
  final CalendarKind kind;

  /// Due time (timed tasks) or completion time (done items).
  final DateTime? time;
}

/// What a day cell shows as dots.
class DayMarks {
  bool open = false;
  bool overdue = false;
  bool done = false;
  bool get any => open || overdue || done;
}

DateTime _add(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

/// A date (or window) a task occupies: its real one, or a projected repeat.
class _Span {
  _Span(this.task, this.first, this.last, {this.projected = false, this.time});
  final Task task;
  final DateTime first; // first pending day (or the due day)
  final DateTime last; // due day / range end
  final bool projected;
  final DateTime? time;
}

/// Real dates of open tasks plus their future repeats, up to [until].
List<_Span> _openSpans(Iterable<Task> tasks, DateTime until, DateTime today) {
  final out = <_Span>[];
  for (final t in tasks) {
    if (t.isDone || t.schedule == Schedule.none) continue;
    DateTime first, last;
    if (t.schedule == Schedule.range) {
      first = dayOf(t.rangeStart!);
      last = dayOf(t.rangeEnd!);
    } else {
      last = dayOf(t.dueAt!);
      first = t.startAt == null ? last : dayOf(t.startAt!);
    }
    DateTime? time(DateTime dueDay) => t.schedule == Schedule.due && t.hasTime
        ? DateTime(dueDay.year, dueDay.month, dueDay.day, t.dueAt!.hour, t.dueAt!.minute)
        : null;
    out.add(_Span(t, first, last, time: time(last)));

    final r = t.recurrence;
    if (r == null) continue;
    // "N days after it's done" can't be known ahead; show it as if done on time.
    final pattern = r.fromCompletion
        ? Recurrence(freq: r.freq, interval: r.interval, monthDay: r.monthDay, until: r.until)
        : r;
    final anchor = t.schedule == Schedule.range ? first : last;
    var d = anchor;
    for (var guard = 0; guard < 1000; guard++) {
      final next = nextDay(pattern, d, notBefore: _add(d, 1));
      if (next == null || next.isAfter(until)) break;
      d = next;
      final shift = next.difference(anchor).inDays;
      if (_add(last, shift).isBefore(today)) continue; // missed dates aren't "repeats"
      out.add(_Span(t, _add(first, shift), _add(last, shift),
          projected: true, time: time(_add(last, shift))));
    }
  }
  return out;
}

/// Everything to show for [day]: open items first (by time), then finished.
List<CalendarItem> itemsOn(DateTime day, Iterable<Task> history, DateTime now) {
  final d = dayOf(day);
  final today = dayOf(now);
  final open = <CalendarItem>[];
  for (final s in _openSpans(history, d, today)) {
    if (d.isBefore(s.first) || d.isAfter(s.last)) continue;
    final CalendarKind kind;
    if (s.projected) {
      kind = CalendarKind.repeat;
    } else if (d == s.last) {
      kind = d.isBefore(today) ? CalendarKind.overdue : CalendarKind.due;
    } else {
      kind = CalendarKind.pending;
    }
    // A projected window overlapping the real one would repeat the task.
    if (s.projected && open.any((i) => i.task.id == s.task.id)) continue;
    open.add(CalendarItem(s.task, kind, time: s.time));
  }
  int rank(CalendarItem i) => switch (i.kind) {
        CalendarKind.overdue => 0,
        CalendarKind.due => 1,
        CalendarKind.repeat => 2,
        CalendarKind.pending => 3,
        CalendarKind.done => 4,
      };
  open.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    if (a.time != null && b.time != null) return a.time!.compareTo(b.time!);
    return (a.time == null ? 0 : 1).compareTo(b.time == null ? 0 : 1);
  });

  final done = [
    for (final t in history)
      if (t.completedAt != null && dayOf(t.completedAt!) == d)
        CalendarItem(t, CalendarKind.done, time: t.completedAt),
  ]..sort((a, b) => a.time!.compareTo(b.time!));

  return [...open, ...done];
}

/// Dots for every day from [first] to [last] (inclusive).
Map<DateTime, DayMarks> marksBetween(
    DateTime first, DateTime last, Iterable<Task> history, DateTime now) {
  final from = dayOf(first), to = dayOf(last), today = dayOf(now);
  final marks = <DateTime, DayMarks>{};
  DayMarks at(DateTime d) => marks.putIfAbsent(d, DayMarks.new);

  for (final s in _openSpans(history, to, today)) {
    // Dot on the due day only; pending days stay quiet.
    final d = s.last;
    if (d.isBefore(from) || d.isAfter(to)) continue;
    if (!s.projected && d.isBefore(today)) {
      at(d).overdue = true;
    } else {
      at(d).open = true;
    }
  }
  for (final t in history) {
    final c = t.completedAt;
    if (c == null) continue;
    final d = dayOf(c);
    if (!d.isBefore(from) && !d.isAfter(to)) at(d).done = true;
  }
  return marks;
}
