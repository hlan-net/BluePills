import 'package:bluepills/database/mobile_database_adapter.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/frequency_pattern.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/models/medication_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late MobileDatabaseAdapter adapter;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  // Every test gets a fresh in-memory database so nothing is ever written to
  // the real on-disk database of whoever runs the tests.
  setUp(() async {
    adapter = MobileDatabaseAdapter(databasePath: inMemoryDatabasePath);
    await adapter.init();
  });

  tearDown(() async {
    await adapter.close();
  });

  Medication buildMedication({String name = 'Ibuprofen'}) {
    return Medication(
      name: name,
      dosage: '400mg',
      quantity: 20,
      frequency: Frequency.onceDaily,
      reminderTime: DateTime(2025, 1, 1, 8),
    );
  }

  test('reports the overridden database path', () async {
    expect(await adapter.getDatabasePath(), inMemoryDatabasePath);
  });

  test('inserts and reads back a medication', () async {
    final id = await adapter.insertMedication(buildMedication());

    final stored = await adapter.getMedication(id);
    expect(stored, isNotNull);
    expect(stored!.id, id);
    expect(stored.name, 'Ibuprofen');
    expect(stored.quantity, 20);
    expect(await adapter.getMedications(), hasLength(1));
  });

  test('round-trips a complex frequency pattern', () async {
    final medication = buildMedication(name: 'Complex Med')
      ..frequencyPattern = FrequencyPattern.specificDays(
        daysOfWeek: [1, 3, 5],
        timesPerDay: 2,
        specificTimes: [
          DateTime(2025, 12, 20, 8, 0),
          DateTime(2025, 12, 20, 20, 0),
        ],
      );

    final id = await adapter.insertMedication(medication);
    final pattern = (await adapter.getMedication(id))!.frequencyPattern!;

    expect(pattern.type, FrequencyType.specificDays);
    expect(pattern.daysOfWeek, [1, 3, 5]);
    expect(pattern.timesPerDay, 2);
    expect(pattern.specificTimes, [
      DateTime(2025, 12, 20, 8, 0),
      DateTime(2025, 12, 20, 20, 0),
    ]);
  });

  test('updates and deletes a medication', () async {
    final id = await adapter.insertMedication(buildMedication());
    final stored = (await adapter.getMedication(id))!;

    expect(await adapter.updateMedication(stored.copyWith(quantity: 5)), 1);
    expect((await adapter.getMedication(id))!.quantity, 5);

    expect(await adapter.deleteMedication(id), 1);
    expect(await adapter.getMedication(id), isNull);
    expect(await adapter.getMedications(), isEmpty);
  });

  test('stores logs and finds the latest and today\'s entries', () async {
    final id = await adapter.insertMedication(buildMedication());
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final lastWeek = startOfToday.subtract(const Duration(days: 7));

    await adapter.insertMedicationLog(
      MedicationLog(medicationId: id, timestamp: lastWeek),
    );
    await adapter.insertMedicationLog(
      MedicationLog(medicationId: id, timestamp: startOfToday),
    );
    await adapter.insertMedicationLog(
      MedicationLog(medicationId: id + 1, timestamp: lastWeek),
    );

    expect(await adapter.getAllLogs(), hasLength(3));
    expect(await adapter.getMedicationLogs(id), hasLength(2));
    expect(await adapter.getLastTakenTime(id), startOfToday);
    expect(await adapter.getLastTakenTime(999), isNull);

    final today = await adapter.getMedicationLogsForToday();
    expect(today, hasLength(1));
    expect(today.single.timestamp, startOfToday);
  });

  test('insertMedications stores a batch and returns its ids', () async {
    final ids = await adapter.insertMedications([
      buildMedication(name: 'First'),
      buildMedication(name: 'Second'),
    ]);

    expect(ids, hasLength(2));
    expect((await adapter.getMedication(ids.first))!.name, 'First');
    expect((await adapter.getMedication(ids.last))!.name, 'Second');
  });

  test('insertMedications stores nothing when one entry fails', () async {
    final existingId = await adapter.insertMedication(buildMedication());

    await expectLater(
      adapter.insertMedications([
        buildMedication(name: 'First'),
        // Reusing an id that is already taken makes this entry fail.
        buildMedication(name: 'Clash')..id = existingId,
      ]),
      throwsA(anything),
    );

    expect((await adapter.getMedications()).map((m) => m.name), ['Ibuprofen']);
  });

  test('recordDose stores the stock change and the log together', () async {
    final id = await adapter.insertMedication(buildMedication());
    final takenAt = DateTime(2025, 3, 1, 9);

    final returned = await adapter.recordDose(id, takenAt);

    final reloaded = (await adapter.getMedication(id))!;
    expect(returned!.quantity, 19);
    expect(reloaded.quantity, 19);
    expect(reloaded.needsSync, isTrue);
    expect(reloaded.updatedAt, takenAt);
    expect((await adapter.getMedicationLogs(id)).single.timestamp, takenAt);
  });

  test('recordDose counts simultaneous doses against the stock', () async {
    final id = await adapter.insertMedication(buildMedication());
    final stored = (await adapter.getMedication(id))!;
    await adapter.updateMedication(stored.copyWith(quantity: 1));
    final takenAt = DateTime(2025, 3, 1, 9);

    final results = await Future.wait([
      adapter.recordDose(id, takenAt),
      adapter.recordDose(id, takenAt),
    ]);

    expect(results.where((m) => m != null), hasLength(1));
    expect((await adapter.getMedication(id))!.quantity, 0);
    expect(await adapter.getMedicationLogs(id), hasLength(1));
  });

  test('addStock adds to the stored stock and marks for sync', () async {
    final id = await adapter.insertMedication(
      buildMedication().copyWith(needsSync: false),
    );
    final changedAt = DateTime(2025, 3, 1, 9);
    await adapter.recordDose(id, DateTime(2025, 3, 1, 8));

    final returned = await adapter.addStock(id, 5, changedAt);

    final reloaded = (await adapter.getMedication(id))!;
    expect(returned!.quantity, 24);
    expect(reloaded.quantity, 24);
    expect(reloaded.needsSync, isTrue);
    expect(reloaded.updatedAt, changedAt);
    expect(await adapter.addStock(id + 1, 5, changedAt), isNull);
  });

  test('addStock rejects a negative amount', () async {
    final id = await adapter.insertMedication(buildMedication());
    final before = (await adapter.getMedication(id))!.quantity;

    await expectLater(
      () => adapter.addStock(id, -20, DateTime(2025, 3, 1, 9)),
      throwsArgumentError,
    );
    expect((await adapter.getMedication(id))!.quantity, before);
  });

  test('markMedicationSynced marks an unchanged medication', () async {
    final id = await adapter.insertMedication(buildMedication());
    final uploaded = (await adapter.getMedication(id))!..remoteId = 'abc';
    final syncedAt = DateTime(2025, 4, 1);

    expect(await adapter.markMedicationSynced(uploaded, syncedAt), isTrue);

    final reloaded = (await adapter.getMedication(id))!;
    expect(reloaded.needsSync, isFalse);
    expect(reloaded.lastSynced, syncedAt);
    expect(reloaded.remoteId, 'abc');
  });

  test('markMedicationSynced keeps a later change queued', () async {
    final id = await adapter.insertMedication(buildMedication());
    final uploaded = (await adapter.getMedication(id))!..remoteId = 'abc';
    await adapter.recordDose(id, DateTime(2030, 1, 1));

    expect(
      await adapter.markMedicationSynced(uploaded, DateTime(2030, 1, 2)),
      isFalse,
    );

    final reloaded = (await adapter.getMedication(id))!;
    expect(reloaded.quantity, 19);
    expect(reloaded.needsSync, isTrue);
    expect(reloaded.lastSynced, isNull);
    expect(reloaded.remoteId, 'abc');
  });

  test('changeMedication applies the change to the stored record', () async {
    final id = await adapter.insertMedication(buildMedication());
    final opened = (await adapter.getMedication(id))!;
    await adapter.recordDose(id, DateTime(2025, 3, 1));

    final saved = await adapter.changeMedication(
      id,
      (stored) => stored.copyWith(name: 'Renamed'),
    );

    expect(opened.quantity, 20);
    expect(saved!.quantity, 19);
    final stored = (await adapter.getMedication(id))!;
    expect(stored.name, 'Renamed');
    expect(stored.quantity, 19);
  });

  test('changeMedication keeps the id of the stored record', () async {
    final id = await adapter.insertMedication(buildMedication());
    await adapter.insertMedication(buildMedication(name: 'Other'));

    final saved = await adapter.changeMedication(
      id,
      (stored) => buildMedication(name: 'Rebuilt'),
    );

    expect(saved!.id, id);
    expect((await adapter.getMedication(id))!.name, 'Rebuilt');
    expect(await adapter.getMedications(), hasLength(2));
  });

  test('changeMedication writes nothing for a deleted medication', () async {
    final id = await adapter.insertMedication(buildMedication());
    await adapter.deleteMedication(id);
    var called = false;

    final saved = await adapter.changeMedication(id, (stored) {
      called = true;
      return stored;
    });

    expect(saved, isNull);
    expect(called, isFalse);
    expect(await adapter.getMedications(), isEmpty);
  });

  test('recordDose records nothing for an unknown medication', () async {
    expect(await adapter.recordDose(404, DateTime(2025, 3, 1)), isNull);
    expect(await adapter.getAllLogs(), isEmpty);
  });

  test('fromMap accepts integers that arrive as strings', () {
    final medication = Medication.fromMap({
      'id': 1,
      'name': 'Test Med',
      'dosage': '10mg',
      'quantity': '10',
      'frequency': '1',
      'frequencyPatternType': '0',
      'reminderTime': DateTime(2025, 1, 1, 8).toIso8601String(),
      'needsSync': 1,
    });

    expect(medication.quantity, 10);
    expect(medication.frequency, Frequency.twiceDaily);
    expect(medication.frequencyPattern!.type, FrequencyType.daily);
  });
}
