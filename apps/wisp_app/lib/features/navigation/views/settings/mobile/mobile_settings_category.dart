// Copyright © 2026 wizeshi

/// Categories for the mobile Settings hierarchy.
enum MobileSettingsCategory {
  accounts,
  appearance,
  playback,
  connections,
  storage,
  developer,
  about;

  /// Route slug used in `/settings/section/:section`.
  String get slug => name;

  /// Display title shown in the category hub and subpage app bar.
  String get title => switch (this) {
    MobileSettingsCategory.accounts => 'Accounts',
    MobileSettingsCategory.appearance => 'Appearance',
    MobileSettingsCategory.playback => 'Playback',
    MobileSettingsCategory.connections => 'Connections',
    MobileSettingsCategory.storage => 'Storage & Downloads',
    MobileSettingsCategory.developer => 'Developer',
    MobileSettingsCategory.about => 'About',
  };

  /// Maps a route slug or legacy section identifier to a [MobileSettingsCategory].
  ///
  /// Returns `null` when [raw] is null, empty, or unrecognized.
  static MobileSettingsCategory? fromSection(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }

    return switch (normalized) {
      'accounts' => MobileSettingsCategory.accounts,
      'appearance' || 'preferences' => MobileSettingsCategory.appearance,
      'playback' || 'audio' => MobileSettingsCategory.playback,
      'connections' || 'handoff' || 'social' =>
        MobileSettingsCategory.connections,
      'storage' || 'cache' || 'trash' => MobileSettingsCategory.storage,
      'developer' || 'debug' => MobileSettingsCategory.developer,
      'about' || 'credits' => MobileSettingsCategory.about,
      _ => null,
    };
  }
}
