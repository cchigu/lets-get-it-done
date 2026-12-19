/// One reminder on a task. Three kinds:
///  * [Reminder.before]: a set time before the due moment ("1 day 2 hours before").
///  * [Reminder.onDay]: N days before the due day (or a range's last day) at a
///    clock time ("the day before at 8:00 PM", "on the day at 7:30 AM").
///  * [Reminder.at]: a fixed date and time.
/// The first two move along with repeating tasks. If [alarm] is on it rings
/// with the task's alarm tone until you deal with it.
class Reminder {
  const Reminder.before(int minutes, {this.alarm = false})
      : minutesBefore = minutes,
        daysBefore = null,
        minuteOfDay = null,
        at = null;

  const Reminder.onDay(int days, int this.minuteOfDay, {this.alarm = false})
      : daysBefore = days,
        minutesBefore = null,
        at = null;

  const Reminder.at(DateTime this.at, {this.alarm = false})
      : minutesBefore = null,
        daysBefore = null,
        minuteOfDay = null;

  /// For [Reminder.before]: minutes before the due moment. 0 = right when due.
  final int? minutesBefore;

  /// For [Reminder.onDay]: days before the due day, and the clock time as
  /// minutes after midnight (7:30 AM = 450).
  final int? daysBefore;
  final int? minuteOfDay;

  /// For [Reminder.at]: a fixed date and time.
  final DateTime? at;

  final bool alarm;

  /// True if it depends on the task's date (so it moves with the task).
  bool get isRelative => minutesBefore != null || daysBefore != null;
  bool get isOnDay => daysBefore != null;

  Reminder withAlarm(bool alarm) {
    if (minutesBefore != null) return Reminder.before(minutesBefore!, alarm: alarm);
    if (daysBefore != null) return Reminder.onDay(daysBefore!, minuteOfDay!, alarm: alarm);
    return Reminder.at(at!, alarm: alarm);
  }

  Map<String, Object> toJson() => {
        'b': ?minutesBefore,
        'd': ?daysBefore,
        't': ?minuteOfDay,
        'a': ?at?.millisecondsSinceEpoch,
        if (alarm) 'x': true,
      };

  static Reminder fromJson(Map<String, dynamic> j) {
    final alarm = j['x'] == true;
    if (j.containsKey('b')) return Reminder.before(j['b'] as int, alarm: alarm);
    if (j.containsKey('d')) return Reminder.onDay(j['d'] as int, j['t'] as int, alarm: alarm);
    return Reminder.at(DateTime.fromMillisecondsSinceEpoch(j['a'] as int), alarm: alarm);
  }

  @override
  bool operator ==(Object other) =>
      other is Reminder &&
      other.minutesBefore == minutesBefore &&
      other.daysBefore == daysBefore &&
      other.minuteOfDay == minuteOfDay &&
      other.at == at &&
      other.alarm == alarm;

  @override
  int get hashCode => Object.hash(minutesBefore, daysBefore, minuteOfDay, at, alarm);
}
