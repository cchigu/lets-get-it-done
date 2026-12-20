import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/list_store.dart';
import '../data/task_store.dart';
import '../models/list_memory.dart';

/// "Sat, Dec 19 · 3:40 PM" (with the year if it isn't this year).
String pastListLabel(DateTime d, DateTime now) {
  final day = d.year == now.year ? DateFormat('EEE, MMM d') : DateFormat('EEE, MMM d, y');
  return '${day.format(d)} · ${DateFormat.jm().format(d)}';
}

void _deleteWithUndo(BuildContext context, ListStore lists, PastList past) {
  lists.deletePastList(past);
  final messenger = ScaffoldMessenger.of(context);
  messenger.clearSnackBars();
  messenger.showSnackBar(SnackBar(
    persist: false,
    duration: const Duration(seconds: 4),
    content: const Text('Past list deleted'),
    action: SnackBarAction(label: 'Undo', onPressed: () => lists.restorePastList(past)),
  ));
}

/// Every past version of one list, newest first. A list is saved here each
/// time its checked items are cleared.
class PastListsScreen extends StatelessWidget {
  const PastListsScreen({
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return ListenableBuilder(
      listenable: lists,
      builder: (context, _) {
        final list = lists.byId(listId);
        final pasts = lists.pastLists(listId);
        final now = clock();
        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (list != null)
                  Text(list.name, style: theme.textTheme.labelMedium?.copyWith(color: muted)),
                const Text('Past lists'),
              ],
            ),
          ),
          body: pasts.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'Nothing here yet.\nWhen you clear checked items, the whole list is saved here '
                      'so you can add the same things again.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted),
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: pasts.length,
                  itemBuilder: (context, i) {
                    final p = pasts[i];
                    final n = p.items.length;
                    return Dismissible(
                      key: ValueKey(p.id),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: theme.colorScheme.errorContainer,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 24),
                        child: Icon(Icons.delete_outline, color: theme.colorScheme.onErrorContainer),
                      ),
                      onDismissed: (_) => _deleteWithUndo(context, lists, p),
                      child: ListTile(
                        title: Text(pastListLabel(p.createdAt, now)),
                        subtitle: Text(
                          '$n item${n == 1 ? '' : 's'} · ${p.items.map((i) => i.title).join(', ')}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Icon(Icons.chevron_right, color: muted),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => PastListScreen(
                              past: p, tasks: tasks, lists: lists, clock: clock),
                        )),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

/// One past list: tick what you need again and add it back in one go.
class PastListScreen extends StatefulWidget {
  const PastListScreen({
    super.key,
    required this.past,
    required this.tasks,
    required this.lists,
    this.clock = DateTime.now,
  });

  final PastList past;
  final TaskStore tasks;
  final ListStore lists;
  final DateTime Function() clock;

  @override
  State<PastListScreen> createState() => _PastListScreenState();
}

class _PastListScreenState extends State<PastListScreen> {
  /// Indexes into past.items, one per distinct name.
  late final List<int> _rows;
  late final Set<int> _picked;

  Set<String> get _onList => {
        for (final t in widget.tasks.tasks)
          if (t.listId == widget.past.listId && !t.isDone) itemKey(t.title),
      };

  @override
  void initState() {
    super.initState();
    final seen = <String>{};
    _rows = [
      for (final (i, item) in widget.past.items.indexed)
        if (seen.add(itemKey(item.title))) i,
    ];
    final onList = _onList;
    _picked = {
      for (final i in _rows)
        if (!onList.contains(itemKey(widget.past.items[i].title))) i,
    };
  }

  Future<void> _addPicked() async {
    final onList = _onList;
    final titles = [
      for (final i in _rows)
        if (_picked.contains(i) && !onList.contains(itemKey(widget.past.items[i].title)))
          widget.past.items[i].title,
    ];
    for (final t in titles) {
      await widget.tasks.add(title: t, listId: widget.past.listId);
    }
    if (!mounted) return;
    final name = widget.lists.byId(widget.past.listId)?.name ?? 'the list';
    final messenger = ScaffoldMessenger.of(context);
    // Back to the list itself.
    Navigator.of(context)
      ..pop()
      ..pop();
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(
      content: Text('Added ${titles.length} item${titles.length == 1 ? '' : 's'} to $name'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final past = widget.past;
    return ListenableBuilder(
      listenable: widget.tasks,
      builder: (context, _) {
        final onList = _onList;
        final pickable = [
          for (final i in _rows)
            if (!onList.contains(itemKey(past.items[i].title))) i,
        ];
        final count = pickable.where(_picked.contains).length;
        final allPicked = pickable.isNotEmpty && count == pickable.length;
        final name = widget.lists.byId(past.listId)?.name ?? 'list';
        return Scaffold(
          appBar: AppBar(
            title: Text(pastListLabel(past.createdAt, widget.clock())),
            actions: [
              if (pickable.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    if (allPicked) {
                      _picked.removeAll(pickable);
                    } else {
                      _picked.addAll(pickable);
                    }
                  }),
                  child: Text(allPicked ? 'None' : 'All'),
                ),
              IconButton(
                tooltip: 'Delete past list',
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  _deleteWithUndo(context, widget.lists, past);
                  Navigator.pop(context);
                },
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              for (final i in _rows)
                Builder(builder: (context) {
                  final item = past.items[i];
                  final already = onList.contains(itemKey(item.title));
                  return CheckboxListTile(
                    controlAffinity: ListTileControlAffinity.leading,
                    value: already || _picked.contains(i),
                    onChanged: already
                        ? null
                        : (v) => setState(() => v == true ? _picked.add(i) : _picked.remove(i)),
                    title: Text(item.title),
                    subtitle: already
                        ? Text('Already on the list', style: TextStyle(color: muted))
                        : item.checked
                            ? null
                            : Text('Wasn\'t checked off', style: TextStyle(color: muted)),
                  );
                }),
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: count == 0 ? null : _addPicked,
                icon: const Icon(Icons.playlist_add),
                label: Text(pickable.isEmpty
                    ? 'Everything is already on $name'
                    : count == 0
                        ? 'Tick what you need'
                        : 'Add $count to $name'),
              ),
            ),
          ),
        );
      },
    );
  }
}
