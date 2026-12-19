import 'package:material_ui/material_ui.dart';

import '../data/task_store.dart';
import '../logic/labels.dart';
import '../logic/sections.dart';
import '../models/task.dart';

enum EditorResult { saved, deleted }

/// Opens the add / edit sheet. Returns what happened, or null if dismissed.
Future<EditorResult?> showTaskEditor(
  BuildContext context,
  TaskStore store, {
  Task? task,
  required DateTime now,
}) {
  return showModalBottomSheet<EditorResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => TaskEditor(store: store, task: task, now: now),
  );
}

class TaskEditor extends StatefulWidget {
  const TaskEditor({super.key, required this.store, this.task, required this.now});

  final TaskStore store;
  final Task? task;
  final DateTime now;

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  late final TextEditingController _title;
  late final TextEditingController _notes;
  late Schedule _schedule;
  late DateTime _dueDay;
  TimeOfDay? _dueTime;
  late DateTime _rangeStart;
  late DateTime _rangeEnd;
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
    _schedule = t?.schedule ?? Schedule.none;
    _dueDay = t?.dueAt != null ? dayOf(t!.dueAt!) : today;
    _dueTime = (t?.hasTime ?? false) ? TimeOfDay.fromDateTime(t!.dueAt!) : null;
    _rangeStart = t?.rangeStart != null ? dayOf(t!.rangeStart!) : today;
    _rangeEnd = t?.rangeEnd != null ? dayOf(t!.rangeEnd!) : today.add(const Duration(days: 6));
    _title.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  DateTime? get _dueAt {
    if (_schedule != Schedule.due) return null;
    final t = _dueTime;
    return t == null
        ? _dueDay
        : DateTime(_dueDay.year, _dueDay.month, _dueDay.day, t.hour, t.minute);
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final isRange = _schedule == Schedule.range;
    final existing = widget.task;
    if (existing == null) {
      await widget.store.add(
        title: title,
        notes: _notes.text,
        schedule: _schedule,
        dueAt: _dueAt,
        hasTime: _dueTime != null && _schedule == Schedule.due,
        rangeStart: isRange ? _rangeStart : null,
        rangeEnd: isRange ? _rangeEnd : null,
      );
    } else {
      await widget.store.save(existing.copyWith(
        title: title,
        notes: _notes.text.trim(),
        schedule: _schedule,
        clearDates: true,
        dueAt: _dueAt,
        hasTime: _dueTime != null && _schedule == Schedule.due,
        rangeStart: isRange ? _rangeStart : null,
        rangeEnd: isRange ? _rangeEnd : null,
      ));
    }
    if (mounted) Navigator.pop(context, EditorResult.saved);
  }

  Future<void> _delete() async {
    await widget.store.delete(widget.task!);
    if (mounted) Navigator.pop(context, EditorResult.deleted);
  }

  Future<DateTime?> _pickDay(DateTime initial, {DateTime? first}) {
    final today = dayOf(widget.now);
    final earliest = first ?? (initial.isBefore(today) ? initial : today);
    return showDatePicker(
      context: context,
      initialDate: initial.isBefore(earliest) ? earliest : initial,
      firstDate: earliest,
      lastDate: today.add(const Duration(days: 365 * 5)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = widget.now;
    final canSave = _title.text.trim().isNotEmpty;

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
                decoration: const InputDecoration(
                  hintText: 'Notes',
                  border: InputBorder.none,
                ),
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
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime: _dueTime ?? const TimeOfDay(hour: 9, minute: 0),
                      );
                      if (t != null) setState(() => _dueTime = t);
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
            const SizedBox(height: 16),
            Row(
              children: [
                if (_editing)
                  IconButton(
                    tooltip: 'Delete',
                    onPressed: _delete,
                    icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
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
