import 'package:intl/intl.dart';

import '../models/task.dart';
import 'sections.dart';

/// Short, friendly day name: Today, Tomorrow, Yesterday, Mon, or Dec 28.
String dayLabel(DateTime d, DateTime now) {
  final diff = dayOf(d).difference(dayOf(now)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  if (diff > 1 && diff < 7) return DateFormat.E().format(d);
  if (d.year == now.year) return DateFormat.MMMd().format(d);
  return DateFormat.yMMMd().format(d);
}

String timeLabel(DateTime d) => DateFormat.jm().format(d);

/// The small grey line under a task's title.
String? subtitleFor(Task t, DateTime now) {
  if (t.isDone) return null;
  switch (t.schedule) {
    case Schedule.none:
      return null;
    case Schedule.due:
      final day = dayLabel(t.dueAt!, now);
      if (sectionFor(t, now) == SectionKind.pending) {
        final time = t.hasTime ? ' · ${timeLabel(t.dueAt!)}' : '';
        return 'Pending · due $day$time';
      }
      if (!t.hasTime) return day == 'Today' ? null : day;
      final time = timeLabel(t.dueAt!);
      return day == 'Today' ? time : '$day · $time';
    case Schedule.range:
      final kind = sectionFor(t, now);
      final start = dayLabel(t.rangeStart!, now);
      final end = dayLabel(t.rangeEnd!, now);
      return switch (kind) {
        SectionKind.upcoming => 'Starts $start · due by $end',
        SectionKind.overdue => 'Was due by $end',
        _ => 'Pending · due by $end',
      };
  }
}

/// When a repeating task comes back, e.g. "Tue", "Tomorrow · 9:00 AM".
String nextLabel(Task t, DateTime now) {
  final d = t.schedule == Schedule.range ? t.rangeStart! : t.dueAt!;
  final day = dayLabel(d, now);
  return t.schedule == Schedule.due && t.hasTime ? '$day · ${timeLabel(d)}' : day;
}
