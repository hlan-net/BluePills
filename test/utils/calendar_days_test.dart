import 'package:bluepills/models/frequency_pattern.dart';
import 'package:bluepills/utils/calendar_days.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('calendarDaysBetween', () {
    test('counts whole calendar days regardless of time of day', () {
      expect(
        calendarDaysBetween(
          DateTime(2025, 1, 1, 23, 59),
          DateTime(2025, 1, 2, 0, 1),
        ),
        1,
      );
      expect(
        calendarDaysBetween(DateTime(2025, 1, 5, 8), DateTime(2025, 1, 5, 20)),
        0,
      );
      expect(
        calendarDaysBetween(DateTime(2025, 1, 5), DateTime(2025, 1, 2)),
        -3,
      );
    });

    test('is not shortened by a daylight saving transition', () {
      // Spring-forward weekends in Europe and the US: local midnights are
      // only 23 hours apart there, which used to truncate to one day less.
      expect(
        calendarDaysBetween(DateTime(2025, 3, 29), DateTime(2025, 3, 31)),
        2,
      );
      expect(
        calendarDaysBetween(DateTime(2025, 3, 8), DateTime(2025, 3, 10)),
        2,
      );
      expect(
        calendarDaysBetween(DateTime(2025, 1, 1), DateTime(2025, 7, 1)),
        181,
      );
    });
  });

  test('every-N-days schedule keeps its rhythm across a whole year', () {
    final pattern = FrequencyPattern.everyNDays(days: 2);
    final createdAt = DateTime(2025, 1, 1, 9);

    for (var offset = 0; offset < 366; offset++) {
      final date = DateTime(2025, 1, 1 + offset, 12);
      expect(
        pattern.shouldTakeOnDate(date, createdAt),
        offset.isEven,
        reason: 'day offset $offset ($date)',
      );
    }
  });
}
