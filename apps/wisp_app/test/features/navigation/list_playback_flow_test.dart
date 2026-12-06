// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/data/models/local_playlist.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/navigation/views/list/view.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';

class _SetQueueCall {
  final List<GenericSong> tracks;
  final int startIndex;
  final bool play;
  final PlaybackContext? playbackContext;
  final bool shuffleEnabled;
  final List<GenericSong>? originalQueue;
  final RepeatMode? repeatMode;

  const _SetQueueCall({
    required this.tracks,
    required this.startIndex,
    required this.play,
    required this.playbackContext,
    required this.shuffleEnabled,
    required this.originalQueue,
    required this.repeatMode,
  });
}

class _FakeAudioHandler extends ChangeNotifier implements WispAudioHandler {
  bool _isPlaying;
  final bool _isLoading;
  final bool _isBuffering;
  GenericSong? _currentTrack;
  PlaybackContext? _playbackContext;
  List<GenericSong> _queue;
  int _currentIndex;
  bool _shuffleEnabled;
  RepeatMode _repeatMode;

  _FakeAudioHandler({
    bool isPlaying = false,
    bool isLoading = false,
    bool isBuffering = false,
    GenericSong? currentTrack,
    PlaybackContext? playbackContext,
    List<GenericSong> queue = const [],
    int currentIndex = 0,
    bool shuffleEnabled = false,
    RepeatMode repeatMode = RepeatMode.off,
  }) : _isPlaying = isPlaying,
       _isLoading = isLoading,
       _isBuffering = isBuffering,
       _currentTrack = currentTrack,
       _playbackContext = playbackContext,
       _queue = queue,
       _currentIndex = currentIndex,
       _shuffleEnabled = shuffleEnabled,
       _repeatMode = repeatMode;

  @override
  bool get isPlaying => _isPlaying;

  @override
  bool get isLoading => _isLoading;

  @override
  bool get isBuffering => _isBuffering;

  @override
  GenericSong? get currentTrack => _currentTrack;

  @override
  PlaybackContext? get playbackContext => _playbackContext;

  @override
  List<GenericSong> get queueTracks => _queue;

  @override
  int get currentIndex => _currentIndex;

  @override
  bool get shuffleEnabled => _shuffleEnabled;

  @override
  RepeatMode get repeatMode => _repeatMode;

  @override
  bool get isDJMode => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingPlaybackCoordinator extends ChangeNotifier
    implements PlaybackCoordinator {
  final _FakeAudioHandler audio;

  int playCalls = 0;
  int pauseCalls = 0;
  int toggleShuffleCalls = 0;
  int toggleRepeatCalls = 0;
  final List<Duration> seekCalls = [];
  final List<int> playQueueIndexCalls = [];
  final List<_SetQueueCall> setQueueCalls = [];

  _RecordingPlaybackCoordinator(this.audio);

  @override
  Future<void> play() async {
    playCalls++;
    audio._isPlaying = true;
    audio.notifyListeners();
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    audio._isPlaying = false;
    audio.notifyListeners();
  }

  @override
  Future<void> seek(Duration position) async {
    seekCalls.add(position);
  }

  @override
  Future<void> toggleShuffle() async {
    toggleShuffleCalls++;
    audio._shuffleEnabled = !audio._shuffleEnabled;
    audio.notifyListeners();
  }

  @override
  Future<void> toggleRepeat() async {
    toggleRepeatCalls++;
    audio._repeatMode =
        RepeatMode.values[(audio._repeatMode.index + 1) %
            RepeatMode.values.length];
    audio.notifyListeners();
  }

  @override
  Future<void> playQueueIndex(int index) async {
    playQueueIndexCalls.add(index);
    audio._currentIndex = index;
    audio._currentTrack = audio._queue[index];
    audio._isPlaying = true;
    audio.notifyListeners();
  }

  @override
  Future<void> setQueue(
    List<GenericSong> tracks, {
    int startIndex = 0,
    bool play = true,
    PlaybackContext? playbackContext,
    bool shuffleEnabled = false,
    List<GenericSong>? originalQueue,
    RepeatMode? repeatMode,
  }) async {
    setQueueCalls.add(
      _SetQueueCall(
        tracks: tracks,
        startIndex: startIndex,
        play: play,
        playbackContext: playbackContext,
        shuffleEnabled: shuffleEnabled,
        originalQueue: originalQueue,
        repeatMode: repeatMode,
      ),
    );
    audio._queue = tracks;
    audio._currentIndex = startIndex;
    audio._currentTrack = tracks.isNotEmpty ? tracks[startIndex] : null;
    audio._playbackContext = playbackContext;
    audio._shuffleEnabled = shuffleEnabled;
    if (repeatMode != null) {
      audio._repeatMode = repeatMode;
    }
    audio._isPlaying = play;
    audio.notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMetadataManager extends ChangeNotifier implements MetadataManager {
  @override
  bool get hasEnabledCartridges => true;

  @override
  bool isTrackLiked(String trackId, {String? cartridgeId, String? source}) =>
      false;

  @override
  bool hasLoadedLikedTracksFor({String? cartridgeId, String? source}) => true;

  @override
  Future<void> ensureLikedTracksLoaded({
    String? cartridgeId,
    String? source,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLocalPlaylistState extends ChangeNotifier
    implements LocalPlaylistState {
  final GenericPlaylist playlist;

  _FakeLocalPlaylistState(this.playlist);

  @override
  bool isLocalPlaylistId(String id) => id == playlist.id;

  @override
  GenericPlaylist? getGenericPlaylist(String id) =>
      id == playlist.id ? playlist : null;

  @override
  LocalPlaylist? getById(String id) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLibraryState extends ChangeNotifier implements LibraryState {
  @override
  List<GenericPlaylist> get playlists => const [];

  @override
  bool isAlbumSaved(String albumId) => false;

  @override
  void pruneUnusedPlaylists({Set<String> activeIds = const {}}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeLibraryFolderState extends ChangeNotifier
    implements LibraryFolderState {
  @override
  Future<void> markPlaylistPlayed(String playlistId) async {}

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

  final artist = GenericSimpleArtist(
    id: 'artist_1',
    name: 'Artist',
    source: 'local',
    thumbnailUrl: '',
  );

  List<PlaylistItem> buildItems(int count) {
    return List.generate(count, (i) {
      return PlaylistItem(
        id: 'track_$i',
        source: 'local',
        title: 'Song $i',
        artists: [artist],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 180 + i,
        addedAt: DateTime(2025, 1, 1),
        trackNumber: i + 1,
      );
    });
  }

  GenericSong toSong(PlaylistItem item) => GenericSong(
    id: item.id,
    source: item.source,
    title: item.title,
    artists: item.artists,
    thumbnailUrl: item.thumbnailUrl,
    explicit: item.explicit,
    album: item.album,
    durationSecs: item.durationSecs,
  );

  Future<void> pumpListDetailView(
    WidgetTester tester, {
    required GenericPlaylist playlist,
    required _FakeAudioHandler audioHandler,
    required _RecordingPlaybackCoordinator coordinator,
    required bool isDesktop,
  }) async {
    await tester.binding.setSurfaceSize(
      isDesktop ? const Size(1280, 800) : const Size(390, 844),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PreferencesProvider>(
            create: (_) => PreferencesProvider(),
          ),
          ChangeNotifierProvider<CoverArtPaletteProvider>(
            create: (_) => _FakePaletteProvider(),
          ),
          ChangeNotifierProvider<MetadataManager>(
            create: (_) => _FakeMetadataManager(),
          ),
          ChangeNotifierProvider<LocalPlaylistState>(
            create: (_) => _FakeLocalPlaylistState(playlist),
          ),
          ChangeNotifierProvider<LibraryState>(
            create: (_) => _FakeLibraryState(),
          ),
          ChangeNotifierProvider<LibraryFolderState>(
            create: (_) => _FakeLibraryFolderState(),
          ),
          ChangeNotifierProvider<WispAudioHandler>.value(value: audioHandler),
          ChangeNotifierProvider<PlaybackCoordinator>.value(value: coordinator),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: SharedListDetailView(
            id: playlist.id,
            type: SharedListType.playlist,
            playlists: const [],
            albums: const [],
            artists: const [],
            initialLibraryView: LibraryView.playlists,
            initialNavIndex: 0,
            isDesktopOverride: isDesktop,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  group('SharedListDetailView track playback flow', () {
    testWidgets(
      'active playlist + desktop + current song toggles pause and resume without setQueue',
      (tester) async {
        final items = buildItems(4);
        final songs = items.map(toSong).toList();
        final playlist = GenericPlaylist(
          id: 'local_pl_1',
          source: 'local',
          title: 'My Local List',
          thumbnailUrl: '',
          author: GenericSimpleUser(
            id: 'u1',
            source: 'local',
            displayName: 'Tester',
          ),
          songs: items,
          durationSecs: 800,
          total: items.length,
        );
        final ctx = PlaybackContext(
          type: PlaybackContextType.playlist,
          id: playlist.id,
          name: playlist.title,
          source: 'local',
        );

        final audio = _FakeAudioHandler(
          isPlaying: true,
          currentTrack: songs[1],
          playbackContext: ctx,
          queue: songs,
          currentIndex: 1,
        );
        final coordinator = _RecordingPlaybackCoordinator(audio);

        await pumpListDetailView(
          tester,
          playlist: playlist,
          audioHandler: audio,
          coordinator: coordinator,
          isDesktop: true,
        );

        // Tap current playing song -> pauses, does not call setQueue or playQueueIndex.
        await tester.tap(find.byType(TrackRow).at(1));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

        expect(coordinator.pauseCalls, 1);
        expect(coordinator.playCalls, 0);
        expect(coordinator.setQueueCalls, isEmpty);
        expect(coordinator.playQueueIndexCalls, isEmpty);

        // Tap current paused song -> resumes, does not call setQueue.
        await tester.tap(find.byType(TrackRow).at(1));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

        expect(coordinator.pauseCalls, 1);
        expect(coordinator.playCalls, 1);
        expect(coordinator.setQueueCalls, isEmpty);
        expect(coordinator.playQueueIndexCalls, isEmpty);
      },
    );

    testWidgets(
      'active playlist + mobile + current song restarts from Duration.zero regardless of playing state',
      (tester) async {
        final items = buildItems(4);
        final songs = items.map(toSong).toList();
        final playlist = GenericPlaylist(
          id: 'local_pl_1',
          source: 'local',
          title: 'My Local List',
          thumbnailUrl: '',
          author: GenericSimpleUser(
            id: 'u1',
            source: 'local',
            displayName: 'Tester',
          ),
          songs: items,
          durationSecs: 800,
          total: items.length,
        );
        final ctx = PlaybackContext(
          type: PlaybackContextType.playlist,
          id: playlist.id,
          name: playlist.title,
          source: 'local',
        );

        final audio = _FakeAudioHandler(
          isPlaying: true,
          currentTrack: songs[1],
          playbackContext: ctx,
          queue: songs,
          currentIndex: 1,
        );
        final coordinator = _RecordingPlaybackCoordinator(audio);

        await pumpListDetailView(
          tester,
          playlist: playlist,
          audioHandler: audio,
          coordinator: coordinator,
          isDesktop: false,
        );

        // Playing on mobile -> seeks to zero, does not pause or setQueue.
        await tester.tap(find.byType(TrackRow).at(1));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

        expect(coordinator.seekCalls, [Duration.zero]);
        expect(coordinator.pauseCalls, 0);
        expect(coordinator.playCalls, 0);
        expect(coordinator.setQueueCalls, isEmpty);

        // Paused on mobile -> seeks to zero AND resumes playback, without setQueue.
        audio._isPlaying = false;
        audio.notifyListeners();
        await tester.pump();

        await tester.tap(find.byType(TrackRow).at(1));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

        expect(coordinator.seekCalls, [Duration.zero, Duration.zero]);
        expect(coordinator.playCalls, 1);
        expect(coordinator.setQueueCalls, isEmpty);
      },
    );

    testWidgets(
      'active playlist + clicking another song jumps via playQueueIndex without setQueue (even when shuffled)',
      (tester) async {
        final items = buildItems(4);
        final songs = items.map(toSong).toList();
        final shuffledQueue = [songs[2], songs[0], songs[3], songs[1]];
        final playlist = GenericPlaylist(
          id: 'local_pl_1',
          source: 'local',
          title: 'My Local List',
          thumbnailUrl: '',
          author: GenericSimpleUser(
            id: 'u1',
            source: 'local',
            displayName: 'Tester',
          ),
          songs: items,
          durationSecs: 800,
          total: items.length,
        );
        final ctx = PlaybackContext(
          type: PlaybackContextType.playlist,
          id: playlist.id,
          name: playlist.title,
          source: 'local',
        );

        final audio = _FakeAudioHandler(
          isPlaying: true,
          currentTrack: songs[0],
          playbackContext: ctx,
          queue: shuffledQueue,
          currentIndex: 1,
          shuffleEnabled: true,
        );
        final coordinator = _RecordingPlaybackCoordinator(audio);

        await pumpListDetailView(
          tester,
          playlist: playlist,
          audioHandler: audio,
          coordinator: coordinator,
          isDesktop: true,
        );

        // Song 3 sits at shuffledQueue[2] (ahead of currentIndex=1).
        await tester.tap(find.byType(TrackRow).at(3));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
        expect(coordinator.playQueueIndexCalls, [2]);
        expect(coordinator.setQueueCalls, isEmpty);

        // Song 2 sits at shuffledQueue[0] (behind currentIndex=2).
        await tester.tap(find.byType(TrackRow).at(2));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
        expect(coordinator.playQueueIndexCalls, [2, 0]);
        expect(coordinator.setQueueCalls, isEmpty);
      },
    );

    testWidgets(
      'inactive playlist holds local Shuffle and Loop toggles and applies them when starting from a track',
      (tester) async {
        final items = buildItems(4);
        final playlist = GenericPlaylist(
          id: 'local_pl_1',
          source: 'local',
          title: 'My Local List',
          thumbnailUrl: '',
          author: GenericSimpleUser(
            id: 'u1',
            source: 'local',
            displayName: 'Tester',
          ),
          songs: items,
          durationSecs: 800,
          total: items.length,
        );

        // Different list is currently playing with shuffle=false, repeat=off.
        final otherCtx = PlaybackContext(
          type: PlaybackContextType.playlist,
          id: 'other_pl',
          name: 'Other List',
          source: 'local',
        );
        final audio = _FakeAudioHandler(
          isPlaying: true,
          currentTrack: GenericSong(
            id: 'other_song',
            source: 'local',
            title: 'Other',
            artists: [artist],
            thumbnailUrl: '',
            explicit: false,
            durationSecs: 100,
          ),
          playbackContext: otherCtx,
          shuffleEnabled: false,
          repeatMode: RepeatMode.off,
        );
        final coordinator = _RecordingPlaybackCoordinator(audio);

        await pumpListDetailView(
          tester,
          playlist: playlist,
          audioHandler: audio,
          coordinator: coordinator,
          isDesktop: true,
        );

        // Toggle Loop twice (off -> all -> one) and Shuffle once (false -> true) in header.
        await tester.tap(find.byIcon(Icons.repeat));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
        expect(find.byIcon(Icons.repeat), findsOneWidget);

        await tester.tap(find.byIcon(Icons.repeat));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
        expect(find.byIcon(Icons.repeat_one), findsOneWidget);

        await tester.tap(find.byIcon(Icons.shuffle));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

        // Active player's shuffle & repeat were NOT touched yet.
        expect(coordinator.toggleShuffleCalls, 0);
        expect(coordinator.toggleRepeatCalls, 0);
        expect(audio.shuffleEnabled, isFalse);
        expect(audio.repeatMode, RepeatMode.off);

        // Click Song 2 to start playing from that song -> applies header shuffle & repeatMode.
        await tester.tap(find.byType(TrackRow).at(2));
        await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

        expect(coordinator.setQueueCalls.length, 1);
        final call = coordinator.setQueueCalls.single;
        expect(call.shuffleEnabled, isTrue);
        expect(call.repeatMode, RepeatMode.one);
        expect(call.startIndex, 0);
        expect(call.tracks.first.id, 'track_2');
        expect(call.originalQueue?.map((s) => s.id).toList(), [
          'track_0',
          'track_1',
          'track_2',
          'track_3',
        ]);
      },
    );
  });
}
