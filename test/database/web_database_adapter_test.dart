import 'package:bluepills/database/web_database_adapter.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/models/medication_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// A store that does not accept writes to the keys in [rejectedKeys].
class _RejectingStore extends InMemorySharedPreferencesStore {
  _RejectingStore() : super.empty();

  final Set<String> rejectedKeys = {};

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (rejectedKeys.contains(key)) {
      return false;
    }
    return super.setValue(valueType, key, value);
  }
}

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

  test('insertMedications stores a batch with consecutive ids', () async {
    await adapter.insertMedication(buildMedication('Existing'));
    final batch = [buildMedication('First'), buildMedication('Second')];

    final ids = await adapter.insertMedications(batch);

    expect(ids, [2, 3]);
    expect(batch.map((m) => m.id), [2, 3]);
    expect((await adapter.getMedications()).map((m) => m.name), [
      'Existing',
      'First',
      'Second',
    ]);
  });

  test('recordDose keeps the stock when the log cannot be stored', () async {
    final id = await adapter.insertMedication(buildMedication('Dose'));
    // Unreadable log storage makes writing the log entry fail.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('medication_logs', 'not json');

    await expectLater(
      adapter.recordDose(id, DateTime(2025, 3, 1)),
      throwsFormatException,
    );

    expect((await adapter.getMedication(id))!.quantity, 10);
  });

  test('recordDose keeps the stock when the log is not accepted', () async {
    final store = _RejectingStore();
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesStorePlatform.instance = store;
    adapter = WebDatabaseAdapter();
    await adapter.init();
    final id = await adapter.insertMedication(buildMedication('Dose'));
    store.rejectedKeys.add('flutter.medication_logs');

    await expectLater(
      adapter.recordDose(id, DateTime(2025, 3, 1)),
      throwsStateError,
    );

    expect((await adapter.getMedication(id))!.quantity, 10);
    expect(await adapter.getAllLogs(), isEmpty);
  });

  test('medication changes are applied in the order they are made', () async {
    final id = await adapter.insertMedication(buildMedication('Order'));
    final edited = (await adapter.getMedication(id))!.copyWith(quantity: 3);

    final stock = adapter.addStock(id, 5, DateTime(2025, 3, 1));
    final edit = adapter.updateMedication(edited);
    final dose = adapter.recordDose(id, DateTime(2025, 3, 2));
    await Future.wait([stock, edit, dose]);

    expect((await adapter.getMedication(id))!.quantity, 2);
  });

  test('changeMedication applies the change to the stored record', () async {
    final id = await adapter.insertMedication(buildMedication('Edit'));

    // Both are started before either has finished.
    final dose = adapter.recordDose(id, DateTime(2025, 3, 1));
    final edit = adapter.changeMedication(
      id,
      (stored) => stored.copyWith(name: 'Renamed'),
    );
    await dose;

    expect((await edit)!.quantity, 9);
    final stored = (await adapter.getMedication(id))!;
    expect(stored.name, 'Renamed');
    expect(stored.quantity, 9);
  });

  test('changeMedication keeps the id of the stored record', () async {
    final id = await adapter.insertMedication(buildMedication('Edit'));

    final saved = await adapter.changeMedication(
      id,
      (stored) => buildMedication('Rebuilt'),
    );

    expect(saved!.id, id);
    expect((await adapter.getMedications()).single.name, 'Rebuilt');
  });

  test('changeMedication writes nothing for a deleted medication', () async {
    final id = await adapter.insertMedication(buildMedication('Gone'));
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

  test('recordDose counts simultaneous doses against the stock', () async {
    final id = await adapter.insertMedication(
      buildMedication('Last one').copyWith(quantity: 1),
    );
    final takenAt = DateTime(2025, 3, 1, 9);

    final results = await Future.wait([
      adapter.recordDose(id, takenAt),
      adapter.recordDose(id, takenAt),
    ]);

    expect(results.where((m) => m != null), hasLength(1));
    expect((await adapter.getMedication(id))!.quantity, 0);
    expect(await adapter.getMedicationLogs(id), hasLength(1));
  });

  test('addStock adds to the stock and rejects a negative amount', () async {
    final id = await adapter.insertMedication(buildMedication('First'));
    final changedAt = DateTime(2025, 3, 1, 9);

    final returned = await adapter.addStock(id, 5, changedAt);

    expect(returned!.quantity, 15);
    expect(() => adapter.addStock(id, -20, changedAt), throwsArgumentError);
    expect((await adapter.getMedication(id))!.quantity, 15);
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
