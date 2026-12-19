import 'dart:async';
import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

import '../data/app_database.dart';
import '../data/list_store.dart';
import '../data/settings_store.dart';
import '../data/task_store.dart';
import '../logic/widget_data.dart';
import 'notifications.dart';

/// What a tap on the widget asked for.
sealed class WidgetLaunch {}

class OpenTask extends WidgetLaunch {
  OpenTask(this.taskId);
  final String taskId;
}

class AddTask extends WidgetLaunch {}

/// Keeps the home-screen widget (Kotlin: TaskWidget) up to date.
class HomeWidget {
  HomeWidget._();
  static final instance = HomeWidget._();

  static const _channel = MethodChannel('lets_get_it_done/widget');

  String? _last;
  Timer? _timer;
  final _launches = StreamController<WidgetLaunch>.broadcast();

  /// Taps on the widget while the app is already open.
  Stream<WidgetLaunch> get launches => _launches.stream;

  /// Pushes to the widget whenever tasks or lists change (a moment later, so
  /// a burst of changes sends once).
  void attach(TaskStore tasks, ListStore? lists) {
    void changed() {
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 500), () => push(tasks, lists));
    }

    tasks.addListener(changed);
    lists?.addListener(changed);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') {
        final l = _decode(call.arguments);
        if (l != null) _launches.add(l);
      }
    });
    unawaited(push(tasks, lists));
  }

  /// Sends what the widget should show. Skipped if nothing changed.
  Future<void> push(TaskStore tasks, ListStore? lists, {DateTime? now}) async {
    final data = buildWidgetData(
      tasks.tasks,
      now ?? DateTime.now(),
      listName: lists == null ? null : (id) => lists.byId(id)?.name,
    );
    final json = jsonEncode(data);
    if (json == _last) return;
    try {
      await _channel.invokeMethod<void>('update', json);
      _last = json;
    } on Object {
      // Not on Android (tests), or no widget support.
    }
  }

  /// If the app was opened from the widget.
  Future<WidgetLaunch?> takeLaunch() async {
    try {
      return _decode(await _channel.invokeMethod<Object?>('takeLaunch'));
    } on Object {
      return null;
    }
  }

  static WidgetLaunch? _decode(Object? args) {
    if (args is! Map) return null;
    final id = args['taskId'];
    if (id is String && id.isNotEmpty) return OpenTask(id);
    if (args['add'] == true) return AddTask();
    return null;
  }
}

/// The tick box on the widget. Kotlin (WidgetCheckReceiver) runs this in the
/// background with the task's id, then shuts it down once it says finished.
@pragma('vm:entry-point')
Future<void> widgetCheckOff(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  const channel = MethodChannel('lets_get_it_done/widget');
  try {
    final notifications = Notifications.instance;
    try {
      await notifications.init();
    } on Object {
      // Still check it off; reminders catch up when the app opens.
    }
    final db = await AppDatabase.open();
    notifications.settings = await SettingsStore(db).load();
    final tasks = TaskStore(db, reminders: notifications);
    final lists = ListStore(db);
    await tasks.load();
    await lists.load();
    final task = args.isEmpty ? null : tasks.byId(args.first);
    if (task != null && !task.isDone) await tasks.complete(task);
    await notifications.syncDigest(tasks.tasks);
    await HomeWidget.instance.push(tasks, lists);
  } finally {
    await channel.invokeMethod<void>('finished');
  }
}
