import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/database/web_database_adapter.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/medication.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late DatabaseHelper helper;
  late Medication stored;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    helper = DatabaseHelper.withAdapter(WebDatabaseAdapter());
    await helper.init();

    // A medication that has already been synced and not touched since.
    final id = await helper.insertMedication(
      Medication(
        name: 'Aspirin',
        dosage: '100mg',
        quantity: 10,
        frequency: Frequency.onceDaily,
        reminderTime: DateTime(2025, 1, 1, 8),
        needsSync: false,
        createdAt: DateTime(2025, 1, 1),
        updatedAt: DateTime(2025, 1, 1),
      ),
    );
    stored = (await helper.getMedication(id))!;
  });

  test(
    'recordDose decrements stock, logs the dose and marks for sync',
    () async {
      final takenAt = DateTime(2025, 3, 1, 9, 30);

      final returned = await helper.recordDose(stored, takenAt: takenAt);
      final reloaded = (await helper.getMedication(stored.id!))!;
      final logs = await helper.getMedicationLogs(stored.id!);

      expect(returned!.quantity, 9);
      expect(reloaded.quantity, 9);
      expect(reloaded.needsSync, isTrue);
      expect(reloaded.updatedAt, takenAt);
      expect(reloaded.createdAt, DateTime(2025, 1, 1));
      expect(logs.single.timestamp, takenAt);
    },
  );

  test('recordDose uses the stored stock, not the given snapshot', () async {
    await helper.updateMedication(stored.copyWith(quantity: 0));

    expect(await helper.recordDose(stored), isNull);
    expect((await helper.getMedication(stored.id!))!.quantity, 0);
    expect(await helper.getMedicationLogs(stored.id!), isEmpty);
  });

  test('addStock increases stock and marks for sync', () async {
    final returned = await helper.addStock(stored, 30);
    final reloaded = (await helper.getMedication(stored.id!))!;

    expect(returned.quantity, 40);
    expect(reloaded.quantity, 40);
    expect(reloaded.needsSync, isTrue);
    expect(reloaded.updatedAt.isAfter(DateTime(2025, 1, 1)), isTrue);
    expect(await helper.getMedicationLogs(stored.id!), isEmpty);
  });
}
