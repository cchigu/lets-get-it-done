import 'package:material_ui/material_ui.dart';

import '../logic/labels.dart';
import '../logic/reminder_times.dart';
import '../models/task.dart';

class TaskTile extends StatelessWidget {
  const TaskTile({
    super.key,
    required this.task,
    required this.now,
    required this.onToggle,
    required this.onTap,
    required this.onDismissed,
    this.overdue = false,
    this.listName,
  });

  final Task task;
  final DateTime now;
  final bool overdue;

  /// Shown before the date when the task lives in a list.
  final String? listName;
  final VoidCallback onToggle;
  final VoidCallback onTap;
  final VoidCallback onDismissed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final when = subtitleFor(task, now);
    final subtitle = [?listName, ?when].join(' · ');
    final done = task.isDone;

    return Dismissible(
      key: ValueKey('dismiss-${task.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDismissed(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: scheme.errorContainer,
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Row(
            children: [
              IconButton(
                onPressed: onToggle,
                tooltip: done ? 'Mark not done' : 'Mark done',
                icon: Icon(
                  done ? Icons.check_box : Icons.check_box_outline_blank,
                  color: done ? scheme.primary : scheme.outline,
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.title,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          decoration: done ? TextDecoration.lineThrough : null,
                          color: done ? scheme.onSurfaceVariant : null,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: overdue ? scheme.error : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (!done && task.repeats)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Icon(Icons.repeat, size: 16, color: scheme.outline),
                ),
              if (!done && upcomingFireTimes(task, now).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Icon(
                    upcomingFireTimes(task, now).any((f) => f.alarm)
                        ? Icons.alarm
                        : Icons.notifications_none,
                    size: 16,
                    color: scheme.outline,
                  ),
                ),
              if (task.notes.isNotEmpty && !done)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Icon(Icons.notes, size: 16, color: scheme.outline),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
