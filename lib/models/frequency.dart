import 'package:bluepills/l10n/app_localizations.dart';

/// Enum for medication frequency.
enum Frequency { onceDaily, twiceDaily, threeTimesDaily, asNeeded }

/// Localized display text for [Frequency] values.
extension FrequencyLocalization on Frequency {
  /// Returns the user-visible name of this frequency.
  String localizedName(AppLocalizations localizations) {
    switch (this) {
      case Frequency.onceDaily:
        return localizations.onceDaily;
      case Frequency.twiceDaily:
        return localizations.twiceDaily;
      case Frequency.threeTimesDaily:
        return localizations.threeTimesDaily;
      case Frequency.asNeeded:
        return localizations.asNeeded;
    }
  }
}
