import '../models/task.dart';
import 'labels.dart';
import 'sections.dart';

/// The morning summary notification's text.
class Digest {
  Digest(this.title, this.summary, this.lines);

  /// e.g. "4 things today".
  final String title;

  /// One line for the collapsed notification.
  final String summary;

  /// One line per task for the expanded notification.
  final List<String> lines;
}

/// What the summary at [at] would say, or null if there's nothing to do.
Digest? buildDigest(Iterable<Task> tasks, DateTime at) {
  final sections = {for (final s in buildSections(tasks, at)) s.kind: s.tasks};
  final overdue = sections[SectionKind.overdue] ?? const <Task>[];
  final today = sections[SectionKind.today] ?? const <Task>[];
  final pending = sections[SectionKind.pending] ?? const <Task>[];
  final count = overdue.length + today.length + pending.length;
  if (count == 0) return null;

  String endOf(Task t) {
    if (t.schedule == Schedule.range) {
      return dayOf(t.rangeEnd!) == dayOf(at) ? 'last day' : 'by ${dayLabel(t.rangeEnd!, at)}';
    }
    return 'due ${dayLabel(t.dueAt!, at)}';
  }

  final lines = [
    for (final t in today) t.hasTime ? '${timeLabel(t.dueAt!)}  ${t.title}' : t.title,
    for (final t in overdue) 'Overdue: ${t.title}',
    for (final t in pending) '${t.title} (${endOf(t)})',
  ];

  final parts = [
    if (today.isNotEmpty) '${today.length} today',
    if (pending.isNotEmpty) '${pending.length} pending',
    if (overdue.isNotEmpty) '${overdue.length} overdue',
  ];
  final title = today.isEmpty && overdue.isEmpty
      ? '$count pending'
      : '${today.length + overdue.length} ${today.length + overdue.length == 1 ? 'thing' : 'things'} to do today';

  return Digest(title, parts.join(' · '), lines);
}

/// Days on which a pending task gets its daily nudge, from [now] on, at
/// [minuteOfDay]. Range tasks: every day of the range. Started-early due
/// tasks: from the start day until the day before it's due (on the day its
/// own reminders take over). At most [maxDays].
List<DateTime> nudgeTimes(Task t, DateTime now, {required int minuteOfDay, int maxDays = 14}) {
  if (!t.nudge || t.isDone || t.deleted) return const [];
  final DateTime first, last;
  switch (t.schedule) {
    case Schedule.range:
      first = dayOf(t.rangeStart!);
      last = dayOf(t.rangeEnd!);
    case Schedule.due:
      if (t.startAt == null) return const [];
      first = dayOf(t.startAt!);
      final due = dayOf(t.dueAt!);
      last = DateTime(due.year, due.month, due.day - 1);
    case Schedule.none:
      return const [];
  }
  final out = <DateTime>[];
  var d = first.isBefore(dayOf(now)) ? dayOf(now) : first;
  while (!d.isAfter(last) && out.length < maxDays) {
    final at = DateTime(d.year, d.month, d.day, minuteOfDay ~/ 60, minuteOfDay % 60);
    if (at.isAfter(now)) out.add(at);
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return out;
}

/// The nudge's text, as seen at [at].
String nudgeBody(Task t, DateTime at) {
  if (t.schedule == Schedule.range) {
    return dayOf(t.rangeEnd!) == dayOf(at)
        ? 'Last day to do it'
        : 'Still pending · due by ${dayLabel(t.rangeEnd!, at)}';
  }
  final time = t.hasTime ? ' · ${timeLabel(t.dueAt!)}' : '';
  return 'Still pending · due ${dayLabel(t.dueAt!, at)}$time';
}
