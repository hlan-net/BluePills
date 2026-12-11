import 'dart:convert';

import 'package:bluepills/l10n/en/app_localizations_en.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/frequency_pattern.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/services/import_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final service = ImportService();

  Map<String, dynamic> exported({int id = 7, String name = 'Ibuprofen'}) {
    return Medication(
      id: id,
      name: name,
      dosage: '400mg',
      quantity: 12,
      frequency: Frequency.twiceDaily,
      reminderTime: DateTime(2025, 1, 1, 8),
    ).toMap();
  }

  group('parseMedications', () {
    test('reads an export and clears ids', () {
      final medications = service.parseMedications(
        jsonEncode([exported(), exported(id: 8, name: 'Aspirin')]),
      );

      expect(medications.map((m) => m.name), ['Ibuprofen', 'Aspirin']);
      expect(medications.map((m) => m.id), [null, null]);
      expect(medications.first.quantity, 12);
      expect(medications.first.frequency, Frequency.twiceDaily);
    });

    test('rejects content that is not a list of medications', () {
      expect(
        () => service.parseMedications('{"name": "x"}'),
        throwsFormatException,
      );
      expect(() => service.parseMedications('[1, 2]'), throwsFormatException);
      expect(
        () => service.parseMedications('[{"dosage": "1mg"}]'),
        throwsFormatException,
      );
      expect(() => service.parseMedications('not json'), throwsFormatException);
    });

    test('rejects the whole file when a later entry is malformed', () {
      expect(
        () => service.parseMedications(jsonEncode([exported(), 'broken'])),
        throwsFormatException,
      );
    });

    test('falls back to defaults for out-of-range enum indexes', () {
      final entry = exported()
        ..['frequency'] = 99
        ..['frequencyPatternType'] = -1;

      final medication = service.parseMedications(jsonEncode([entry])).single;

      expect(medication.frequency, Frequency.onceDaily);
      expect(medication.frequencyPattern!.type, FrequencyType.daily);
    });
  });

  test('pattern description copes with incomplete patterns', () {
    final localizations = AppLocalizationsEn();

    expect(
      FrequencyPattern(
        type: FrequencyType.everyNDays,
      ).toReadableString(localizations),
      localizations.everyDay,
    );
    expect(
      FrequencyPattern.specificDays(
        daysOfWeek: [1, 9],
      ).toReadableString(localizations),
      localizations.timesOnDays(1, 'Mon, ?'),
    );
  });
}
