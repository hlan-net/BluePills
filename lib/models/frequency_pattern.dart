import 'package:bluepills/l10n/app_localizations.dart';
import 'package:bluepills/utils/calendar_days.dart';

/// Represents a frequency pattern for medication scheduling.
///
/// This model supports complex medication schedules including:
/// - Daily medications
/// - Specific days of the week
/// - Custom intervals (every N days)
/// - Multiple times per day
class FrequencyPattern {
  /// Type of frequency pattern
  final FrequencyType type;

  /// Days of the week when medication should be taken (1=Monday, 7=Sunday)
  /// Used when type is SPECIFIC_DAYS
  final List<int> daysOfWeek;

  /// Interval in days for EVERY_N_DAYS pattern
  final int? intervalDays;

  /// Number of times per day to take the medication
  final int timesPerDay;

  /// Specific times during the day when medication should be taken
  final List<DateTime> specificTimes;

  FrequencyPattern({
    required this.type,
    this.daysOfWeek = const [],
    this.intervalDays,
    this.timesPerDay = 1,
    this.specificTimes = const [],
  });

  /// Creates a daily frequency pattern
  factory FrequencyPattern.daily({
    int timesPerDay = 1,
    List<DateTime> specificTimes = const [],
  }) {
    return FrequencyPattern(
      type: FrequencyType.daily,
      timesPerDay: timesPerDay,
      specificTimes: specificTimes,
    );
  }

  /// Creates a specific days of week pattern
  factory FrequencyPattern.specificDays({
    required List<int> daysOfWeek,
    int timesPerDay = 1,
    List<DateTime> specificTimes = const [],
  }) {
    return FrequencyPattern(
      type: FrequencyType.specificDays,
      daysOfWeek: daysOfWeek,
      timesPerDay: timesPerDay,
      specificTimes: specificTimes,
    );
  }

  /// Creates an every N days pattern
  factory FrequencyPattern.everyNDays({
    required int days,
    int timesPerDay = 1,
    List<DateTime> specificTimes = const [],
  }) {
    return FrequencyPattern(
      type: FrequencyType.everyNDays,
      intervalDays: days,
      timesPerDay: timesPerDay,
      specificTimes: specificTimes,
    );
  }

  /// Converts this pattern to a Map for database storage
  Map<String, dynamic> toMap() {
    return {
      'type': type.index,
      'daysOfWeek': daysOfWeek.join(','),
      'intervalDays': intervalDays,
      'timesPerDay': timesPerDay,
      'specificTimes': specificTimes.map((t) => t.toIso8601String()).join(','),
    };
  }

  /// Creates a FrequencyPattern from a database Map
  factory FrequencyPattern.fromMap(Map<String, dynamic> map) {
    return FrequencyPattern(
      type: FrequencyType.values[map['type'] ?? 0],
      daysOfWeek:
          map['daysOfWeek'] != null && map['daysOfWeek'].toString().isNotEmpty
          ? map['daysOfWeek']
                .toString()
                .split(',')
                .map((e) => int.parse(e))
                .toList()
          : [],
      intervalDays: map['intervalDays'],
      timesPerDay: map['timesPerDay'] ?? 1,
      specificTimes:
          map['specificTimes'] != null &&
              map['specificTimes'].toString().isNotEmpty
          ? map['specificTimes']
                .toString()
                .split(',')
                .map((e) => DateTime.parse(e))
                .toList()
          : [],
    );
  }

  /// Returns a human-readable description of this frequency pattern
  String toReadableString(AppLocalizations localizations) {
    switch (type) {
      case FrequencyType.daily:
        return localizations.timesDaily(timesPerDay);
      case FrequencyType.specificDays:
        final dayNames = daysOfWeek
            .map((d) => shortDayName(localizations, d))
            .join(', ');
        return localizations.timesOnDays(timesPerDay, dayNames);
      case FrequencyType.everyNDays:
        final interval = intervalDays;
        if (interval == null || interval == 1) {
          return localizations.everyDay;
        } else {
          return localizations.everyIntervalDays(interval);
        }
      case FrequencyType.asNeeded:
        return localizations.asNeeded;
    }
  }

  /// Returns the localized short name of a weekday (1=Monday, 7=Sunday),
  /// or `?` for a value outside that range.
  static String shortDayName(AppLocalizations localizations, int day) {
    final days = [
      localizations.mon,
      localizations.tue,
      localizations.wed,
      localizations.thu,
      localizations.fri,
      localizations.sat,
      localizations.sun,
    ];
    return day >= 1 && day <= days.length ? days[day - 1] : '?';
  }

  /// Checks if medication should be taken on a given date
  bool shouldTakeOnDate(DateTime date, DateTime createdAt) {
    switch (type) {
      case FrequencyType.daily:
        return true;
      case FrequencyType.specificDays:
        return daysOfWeek.contains(date.weekday);
      case FrequencyType.everyNDays:
        if (intervalDays == null || intervalDays! <= 0) {
          return false; // Or handle as an error
        }
        return calendarDaysBetween(createdAt, date) % intervalDays! == 0;
      case FrequencyType.asNeeded:
        return false;
    }
  }
}

/// Types of frequency patterns
enum FrequencyType {
  /// Every day
  daily,

  /// Specific days of the week (e.g., Monday, Wednesday, Friday)
  specificDays,

  /// Every N days (e.g., every 2 days, every 3 days)
  everyNDays,

  /// As needed (no schedule)
  asNeeded,
}
