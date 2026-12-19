import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/list_store.dart';
import '../data/task_store.dart';
import '../logic/calendar.dart';
import '../logic/labels.dart';
import '../logic/sections.dart';
import '../models/task.dart';
import '../services/export.dart';
import 'task_editor.dart';

/// Month view: dots for what's due and what was done; tap a day for details.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, required this.store, this.lists, this.clock = DateTime.now});

  final TaskStore store;
  final ListStore? lists;
  final DateTime Function() clock;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static const _origin = 1200; // page index of the current month
  late final DateTime _baseMonth;
  late final PageController _pages;
  late DateTime _month;
  late DateTime _selected;

  @override
  void initState() {
    super.initState();
    final now = widget.clock();
    _baseMonth = DateTime(now.year, now.month);
    _month = _baseMonth;
    _selected = dayOf(now);
    _pages = PageController(initialPage: _origin);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  DateTime _monthFor(int page) => DateTime(_baseMonth.year, _baseMonth.month + page - _origin);

  void _goTo(DateTime day) {
    final page = _origin + (day.year - _baseMonth.year) * 12 + day.month - _baseMonth.month;
    setState(() => _selected = dayOf(day));
    _pages.animateToPage(page, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = widget.clock();

    return Scaffold(
      appBar: AppBar(
        title: Text(DateFormat.yMMMM().format(_month)),
        actions: [
          IconButton(
            tooltip: 'Today',
            icon: const Icon(Icons.today_outlined),
            onPressed: () => _goTo(now),
          ),
          IconButton(
            tooltip: 'Export to CSV',
            icon: const Icon(Icons.ios_share),
            onPressed: () => unawaited(shareCsv(widget.store.history, lists: widget.lists)),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([widget.store, ?widget.lists]),
        builder: (context, _) {
          // Undated list items (groceries) stay out of the calendar.
          final history = widget.store.history.where((t) => t.showsOutsideList).toList();
          final items = itemsOn(_selected, history, now);
          return Column(
            children: [
              const _WeekdayHeader(),
              SizedBox(
                height: 6 * 48,
                child: PageView.builder(
                  controller: _pages,
                  onPageChanged: (p) => setState(() => _month = _monthFor(p)),
                  itemBuilder: (context, page) => _MonthGrid(
                    month: _monthFor(page),
                    selected: _selected,
                    today: dayOf(now),
                    history: history,
                    now: now,
                    onTap: (d) => setState(() => _selected = d),
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(
                  children: [
                    Text(
                      [
                        if (_selected == dayOf(now)) 'Today',
                        DateFormat('EEEE, MMM d').format(_selected),
                      ].join(' · '),
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text('Nothing on this day',
                            style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: items.length,
                        itemBuilder: (context, i) => _ItemRow(
                          item: items[i],
                          onTap: () => showTaskEditor(context, widget.store,
                              task: items[i].task, now: now, lists: widget.lists),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'calendar-add',
        tooltip: 'Add task on this day',
        onPressed: () => showTaskEditor(context, widget.store,
            now: now, lists: widget.lists, initialDay: _selected.isBefore(dayOf(now)) ? dayOf(now) : _selected),
        child: const Icon(Icons.add),
      ),
    );
  }
}

/// Weekday letters, starting on the phone's first day of the week.
class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader();

  @override
  Widget build(BuildContext context) {
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex; // 0 = Sunday
    final names = DateFormat.E().dateSymbols.NARROWWEEKDAYS; // Sunday first
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Text(names[(first + i) % 7],
                  textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.selected,
    required this.today,
    required this.history,
    required this.now,
    required this.onTap,
  });

  final DateTime month;
  final DateTime selected;
  final DateTime today;
  final List<Task> history;
  final DateTime now;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex; // 0 = Sunday
    final lead = (month.weekday % 7 - first + 7) % 7; // blank days before the 1st
    final start = DateTime(month.year, month.month, 1 - lead);
    final end = DateTime(start.year, start.month, start.day + 41);
    final marks = marksBetween(start, end, history, now);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: [
          for (var w = 0; w < 6; w++)
            Expanded(
              child: Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Builder(builder: (context) {
                        final d = DateTime(start.year, start.month, start.day + w * 7 + i);
                        return _DayCell(
                          day: d,
                          inMonth: d.month == month.month,
                          selected: d == selected,
                          today: d == today,
                          marks: marks[d],
                          onTap: () => onTap(d),
                        );
                      }),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.selected,
    required this.today,
    required this.marks,
    required this.onTap,
  });

  final DateTime day;
  final bool inMonth;
  final bool selected;
  final bool today;
  final DayMarks? marks;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textColor = selected
        ? scheme.onPrimary
        : (inMonth ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.35));
    Widget dot(Color c) => Container(
          width: 5,
          height: 5,
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        );
    final m = marks;

    return InkResponse(
      onTap: onTap,
      radius: 22,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? scheme.primary : null,
              border: today && !selected ? Border.all(color: scheme.primary) : null,
            ),
            child: Text(
              '${day.day}',
              style: TextStyle(
                color: textColor,
                fontWeight: today ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 5,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (m != null && m.overdue) dot(scheme.error),
                if (m != null && m.open) dot(scheme.primary),
                if (m != null && m.done) dot(scheme.outline),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.onTap});
  final CalendarItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final t = item.task;
    final (IconData icon, Color color, String label) = switch (item.kind) {
      CalendarKind.overdue => (Icons.check_box_outline_blank, scheme.error, 'Overdue'),
      CalendarKind.due => (
          Icons.check_box_outline_blank,
          scheme.primary,
          t.schedule == Schedule.range ? 'Last day' : 'Due',
        ),
      CalendarKind.pending => (Icons.hourglass_bottom, scheme.onSurfaceVariant, 'Pending'),
      CalendarKind.repeat => (Icons.repeat, scheme.onSurfaceVariant, 'Repeats'),
      CalendarKind.done => (Icons.check_box, scheme.outline, 'Done'),
    };
    final time = item.time;
    final detail = [
      label,
      if (time != null) timeLabel(time),
    ].join(' · ');

    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: color),
      title: Text(
        t.title,
        style: item.kind == CalendarKind.done
            ? TextStyle(decoration: TextDecoration.lineThrough, color: scheme.onSurfaceVariant)
            : item.kind == CalendarKind.repeat
                ? TextStyle(color: scheme.onSurfaceVariant)
                : null,
      ),
      subtitle: Text(detail,
          style: TextStyle(color: item.kind == CalendarKind.overdue ? scheme.error : null)),
    );
  }
}
