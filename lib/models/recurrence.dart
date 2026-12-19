enum Freq { daily, weekly, monthly, yearly }

/// How a task repeats.
class Recurrence {
  const Recurrence({
    required this.freq,
    this.interval = 1,
    this.weekdays = const {},
    this.monthDay,
    this.fromCompletion = false,
    this.until,
  });

  final Freq freq;

  /// Every [interval] days / weeks / months / years.
  final int interval;

  /// For weekly: which days (DateTime.monday = 1 … DateTime.sunday = 7).
  /// Empty = the same weekday as the task.
  final Set<int> weekdays;

  /// For monthly/yearly: the day of the month it's meant to land on, so a
  /// task on the 31st comes back to the 31st after a short month.
  final int? monthDay;

  /// Count the next date from the day it was finished, not from the due date.
  final bool fromCompletion;

  /// Last day it may repeat on. Null = forever.
  final DateTime? until;

  Recurrence copyWith({
    Freq? freq,
    int? interval,
    Set<int>? weekdays,
    int? monthDay,
    bool? fromCompletion,
    DateTime? until,
    bool clearUntil = false,
  }) =>
      Recurrence(
        freq: freq ?? this.freq,
        interval: interval ?? this.interval,
        weekdays: weekdays ?? this.weekdays,
        monthDay: monthDay ?? this.monthDay,
        fromCompletion: fromCompletion ?? this.fromCompletion,
        until: clearUntil ? null : (until ?? this.until),
      );

  Map<String, Object> toJson() => {
        'f': freq.name,
        'i': interval,
        if (weekdays.isNotEmpty) 'w': (weekdays.toList()..sort()),
        'm': ?monthDay,
        if (fromCompletion) 'c': true,
        'u': ?until?.millisecondsSinceEpoch,
      };

  static Recurrence fromJson(Map<String, dynamic> j) => Recurrence(
        freq: Freq.values.byName(j['f'] as String),
        interval: (j['i'] as int?) ?? 1,
        weekdays: {for (final w in (j['w'] as List?) ?? const []) w as int},
        monthDay: j['m'] as int?,
        fromCompletion: j['c'] == true,
        until: j['u'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['u'] as int),
      );

  @override
  bool operator ==(Object other) =>
      other is Recurrence &&
      other.freq == freq &&
      other.interval == interval &&
      other.weekdays.length == weekdays.length &&
      other.weekdays.containsAll(weekdays) &&
      other.monthDay == monthDay &&
      other.fromCompletion == fromCompletion &&
      other.until == until;

  @override
  int get hashCode =>
      Object.hash(freq, interval, Object.hashAllUnordered(weekdays), monthDay, fromCompletion, until);
}
