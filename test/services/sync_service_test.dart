import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/database/web_database_adapter.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/services/at_protocol_service.dart';
import 'package:bluepills/services/config_service.dart';
import 'package:bluepills/services/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeATProtocolService extends Fake implements ATProtocolService {
  List<Medication> remote = [];
  final List<Medication> uploaded = [];

  /// Runs while an upload is in flight.
  Future<void> Function(Medication medication)? duringUpload;

  @override
  bool get isAuthenticated => true;

  @override
  Future<List<Medication>> fetchMedications() async => remote;

  @override
  Future<bool> syncMedication(Medication medication) async {
    uploaded.add(medication);
    await duringUpload?.call(medication);
    return true;
  }
}

class _FakeConfigService extends Fake implements ConfigService {
  @override
  bool get isSyncEnabled => true;

  @override
  bool get hasValidSyncConfig => true;

  @override
  Future<void> updateLastSyncTime([DateTime? time]) async {}
}

void main() {
  late DatabaseHelper helper;
  late _FakeATProtocolService atProtocolService;

  // SyncService captures its collaborators when the singleton is first
  // created, so they are installed once and reset per test.
  setUpAll(() {
    atProtocolService = _FakeATProtocolService();
    ATProtocolService.instance = atProtocolService;
    ConfigService.instance = _FakeConfigService();
    helper = DatabaseHelper.withAdapter(WebDatabaseAdapter());
    DatabaseHelper.instance = helper;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    atProtocolService
      ..remote = []
      ..duringUpload = null
      ..uploaded.clear();
    await helper.init();
  });

  Medication build({
    required int quantity,
    required DateTime updatedAt,
    bool synced = true,
  }) {
    return Medication(
      remoteId: 'abc',
      name: 'Aspirin',
      dosage: '100mg',
      quantity: quantity,
      frequency: Frequency.onceDaily,
      reminderTime: DateTime(2025, 1, 1, 8),
      needsSync: !synced,
      lastSynced: synced ? DateTime(2025, 1, 1) : null,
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

  test('an older remote record leaves a never synced change alone', () async {
    await helper.insertMedication(
      build(quantity: 10, updatedAt: DateTime(2025, 3, 1), synced: false),
    );

    await SyncService().mergeRemoteMedications([
      build(quantity: 7, updatedAt: DateTime(2025, 2, 1)),
    ], await helper.getMedications());

    final kept = (await helper.getMedications()).single;
    expect(kept.quantity, 10);
    expect(kept.needsSync, isTrue);
  });

  test('a newer remote record updates a never synced record', () async {
    await helper.insertMedication(
      build(quantity: 10, updatedAt: DateTime(2025, 1, 1), synced: false),
    );

    await SyncService().mergeRemoteMedications([
      build(quantity: 7, updatedAt: DateTime(2025, 2, 1)),
    ], await helper.getMedications());

    expect((await helper.getMedications()).single.quantity, 7);
  });

  test('a full sync keeps the local stock it has just uploaded', () async {
    await helper.insertMedication(
      build(quantity: 10, updatedAt: DateTime(2025, 3, 1), synced: false),
    );
    atProtocolService.remote = [
      build(quantity: 7, updatedAt: DateTime(2025, 2, 1)),
    ];

    expect(await SyncService().performFullSync(), isTrue);

    final local = (await helper.getMedications()).single;
    expect(atProtocolService.uploaded.single.quantity, 10);
    expect(local.quantity, 10);
    expect(local.needsSync, isFalse);
    expect(local.lastSynced, isNotNull);
  });

  test('a dose taken during the upload stays queued for sync', () async {
    await helper.insertMedication(
      build(quantity: 10, updatedAt: DateTime(2025, 3, 1), synced: false),
    );
    atProtocolService.duringUpload = (medication) async {
      await helper.recordDose(medication);
    };

    expect(await SyncService().performFullSync(), isTrue);

    final local = (await helper.getMedications()).single;
    expect(atProtocolService.uploaded.single.quantity, 10);
    expect(local.quantity, 9);
    expect(local.needsSync, isTrue);
  });

  test('a single sync keeps a change made during the upload', () async {
    final id = await helper.insertMedication(
      build(quantity: 10, updatedAt: DateTime(2025, 3, 1), synced: false),
    );
    atProtocolService.duringUpload = (medication) async {
      await helper.recordDose(medication);
    };

    expect(
      await SyncService().syncSingleMedication(
        (await helper.getMedication(id))!,
      ),
      isTrue,
    );

    final local = (await helper.getMedications()).single;
    expect(local.quantity, 9);
    expect(local.needsSync, isTrue);
  });

  test('marking for sync keeps the stored stock', () async {
    final id = await helper.insertMedication(
      build(quantity: 10, updatedAt: DateTime(2025, 3, 1)),
    );

    final dose = helper.recordDose((await helper.getMedication(id))!);
    final mark = SyncService().markMedicationForSync(id);
    await Future.wait([dose, mark]);

    final local = (await helper.getMedications()).single;
    expect(local.quantity, 9);
    expect(local.needsSync, isTrue);
  });

  test('marking a deleted medication for sync stores nothing', () async {
    await SyncService().markMedicationForSync(404);

    expect(await helper.getMedications(), isEmpty);
  });
}
