import '../models/task.dart';

enum SectionKind { overdue, today, pending, upcoming, anytime, done }

class Section {
  Section(this.kind, this.tasks);
  final SectionKind kind;
  final List<Task> tasks;

  String get title => switch (kind) {
        SectionKind.overdue => 'Overdue',
        SectionKind.today => 'Today',
        SectionKind.pending => 'Pending',
        SectionKind.upcoming => 'Upcoming',
        SectionKind.anytime => 'Anytime',
        SectionKind.done => 'Done',
      };
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Which section a task belongs in at time [now].
SectionKind sectionFor(Task t, DateTime now) {
  if (t.isDone) return SectionKind.done;
  final today = dayOf(now);
  switch (t.schedule) {
    case Schedule.none:
      return SectionKind.anytime;
    case Schedule.due:
      final due = t.dueAt!;
      final dueDay = dayOf(due);
      if (dueDay.isBefore(today)) return SectionKind.overdue;
      if (dueDay.isAfter(today)) {
        // Can be started early: pending from the start day until it's due.
        final start = t.startAt;
        if (start != null && !dayOf(start).isAfter(today)) return SectionKind.pending;
        return SectionKind.upcoming;
      }
      if (t.hasTime && due.isBefore(now)) return SectionKind.overdue;
      return SectionKind.today;
    case Schedule.range:
      final start = dayOf(t.rangeStart!);
      final end = dayOf(t.rangeEnd!);
      if (today.isBefore(start)) return SectionKind.upcoming;
      if (today.isAfter(end)) return SectionKind.overdue;
      return SectionKind.pending;
  }
}

/// The date that decides ordering inside a section.
DateTime _sortKey(Task t) => switch (t.schedule) {
      Schedule.due => t.hasTime ? t.dueAt! : dayOf(t.dueAt!),
      Schedule.range => t.rangeEnd!,
      Schedule.none => t.createdAt,
    };

/// Groups tasks into the sections shown on the home screen, in display
/// order, leaving out empty ones.
List<Section> buildSections(Iterable<Task> tasks, DateTime now) {
  final groups = {for (final k in SectionKind.values) k: <Task>[]};
  for (final t in tasks) {
    groups[sectionFor(t, now)]!.add(t);
  }
  for (final entry in groups.entries) {
    if (entry.key == SectionKind.done) {
      entry.value.sort((a, b) => b.completedAt!.compareTo(a.completedAt!));
    } else if (entry.key == SectionKind.upcoming) {
      // Upcoming ranges sort by when they start.
      DateTime key(Task t) =>
          t.schedule == Schedule.range ? t.rangeStart! : _sortKey(t);
      entry.value.sort((a, b) => key(a).compareTo(key(b)));
    } else {
      entry.value.sort((a, b) => _sortKey(a).compareTo(_sortKey(b)));
    }
  }
  return [
    for (final k in SectionKind.values)
      if (groups[k]!.isNotEmpty) Section(k, groups[k]!),
  ];
}
