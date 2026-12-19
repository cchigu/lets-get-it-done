import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// Opens the on-phone database. Each milestone that needs new columns
/// bumps [version] and adds a step in [_upgrade].
class AppDatabase {
  static const version = 8;

  static Future<Database> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), 'lets_get_it_done.db');
    return f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: version,
        onCreate: (db, v) => _upgrade(db, 0, v),
        onUpgrade: _upgrade,
      ),
    );
  }

  static Future<void> _upgrade(Database db, int from, int to) async {
    if (from < 1) {
      await db.execute('''
        CREATE TABLE tasks (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          notes TEXT NOT NULL DEFAULT '',
          list_id TEXT,
          schedule TEXT NOT NULL,
          due_at INTEGER,
          has_time INTEGER NOT NULL DEFAULT 0,
          range_start INTEGER,
          range_end INTEGER,
          completed_at INTEGER,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          deleted INTEGER NOT NULL DEFAULT 0
        )
      ''');
    }
    if (from < 2) {
      // Milestone 2: reminders, alarm tone, "can start early".
      await db.execute('ALTER TABLE tasks ADD COLUMN start_at INTEGER');
      await db.execute("ALTER TABLE tasks ADD COLUMN reminders TEXT NOT NULL DEFAULT '[]'");
      await db.execute('ALTER TABLE tasks ADD COLUMN alarm_tone TEXT');
      await db.execute('ALTER TABLE tasks ADD COLUMN alarm_tone_title TEXT');
    }
    if (from < 3) {
      // Milestone 3: repeating tasks.
      await db.execute('ALTER TABLE tasks ADD COLUMN recurrence TEXT');
      await db.execute('ALTER TABLE tasks ADD COLUMN series_id TEXT');
    }
    if (from < 4) {
      // Milestone 4: daily nudges while pending, app settings.
      await db.execute('ALTER TABLE tasks ADD COLUMN nudge INTEGER NOT NULL DEFAULT 0');
      await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    }
    if (from < 5) {
      // Milestone 5: "Clear" hides finished tasks but keeps them for history.
      await db.execute('ALTER TABLE tasks ADD COLUMN archived INTEGER NOT NULL DEFAULT 0');
    }
    if (from < 6) {
      // Milestone 6: lists, which can sit inside other lists.
      await db.execute('''
        CREATE TABLE lists (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          parent_id TEXT,
          icon TEXT NOT NULL DEFAULT 'list',
          position INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          deleted INTEGER NOT NULL DEFAULT 0
        )
      ''');
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final (i, (name, icon)) in [('Groceries', 'cart'), ('To buy', 'bag')].indexed) {
        await db.insert('lists', {
          'id': const Uuid().v4(),
          'name': name,
          'icon': icon,
          'position': i,
          'created_at': now,
          'updated_at': now,
        });
      }
    }
    if (from < 7) {
      // Milestone 6, part 2: remember items for quick re-adding, and keep
      // whole lists each time their checked items are cleared.
      await db.execute('''
        CREATE TABLE list_items (
          list_id TEXT NOT NULL,
          key TEXT NOT NULL,
          title TEXT NOT NULL,
          uses INTEGER NOT NULL DEFAULT 1,
          last_used INTEGER NOT NULL,
          PRIMARY KEY (list_id, key)
        )
      ''');
      await db.execute('''
        CREATE TABLE past_lists (
          id TEXT PRIMARY KEY,
          list_id TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          items TEXT NOT NULL
        )
      ''');
      // Start the memory with what's already been on lists. (SQLite takes the
      // bare title from the row with the latest created_at.)
      await db.execute('''
        INSERT INTO list_items (list_id, key, title, uses, last_used)
        SELECT list_id, lower(trim(title)), trim(title), count(*), max(created_at)
        FROM tasks
        WHERE list_id IS NOT NULL AND deleted = 0 AND trim(title) != ''
        GROUP BY list_id, lower(trim(title))
      ''');
    }
    if (from < 8) {
      // Milestone 8: cloud sync. Every synced table gets updated_at + deleted
      // (deletions sync as deleted = 1) and a synced flag: 0 = changed here
      // and not uploaded yet. New rows start at 0; the triggers below set it
      // back to 0 whenever a synced row is changed here. Rows coming from the
      // cloud are written with INSERT OR REPLACE and synced = 1, which fires
      // no update trigger.
      await db.execute('ALTER TABLE tasks ADD COLUMN synced INTEGER NOT NULL DEFAULT 0');
      await db.execute('ALTER TABLE lists ADD COLUMN synced INTEGER NOT NULL DEFAULT 0');
      for (final table in ['list_items', 'past_lists']) {
        await db.execute('ALTER TABLE $table ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0');
        await db.execute('ALTER TABLE $table ADD COLUMN deleted INTEGER NOT NULL DEFAULT 0');
        await db.execute('ALTER TABLE $table ADD COLUMN synced INTEGER NOT NULL DEFAULT 0');
      }
      await db.execute('UPDATE list_items SET updated_at = last_used');
      await db.execute('UPDATE past_lists SET updated_at = created_at');
      for (final table in syncedTables) {
        await db.execute('''
          CREATE TRIGGER ${table}_changed AFTER UPDATE ON $table
          WHEN OLD.synced = 1 AND NEW.synced = 1
          BEGIN UPDATE $table SET synced = 0 WHERE rowid = NEW.rowid; END
        ''');
      }
    }
  }

  /// Tables that sync to the cloud.
  static const syncedTables = ['tasks', 'lists', 'list_items', 'past_lists'];
}
