// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';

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

  /// Display title shown in navigation rails, hubs, and headers.
  String get title => switch (this) {
    SettingsCategory.accounts => 'Accounts',
    SettingsCategory.appearance => 'Appearance',
    SettingsCategory.playback => 'Playback',
    SettingsCategory.connections => 'Connections',
    SettingsCategory.storage => 'Storage & Downloads',
    SettingsCategory.developer => 'Developer',
    SettingsCategory.about => 'About',
  };

  /// Concise description shown under desktop category headers.
  String get subtitle => switch (this) {
    SettingsCategory.accounts =>
      'Manage connected services and library permissions',
    SettingsCategory.appearance =>
      'Customize style, theme, scaling, and visual effects',
    SettingsCategory.playback =>
      'Audio quality, playback behavior, and YouTube engines',
    SettingsCategory.connections =>
      'LAN handoff and Discord listening activity',
    SettingsCategory.storage =>
      'Audio cache, downloads, limits, and trashed playlists',
    SettingsCategory.developer =>
      'Debug options and advanced cartridge utilities',
    SettingsCategory.about => 'Version, updates, and project information',
  };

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
