import '../core/utils/formatters.dart';

/// A single recording window inside a duty-cycle configuration.
///
/// Times are stored as minutes from midnight so a window may cross midnight
/// (for example 22:30 → 02:00) without special-casing at every call site.
class DutyCycle {
  const DutyCycle({
    required this.id,
    required this.label,
    required this.startMinutes,
    required this.endMinutes,
    required this.days,
    this.enabled = true,
    this.isDemo = false,
  });

  static const minutesPerDay = 1440;

  final String id;
  final String label;
  final int startMinutes;
  final int endMinutes;

  /// Days this window runs on, using `DateTime.monday` … `DateTime.sunday`.
  final Set<int> days;
  final bool enabled;
  final bool isDemo;

  bool get crossesMidnight => endMinutes <= startMinutes;

  bool get isAllDays => days.length == 7;

  bool get hasDays => days.isNotEmpty;

  /// Total minutes this window records for, accounting for midnight.
  int get durationMinutes => crossesMidnight
      ? (minutesPerDay - startMinutes) + endMinutes
      : endMinutes - startMinutes;

  /// A window with zero length or no selected days is not valid.
  bool get isValid => startMinutes != endMinutes && hasDays;

  String get formattedStart => Formatters.minutesOfDay(startMinutes);

  String get formattedEnd => Formatters.minutesOfDay(endMinutes);

  String get formattedRange => '$formattedStart – $formattedEnd';

  int get totalWeeklyMinutes => durationMinutes * days.length;

  /// `17:00 – 22:00 · 5 h`, used in list subtitles.
  String get summary =>
      '$formattedRange · ${Formatters.compactDuration(durationMinutes * 60)}';

  String get daysLabel {
    if (!hasDays) return 'No days selected';
    if (isAllDays) return 'Every day';
    const names = {
      DateTime.monday: 'Mon',
      DateTime.tuesday: 'Tue',
      DateTime.wednesday: 'Wed',
      DateTime.thursday: 'Thu',
      DateTime.friday: 'Fri',
      DateTime.saturday: 'Sat',
      DateTime.sunday: 'Sun',
    };
    final ordered = days.toList()..sort();
    return ordered.map((day) => names[day] ?? '?').join(', ');
  }

  /// Intervals in minutes-from-midnight this window occupies on [weekday].
  ///
  /// A window that crosses midnight contributes its tail (`0 … end`) to the
  /// following day, which is what makes overlap detection correct.
  List<DutyCycleInterval> intervalsOn(int weekday) {
    final intervals = <DutyCycleInterval>[];
    if (!enabled || !hasDays) return intervals;

    final previousDay = weekday == DateTime.monday
        ? DateTime.sunday
        : weekday - 1;

    if (days.contains(weekday)) {
      if (crossesMidnight) {
        intervals.add(DutyCycleInterval(startMinutes, minutesPerDay));
        intervals.add(DutyCycleInterval(0, endMinutes));
      } else {
        intervals.add(DutyCycleInterval(startMinutes, endMinutes));
      }
    }

    // Tail of the previous day's window spilling into this day.
    if (crossesMidnight && days.contains(previousDay) && endMinutes > 0) {
      intervals.add(DutyCycleInterval(0, endMinutes));
    }

    return intervals;
  }

  /// True when this window and [other] cover the same minute on any day.
  bool overlapsWith(DutyCycle other) {
    for (var weekday = DateTime.monday; weekday <= DateTime.sunday; weekday++) {
      final mine = intervalsOn(weekday);
      if (mine.isEmpty) continue;
      final theirs = other.intervalsOn(weekday);
      for (final a in mine) {
        for (final b in theirs) {
          if (a.overlaps(b)) return true;
        }
      }
    }
    return false;
  }

  /// True when the window is active at [moment].
  bool isActiveAt(DateTime moment) {
    if (!enabled || !hasDays) return false;
    final minutes = moment.hour * 60 + moment.minute;
    return intervalsOn(
      moment.weekday,
    ).any((interval) => interval.contains(minutes));
  }

  DutyCycle copyWith({
    String? id,
    String? label,
    int? startMinutes,
    int? endMinutes,
    Set<int>? days,
    bool? enabled,
    bool? isDemo,
  }) {
    return DutyCycle(
      id: id ?? this.id,
      label: label ?? this.label,
      startMinutes: startMinutes ?? this.startMinutes,
      endMinutes: endMinutes ?? this.endMinutes,
      days: days ?? this.days,
      enabled: enabled ?? this.enabled,
      isDemo: isDemo ?? this.isDemo,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'startMinutes': startMinutes,
    'endMinutes': endMinutes,
    'days': days.toList()..sort(),
    'enabled': enabled,
  };

  factory DutyCycle.fromJson(Map<String, dynamic> json) {
    final rawDays = json['days'];
    final parsedDays = rawDays is List
        ? rawDays.whereType<num>().map((day) => day.toInt()).toSet()
        : <int>{};

    return DutyCycle(
      id: json['id'] as String? ?? 'dc',
      label: json['label'] as String? ?? 'Duty cycle',
      startMinutes: (json['startMinutes'] as num?)?.toInt() ?? 0,
      endMinutes: (json['endMinutes'] as num?)?.toInt() ?? 0,
      days: parsedDays,
      enabled: json['enabled'] as bool? ?? true,
    );
  }

  static const allWeekdays = {
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
    DateTime.saturday,
    DateTime.sunday,
  };
}

/// Half-open interval in minutes-from-midnight: `[start, end)`.
class DutyCycleInterval {
  const DutyCycleInterval(this.start, this.end);

  final int start;
  final int end;

  bool contains(int minute) => minute >= start && minute < end;

  bool overlaps(DutyCycleInterval other) =>
      start < other.end && other.start < end;
}
