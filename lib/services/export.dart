import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/list_store.dart';
import '../logic/reminder_times.dart';
import '../logic/repeat.dart';
import '../models/task.dart';

final _date = DateFormat('yyyy-MM-dd');
final _time = DateFormat('HH:mm');
final _dateTime = DateFormat('yyyy-MM-dd HH:mm');

String _cell(Object? v) {
  final s = v?.toString() ?? '';
  if (s.contains(RegExp(r'[",\r\n]'))) return '"${s.replaceAll('"', '""')}"';
  return s;
}

const csvColumns = [
  'Title',
  'Notes',
  'List',
  'Status',
  'Type',
  'Due date',
  'Due time',
  'Can start',
  'Range start',
  'Range end',
  'Repeats',
  'Reminders',
  'Completed at',
  'Created at',
  'Cleared from list',
  'Repeating task id',
  'Id',
];

/// Every task (open, finished and cleared; not deleted) as CSV for Excel.
/// [listPath] turns a list id into "To buy › Electronics".
String buildCsv(Iterable<Task> tasks, DateTime now, {String Function(String listId)? listPath}) {
  final rows = tasks.toList()
    ..sort((a, b) => (a.completedAt ?? a.dueAt ?? a.rangeStart ?? a.createdAt)
        .compareTo(b.completedAt ?? b.dueAt ?? b.rangeStart ?? b.createdAt));
  final out = StringBuffer('\uFEFF') // BOM so Excel reads it as UTF-8
    ..write(csvColumns.map(_cell).join(','))
    ..write('\r\n');
  for (final t in rows) {
    final cells = [
      t.title,
      t.notes,
      t.listId == null ? '' : (listPath?.call(t.listId!) ?? ''),
      t.isDone ? 'Done' : 'Open',
      switch (t.schedule) {
        Schedule.none => 'No date',
        Schedule.due => 'Due',
        Schedule.range => 'Range',
      },
      t.dueAt == null ? '' : _date.format(t.dueAt!),
      t.dueAt != null && t.hasTime ? _time.format(t.dueAt!) : '',
      t.startAt == null ? '' : _date.format(t.startAt!),
      t.rangeStart == null ? '' : _date.format(t.rangeStart!),
      t.rangeEnd == null ? '' : _date.format(t.rangeEnd!),
      t.repeats ? repeatLabel(t.recurrence!) : '',
      [
        for (final r in t.reminders)
          '${reminderLabel(r, t.schedule, hasTime: t.hasTime, now: now)}${r.alarm ? ' (alarm)' : ''}',
      ].join('; '),
      t.completedAt == null ? '' : _dateTime.format(t.completedAt!),
      _dateTime.format(t.createdAt),
      t.archived ? 'Yes' : '',
      t.seriesId ?? '',
      t.id,
    ];
    out
      ..write(cells.map(_cell).join(','))
      ..write('\r\n');
  }
  return out.toString();
}

/// Writes the CSV and opens Android's share menu (Drive, Gmail, Files…).
Future<void> shareCsv(Iterable<Task> tasks, {ListStore? lists}) async {
  final now = DateTime.now();
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/lets-get-it-done-${DateFormat('yyyy-MM-dd').format(now)}.csv');
  await file.writeAsString(buildCsv(tasks, now, listPath: lists?.path));
  await SharePlus.instance.share(ShareParams(
    files: [XFile(file.path, mimeType: 'text/csv')],
    subject: "Let's get it done. – tasks export",
    title: 'Export tasks',
  ));
}
