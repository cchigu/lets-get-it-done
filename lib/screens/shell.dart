import 'package:material_ui/material_ui.dart';

import '../data/list_store.dart';
import '../data/settings_store.dart';
import '../data/task_store.dart';
import '../services/cloud.dart';
import 'calendar_screen.dart';
import 'home_screen.dart';
import 'list_screen.dart';

/// Bottom tabs: Tasks, Lists, Calendar.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.store, this.settings, this.lists, this.cloud});

  final TaskStore store;
  final SettingsStore? settings;
  final ListStore? lists;
  final Cloud? cloud;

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
          HomeScreen(
              store: widget.store,
              settings: widget.settings,
              lists: widget.lists,
              cloud: widget.cloud),
          if (widget.lists != null) ListsScreen(tasks: widget.store, lists: widget.lists!),
          CalendarScreen(store: widget.store, lists: widget.lists),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 64,
        selectedIndex: _tab,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.check_box_outlined),
            selectedIcon: Icon(Icons.check_box),
            label: 'Tasks',
          ),
          if (widget.lists != null)
            const NavigationDestination(
              icon: Icon(Icons.checklist_outlined),
              selectedIcon: Icon(Icons.checklist),
              label: 'Lists',
            ),
          const NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month),
            label: 'Calendar',
          ),
        ],
      ),
    );
  }
}
