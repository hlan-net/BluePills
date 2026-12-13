/// Service for managing database backup and restore operations.
///
/// This library provides functionality to backup the local database to
/// Google Drive and restore it when needed. It integrates with
/// [GoogleDriveService] for cloud storage and handles automatic restore
/// when a newer backup is available.
library;

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/services/google_drive_service.dart';
import 'package:bluepills/services/config_service.dart';

/// Service for backing up and restoring the BluePills database.
///
/// This service manages backup operations to Google Drive and automatic
/// restore functionality. It checks for newer backups on startup and
/// can automatically restore them based on user preferences.
///
/// Example usage:
/// ```dart
/// final backupService = BackupService();
///
/// // Create a backup
/// await backupService.backup();
///
/// // Restore from backup
/// final success = await backupService.restore();
/// ```
class BackupService {
  static BackupService _instance = BackupService._internal();

  /// Returns the singleton instance of the BackupService.
  factory BackupService() => _instance;

  /// Sets the singleton instance of the BackupService (used for testing).
  @visibleForTesting
  static set instance(BackupService service) => _instance = service;

  BackupService._internal();

  final GoogleDriveService _driveService = GoogleDriveService();
  final DatabaseHelper _dbHelper = DatabaseHelper();
  final ConfigService _configService = ConfigService();

  /// Backs up the local database to Google Drive.
  ///
  /// Uploads the current database file to Google Drive's app data folder.
  /// The user must be signed in to Google Drive for this operation to succeed.
  ///
  /// Throws an [Exception] if:
  /// - Backup is not supported on the current platform
  /// - The database file is not found
  /// - The upload to Google Drive fails
  Future<void> backup() async {
    final dbPath = await _dbHelper.getDatabasePath();
    if (dbPath == null) {
      throw Exception('Backup not supported on this platform');
    }

    final file = File(dbPath);
    if (!await file.exists()) {
      throw Exception('Database file not found');
    }

    await _driveService.uploadBackup(file);
    await _configService.updateLastBackupTime();
  }

  /// Restores the database from a Google Drive backup.
  ///
  /// Downloads the backup file from Google Drive and replaces the local
  /// database with the backup contents. Returns true if a backup was found
  /// and restored successfully, false if no backup exists.
  ///
  /// The backup is downloaded to a temporary file and only swapped in once
  /// the download has completed; the database is closed for the swap and
  /// reopened afterwards. The previous database is kept until the restored
  /// one has been opened and read, and is put back if that fails.
  ///
  /// Throws an [Exception] if:
  /// - Restore is not supported on the current platform
  /// - The download from Google Drive fails
  Future<bool> restore() async {
    final dbPath = await _dbHelper.getDatabasePath();
    if (dbPath == null) {
      throw Exception('Restore not supported on this platform');
    }

    final metadata = await _driveService.getBackupMetadata();
    if (metadata == null || metadata.id == null) {
      return false; // No backup found
    }

    // Download next to the live database first so that a failed or partial
    // download can never leave the user with a truncated database.
    final tempFile = File('$dbPath.restore');
    try {
      await _driveService.downloadBackup(metadata.id!, tempFile);

      // The database must not be open while its file is swapped, otherwise
      // the open connection keeps reading and writing the replaced file.
      await _dbHelper.close();
      // Journals belong to the old database and must not be replayed
      // against the restored one, so they are set aside together with it.
      // The old files are only removed once the restored database has been
      // opened and read; until then any failure moves them back.
      const asideSuffix = '.pre-restore';
      const suffixes = ['', '-journal', '-wal', '-shm'];
      final setAside = <String>[];
      var swapped = false;
      try {
        for (final suffix in suffixes) {
          final file = File('$dbPath$suffix');
          if (await file.exists()) {
            await file.rename('$dbPath$suffix$asideSuffix');
            setAside.add('$dbPath$suffix');
          }
        }
        await tempFile.rename(dbPath);
        swapped = true;
        await _dbHelper.init();
        await _dbHelper.getMedications();
      } catch (_) {
        // Every step below runs even if an earlier one fails, so the
        // previous files always return to their place and the error that
        // interrupted the restore is the one reported.
        if (swapped) {
          // Remove whatever the restored database left behind before the
          // previous files return to their place.
          await _attempt(_dbHelper.close);
          for (final suffix in suffixes) {
            await _attempt(() async {
              final file = File('$dbPath$suffix');
              if (await file.exists()) {
                await file.delete();
              }
            });
          }
        }
        for (final path in setAside) {
          await _attempt(() => File('$path$asideSuffix').rename(path));
        }
        await _attempt(_dbHelper.init);
        rethrow;
      }
      for (final path in setAside) {
        await File('$path$asideSuffix').delete();
      }
    } catch (e) {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      rethrow;
    }

    return true;
  }

  /// Runs [step] and logs a failure instead of propagating it.
  Future<void> _attempt(Future<void> Function() step) async {
    try {
      await step();
    } catch (e) {
      debugPrint('Restore rollback step failed: $e');
    }
  }

  /// Checks for a newer backup on Google Drive and restores it if available.
  ///
  /// This method is typically called on app startup. It will:
  /// 1. Check if auto-restore is enabled in the app configuration
  /// 2. Attempt silent sign-in to Google Drive
  /// 3. Compare the modification times of local and remote databases
  /// 4. Restore the backup if the remote version is newer
  ///
  /// This operation silently fails if auto-restore is disabled, the user
  /// is not signed in, or no backup is found.
  Future<void> checkAndRestore() async {
    if (!_configService.config.autoRestoreEnabled) return;

    // Check if signed in
    final account = await _driveService.signInSilently();
    if (account == null) return;

    final metadata = await _driveService.getBackupMetadata();
    if (metadata == null) return;

    final dbPath = await _dbHelper.getDatabasePath();
    if (dbPath == null) return;

    final file = File(dbPath);
    DateTime localModified = DateTime.fromMillisecondsSinceEpoch(0);
    if (await file.exists()) {
      localModified = await file.lastModified();
    }

    if (metadata.modifiedTime != null &&
        metadata.modifiedTime!.isAfter(localModified)) {
      debugPrint('Newer backup found. Restoring...');
      await restore();
    }
  }
}
