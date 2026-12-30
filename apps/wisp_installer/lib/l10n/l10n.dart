// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:wisp_installer/l10n/app_localizations.dart';

export 'package:wisp_installer/l10n/app_localizations.dart';

/// Live locale override for the installer wizard (`null` follows OS locale).
final ValueNotifier<Locale?> installerLocaleNotifier =
    ValueNotifier<Locale?>(null);

extension InstallerL10nContext on BuildContext {
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      lookupAppLocalizations(const Locale('en'));
}
