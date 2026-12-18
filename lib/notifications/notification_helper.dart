/// Helper service for managing local notifications.
///
/// This library provides functionality for scheduling and displaying
/// medication reminder notifications using flutter_local_notifications.
library;

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/frequency_pattern.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/services/config_service.dart';
import 'package:bluepills/utils/calendar_days.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

/// The current OS-level notification permission state.
class NotificationPermissionStatus {
  /// Whether the app is allowed to show notifications at all.
  final bool notificationsGranted;

  /// Whether the app can schedule exact (time-precise) alarms.
  ///
  /// Reminders still fire when this is denied, but the OS may delay them.
  final bool exactAlarmsGranted;

  /// Creates a permission status snapshot.
  const NotificationPermissionStatus({
    required this.notificationsGranted,
    required this.exactAlarmsGranted,
  });
}

/// Singleton service for managing local notifications.
class NotificationHelper {
  static NotificationHelper _instance = NotificationHelper._internal();

  /// Returns the singleton instance of the NotificationHelper.
  factory NotificationHelper() => _instance;

  /// Sets the singleton instance of the NotificationHelper (used for testing).
  @visibleForTesting
  static set instance(NotificationHelper helper) => _instance = helper;

  NotificationHelper._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  /// Action identifier for marking medication as taken.
  static const String actionTake = 'action_take';

  /// Action identifier for snoozing a reminder.
  static const String actionSnooze = 'action_snooze';

  /// Base ID offset for expiration notifications to avoid collision.
  static const int expirationIdOffset = 1000000;

  /// Base ID offset for snoozed reminder notifications.
  static const int snoozeIdOffset = 2000000;

  /// Base ID offset for grouped expiration notifications.
  static const int groupedExpirationIdOffset = 3000000;

  /// Notification id that app versions before 1.7.0 used for the settings
  /// screen's test notification. It was scheduled as a daily repeating
  /// alarm, so it keeps firing on upgraded installs until it is cancelled.
  static const int legacyTestNotificationId = 999;

  /// Initializes the notification system with platform-specific settings.
  Future<void> init() async {
    tz.initializeTimeZones();
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('app_icon');
    const LinuxInitializationSettings initializationSettingsLinux =
        LinuxInitializationSettings(defaultActionName: 'Open');
    const InitializationSettings initializationSettings =
        InitializationSettings(
          android: initializationSettingsAndroid,
          linux: initializationSettingsLinux,
        );
    await _notificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: _onDidReceiveNotificationResponse,
    );

    await requestPermissionsIfEnabled();
  }

  /// Requests the notification and exact-alarm permissions, unless the
  /// user has turned reminders off in settings.
  @visibleForTesting
  Future<void> requestPermissionsIfEnabled() async {
    if (ConfigService().config.notificationsEnabled) {
      await requestNotificationPermission();
      await requestExactAlarmPermission();
    }
  }

  AndroidFlutterLocalNotificationsPlugin? _androidPlugin() =>
      _notificationsPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();

  /// Checks the current OS-level notification and exact-alarm permission
  /// state. Platforms without this permission model (desktop, web) always
  /// report both as granted.
  Future<NotificationPermissionStatus> checkPermissionStatus() async {
    try {
      final androidPlugin = _androidPlugin();
      if (androidPlugin == null) {
        return const NotificationPermissionStatus(
          notificationsGranted: true,
          exactAlarmsGranted: true,
        );
      }
      final notificationsGranted =
          await androidPlugin.areNotificationsEnabled() ?? false;
      final exactAlarmsGranted =
          await androidPlugin.canScheduleExactNotifications() ?? false;
      return NotificationPermissionStatus(
        notificationsGranted: notificationsGranted,
        exactAlarmsGranted: exactAlarmsGranted,
      );
    } catch (e) {
      debugPrint('Error checking notification permission status: $e');
      return const NotificationPermissionStatus(
        notificationsGranted: true,
        exactAlarmsGranted: true,
      );
    }
  }

  /// Requests the runtime notification permission (Android 13+).
  ///
  /// Returns whether it is granted afterwards. If it was already
  /// permanently denied, the OS shows no dialog and this just reports the
  /// current state; use [openNotificationSettings] as a fallback.
  Future<bool> requestNotificationPermission() async {
    try {
      final androidPlugin = _androidPlugin();
      if (androidPlugin == null) {
        return true;
      }
      return await androidPlugin.requestNotificationsPermission() ?? false;
    } catch (e) {
      debugPrint('Error requesting notification permission: $e');
      return false;
    }
  }

  /// Requests the exact-alarm scheduling permission (Android 12+).
  ///
  /// On Android this opens the system settings screen directly when the
  /// permission is still missing.
  Future<bool> requestExactAlarmPermission() async {
    try {
      final androidPlugin = _androidPlugin();
      if (androidPlugin == null) {
        return true;
      }
      return await androidPlugin.requestExactAlarmsPermission() ?? false;
    } catch (e) {
      debugPrint('Error requesting exact alarm permission: $e');
      return false;
    }
  }

  /// Opens the OS notification settings screen for this app. Used when the
  /// notification permission was permanently denied and can no longer be
  /// requested through the normal in-app dialog.
  Future<void> openNotificationSettings() async {
    try {
      await AppSettings.openAppSettings(type: AppSettingsType.notification);
    } catch (e) {
      debugPrint('Error opening notification settings: $e');
    }
  }

  /// Reschedules reminders for every medication that uses them and
  /// refreshes expiration alerts. Used after notifications are re-enabled
  /// from settings.
  Future<void> rescheduleAllReminders() async {
    final medications = await DatabaseHelper().getMedications();
    for (final med in medications) {
      if (med.id == null || med.isAsNeeded) {
        continue;
      }
      await scheduleMedicationReminder(med);
    }
    await refreshGroupedExpirationNotifications();
  }

  /// Brings the OS-side schedule in line with the stored medications.
  ///
  /// Run at app start. Removes the repeating test notification left behind
  /// by older versions, then schedules every reminder again so that
  /// medications which arrived through sync, import or a restored backup,
  /// and one-off reminders whose dose was never logged, get their alarm
  /// back. Does not schedule anything while reminders are turned off.
  Future<void> restoreScheduledReminders() async {
    try {
      await _notificationsPlugin.cancel(id: legacyTestNotificationId);
    } catch (e) {
      debugPrint('Error cancelling legacy test notification: $e');
    }

    if (!ConfigService().config.notificationsEnabled) {
      return;
    }

    try {
      await rescheduleAllReminders();
    } catch (e) {
      debugPrint('Error restoring scheduled reminders: $e');
    }
  }

  void _onDidReceiveNotificationResponse(NotificationResponse details) {
    if (details.payload == null) {
      return;
    }

    final medicationId = int.tryParse(details.payload!);
    if (medicationId == null) {
      return;
    }

    // The plugin callback is synchronous, so failures of the async handlers
    // have to be caught here or they become unhandled zone errors.
    if (details.actionId == actionTake) {
      _handleTakeAction(medicationId).catchError((Object e) {
        debugPrint('Error handling take action: $e');
      });
      return;
    }

    if (details.actionId == actionSnooze) {
      _handleSnoozeAction(medicationId).catchError((Object e) {
        debugPrint('Error handling snooze action: $e');
      });
    }
  }

  Future<void> _handleTakeAction(int medicationId) async {
    final db = DatabaseHelper();
    final med = await db.getMedication(medicationId);
    if (med == null || med.quantity <= 0) {
      return;
    }

    final updatedMed = await db.recordDose(med);
    if (updatedMed == null) {
      return;
    }
    await _scheduleNextOccurrenceIfNeeded(updatedMed);
    debugPrint('Logged dose for ${med.name} from notification action');
  }

  Future<void> _handleSnoozeAction(int medicationId) async {
    final db = DatabaseHelper();
    final med = await db.getMedication(medicationId);
    if (med == null) {
      return;
    }

    final snoozeTime = DateTime.now().add(const Duration(minutes: 15));
    await scheduleNotification(
      id: snoozeIdOffset + med.id!,
      title: 'Snoozed: ${med.name}',
      body: 'Time to take your ${med.dosage}!',
      scheduledTime: snoozeTime,
      repeat: false,
      // The notification id carries the snooze offset, but the actions must
      // still act on the medication itself.
      payload: med.id!.toString(),
    );
    debugPrint('Snoozed ${med.name} for 15 minutes');
  }

  Future<void> _scheduleNextOccurrenceIfNeeded(Medication med) async {
    if (med.isAsNeeded) {
      return;
    }

    final pattern = med.frequencyPattern;
    if (pattern == null || pattern.type != FrequencyType.everyNDays) {
      return;
    }

    final next = _nextReminderDateTime(
      med,
      from: DateTime.now().add(const Duration(minutes: 1)),
    );
    if (next == null) {
      return;
    }

    await scheduleMedicationReminder(
      med.copyWith(reminderTime: next),
      repeat: false,
    );
  }

  /// Schedules a medication reminder using medication data.
  Future<void> scheduleMedicationReminder(
    Medication medication, {
    DateTime? from,
    bool repeat = true,
  }) async {
    if (medication.id == null || medication.isAsNeeded) {
      return;
    }

    final nextTime = _nextReminderDateTime(medication, from: from);
    if (nextTime == null) {
      return;
    }

    final pattern = medication.frequencyPattern;
    final supportsPlatformRepeat =
        pattern == null ||
        pattern.type == FrequencyType.daily ||
        pattern.type == FrequencyType.specificDays;

    await scheduleNotification(
      id: medication.id!,
      title: medication.name,
      body: 'Time to take your ${medication.dosage}!',
      scheduledTime: nextTime,
      frequencyPattern: pattern,
      repeat: repeat && supportsPlatformRepeat,
    );
  }

  DateTime? _nextReminderDateTime(Medication med, {DateTime? from}) {
    if (med.isAsNeeded) {
      return null;
    }

    final now = from ?? DateTime.now();
    final reminder = med.reminderTime;
    final pattern = med.frequencyPattern;

    DateTime dateWithReminder(DateTime date) {
      return DateTime(
        date.year,
        date.month,
        date.day,
        reminder.hour,
        reminder.minute,
      );
    }

    bool isScheduledOnDate(DateTime date) {
      if (pattern != null) {
        return pattern.shouldTakeOnDate(date, med.createdAt);
      }

      switch (med.frequency) {
        case Frequency.onceDaily:
        case Frequency.twiceDaily:
        case Frequency.threeTimesDaily:
          return true;
        case Frequency.asNeeded:
          return false;
      }
    }

    for (var offset = 0; offset <= 366; offset++) {
      final candidateDate = now.add(Duration(days: offset));
      if (!isScheduledOnDate(candidateDate)) {
        continue;
      }

      final candidate = dateWithReminder(candidateDate);
      if (candidate.isAfter(now)) {
        return candidate;
      }
    }

    return null;
  }

  /// Schedules a notification to be displayed.
  ///
  /// [payload] is the medication id the notification actions act on. It
  /// defaults to [id], which is correct for regular reminders where the
  /// notification id is the medication id.
  ///
  /// [repeat] (default true) aligns the notification to recur at
  /// [scheduledTime]'s time-of-day rather than firing once at the exact
  /// instant given, dropping seconds in the process. Pass `repeat: false`
  /// for a one-off notification (e.g. a test or snoozed reminder), or a
  /// near-term [scheduledTime] may get pushed a full day out.
  Future<void> scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledTime,
    FrequencyPattern? frequencyPattern,
    bool repeat = true,
    String? payload,
  }) async {
    DateTimeComponents? matchDateTimeComponents;
    if (!repeat) {
      matchDateTimeComponents = null;
    } else if (frequencyPattern != null) {
      switch (frequencyPattern.type) {
        case FrequencyType.daily:
          matchDateTimeComponents = DateTimeComponents.time;
          break;
        case FrequencyType.specificDays:
          matchDateTimeComponents = DateTimeComponents.dayOfWeekAndTime;
          break;
        case FrequencyType.everyNDays:
        case FrequencyType.asNeeded:
          matchDateTimeComponents = null;
          break;
      }
    } else {
      matchDateTimeComponents = DateTimeComponents.time;
    }

    DateTime effectiveScheduledTime = scheduledTime;
    if (repeat && matchDateTimeComponents != null) {
      final reminderTime = DateTime(
        scheduledTime.year,
        scheduledTime.month,
        scheduledTime.day,
        scheduledTime.hour,
        scheduledTime.minute,
      );
      if (!reminderTime.isAfter(DateTime.now())) {
        effectiveScheduledTime = reminderTime.add(const Duration(days: 1));
      }
    }

    var tzScheduledTime = tz.TZDateTime.from(effectiveScheduledTime, tz.local);
    final now = tz.TZDateTime.now(tz.local);
    if (tzScheduledTime.isBefore(now) && matchDateTimeComponents == null) {
      tzScheduledTime = tzScheduledTime.add(const Duration(days: 1));
    }

    await _notificationsPlugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tzScheduledTime,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'medication_reminders',
          'Medication Reminders',
          channelDescription: 'Reminders to take your medication',
          importance: Importance.high,
          priority: Priority.high,
          enableVibration: true,
          playSound: true,
          actions: <AndroidNotificationAction>[
            AndroidNotificationAction(
              actionTake,
              'Take',
              showsUserInterface: false,
            ),
            AndroidNotificationAction(
              actionSnooze,
              'Snooze (15m)',
              showsUserInterface: false,
            ),
          ],
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      matchDateTimeComponents: matchDateTimeComponents,
      payload: payload ?? id.toString(),
    );
  }

  /// Schedules expiration notifications for a medication.
  Future<void> scheduleExpirationNotifications(Medication med) async {
    if (med.expirationDate == null || med.id == null) {
      return;
    }

    await _cancelAllLegacyExpirationNotifications();
    await refreshGroupedExpirationNotifications();
  }

  /// Rebuilds grouped expiration notifications for all medications.
  Future<void> refreshGroupedExpirationNotifications() async {
    await _cancelGroupedExpirationNotifications();

    final medications = await DatabaseHelper().getMedications();
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final grouped = <_GroupedExpirationKey, List<Medication>>{};

    for (final med in medications) {
      if (med.id == null || med.expirationDate == null) {
        continue;
      }

      final expirationDate = DateTime(
        med.expirationDate!.year,
        med.expirationDate!.month,
        med.expirationDate!.day,
      );

      for (final daysBefore in const [30, 7, 0]) {
        final alertDate = expirationDate.subtract(Duration(days: daysBefore));
        if (alertDate.isBefore(startOfToday)) {
          continue;
        }

        final key = _GroupedExpirationKey(
          alertDate: alertDate,
          daysBefore: daysBefore,
        );
        grouped.putIfAbsent(key, () => []).add(med);
      }
    }

    for (final entry in grouped.entries) {
      await _scheduleGroupedExpirationAlert(entry.key, entry.value);
    }
  }

  Future<void> _scheduleGroupedExpirationAlert(
    _GroupedExpirationKey key,
    List<Medication> medications,
  ) async {
    if (medications.isEmpty) {
      return;
    }

    final sortedNames = medications.map((m) => m.name).toList()..sort();
    final title = key.daysBefore == 0
        ? (sortedNames.length > 1
              ? 'Medications Expire Today'
              : 'Medication Expires Today')
        : (sortedNames.length > 1
              ? 'Medications Expiring Soon'
              : 'Medication Expiring Soon');

    final body = _buildGroupedExpirationBody(
      daysBefore: key.daysBefore,
      medicationNames: sortedNames,
    );

    final dayCode = calendarDaysBetween(DateTime(2020, 1, 1), key.alertDate);
    final notificationId =
        groupedExpirationIdOffset + (key.daysBefore * 100000) + dayCode;

    await _scheduleExpirationAlert(
      id: notificationId,
      title: title,
      body: body,
      scheduledTime: key.alertDate,
      useIdOffset: false,
    );
  }

  String _buildGroupedExpirationBody({
    required int daysBefore,
    required List<String> medicationNames,
  }) {
    final count = medicationNames.length;
    final preview = medicationNames.take(3).join(', ');
    final hasMore = count > 3;
    final suffix = hasMore ? ' +${count - 3} more' : '';

    if (daysBefore == 0) {
      if (count == 1) {
        return '${medicationNames.first} expires today!';
      }
      return '$count medications expire today: $preview$suffix';
    }

    if (count == 1) {
      return '${medicationNames.first} will expire in $daysBefore days.';
    }
    return '$count medications will expire in $daysBefore days: $preview$suffix';
  }

  Future<void> _cancelAllLegacyExpirationNotifications() async {
    final pending = await _notificationsPlugin.pendingNotificationRequests();
    for (final notification in pending) {
      final id = notification.id;
      if (id >= expirationIdOffset && id < groupedExpirationIdOffset) {
        await _notificationsPlugin.cancel(id: id);
      }
    }
  }

  Future<void> _cancelGroupedExpirationNotifications() async {
    final pending = await _notificationsPlugin.pendingNotificationRequests();
    for (final notification in pending) {
      final id = notification.id;
      if (id >= groupedExpirationIdOffset &&
          id < groupedExpirationIdOffset + 10000000) {
        await _notificationsPlugin.cancel(id: id);
      }
    }
  }

  Future<void> _scheduleExpirationAlert({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledTime,
    bool useIdOffset = true,
  }) async {
    final finalId = useIdOffset ? expirationIdOffset + id : id;

    final alertTime = DateTime(
      scheduledTime.year,
      scheduledTime.month,
      scheduledTime.day,
      9,
    );

    var tzAlertTime = tz.TZDateTime.from(alertTime, tz.local);
    final now = tz.TZDateTime.now(tz.local);
    if (tzAlertTime.isBefore(now)) {
      return;
    }

    await _notificationsPlugin.zonedSchedule(
      id: finalId,
      title: title,
      body: body,
      scheduledDate: tzAlertTime,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'medication_expiration',
          'Expiration Alerts',
          channelDescription: 'Alerts when your medication is about to expire',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  /// Cancels a scheduled notification.
  Future<void> cancelNotification(int id) async {
    await _notificationsPlugin.cancel(id: id);
  }

  /// Cancels all scheduled notifications.
  Future<void> cancelAllNotifications() async {
    await _notificationsPlugin.cancelAll();
  }

  /// Cancels expiration notifications for a medication.
  Future<void> cancelExpirationNotifications(int medicationId) async {
    await _notificationsPlugin.cancel(
      id: expirationIdOffset + medicationId * 10 + 1,
    );
    await _notificationsPlugin.cancel(
      id: expirationIdOffset + medicationId * 10 + 2,
    );
    await _notificationsPlugin.cancel(
      id: expirationIdOffset + medicationId * 10 + 3,
    );
    await refreshGroupedExpirationNotifications();
  }
}

class _GroupedExpirationKey {
  final DateTime alertDate;
  final int daysBefore;

  const _GroupedExpirationKey({
    required this.alertDate,
    required this.daysBefore,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }

    return other is _GroupedExpirationKey &&
        other.daysBefore == daysBefore &&
        other.alertDate.year == alertDate.year &&
        other.alertDate.month == alertDate.month &&
        other.alertDate.day == alertDate.day;
  }

  @override
  int get hashCode {
    return Object.hash(
      alertDate.year,
      alertDate.month,
      alertDate.day,
      daysBefore,
    );
  }
}
