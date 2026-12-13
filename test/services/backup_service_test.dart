import 'dart:io';

import 'package:bluepills/database/database_adapter.dart';
import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/models/app_config.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/services/backup_service.dart';
import 'package:bluepills/services/config_service.dart';
import 'package:bluepills/services/google_drive_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;

class _FakeAdapter extends Fake implements DatabaseAdapter {
  _FakeAdapter(this.path, this.events);

  final String path;
  final List<String> events;
  bool failOpen = false;
  bool failCloseOfRestored = false;

  @override
  Future<void> init() async {
    events.add('init');
    // Like SQLite, refuse to open a file that is not a database.
    if (failOpen && File(path).readAsStringSync() == 'restored') {
      throw const FormatException('file is not a database');
    }
  }

  @override
  Future<List<Medication>> getMedications() async => [];

  @override
  Future<void> close() async {
    events.add('close');
    if (failCloseOfRestored && File(path).readAsStringSync() == 'restored') {
      throw StateError('close failed');
    }
  }

  @override
  Future<String?> getDatabasePath() async => path;
}

class _FakeDriveService extends Fake implements GoogleDriveService {
  _FakeDriveService(this.events);

  final List<String> events;
  bool failDownload = false;
  bool writeNothing = false;
  bool hasBackup = true;

  @override
  Future<void> uploadBackup(File file) async => events.add('upload');

  @override
  Future<drive.File?> getBackupMetadata() async =>
      hasBackup ? (drive.File()..id = 'backup-id') : null;

  @override
  Future<void> downloadBackup(String fileId, File targetFile) async {
    events.add('download');
    if (writeNothing) {
      return;
    }
    if (failDownload) {
      await targetFile.writeAsString('partial');
      throw Exception('network down');
    }
    await targetFile.writeAsString('restored');
  }
}

class _FakeConfigService extends Fake implements ConfigService {
  DateTime? lastBackupTime;

  @override
  AppConfig get config => const AppConfig();

  @override
  Future<void> updateLastBackupTime([DateTime? time]) async {
    lastBackupTime = time ?? DateTime.now();
  }
}

void main() {
  late Directory tempDir;
  late File dbFile;
  late File journalFile;
  late File restoreFile;
  late List<String> events;
  late _FakeDriveService driveService;
  late _FakeConfigService configService;
  late _FakeAdapter adapter;

  // BackupService captures its collaborators when the singleton is first
  // created, so they are installed once and reconfigured per test.
  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('bluepills_backup_test');
    final dbPath = '${tempDir.path}/medications.db';
    dbFile = File(dbPath);
    journalFile = File('$dbPath-journal');
    restoreFile = File('$dbPath.restore');
    events = [];
    driveService = _FakeDriveService(events);
    configService = _FakeConfigService();
    GoogleDriveService.instance = driveService;
    ConfigService.instance = configService;
    adapter = _FakeAdapter(dbPath, events);
    DatabaseHelper.instance = DatabaseHelper.withAdapter(adapter);
  });

  setUp(() {
    events.clear();
    adapter
      ..failOpen = false
      ..failCloseOfRestored = false;
    driveService
      ..failDownload = false
      ..writeNothing = false
      ..hasBackup = true;
    if (journalFile.existsSync()) {
      journalFile.deleteSync();
    }
    configService.lastBackupTime = null;
    dbFile.writeAsStringSync('original');
  });

  tearDownAll(() {
    tempDir.deleteSync(recursive: true);
  });

  test('backup uploads the database and records the backup time', () async {
    await BackupService().backup();

    expect(events, ['upload']);
    expect(configService.lastBackupTime, isNotNull);
  });

  test('restore swaps the database in while it is closed', () async {
    journalFile.writeAsStringSync('stale journal');

    final restored = await BackupService().restore();

    expect(restored, isTrue);
    expect(events, ['download', 'close', 'init']);
    expect(dbFile.readAsStringSync(), 'restored');
    expect(journalFile.existsSync(), isFalse);
    expect(restoreFile.existsSync(), isFalse);
  });

  test('failed download leaves the existing database untouched', () async {
    driveService.failDownload = true;

    await expectLater(BackupService().restore(), throwsException);

    expect(dbFile.readAsStringSync(), 'original');
    expect(restoreFile.existsSync(), isFalse);
    expect(events, ['download']);
  });

  test('failed swap puts the existing database and journal back', () async {
    journalFile.writeAsStringSync('journal');
    // Without a downloaded file there is nothing to move into place.
    driveService.writeNothing = true;

    await expectLater(BackupService().restore(), throwsA(anything));

    expect(dbFile.readAsStringSync(), 'original');
    expect(journalFile.readAsStringSync(), 'journal');
    expect(tempDir.listSync().map((f) => f.uri.pathSegments.last).toSet(), {
      'medications.db',
      'medications.db-journal',
    });
    expect(events, ['download', 'close', 'init']);
  });

  test('a backup that cannot be opened keeps the existing database', () async {
    journalFile.writeAsStringSync('journal');
    adapter.failOpen = true;

    await expectLater(BackupService().restore(), throwsFormatException);

    expect(dbFile.readAsStringSync(), 'original');
    expect(journalFile.readAsStringSync(), 'journal');
    expect(tempDir.listSync().map((f) => f.uri.pathSegments.last).toSet(), {
      'medications.db',
      'medications.db-journal',
    });
    expect(events, ['download', 'close', 'init', 'close', 'init']);
  });

  test('a failing rollback step still puts the existing database back and '
      'reports the original error', () async {
    journalFile.writeAsStringSync('journal');
    adapter
      ..failOpen = true
      ..failCloseOfRestored = true;

    await expectLater(BackupService().restore(), throwsFormatException);

    expect(dbFile.readAsStringSync(), 'original');
    expect(journalFile.readAsStringSync(), 'journal');
    expect(tempDir.listSync().map((f) => f.uri.pathSegments.last).toSet(), {
      'medications.db',
      'medications.db-journal',
    });
    expect(events, ['download', 'close', 'init', 'close', 'init']);
  });

  test('restore returns false when no backup exists', () async {
    driveService.hasBackup = false;

    expect(await BackupService().restore(), isFalse);
    expect(dbFile.readAsStringSync(), 'original');
    expect(events, isEmpty);
  });
}
