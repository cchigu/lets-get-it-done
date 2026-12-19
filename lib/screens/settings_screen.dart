import 'package:material_ui/material_ui.dart';

import '../data/list_store.dart';
import '../data/settings_store.dart';
import '../data/task_store.dart';
import '../logic/labels.dart';
import '../services/cloud.dart';
import '../services/export.dart';
import '../services/notifications.dart';
import '../version.dart';
import 'account_section.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen(
      {super.key, required this.settings, required this.store, this.lists, this.cloud});

  final SettingsStore settings;
  final TaskStore store;
  final ListStore? lists;

  /// Sign-in and sync. Null when Firebase isn't available (tests).
  final Cloud? cloud;

  String _clock(int minuteOfDay) =>
      timeLabel(DateTime(2000, 1, 1, minuteOfDay ~/ 60, minuteOfDay % 60));

  Future<int?> _pickTime(BuildContext context, int current) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    return t == null ? null : t.hour * 60 + t.minute;
  }

  Future<void> _update(Settings s) async {
    await settings.save(s);
    final n = Notifications.instance;
    n.settings = s;
    await n.resyncAll(store.tasks);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
          child: Text(text, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final s = settings.value;
          return ListView(
            children: [
              if (cloud != null) ...[
                header('Sync & backup'),
                AccountSection(cloud: cloud!),
              ],
              header('Morning summary'),
              SwitchListTile(
                title: const Text('Daily summary'),
                subtitle: Text("What's due today, overdue and pending", style: TextStyle(color: muted)),
                value: s.digestOn,
                onChanged: (v) => _update(s.copyWith(digestOn: v)),
              ),
              ListTile(
                enabled: s.digestOn,
                title: const Text('Time'),
                trailing: Text(_clock(s.digestMinute)),
                onTap: () async {
                  final m = await _pickTime(context, s.digestMinute);
                  if (m != null) await _update(s.copyWith(digestMinute: m));
                },
              ),
              header('Pending nudges'),
              ListTile(
                title: const Text('Nudge time'),
                subtitle: Text(
                  'Daily reminder for pending tasks that have "Nudge daily" on',
                  style: TextStyle(color: muted),
                ),
                trailing: Text(_clock(s.nudgeMinute)),
                onTap: () async {
                  final m = await _pickTime(context, s.nudgeMinute);
                  if (m != null) await _update(s.copyWith(nudgeMinute: m));
                },
              ),
              header('Your data'),
              ListTile(
                leading: const Icon(Icons.ios_share),
                title: const Text('Export to CSV'),
                subtitle: Text(
                  'Every task and completion, for Excel or Google Sheets. Share to Drive, email…',
                  style: TextStyle(color: muted),
                ),
                onTap: () => shareCsv(store.history, lists: lists),
              ),
              header('Try it'),
              ListTile(
                leading: const Icon(Icons.notifications_none),
                title: const Text('Send a test reminder'),
                subtitle: Text('Arrives in a couple of seconds', style: TextStyle(color: muted)),
                onTap: () async {
                  await Notifications.instance.ensurePermissions(alarm: false);
                  await Notifications.instance.test(alarm: false);
                },
              ),
              ListTile(
                leading: const Icon(Icons.alarm),
                title: const Text('Send a test alarm'),
                subtitle: Text('Rings in 10 seconds — lock the phone to see it full screen',
                    style: TextStyle(color: muted)),
                onTap: () async {
                  await Notifications.instance.ensurePermissions(alarm: true);
                  await Notifications.instance.test(alarm: true);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Alarm in 10 seconds. Lock your phone now.')));
                  }
                },
              ),
              header('About'),
              ListTile(
                leading: Image.asset('assets/icon.png', width: 40, height: 40),
                title: const Text("Let's get it done."),
                subtitle: Text('Version $appVersion', style: TextStyle(color: muted)),
              ),
            ],
          );
        },
      ),
    );
  }
}
