import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'app_database.dart';

/// One document in the cloud: a row of one table.
class RemoteDoc {
  const RemoteDoc(this.id, this.data);
  final String id;
  final Map<String, Object?> data;
}

/// Where synced rows live for the signed-in person (Firestore in the app, a
/// fake in tests). One collection per table.
abstract interface class Remote {
  /// Writes rows to [table], keyed by document id.
  Future<void> put(String table, Map<String, Map<String, Object?>> docs);

  /// Every document in [table], then each batch of changes after that.
  Stream<List<RemoteDoc>> watch(String table);
}

enum SyncState { off, syncing, upToDate, failed }

/// Keeps the phone's database and the cloud in step, both ways.
///
/// * Up: rows changed here have synced = 0 (see AppDatabase); they're
///   uploaded and then marked synced, unless they changed again meanwhile.
/// * Down: documents from the cloud replace the row here, unless the row has
///   a newer change of its own that hasn't been uploaded yet. Last change
///   wins; deletions travel as deleted = 1.
class SyncEngine extends ChangeNotifier {
  SyncEngine(this._db, {this.onPulled, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final Database _db;
  final DateTime Function() _clock;

  /// Called (once per burst) after rows came in from the cloud, with the
  /// tables that changed, so the stores can reload.
  Future<void> Function(Set<String> tables)? onPulled;

  static const tables = AppDatabase.syncedTables;
  static const _keys = {
    'tasks': ['id'],
    'lists': ['id'],
    'list_items': ['list_id', 'key'],
    'past_lists': ['id'],
  };

  Remote? _remote;
  final _subs = <StreamSubscription<List<RemoteDoc>>>[];
  final _columns = <String, Map<String, String>>{};
  bool _pushing = false;
  bool _pushAgain = false;
  Timer? _pushTimer;
  Timer? _pulledTimer;
  final _pulledTables = <String>{};

  SyncState _state = SyncState.off;
  SyncState get state => _state;
  DateTime? _lastSynced;
  DateTime? get lastSynced => _lastSynced;
  Object? _error;
  Object? get error => _error;

  bool get running => _remote != null;

  /// Starts syncing [uid]'s data. The first time an account syncs on this
  /// phone, everything here is uploaded too (merged with what's in the cloud).
  Future<void> start(Remote remote, String uid) async {
    await stop();
    _remote = remote;
    final prev = (await _db.query('settings', where: 'key = ?', whereArgs: ['sync_uid']))
        .firstOrNull?['value'];
    if (prev != uid) {
      for (final t in tables) {
        await _db.rawUpdate('UPDATE $t SET synced = 0 WHERE synced = 1');
      }
      await _db.insert('settings', {'key': 'sync_uid', 'value': uid},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    _set(SyncState.syncing);
    for (final t in tables) {
      _subs.add(remote.watch(t).listen(
            (docs) => _pull(t, docs),
            onError: (Object e) => _fail(e),
          ));
    }
    await pushNow();
  }

  /// Stops syncing (signed out). What's on the phone stays.
  Future<void> stop() async {
    _pushTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _remote = null;
    _set(SyncState.off);
  }

  /// Something changed here: upload it a moment later.
  void changed() {
    if (_remote == null) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(seconds: 1), pushNow);
  }

  /// Uploads every row changed here.
  Future<void> pushNow() async {
    final remote = _remote;
    if (remote == null) return;
    if (_pushing) {
      _pushAgain = true;
      return;
    }
    _pushing = true;
    _set(SyncState.syncing);
    try {
      do {
        _pushAgain = false;
        for (final t in tables) {
          final rows = await _db.query(t, where: 'synced = 0');
          if (rows.isEmpty) continue;
          await remote.put(t, {for (final r in rows) docId(t, r): _toDoc(r)});
          if (_remote != remote) return; // signed out meanwhile
          final batch = _db.batch();
          for (final r in rows) {
            final keys = _keys[t]!;
            batch.update(t, {'synced': 1},
                where: '${keys.map((k) => '$k = ?').join(' AND ')} AND updated_at = ? AND synced = 0',
                whereArgs: [...keys.map((k) => r[k]), r['updated_at']]);
          }
          await batch.commit(noResult: true);
        }
      } while (_pushAgain);
      _error = null;
      _lastSynced = _clock();
      _set(SyncState.upToDate);
    } catch (e) {
      _fail(e);
    } finally {
      _pushing = false;
    }
  }

  /// The cloud document id for a row.
  static String docId(String table, Map<String, Object?> row) => table == 'list_items'
      ? Uri.encodeComponent('${row['list_id']}|${row['key']}')
      : row['id'] as String;

  static Map<String, Object?> _toDoc(Map<String, Object?> row) =>
      {for (final e in row.entries) if (e.key != 'synced') e.key: e.value};

  Future<Map<String, String>> _columnsOf(String table) async =>
      _columns[table] ??= {
        for (final c in await _db.rawQuery('PRAGMA table_info($table)'))
          c['name'] as String: (c['type'] as String).toUpperCase(),
      };

  /// A cloud document as a row of [table], or null if it's unusable. Fields
  /// this version doesn't know are dropped.
  Future<Map<String, Object?>?> _fromDoc(String table, Map<String, Object?> data) async {
    final cols = await _columnsOf(table);
    final row = <String, Object?>{};
    for (final e in data.entries) {
      final type = cols[e.key];
      if (type == null || e.key == 'synced') continue;
      final v = e.value;
      row[e.key] = type == 'INTEGER' && v is num ? v.toInt() : v;
    }
    final ok = _keys[table]!.every((k) => row[k] is String) && row['updated_at'] is int;
    return ok ? row : null;
  }

  Future<void> _pull(String table, List<RemoteDoc> docs) async {
    var changedHere = false;
    final keys = _keys[table]!;
    for (final d in docs) {
      final row = await _fromDoc(table, d.data);
      if (row == null) continue;
      final local = (await _db.query(table,
              where: keys.map((k) => '$k = ?').join(' AND '),
              whereArgs: [for (final k in keys) row[k]],
              limit: 1))
          .firstOrNull;
      if (local != null) {
        final unsent = local['synced'] == 0;
        if (unsent && (local['updated_at'] as int) >= (row['updated_at'] as int)) continue;
        if (!unsent && row.entries.every((e) => local[e.key] == e.value)) continue;
      }
      await _db.insert(table, {...row, 'synced': 1}, conflictAlgorithm: ConflictAlgorithm.replace);
      changedHere = true;
    }
    if (_remote == null) return;
    if (!_pushing) {
      _error = null;
      _lastSynced = _clock();
      _set(SyncState.upToDate);
    }
    if (changedHere) {
      _pulledTables.add(table);
      _pulledTimer?.cancel();
      _pulledTimer = Timer(const Duration(milliseconds: 300), () {
        final t = {..._pulledTables};
        _pulledTables.clear();
        onPulled?.call(t);
      });
    }
  }

  void _fail(Object e) {
    _error = e;
    _set(SyncState.failed);
  }

  void _set(SyncState s) {
    _state = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    _pulledTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
