import '../models/task.dart';
import 'labels.dart';
import 'sections.dart';

/// Sections the widget shows, in order. Done is left out.
const _widgetSections = [
  SectionKind.overdue,
  SectionKind.today,
  SectionKind.pending,
  SectionKind.upcoming,
  SectionKind.anytime,
];

/// What the home-screen widget shows, worked out ahead of time for [days]
/// days so it stays right past midnight even if the app isn't opened.
///
/// ```
/// {"days": [{"date": "2026-12-19", "count": 3, "rows": [
///   {"h": "Overdue", "n": 1, "late": true},
///   {"id": "…", "title": "Pay rent", "sub": "Yesterday", "late": true},
///   {"id": "…", "title": "Call mom", "sub": "3:00 PM", "lateAt": 1766174400000},
/// ]}]}
/// ```
/// `count` is what needs doing that day (overdue + today + pending); `lateAt`
/// is when a timed task due that day turns overdue.
Map<String, Object?> buildWidgetData(
  Iterable<Task> tasks,
  DateTime now, {
  String? Function(String listId)? listName,
  int days = 7,
  int maxRows = 40,
}) {
  final open = tasks.where((t) => !t.isDone && !t.deleted && t.showsOutsideList).toList();
  final today = dayOf(now);
  return {
    'days': [
      for (var d = 0; d < days; d++)
        _day(open, d == 0 ? now : DateTime(today.year, today.month, today.day + d), listName,
            maxRows),
    ],
  };
}

Map<String, Object?> _day(
  List<Task> open,
  DateTime at,
  String? Function(String listId)? listName,
  int maxRows,
) {
  final sections = buildSections(open, at);
  final rows = <Map<String, Object?>>[];
  var count = 0;
  for (final kind in _widgetSections) {
    final s = sections.where((s) => s.kind == kind).firstOrNull;
    if (s == null) continue;
    if (kind != SectionKind.upcoming && kind != SectionKind.anytime) count += s.tasks.length;
    if (rows.length >= maxRows) continue;
    final late = kind == SectionKind.overdue;
    rows.add({'h': s.title, 'n': s.tasks.length, if (late) 'late': true});
    for (final t in s.tasks) {
      if (rows.length >= maxRows) break;
      final list = t.listId == null ? null : listName?.call(t.listId!);
      final sub = [subtitleFor(t, at), list].whereType<String>().join(' · ');
      final timedToday = kind == SectionKind.today && t.schedule == Schedule.due && t.hasTime;
      rows.add({
        'id': t.id,
        'title': t.title,
        if (sub.isNotEmpty) 'sub': sub,
        if (late) 'late': true,
        if (timedToday) 'lateAt': t.dueAt!.millisecondsSinceEpoch,
      });
    }
  }
  final d = dayOf(at);
  final date = '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  return {'date': date, 'count': count, 'rows': rows};
}
