/// Calendar-day arithmetic that is safe across daylight saving changes.
library;

/// Returns the number of calendar days from [from] to [to].
///
/// Only the year, month and day of each argument are considered. The result
/// is negative when [to] is on an earlier day than [from].
///
/// Subtracting two local midnights and reading `Duration.inDays` is off by
/// one whenever a daylight saving transition lies in between, because the
/// span is then an hour short of a whole number of days. Doing the
/// subtraction in UTC avoids that.
int calendarDaysBetween(DateTime from, DateTime to) {
  final fromDay = DateTime.utc(from.year, from.month, from.day);
  final toDay = DateTime.utc(to.year, to.month, to.day);
  return toDay.difference(fromDay).inDays;
}
