import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/list_store.dart';
import '../data/settings_store.dart';
import '../data/task_store.dart';
import '../logic/labels.dart';
import '../logic/sections.dart';
import '../models/task.dart';
import '../widgets/task_tile.dart';
import '../services/cloud.dart';
import 'settings_screen.dart';
import 'task_editor.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.store,
    this.settings,
    this.lists,
    this.cloud,
    this.clock = DateTime.now,
  });

  final TaskStore store;
  final SettingsStore? settings;
  final ListStore? lists;
  final Cloud? cloud;
  final DateTime Function() clock;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Timer? _tick;
  bool _showDone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Once a minute: re-sort so tasks slide into Overdue on time, and pick up
    // anything marked Done from a notification.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => widget.store.load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.store.load();
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _openEditor([Task? task]) async {
    final result = await showTaskEditor(context, widget.store,
        task: task, now: widget.clock(), lists: widget.lists);
    if (result == EditorResult.deleted && task != null) _deleted(task);
  }

  Future<void> _toggle(Task task) async {
    final messenger = ScaffoldMessenger.of(context);
    final c = await widget.store.toggleDone(task);
    final next = c.next;
    if (next == null) return;
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(
      // Undo messages go away by themselves (newer Flutter keeps them by default).
      persist: false,
      duration: const Duration(seconds: 4),
      content: Text('Done · next ${nextLabel(next, widget.clock())}'),
      action: SnackBarAction(label: 'Undo', onPressed: () => widget.store.undo(c)),
    ));
  }

  void _deleted(Task task) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(
      // Undo messages go away by themselves (newer Flutter keeps them by default).
      persist: false,
      duration: const Duration(seconds: 4),
      content: Text('Deleted "${task.title}"'),
      action: SnackBarAction(label: 'Undo', onPressed: () => widget.store.restore(task)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([widget.store, ?widget.lists]),
        builder: (context, _) {
          final now = widget.clock();
          final sections =
              buildSections(widget.store.tasks.where((t) => t.showsOutsideList), now);
          final open = sections.where((s) => s.kind != SectionKind.done).toList();
          final done = sections.where((s) => s.kind == SectionKind.done).firstOrNull;

          return CustomScrollView(
            slivers: [
              SliverAppBar.large(
                title: const Text("Let's get it done."),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      DateFormat('EEE, MMM d').format(now),
                      style: theme.textTheme.labelLarge
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  if (widget.settings != null)
                    IconButton(
                      tooltip: 'Settings',
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) =>
                            SettingsScreen(
                                settings: widget.settings!,
                                store: widget.store,
                                lists: widget.lists,
                                cloud: widget.cloud),
                      )),
                    ),
                ],
              ),
              if (open.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      done == null ? 'Nothing to do yet.\nTap + to add a task.' : 'All done. Nice.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
              for (final s in open) ...[
                _SectionHeader(section: s),
                SliverList.builder(
                  itemCount: s.tasks.length,
                  itemBuilder: (context, i) => _tile(s.tasks[i], now, s.kind),
                ),
              ],
              if (done != null) ...[
                SliverToBoxAdapter(
                  child: _DoneHeader(
                    count: done.tasks.length,
                    expanded: _showDone,
                    onToggle: () => setState(() => _showDone = !_showDone),
                    onClear: widget.store.clearDone,
                  ),
                ),
                if (_showDone)
                  SliverList.builder(
                    itemCount: done.tasks.length,
                    itemBuilder: (context, i) => _tile(done.tasks[i], now, SectionKind.done),
                  ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 96)),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'tasks-add',
        tooltip: 'Add task',
        onPressed: _openEditor,
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _tile(Task t, DateTime now, SectionKind kind) => TaskTile(
        key: ValueKey(t.id),
        task: t,
        now: now,
        overdue: kind == SectionKind.overdue,
        listName: t.listId == null ? null : widget.lists?.byId(t.listId)?.name,
        onToggle: () => _toggle(t),
        onTap: () => _openEditor(t),
        onDismissed: () {
          widget.store.delete(t);
          _deleted(t);
        },
      );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.section});
  final Section section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = section.kind == SectionKind.overdue
        ? theme.colorScheme.error
        : theme.colorScheme.primary;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
        child: Text(
          '${section.title}  ${section.tasks.length}',
          style: theme.textTheme.labelLarge?.copyWith(color: color, letterSpacing: 0.5),
        ),
      ),
    );
  }
}

class _DoneHeader extends StatelessWidget {
  const _DoneHeader({
    required this.count,
    required this.expanded,
    required this.onToggle,
    required this.onClear,
  });

  final int count;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      child: Row(
        children: [
          TextButton.icon(
            onPressed: onToggle,
            icon: Icon(expanded ? Icons.expand_less : Icons.expand_more, color: muted),
            label: Text('Done  $count', style: TextStyle(color: muted)),
          ),
          const Spacer(),
          if (expanded)
            TextButton(
              onPressed: onClear,
              child: Text('Clear', style: TextStyle(color: muted)),
            ),
        ],
      ),
    );
  }
}
