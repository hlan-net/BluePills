import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:bluepills/database/database_adapter.dart';
import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/models/medication_log.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/services/config_service.dart';
import 'package:bluepills/services/sync_service.dart';
import 'package:bluepills/models/app_config.dart';
import 'package:bluepills/screens/add_stock_screen.dart';
import 'package:bluepills/screens/medication_details_screen.dart';
import 'package:bluepills/screens/medication_form_screen.dart';
import 'package:bluepills/screens/medication_list_screen.dart';
import 'package:bluepills/l10n/app_localizations.dart';
import 'package:bluepills/l10n/app_localizations_delegate.dart';
import 'package:bluepills/notifications/notification_helper.dart';

import 'widget_test.mocks.dart';

@GenerateMocks([
  DatabaseAdapter,
  ConfigService,
  SyncService,
  NotificationHelper,
])
void main() {
  late MockDatabaseAdapter mockDatabaseAdapter;
  late MockConfigService mockConfigService;
  late MockSyncService mockSyncService;
  late MockNotificationHelper mockNotificationHelper;

  setUp(() {
    mockDatabaseAdapter = MockDatabaseAdapter();
    mockConfigService = MockConfigService();
    mockSyncService = MockSyncService();
    mockNotificationHelper = MockNotificationHelper();

    DatabaseHelper.instance = DatabaseHelper.withAdapter(mockDatabaseAdapter);
    ConfigService.instance = mockConfigService;
    SyncService.instance = mockSyncService;
    NotificationHelper.instance = mockNotificationHelper;

    when(mockDatabaseAdapter.init()).thenAnswer((_) async {});
    when(
      mockDatabaseAdapter.getMedicationLogs(any),
    ).thenAnswer((_) async => []);
    when(mockConfigService.config).thenReturn(const AppConfig());
    when(mockConfigService.isSyncEnabled).thenReturn(false);
    when(mockNotificationHelper.init()).thenAnswer((_) async {});
  });

  Widget createTestWidget(Widget child) {
    return MaterialApp(
      localizationsDelegates: const [
        AppLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    );
  }

  testWidgets('Medication list screen loads with no medications', (
    WidgetTester tester,
  ) async {
    when(mockDatabaseAdapter.getMedications()).thenAnswer((_) async => []);

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pump();
    await tester.pump();

    expect(find.text('My Medications'), findsOneWidget);
    expect(find.text('No medications added yet.'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
  });

  testWidgets(
    'Medication list screen shows medication with low stock and expiration',
    (WidgetTester tester) async {
      final now = DateTime.now();
      final med = Medication(
        id: 1,
        name: 'Test Medication',
        dosage: '10mg',
        quantity: 2, // Low stock (< 3)
        frequency: Frequency.onceDaily,
        reminderTime: now,
        expirationDate: now.add(const Duration(days: 5)), // Expiring soon (< 7)
      );

      when(mockDatabaseAdapter.getMedications()).thenAnswer((_) async => [med]);
      when(
        mockDatabaseAdapter.getMedicationLogsForToday(),
      ).thenAnswer((_) async => []);

      await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
      await tester.pump();
      await tester.pump();

      // Found in both "Today's Medications" and "All Medications"
      expect(find.text('Test Medication'), findsAtLeastNWidgets(1));

      // Check for warning icons
      expect(
        find.byIcon(Icons.error),
        findsAtLeastNWidgets(1),
      ); // Critically low stock
      expect(
        find.byIcon(Icons.event),
        findsAtLeastNWidgets(1),
      ); // Expiration icon

      // The banner reports the real count and can be dismissed
      expect(find.text('Critically low stock (1)'), findsOneWidget);
      await tester.tap(find.text('Dismiss'));
      await tester.pump();
      expect(find.text('Critically low stock (1)'), findsNothing);
    },
  );

  testWidgets('Expiring soon filter works', (WidgetTester tester) async {
    final now = DateTime.now();
    final med1 = Medication(
      id: 1,
      name: 'Expiring Soon',
      dosage: '10mg',
      quantity: 10,
      frequency: Frequency.onceDaily,
      reminderTime: now,
      expirationDate: now.add(const Duration(days: 5)),
    );
    final med2 = Medication(
      id: 2,
      name: 'Not Expiring',
      dosage: '10mg',
      quantity: 10,
      frequency: Frequency.asNeeded,
      reminderTime: now,
      expirationDate: now.add(const Duration(days: 100)),
    );

    when(
      mockDatabaseAdapter.getMedications(),
    ).thenAnswer((_) async => [med1, med2]);
    when(
      mockDatabaseAdapter.getMedicationLogsForToday(),
    ).thenAnswer((_) async => []);

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Expiring Soon'), findsAtLeastNWidgets(1));
    expect(find.text('Not Expiring'), findsOneWidget);

    // Tap "Expiring Soon" filter button
    await tester.tap(find.byIcon(Icons.event_available));
    await tester.pumpAndSettle();

    expect(find.text('Expiring Soon'), findsAtLeastNWidgets(1));
    expect(find.text('Not Expiring'), findsNothing);
  });

  testWidgets('Low stock filter works', (WidgetTester tester) async {
    final now = DateTime.now();
    final med1 = Medication(
      id: 1,
      name: 'Low Stock',
      dosage: '10mg',
      quantity: 1,
      frequency: Frequency.onceDaily,
      reminderTime: now,
    );
    final med2 = Medication(
      id: 2,
      name: 'Full Stock',
      dosage: '10mg',
      quantity: 100,
      frequency: Frequency.asNeeded,
      reminderTime: now,
    );

    when(
      mockDatabaseAdapter.getMedications(),
    ).thenAnswer((_) async => [med1, med2]);
    when(
      mockDatabaseAdapter.getMedicationLogsForToday(),
    ).thenAnswer((_) async => []);

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Low Stock'), findsAtLeastNWidgets(1));
    expect(find.text('Full Stock'), findsOneWidget);

    // Tap "Low Stock" filter button
    await tester.tap(find.byIcon(Icons.inventory_2_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Low Stock'), findsAtLeastNWidgets(1));
    expect(find.text('Full Stock'), findsNothing);
  });

  testWidgets('Search filters medication list by name', (
    WidgetTester tester,
  ) async {
    final now = DateTime.now();
    final med1 = Medication(
      id: 1,
      name: 'Aspirin',
      dosage: '10mg',
      quantity: 10,
      frequency: Frequency.onceDaily,
      reminderTime: now,
    );
    final med2 = Medication(
      id: 2,
      name: 'Vitamin D',
      dosage: '10mg',
      quantity: 10,
      frequency: Frequency.onceDaily,
      reminderTime: now,
    );

    when(
      mockDatabaseAdapter.getMedications(),
    ).thenAnswer((_) async => [med1, med2]);
    when(
      mockDatabaseAdapter.getMedicationLogsForToday(),
    ).thenAnswer((_) async => []);

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Aspirin'), findsAtLeastNWidgets(1));
    expect(find.text('Vitamin D'), findsAtLeastNWidgets(1));

    await tester.enterText(find.byType(TextField), 'asp');
    await tester.pumpAndSettle();

    expect(find.text('Aspirin'), findsAtLeastNWidgets(1));
    expect(find.text('Vitamin D'), findsNothing);
  });

  testWidgets('As-needed medication shows last taken text', (
    WidgetTester tester,
  ) async {
    final now = DateTime.now();
    final asNeeded = Medication(
      id: 1,
      name: 'Pain Relief',
      dosage: '10mg',
      quantity: 10,
      frequency: Frequency.asNeeded,
      reminderTime: now,
      isAsNeeded: true,
    );

    when(
      mockDatabaseAdapter.getMedications(),
    ).thenAnswer((_) async => [asNeeded]);
    when(
      mockDatabaseAdapter.getMedicationLogsForToday(),
    ).thenAnswer((_) async => []);
    when(mockDatabaseAdapter.getMedicationLogs(1)).thenAnswer(
      (_) async => [
        MedicationLog(
          medicationId: 1,
          timestamp: DateTime.now().subtract(const Duration(days: 2)),
        ),
      ],
    );

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Last taken: 2 days ago'), findsAtLeastNWidgets(1));
  });

  testWidgets('Speed dial expands and shows options', (
    WidgetTester tester,
  ) async {
    when(mockDatabaseAdapter.getMedications()).thenAnswer((_) async => []);

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    // Tap main FAB
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    // Verify labels are shown
    expect(find.text('New Medication'), findsOneWidget);
    expect(find.text('Log Dose'), findsOneWidget);
    expect(find.text('Set Reminder'), findsOneWidget);
  });

  testWidgets('Medication form saves correctly', (WidgetTester tester) async {
    await tester.pumpWidget(createTestWidget(const MedicationFormScreen()));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'New Med');
    await tester.enterText(find.byType(TextFormField).at(1), '50mg');
    await tester.enterText(find.byType(TextFormField).at(2), '30');

    when(mockDatabaseAdapter.insertMedication(any)).thenAnswer((_) async => 1);
    when(
      mockNotificationHelper.scheduleNotification(
        id: anyNamed('id'),
        title: anyNamed('title'),
        body: anyNamed('body'),
        scheduledTime: anyNamed('scheduledTime'),
        frequencyPattern: anyNamed('frequencyPattern'),
      ),
    ).thenAnswer((_) async => {});

    final saveButton = find.text('Save');
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    verify(mockDatabaseAdapter.insertMedication(any)).called(1);
  });

  testWidgets('Delete medication shows confirmation dialog', (
    WidgetTester tester,
  ) async {
    final now = DateTime.now();
    final med = Medication(
      id: 1,
      name: 'To Delete',
      dosage: '10mg',
      quantity: 10,
      frequency: Frequency.onceDaily,
      reminderTime: now,
    );

    when(mockDatabaseAdapter.getMedications()).thenAnswer((_) async => [med]);
    when(
      mockDatabaseAdapter.getMedicationLogsForToday(),
    ).thenAnswer((_) async => []);

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    // Find and tap delete button
    await tester.tap(find.byIcon(Icons.delete));
    await tester.pumpAndSettle();

    // Verify dialog is shown
    expect(
      find.text('Are you sure you want to delete this medication?'),
      findsOneWidget,
    );
    expect(find.text('Delete'), findsOneWidget); // The button

    // Tap Cancel
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Verify dialog is closed and medication still there
    expect(find.text('To Delete'), findsAtLeastNWidgets(1));
    verifyNever(mockDatabaseAdapter.deleteMedication(any));
  });

  testWidgets('Confirming delete removes the medication before alerts are '
      'rebuilt, even if notifications fail', (WidgetTester tester) async {
    final med = Medication(
      id: 1,
      name: 'To Delete',
      dosage: '10mg',
      quantity: 10,
      frequency: Frequency.onceDaily,
      reminderTime: DateTime.now(),
    );

    when(mockDatabaseAdapter.getMedications()).thenAnswer((_) async => [med]);
    when(
      mockDatabaseAdapter.getMedicationLogsForToday(),
    ).thenAnswer((_) async => []);
    when(mockDatabaseAdapter.deleteMedication(1)).thenAnswer((_) async => 1);
    when(
      mockNotificationHelper.cancelExpirationNotifications(1),
    ).thenThrow(Exception('notifications unavailable'));

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    verifyInOrder([
      mockDatabaseAdapter.deleteMedication(1),
      mockNotificationHelper.cancelNotification(1),
      mockNotificationHelper.cancelNotification(
        NotificationHelper.snoozeIdOffset + 1,
      ),
      mockNotificationHelper.cancelExpirationNotifications(1),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sync button is shown and can be tapped when enabled', (
    WidgetTester tester,
  ) async {
    when(mockConfigService.isSyncEnabled).thenReturn(true);
    when(mockDatabaseAdapter.getMedications()).thenAnswer((_) async => []);

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.sync), findsOneWidget);

    when(mockSyncService.performFullSync()).thenAnswer((_) async => true);
    when(mockSyncService.syncStatus).thenReturn(SyncStatus.success);

    await tester.tap(find.byIcon(Icons.sync));
    await tester.pumpAndSettle();

    verify(mockSyncService.performFullSync()).called(1);
    expect(find.text('Sync completed successfully'), findsOneWidget);
  });

  testWidgets('Logging a dose updates medication quantity and records log', (
    WidgetTester tester,
  ) async {
    final med = Medication(
      id: 1,
      name: 'Painkiller',
      dosage: '20mg',
      quantity: 2,
      frequency: Frequency.onceDaily,
      reminderTime: DateTime.now(),
    );

    when(mockDatabaseAdapter.getMedications()).thenAnswer((_) async => [med]);
    when(
      mockDatabaseAdapter.getMedicationLogsForToday(),
    ).thenAnswer((_) async => []);
    when(mockDatabaseAdapter.updateMedication(any)).thenAnswer((_) async => 1);
    when(
      mockDatabaseAdapter.insertMedicationLog(any),
    ).thenAnswer((_) async => 1);

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    // Open speed dial
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    // Trigger log dose flow and pick medication
    await tester.tap(
      find.widgetWithIcon(FloatingActionButton, Icons.check_circle),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Painkiller'),
      ),
    );
    await tester.pumpAndSettle();

    final updatedMed =
        verify(mockDatabaseAdapter.updateMedication(captureAny)).captured.single
            as Medication;
    verify(mockDatabaseAdapter.insertMedicationLog(any)).called(1);
    expect(updatedMed.quantity, 1);
    expect(find.text('Logged dose for Painkiller'), findsOneWidget);
  });

  testWidgets('Logging dose with empty stock shows warning', (
    WidgetTester tester,
  ) async {
    final med = Medication(
      id: 1,
      name: 'Antibiotic',
      dosage: '10mg',
      quantity: 0,
      frequency: Frequency.onceDaily,
      reminderTime: DateTime.now(),
    );

    when(mockDatabaseAdapter.getMedications()).thenAnswer((_) async => [med]);
    when(
      mockDatabaseAdapter.getMedicationLogsForToday(),
    ).thenAnswer((_) async => []);

    await tester.pumpWidget(createTestWidget(const MedicationListScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithIcon(FloatingActionButton, Icons.check_circle),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Antibiotic'),
      ),
    );
    await tester.pumpAndSettle();

    verifyNever(mockDatabaseAdapter.updateMedication(any));
    expect(find.text('No Antibiotic left in stock'), findsOneWidget);
  });

  testWidgets('Details screen opens the form in edit mode', (
    WidgetTester tester,
  ) async {
    final med = Medication(
      id: 7,
      name: 'Ibuprofen',
      dosage: '400mg',
      quantity: 12,
      frequency: Frequency.onceDaily,
      reminderTime: DateTime(2025, 1, 1, 8),
    );

    await tester.pumpWidget(
      createTestWidget(MedicationDetailsScreen(medication: med)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();

    expect(find.byType(MedicationFormScreen), findsOneWidget);
    expect(find.text('Edit Medication'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Ibuprofen'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '400mg'), findsOneWidget);
  });

  testWidgets('Add stock rejects negative amounts and stores valid ones', (
    WidgetTester tester,
  ) async {
    final med = Medication(
      id: 3,
      name: 'Vitamin D',
      dosage: '10ug',
      quantity: 5,
      frequency: Frequency.onceDaily,
      reminderTime: DateTime(2025, 1, 1, 8),
    );
    when(mockDatabaseAdapter.updateMedication(any)).thenAnswer((_) async => 1);

    await tester.pumpWidget(createTestWidget(AddStockScreen(medication: med)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '-20');
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    verifyNever(mockDatabaseAdapter.updateMedication(any));
    expect(find.text('Please enter a valid number'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '20');
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();

    final updated =
        verify(mockDatabaseAdapter.updateMedication(captureAny)).captured.single
            as Medication;
    expect(updated.quantity, 25);
    expect(updated.needsSync, isTrue);
  });
}
