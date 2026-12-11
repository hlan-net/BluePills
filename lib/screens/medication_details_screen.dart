import 'package:bluepills/database/database_helper.dart';
import 'package:bluepills/models/frequency.dart';
import 'package:bluepills/models/medication.dart';
import 'package:bluepills/screens/add_stock_screen.dart';
import 'package:bluepills/screens/medication_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:bluepills/l10n/app_localizations.dart';

/// Screen displaying detailed information about a specific medication.
///
/// This screen shows all the details of a medication including its name, dosage,
/// frequency, and current stock quantity. It provides a button to navigate to
/// the [AddStockScreen] where users can add more stock to the medication, and
/// an edit action that opens the [MedicationFormScreen].
///
/// The screen automatically refreshes the medication data when returning from
/// the add stock screen to display the updated quantity.
class MedicationDetailsScreen extends StatefulWidget {
  /// The medication to display details for.
  final Medication medication;

  /// Creates a [MedicationDetailsScreen] for the given [medication].
  const MedicationDetailsScreen({super.key, required this.medication});

  @override
  State<MedicationDetailsScreen> createState() =>
      _MedicationDetailsScreenState();
}

class _MedicationDetailsScreenState extends State<MedicationDetailsScreen> {
  late Medication _medication;
  bool _wasUpdated = false;

  @override
  void initState() {
    super.initState();
    _medication = widget.medication;
  }

  /// Reloads the medication after a child screen changed it.
  Future<void> _reloadMedication() async {
    final updatedMedication = await DatabaseHelper().getMedication(
      _medication.id!,
    );
    if (updatedMedication != null && mounted) {
      setState(() {
        _medication = updatedMedication;
        _wasUpdated = true;
      });
    }
  }

  Future<void> _editMedication() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => MedicationFormScreen(medication: _medication),
      ),
    );
    if (result == true) {
      await _reloadMedication();
    }
  }

  List<Widget> _buildDaysOfSupplyInfo(AppLocalizations localizations) {
    final days = _medication.getDaysOfSupply();
    if (days >= 9999) return [];

    Color? textColor;
    FontWeight? fontWeight;
    Widget? icon;

    if (days < 3) {
      textColor = Colors.red;
      fontWeight = FontWeight.bold;
      icon = const Icon(Icons.error, color: Colors.red, size: 20);
    } else if (days < 7) {
      textColor = Colors.amber;
      fontWeight = FontWeight.bold;
      icon = const Icon(Icons.warning, color: Colors.amber, size: 20);
    }

    return [
      const SizedBox(height: 8),
      Row(
        children: [
          if (icon != null) ...[icon, const SizedBox(width: 4)],
          Text(
            localizations.daysOfSupply(days),
            style: TextStyle(color: textColor, fontWeight: fontWeight),
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        Navigator.pop(context, _wasUpdated);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_medication.name),
          actions: [
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: localizations.editMedication,
              onPressed: _editMedication,
            ),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${localizations.dosageLabel} ${_medication.dosage}'),
              const SizedBox(height: 8),
              Text(
                '${localizations.frequencyLabel} ${_medication.frequency.localizedName(localizations)}',
              ),
              const SizedBox(height: 8),
              Text('${localizations.quantityLabel} ${_medication.quantity}'),
              ..._buildDaysOfSupplyInfo(localizations),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () async {
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) =>
                          AddStockScreen(medication: _medication),
                    ),
                  );
                  if (result == true) {
                    await _reloadMedication();
                  }
                },
                child: Text(localizations.addStock),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
