// Copyright © 2026 wizeshi

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/command_palette/command_palette_dialog.dart';
import 'package:wisp/features/command_palette/command_palette_models.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/navigation/router/app_router.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/l10n/app_localizations.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/listening_habits_service.dart';

class _StubPlaybackCoordinator extends Fake implements PlaybackCoordinator {
  @override
  bool get effectiveIsPlaying => false;

  @override
  bool get isHost => false;

  @override
  double get effectivePlaybackSpeed => 1.0;
}

class _StubAudioHandler extends Fake implements WispAudioHandler {
  @override
  GenericSong? get currentTrack => null;

  @override
  bool get shuffleEnabled => false;

  @override
  RepeatMode get repeatMode => RepeatMode.off;

  @override
  double get volume => 1.0;

  @override
  double get userVolume => 1.0;
}

class _StubPreferencesProvider extends Fake implements PreferencesProvider {
  @override
  ThemeMode get themeMode => ThemeMode.dark;

  @override
  bool get debugModeEnabled => false;

  @override
  bool get equalizerEnabled => false;

  @override
  String get equalizerPreset => 'flat';

  @override
  bool get loudnessNormalizationEnabled => false;

  @override
  AppStyle get style => AppStyle.Original;
}

class _StubNavigationState extends Fake implements NavigationState {
  @override
  bool get leftSidebarExpanded => true;

  @override
  bool get rightSidebarVisible => false;
}

class _StubLibraryState extends Fake implements LibraryState {
  @override
  List<GenericPlaylist> get playlists => const [];

  @override
  List<GenericAlbum> get albums => const [];

  @override
  List<GenericSimpleArtist> get artists => const [];

  @override
  List<GenericShow> get shows => const [];
}

class _StubListeningHabitsService extends Fake
    implements ListeningHabitsService {
  @override
  List<TrackListeningRecord> get history => const [];
}

void main() {
  final sampleItems = [
    CommandPaletteItem(
      id: 'cmd.play',
      title: 'Pause Playback',
      category: CommandPaletteCategory.playback,
      icon: Icons.pause,
      keywords: const ['stop', 'resume', 'toggle'],
      onExecute: () {},
    ),
    CommandPaletteItem(
      id: 'cmd.habits',
      title: 'Open Listening Habits',
      category: CommandPaletteCategory.navigation,
      icon: Icons.insights,
      keywords: const ['stats', 'history', 'streaks'],
      onExecute: () {},
    ),
    CommandPaletteItem(
      id: 'lib.artist.1',
      title: 'Radiohead',
      subtitle: 'Artist',
      category: CommandPaletteCategory.library,
      icon: Icons.person,
      isArtist: true,
      onExecute: () {},
    ),
    CommandPaletteItem(
      id: 'lib.playlist.1',
      title: 'Late Night Focus',
      subtitle: 'Playlist',
      category: CommandPaletteCategory.library,
      icon: Icons.queue_music,
      isPlaylist: true,
      onExecute: () {},
    ),
  ];

  group('ParsedCommandQuery', () {
    test('parses >, @, and # prefix modes', () {
      expect(ParsedCommandQuery.parse('>play').mode, CommandPalettePrefixMode.commandsOnly);
      expect(ParsedCommandQuery.parse('>play').term, 'play');
      expect(ParsedCommandQuery.parse('@radio').mode, CommandPalettePrefixMode.artistsOnly);
      expect(ParsedCommandQuery.parse('@radio').term, 'radio');
      expect(ParsedCommandQuery.parse('#focus').mode, CommandPalettePrefixMode.playlistsOnly);
      expect(ParsedCommandQuery.parse('#focus').term, 'focus');
      expect(ParsedCommandQuery.parse('habits').mode, CommandPalettePrefixMode.all);
    });
  });

  group('filterAndRankCommandPaletteItems', () {
    test('filters by prefix mode', () {
      final cmds = filterAndRankCommandPaletteItems(sampleItems, '>');
      expect(cmds.map((e) => e.id), ['cmd.play', 'cmd.habits']);

      final artists = filterAndRankCommandPaletteItems(sampleItems, '@rad');
      expect(artists.map((e) => e.id), ['lib.artist.1']);

      final playlists = filterAndRankCommandPaletteItems(sampleItems, '#lat');
      expect(playlists.map((e) => e.id), ['lib.playlist.1']);
    });

    test('matches keywords and subsequence queries', () {
      final byKeyword = filterAndRankCommandPaletteItems(sampleItems, 'streaks');
      expect(byKeyword.map((e) => e.id), contains('cmd.habits'));

      final bySubseq = filterAndRankCommandPaletteItems(sampleItems, 'lnf');
      expect(bySubseq.map((e) => e.id), ['lib.playlist.1']);
    });

    test('ranks exact/prefix matches above substring matches', () {
      final items = [
        CommandPaletteItem(
          id: 'sub',
          title: 'Open Settings',
          category: CommandPaletteCategory.navigation,
          icon: Icons.settings,
          onExecute: () {},
        ),
        CommandPaletteItem(
          id: 'prefix',
          title: 'Settings: Audio',
          category: CommandPaletteCategory.navigation,
          icon: Icons.tune,
          onExecute: () {},
        ),
      ];
      final ranked = filterAndRankCommandPaletteItems(items, 'settings');
      expect(ranked.first.id, 'prefix');
    });
  });

  group('CommandPaletteDialog Escape guard', () {
    testWidgets('Escape closes palette once without popping the underlying route', (
      tester,
    ) async {
      final prevDebugCheck = Provider.debugCheckInvalidValueType;
      Provider.debugCheckInvalidValueType = null;
      addTearDown(() => Provider.debugCheckInvalidValueType = prevDebugCheck);
      var underlyingPopped = false;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<PlaybackCoordinator>.value(
              value: _StubPlaybackCoordinator(),
            ),
            Provider<WispAudioHandler>.value(value: _StubAudioHandler()),
            Provider<PreferencesProvider>.value(
              value: _StubPreferencesProvider(),
            ),
            Provider<NavigationState>.value(value: _StubNavigationState()),
            Provider<LibraryState>.value(value: _StubLibraryState()),
            Provider<ListeningHabitsService>.value(
              value: _StubListeningHabitsService(),
            ),
          ],
          child: MaterialApp(
            navigatorKey: AppRouter.rootNavigatorKey,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: PopScope(
              onPopInvokedWithResult: (didPop, _) {
                if (didPop) underlyingPopped = true;
              },
              child: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () => CommandPaletteDialog.toggle(context),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(CommandPaletteDialog.isOpen, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      // Repeated synchronous close() calls during the reverse transition must be no-ops.
      CommandPaletteDialog.close();
      CommandPaletteDialog.close();
      await tester.pumpAndSettle();

      expect(CommandPaletteDialog.isOpen, isFalse);
      expect(underlyingPopped, isFalse);
      expect(find.text('Open'), findsOneWidget);
    });
  });
}
