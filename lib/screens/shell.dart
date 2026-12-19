import 'package:material_ui/material_ui.dart';

import '../data/settings_store.dart';
import '../data/task_store.dart';
import 'calendar_screen.dart';
import 'home_screen.dart';

/// Bottom tabs: Tasks and Calendar.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.store, this.settings});

  final TaskStore store;
  final SettingsStore? settings;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          HomeScreen(store: widget.store, settings: widget.settings),
          CalendarScreen(store: widget.store),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 64,
        selectedIndex: _tab,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.check_box_outlined),
            selectedIcon: Icon(Icons.check_box),
            label: 'Tasks',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Calendar',
          ),
        ],
      ),
    );
  }
}
