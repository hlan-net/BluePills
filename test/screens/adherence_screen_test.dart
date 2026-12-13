import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/frequency_pattern.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/models/medication_log.dart';
import 'package:bluepills/screens/adherence_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2025, 6, 15, 12);
  const week = Duration(days: 7);

  Medication medication({
    required int id,
    Frequency frequency = Frequency.onceDaily,
    FrequencyPattern? pattern,
    DateTime? createdAt,
    bool isAsNeeded = false,
  }) {
    return Medication(
      id: id,
      name: 'Med $id',
      dosage: '10mg',
      quantity: 30,
      frequency: frequency,
      frequencyPattern: pattern,
      reminderTime: DateTime(2025, 1, 1, 8),
      createdAt: createdAt ?? DateTime(2025, 1, 1),
      isAsNeeded: isAsNeeded,
    );
  }

  List<MedicationLog> dailyLogs(int medicationId, int days) {
    return [
      for (var i = 1; i <= days; i++)
        MedicationLog(
          medicationId: medicationId,
          timestamp: now.subtract(Duration(days: i)),
        ),
    ];
  }

  double adherence(List<Medication> medications, List<MedicationLog> logs) {
    return calculateAdherence(
      medications: medications,
      logs: logs,
      duration: week,
      now: now,
    );
  }

  test('is 100% when nothing is scheduled', () {
    expect(adherence([], []), 100.0);
    expect(adherence([medication(id: 1, isAsNeeded: true)], []), 100.0);
  });

  test('counts medications that use the simple frequency setting', () {
    final med = medication(id: 1, frequency: Frequency.twiceDaily);

    expect(adherence([med], []), 0.0);
    // 6 of the 14 expected doses.
    expect(adherence([med], dailyLogs(1, 6)), closeTo(42.86, 0.01));
  });

  test('counts medications that use a frequency pattern', () {
    final med = medication(id: 1, pattern: FrequencyPattern.daily());

    expect(adherence([med], dailyLogs(1, 6)), closeTo(85.71, 0.01));
  });

  test('does not expect doses from before the medication existed', () {
    final med = medication(
      id: 1,
      createdAt: now.subtract(const Duration(days: 2)),
    );

    // Created two days ago: two expected doses, both taken.
    expect(adherence([med], dailyLogs(1, 2)), 100.0);
  });

  test('counts a dose only on a day the medication was scheduled', () {
    // The window holds one Monday, 9 June 2025.
    final med = medication(
      id: 1,
      pattern: FrequencyPattern.specificDays(daysOfWeek: [DateTime.monday]),
    );

    // Doses logged Tuesday to Saturday do not cover the Monday dose.
    expect(adherence([med], dailyLogs(1, 5)), 0.0);
    expect(adherence([med], dailyLogs(1, 6)), 100.0);
  });

  test('ignores as-needed doses', () {
    final scheduled = medication(id: 1);
    final asNeeded = medication(id: 2, isAsNeeded: true);

    expect(adherence([scheduled, asNeeded], dailyLogs(2, 6)), 0.0);
  });

  test('counts at most the scheduled doses for each day', () {
    final once = medication(id: 1);
    final twice = medication(id: 2, frequency: Frequency.twiceDaily);
    final yesterday = now.subtract(const Duration(days: 1));
    List<MedicationLog> logsOnOneDay(int medicationId, int count) => [
      for (var i = 0; i < count; i++)
        MedicationLog(
          medicationId: medicationId,
          timestamp: yesterday.add(Duration(minutes: i)),
        ),
    ];

    // Seven doses logged on one day cover that day only: 1 of 7.
    expect(adherence([once], logsOnOneDay(1, 7)), closeTo(14.29, 0.01));
    // Twice daily: 2 of 14.
    expect(adherence([twice], logsOnOneDay(2, 7)), closeTo(14.29, 0.01));
    // Extra doses on six days do not make up for the seventh.
    expect(
      adherence([once], [...dailyLogs(1, 6), ...dailyLogs(1, 6)]),
      closeTo(85.71, 0.01),
    );
  });
}
