import 'package:material_ui/material_ui.dart';

import '../logic/labels.dart';
import '../logic/repeat.dart';
import '../logic/sections.dart';
import '../models/recurrence.dart';

/// What the repeat sheet returned: a pattern, or null for "doesn't repeat".
class RepeatChoice {
  const RepeatChoice(this.recurrence);
  final Recurrence? recurrence;
}

/// Opens the repeat picker. [day] is the task's (first) day. Returns null
/// if the sheet was dismissed without a choice.
Future<RepeatChoice?> showRepeatSheet(
  BuildContext context, {
  required Recurrence? current,
  required DateTime day,
  required bool isRange,
  required DateTime now,
}) {
  return showModalBottomSheet<RepeatChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _RepeatSheet(current: current, day: day, isRange: isRange, now: now),
  );
}

class _RepeatSheet extends StatefulWidget {
  const _RepeatSheet({
    required this.current,
    required this.day,
    required this.isRange,
    required this.now,
  });

  final Recurrence? current;
  final DateTime day;
  final bool isRange;
  final DateTime now;

  @override
  State<_RepeatSheet> createState() => _RepeatSheetState();
}

class _RepeatSheetState extends State<_RepeatSheet> {
  late Recurrence _r;
  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  void initState() {
    super.initState();
    _r = widget.current ?? const Recurrence(freq: Freq.weekly);
  }

  void _preset(Recurrence r) => setState(() => _r = r);

  bool get _showWeekdays => _r.freq == Freq.weekly && !widget.isRange && !_r.fromCompletion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final unit = switch (_r.freq) {
      Freq.daily => 'day',
      Freq.weekly => 'week',
      Freq.monthly => 'month',
      Freq.yearly => 'year',
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Repeat', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ActionChip(
                  label: const Text('Daily'),
                  onPressed: () => _preset(const Recurrence(freq: Freq.daily)),
                ),
                if (!widget.isRange)
                  ActionChip(
                    label: const Text('Weekdays'),
                    onPressed: () =>
                        _preset(const Recurrence(freq: Freq.weekly, weekdays: {1, 2, 3, 4, 5})),
                  ),
                ActionChip(
                  label: const Text('Weekly'),
                  onPressed: () => _preset(const Recurrence(freq: Freq.weekly)),
                ),
                ActionChip(
                  label: const Text('Monthly'),
                  onPressed: () => _preset(Recurrence(freq: Freq.monthly, monthDay: widget.day.day)),
                ),
                ActionChip(
                  label: const Text('Yearly'),
                  onPressed: () => _preset(const Recurrence(freq: Freq.yearly)),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Text('Every', style: theme.textTheme.bodyLarge),
                IconButton(
                  tooltip: 'Fewer',
                  onPressed: _r.interval > 1
                      ? () => setState(() => _r = _r.copyWith(interval: _r.interval - 1))
                      : null,
                  icon: const Icon(Icons.remove),
                ),
                Text('${_r.interval}', style: theme.textTheme.titleMedium),
                IconButton(
                  tooltip: 'More',
                  onPressed: _r.interval < 99
                      ? () => setState(() => _r = _r.copyWith(interval: _r.interval + 1))
                      : null,
                  icon: const Icon(Icons.add),
                ),
                Text(_r.interval == 1 ? unit : '${unit}s', style: theme.textTheme.bodyLarge),
              ],
            ),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<Freq>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: Freq.daily, label: Text('Day')),
                  ButtonSegment(value: Freq.weekly, label: Text('Week')),
                  ButtonSegment(value: Freq.monthly, label: Text('Month')),
                  ButtonSegment(value: Freq.yearly, label: Text('Year')),
                ],
                selected: {_r.freq},
                onSelectionChanged: (s) => setState(() => _r = Recurrence(
                      freq: s.first,
                      interval: _r.interval,
                      monthDay: s.first == Freq.monthly ? widget.day.day : null,
                      fromCompletion: _r.fromCompletion,
                      until: _r.until,
                    )),
              ),
            ),
            if (_showWeekdays) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var d = 1; d <= 7; d++)
                    _DayToggle(
                      letter: _letters[d - 1],
                      // No days picked = the task's own weekday.
                      on: _r.weekdays.isEmpty ? d == widget.day.weekday : _r.weekdays.contains(d),
                      onTap: () {
                        final days = _r.weekdays.isEmpty ? {widget.day.weekday} : {..._r.weekdays};
                        days.contains(d) ? days.remove(d) : days.add(d);
                        setState(() => _r = _r.copyWith(weekdays: days));
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Count from when I finish it'),
              subtitle: Text(
                'e.g. 3 days after you last did it, instead of on fixed dates',
                style: TextStyle(color: muted),
              ),
              value: _r.fromCompletion,
              onChanged: (v) => setState(() => _r = _r.copyWith(fromCompletion: v)),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ends'),
              subtitle: Text(_r.until == null ? 'Never' : 'After ${dayLabel(_r.until!, widget.now)}'),
              trailing: _r.until == null
                  ? const Icon(Icons.chevron_right)
                  : IconButton(
                      tooltip: 'Never ends',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _r = _r.copyWith(clearUntil: true)),
                    ),
              onTap: () async {
                final first = dayOf(widget.day);
                final d = await showDatePicker(
                  context: context,
                  initialDate: _r.until ?? first.add(const Duration(days: 30)),
                  firstDate: first,
                  lastDate: first.add(const Duration(days: 365 * 10)),
                );
                if (d != null) setState(() => _r = _r.copyWith(until: d));
              },
            ),
            const SizedBox(height: 8),
            Text(repeatLabel(_r), style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
            const SizedBox(height: 12),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context, const RepeatChoice(null)),
                  child: const Text("Don't repeat"),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(context, RepeatChoice(_r)),
                  child: const Text('Done'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DayToggle extends StatelessWidget {
  const _DayToggle({required this.letter, required this.on, required this.onTap});
  final String letter;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkResponse(
      onTap: onTap,
      radius: 24,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? scheme.primary : Colors.transparent,
          border: Border.all(color: on ? scheme.primary : scheme.outlineVariant),
        ),
        child: Text(
          letter,
          style: TextStyle(color: on ? scheme.onPrimary : scheme.onSurface, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
