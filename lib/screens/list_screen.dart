import 'package:material_ui/material_ui.dart';

import '../data/list_store.dart';
import '../data/task_store.dart';
import '../models/list_memory.dart';
import '../models/task.dart';
import '../models/task_list.dart';
import '../widgets/task_tile.dart';
import 'past_lists_screen.dart';
import 'task_editor.dart';

/// Name + icon dialog for a new list or renaming one. Returns (name, icon).
Future<(String, String)?> showListDialog(BuildContext context, {TaskList? list, String? title}) {
  final controller = TextEditingController(text: list?.name ?? '');
  var icon = list?.icon ?? 'list';
  return showDialog<(String, String)>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final scheme = Theme.of(context).colorScheme;
        void submit() {
          final name = controller.text.trim();
          if (name.isNotEmpty) Navigator.pop(context, (name, icon));
        }

        return AlertDialog(
          title: Text(title ?? (list == null ? 'New list' : 'Rename list')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(hintText: 'Name'),
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final e in listIcons.entries)
                    IconButton(
                      tooltip: e.key,
                      isSelected: e.key == icon,
                      style: IconButton.styleFrom(
                        backgroundColor: e.key == icon ? scheme.primaryContainer : null,
                      ),
                      icon: Icon(e.value,
                          color: e.key == icon ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
                      onPressed: () => setState(() => icon = e.key),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: submit, child: Text(list == null ? 'Create' : 'Save')),
          ],
        );
      },
    ),
  );
}

/// A row for a list: icon, name, open-item count.
class ListRow extends StatelessWidget {
  const ListRow({super.key, required this.list, required this.openCount, required this.onTap});
  final TaskList list;
  final int openCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListTile(
      leading: Icon(list.iconData),
      title: Text(list.name),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (openCount > 0) Text('$openCount', style: TextStyle(color: muted)),
          Icon(Icons.chevron_right, color: muted),
        ],
      ),
      onTap: onTap,
    );
  }
}

void openList(BuildContext context, TaskList list, TaskStore tasks, ListStore lists) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => ListScreen(listId: list.id, tasks: tasks, lists: lists),
  ));
}

enum _Menu { newSublist, rename, clearChecked, delete }

/// One list: quick add, the lists inside it, its items, and checked items.
class ListScreen extends StatefulWidget {
  const ListScreen({
    super.key,
    required this.listId,
    required this.tasks,
    required this.lists,
    this.clock = DateTime.now,
  });

  final String listId;
  final TaskStore tasks;
  final ListStore lists;
  final DateTime Function() clock;

  @override
  State<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<ListScreen> {
  final _add = TextEditingController();
  final _addFocus = FocusNode();
  bool _showChecked = true;

  @override
  void initState() {
    super.initState();
    _add.addListener(_typed);
  }

  void _typed() => setState(() {}); // update suggestions

  @override
  void dispose() {
    _add.removeListener(_typed);
    _add.dispose();
    _addFocus.dispose();
    super.dispose();
  }

  Future<void> _quickAdd() async {
    final title = _add.text.trim();
    if (title.isEmpty) return;
    _add.clear();
    _addFocus.requestFocus(); // ready for the next item
    await widget.tasks.add(title: title, listId: widget.listId);
  }

  Future<void> _addAgain(RememberedItem item) async {
    if (_add.text.isNotEmpty) _add.clear();
    await widget.tasks.add(title: item.title, listId: widget.listId);
  }

  Future<void> _forget(RememberedItem item) async {
    await widget.lists.forget(widget.listId, item.title);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(
      persist: false,
      duration: const Duration(seconds: 4),
      content: Text('Won\'t suggest "${item.title}" any more'),
      action: SnackBarAction(label: 'Undo', onPressed: () => widget.lists.restoreRemembered(item)),
    ));
  }

  Future<void> _menu(_Menu choice, TaskList list) async {
    switch (choice) {
      case _Menu.newSublist:
        final r = await showListDialog(context, title: 'New list inside ${list.name}');
        if (r != null) await widget.lists.add(r.$1, parentId: list.id, icon: r.$2);
      case _Menu.rename:
        final r = await showListDialog(context, list: list);
        if (r != null) await widget.lists.save(list.copyWith(name: r.$1, icon: r.$2));
      case _Menu.clearChecked:
        await widget.tasks.clearChecked(list.id);
      case _Menu.delete:
        final ids = widget.lists.withDescendants(list.id);
        final items = widget.tasks.tasks.where((t) => ids.contains(t.listId)).length;
        final sub = ids.length - 1;
        final ok = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Delete "${list.name}"?'),
            content: Text('${[
              if (sub > 0) '$sub list${sub == 1 ? '' : 's'} inside it',
              '$items item${items == 1 ? '' : 's'}',
            ].join(' and ')} will be deleted too.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (ok == true) {
          await widget.lists.delete(list, widget.tasks);
          if (mounted) Navigator.pop(context);
        }
    }
  }

  void _deleted(Task task) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(
      // Undo messages go away by themselves (newer Flutter keeps them by default).
      persist: false,
      duration: const Duration(seconds: 4),
      content: Text('Deleted "${task.title}"'),
      action: SnackBarAction(label: 'Undo', onPressed: () => widget.tasks.restore(task)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    return ListenableBuilder(
      listenable: Listenable.merge([widget.tasks, widget.lists]),
      builder: (context, _) {
        final list = widget.lists.byId(widget.listId);
        if (list == null) return const Scaffold(); // just deleted
        final now = widget.clock();
        final parents = widget.lists.trail(list.id)..removeLast();
        final sublists = widget.lists.children(list.id);
        final items = widget.tasks.tasks.where((t) => t.listId == list.id).toList();
        final open = items.where((t) => !t.isDone).toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        final checked = items.where((t) => t.isDone).toList()
          ..sort((a, b) => b.completedAt!.compareTo(a.completedAt!));
        final suggestions = suggestItems(
          widget.lists.remembered(list.id),
          _add.text,
          exclude: {for (final t in open) itemKey(t.title)},
        );

        Widget tile(Task t) => TaskTile(
              key: ValueKey(t.id),
              task: t,
              now: now,
              onToggle: () => widget.tasks.toggleDone(t),
              onTap: () => showTaskEditor(context, widget.tasks,
                  task: t, now: now, lists: widget.lists),
              onDismissed: () {
                widget.tasks.delete(t);
                _deleted(t);
              },
            );

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (parents.isNotEmpty)
                  Text(parents.map((l) => l.name).join(' › '),
                      style: theme.textTheme.labelMedium?.copyWith(color: muted)),
                Text(list.name),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Past lists',
                icon: const Icon(Icons.history),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) =>
                      PastListsScreen(listId: list.id, tasks: widget.tasks, lists: widget.lists),
                )),
              ),
              PopupMenuButton<_Menu>(
                onSelected: (c) => _menu(c, list),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: _Menu.newSublist, child: Text('New list inside')),
                  const PopupMenuItem(value: _Menu.rename, child: Text('Rename / icon')),
                  if (checked.isNotEmpty)
                    const PopupMenuItem(value: _Menu.clearChecked, child: Text('Clear checked')),
                  const PopupMenuItem(value: _Menu.delete, child: Text('Delete list')),
                ],
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 48),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                child: TextField(
                  controller: _add,
                  focusNode: _addFocus,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    hintText: 'Add an item',
                    prefixIcon: const Icon(Icons.add),
                    border: InputBorder.none,
                    suffixIcon: IconButton(
                      tooltip: 'Add',
                      icon: const Icon(Icons.keyboard_return),
                      onPressed: _quickAdd,
                    ),
                  ),
                  onSubmitted: (_) => _quickAdd(),
                ),
              ),
              if (suggestions.isNotEmpty)
                SizedBox(
                  height: 48,
                  child: ListView(
                    key: const Key('suggestions'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final m in suggestions)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onLongPress: () => _forget(m),
                            child: ActionChip(
                              avatar: const Icon(Icons.add, size: 18),
                              label: Text(m.title),
                              onPressed: () => _addAgain(m),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              for (final l in sublists)
                ListRow(
                  list: l,
                  openCount: widget.tasks.openCount(widget.lists.withDescendants(l.id)),
                  onTap: () => openList(context, l, widget.tasks, widget.lists),
                ),
              if (sublists.isNotEmpty) const Divider(indent: 16, endIndent: 16),
              ...open.map(tile),
              if (open.isEmpty && sublists.isEmpty && checked.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text('Empty. Add an item above, or a list inside this one from ⋮.',
                      textAlign: TextAlign.center, style: TextStyle(color: muted)),
                ),
              if (checked.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                  child: Row(
                    children: [
                      TextButton.icon(
                        onPressed: () => setState(() => _showChecked = !_showChecked),
                        icon: Icon(_showChecked ? Icons.expand_less : Icons.expand_more, color: muted),
                        label: Text('Checked  ${checked.length}', style: TextStyle(color: muted)),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => widget.tasks.clearChecked(list.id),
                        child: Text('Clear', style: TextStyle(color: muted)),
                      ),
                    ],
                  ),
                ),
                if (_showChecked) ...checked.map(tile),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// The Lists tab: top-level lists.
class ListsScreen extends StatelessWidget {
  const ListsScreen({super.key, required this.tasks, required this.lists});

  final TaskStore tasks;
  final ListStore lists;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([tasks, lists]),
        builder: (context, _) {
          final top = lists.children(null);
          return CustomScrollView(
            slivers: [
              const SliverAppBar.large(title: Text('Lists')),
              if (top.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text('No lists yet.\nTap + to make one.',
                        textAlign: TextAlign.center, style: TextStyle(color: muted)),
                  ),
                ),
              SliverList.builder(
                itemCount: top.length,
                itemBuilder: (context, i) => ListRow(
                  list: top[i],
                  openCount: tasks.openCount(lists.withDescendants(top[i].id)),
                  onTap: () => openList(context, top[i], tasks, lists),
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'lists-add',
        tooltip: 'New list',
        onPressed: () async {
          final r = await showListDialog(context);
          if (r != null) await lists.add(r.$1, icon: r.$2);
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
