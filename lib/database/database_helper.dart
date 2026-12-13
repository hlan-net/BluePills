/// Platform-agnostic database helper for medications.
///
/// This library provides a unified interface for database operations that
/// automatically selects the appropriate storage backend based on the platform
/// (SQLite for mobile/desktop, SharedPreferences for web).
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:meta/meta.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/models/medication_log.dart';
import 'database_adapter.dart';
import 'mobile_database_adapter.dart';
import 'web_database_adapter.dart';

/// Singleton database helper that abstracts platform-specific storage.
///
/// This class automatically selects the appropriate database adapter based
/// on the platform:
/// - Web: Uses [WebDatabaseAdapter] (SharedPreferences)
/// - Mobile/Desktop: Uses [MobileDatabaseAdapter] (SQLite)
///
/// Example usage:
/// ```dart
/// final dbHelper = DatabaseHelper();
/// await dbHelper.init();
/// final medications = await dbHelper.getMedications();
/// ```
class DatabaseHelper {
  static DatabaseHelper _instance = DatabaseHelper._internal();
  late DatabaseAdapter _adapter;

  /// Returns the singleton instance of the DatabaseHelper.
  factory DatabaseHelper() {
    return _instance;
  }

  /// Allows setting a custom instance for testing purposes.
  @visibleForTesting
  static set instance(DatabaseHelper instance) {
    _instance = instance;
  }

  DatabaseHelper._internal() {
    if (kIsWeb) {
      _adapter = WebDatabaseAdapter();
    } else {
      _adapter = MobileDatabaseAdapter();
    }
  }

  /// Creates a DatabaseHelper with a custom adapter for testing.
  @visibleForTesting
  DatabaseHelper.withAdapter(this._adapter);

  /// Initializes the database adapter.
  ///
  /// Must be called before using any database operations.
  Future<void> init() async {
    await _adapter.init();
  }

  /// Inserts a new medication into the database.
  ///
  /// Returns the ID of the newly inserted medication.
  Future<int> insertMedication(Medication medication) async {
    return await _adapter.insertMedication(medication);
  }

  /// Retrieves all medications from the database.
  Future<List<Medication>> getMedications() async {
    return await _adapter.getMedications();
  }

  /// Updates an existing medication in the database.
  ///
  /// Returns the number of rows affected.
  Future<int> updateMedication(Medication medication) async {
    return await _adapter.updateMedication(medication);
  }

  /// Deletes a medication from the database by its ID.
  ///
  /// Returns the number of rows deleted.
  Future<int> deleteMedication(int id) async {
    return await _adapter.deleteMedication(id);
  }

  /// Inserts all [medications] as one unit: either every entry is stored
  /// or none is. Returns the IDs of the inserted medications, in order.
  Future<List<int>> insertMedications(List<Medication> medications) async {
    return await _adapter.insertMedications(medications);
  }

  /// Inserts a new medication log entry into the database.
  Future<int> insertMedicationLog(MedicationLog log) async {
    return await _adapter.insertMedicationLog(log);
  }

  /// Records one taken dose of [medication].
  ///
  /// Decrements the stored stock by one, writes a dose log entry and marks
  /// the medication as changed so the new quantity is picked up by sync. The
  /// stock check, the stock change and the log entry are handled as one
  /// unit, based on the quantity that is stored at that moment.
  /// Returns the stored medication, or null when nothing was recorded
  /// because the medication no longer exists or has no stock left.
  Future<Medication?> recordDose(
    Medication medication, {
    DateTime? takenAt,
  }) async {
    return await _adapter.recordDose(medication.id!, takenAt ?? DateTime.now());
  }

  /// Adds [amount] units to the stored stock of [medication] and marks it
  /// as changed. The increase is applied to the quantity that is stored at
  /// that moment. Returns the stored medication, or null when the
  /// medication no longer exists.
  Future<Medication?> addStock(Medication medication, int amount) async {
    return await _adapter.addStock(medication.id!, amount, DateTime.now());
  }

  /// Applies [change] to the medication with [medicationId] as it is stored
  /// at that moment, reading and writing it as one unit. Returns the stored
  /// result, or null when the medication no longer exists.
  Future<Medication?> changeMedication(
    int medicationId,
    Medication Function(Medication current) change,
  ) async {
    return await _adapter.changeMedication(medicationId, change);
  }

  /// Stores the result of uploading [uploaded]: its remote id is kept, and
  /// it is marked as synced unless the stored record was changed after
  /// [uploaded] was read. Returns whether it was marked as synced.
  Future<bool> markMedicationSynced(
    Medication uploaded, {
    DateTime? syncedAt,
  }) async {
    return await _adapter.markMedicationSynced(
      uploaded,
      syncedAt ?? DateTime.now(),
    );
  }

  /// Retrieves all medication logs for a specific medication ID.
  Future<List<MedicationLog>> getMedicationLogs(int medicationId) async {
    return await _adapter.getMedicationLogs(medicationId);
  }

  /// Retrieves a single medication by its ID.
  Future<Medication?> getMedication(int id) async {
    return await _adapter.getMedication(id);
  }

  /// Retrieves all medication logs for today.
  Future<List<MedicationLog>> getMedicationLogsForToday() async {
    return await _adapter.getMedicationLogsForToday();
  }

  /// Retrieves all medication logs from the database.
  Future<List<MedicationLog>> getAllLogs() async {
    return await _adapter.getAllLogs();
  }

  /// Returns the file path of the database, or null if not applicable.
  Future<String?> getDatabasePath() async {
    return await _adapter.getDatabasePath();
  }

  /// Closes the database so its file can be safely replaced.
  ///
  /// Call [init] again before using the database afterwards.
  Future<void> close() async {
    await _adapter.close();
  }
}
