import 'dart:convert';

/// Lower-cased, trimmed, single-spaced: "  Oat  Milk " and "oat milk" match.
String itemKey(String title) => title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// An item that has been on a list before, remembered for quick re-adding.
class RememberedItem {
  RememberedItem({
    required this.listId,
    required this.title,
    required this.uses,
    required this.lastUsed,
  });

  final String listId;

  /// As last typed: "Oat milk".
  final String title;

  /// How many times it has been put on the list.
  final int uses;
  final DateTime lastUsed;

  String get key => itemKey(title);

  RememberedItem used(String title, DateTime at) =>
      RememberedItem(listId: listId, title: title.trim(), uses: uses + 1, lastUsed: at);

  Map<String, Object?> toRow({bool deleted = false}) => {
        'list_id': listId,
        'key': key,
        'title': title,
        'uses': uses,
        'last_used': lastUsed.millisecondsSinceEpoch,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
        'deleted': deleted ? 1 : 0,
      };

  static RememberedItem fromRow(Map<String, Object?> r) => RememberedItem(
        listId: r['list_id'] as String,
        title: r['title'] as String,
        uses: r['uses'] as int,
        lastUsed: DateTime.fromMillisecondsSinceEpoch(r['last_used'] as int),
      );
}

/// One line of a past list.
class PastItem {
  const PastItem(this.title, {this.checked = true});
  final String title;

  /// Checked off by the time the list was cleared.
  final bool checked;

  Map<String, Object?> toJson() => {'title': title, 'checked': checked};

  static PastItem fromJson(Map<String, Object?> j) =>
      PastItem(j['title'] as String, checked: j['checked'] as bool? ?? true);
}

/// A whole list as it was when its checked items were cleared, e.g. last
/// week's grocery run.
class PastList {
  PastList({required this.id, required this.listId, required this.createdAt, required this.items});

  final String id;
  final String listId;
  final DateTime createdAt;
  final List<PastItem> items;

  int get checkedCount => items.where((i) => i.checked).length;

  Map<String, Object?> toRow({bool deleted = false}) => {
        'id': id,
        'list_id': listId,
        'created_at': createdAt.millisecondsSinceEpoch,
        'items': jsonEncode([for (final i in items) i.toJson()]),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
        'deleted': deleted ? 1 : 0,
      };

  static PastList fromRow(Map<String, Object?> r) => PastList(
        id: r['id'] as String,
        listId: r['list_id'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        items: [
          for (final j in jsonDecode(r['items'] as String) as List)
            PastItem.fromJson((j as Map).cast<String, Object?>()),
        ],
      );
}

/// Remembered items to offer under the quick-add box. With nothing typed: the
/// most used, most recent first. While typing: names that start with the text,
/// then names that contain it. Items already open on the list are left out.
List<RememberedItem> suggestItems(
  Iterable<RememberedItem> remembered,
  String query, {
  Set<String> exclude = const {},
  int limit = 10,
}) {
  final q = itemKey(query);
  final pool = remembered.where((m) => !exclude.contains(m.key) && m.key != q);
  int byUse(RememberedItem a, RememberedItem b) {
    final c = b.uses.compareTo(a.uses);
    return c != 0 ? c : b.lastUsed.compareTo(a.lastUsed);
  }

  if (q.isEmpty) return (pool.toList()..sort(byUse)).take(limit).toList();
  final starts = pool.where((m) => m.key.startsWith(q)).toList()..sort(byUse);
  final words = pool.where((m) => !m.key.startsWith(q) && m.key.contains(' $q')).toList()
    ..sort(byUse);
  final inside = pool
      .where((m) => !m.key.startsWith(q) && !m.key.contains(' $q') && m.key.contains(q))
      .toList()
    ..sort(byUse);
  return [...starts, ...words, ...inside].take(limit).toList();
}
