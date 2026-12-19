import 'package:dynamic_color/dynamic_color.dart' show DynamicColorPlugin;
import 'package:material_ui/material_ui.dart';

import 'data/app_database.dart';
import 'data/task_store.dart';
import 'screens/home_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDatabase.open();
  final store = TaskStore(db);
  await store.load();

  // Material You: pull the accent color from the phone's wallpaper theme.
  Color? accent;
  try {
    final palette = await DynamicColorPlugin.getCorePalette();
    if (palette != null) accent = Color(palette.primary.get(40));
  } catch (_) {
    // Older phones: fall back to the default accent.
  }

  runApp(LetsGetItDoneApp(store: store, accent: accent));
}

class LetsGetItDoneApp extends StatelessWidget {
  const LetsGetItDoneApp({super.key, required this.store, this.accent});

  final TaskStore store;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Let's get it done.",
      debugShowCheckedModeBanner: false,
      // Light or dark follows the phone's setting.
      themeMode: ThemeMode.system,
      theme: buildTheme(Brightness.light, accent),
      darkTheme: buildTheme(Brightness.dark, accent),
      home: HomeScreen(store: store),
    );
  }
}
