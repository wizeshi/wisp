// Copyright © 2026 wizeshi

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/navigation/views/list/desktop/original.dart';
import 'package:wisp/features/navigation/views/list/view.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';

class _FakeAudioHandler extends ChangeNotifier implements WispAudioHandler {
  bool _playing = false;
  GenericSong? _currentTrack;
  PlaybackContext? _context;

  void setPlaying(bool playing, GenericSong? track, PlaybackContext? ctx) {
    _playing = playing;
    _currentTrack = track;
    _context = ctx;
    notifyListeners();
  }

  @override
  RepeatMode get repeatMode => RepeatMode.off;

  @override
  bool get shuffleEnabled => false;

  @override
  bool get isPlaying => _playing;

  @override
  GenericSong? get currentTrack => _currentTrack;

  @override
  PlaybackContext? get playbackContext => _context;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMetadataManager extends ChangeNotifier implements MetadataManager {
  final Set<String> _liked = {};

  @override
  bool isTrackLiked(String trackId, {String? cartridgeId, String? source}) =>
      _liked.contains(trackId);

  @override
  Future<void> ensureLikedTracksLoaded({
    String? cartridgeId,
    String? source,
  }) async {}

  @override
  bool hasLoadedLikedTracksFor({String? cartridgeId, String? source}) => true;

  @override
  Future<void> toggleTrackLike(
    GenericSong track, {
    String? cartridgeId,
    String? source,
  }) async {
    if (!_liked.remove(track.id)) {
      _liked.add(track.id);
    }
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePaletteProvider extends ChangeNotifier
    implements CoverArtPaletteProvider {
  @override
  ColorScheme? cachedPaletteForImageUrl(
    String imageUrl, {
    Brightness brightness = Brightness.dark,
  }) => null;

  @override
  Future<ColorScheme?> paletteForImageUrl(
    String imageUrl, {
    Brightness brightness = Brightness.dark,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    Provider.debugCheckInvalidValueType = null;
  });

  List<GenericSong> buildSongs(int count, {String prefix = 'Track Title'}) {
    final artist = GenericSimpleArtist(
      id: 'artist_1',
      name: 'Artist',
      source: 'spotify',
      thumbnailUrl: '',
    );
    return List.generate(count, (i) {
      return GenericSong(
        id: 'track_$i',
        source: 'spotify',
        title: '$prefix $i',
        durationSecs: 180 + i,
        explicit: i.isEven,
        artists: [artist],
        album: GenericSimpleAlbum(
          id: 'album_$i',
          title: 'Album $i',
          source: 'spotify',
          thumbnailUrl: '',
          label: 'Label',
          artists: [artist],
          releaseDate: DateTime(2024, 1, 1),
        ),
        thumbnailUrl: '',
      );
    });
  }

  testWidgets(
    'DesktopOriginalListView targeted semantics scenarios do not throw',
    (tester) async {
      final semantics = tester.ensureSemantics();

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final audioHandler = _FakeAudioHandler();
      final metadataManager = _FakeMetadataManager();

      var songs = buildSongs(60);
      var showRecommendations = false;
      var recommendedSongs = <GenericSong>[];
      late StateSetter setHostState;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PreferencesProvider>(
              create: (_) => PreferencesProvider(),
            ),
            ChangeNotifierProvider<CoverArtPaletteProvider>(
              create: (_) => _FakePaletteProvider(),
            ),
            ChangeNotifierProvider<WispAudioHandler>.value(value: audioHandler),
            ChangeNotifierProvider<MetadataManager>.value(
              value: metadataManager,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return DesktopOriginalListView(
                    id: 'playlist_1',
                    type: SharedListType.album,
                    title: 'Test Album',
                    subtitle: 'Test User',
                    imageUrl: '',
                    totalTracks: songs.length,
                    totalDurationSecs: 6000,
                    isLiked: false,
                    isLoading: false,
                    viewContext: PlaybackContext(
                      type: PlaybackContextType.album,
                      id: 'playlist_1',
                      name: 'Test Album',
                      source: 'spotify',
                    ),
                    songs: songs,
                    datesAdded: null,
                    sortedIndices: List<int>.generate(
                      songs.length,
                      (i) => i,
                    ),
                    sortMethod: ListSortMethod.position,
                    sortAscending: true,
                    showRecommendations: showRecommendations,
                    recommendedSongs: recommendedSongs,
                    isLoadingRecommendations: false,
                    addingRecommendationTrackIDs: const {},
                    addedRecommendationTrackIDs: const {},
                    onPlayAll: () {},
                    onShuffle: () {},
                    onToggleLoop: () {},
                    onDownloadAll: () {},
                    onToggleLike: () {},
                    onContextMenu: (_, _) {},
                    onPlayTrack: (_) {},
                    onTrackToggleLike: (_) {},
                    onTrackContextMenu: (_, _, _) {},
                    onSort: (_) {},
                    onSearchQueryChanged: (_) {},
                    onAddRecommendedTrack: (_) {},
                    onRefreshRecommendations: () {},
                    scrollController: scrollController,
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      // 1. Hover row 0 until HoverVisible finishes (150ms), move to LikeButton
      // so M3ETooltip opens OverlayPortal, then jump-scroll hovered row off-screen.
      final rows = find.byType(TrackRow);
      expect(rows, findsWidgets);
      await gesture.moveTo(tester.getCenter(rows.at(0)));
      await tester.pump(const Duration(milliseconds: 150));
      final like0 = find.descendant(
        of: rows.at(0),
        matching: find.byType(LikeButton),
      );
      await gesture.moveTo(tester.getCenter(like0));
      await tester.pump(const Duration(milliseconds: 16));
      scrollController.jumpTo(2000);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pumpAndSettle();

      scrollController.jumpTo(0);
      await tester.pumpAndSettle();

      // 2. Hover row 0 LikeButton (opening M3ETooltip) then immediately move
      // to row 1 LikeButton (closing row 0 portal while opening row 1 portal).
      final rowsAfterReset = find.byType(TrackRow);
      await gesture.moveTo(tester.getCenter(rowsAfterReset.at(0)));
      await tester.pump(const Duration(milliseconds: 150));
      final row0Like = find.descendant(
        of: rowsAfterReset.at(0),
        matching: find.byType(LikeButton),
      );
      await gesture.moveTo(tester.getCenter(row0Like));
      await tester.pump(const Duration(milliseconds: 16));

      final row1Like = find.descendant(
        of: rowsAfterReset.at(1),
        matching: find.byType(LikeButton),
      );
      await gesture.moveTo(tester.getCenter(row1Like));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));

      // 3. Send mouse wheel PointerScrollEvents through WispSmoothScroll while hovering.
      final row2Center = tester.getCenter(rowsAfterReset.at(2));
      await gesture.moveTo(row2Center);
      await tester.pump(const Duration(milliseconds: 150));
      for (var i = 0; i < 6; i++) {
        tester.binding.handlePointerEvent(
          PointerScrollEvent(
            position: row2Center,
            scrollDelta: const Offset(0, 140),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();

      scrollController.jumpTo(0);
      await tester.pumpAndSettle();

      // 4. Dynamic state update (showRecommendations + updated songs) while hovering LikeButton.
      final activeRow = find.byType(TrackRow).at(0);
      await gesture.moveTo(tester.getCenter(activeRow));
      await tester.pump(const Duration(milliseconds: 150));
      final activeLike = find.descendant(
        of: activeRow,
        matching: find.byType(LikeButton),
      );
      await gesture.moveTo(tester.getCenter(activeLike));
      await tester.pump(const Duration(milliseconds: 16));

      setHostState(() {
        songs = buildSongs(62, prefix: 'Updated Track');
        showRecommendations = true;
        recommendedSongs = buildSongs(4, prefix: 'Recommended');
      });
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets(
    'DesktopOriginalListView header Play/Pause button is circular and strictly larger than Loop/Shuffle',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final audioHandler = _FakeAudioHandler();
      final metadataManager = _FakeMetadataManager();
      final songs = buildSongs(3);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PreferencesProvider>(
              create: (_) => PreferencesProvider(),
            ),
            ChangeNotifierProvider<CoverArtPaletteProvider>(
              create: (_) => _FakePaletteProvider(),
            ),
            ChangeNotifierProvider<WispAudioHandler>.value(value: audioHandler),
            ChangeNotifierProvider<MetadataManager>.value(
              value: metadataManager,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: DesktopOriginalListView(
                id: 'playlist_1',
                type: SharedListType.album,
                title: 'Test Album',
                subtitle: 'Test User',
                imageUrl: '',
                totalTracks: songs.length,
                totalDurationSecs: 600,
                isLiked: false,
                isLoading: false,
                viewContext: PlaybackContext(
                  type: PlaybackContextType.album,
                  id: 'playlist_1',
                  name: 'Test Album',
                  source: 'spotify',
                ),
                songs: songs,
                datesAdded: null,
                sortedIndices: const [0, 1, 2],
                sortMethod: ListSortMethod.position,
                sortAscending: true,
                showRecommendations: false,
                recommendedSongs: const [],
                isLoadingRecommendations: false,
                addingRecommendationTrackIDs: const {},
                addedRecommendationTrackIDs: const {},
                onPlayAll: () {},
                onShuffle: () {},
                onToggleLoop: () {},
                onDownloadAll: () {},
                onToggleLike: () {},
                onContextMenu: (_, _) {},
                onPlayTrack: (_) {},
                onTrackToggleLike: (_) {},
                onTrackContextMenu: (_, _, _) {},
                onSort: (_) {},
                onSearchQueryChanged: (_) {},
                onAddRecommendedTrack: (_) {},
                onRefreshRecommendations: () {},
                scrollController: scrollController,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final loopButtonFinder = find.ancestor(
        of: find.byIcon(Icons.repeat).first,
        matching: find.byType(M3EIconButton),
      );
      final shuffleButtonFinder = find.ancestor(
        of: find.byIcon(Icons.shuffle).first,
        matching: find.byType(M3EIconButton),
      );
      final playButtonFinder = find.ancestor(
        of: find.byIcon(Icons.play_arrow).first,
        matching: find.byType(M3EIconButton),
      );

      final loopM3e = tester.widget<M3EIconButton>(loopButtonFinder);
      final shuffleM3e = tester.widget<M3EIconButton>(shuffleButtonFinder);
      final playM3e = tester.widget<M3EIconButton>(playButtonFinder);

      expect(loopM3e.shape, M3EIconButtonShapeVariant.round);
      expect(shuffleM3e.shape, M3EIconButtonShapeVariant.round);
      expect(playM3e.shape, M3EIconButtonShapeVariant.round);
      expect(playM3e.size, M3EIconButtonSize.md);

      final loopSize = tester.getSize(loopButtonFinder);
      final shuffleSize = tester.getSize(shuffleButtonFinder);
      final playSize = tester.getSize(playButtonFinder);

      expect(loopSize, const Size(40, 40));
      expect(shuffleSize, const Size(40, 40));
      expect(playSize, const Size(48, 48));
      expect(playSize.width, greaterThan(loopSize.width));
      expect(playSize.width, greaterThan(shuffleSize.width));
    },
  );

  testWidgets(
    'DesktopOriginalListView AnimatedOpacity, Tooltip, and M3EIconButton cycles reproducer',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final audioHandler = _FakeAudioHandler();
        final metadataManager = _FakeMetadataManager();
        final songs = buildSongs(40);
        final viewCtx = PlaybackContext(
          type: PlaybackContextType.album,
          id: 'playlist_1',
          name: 'Test Album',
          source: 'spotify',
        );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>(
                create: (_) => PreferencesProvider(),
              ),
              ChangeNotifierProvider<CoverArtPaletteProvider>(
                create: (_) => _FakePaletteProvider(),
              ),
              ChangeNotifierProvider<WispAudioHandler>.value(
                value: audioHandler,
              ),
              ChangeNotifierProvider<MetadataManager>.value(
                value: metadataManager,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(appStyle: AppStyle.Original),
              home: Scaffold(
                body: DesktopOriginalListView(
                  id: 'playlist_1',
                  type: SharedListType.album,
                  title: 'Test Album',
                  subtitle: 'Test User',
                  imageUrl: '',
                  totalTracks: songs.length,
                  totalDurationSecs: 6000,
                  isLiked: false,
                  isLoading: false,
                  viewContext: viewCtx,
                  songs: songs,
                  datesAdded: null,
                  sortedIndices: List<int>.generate(songs.length, (i) => i),
                  sortMethod: ListSortMethod.position,
                  sortAscending: true,
                  showRecommendations: false,
                  recommendedSongs: const [],
                  isLoadingRecommendations: false,
                  addingRecommendationTrackIDs: const {},
                  addedRecommendationTrackIDs: const {},
                  onPlayAll: () {},
                  onShuffle: () {},
                  onToggleLoop: () {},
                  onDownloadAll: () {},
                  onToggleLike: () {},
                  onContextMenu: (_, _) {},
                  onPlayTrack: (_) {},
                  onTrackToggleLike: (_) {},
                  onTrackContextMenu: (_, _, _) {},
                  onSort: (_) {},
                  onSearchQueryChanged: (_) {},
                  onAddRecommendedTrack: (_) {},
                  onRefreshRecommendations: () {},
                  scrollController: scrollController,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        // 1. Full AnimatedOpacity 0 -> 1 -> 0 -> 1 cycles + Tooltip open (600ms) + press/release
        final row0 = find.byType(TrackRow).at(0);
        await gesture.moveTo(tester.getCenter(row0));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        final like0 = find.descendant(
          of: row0,
          matching: find.byType(LikeButton),
        );
        final like0Center = tester.getCenter(like0);
        await gesture.moveTo(like0Center);
        await tester.pump(const Duration(milliseconds: 600));
        await gesture.down(like0Center);
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 16));

        // Move off row 0 -> 12x 16ms so AnimatedOpacity hits 0.0
        await gesture.moveTo(const Offset(5, 5));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        // Re-hover row 0 -> leading play button -> press/release -> row 1 -> unhover
        final row0Again = find.byType(TrackRow).at(0);
        await gesture.moveTo(tester.getCenter(row0Again));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final playBtn0 = find.descendant(
          of: row0Again,
          matching: find.byIcon(Icons.play_arrow_rounded),
        );
        final playBtn0Center = tester.getCenter(playBtn0.first);
        await gesture.moveTo(playBtn0Center);
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.down(playBtn0Center);
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 16));

        final row1 = find.byType(TrackRow).at(1);
        await gesture.moveTo(tester.getCenter(row1));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.moveTo(const Offset(5, 5));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        // 2. Focus + scroll off-screen while hovered/tooltipped + isLiked toggle
        final row0Step2 = find.byType(TrackRow).at(0);
        await gesture.moveTo(tester.getCenter(row0Step2));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final like0Step2 = find.descendant(
          of: row0Step2,
          matching: find.byType(LikeButton),
        );
        await gesture.moveTo(tester.getCenter(like0Step2));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(like0Step2);
        await tester.pump(const Duration(milliseconds: 16));
        scrollController.jumpTo(2000);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pumpAndSettle();
        scrollController.jumpTo(0);
        await tester.pumpAndSettle();

        // 3. Playing-track toggle during hover (_IndexOrPlayButton PlayingWaveform)
        final row0Step3 = find.byType(TrackRow).at(0);
        await gesture.moveTo(tester.getCenter(row0Step3));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        audioHandler.setPlaying(true, songs[0], viewCtx);
        await tester.pump(const Duration(milliseconds: 16));
        await gesture.moveTo(const Offset(5, 5));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.moveTo(tester.getCenter(find.byType(TrackRow).at(0)));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        audioHandler.setPlaying(false, null, null);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'TrackRow playing toggle + hover in Original does not throw semantics assertions',
    (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final audioHandler = _FakeAudioHandler();
      final metadataManager = _FakeMetadataManager();
      final songs = buildSongs(40);
      final viewCtx = PlaybackContext(
        type: PlaybackContextType.album,
        id: 'playlist_1',
        name: 'Test Album',
        source: 'spotify',
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PreferencesProvider>(
              create: (_) => PreferencesProvider(),
            ),
            ChangeNotifierProvider<CoverArtPaletteProvider>(
              create: (_) => _FakePaletteProvider(),
            ),
            ChangeNotifierProvider<WispAudioHandler>.value(value: audioHandler),
            ChangeNotifierProvider<MetadataManager>.value(
              value: metadataManager,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: DesktopOriginalListView(
                id: 'playlist_1',
                type: SharedListType.album,
                title: 'Test Album',
                subtitle: 'Test User',
                imageUrl: '',
                totalTracks: songs.length,
                totalDurationSecs: 6000,
                isLiked: false,
                isLoading: false,
                viewContext: viewCtx,
                songs: songs,
                datesAdded: null,
                sortedIndices: List<int>.generate(songs.length, (i) => i),
                sortMethod: ListSortMethod.position,
                sortAscending: true,
                showRecommendations: false,
                recommendedSongs: const [],
                isLoadingRecommendations: false,
                addingRecommendationTrackIDs: const {},
                addedRecommendationTrackIDs: const {},
                onPlayAll: () {},
                onShuffle: () {},
                onToggleLoop: () {},
                onDownloadAll: () {},
                onToggleLike: () {},
                onContextMenu: (_, _) {},
                onPlayTrack: (_) {},
                onTrackToggleLike: (_) {},
                onTrackContextMenu: (_, _, _) {},
                onSort: (_) {},
                onSearchQueryChanged: (_) {},
                onAddRecommendedTrack: (_) {},
                onRefreshRecommendations: () {},
                scrollController: scrollController,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      await gesture.moveTo(tester.getCenter(find.byType(TrackRow).at(0)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      audioHandler.setPlaying(true, songs[0], viewCtx);
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveTo(const Offset(5, 5));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.moveTo(tester.getCenter(find.byType(TrackRow).at(0)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      audioHandler.setPlaying(false, null, null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'TrackRow playing toggle + hover in Spotify does not throw semantics assertions',
    (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final audioHandler = _FakeAudioHandler();
      final metadataManager = _FakeMetadataManager();
      final songs = buildSongs(40);
      final viewCtx = PlaybackContext(
        type: PlaybackContextType.album,
        id: 'playlist_1',
        name: 'Test Album',
        source: 'spotify',
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PreferencesProvider>(
              create: (_) => PreferencesProvider(),
            ),
            ChangeNotifierProvider<WispAudioHandler>.value(value: audioHandler),
            ChangeNotifierProvider<MetadataManager>.value(
              value: metadataManager,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Spotify),
            home: Scaffold(
              body: ListView.builder(
                itemCount: songs.length,
                itemBuilder: (context, i) => TrackRow(
                  track: songs[i],
                  style: AppStyle.Spotify,
                  viewContext: viewCtx,
                  index: i,
                  trailing: SizedBox(
                    width: 36,
                    child: Center(
                      child: LikeButton(
                        track: songs[i],
                        hoverOnlyWhenUnliked: true,
                      ),
                    ),
                  ),
                  onTap: () {},
                  onPlayPause: () {},
                  onMoreTap: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      await gesture.moveTo(tester.getCenter(find.byType(TrackRow).at(0)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      audioHandler.setPlaying(true, songs[0], viewCtx);
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveTo(const Offset(5, 5));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.moveTo(tester.getCenter(find.byType(TrackRow).at(0)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      audioHandler.setPlaying(false, null, null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'DesktopOriginalListView hover -> unhover -> re-hover cycle does not throw semantics assertions',
    (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final audioHandler = _FakeAudioHandler();
      final metadataManager = _FakeMetadataManager();
      final songs = buildSongs(40);
      final viewCtx = PlaybackContext(
        type: PlaybackContextType.album,
        id: 'playlist_1',
        name: 'Test Album',
        source: 'spotify',
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PreferencesProvider>(
              create: (_) => PreferencesProvider(),
            ),
            ChangeNotifierProvider<CoverArtPaletteProvider>(
              create: (_) => _FakePaletteProvider(),
            ),
            ChangeNotifierProvider<WispAudioHandler>.value(value: audioHandler),
            ChangeNotifierProvider<MetadataManager>.value(
              value: metadataManager,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: DesktopOriginalListView(
                id: 'playlist_1',
                type: SharedListType.album,
                title: 'Test Album',
                subtitle: 'Test User',
                imageUrl: '',
                totalTracks: songs.length,
                totalDurationSecs: 6000,
                isLiked: false,
                isLoading: false,
                viewContext: viewCtx,
                songs: songs,
                datesAdded: null,
                sortedIndices: List<int>.generate(songs.length, (i) => i),
                sortMethod: ListSortMethod.position,
                sortAscending: true,
                showRecommendations: false,
                recommendedSongs: const [],
                isLoadingRecommendations: false,
                addingRecommendationTrackIDs: const {},
                addedRecommendationTrackIDs: const {},
                onPlayAll: () {},
                onShuffle: () {},
                onToggleLoop: () {},
                onDownloadAll: () {},
                onToggleLike: () {},
                onContextMenu: (_, _) {},
                onPlayTrack: (_) {},
                onTrackToggleLike: (_) {},
                onTrackContextMenu: (_, _, _) {},
                onSort: (_) {},
                onSearchQueryChanged: (_) {},
                onAddRecommendedTrack: (_) {},
                onRefreshRecommendations: () {},
                scrollController: scrollController,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);

      await gesture.moveTo(tester.getCenter(find.byType(TrackRow).at(0)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.moveTo(const Offset(5, 5));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.moveTo(tester.getCenter(find.byType(TrackRow).at(0)));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'DesktopOriginalListView keeps header M3EIconButtons, uses zero M3EIconButtons in TrackRows, and toggles sticky bar on scroll',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final audioHandler = _FakeAudioHandler();
      final metadataManager = _FakeMetadataManager();
      final songs = buildSongs(40);
      final viewCtx = PlaybackContext(
        type: PlaybackContextType.album,
        id: 'playlist_1',
        name: 'Test Album',
        source: 'spotify',
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PreferencesProvider>(
              create: (_) => PreferencesProvider(),
            ),
            ChangeNotifierProvider<CoverArtPaletteProvider>(
              create: (_) => _FakePaletteProvider(),
            ),
            ChangeNotifierProvider<WispAudioHandler>.value(value: audioHandler),
            ChangeNotifierProvider<MetadataManager>.value(
              value: metadataManager,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: DesktopOriginalListView(
                id: 'playlist_1',
                type: SharedListType.album,
                title: 'Test Album',
                subtitle: 'Test User',
                imageUrl: '',
                totalTracks: songs.length,
                totalDurationSecs: 6000,
                isLiked: false,
                isLoading: false,
                viewContext: viewCtx,
                songs: songs,
                datesAdded: null,
                sortedIndices: List<int>.generate(songs.length, (i) => i),
                sortMethod: ListSortMethod.position,
                sortAscending: true,
                showRecommendations: false,
                recommendedSongs: const [],
                isLoadingRecommendations: false,
                addingRecommendationTrackIDs: const {},
                addedRecommendationTrackIDs: const {},
                onPlayAll: () {},
                onShuffle: () {},
                onToggleLoop: () {},
                onDownloadAll: () {},
                onToggleLike: () {},
                onContextMenu: (_, _) {},
                onPlayTrack: (_) {},
                onTrackToggleLike: (_) {},
                onTrackContextMenu: (_, _, _) {},
                onSort: (_) {},
                onSearchQueryChanged: (_) {},
                onAddRecommendedTrack: (_) {},
                onRefreshRecommendations: () {},
                scrollController: scrollController,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Header buttons still use M3EIconButton.
      expect(find.byType(M3EIconButton), findsWidgets);
      // TrackRows themselves contain zero M3EIconButtons.
      expect(
        find.descendant(
          of: find.byType(TrackRow),
          matching: find.byType(M3EIconButton),
        ),
        findsNothing,
      );

      final stickySlideFinder = find.byType(AnimatedSlide);
      expect(
        tester.widget<AnimatedSlide>(stickySlideFinder).offset,
        const Offset(0, -1),
      );

      // Scroll past the 240px threshold to show the sticky bar.
      scrollController.jumpTo(400);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedSlide>(stickySlideFinder).offset,
        Offset.zero,
      );

      // Scroll back above threshold to hide the sticky bar.
      scrollController.jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedSlide>(stickySlideFinder).offset,
        const Offset(0, -1),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
