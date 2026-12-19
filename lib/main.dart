import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart' show DynamicColorPlugin;
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'data/app_database.dart';
import 'data/list_store.dart';
import 'data/settings_store.dart';
import 'data/sync_engine.dart';
import 'data/task_store.dart';
import 'firebase_options.dart';
import 'screens/alarm_screen.dart';
import 'screens/shell.dart';
import 'screens/task_editor.dart';
import 'services/cloud.dart';
import 'services/home_widget.dart';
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

  // Milestone 8: back up and sync while signed in.
  Cloud? cloud;
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    final sync = SyncEngine(db);
    sync.onPulled = (tables) async {
      // Changes from another phone: show them, and set up their reminders here.
      if (tables.contains('tasks')) await store.load();
      if (tables.any((t) => t != 'tasks')) await lists.load();
      if (tables.contains('tasks')) {
        unawaited(notifications.resyncAll(store.tasks).catchError((_) {}));
      }
    };
    store.addListener(sync.changed);
    lists.addListener(sync.changed);
    cloud = Cloud(sync);
  } catch (_) {
    // No Firebase: the app works as before, on this phone only.
  }

  final homeWidget = HomeWidget.instance;
  final widgetLaunch = await homeWidget.takeLaunch();

  runApp(LetsGetItDoneApp(
    store: store,
    settings: settings,
    lists: lists,
    accent: accent,
    alarms: notifications.alarms,
    launchAlarm: launchAlarm,
    widgetLaunches: homeWidget.launches,
    widgetLaunch: widgetLaunch,
    cloud: cloud,
  ));

  // Keep the home-screen widget showing the current tasks.
  homeWidget.attach(store, lists);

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
    this.widgetLaunches,
    this.widgetLaunch,
    this.cloud,
  });

  final TaskStore store;
  final SettingsStore? settings;
  final ListStore? lists;
  final Color? accent;
  final Stream<AlarmEvent>? alarms;
  final AlarmEvent? launchAlarm;

  /// Taps on the home-screen widget: open a task, or add one.
  final Stream<WidgetLaunch>? widgetLaunches;
  final WidgetLaunch? widgetLaunch;

  /// Sign-in and sync; null without Firebase (tests).
  final Cloud? cloud;

  @override
  State<LetsGetItDoneApp> createState() => _LetsGetItDoneAppState();
}

class _LetsGetItDoneAppState extends State<LetsGetItDoneApp> {
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<AlarmEvent>? _sub;
  StreamSubscription<WidgetLaunch>? _widgetSub;

  @override
  void initState() {
    super.initState();
    widget.store.listMemory ??= widget.lists; // remember what goes on lists
    _sub = widget.alarms?.listen(_showAlarm);
    final launch = widget.launchAlarm;
    if (launch != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showAlarm(launch));
    }
    _widgetSub = widget.widgetLaunches?.listen(_fromWidget);
    final w = widget.widgetLaunch;
    if (w != null && launch == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fromWidget(w));
    }
  }

  Future<void> _fromWidget(WidgetLaunch l) async {
    final context = _navigator.currentState?.overlay?.context;
    if (context == null) return;
    final now = DateTime.now();
    switch (l) {
      case OpenTask(:final taskId):
        await widget.store.load(); // the widget may have just checked it off
        final task = widget.store.byId(taskId);
        if (task == null || !context.mounted) return;
        await showTaskEditor(context, widget.store, task: task, now: now, lists: widget.lists);
      case AddTask():
        await showTaskEditor(context, widget.store, now: now, lists: widget.lists);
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
    _widgetSub?.cancel();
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
      home: Shell(
          store: widget.store, settings: widget.settings, lists: widget.lists, cloud: widget.cloud),
    );
  }
}
