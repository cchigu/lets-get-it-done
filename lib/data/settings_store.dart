import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

/// App-wide settings, kept in the database so background notification code
/// can read them too.
class Settings {
  const Settings({
    this.digestOn = true,
    this.digestMinute = 6 * 60,
    this.nudgeMinute = 19 * 60,
  });

  /// Morning summary on/off, and when (minutes after midnight).
  final bool digestOn;
  final int digestMinute;

  /// When daily "still pending" nudges go off (minutes after midnight).
  final int nudgeMinute;

  Settings copyWith({bool? digestOn, int? digestMinute, int? nudgeMinute}) => Settings(
        digestOn: digestOn ?? this.digestOn,
        digestMinute: digestMinute ?? this.digestMinute,
        nudgeMinute: nudgeMinute ?? this.nudgeMinute,
      );
}

class SettingsStore extends ChangeNotifier {
  SettingsStore(this._db);
  final Database _db;

  Settings _value = const Settings();
  Settings get value => _value;

  Future<Settings> load() async {
    final rows = await _db.query('settings');
    final m = {for (final r in rows) r['key'] as String: r['value'] as String};
    const d = Settings();
    _value = Settings(
      digestOn: (m['digest_on'] ?? '${d.digestOn}') == 'true',
      digestMinute: int.tryParse(m['digest_minute'] ?? '') ?? d.digestMinute,
      nudgeMinute: int.tryParse(m['nudge_minute'] ?? '') ?? d.nudgeMinute,
    );
    notifyListeners();
    return _value;
  }

  Future<void> save(Settings s) async {
    _value = s;
    notifyListeners();
    final batch = _db.batch();
    for (final e in {
      'digest_on': '${s.digestOn}',
      'digest_minute': '${s.digestMinute}',
      'nudge_minute': '${s.nudgeMinute}',
    }.entries) {
      batch.insert('settings', {'key': e.key, 'value': e.value},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }
}
