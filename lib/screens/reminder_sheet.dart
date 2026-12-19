import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../logic/labels.dart';
import '../logic/reminder_times.dart';
import '../logic/sections.dart';
import '../models/reminder.dart';
import '../models/task.dart';

/// What the reminder sheet returned.
class ReminderResult {
  const ReminderResult.save(Reminder this.reminder) : delete = false;
  const ReminderResult.delete()
      : reminder = null,
        delete = true;
  final Reminder? reminder;
  final bool delete;
}

enum _Mode { before, onDay, exact }

/// Add or change one reminder. [initial] is the reminder being edited.
Future<ReminderResult?> showReminderSheet(
  BuildContext context, {
  Reminder? initial,
  required Schedule schedule,
  DateTime? dueAt,
  bool hasTime = false,
  DateTime? rangeEnd,
  required DateTime now,
}) {
  return showModalBottomSheet<ReminderResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ReminderSheet(
      initial: initial,
      schedule: schedule,
      dueAt: dueAt,
      hasTime: hasTime,
      rangeEnd: rangeEnd,
      now: now,
    ),
  );
}

class _ReminderSheet extends StatefulWidget {
  const _ReminderSheet({
    this.initial,
    required this.schedule,
    this.dueAt,
    required this.hasTime,
    this.rangeEnd,
    required this.now,
  });

  final Reminder? initial;
  final Schedule schedule;
  final DateTime? dueAt;
  final bool hasTime;
  final DateTime? rangeEnd;
  final DateTime now;

  @override
  State<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<_ReminderSheet> {
  late _Mode _mode;
  int _days = 0, _hours = 0, _minutes = 0; // "before" mode
  int _daysBefore = 0; // "on the day" mode
  TimeOfDay _time = const TimeOfDay(hour: kDefaultReminderHour, minute: 0);
  late DateTime _exactDay;
  bool _alarm = false;

  bool get _timed => widget.schedule == Schedule.due && widget.hasTime;
  bool get _hasDate => widget.schedule != Schedule.none;
  bool get _isRange => widget.schedule == Schedule.range;

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    final due = dueDayFor(widget.schedule, dueAt: widget.dueAt, rangeEnd: widget.rangeEnd);
    _exactDay = due ?? dayOf(widget.now);
    _alarm = r?.alarm ?? false;
    if (r == null) {
      _mode = _timed ? _Mode.before : (_hasDate ? _Mode.onDay : _Mode.exact);
      return;
    }
    if (r.at != null) {
      _mode = _Mode.exact;
      _exactDay = dayOf(r.at!);
      _time = TimeOfDay.fromDateTime(r.at!);
    } else if (r.isOnDay) {
      _mode = _Mode.onDay;
      _daysBefore = r.daysBefore!;
      _time = TimeOfDay(hour: r.minuteOfDay! ~/ 60, minute: r.minuteOfDay! % 60);
    } else if (_timed) {
      _mode = _Mode.before;
      final m = r.minutesBefore!;
      _days = m ~/ 1440;
      _hours = (m % 1440) ~/ 60;
      _minutes = m % 60;
    } else {
      // An older all-day reminder counted back from 9 AM: show it as a day + time.
      final fire = fireAt(r, widget.schedule,
          dueAt: widget.dueAt, hasTime: widget.hasTime, rangeEnd: widget.rangeEnd)!;
      _mode = _Mode.onDay;
      _daysBefore = (due ?? dayOf(fire)).difference(dayOf(fire)).inDays;
      _time = TimeOfDay.fromDateTime(fire);
    }
  }

  Reminder get _reminder {
    final minuteOfDay = _time.hour * 60 + _time.minute;
    return switch (_mode) {
      _Mode.before => Reminder.before(_days * 1440 + _hours * 60 + _minutes, alarm: _alarm),
      _Mode.onDay => Reminder.onDay(_daysBefore, minuteOfDay, alarm: _alarm),
      _Mode.exact => Reminder.at(
          DateTime(_exactDay.year, _exactDay.month, _exactDay.day, _time.hour, _time.minute),
          alarm: _alarm),
    };
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null) setState(() => _time = t);
  }

  Future<void> _pickDay() async {
    final today = dayOf(widget.now);
    final d = await showDatePicker(
      context: context,
      initialDate: _exactDay.isBefore(today) ? today : _exactDay,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365 * 5)),
    );
    if (d != null) setState(() => _exactDay = d);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fire = fireAt(_reminder, widget.schedule,
        dueAt: widget.dueAt, hasTime: widget.hasTime, rangeEnd: widget.rangeEnd);
    final past = fire != null && !fire.isAfter(widget.now);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.initial == null ? 'New reminder' : 'Reminder',
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            if (_hasDate)
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<_Mode>(
                  showSelectedIcon: false,
                  segments: [
                    if (_timed) const ButtonSegment(value: _Mode.before, label: Text('Before')),
                    const ButtonSegment(value: _Mode.onDay, label: Text('Time of day')),
                    const ButtonSegment(value: _Mode.exact, label: Text('Exact date')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (s) => setState(() => _mode = s.first),
                ),
              ),
            const SizedBox(height: 12),
            if (_mode == _Mode.before) ...[
              _Counter(
                label: 'days',
                value: _days,
                max: 60,
                onChanged: (v) => setState(() => _days = v),
              ),
              _Counter(
                label: 'hours',
                value: _hours,
                max: 23,
                onChanged: (v) => setState(() => _hours = v),
              ),
              _Counter(
                label: 'minutes',
                value: _minutes,
                max: 55,
                step: 5,
                onChanged: (v) => setState(() => _minutes = v),
              ),
              Text('before it\'s due', style: TextStyle(color: scheme.onSurfaceVariant)),
            ],
            if (_mode == _Mode.onDay) ...[
              _Counter(
                label: _daysBefore == 1 ? 'day before' : 'days before',
                value: _daysBefore,
                max: 60,
                onChanged: (v) => setState(() => _daysBefore = v),
                zeroLabel: _isRange ? 'On the last day' : 'On the day it\'s due',
              ),
              const SizedBox(height: 4),
              ActionChip(
                avatar: const Icon(Icons.schedule, size: 18),
                label: Text('at ${_time.format(context)}'),
                onPressed: _pickTime,
              ),
            ],
            if (_mode == _Mode.exact)
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.event, size: 18),
                    label: Text(dayLabel(_exactDay, widget.now)),
                    onPressed: _pickDay,
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.schedule, size: 18),
                    label: Text(_time.format(context)),
                    onPressed: _pickTime,
                  ),
                ],
              ),
            const SizedBox(height: 12),
            if (fire != null)
              Text(
                past
                    ? 'That time has already passed'
                    : 'Goes off ${DateFormat('EEE, MMM d').format(fire)} · ${timeLabel(fire)}',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: past ? scheme.error : scheme.onSurfaceVariant),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(_alarm ? Icons.alarm : Icons.notifications_none),
              title: const Text('Ring as alarm'),
              subtitle: const Text('Rings your tone until you tap Done, Snooze or Dismiss'),
              value: _alarm,
              onChanged: (v) => setState(() => _alarm = v),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (widget.initial != null)
                  TextButton(
                    onPressed: () => Navigator.pop(context, const ReminderResult.delete()),
                    child: Text('Remove', style: TextStyle(color: scheme.error)),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(context, ReminderResult.save(_reminder)),
                  child: Text(widget.initial == null ? 'Add' : 'Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "[−] 2 days [+]"
class _Counter extends StatelessWidget {
  const _Counter({
    required this.label,
    required this.value,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.zeroLabel,
  });

  final String label;
  final int value;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;
  final String? zeroLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        IconButton(
          tooltip: 'Less',
          onPressed: value > 0 ? () => onChanged((value - step).clamp(0, max)) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 32,
          child: Text('$value', textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        ),
        IconButton(
          tooltip: 'More',
          onPressed: value < max ? () => onChanged((value + step).clamp(0, max)) : null,
          icon: const Icon(Icons.add),
        ),
        const SizedBox(width: 4),
        Text(value == 0 && zeroLabel != null ? zeroLabel! : label,
            style: theme.textTheme.bodyLarge),
      ],
    );
  }
}
