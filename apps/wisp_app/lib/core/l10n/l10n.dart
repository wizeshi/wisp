// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:wisp/l10n/app_localizations.dart';

import 'app_locale_service.dart';

export 'package:wisp/l10n/app_localizations.dart';
export 'app_locale_service.dart';
export 'formatters.dart';
export 'wisp_locale_info.dart';

/// Convenience accessor for [AppLocalizations] inside widgets.
///
/// Falls back to [AppLocaleService.instance.l10n] when called inside isolated
/// widget tests or overlays without a `MaterialApp` localization scope.
extension WispL10nContext on BuildContext {
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      AppLocaleService.instance.l10n;
}
