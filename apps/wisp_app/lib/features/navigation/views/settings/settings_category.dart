// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';

/// Shared category taxonomy for desktop and mobile Settings.
enum SettingsCategory {
  accounts,
  appearance,
  playback,
  connections,
  storage,
  developer,
  about;

  /// Route slug used in `/settings/section/:section` and `?section=`.
  String get slug => name;

  /// Localized display title shown in navigation rails, hubs, and headers.
  String localizedTitle(AppLocalizations l10n) => switch (this) {
    SettingsCategory.accounts => l10n.settingsCatAccounts,
    SettingsCategory.appearance => l10n.settingsCatAppearance,
    SettingsCategory.playback => l10n.settingsCatPlayback,
    SettingsCategory.connections => l10n.settingsCatConnections,
    SettingsCategory.storage => l10n.settingsCatStorage,
    SettingsCategory.developer => l10n.settingsCatDeveloper,
    SettingsCategory.about => l10n.settingsCatAbout,
  };

  /// Display title resolved from the active [AppLocaleService] locale.
  String get title => localizedTitle(AppLocaleService.instance.l10n);

  /// Localized concise description shown under desktop category headers.
  String localizedSubtitle(AppLocalizations l10n) => switch (this) {
    SettingsCategory.accounts => l10n.settingsCatAccountsSub,
    SettingsCategory.appearance => l10n.settingsAppearanceSubtitle,
    SettingsCategory.playback => l10n.settingsCatPlaybackSub,
    SettingsCategory.connections => l10n.settingsCatConnectionsSub,
    SettingsCategory.storage => l10n.settingsCatStorageSub,
    SettingsCategory.developer => l10n.settingsCatDeveloperSub,
    SettingsCategory.about => l10n.settingsCatAboutSub,
  };

  /// Concise description resolved from the active [AppLocaleService] locale.
  String get subtitle => localizedSubtitle(AppLocaleService.instance.l10n);

  /// Icon representing this category in navigation hubs and rails.
  IconData get icon => switch (this) {
    SettingsCategory.accounts => Icons.person_outline_rounded,
    SettingsCategory.appearance => Icons.palette_outlined,
    SettingsCategory.playback => Icons.graphic_eq_rounded,
    SettingsCategory.connections => Icons.devices_rounded,
    SettingsCategory.storage => Icons.storage_rounded,
    SettingsCategory.developer => Icons.code_rounded,
    SettingsCategory.about => Icons.info_outline_rounded,
  };

  /// Maps a route slug or legacy section identifier to a [SettingsCategory].
  ///
  /// Returns `null` when [raw] is null, empty, or unrecognized.
  static SettingsCategory? fromSection(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }

    return switch (normalized) {
      'accounts' => SettingsCategory.accounts,
      'appearance' || 'preferences' => SettingsCategory.appearance,
      'playback' || 'audio' => SettingsCategory.playback,
      'connections' || 'handoff' || 'social' => SettingsCategory.connections,
      'storage' || 'cache' || 'trash' => SettingsCategory.storage,
      'developer' || 'debug' => SettingsCategory.developer,
      'about' || 'credits' => SettingsCategory.about,
      _ => null,
    };
  }
}
