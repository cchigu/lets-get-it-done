import 'package:material_ui/material_ui.dart' show IconData, Icons;

/// A list like "Groceries" or "To buy". Lists can sit inside other lists.
class TaskList {
  TaskList({
    required this.id,
    required this.name,
    this.parentId,
    this.icon = 'list',
    this.position = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deleted = false,
  });

  final String id;
  final String name;

  /// The list this one sits inside. Null = top level.
  final String? parentId;

  /// One of [listIcons]' keys.
  final String icon;
  final int position;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool deleted;

  IconData get iconData => listIcons[icon] ?? Icons.checklist;

  TaskList copyWith({String? name, String? icon, bool? deleted}) => TaskList(
        id: id,
        name: name ?? this.name,
        parentId: parentId,
        icon: icon ?? this.icon,
        position: position,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
        deleted: deleted ?? this.deleted,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'name': name,
        'parent_id': parentId,
        'icon': icon,
        'position': position,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'deleted': deleted ? 1 : 0,
      };

  static TaskList fromRow(Map<String, Object?> r) => TaskList(
        id: r['id'] as String,
        name: r['name'] as String,
        parentId: r['parent_id'] as String?,
        icon: r['icon'] as String,
        position: r['position'] as int,
        createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
        deleted: r['deleted'] == 1,
      );
}

const listIcons = <String, IconData>{
  'list': Icons.checklist,
  'cart': Icons.shopping_cart_outlined,
  'bag': Icons.shopping_bag_outlined,
  'home': Icons.home_outlined,
  'work': Icons.work_outline,
  'gift': Icons.card_giftcard,
  'travel': Icons.luggage_outlined,
  'star': Icons.star_outline,
  'folder': Icons.folder_outlined,
};
