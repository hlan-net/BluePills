/// Mobile/Desktop database adapter using SQLite.
///
/// This library provides a database adapter for mobile and desktop platforms
/// that uses SQLite for persistent storage through the sqflite package.
library;

import 'dart:io' show Directory, Platform;

import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/models/medication_log.dart';
import 'database_adapter.dart';

/// Database adapter implementation for mobile and desktop platforms.
///
/// Uses SQLite through the sqflite package to provide robust, relational
/// database storage for medications. This adapter is automatically selected
/// when running on mobile or desktop platforms.
///
/// The database file is stored in the application's documents directory
/// and includes full support for sync metadata fields.
class MobileDatabaseAdapter extends DatabaseAdapter {
  static Database? _database;

  final String? _databasePathOverride;

  /// Creates the adapter.
  ///
  /// [databasePath] overrides the default on-disk location. Tests use it to
  /// run against an in-memory database instead of the user's real data.
  MobileDatabaseAdapter({String? databasePath})
    : _databasePathOverride = databasePath;

  @override
  Future<void> init() async {
    if (_database != null) {
      return;
    }
    _database = await _initDatabase();
  }

  Future<String> _getDatabasePath() async {
    final override = _databasePathOverride;
    if (override != null) {
      return override;
    }

    if (Platform.isLinux) {
      final homeDir = Platform.environment['HOME'];
      if (homeDir != null && homeDir.isNotEmpty) {
        final appDir = Directory(join(homeDir, '.bluepills'));
        if (!await appDir.exists()) {
          await appDir.create(recursive: true);
        }
        return join(appDir.path, 'medications.db');
      }
    }

    // Use path_provider for non-Linux platforms or as a fallback when HOME isn't set.
    final documentsDirectory = await getApplicationDocumentsDirectory();
    return join(documentsDirectory.path, 'medications.db');
  }

  Future<Database> _initDatabase() async {
    final path = await _getDatabasePath();

    return await openDatabase(
      path,
      version: 5,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  @override
  Future<String?> getDatabasePath() async {
    return await _getDatabasePath();
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE medications(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT,
        dosage TEXT,
        quantity INTEGER,
        frequency INTEGER,
        frequencyPatternType INTEGER,
        frequencyPatternDaysOfWeek TEXT,
        frequencyPatternIntervalDays INTEGER,
        frequencyPatternTimesPerDay INTEGER,
        frequencyPatternSpecificTimes TEXT,
        reminderTime TEXT,
        remoteId TEXT,
        lastSynced TEXT,
        needsSync INTEGER DEFAULT 1,
        createdAt TEXT,
        updatedAt TEXT,
        expirationDate TEXT,
        storageLocation TEXT,
        isAsNeeded INTEGER DEFAULT 0
      )
      ''');
    await db.execute('''
      CREATE TABLE medication_logs(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        medicationId INTEGER,
        timestamp TEXT
      )
      ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Add new frequency pattern columns
      await db.execute(
        'ALTER TABLE medications ADD COLUMN frequencyPatternType INTEGER',
      );
      await db.execute(
        'ALTER TABLE medications ADD COLUMN frequencyPatternDaysOfWeek TEXT',
      );
      await db.execute(
        'ALTER TABLE medications ADD COLUMN frequencyPatternIntervalDays INTEGER',
      );
      await db.execute(
        'ALTER TABLE medications ADD COLUMN frequencyPatternTimesPerDay INTEGER',
      );
      await db.execute(
        'ALTER TABLE medications ADD COLUMN frequencyPatternSpecificTimes TEXT',
      );
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE medications ADD COLUMN quantity INTEGER');
      await db.execute('''
        CREATE TABLE medication_logs(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          medicationId INTEGER,
          timestamp TEXT
        )
        ''');
    }
    if (oldVersion < 4) {
      await db.execute(
        'ALTER TABLE medications ADD COLUMN expirationDate TEXT',
      );
    }
    if (oldVersion < 5) {
      await db.execute(
        'ALTER TABLE medications ADD COLUMN storageLocation TEXT',
      );
      await db.execute(
        'ALTER TABLE medications ADD COLUMN isAsNeeded INTEGER DEFAULT 0',
      );
    }
  }

  @override
  Future<int> insertMedication(Medication medication) async {
    final db = await database;
    return await db.insert('medications', medication.toMap());
  }

  @override
  Future<List<int>> insertMedications(List<Medication> medications) async {
    final db = await database;
    return await db.transaction((txn) async {
      final ids = <int>[];
      for (final medication in medications) {
        ids.add(await txn.insert('medications', medication.toMap()));
      }
      return ids;
    });
  }

  @override
  Future<List<Medication>> getMedications() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('medications');
    return List.generate(maps.length, (i) {
      return Medication.fromMap(maps[i]);
    });
  }

  @override
  Future<int> updateMedication(Medication medication) async {
    final db = await database;
    return await db.update(
      'medications',
      medication.toMap(),
      where: 'id = ?',
      whereArgs: [medication.id],
    );
  }

  @override
  Future<int> deleteMedication(int id) async {
    final db = await database;
    return await db.delete('medications', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<int> insertMedicationLog(MedicationLog log) async {
    final db = await database;
    return await db.insert('medication_logs', log.toMap());
  }

  @override
  Future<Medication?> recordDose(int medicationId, DateTime takenAt) async {
    final db = await database;
    return await db.transaction((txn) async {
      // The stock is read inside the transaction so that every dose is
      // counted against the quantity that is stored at that moment.
      final rows = await txn.query(
        'medications',
        where: 'id = ?',
        whereArgs: [medicationId],
      );
      if (rows.isEmpty) {
        return null;
      }
      final current = Medication.fromMap(rows.first);
      if (current.quantity <= 0) {
        return null;
      }
      final updated = current
          .copyWith(quantity: current.quantity - 1)
          .markedAsChanged(now: takenAt);
      await txn.update(
        'medications',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [medicationId],
      );
      await txn.insert(
        'medication_logs',
        MedicationLog(medicationId: medicationId, timestamp: takenAt).toMap(),
      );
      return updated;
    });
  }

  @override
  Future<Medication?> addStock(
    int medicationId,
    int amount,
    DateTime changedAt,
  ) async {
    if (amount < 0) {
      throw ArgumentError.value(amount, 'amount', 'must not be negative');
    }
    final db = await database;
    return await db.transaction((txn) async {
      final rows = await txn.query(
        'medications',
        where: 'id = ?',
        whereArgs: [medicationId],
      );
      if (rows.isEmpty) {
        return null;
      }
      final current = Medication.fromMap(rows.first);
      final updated = current
          .copyWith(quantity: current.quantity + amount)
          .markedAsChanged(now: changedAt);
      await txn.update(
        'medications',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [medicationId],
      );
      return updated;
    });
  }

  @override
  Future<Medication?> changeMedication(
    int medicationId,
    Medication Function(Medication current) change,
  ) async {
    final db = await database;
    return await db.transaction((txn) async {
      final rows = await txn.query(
        'medications',
        where: 'id = ?',
        whereArgs: [medicationId],
      );
      if (rows.isEmpty) {
        return null;
      }
      final updated = change(Medication.fromMap(rows.first))..id = medicationId;
      await txn.update(
        'medications',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [medicationId],
      );
      return updated;
    });
  }

  @override
  Future<bool> markMedicationSynced(
    Medication uploaded,
    DateTime syncedAt,
  ) async {
    final db = await database;
    return await db.transaction((txn) async {
      final rows = await txn.query(
        'medications',
        where: 'id = ?',
        whereArgs: [uploaded.id],
      );
      if (rows.isEmpty) {
        return false;
      }
      final current = Medication.fromMap(rows.first);
      final unchanged = current.updatedAt.isAtSameMomentAs(uploaded.updatedAt);
      await txn.update(
        'medications',
        {
          'remoteId': uploaded.remoteId ?? current.remoteId,
          if (unchanged) 'needsSync': 0,
          if (unchanged) 'lastSynced': syncedAt.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [uploaded.id],
      );
      return unchanged;
    });
  }

  @override
  Future<List<MedicationLog>> getMedicationLogs(int medicationId) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'medication_logs',
      where: 'medicationId = ?',
      whereArgs: [medicationId],
    );
    return List.generate(maps.length, (i) {
      return MedicationLog.fromMap(maps[i]);
    });
  }

  @override
  Future<Medication?> getMedication(int id) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'medications',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (maps.isNotEmpty) {
      return Medication.fromMap(maps.first);
    }
    return null;
  }

  @override
  Future<DateTime?> getLastTakenTime(int medicationId) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'medication_logs',
      where: 'medicationId = ?',
      whereArgs: [medicationId],
      orderBy: 'timestamp DESC',
      limit: 1,
    );
    if (maps.isNotEmpty) {
      return DateTime.parse(maps.first['timestamp']);
    }
    return null;
  }

  @override
  Future<List<MedicationLog>> getMedicationLogsForToday() async {
    final db = await database;
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = todayStart.add(const Duration(days: 1));

    final List<Map<String, dynamic>> maps = await db.query(
      'medication_logs',
      where: 'timestamp >= ? AND timestamp < ?',
      whereArgs: [todayStart.toIso8601String(), todayEnd.toIso8601String()],
    );

    return List.generate(maps.length, (i) {
      return MedicationLog.fromMap(maps[i]);
    });
  }

  @override
  Future<List<MedicationLog>> getAllLogs() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('medication_logs');
    return List.generate(maps.length, (i) {
      return MedicationLog.fromMap(maps[i]);
    });
  }

  @override
  Future<void> close() async {
    final db = _database;
    _database = null;
    await db?.close();
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }
}
