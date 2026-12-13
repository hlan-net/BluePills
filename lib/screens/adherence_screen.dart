/// Adherence tracking screen for medication compliance monitoring.
///
/// This library provides the UI for viewing medication adherence statistics
/// with calendar visualization and percentage calculations for different time periods.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/models/medication_log.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/l10n/app_localizations.dart';
import 'package:bluepills/utils/calendar_days.dart';

/// Calculates the adherence percentage (0 to 100) over [duration] up to [now].
///
/// Expected doses come from every scheduled medication, whether it uses a
/// structured frequency pattern or the simple frequency setting. Days before
/// a medication was created are not counted, and as-needed medications are
/// ignored for both expected and taken doses. A logged dose counts as taken
/// only when its medication was scheduled on the day of the log, and each day
/// counts at most the doses scheduled for it.
@visibleForTesting
double calculateAdherence({
  required List<Medication> medications,
  required List<MedicationLog> logs,
  required Duration duration,
  required DateTime now,
}) {
  final startDate = now.subtract(duration);
  final scheduled = <int?, Medication>{};
  var expectedDoses = 0;

  bool isScheduledOn(Medication medication, DateTime day) {
    if (calendarDaysBetween(medication.createdAt, day) < 0) return false;
    final pattern = medication.frequencyPattern;
    return pattern == null ||
        pattern.shouldTakeOnDate(day, medication.createdAt);
  }

  for (final medication in medications) {
    final dosesPerDay = medication.requiredDosesPerDay;
    if (dosesPerDay <= 0) continue;
    scheduled[medication.id] = medication;

    for (var i = 0; i < duration.inDays; i++) {
      final day = startDate.add(Duration(days: i));
      if (isScheduledOn(medication, day)) {
        expectedDoses += dosesPerDay;
      }
    }
  }

  if (expectedDoses == 0) {
    return 100.0;
  }

  // Logged doses per medication and calendar day.
  final loggedPerDay = <(int?, int, int, int), int>{};
  for (final log in logs) {
    final medication = scheduled[log.medicationId];
    if (medication == null ||
        !log.timestamp.isAfter(startDate) ||
        !log.timestamp.isBefore(now) ||
        !isScheduledOn(medication, log.timestamp)) {
      continue;
    }
    final day = log.timestamp;
    final key = (log.medicationId, day.year, day.month, day.day);
    loggedPerDay[key] = (loggedPerDay[key] ?? 0) + 1;
  }

  // A day contributes at most the doses scheduled for it.
  var takenDoses = 0;
  loggedPerDay.forEach((key, count) {
    takenDoses += math.min(count, scheduled[key.$1]!.requiredDosesPerDay);
  });

  return math.min(takenDoses / expectedDoses * 100, 100.0);
}

/// A stateful widget that displays the medication adherence tracking screen.
///
/// Shows a calendar with markers for days when medications were taken
/// and displays adherence statistics for the last 7 and 30 days.
class AdherenceScreen extends StatefulWidget {
  const AdherenceScreen({super.key});

  @override
  State<AdherenceScreen> createState() => _AdherenceScreenState();
}

/// State class for the adherence screen.
///
/// Manages calendar state, medication data, and adherence calculations
/// for displaying compliance statistics and visual indicators.
class _AdherenceScreenState extends State<AdherenceScreen> {
  CalendarFormat _calendarFormat = CalendarFormat.month;
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  late Future<List<dynamic>> _data;
  List<Medication> _allMedications = [];
  List<MedicationLog> _allLogs = [];

  @override
  void initState() {
    super.initState();
    _data = _fetchAllData();
  }

  /// Fetches all medications and medication logs from the database.
  ///
  /// Returns a list containing medications and logs for adherence calculations.
  Future<List<dynamic>> _fetchAllData() async {
    final medications = await DatabaseHelper().getMedications();
    final logs = await DatabaseHelper().getAllLogs();
    if (mounted) {
      setState(() {
        _allMedications = medications;
        _allLogs = logs;
      });
    }
    return [medications, logs];
  }

  /// Calculates adherence percentage for a given time period.
  ///
  /// Compares the number of doses taken against expected doses based on
  /// medication frequency patterns.
  ///
  /// [duration] The time period to calculate adherence for.
  /// Returns a percentage from 0 to 100.
  double _calculateAdherence(Duration duration) {
    return calculateAdherence(
      medications: _allMedications,
      logs: _allLogs,
      duration: duration,
      now: DateTime.now(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(localizations.medicationAdherence)),
      body: FutureBuilder<List<dynamic>>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return Center(child: Text(localizations.noDataAvailable));
          }

          return Column(
            children: [
              TableCalendar(
                firstDay: DateTime.utc(2010, 10, 16),
                // Must never be earlier than the focused day, so it is
                // derived from today instead of being a fixed date.
                lastDay: DateTime.utc(DateTime.now().year + 10, 12, 31),
                focusedDay: _focusedDay,
                calendarFormat: _calendarFormat,
                selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
                onDaySelected: (selectedDay, focusedDay) {
                  setState(() {
                    _selectedDay = selectedDay;
                    _focusedDay = focusedDay;
                  });
                },
                onFormatChanged: (format) {
                  if (_calendarFormat != format) {
                    setState(() {
                      _calendarFormat = format;
                    });
                  }
                },
                onPageChanged: (focusedDay) {
                  _focusedDay = focusedDay;
                },
                calendarBuilders: CalendarBuilders(
                  markerBuilder: (context, date, events) {
                    final logsOnDay = _allLogs
                        .where((log) => isSameDay(log.timestamp, date))
                        .toList();
                    if (logsOnDay.isNotEmpty) {
                      return Positioned(
                        bottom: 1,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.blue,
                          ),
                        ),
                      );
                    }
                    return null;
                  },
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Column(
                  children: [
                    Text(
                      localizations.adherenceStatistics,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildAdherenceCard(
                          localizations.last7Days,
                          _calculateAdherence(const Duration(days: 7)),
                        ),
                        _buildAdherenceCard(
                          localizations.last30Days,
                          _calculateAdherence(const Duration(days: 30)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Builds a card widget displaying adherence statistics.
  ///
  /// Shows the title and percentage with color-coded indicators based on
  /// the adherence level (green for high, orange for medium, red for low).
  ///
  /// [title] The title text to display on the card.
  /// [percentage] The adherence percentage to display.
  /// Returns a Card widget with the formatted adherence information.
  Widget _buildAdherenceCard(String title, double percentage) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '${percentage.toStringAsFixed(1)}%',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: _getAdherenceColor(percentage),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Returns the appropriate color for the adherence percentage.
  ///
  /// [percentage] The adherence percentage to evaluate.
  /// Returns green for 90%+, orange for 70-89%, and red for below 70%.
  Color _getAdherenceColor(double percentage) {
    if (percentage >= 90) {
      return Colors.green;
    } else if (percentage >= 70) {
      return Colors.orange;
    } else {
      return Colors.red;
    }
  }
}
