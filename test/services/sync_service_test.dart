import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/database/web_database_adapter.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/services/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late DatabaseHelper helper;

  // SyncService captures the database helper when the singleton is first
  // created, so it is installed once and its storage is reset per test.
  setUpAll(() {
    helper = DatabaseHelper.withAdapter(WebDatabaseAdapter());
    DatabaseHelper.instance = helper;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await helper.init();
  });

  Medication build({required int quantity, required DateTime updatedAt}) {
    return Medication(
      remoteId: 'abc',
      name: 'Aspirin',
      dosage: '100mg',
      quantity: quantity,
      frequency: Frequency.onceDaily,
      reminderTime: DateTime(2025, 1, 1, 8),
      needsSync: false,
      lastSynced: DateTime(2025, 1, 1),
      createdAt: DateTime(2025, 1, 1),
      updatedAt: updatedAt,
    );
  }

  test('a newer remote record updates the local stock', () async {
    await helper.insertMedication(
      build(quantity: 10, updatedAt: DateTime(2025, 1, 1)),
    );

    await SyncService().mergeRemoteMedications([
      build(quantity: 7, updatedAt: DateTime(2025, 2, 1)),
    ], await helper.getMedications());

    final merged = (await helper.getMedications()).single;
    expect(merged.quantity, 7);
    expect(merged.updatedAt, DateTime(2025, 2, 1));
    expect(merged.needsSync, isFalse);
  });

  test('an older remote record leaves the local stock alone', () async {
    await helper.insertMedication(
      build(quantity: 10, updatedAt: DateTime(2025, 3, 1)),
    );

    await SyncService().mergeRemoteMedications([
      build(quantity: 7, updatedAt: DateTime(2025, 2, 1)),
    ], await helper.getMedications());

    expect((await helper.getMedications()).single.quantity, 10);
  });
}
