// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp_audio_output_info/models/types.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/audio/models/audio_quality_info.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/navigation/views/list/desktop/apple_music.dart';
import 'package:wisp/features/navigation/views/list/desktop/spotify.dart';
import 'package:wisp/features/navigation/views/list/mobile/apple_music.dart';
import 'package:wisp/features/navigation/views/list/view.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/widgets/full_player/components/canvas_video.dart';
import 'package:wisp/features/playback/widgets/full_player/components/rotating_blurred_cover_background.dart';
import 'package:wisp/features/playback/widgets/full_player/styles/mobile/apple_music_full_player.dart';
import 'package:wisp/features/playback/widgets/full_player/styles/mobile/original_full_player.dart';
import 'package:wisp/features/playback/widgets/full_player/styles/mobile/spotify_full_player.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';

class _FakeAudioHandler extends Fake implements WispAudioHandler {
  final List<GenericSong> _queue;

  _FakeQueueAudioHandlerState? _unused;

  _FakeAudioHandler(this._queue);

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void dispose() {}

  @override
  PlaybackContext? get playbackContext => null;

  @override
  List<GenericSong> get queueTracks => _queue;

  @override
  int get currentIndex => _queue.isEmpty ? -1 : 0;

  @override
  GenericSong? get currentTrack => _queue.isEmpty ? null : _queue.first;

  @override
  bool get isPlaying => false;

  @override
  bool get isLoading => false;

  @override
  bool get isBuffering => false;

  @override
  bool get isTrackTransitioning => false;

  @override
  bool get isDJMode => false;

  @override
  bool get shuffleEnabled => false;

  @override
  RepeatMode get repeatMode => RepeatMode.off;

  @override
  double get volume => 1.0;

  @override
  Duration get duration => const Duration(minutes: 3);

  @override
  Duration get position => Duration.zero;

  @override
  Duration get throttledPosition => Duration.zero;

  @override
  Duration get interpolatedPosition => Duration.zero;

  @override
  Duration get bufferedPosition => Duration.zero;

  @override
  ActiveTrackQualityInfo? get activeTrackQuality => null;

  @override
  bool isTrackCached(String trackId) => false;

  @override
  bool get isOnline => true;

  @override
  double get userVolume => 1.0;

  @override
  int get trackChangeToken => 0;

  // Keeps analyzer happy when referenced in tests.
  // ignore: unused_element
  _FakeQueueAudioHandlerState? get unused => _unused;
}

class _FakeQueueAudioHandlerState {}

class _FakeMetadataManager extends Fake implements MetadataManager {
  final bool canvasSupported;
  final String? canvasUrl;

  _FakeMetadataManager({this.canvasSupported = false, this.canvasUrl});

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void dispose() {}

  @override
  bool isTrackLiked(String trackId, {String? cartridgeId, String? source}) =>
      false;

  @override
  Future<void> ensureLikedTracksLoaded({
    String? cartridgeId,
    String? source,
  }) async {}

  @override
  bool hasLoadedLikedTracksFor({String? cartridgeId, String? source}) => true;

  @override
  bool hasCapability(
    MetadataCapability capability, {
    String? cartridgeId,
    String? source,
  }) => capability == MetadataCapability.canvas && canvasSupported;

  @override
  Future<String?> getCanvasUrl(
    String trackId, {
    String? cartridgeId,
    String? source,
  }) async => canvasUrl;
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

class _FakeLyricsCartridge extends Fake implements LyricsCartridge {
  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  LyricsFetchState getState(GenericSong track, LyricsSyncMode mode) =>
      const LyricsFetchState.idle();

  @override
  Future<void> ensureLyrics(GenericSong track, LyricsSyncMode mode) async {}

  @override
  Future<void> ensureDelayLoaded(String trackId) async {}

  @override
  double getDelaySecondsCached(String trackId) => 0.0;

  @override
  Future<double> getDelaySeconds(String trackId) async => 0.0;

  @override
  void dispose() {}
}

class _FakeConnectSessionProvider extends Fake
    implements ConnectSessionProvider {
  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void dispose() {}

  @override
  ConnectPhase get phase => ConnectPhase.idle;

  @override
  bool get isLinked => false;

  @override
  bool get isHost => false;

  @override
  bool get isTarget => false;

  @override
  List<ConnectDevice> get discoveredDevices => const [];

  @override
  String? get linkedDeviceId => null;

  @override
  String? get linkedPeerName => null;

  @override
  ConnectionKind get activeConnectionKind => ConnectionKind.none;

  @override
  HandoffDeviceType? get linkedDeviceType => null;

  @override
  AudioOutputDevice? get activeAudioOutputDevice => null;
}

GenericSong _buildTrack(int i) {
  final artist = GenericSimpleArtist(
    id: 'artist_$i',
    source: 'spotify',
    name: 'Artist $i',
    thumbnailUrl: '',
  );
  return GenericSong(
    id: 'track_$i',
    source: 'spotify',
    title: 'Track $i',
    artists: [artist],
    album: GenericSimpleAlbum(
      id: 'album_$i',
      source: 'spotify',
      title: 'Album $i',
      thumbnailUrl: '',
      label: 'Label',
      artists: [artist],
      releaseDate: DateTime(2024, 1, 1),
    ),
    thumbnailUrl: '',
    explicit: false,
    durationSecs: 180,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Provider.debugCheckInvalidValueType = null;
  });

  group('TrackRow sizing in list views', () {
    testWidgets(
      'DesktopSpotifyListView renders TrackRow artwork at exact 48x48',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final songs = List.generate(3, _buildTrack);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>(
                create: (_) => PreferencesProvider(),
              ),
              ChangeNotifierProvider<CoverArtPaletteProvider>(
                create: (_) => _FakePaletteProvider(),
              ),
              ChangeNotifierProvider<WispAudioHandler>(
                create: (_) => _FakeAudioHandler(songs),
              ),
              ChangeNotifierProvider<MetadataManager>(
                create: (_) => _FakeMetadataManager(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(appStyle: AppStyle.Spotify),
              home: Scaffold(
                body: DesktopSpotifyListView(
                  id: 'album_1',
                  type: SharedListType.album,
                  title: 'Test Album',
                  imageUrl: '',
                  totalTracks: songs.length,
                  totalDurationSecs: 540,
                  isLiked: false,
                  isLoading: false,
                  viewContext: PlaybackContext(
                    type: PlaybackContextType.album,
                    id: 'album_1',
                    name: 'Test Album',
                    source: 'spotify',
                  ),
                  songs: songs,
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

        await tester.pump();
        final thumbs = find.descendant(
          of: find.byType(TrackRow),
          matching: find.byType(ArtworkThumbnail),
        );
        expect(thumbs, findsWidgets);
        for (var i = 0; i < thumbs.evaluate().length; i++) {
          expect(tester.getSize(thumbs.at(i)), const Size(48, 48));
        }
      },
    );

    testWidgets(
      'DesktopAppleMusicListView renders TrackRow artwork at exact 48x48',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final songs = List.generate(3, _buildTrack);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>(
                create: (_) => PreferencesProvider(),
              ),
              ChangeNotifierProvider<CoverArtPaletteProvider>(
                create: (_) => _FakePaletteProvider(),
              ),
              ChangeNotifierProvider<WispAudioHandler>(
                create: (_) => _FakeAudioHandler(songs),
              ),
              ChangeNotifierProvider<MetadataManager>(
                create: (_) => _FakeMetadataManager(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
              home: Scaffold(
                body: DesktopAppleMusicListView(
                  id: 'playlist_1',
                  type: SharedListType.playlist,
                  title: 'Test Playlist',
                  imageUrl: '',
                  totalTracks: songs.length,
                  totalDurationSecs: 540,
                  isLiked: false,
                  isLoading: false,
                  viewContext: PlaybackContext(
                    type: PlaybackContextType.playlist,
                    id: 'playlist_1',
                    name: 'Test Playlist',
                    source: 'spotify',
                  ),
                  songs: songs,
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

        await tester.pump();
        final thumbs = find.descendant(
          of: find.byType(TrackRow),
          matching: find.byType(ArtworkThumbnail),
        );
        expect(thumbs, findsWidgets);
        for (var i = 0; i < thumbs.evaluate().length; i++) {
          expect(tester.getSize(thumbs.at(i)), const Size(48, 48));
        }
      },
    );

    testWidgets(
      'MobileAppleMusicListView renders TrackRow artwork at exact 48x48',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 932));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final songs = List.generate(3, _buildTrack);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>(
                create: (_) => PreferencesProvider(),
              ),
              ChangeNotifierProvider<CoverArtPaletteProvider>(
                create: (_) => _FakePaletteProvider(),
              ),
              ChangeNotifierProvider<WispAudioHandler>(
                create: (_) => _FakeAudioHandler(songs),
              ),
              ChangeNotifierProvider<MetadataManager>(
                create: (_) => _FakeMetadataManager(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
              home: Scaffold(
                body: MobileAppleMusicListView(
                  id: 'playlist_1',
                  type: SharedListType.playlist,
                  title: 'Test Playlist',
                  imageUrl: '',
                  totalTracks: songs.length,
                  totalDurationSecs: 540,
                  isLiked: false,
                  isLoading: false,
                  viewContext: PlaybackContext(
                    type: PlaybackContextType.playlist,
                    id: 'playlist_1',
                    name: 'Test Playlist',
                    source: 'spotify',
                  ),
                  songs: songs,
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

        await tester.pump();
        scrollController.jumpTo(350);
        await tester.pump();
        final thumbs = find.descendant(
          of: find.byType(TrackRow),
          matching: find.byType(ArtworkThumbnail),
        );
        expect(thumbs, findsWidgets);
        for (var i = 0; i < thumbs.evaluate().length; i++) {
          expect(tester.getSize(thumbs.at(i)), const Size(48, 48));
        }
      },
    );
  });

  group('Mobile full players respect animatedCanvasEnabled toggle', () {
    Widget buildHarness({
      required PreferencesProvider prefs,
      required WispAudioHandler audioHandler,
      required PlaybackCoordinator coordinator,
      required Widget child,
      AppStyle style = AppStyle.AppleMusic,
    }) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
          ChangeNotifierProvider<WispAudioHandler>.value(value: audioHandler),
          ChangeNotifierProvider<PlaybackCoordinator>.value(value: coordinator),
          ChangeNotifierProvider<MetadataManager>(
            create: (_) => _FakeMetadataManager(
              canvasSupported: true,
              canvasUrl: 'https://example.com/canvas.mp4',
            ),
          ),
          ChangeNotifierProvider<LyricsCartridge>(
            create: (_) => _FakeLyricsCartridge(),
          ),
          ChangeNotifierProvider<ConnectSessionProvider>(
            create: (_) => _FakeConnectSessionProvider(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(appStyle: style),
          home: Scaffold(body: child),
        ),
      );
    }

    testWidgets(
      'AppleMusicFullScreenPlayer toggles CanvasVideo immediately when animatedCanvasEnabled changes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 932));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final prefs = PreferencesProvider();
        await prefs.setAnimatedCanvasEnabled(true);
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final coordinator = PlaybackCoordinator();
        addTearDown(coordinator.dispose);
        final audioHandler = _FakeAudioHandler([_buildTrack(0)]);

        await tester.pumpWidget(
          buildHarness(
            prefs: prefs,
            audioHandler: audioHandler,
            coordinator: coordinator,
            style: AppStyle.AppleMusic,
            child: AppleMusicFullScreenPlayer(
              scrollController: scrollController,
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CanvasVideo), findsOneWidget);

        await prefs.setAnimatedCanvasEnabled(false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CanvasVideo), findsNothing);
        expect(find.byType(RotatingBlurredCoverBackground), findsOneWidget);

        await prefs.setAnimatedCanvasEnabled(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CanvasVideo), findsOneWidget);
      },
    );

    testWidgets(
      'OriginalMobileFullScreenPlayer toggles CanvasVideo immediately when animatedCanvasEnabled changes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 932));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final prefs = PreferencesProvider();
        await prefs.setAnimatedCanvasEnabled(true);
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final coordinator = PlaybackCoordinator();
        addTearDown(coordinator.dispose);
        final audioHandler = _FakeAudioHandler([_buildTrack(0)]);

        await tester.pumpWidget(
          buildHarness(
            prefs: prefs,
            audioHandler: audioHandler,
            coordinator: coordinator,
            style: AppStyle.Original,
            child: OriginalMobileFullScreenPlayer(
              scrollController: scrollController,
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CanvasVideo), findsOneWidget);

        await prefs.setAnimatedCanvasEnabled(false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CanvasVideo), findsNothing);
        expect(find.byType(RotatingBlurredCoverBackground), findsOneWidget);

        await prefs.setAnimatedCanvasEnabled(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CanvasVideo), findsOneWidget);
      },
    );

    testWidgets(
      'SpotifyMobileFullScreenPlayer toggles CanvasVideo immediately when animatedCanvasEnabled changes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 932));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final prefs = PreferencesProvider();
        await prefs.setAnimatedCanvasEnabled(true);
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final coordinator = PlaybackCoordinator();
        addTearDown(coordinator.dispose);
        final audioHandler = _FakeAudioHandler([_buildTrack(0)]);

        await tester.pumpWidget(
          buildHarness(
            prefs: prefs,
            audioHandler: audioHandler,
            coordinator: coordinator,
            style: AppStyle.Spotify,
            child: SpotifyMobileFullScreenPlayer(
              scrollController: scrollController,
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CanvasVideo), findsOneWidget);

        await prefs.setAnimatedCanvasEnabled(false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CanvasVideo), findsNothing);

        await prefs.setAnimatedCanvasEnabled(true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(CanvasVideo), findsOneWidget);
      },
    );
  });
}
