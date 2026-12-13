import 'package:bluepills/l10n/app_localizations.dart';
import 'package:bluepills/l10n/app_localizations_delegate.dart';
import 'package:bluepills/models/frequency_pattern.dart';
import 'package:bluepills/widgets/frequency_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      localizationsDelegates: const [
        AppLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );
  }

  testWidgets('renders stored values outside the dropdown ranges', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        FrequencySelector(
          initialPattern: FrequencyPattern.everyNDays(days: 30, timesPerDay: 9),
          onPatternChanged: (_) {},
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('14'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
  });

  testWidgets('reports the pattern when a day is toggled', (
    WidgetTester tester,
  ) async {
    FrequencyPattern? reported;
    await tester.pumpWidget(
      wrap(
        FrequencySelector(
          initialPattern: FrequencyPattern.specificDays(daysOfWeek: [1]),
          onPatternChanged: (pattern) => reported = pattern,
        ),
      ),
    );

    await tester.tap(find.text('Wed'));
    await tester.pump();

    expect(reported, isNotNull);
    expect(reported!.type, FrequencyType.specificDays);
    expect(reported!.daysOfWeek, [1, 3]);
  });
}
