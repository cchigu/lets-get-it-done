/// One reminder on a task. Either relative ("1 day before it's due") or at a
/// fixed date and time. If [alarm] is on it rings with the task's alarm tone
/// until you deal with it, instead of a normal notification.
class Reminder {
  const Reminder.before(int minutes, {this.alarm = false})
      : minutesBefore = minutes,
        at = null;

  const Reminder.at(DateTime this.at, {this.alarm = false}) : minutesBefore = null;

  /// Minutes before the task's due moment. 0 = right when it's due.
  final int? minutesBefore;

  /// A fixed date and time.
  final DateTime? at;

  final bool alarm;

  bool get isRelative => minutesBefore != null;

  Reminder withAlarm(bool alarm) => isRelative
      ? Reminder.before(minutesBefore!, alarm: alarm)
      : Reminder.at(at!, alarm: alarm);

  Map<String, Object> toJson() => {
        'b': ?minutesBefore,
        'a': ?at?.millisecondsSinceEpoch,
        if (alarm) 'x': true,
      };

  static Reminder fromJson(Map<String, dynamic> j) {
    final alarm = j['x'] == true;
    return j.containsKey('b')
        ? Reminder.before(j['b'] as int, alarm: alarm)
        : Reminder.at(DateTime.fromMillisecondsSinceEpoch(j['a'] as int), alarm: alarm);
  }

  @override
  bool operator ==(Object other) =>
      other is Reminder &&
      other.minutesBefore == minutesBefore &&
      other.at == at &&
      other.alarm == alarm;

  @override
  int get hashCode => Object.hash(minutesBefore, at, alarm);
}
