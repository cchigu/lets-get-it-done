import 'package:material_ui/material_ui.dart';

import '../data/list_store.dart';
import '../data/task_store.dart';
import '../logic/labels.dart';
import '../logic/reminder_times.dart';
import '../logic/repeat.dart';
import '../logic/sections.dart';
import '../models/recurrence.dart';
import '../models/reminder.dart';
import '../models/task.dart';
import '../services/notifications.dart';
import '../services/system_channel.dart';
import 'reminder_sheet.dart';
import 'repeat_sheet.dart';

enum EditorResult { saved, deleted }

/// Opens the add / edit sheet. Returns what happened, or null if dismissed.
Future<EditorResult?> showTaskEditor(
  BuildContext context,
  TaskStore store, {
  Task? task,
  required DateTime now,
  DateTime? initialDay,
  ListStore? lists,
  String? initialListId,
}) {
  return showModalBottomSheet<EditorResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => TaskEditor(
      store: store,
      task: task,
      now: now,
      initialDay: initialDay,
      lists: lists,
      initialListId: initialListId,
    ),
  );
}

class TaskEditor extends StatefulWidget {
  const TaskEditor({
    super.key,
    required this.store,
    this.task,
    required this.now,
    this.initialDay,
    this.lists,
    this.initialListId,
  });

  final TaskStore store;
  final Task? task;
  final DateTime now;

  /// For a new task added from the calendar: due on this day.
  final DateTime? initialDay;

  /// Lists to choose from (null hides the list picker).
  final ListStore? lists;

  /// For a new task added inside a list.
  final String? initialListId;

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  late final TextEditingController _title;
  late final TextEditingController _notes;
  late Schedule _schedule;
  late DateTime _dueDay;
  TimeOfDay? _dueTime;
  DateTime? _startEarly;
  late DateTime _rangeStart;
  late DateTime _rangeEnd;
  late List<Reminder> _reminders;
  String? _tone;
  String? _toneTitle;
  Recurrence? _recurrence;
  late bool _nudge;
  String? _listId;
  late bool _showNotes;

  bool get _editing => widget.task != null;

  @override
  void initState() {
    super.initState();
    final t = widget.task;
    final today = dayOf(widget.now);
    _title = TextEditingController(text: t?.title ?? '');
    _notes = TextEditingController(text: t?.notes ?? '');
    _showNotes = (t?.notes ?? '').isNotEmpty;
    final initialDay = widget.initialDay;
    _schedule = t?.schedule ?? (initialDay != null ? Schedule.due : Schedule.none);
    _dueDay = t?.dueAt != null ? dayOf(t!.dueAt!) : (initialDay ?? today);
    _dueTime = (t?.hasTime ?? false) ? TimeOfDay.fromDateTime(t!.dueAt!) : null;
    _startEarly = t?.startAt;
    _rangeStart = t?.rangeStart != null ? dayOf(t!.rangeStart!) : today;
    _rangeEnd = t?.rangeEnd != null ? dayOf(t!.rangeEnd!) : today.add(const Duration(days: 6));
    _reminders = [...?t?.reminders];
    _tone = t?.alarmTone;
    _toneTitle = t?.alarmToneTitle;
    _recurrence = t?.recurrence;
    _nudge = t?.nudge ?? true;
    _listId = t?.listId ?? widget.initialListId;
    _title.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool get _hasTime => _schedule == Schedule.due && _dueTime != null;

  DateTime? get _dueAt {
    if (_schedule != Schedule.due) return null;
    final t = _dueTime;
    return t == null
        ? _dueDay
        : DateTime(_dueDay.year, _dueDay.month, _dueDay.day, t.hour, t.minute);
  }

  DateTime? get _anchor => anchorFor(_schedule,
      dueAt: _dueAt, hasTime: _hasTime, rangeEnd: _schedule == Schedule.range ? _rangeEnd : null);

  /// Relative reminders only make sense when the task has a date.
  List<Reminder> get _validReminders =>
      _reminders.where((r) => !r.isRelative || _anchor != null).toList();

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final isRange = _schedule == Schedule.range;
    final isDue = _schedule == Schedule.due;
    final startEarly =
        isDue && _startEarly != null && dayOf(_startEarly!).isBefore(_dueDay) ? _startEarly : null;
    final reminders = _validReminders;
    final recurrence = _schedule == Schedule.none ? null : _normalisedRecurrence();

    if (reminders.isNotEmpty && widget.store.reminders != null) {
      await Notifications.instance.ensurePermissions(alarm: reminders.any((r) => r.alarm));
    }

    final existing = widget.task;
    if (existing == null) {
      await widget.store.add(
        title: title,
        notes: _notes.text,
        listId: _listId,
        schedule: _schedule,
        dueAt: _dueAt,
        hasTime: _hasTime,
        startAt: startEarly,
        rangeStart: isRange ? _rangeStart : null,
        rangeEnd: isRange ? _rangeEnd : null,
        reminderList: reminders,
        alarmTone: _tone,
        alarmToneTitle: _toneTitle,
        recurrence: recurrence,
        nudge: _nudge,
      );
    } else {
      await widget.store.save(existing.copyWith(
        title: title,
        notes: _notes.text.trim(),
        listId: _listId,
        clearList: _listId == null,
        schedule: _schedule,
        clearDates: true,
        dueAt: _dueAt,
        hasTime: _hasTime,
        startAt: startEarly,
        rangeStart: isRange ? _rangeStart : null,
        rangeEnd: isRange ? _rangeEnd : null,
        reminders: reminders,
        alarmTone: _tone,
        alarmToneTitle: _toneTitle,
        recurrence: recurrence,
        clearRecurrence: recurrence == null,
        nudge: _nudge,
      ));
    }
    if (mounted) Navigator.pop(context, EditorResult.saved);
  }

  /// The repeat pattern to save. For "every week on Mon, Thu" the due day is
  /// moved forward to the first picked weekday if it isn't one already.
  Recurrence? _normalisedRecurrence() {
    var r = _recurrence;
    if (r == null) return null;
    final day = _schedule == Schedule.range ? _rangeStart : _dueDay;
    if (r.freq == Freq.monthly || r.freq == Freq.yearly) {
      final original = widget.task?.schedule == Schedule.range
          ? widget.task?.rangeStart
          : widget.task?.dueAt;
      // Re-aim the month day if the date was changed here.
      if (r.monthDay == null || original == null || dayOf(original) != day) {
        r = r.copyWith(monthDay: day.day);
      }
    }
    if (_schedule == Schedule.range) return r.copyWith(weekdays: const {});
    if (r.freq == Freq.weekly && r.weekdays.isNotEmpty && !r.weekdays.contains(_dueDay.weekday)) {
      var d = _dueDay;
      while (!r.weekdays.contains(d.weekday)) {
        d = DateTime(d.year, d.month, d.day + 1);
      }
      if (_startEarly != null) {
        final shift = d.difference(_dueDay).inDays;
        _startEarly = DateTime(_startEarly!.year, _startEarly!.month, _startEarly!.day + shift);
      }
      _dueDay = d;
    }
    return r;
  }

  Future<void> _pickList() async {
    final lists = widget.lists!;
    final rows = <(String?, String, int)>[(null, 'No list (Tasks tab)', 0)];
    void walk(String? parent, int depth) {
      for (final l in lists.children(parent)) {
        rows.add((l.id, l.name, depth));
        walk(l.id, depth + 1);
      }
    }

    walk(null, 0);
    final picked = await showModalBottomSheet<(String?,)>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (id, name, depth) in rows)
              ListTile(
                contentPadding: EdgeInsets.only(left: 16.0 + depth * 24, right: 16),
                leading: Icon(id == null
                    ? Icons.check_box_outlined
                    : lists.byId(id)!.iconData),
                title: Text(name),
                trailing: id == _listId ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, (id,)),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _listId = picked.$1);
  }

  Future<void> _pickRepeat() async {
    final choice = await showRepeatSheet(
      context,
      current: _recurrence,
      day: _schedule == Schedule.range ? _rangeStart : _dueDay,
      isRange: _schedule == Schedule.range,
      now: widget.now,
    );
    if (choice != null && mounted) setState(() => _recurrence = choice.recurrence);
  }

  Future<void> _skip() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final next = await widget.store.skip(widget.task!);
    if (!mounted) return;
    Navigator.pop(context, EditorResult.saved);
    if (next != null) {
      messenger?.showSnackBar(
          SnackBar(content: Text('Skipped · next ${nextLabel(next, widget.now)}')));
    }
  }

  Future<void> _delete() async {
    await widget.store.delete(widget.task!);
    if (mounted) Navigator.pop(context, EditorResult.deleted);
  }

  Future<DateTime?> _pickDay(DateTime initial, {DateTime? first, DateTime? last}) {
    final today = dayOf(widget.now);
    final earliest = first ?? (initial.isBefore(today) ? initial : today);
    final latest = last ?? today.add(const Duration(days: 365 * 5));
    var start = initial.isBefore(earliest) ? earliest : initial;
    if (start.isAfter(latest)) start = latest;
    return showDatePicker(
      context: context,
      initialDate: start,
      firstDate: earliest,
      lastDate: latest,
    );
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(
      context: context,
      initialTime: _dueTime ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (t == null) return;
    setState(() {
      final first = _dueTime == null;
      _dueTime = t;
      // Setting a time usually means "remind me then".
      if (first && _reminders.isEmpty) _reminders.add(const Reminder.before(0));
    });
  }

  /// Alarm reminders need a tone: start with the phone's default.
  Future<void> _ensureTone() async {
    if (_tone != null || !_reminders.any((r) => r.alarm)) return;
    final d = await SystemChannel.defaultTone();
    if (d != null && mounted) {
      setState(() {
        _tone = d.uri;
        _toneTitle = d.title;
      });
    }
  }

  Future<ReminderResult?> _openReminderSheet([Reminder? initial]) => showReminderSheet(
        context,
        initial: initial,
        schedule: _schedule,
        dueAt: _dueAt,
        hasTime: _hasTime,
        rangeEnd: _schedule == Schedule.range ? _rangeEnd : null,
        now: widget.now,
      );

  Future<void> _editReminder(int i) async {
    final result = await _openReminderSheet(_reminders[i]);
    if (result == null || !mounted) return;
    setState(() {
      if (result.delete) {
        _reminders.removeAt(i);
      } else {
        _reminders[i] = result.reminder!;
      }
    });
    await _ensureTone();
  }

  Future<void> _pickTone() async {
    final picked = await SystemChannel.pickTone(current: _tone);
    if (picked != null && mounted) {
      setState(() {
        _tone = picked.uri;
        _toneTitle = picked.title;
      });
    }
  }

  Future<void> _addReminder() async {
    final presets = presetReminders(_schedule, hasTime: _hasTime)
        .where((r) => !_reminders.any((x) => x.withAlarm(false) == r))
        .toList();
    final choice = await showModalBottomSheet<Object>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in presets)
              ListTile(
                leading: const Icon(Icons.notifications_none),
                title: Text(reminderLabel(r, _schedule, hasTime: _hasTime, now: widget.now)),
                onTap: () => Navigator.pop(context, r),
              ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Custom…'),
              subtitle: Text(_anchor == null
                  ? 'A date & time, as a notification or an alarm'
                  : 'Days + hours before, a time of day, or an exact date; alarm or not'),
              onTap: () => Navigator.pop(context, 'custom'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice is Reminder) {
      setState(() => _reminders.add(choice));
      return;
    }
    final result = await _openReminderSheet();
    if (result?.reminder == null || !mounted) return;
    setState(() => _reminders.add(result!.reminder!));
    await _ensureTone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = widget.now;
    final canSave = _title.text.trim().isNotEmpty;
    final reminders = _validReminders;
    final anyAlarm = reminders.any((r) => r.alarm);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _title,
              autofocus: !_editing,
              textCapitalization: TextCapitalization.sentences,
              style: theme.textTheme.titleLarge,
              decoration: const InputDecoration(
                hintText: 'What needs doing?',
                border: InputBorder.none,
              ),
              onSubmitted: (_) => _save(),
            ),
            if (_showNotes)
              TextField(
                controller: _notes,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(hintText: 'Notes', border: InputBorder.none),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => setState(() => _showNotes = true),
                  icon: const Icon(Icons.notes, size: 18),
                  label: const Text('Add notes'),
                ),
              ),
            if (widget.lists != null)
              Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  avatar: Icon(
                    _listId == null
                        ? Icons.checklist
                        : (widget.lists!.byId(_listId)?.iconData ?? Icons.checklist),
                    size: 18,
                  ),
                  label: Text(_listId == null ? 'No list' : widget.lists!.path(_listId!)),
                  onPressed: _pickList,
                  onDeleted: _listId == null ? null : () => setState(() => _listId = null),
                ),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<Schedule>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: Schedule.none, label: Text('No date')),
                  ButtonSegment(value: Schedule.due, label: Text('Due')),
                  ButtonSegment(value: Schedule.range, label: Text('Range')),
                ],
                selected: {_schedule},
                onSelectionChanged: (s) => setState(() => _schedule = s.first),
              ),
            ),
            const SizedBox(height: 12),
            if (_schedule == Schedule.due)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.event, size: 18),
                    label: Text(dayLabel(_dueDay, now)),
                    onPressed: () async {
                      final d = await _pickDay(_dueDay);
                      if (d != null) setState(() => _dueDay = d);
                    },
                  ),
                  InputChip(
                    avatar: const Icon(Icons.schedule, size: 18),
                    label: Text(_dueTime == null ? 'Add time' : _dueTime!.format(context)),
                    onDeleted: _dueTime == null ? null : () => setState(() => _dueTime = null),
                    onPressed: _pickTime,
                  ),
                  InputChip(
                    avatar: const Icon(Icons.play_arrow_outlined, size: 18),
                    label: Text(_startEarly == null
                        ? 'Can start early'
                        : 'Start ${dayLabel(_startEarly!, now)}'),
                    onDeleted:
                        _startEarly == null ? null : () => setState(() => _startEarly = null),
                    // Only possible when it's due after today.
                    onPressed: !_dueDay.isAfter(dayOf(now))
                        ? null
                        : () async {
                            final today = dayOf(now);
                            final before = _dueDay.subtract(const Duration(days: 1));
                            final d = await _pickDay(_startEarly ?? today,
                                first: today, last: before);
                            if (d != null) setState(() => _startEarly = d);
                          },
                  ),
                ],
              ),
            if (_schedule == Schedule.range)
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.event, size: 18),
                    label: Text(dayLabel(_rangeStart, now)),
                    onPressed: () async {
                      final d = await _pickDay(_rangeStart);
                      if (d == null) return;
                      setState(() {
                        _rangeStart = d;
                        if (_rangeEnd.isBefore(d)) _rangeEnd = d;
                      });
                    },
                  ),
                  const Text('to'),
                  ActionChip(
                    avatar: const Icon(Icons.event_available, size: 18),
                    label: Text(dayLabel(_rangeEnd, now)),
                    onPressed: () async {
                      final d = await _pickDay(_rangeEnd, first: _rangeStart);
                      if (d != null) setState(() => _rangeEnd = d);
                    },
                  ),
                ],
              ),
            if (_schedule != Schedule.none)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: InputChip(
                  avatar: const Icon(Icons.repeat, size: 18),
                  label: Text(_recurrence == null ? 'Repeat' : repeatLabel(_recurrence!)),
                  onPressed: _pickRepeat,
                  onDeleted:
                      _recurrence == null ? null : () => setState(() => _recurrence = null),
                ),
              ),
            if (_schedule == Schedule.range || (_schedule == Schedule.due && _startEarly != null))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                secondary: const Icon(Icons.hourglass_bottom),
                title: const Text('Nudge daily while pending'),
                value: _nudge,
                onChanged: (v) => setState(() => _nudge = v),
              ),
            const SizedBox(height: 16),
            Text('Reminders',
                style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var i = 0; i < _reminders.length; i++)
                  if (!_reminders[i].isRelative || _anchor != null)
                    InputChip(
                      key: ValueKey('reminder-$i'),
                      selected: _reminders[i].alarm,
                      showCheckmark: false,
                      avatar: Icon(
                        _reminders[i].alarm ? Icons.alarm : Icons.notifications_none,
                        size: 18,
                      ),
                      label: Text(reminderLabel(_reminders[i], _schedule,
                          hasTime: _hasTime, now: now)),
                      onPressed: () => _editReminder(i),
                      onDeleted: () => setState(() => _reminders.removeAt(i)),
                    ),
                if (reminders.length < kMaxReminders)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 18),
                    label: const Text('Add'),
                    onPressed: _addReminder,
                  ),
              ],
            ),
            if (reminders.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Tap a reminder to change it or make it ring like an alarm.',
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            if (anyAlarm)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.music_note_outlined),
                title: const Text('Alarm tone'),
                subtitle: Text(_toneTitle ?? 'Phone default'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _pickTone,
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (_editing)
                  IconButton(
                    tooltip: 'Delete',
                    onPressed: _delete,
                    icon: Icon(Icons.delete_outline, color: scheme.error),
                  ),
                if (_editing && widget.task!.repeats && !widget.task!.isDone)
                  TextButton.icon(
                    onPressed: _skip,
                    icon: const Icon(Icons.skip_next_outlined),
                    label: const Text('Skip this one'),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: canSave ? _save : null,
                  child: Text(_editing ? 'Save' : 'Add'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
