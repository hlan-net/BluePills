import 'dart:convert';
import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/models/medication.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// Service for importing medication data from JSON files.
///
/// This service handles the import of medication data from JSON files that were
/// previously exported using [ExportService]. It allows users to restore their
/// medication data or transfer it between devices.
class ImportService {
  static ImportService _instance = ImportService._internal();

  /// Returns the singleton instance of the ImportService.
  factory ImportService() => _instance;

  /// Sets the singleton instance of the ImportService (used for testing).
  @visibleForTesting
  static set instance(ImportService service) => _instance = service;

  ImportService._internal();

  DatabaseHelper get _databaseHelper => DatabaseHelper();

  /// Parses an export file into medications ready to be inserted.
  ///
  /// The whole file is parsed before anything is stored, so a malformed
  /// entry fails the import instead of leaving it half done. Ids are cleared
  /// so that every entry is inserted as a new medication.
  ///
  /// Throws a [FormatException] if the content is not a list of medications.
  @visibleForTesting
  List<Medication> parseMedications(String jsonString) {
    final decoded = jsonDecode(jsonString);
    if (decoded is! List) {
      throw const FormatException('Expected a list of medications');
    }

    return decoded.map((entry) {
      if (entry is! Map) {
        throw const FormatException('Expected a medication object');
      }
      final map = Map<String, dynamic>.from(entry);
      if (map['name'] is! String || map['dosage'] is! String) {
        throw const FormatException('Medication is missing name or dosage');
      }
      return Medication.fromMap(map)..id = null;
    }).toList();
  }

  /// Imports medications from a JSON file selected by the user.
  ///
  /// Opens a file picker that allows the user to select a JSON file containing
  /// medication data. The medications are parsed and inserted into the local database.
  /// Each imported medication is assigned a new ID to prevent conflicts with existing data.
  ///
  /// Only JSON files are accepted by the file picker. The file must contain an array
  /// of medication objects in the format produced by [ExportService.exportMedications].
  ///
  /// Returns `false` if the user cancelled the file picker and nothing was
  /// imported, `true` once the selected file has been imported.
  ///
  /// Throws an exception if the import operation fails (e.g., invalid file format,
  /// database error).
  ///
  /// Example:
  /// ```dart
  /// final importService = ImportService();
  /// await importService.importMedications();
  /// ```
  Future<bool> importMedications() async {
    try {
      // Use file_picker to select a file
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (file == null) {
        return false;
      }

      final medications = parseMedications(
        utf8.decode(await file.readAsBytes()),
      );
      await insertAll(medications);
      return true;
    } catch (e) {
      // Handle exceptions
      debugPrint('Error importing medications: $e');
      rethrow;
    }
  }

  /// Stores [medications] as one unit.
  ///
  /// If storing any entry fails, the entries stored so far are removed again
  /// before the error is rethrown, so an import either adds every medication
  /// or none.
  @visibleForTesting
  Future<void> insertAll(List<Medication> medications) async {
    final insertedIds = <int>[];
    try {
      for (final medication in medications) {
        insertedIds.add(await _databaseHelper.insertMedication(medication));
      }
    } catch (_) {
      for (final id in insertedIds) {
        try {
          await _databaseHelper.deleteMedication(id);
        } catch (e) {
          debugPrint('Error undoing imported medication: $e');
        }
      }
      rethrow;
    }
  }
}
