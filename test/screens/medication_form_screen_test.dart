import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/database/web_database_adapter.dart';
import 'package:bluepills/l10n/app_localizations.dart';
import 'package:bluepills/l10n/app_localizations_delegate.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/notifications/notification_helper.dart';
import 'package:bluepills/screens/medication_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widget_test.mocks.dart';

void main() {
  late DatabaseHelper helper;
  late MockNotificationHelper notificationHelper;
  late Medication opened;

  // The storage is set up inside each test body so that its work runs in
  // the zone of that test.
  Future<void> openForm(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    helper = DatabaseHelper.withAdapter(WebDatabaseAdapter());
    DatabaseHelper.instance = helper;
    await helper.init();
    notificationHelper = MockNotificationHelper();
    NotificationHelper.instance = notificationHelper;

    // A medication that has already been synced and not touched since.
    final id = await helper.insertMedication(
      Medication(
        name: 'Aspirin',
        dosage: '100mg',
        quantity: 10,
        frequency: Frequency.onceDaily,
        reminderTime: DateTime(2025, 1, 1, 8),
        remoteId: 'abc',
        lastSynced: DateTime(2025, 1, 2),
        needsSync: false,
        createdAt: DateTime(2025, 1, 1),
        updatedAt: DateTime(2025, 1, 1),
      ),
    );
    opened = (await helper.getMedication(id))!;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: MedicationFormScreen(medication: opened),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    final saveButton = find.text('Save');
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();
  }

  testWidgets('saving keeps a dose recorded while the form was open', (
    tester,
  ) async {
    await openForm(tester);
    await helper.recordDose(opened);

    await tester.enterText(find.byType(TextFormField).at(0), 'Aspirin Forte');
    await save(tester);

    final stored = (await helper.getMedication(opened.id!))!;
    expect(stored.name, 'Aspirin Forte');
    expect(stored.quantity, 9);
    expect(stored.remoteId, 'abc');
    expect(stored.lastSynced, DateTime(2025, 1, 2));
    expect(stored.createdAt, DateTime(2025, 1, 1));
    expect(stored.needsSync, isTrue);
    expect(stored.updatedAt.isAfter(DateTime(2025, 1, 1)), isTrue);
    expect(await helper.getMedicationLogs(opened.id!), hasLength(1));

    // The reminder is scheduled from the stored record.
    final scheduled =
        verify(
              notificationHelper.scheduleMedicationReminder(captureAny),
            ).captured.single
            as Medication;
    expect(scheduled.quantity, 9);
    expect(scheduled.name, 'Aspirin Forte');
  });

  testWidgets('saving writes a quantity that was changed in the form', (
    tester,
  ) async {
    await openForm(tester);
    await helper.recordDose(opened);

    await tester.enterText(find.byType(TextFormField).at(2), '30');
    await save(tester);

    final stored = (await helper.getMedication(opened.id!))!;
    expect(stored.quantity, 30);
    expect(stored.needsSync, isTrue);
  });

  testWidgets('saving does not recreate a medication that was deleted', (
    tester,
  ) async {
    await openForm(tester);
    await helper.deleteMedication(opened.id!);

    await tester.enterText(find.byType(TextFormField).at(0), 'Aspirin Forte');
    await save(tester);

    expect(await helper.getMedications(), isEmpty);
    expect(
      find.text(
        'This medication no longer exists. Your changes were not saved.',
      ),
      findsOneWidget,
    );
    verifyNever(notificationHelper.scheduleMedicationReminder(any));
  });
}
