// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:wisp/features/habits/models/habits_analytics.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/search/state/search_state.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/listening_habits_service.dart';

import 'command_palette_models.dart';

/// Builds the instant, zero-latency list of actions, routes, library entities,
/// and recent tracks searchable in the Quick Command Palette.
List<CommandPaletteItem> buildCommandPaletteItems(BuildContext context) {
  final coordinator = context.read<PlaybackCoordinator>();
  final audio = context.read<WispAudioHandler>();
  final prefs = context.read<PreferencesProvider>();
  final nav = context.read<NavigationState>();
  final library = context.read<LibraryState>();
  final habits = context.read<ListeningHabitsService>();
  final mod = isApplePlatform ? '⌘' : 'Ctrl';

  final items = <CommandPaletteItem>[
    // Playback
    CommandPaletteItem(
      id: 'playback.toggle',
      title: coordinator.effectiveIsPlaying ? 'Pause Playback' : 'Play',
      subtitle: audio.currentTrack?.title,
      category: CommandPaletteCategory.playback,
      icon: coordinator.effectiveIsPlaying
          ? Icons.pause_rounded
          : Icons.play_arrow_rounded,
      shortcutLabel: 'Space',
      keywords: const ['play', 'pause', 'resume', 'toggle', 'music'],
      onExecute: () => coordinator.effectiveIsPlaying
          ? coordinator.pause()
          : coordinator.play(),
    ),
    CommandPaletteItem(
      id: 'playback.next',
      title: 'Next Track',
      category: CommandPaletteCategory.playback,
      icon: Icons.skip_next_rounded,
      keywords: const ['skip', 'forward', 'next', 'song'],
      onExecute: coordinator.skipNext,
    ),
    CommandPaletteItem(
      id: 'playback.prev',
      title: 'Previous Track',
      category: CommandPaletteCategory.playback,
      icon: Icons.skip_previous_rounded,
      keywords: const ['back', 'previous', 'prev', 'song'],
      onExecute: coordinator.skipPrevious,
    ),
    CommandPaletteItem(
      id: 'playback.shuffle',
      title: audio.shuffleEnabled ? 'Disable Shuffle' : 'Enable Shuffle',
      category: CommandPaletteCategory.playback,
      icon: Icons.shuffle_rounded,
      keywords: const ['shuffle', 'random'],
      onExecute: coordinator.toggleShuffle,
    ),
    CommandPaletteItem(
      id: 'playback.repeat',
      title: 'Cycle Repeat Mode',
      subtitle: 'Current: ${audio.repeatMode.name}',
      category: CommandPaletteCategory.playback,
      icon: Icons.repeat_rounded,
      keywords: const ['repeat', 'loop', 'one', 'all'],
      onExecute: coordinator.toggleRepeat,
    ),
    CommandPaletteItem(
      id: 'playback.mute',
      title: audio.userVolume <= 0.001 ? 'Unmute Audio' : 'Mute Audio',
      category: CommandPaletteCategory.playback,
      icon: audio.userVolume <= 0.001
          ? Icons.volume_up_rounded
          : Icons.volume_off_rounded,
      keywords: const ['mute', 'unmute', 'volume', 'sound'],
      onExecute: audio.toggleMute,
    ),
    for (final speed in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
      CommandPaletteItem(
        id: 'playback.speed.$speed',
        title: 'Playback Speed: ${speed == speed.roundToDouble() ? speed.toInt() : speed}x',
        subtitle: (coordinator.effectivePlaybackSpeed - speed).abs() < 0.02
            ? 'Active'
            : 'Syncs with Handoff',
        category: CommandPaletteCategory.playback,
        icon: Icons.speed_rounded,
        keywords: ['speed', 'rate', 'tempo', '${speed}x'],
        onExecute: () {
          unawaited(coordinator.setPlaybackSpeed(speed));
          if (!coordinator.isHost) {
            unawaited(prefs.setPlaybackSpeed(speed));
          }
        },
      ),
    CommandPaletteItem(
      id: 'playback.eq',
      title: prefs.equalizerEnabled ? 'Disable Equalizer' : 'Enable Equalizer',
      subtitle: 'Preset: ${prefs.equalizerPreset}',
      category: CommandPaletteCategory.playback,
      icon: Icons.equalizer_rounded,
      keywords: const ['eq', 'equalizer', 'bass', 'treble', 'audio'],
      onExecute: () async {
        final next = !prefs.equalizerEnabled;
        await prefs.setEqualizerEnabled(next);
        await audio.setEqualizerEnabled(next);
      },
    ),
    CommandPaletteItem(
      id: 'playback.loudness',
      title: prefs.loudnessNormalizationEnabled
          ? 'Disable Loudness Normalization'
          : 'Enable Loudness Normalization',
      category: CommandPaletteCategory.playback,
      icon: Icons.graphic_eq_rounded,
      keywords: const ['loudness', 'normalize', 'normalization', 'volume'],
      onExecute: () async {
        final next = !prefs.loudnessNormalizationEnabled;
        await prefs.setLoudnessNormalizationEnabled(next);
        await audio.setLoudnessNormalizationEnabled(next);
      },
    ),
    CommandPaletteItem(
      id: 'playback.clear_queue',
      title: 'Clear Queue',
      category: CommandPaletteCategory.playback,
      icon: Icons.clear_all_rounded,
      keywords: const ['queue', 'clear', 'empty'],
      onExecute: coordinator.clearQueue,
    ),

    // Navigation
    CommandPaletteItem(
      id: 'nav.home',
      title: 'Go to Home',
      category: CommandPaletteCategory.navigation,
      icon: Icons.home_rounded,
      keywords: const ['home', 'feed'],
      onExecute: AppNavigation.instance.goHome,
    ),
    CommandPaletteItem(
      id: 'nav.search',
      title: 'Go to Search',
      category: CommandPaletteCategory.navigation,
      icon: Icons.search_rounded,
      keywords: const ['search', 'find'],
      onExecute: () => AppNavigation.instance.goSearch(),
    ),
    CommandPaletteItem(
      id: 'nav.library',
      title: 'Go to Library',
      category: CommandPaletteCategory.navigation,
      icon: Icons.library_music_rounded,
      keywords: const ['library', 'playlists', 'albums'],
      onExecute: () => AppNavigation.instance.goLibrary(),
    ),
    CommandPaletteItem(
      id: 'nav.habits',
      title: 'Open Listening Habits',
      category: CommandPaletteCategory.navigation,
      icon: Icons.insights_rounded,
      keywords: const ['habits', 'stats', 'history', 'streaks', 'analytics'],
      onExecute: () => AppNavigation.instance.openHabits(context),
    ),
    CommandPaletteItem(
      id: 'nav.dj',
      title: 'Open DJ Mode',
      category: CommandPaletteCategory.navigation,
      icon: Icons.headphones_rounded,
      keywords: const ['dj', 'radio', 'mix', 'auto'],
      onExecute: () => AppNavigation.instance.navigateToDJView(context),
    ),
    CommandPaletteItem(
      id: 'nav.lyrics',
      title: 'Open Lyrics',
      category: CommandPaletteCategory.navigation,
      icon: Icons.lyrics_rounded,
      keywords: const ['lyrics', 'sing', 'words'],
      onExecute: () => AppNavigation.instance.openLyrics(),
    ),
    CommandPaletteItem(
      id: 'nav.queue',
      title: 'Open Queue',
      category: CommandPaletteCategory.navigation,
      icon: Icons.queue_music_rounded,
      keywords: const ['queue', 'up next'],
      onExecute: () => AppNavigation.instance.openQueue(context),
    ),
    CommandPaletteItem(
      id: 'nav.settings',
      title: 'Open Settings',
      category: CommandPaletteCategory.navigation,
      icon: Icons.settings_rounded,
      keywords: const ['settings', 'preferences', 'options'],
      onExecute: () => AppNavigation.instance.openSettings(),
    ),
    for (final section in const [
      ('accounts', 'Accounts'),
      ('appearance', 'Appearance'),
      ('playback', 'Playback'),
      ('connections', 'Connections'),
      ('storage', 'Storage'),
      ('about', 'About'),
    ])
      CommandPaletteItem(
        id: 'nav.settings.${section.$1}',
        title: 'Settings: ${section.$2}',
        category: CommandPaletteCategory.navigation,
        icon: Icons.tune_rounded,
        keywords: ['settings', section.$1, section.$2.toLowerCase()],
        onExecute: () => AppNavigation.instance.openSettings(section: section.$1),
      ),
    CommandPaletteItem(
      id: 'nav.marketplace',
      title: 'Open Marketplace',
      category: CommandPaletteCategory.navigation,
      icon: Icons.storefront_rounded,
      keywords: const ['marketplace', 'cartridges', 'plugins'],
      onExecute: () => AppNavigation.instance.openMarketplace(),
    ),
    CommandPaletteItem(
      id: 'nav.downloads',
      title: 'Open Downloads',
      category: CommandPaletteCategory.navigation,
      icon: Icons.download_rounded,
      keywords: const ['downloads', 'offline', 'cache'],
      onExecute: () => AppNavigation.instance.openDownloads(),
    ),
    if (prefs.debugModeEnabled)
      CommandPaletteItem(
        id: 'nav.debug',
        title: 'Open Debug Screen',
        category: CommandPaletteCategory.navigation,
        icon: Icons.bug_report_outlined,
        keywords: const ['debug', 'diagnostics', 'inspector'],
        onExecute: () => AppNavigation.instance.openDebug(context),
      ),

    // Window & UI
    CommandPaletteItem(
      id: 'ui.left_sidebar',
      title: nav.leftSidebarExpanded
          ? 'Collapse Left Library'
          : 'Expand Left Library',
      category: CommandPaletteCategory.window,
      icon: Icons.view_sidebar_outlined,
      keywords: const ['sidebar', 'library', 'expand', 'collapse'],
      onExecute: nav.toggleLeftSidebarExpanded,
    ),
    CommandPaletteItem(
      id: 'ui.right_sidebar',
      title: nav.rightSidebarVisible
          ? 'Hide Right Sidebar'
          : 'Show Right Sidebar',
      category: CommandPaletteCategory.window,
      icon: Icons.space_dashboard_outlined,
      keywords: const ['sidebar', 'panel', 'right'],
      onExecute: nav.toggleRightSidebar,
    ),
    CommandPaletteItem(
      id: 'ui.connect',
      title: 'Show Connect / Handoff',
      category: CommandPaletteCategory.window,
      icon: Icons.cast_connected_rounded,
      keywords: const ['connect', 'handoff', 'devices', 'cast'],
      onExecute: nav.showConnectSidebar,
    ),
    CommandPaletteItem(
      id: 'ui.full_player',
      title: 'Open Fullscreen Player',
      category: CommandPaletteCategory.window,
      icon: Icons.fullscreen_rounded,
      keywords: const ['fullscreen', 'player', 'immersive'],
      onExecute: () => AppNavigation.instance.openFullPlayer(),
    ),
    for (final style in AppStyle.values)
      CommandPaletteItem(
        id: 'ui.style.${style.name}',
        title: 'Switch Style to $style',
        subtitle: prefs.style == style ? 'Active' : null,
        category: CommandPaletteCategory.window,
        icon: Icons.palette_outlined,
        keywords: ['theme', 'style', style.toString().toLowerCase()],
        onExecute: () => prefs.setStyle(style),
      ),
    CommandPaletteItem(
      id: 'ui.zoom.in',
      title: 'Zoom In',
      category: CommandPaletteCategory.window,
      icon: Icons.zoom_in_rounded,
      shortcutLabel: '$mod++',
      keywords: const ['zoom', 'scale', 'bigger'],
      onExecute: () => prefs.stepUiScalePercent(1),
    ),
    CommandPaletteItem(
      id: 'ui.zoom.out',
      title: 'Zoom Out',
      category: CommandPaletteCategory.window,
      icon: Icons.zoom_out_rounded,
      shortcutLabel: '$mod+-',
      keywords: const ['zoom', 'scale', 'smaller'],
      onExecute: () => prefs.stepUiScalePercent(-1),
    ),
    CommandPaletteItem(
      id: 'ui.zoom.reset',
      title: 'Reset Zoom',
      category: CommandPaletteCategory.window,
      icon: Icons.restart_alt_rounded,
      shortcutLabel: '$mod+0',
      keywords: const ['zoom', 'reset', 'scale'],
      onExecute: () => prefs.setUiScalePercent(kDefaultUiScalePercent),
    ),
  ];

  // Library items (in-memory, instant)
  for (final playlist in library.playlists) {
    items.add(
      CommandPaletteItem(
        id: 'lib.playlist.${playlist.id}',
        title: playlist.title,
        subtitle: 'Playlist',
        category: CommandPaletteCategory.library,
        icon: Icons.queue_music_rounded,
        keywords: [playlist.author.displayName, playlist.source],
        isPlaylist: true,
        onExecute: () => AppNavigation.instance.openLibraryItem(context, playlist),
      ),
    );
  }
  for (final album in library.albums) {
    items.add(
      CommandPaletteItem(
        id: 'lib.album.${album.id}',
        title: album.title,
        subtitle: 'Album · ${album.artists.map((a) => a.name).join(', ')}',
        category: CommandPaletteCategory.library,
        icon: Icons.album_rounded,
        keywords: [album.artists.map((a) => a.name).join(' '), album.source],
        onExecute: () => AppNavigation.instance.openLibraryItem(context, album),
      ),
    );
  }
  for (final artist in library.artists) {
    items.add(
      CommandPaletteItem(
        id: 'lib.artist.${artist.id}',
        title: artist.name,
        subtitle: 'Artist',
        category: CommandPaletteCategory.library,
        icon: Icons.person_rounded,
        keywords: [artist.source],
        isArtist: true,
        onExecute: () => AppNavigation.instance.openLibraryItem(context, artist),
      ),
    );
  }

  // Deduplicated recent tracks (preferring non-ingested records)
  final seenTrackIds = <String>{};
  var recentAdded = 0;
  for (final rec in habits.history.reversed) {
    if (rec.isIngested || rec.trackId.isEmpty) continue;
    if (!seenTrackIds.add(rec.trackId)) continue;
    final song = HabitsAnalytics.songFromRecord(rec);
    items.add(
      CommandPaletteItem(
        id: 'recent.${rec.trackId}',
        title: rec.title,
        subtitle: rec.artistNames.isNotEmpty
            ? rec.artistNames.join(', ')
            : 'Recent Track',
        category: CommandPaletteCategory.recentTracks,
        icon: Icons.history_rounded,
        keywords: [...rec.artistNames, rec.albumName ?? ''],
        onExecute: () => coordinator.setQueue([song], startIndex: 0, play: true),
      ),
    );
    recentAdded++;
    if (recentAdded >= 25) break;
  }

  return items;
}

CommandPaletteItem buildSearchFallbackItem(
  BuildContext context,
  String query,
) {
  return CommandPaletteItem(
    id: 'search.fallback',
    title: 'Search for "$query"',
    subtitle: 'Run full catalog search',
    category: CommandPaletteCategory.search,
    icon: Icons.search_rounded,
    onExecute: () {
      final searchState = context.read<SearchState>();
      searchState.controller.text = query;
      searchState.controller.selection = TextSelection.collapsed(
        offset: query.length,
      );
      searchState.submit();
      AppNavigation.instance.goSearch(query: query);
    },
  );
}
