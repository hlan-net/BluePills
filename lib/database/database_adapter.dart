/// Abstract interface for database adapters.
///
/// This library defines the interface that all database adapters must implement,
/// allowing the application to use different storage backends (SQLite for mobile,
/// SharedPreferences for web) with a unified API.
library;

import 'package:bluepills/models/medication.dart';
import 'package:bluepills/models/medication_log.dart';

/// Abstract interface for database operations on medications.
///
/// Implementations of this interface provide platform-specific storage
/// solutions while maintaining a consistent API for the application.
///
/// Current implementations:
/// - [MobileDatabaseAdapter]: Uses SQLite for mobile and desktop platforms
/// - [WebDatabaseAdapter]: Uses SharedPreferences for web platform
abstract class DatabaseAdapter {
  /// Initializes the database adapter.
  ///
  /// Must be called before any other operations.
  Future<void> init();

  /// Inserts a new medication into the database.
  ///
  /// Returns the ID of the inserted medication.
  Future<int> insertMedication(Medication medication);

  /// Inserts all [medications] as one unit: either every entry is stored
  /// or none is.
  ///
  /// Returns the IDs of the inserted medications, in order.
  Future<List<int>> insertMedications(List<Medication> medications);

  /// Retrieves all medications from the database.
  ///
  /// Returns a list of all stored medications.
  Future<List<Medication>> getMedications();

  /// Updates an existing medication in the database.
  ///
  /// Returns the number of rows affected (typically 1).
  Future<int> updateMedication(Medication medication);

  /// Deletes a medication from the database by its ID.
  ///
  /// Returns the number of rows deleted (typically 1).
  Future<int> deleteMedication(int id);

  /// Inserts a new medication log entry into the database.
  Future<int> insertMedicationLog(MedicationLog log);

  /// Records one dose of the medication with [medicationId] taken at
  /// [takenAt].
  ///
  /// The stored stock is read, decremented by one and written together with
  /// a dose log entry as one unit, and the medication is marked as changed.
  /// Returns the stored medication, or null without writing anything when
  /// the medication does not exist or has no stock left.
  Future<Medication?> recordDose(int medicationId, DateTime takenAt);

  /// Adds [amount] units to the stock of the medication with
  /// [medicationId].
  ///
  /// The stored stock is read, increased and written as one unit, and the
  /// medication is marked as changed at [changedAt]. Returns the stored
  /// medication, or null when the medication does not exist. Throws an
  /// [ArgumentError] when [amount] is negative.
  Future<Medication?> addStock(
    int medicationId,
    int amount,
    DateTime changedAt,
  );

  /// Applies [change] to the medication with [medicationId] as it is
  /// stored at that moment.
  ///
  /// The stored record is read, passed to [change] and the result written
  /// as one unit. The id of the stored record is kept. Returns the stored
  /// result, or null without calling [change] when the medication does not
  /// exist.
  Future<Medication?> changeMedication(
    int medicationId,
    Medication Function(Medication current) change,
  );

  /// Stores the result of uploading [uploaded] at [syncedAt].
  ///
  /// The remote id of [uploaded] is always stored. The medication is marked
  /// as synced only when the stored record still has the `updatedAt` of
  /// [uploaded]; a record that was changed in the meantime stays queued for
  /// the next sync. Returns whether the medication was marked as synced.
  Future<bool> markMedicationSynced(Medication uploaded, DateTime syncedAt);

  /// Retrieves all medication log entries for a given medication ID.
  Future<List<MedicationLog>> getMedicationLogs(int medicationId);

  /// Retrieves a single medication by its ID.
  Future<Medication?> getMedication(int id);

  /// Retrieves the last time a dose was taken for a given medication ID.
  Future<DateTime?> getLastTakenTime(int medicationId);

  /// Retrieves all medication logs for today (since midnight).
  /// Returns a list of medication logs that were created today.
  Future<List<MedicationLog>> getMedicationLogsForToday();

  /// Retrieves all medication log entries from the database.
  Future<List<MedicationLog>> getAllLogs();

  /// Returns the file path of the database, or null if not applicable (e.g. Web).
  Future<String?> getDatabasePath();

  /// Closes the underlying storage so its file can be safely replaced.
  ///
  /// [init] must be called again before the adapter is used afterwards.
  Future<void> close();
}
