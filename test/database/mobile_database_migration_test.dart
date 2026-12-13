import 'dart:io';

import 'package:bluepills/database/mobile_database_adapter.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/models/medication_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Schema statements as they were shipped in each historical version, so
/// that a database can be created exactly as an old install left it.
const _schemaByVersion = <int, List<String>>{
  1: [
    '''
    CREATE TABLE medications(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT,
      dosage TEXT,
      frequency TEXT,
      reminderTime TEXT,
      remoteId TEXT,
      lastSynced TEXT,
      needsSync INTEGER DEFAULT 1,
      createdAt TEXT,
      updatedAt TEXT
    )
    ''',
  ],
  2: [
    'ALTER TABLE medications ADD COLUMN frequencyPatternType INTEGER',
    'ALTER TABLE medications ADD COLUMN frequencyPatternDaysOfWeek TEXT',
    'ALTER TABLE medications ADD COLUMN frequencyPatternIntervalDays INTEGER',
    'ALTER TABLE medications ADD COLUMN frequencyPatternTimesPerDay INTEGER',
    'ALTER TABLE medications ADD COLUMN frequencyPatternSpecificTimes TEXT',
  ],
  3: [
    'ALTER TABLE medications ADD COLUMN quantity INTEGER',
    '''
    CREATE TABLE medication_logs(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      medicationId INTEGER,
      timestamp TEXT
    )
    ''',
  ],
  4: ['ALTER TABLE medications ADD COLUMN expirationDate TEXT'],
};

void main() {
  late Directory tempDir;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bluepills_migration_');
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  /// Creates a database file as version [version] left it, with one row.
  Future<String> createLegacyDatabase(int version) async {
    final path = p.join(tempDir.path, 'v$version.db');
    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: version,
        onCreate: (db, _) async {
          for (var v = 1; v <= version; v++) {
            for (final statement in _schemaByVersion[v]!) {
              await db.execute(statement);
            }
          }
        },
      ),
    );
    await db.insert('medications', {
      'name': 'Legacy Med',
      'dosage': '5mg',
      'frequency': '${Frequency.twiceDaily.index}',
      'reminderTime': DateTime(2024, 6, 1, 8).toIso8601String(),
      'needsSync': 1,
      'createdAt': DateTime(2024, 6, 1).toIso8601String(),
      'updatedAt': DateTime(2024, 6, 2).toIso8601String(),
    });
    await db.close();
    return path;
  }

  for (final version in _schemaByVersion.keys) {
    test('upgrades a version $version database without losing data', () async {
      final path = await createLegacyDatabase(version);
      final adapter = MobileDatabaseAdapter(databasePath: path);
      await adapter.init();
      addTearDown(adapter.close);

      // The existing row survives and new columns get usable defaults.
      final legacy = (await adapter.getMedications()).single;
      expect(legacy.name, 'Legacy Med');
      expect(legacy.dosage, '5mg');
      expect(legacy.frequency, Frequency.twiceDaily);
      expect(legacy.createdAt, DateTime(2024, 6, 1));
      expect(legacy.quantity, 0);
      expect(legacy.frequencyPattern, isNull);
      expect(legacy.expirationDate, isNull);
      expect(legacy.storageLocation, isNull);
      expect(legacy.isAsNeeded, isFalse);

      // Every current column and the log table are usable after upgrade.
      final id = await adapter.insertMedication(
        Medication(
          name: 'New Med',
          dosage: '10mg',
          quantity: 30,
          frequency: Frequency.onceDaily,
          reminderTime: DateTime(2025, 1, 1, 8),
          expirationDate: DateTime(2026, 1, 1),
          storageLocation: 'Cabinet',
          isAsNeeded: true,
        ),
      );
      final stored = (await adapter.getMedication(id))!;
      expect(stored.quantity, 30);
      expect(stored.expirationDate, DateTime(2026, 1, 1));
      expect(stored.storageLocation, 'Cabinet');
      expect(stored.isAsNeeded, isTrue);

      await adapter.insertMedicationLog(
        MedicationLog(medicationId: id, timestamp: DateTime(2025, 1, 2, 8)),
      );
      expect(await adapter.getMedicationLogs(id), hasLength(1));
    });
  }
}
