import 'package:bluepills/database/web_database_adapter.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/models/medication_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late WebDatabaseAdapter adapter;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    adapter = WebDatabaseAdapter();
    await adapter.init();
  });

  Medication buildMedication(String name) {
    return Medication(
      name: name,
      dosage: '10mg',
      quantity: 10,
      frequency: Frequency.onceDaily,
      reminderTime: DateTime(2025, 1, 1, 8),
    );
  }

  test('inserts, updates and deletes medications', () async {
    final firstId = await adapter.insertMedication(buildMedication('First'));
    final secondId = await adapter.insertMedication(buildMedication('Second'));

    expect(firstId, 1);
    expect(secondId, 2);
    expect(await adapter.getMedications(), hasLength(2));

    final first = (await adapter.getMedication(firstId))!;
    expect(await adapter.updateMedication(first.copyWith(quantity: 3)), 1);
    expect((await adapter.getMedication(firstId))!.quantity, 3);

    expect(await adapter.deleteMedication(firstId), 1);
    expect(await adapter.getMedication(firstId), isNull);
    expect(await adapter.deleteMedication(firstId), 0);
  });

  test('persists data across adapter instances', () async {
    await adapter.insertMedication(buildMedication('Persisted'));

    final reopened = WebDatabaseAdapter();
    await reopened.init();

    expect((await reopened.getMedications()).single.name, 'Persisted');
  });

  test('a new medication does not inherit logs of a deleted one', () async {
    final oldId = await adapter.insertMedication(buildMedication('Old'));
    await adapter.insertMedicationLog(
      MedicationLog(medicationId: oldId, timestamp: DateTime.now()),
    );
    await adapter.deleteMedication(oldId);

    final newId = await adapter.insertMedication(buildMedication('New'));

    expect(newId, isNot(oldId));
    expect(await adapter.getMedicationLogs(newId), isEmpty);
    // The history of the deleted medication is kept.
    expect(await adapter.getAllLogs(), hasLength(1));
  });

  test('today\'s logs include a dose taken exactly at midnight', () async {
    final id = await adapter.insertMedication(buildMedication('Midnight'));
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);

    await adapter.insertMedicationLog(
      MedicationLog(medicationId: id, timestamp: startOfToday),
    );
    await adapter.insertMedicationLog(
      MedicationLog(
        medicationId: id,
        timestamp: startOfToday.subtract(const Duration(minutes: 1)),
      ),
    );

    final today = await adapter.getMedicationLogsForToday();
    expect(today, hasLength(1));
    expect(today.single.timestamp, startOfToday);
    expect(await adapter.getLastTakenTime(id), startOfToday);
  });
}
