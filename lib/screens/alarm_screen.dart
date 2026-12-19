import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/task_store.dart';
import '../logic/reminder_times.dart';
import '../models/task.dart';
import '../services/notifications.dart';
import '../services/system_channel.dart';

/// Full-screen view for a ringing alarm reminder. Shows over the lock screen.
class AlarmScreen extends StatelessWidget {
  const AlarmScreen({super.key, required this.store, required this.event});

  final TaskStore store;
  final AlarmEvent event;

  Future<void> _finish(BuildContext context, Future<void> Function(Task t)? action) async {
    final id = event.notificationId;
    if (id != null) await Notifications.instance.cancel(id);
    final task = store.byId(event.taskId);
    if (task != null && action != null) await action(task);
    if (context.mounted) Navigator.of(context).pop();
    await SystemChannel.closeAlarm();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final task = store.byId(event.taskId);
    final now = DateTime.now();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish(context, null);
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              children: [
                const Spacer(),
                Icon(Icons.alarm, size: 64, color: scheme.primary),
                const SizedBox(height: 24),
                Text(
                  DateFormat.jm().format(now),
                  style: theme.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w300),
                ),
                const SizedBox(height: 16),
                Text(
                  task?.title ?? 'Reminder',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
                if (task != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    notificationBody(task, now),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                const Spacer(flex: 2),
                if (task != null && !task.isDone)
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton.icon(
                      onPressed: () => _finish(context, (t) => store.complete(t)),
                      icon: const Icon(Icons.check),
                      label: const Text('Done'),
                    ),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton.tonalIcon(
                    onPressed: task == null
                        ? null
                        : () => _finish(
                            context, (t) => Notifications.instance.snooze(t, alarm: true)),
                    icon: const Icon(Icons.snooze),
                    label: const Text('Snooze 10 min'),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => _finish(context, null),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
