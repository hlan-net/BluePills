import 'dart:convert';

import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/l10n/en/app_localizations_en.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/frequency_pattern.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/services/import_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';

import '../widget_test.mocks.dart';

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

    test('imports synced entries as new, unsynced medications', () {
      final synced = exported()
        ..['remoteId'] = 'abc'
        ..['lastSynced'] = DateTime(2025, 2, 1).toIso8601String()
        ..['needsSync'] = 0;

      final medication = service.parseMedications(jsonEncode([synced])).single;

      expect(medication.remoteId, isNull);
      expect(medication.lastSynced, isNull);
      expect(medication.needsSync, isTrue);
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

  group('insertAll', () {
    late MockDatabaseAdapter adapter;
    late DatabaseHelper originalHelper;

    setUp(() {
      adapter = MockDatabaseAdapter();
      originalHelper = DatabaseHelper();
      DatabaseHelper.instance = DatabaseHelper.withAdapter(adapter);
    });

    tearDown(() => DatabaseHelper.instance = originalHelper);

    List<Medication> parsed(List<String> names) {
      return service.parseMedications(
        jsonEncode([for (final name in names) exported(name: name)]),
      );
    }

    test('hands every medication to storage as one batch', () async {
      when(adapter.insertMedications(any)).thenAnswer((_) async => [1, 2]);

      await service.insertAll(parsed(['Ibuprofen', 'Aspirin']));

      final batch =
          verify(adapter.insertMedications(captureAny)).captured.single
              as List<Medication>;
      expect(batch.map((m) => m.name), ['Ibuprofen', 'Aspirin']);
      verifyNever(adapter.insertMedication(any));
    });

    test('passes a storage failure on to the caller', () async {
      when(
        adapter.insertMedications(any),
      ).thenThrow(Exception('storage unavailable'));

      await expectLater(
        service.insertAll(parsed(['Ibuprofen', 'Aspirin'])),
        throwsException,
      );

      verifyNever(adapter.insertMedication(any));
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
