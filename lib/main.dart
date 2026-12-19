import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart' show DynamicColorPlugin;
import 'package:material_ui/material_ui.dart';

import 'data/app_database.dart';
import 'data/list_store.dart';
import 'data/settings_store.dart';
import 'data/task_store.dart';
import 'screens/alarm_screen.dart';
import 'screens/shell.dart';
import 'services/notifications.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDatabase.open();
  final store = TaskStore(db);
  await store.load();
  final settings = SettingsStore(db);
  await settings.load();
  final lists = ListStore(db);
  await lists.load();

  final notifications = Notifications.instance;
  notifications.settings = settings.value;
  AlarmEvent? launchAlarm;
  try {
    await notifications.init();
    store.reminders = notifications;
    launchAlarm = await notifications.launchAlarm();
  } catch (_) {
    // Notifications unavailable; the list still works.
  }

  // Material You: pull the accent color from the phone's wallpaper theme.
  Color? accent;
  try {
    final palette = await DynamicColorPlugin.getCorePalette();
    if (palette != null) accent = Color(palette.primary.get(40));
  } catch (_) {
    // Older phones: fall back to the default accent.
  }

  runApp(LetsGetItDoneApp(
    store: store,
    settings: settings,
    lists: lists,
    accent: accent,
    alarms: notifications.alarms,
    launchAlarm: launchAlarm,
  ));

  // Bring scheduled notifications in line with the saved tasks.
  unawaited(notifications.resyncAll(store.tasks).catchError((_) {}));
}

class LetsGetItDoneApp extends StatefulWidget {
  const LetsGetItDoneApp({
    super.key,
    required this.store,
    this.settings,
    this.lists,
    this.accent,
    this.alarms,
    this.launchAlarm,
  });

  final TaskStore store;
  final SettingsStore? settings;
  final ListStore? lists;
  final Color? accent;
  final Stream<AlarmEvent>? alarms;
  final AlarmEvent? launchAlarm;

  @override
  State<LetsGetItDoneApp> createState() => _LetsGetItDoneAppState();
}

class _LetsGetItDoneAppState extends State<LetsGetItDoneApp> {
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<AlarmEvent>? _sub;

  @override
  void initState() {
    super.initState();
    widget.store.listMemory ??= widget.lists; // remember what goes on lists
    _sub = widget.alarms?.listen(_showAlarm);
    final launch = widget.launchAlarm;
    if (launch != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showAlarm(launch));
    }
  }

  Future<void> _showAlarm(AlarmEvent e) async {
    await widget.store.load(); // a notification button may have changed things
    _navigator.currentState?.push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => AlarmScreen(store: widget.store, event: e),
    ));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Let's get it done.",
      navigatorKey: _navigator,
      debugShowCheckedModeBanner: false,
      // Light or dark follows the phone's setting.
      themeMode: ThemeMode.system,
      theme: buildTheme(Brightness.light, widget.accent),
      darkTheme: buildTheme(Brightness.dark, widget.accent),
      home: Shell(store: widget.store, settings: widget.settings, lists: widget.lists),
    );
  }
}
