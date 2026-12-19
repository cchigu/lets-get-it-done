import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/logic/labels.dart';
import 'package:lets_get_it_done/logic/widget_data.dart';
import 'package:lets_get_it_done/models/task.dart';

void main() {
  final now = DateTime(2026, 12, 19, 10); // Saturday 10 AM
  var n = 0;
  Task due(String title, DateTime at, {bool hasTime = false, String? listId, DateTime? done}) =>
      Task(
        id: 'id${n++}',
        title: title,
        schedule: Schedule.due,
        dueAt: at,
        hasTime: hasTime,
        listId: listId,
        completedAt: done,
        createdAt: now,
        updatedAt: now,
      );

  List<Map<String, Object?>> rows(Map<String, Object?> data, int day) =>
      ((data['days'] as List)[day] as Map)['rows'].cast<Map<String, Object?>>() as List<Map<String, Object?>>;

  test('sections, counts and late times for today and the days after', () {
    final tasks = [
      due('Pay rent', DateTime(2026, 12, 18)),
      due('Call dentist', DateTime(2026, 12, 19, 15), hasTime: true),
      due('Milk', DateTime(2026, 12, 19), listId: 'g'),
      due('Party', DateTime(2026, 12, 21)),
      due('Finished', DateTime(2026, 12, 19), done: now),
      Task(id: 'loose', title: 'Someday', createdAt: now, updatedAt: now),
      Task(id: 'item', title: 'Eggs', listId: 'g', createdAt: now, updatedAt: now),
    ];
    final data = buildWidgetData(tasks, now, listName: (id) => id == 'g' ? 'Groceries' : null);
    final days = data['days'] as List;
    expect(days.length, 7);
    expect((days[0] as Map)['date'], '2026-12-19');
    expect((days[0] as Map)['count'], 3); // overdue + 2 today

    final today = rows(data, 0);
    expect([for (final r in today) r['h'] ?? r['title']],
        ['Overdue', 'Pay rent', 'Today', 'Milk', 'Call dentist', 'Upcoming', 'Party', 'Anytime', 'Someday']);
    expect(today[1]['late'], isTrue);
    expect(today[3]['sub'], 'Groceries');
    expect(today[4]['sub'], timeLabel(DateTime(2026, 12, 19, 15))); // 3:00 PM
    expect(today[4]['lateAt'], DateTime(2026, 12, 19, 15).millisecondsSinceEpoch);
    // Undated list items (Eggs) and done tasks stay off the widget.
    expect(today.any((r) => r['title'] == 'Eggs' || r['title'] == 'Finished'), isFalse);

    // Monday: the party is today; everything from Saturday is overdue.
    final monday = rows(data, 2);
    expect((days[2] as Map)['date'], '2026-12-21');
    expect([for (final r in monday) r['h'] ?? r['title']].take(6),
        ['Overdue', 'Pay rent', 'Milk', 'Call dentist', 'Today', 'Party']);
  });

  test('caps the number of rows', () {
    final many = [for (var i = 0; i < 100; i++) due('T$i', DateTime(2026, 12, 19))];
    expect(rows(buildWidgetData(many, now), 0).length, 40);
  });
}
