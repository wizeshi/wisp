// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/audio/models/audio_quality_info.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/navigation/router/app_routes.dart';
import 'package:wisp/features/navigation/router/navigation_service.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/views/queue_view.dart';
import 'package:wisp/features/playback/widgets/full_player.dart';
import 'package:wisp/features/playback/widgets/full_player/styles/desktop/original_full_player.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/playback/playback_selectors.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';

class _FakeQueueAudioHandler extends Fake implements WispAudioHandler {
  final List<GenericSong> _queue;
  final PlaybackContext? _playbackContext;
  final bool _isPlaying;
  final double _userVolume;

  _FakeQueueAudioHandler(
    this._queue, {
    this._playbackContext,
    this._isPlaying = false,
    this._userVolume = 1.0,
  });

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void dispose() {}

  @override
  PlaybackContext? get playbackContext => _playbackContext;

  @override
  List<GenericSong> get queueTracks => _queue;

  @override
  int get currentIndex => _queue.isEmpty ? -1 : 0;

  @override
  GenericSong? get currentTrack => _queue.isEmpty ? null : _queue.first;

  @override
  bool get isPlaying => _isPlaying;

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
  double get userVolume => _userVolume;

  @override
  int get trackChangeToken => 0;
}

class _FakeNavigationState extends Fake implements NavigationState {
  final bool _desktopImmersiveMode;

  _FakeNavigationState({this._desktopImmersiveMode = false});

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  bool get rightSidebarVisible => false;

  @override
  RightSidebarContent get rightSidebarContent => RightSidebarContent.library;

  @override
  bool get desktopImmersiveMode => _desktopImmersiveMode;

  @override
  void dispose() {}
}

class _FakeLibraryState extends Fake implements LibraryState {
  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void dispose() {}
}

class _FakeCoverArtPaletteProvider extends Fake
    implements CoverArtPaletteProvider {
  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  ColorScheme? paletteForBrightness(Brightness brightness) => null;

  @override
  void dispose() {}
}

class _FakeLyricsCartridge extends Fake implements LyricsCartridge {
  final Set<VoidCallback> _listeners = <VoidCallback>{};
  int getStateCalls = 0;

  @override
  void addListener(VoidCallback listener) {
    _listeners.add(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
  }

  void notifyTestListeners() {
    for (final listener in List<VoidCallback>.from(_listeners)) {
      listener();
    }
  }

  @override
  bool get isInitialized => true;

  @override
  bool get hasSources => false;

  @override
  LyricsFetchState getState(GenericSong track, LyricsSyncMode mode) {
    getStateCalls++;
    return const LyricsFetchState.idle();
  }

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
}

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

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Provider.debugCheckInvalidValueType = null;
  });
  group('ClickableArtistNames', () {
    testWidgets('renders multiple comma-separated artists and optional album', (
      tester,
    ) async {
      final artists = [
        GenericSimpleArtist(
          id: 'artist-1',
          source: 'spotify',
          name: 'Daft Punk',
          thumbnailUrl: '',
        ),
        GenericSimpleArtist(
          id: 'artist-2',
          source: 'spotify',
          name: 'Julian Casablancas',
          thumbnailUrl: '',
        ),
      ];
      final album = GenericSimpleAlbum(
        id: 'album-1',
        source: 'spotify',
        title: 'Random Access Memories',
        thumbnailUrl: '',
        artists: artists,
        label: 'Columbia',
        releaseDate: DateTime(2013, 5, 17),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClickableArtistNames(
              artists: artists,
              album: album,
              style: const TextStyle(fontSize: 16, color: Colors.white),
            ),
          ),
        ),
      );

      expect(
        find.text(
          'Daft Punk, Julian Casablancas — Random Access Memories',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('invokes onBeforeNavigate and navigates when artist tapped', (
      tester,
    ) async {
      var beforeNavigateCalled = false;
      String? pushedArtistLocation;

      final router = GoRouter(
        initialLocation: AppRoutes.home,
        routes: [
          GoRoute(
            path: AppRoutes.home,
            builder: (context, state) => Scaffold(
              body: ClickableArtistNames(
                artists: [
                  GenericSimpleArtist(
                    id: 'artist-42',
                    source: 'spotify',
                    name: 'Nujabes',
                    thumbnailUrl: '',
                  ),
                ],
                style: const TextStyle(fontSize: 16, color: Colors.white),
                onBeforeNavigate: () async {
                  beforeNavigateCalled = true;
                },
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.artist,
            builder: (context, state) {
              pushedArtistLocation = state.uri.toString();
              return const Scaffold(body: Text('Artist Page'));
            },
          ),
        ],
      );
      NavigationService.instance.initialize(router);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Nujabes', findRichText: true));
      await tester.pumpAndSettle();

      expect(beforeNavigateCalled, isTrue);
      expect(pushedArtistLocation, '/artist?id=artist-42&source=spotify');
      expect(find.text('Artist Page'), findsOneWidget);
    });

    testWidgets('ellipsizes long artist names without overflowing', (
      tester,
    ) async {
      final longArtists = [
        GenericSimpleArtist(
          id: 'a1',
          source: 'spotify',
          name: 'An Extremely Long First Artist Name That Would Overflow',
          thumbnailUrl: '',
        ),
        GenericSimpleArtist(
          id: 'a2',
          source: 'spotify',
          name: 'Another Very Long Featured Artist Name',
          thumbnailUrl: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 120,
              child: ClickableArtistNames(
                artists: longArtists,
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });

  group('PlayerArtworkHero', () {
    testWidgets('renders Hero when enabled and omits Hero when disabled', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                PlayerArtworkHero(
                  enabled: true,
                  borderRadius: BorderRadius.circular(8),
                  child: const SizedBox(width: 48, height: 48),
                ),
                PlayerArtworkHero(
                  enabled: false,
                  borderRadius: BorderRadius.circular(8),
                  child: const SizedBox(width: 48, height: 48),
                ),
              ],
            ),
          ),
        ),
      );

      final heroFinder = find.byType(Hero);
      expect(heroFinder, findsOneWidget);
      final hero = tester.widget<Hero>(heroFinder);
      expect(hero.tag, PlayerHeroTags.artwork);
    });
  });

  group('FullScreenPlayer.buildMobileRoute', () {
    testWidgets('pushes non-opaque PageRoute with Hero transition', (
      tester,
    ) async {
      for (final style in [AppStyle.AppleMusic, AppStyle.Original]) {
        final baseRoute = FullScreenPlayer.buildMobileRoute(style: style);
        expect(baseRoute, isA<PageRoute<void>>());
        expect((baseRoute as PageRoute<void>).opaque, isFalse);

        final destinationRoute = PageRouteBuilder<void>(
          opaque: false,
          transitionDuration: FullScreenPlayer.mobileTransitionDuration,
          reverseTransitionDuration:
              FullScreenPlayer.mobileReverseTransitionDuration,
          pageBuilder: (context, animation, secondaryAnimation) => Scaffold(
            backgroundColor: Colors.black54,
            body: Center(
              child: PlayerArtworkHero(
                borderRadius: BorderRadius.circular(16),
                child: const SizedBox(
                  key: ValueKey('dest-art'),
                  width: 240,
                  height: 240,
                  child: ColoredBox(color: Colors.blue),
                ),
              ),
            ),
          ),
          transitionsBuilder: (context, animation, secondaryAnimation, child) =>
              FullScreenPlayer.buildMobileTransition(
                context,
                animation,
                secondaryAnimation,
                child,
                style: style,
              ),
        );

        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(style),
            home: Builder(
              builder: (context) => Scaffold(
                body: GestureDetector(
                  onTap: () => Navigator.of(context).push(destinationRoute),
                  child: PlayerArtworkHero(
                    borderRadius: BorderRadius.circular(10),
                    child: const SizedBox(
                      key: ValueKey('source-art'),
                      width: 48,
                      height: 48,
                      child: ColoredBox(color: Colors.red),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey('source-art')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('dest-art')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('OriginalMobileUtilitiesRow', () {
    testWidgets(
      'truncates long connected device names with ellipsis and renders icon-only modes',
      (tester) async {
        const longDeviceName =
            'My Extremely Long Living Room Apple TV Audio Receiver Speaker Device Name';
        var selectedMode = OriginalMobilePlayerMode.player;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: StatefulBuilder(
                    builder: (context, setState) {
                      return OriginalMobileUtilitiesRow(
                        showConnectStatus: true,
                        deviceName: longDeviceName,
                        deviceIcon: Icons.speaker,
                        onConnectTap: () {},
                        selectedMode: selectedMode,
                        onModeChanged: (mode) {
                          setState(() => selectedMode = mode);
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);

        final deviceText = tester.widget<Text>(find.text(longDeviceName));
        expect(deviceText.maxLines, 1);
        expect(deviceText.overflow, TextOverflow.ellipsis);

        expect(find.text('Player'), findsNothing);
        expect(find.text('Lyrics'), findsNothing);
        expect(find.text('Queue'), findsNothing);

        expect(find.byIcon(Symbols.album), findsOneWidget);
        expect(find.byIcon(Symbols.lyrics), findsOneWidget);
        expect(find.byIcon(Symbols.queue_music), findsOneWidget);

        await tester.tap(find.byIcon(Symbols.lyrics));
        await tester.pump();
        expect(selectedMode, OriginalMobilePlayerMode.lyrics);
      },
    );
  });

  group('QueueView embedded width', () {
    testWidgets('fills full parent width when listPadding is EdgeInsets.zero', (
      tester,
    ) async {
      final track = GenericSong(
        id: 'track-1',
        source: 'spotify',
        title: 'Full Width Queue Track',
        artists: [
          GenericSimpleArtist(
            id: 'artist-1',
            source: 'spotify',
            name: 'Artist One',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 180,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PreferencesProvider>(
              create: (_) => PreferencesProvider(),
            ),
            Provider<WispAudioHandler>.value(
              value: _FakeQueueAudioHandler([track]),
            ),
            Provider<LibraryState>.value(value: _FakeLibraryState()),
            Provider<MetadataManager>.value(value: _FakeMetadataManager()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: const Scaffold(
              body: SizedBox(
                width: 340,
                height: 400,
                child: QueueView(
                  contentOnly: true,
                  hideHeader: true,
                  backgroundColor: Colors.transparent,
                  listPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.getSize(find.byType(QueueView)).width, 340);
      // TrackRow sits inside the current-track 1px border (340 - 2 = 338).
      expect(tester.getSize(find.byType(TrackRow)).width, 338);
      expect(tester.takeException(), isNull);
    });
  });

  group('Compact Lyrics/Queue Hero pop & Animated Canvas persistence', () {
    testWidgets(
      'PlayerArtworkHero inside compact AnimatedContainer flies back to player bar on pop',
      (tester) async {
        final route = PageRouteBuilder<void>(
          opaque: false,
          transitionDuration: FullScreenPlayer.mobileTransitionDuration,
          reverseTransitionDuration:
              FullScreenPlayer.mobileReverseTransitionDuration,
          pageBuilder: (context, animation, secondaryAnimation) => Scaffold(
            backgroundColor: Colors.black54,
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 320),
                      height: 64,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 320),
                          width: 64,
                          height: 64,
                          child: PlayerArtworkHero(
                            borderRadius: BorderRadius.circular(10),
                            child: const SizedBox.expand(
                              key: ValueKey('compact-dest-art'),
                              child: ColoredBox(color: Colors.blue),
                            ),
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          transitionsBuilder: (context, animation, secondaryAnimation, child) =>
              FullScreenPlayer.buildMobileTransition(
                context,
                animation,
                secondaryAnimation,
                child,
                style: AppStyle.AppleMusic,
              ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Align(
                  alignment: Alignment.bottomLeft,
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).push(route),
                    child: PlayerArtworkHero(
                      borderRadius: BorderRadius.circular(10),
                      child: const SizedBox(
                        key: ValueKey('playerbar-source-art'),
                        width: 46,
                        height: 46,
                        child: ColoredBox(color: Colors.red),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey('playerbar-source-art')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('compact-dest-art')), findsOneWidget);

        await tester.tap(find.text('Close'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(Hero), findsWidgets);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('playerbar-source-art')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test('PreferencesProvider persists animatedCanvasEnabled across instances', () async {
      final prefs1 = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await prefs1.setAnimatedCanvasEnabled(true);
      expect(prefs1.animatedCanvasEnabled, isTrue);

      await prefs1.setAnimatedCanvasEnabled(false);
      expect(prefs1.animatedCanvasEnabled, isFalse);

      final prefs2 = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(prefs2.animatedCanvasEnabled, isFalse);
    });

    testWidgets(
      'AppleMusicDesktopFullScreenPlayer expands canvas background to full viewport with uniform aspect scaling',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final track = GenericSong(
          id: 'canvas-track-1',
          source: 'spotify',
          title: 'Canvas Track',
          artists: [
            GenericSimpleArtist(
              id: 'artist-1',
              source: 'spotify',
              name: 'Artist',
              thumbnailUrl: '',
            ),
          ],
          thumbnailUrl: '',
          explicit: false,
          durationSecs: 180,
        );

        final prefs = PreferencesProvider();
        await prefs.setAnimatedCanvasEnabled(true);

        final audioHandler = _FakeQueueAudioHandler([track]);
        final coordinator = PlaybackCoordinator();
        addTearDown(coordinator.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<WispAudioHandler>.value(
                value: audioHandler,
              ),
              ChangeNotifierProvider<PlaybackCoordinator>.value(
                value: coordinator,
              ),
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
              theme: AppTheme.dark(),
              home: Scaffold(
                body: AppleMusicDesktopFullScreenPlayer(
                  scrollController: ScrollController(),
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final canvasFinder = find.byType(CanvasVideo);
        expect(canvasFinder, findsOneWidget);

        final outerClipRect = find
            .ancestor(of: canvasFinder, matching: find.byType(ClipRect))
            .first;
        expect(tester.getSize(outerClipRect), const Size(1280, 720));

        // 1280x720 scaled uniformly to maxWidth=240 -> 240x135 (16:9).
        expect(tester.getSize(canvasFinder), const Size(240, 135));
      },
    );

    testWidgets(
      'RotatingBlurredCoverBackground renders fallback cleanly for empty URL and disposes safely',
      (tester) async {
        final coordinator = PlaybackCoordinator();
        addTearDown(coordinator.dispose);
        final prefs = PreferencesProvider();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<PlaybackCoordinator>.value(
                value: coordinator,
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 300,
                  height: 200,
                  child: RotatingBlurredCoverBackground(imageUrl: ''),
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        expect(find.byType(RotatingBlurredCoverBackground), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AppleMusicDesktopFullScreenPlayer does not rebuild root canvas when LyricsCartridge notifies',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final track = GenericSong(
          id: 'lyrics-scope-1',
          source: 'spotify',
          title: 'Scoped Lyrics Track',
          artists: [
            GenericSimpleArtist(
              id: 'artist-1',
              source: 'spotify',
              name: 'Artist',
              thumbnailUrl: '',
            ),
          ],
          thumbnailUrl: '',
          explicit: false,
          durationSecs: 180,
        );

        final prefs = PreferencesProvider();
        await prefs.setAnimatedCanvasEnabled(true);
        final lyricsCartridge = _FakeLyricsCartridge();
        final audioHandler = _FakeQueueAudioHandler([track]);
        final coordinator = PlaybackCoordinator();
        addTearDown(coordinator.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<WispAudioHandler>.value(
                value: audioHandler,
              ),
              ChangeNotifierProvider<PlaybackCoordinator>.value(
                value: coordinator,
              ),
              ChangeNotifierProvider<MetadataManager>(
                create: (_) => _FakeMetadataManager(
                  canvasSupported: true,
                  canvasUrl: 'https://example.com/canvas.mp4',
                ),
              ),
              ChangeNotifierProvider<LyricsCartridge>.value(
                value: lyricsCartridge,
              ),
              ChangeNotifierProvider<ConnectSessionProvider>(
                create: (_) => _FakeConnectSessionProvider(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: const Scaffold(
                body: AppleMusicDesktopFullScreenPlayer(),
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final initialCanvasWidget = tester.widget<CanvasVideo>(
          find.byType(CanvasVideo),
        );

        lyricsCartridge.notifyTestListeners();
        await tester.pump();

        final afterCanvasWidget = tester.widget<CanvasVideo>(
          find.byType(CanvasVideo),
        );
        expect(identical(initialCanvasWidget, afterCanvasWidget), isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'OriginalDesktopFullScreenPlayer switches cleanly between Disc, Queue, and Lyrics modes',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final track = GenericSong(
          id: 'orig-mode-1',
          source: 'spotify',
          title: 'Original Desktop Track',
          artists: [
            GenericSimpleArtist(
              id: 'artist-1',
              source: 'spotify',
              name: 'Artist',
              thumbnailUrl: '',
            ),
          ],
          thumbnailUrl: '',
          explicit: false,
          durationSecs: 180,
        );

        final prefs = PreferencesProvider();
        final lyricsCartridge = _FakeLyricsCartridge();
        final audioHandler = _FakeQueueAudioHandler([track]);
        final coordinator = PlaybackCoordinator();
        addTearDown(coordinator.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<WispAudioHandler>.value(
                value: audioHandler,
              ),
              ChangeNotifierProvider<PlaybackCoordinator>.value(
                value: coordinator,
              ),
              ChangeNotifierProvider<MetadataManager>(
                create: (_) => _FakeMetadataManager(),
              ),
              ChangeNotifierProvider<LyricsCartridge>.value(
                value: lyricsCartridge,
              ),
              ChangeNotifierProvider<ConnectSessionProvider>(
                create: (_) => _FakeConnectSessionProvider(),
              ),
              ChangeNotifierProvider<LibraryState>(
                create: (_) => _FakeLibraryState(),
              ),
              ChangeNotifierProvider<CoverArtPaletteProvider>(
                create: (_) => _FakeCoverArtPaletteProvider(),
              ),
              ChangeNotifierProvider<NavigationState>(
                create: (_) => _FakeNavigationState(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(appStyle: AppStyle.Original),
              home: Builder(
                builder: (context) => M3EInheritedTheme(
                  data: M3EThemeData.fromMaterial(Theme.of(context)),
                  child: const Scaffold(
                    body: OriginalDesktopFullScreenPlayer(),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        expect(find.text('Disc'), findsOneWidget);
        expect(find.byType(QueueView), findsNothing);

        await tester.tap(find.text('Queue'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(QueueView), findsOneWidget);

        await tester.tap(find.text('Lyrics'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(QueueView), findsNothing);

        await tester.tap(find.text('Disc'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Original player bar routes Lyrics/Queue buttons to full-player mode and shows percentage volume label',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final track = GenericSong(
          id: 'orig-bar-1',
          source: 'spotify',
          title: 'Original Bar Track',
          artists: [
            GenericSimpleArtist(
              id: 'artist-1',
              source: 'spotify',
              name: 'Artist',
              thumbnailUrl: '',
            ),
          ],
          thumbnailUrl: '',
          explicit: false,
          durationSecs: 180,
        );

        SharedPreferences.setMockInitialValues({});
        final prefs = PreferencesProvider();
        await prefs.setStyle(AppStyle.Original);
        final lyricsCartridge = _FakeLyricsCartridge();
        final audioHandler = _FakeQueueAudioHandler([track], userVolume: 0.5);
        final coordinator = PlaybackCoordinator();
        addTearDown(coordinator.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<WispAudioHandler>.value(
                value: audioHandler,
              ),
              ChangeNotifierProvider<PlaybackCoordinator>.value(
                value: coordinator,
              ),
              ChangeNotifierProvider<MetadataManager>(
                create: (_) => _FakeMetadataManager(),
              ),
              ChangeNotifierProvider<LyricsCartridge>.value(
                value: lyricsCartridge,
              ),
              ChangeNotifierProvider<ConnectSessionProvider>(
                create: (_) => _FakeConnectSessionProvider(),
              ),
              ChangeNotifierProvider<LibraryState>(
                create: (_) => _FakeLibraryState(),
              ),
              ChangeNotifierProvider<CoverArtPaletteProvider>(
                create: (_) => _FakeCoverArtPaletteProvider(),
              ),
              ChangeNotifierProvider<NavigationState>(
                create: (_) =>
                    _FakeNavigationState(desktopImmersiveMode: true),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(appStyle: AppStyle.Original),
              home: Builder(
                builder: (context) => M3EInheritedTheme(
                  data: M3EThemeData.fromMaterial(Theme.of(context)),
                  child: const Scaffold(
                    body: OriginalDesktopFullScreenPlayer(),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        final slider = tester.widget<M3ESlider>(find.byType(M3ESlider));
        expect(slider.label, '50%');

        // Tap the player bar's Queue segment button (tooltip matches 'Queue')
        await tester.tap(find.byTooltip('Queue'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(QueueView), findsOneWidget);

        // Tap the player bar's Lyrics segment button
        await tester.tap(find.byTooltip('Lyrics'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(QueueView), findsNothing);

        // Tapping Lyrics again restores previous mode (Queue)
        await tester.tap(find.byTooltip('Lyrics'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(QueueView), findsOneWidget);

        // Reset to Disc for subsequent tests
        await tester.tap(find.text('Disc'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AppleMusicDesktopFullScreenPlayer omits the desktop handoff button',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final track = GenericSong(
          id: 'am-no-handoff-1',
          source: 'spotify',
          title: 'AM Desktop Track',
          artists: [
            GenericSimpleArtist(
              id: 'artist-1',
              source: 'spotify',
              name: 'Artist',
              thumbnailUrl: '',
            ),
          ],
          thumbnailUrl: '',
          explicit: false,
          durationSecs: 180,
        );

        final prefs = PreferencesProvider();
        final lyricsCartridge = _FakeLyricsCartridge();
        final audioHandler = _FakeQueueAudioHandler([track]);
        final coordinator = PlaybackCoordinator();
        addTearDown(coordinator.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<WispAudioHandler>.value(
                value: audioHandler,
              ),
              ChangeNotifierProvider<PlaybackCoordinator>.value(
                value: coordinator,
              ),
              ChangeNotifierProvider<MetadataManager>(
                create: (_) => _FakeMetadataManager(),
              ),
              ChangeNotifierProvider<LyricsCartridge>.value(
                value: lyricsCartridge,
              ),
              ChangeNotifierProvider<ConnectSessionProvider>(
                create: (_) => _FakeConnectSessionProvider(),
              ),
              ChangeNotifierProvider<LibraryState>(
                create: (_) => _FakeLibraryState(),
              ),
              ChangeNotifierProvider<CoverArtPaletteProvider>(
                create: (_) => _FakeCoverArtPaletteProvider(),
              ),
              ChangeNotifierProvider<NavigationState>(
                create: (_) => _FakeNavigationState(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
              home: const Scaffold(
                body: AppleMusicDesktopFullScreenPlayer(),
              ),
            ),
          ),
        );

        await tester.pump();
        expect(find.byTooltip('Devices / Handoff'), findsNothing);
        expect(find.byTooltip('Exit fullscreen'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'watchIsPlayingAlbum ignores album match when playing from a playlist context',
      (tester) async {
        final album = GenericSimpleAlbum(
          id: 'alb-1',
          source: 'spotify',
          title: 'Test Album',
          thumbnailUrl: '',
          artists: const [],
          label: '',
          releaseDate: DateTime(2024),
        );
        final track = GenericSong(
          id: 'trk-1',
          source: 'spotify',
          title: 'Album Track',
          artists: const [],
          album: album,
          thumbnailUrl: '',
          explicit: false,
          durationSecs: 180,
        );

        final playlistHandler = _FakeQueueAudioHandler(
          [track],
          isPlaying: true,
          playbackContext: PlaybackContext(
            type: PlaybackContextType.playlist,
            id: 'pl-1',
            name: 'All Album Tracks',
            source: 'spotify',
          ),
        );

        bool? resultFromPlaylist;
        await tester.pumpWidget(
          ChangeNotifierProvider<WispAudioHandler>.value(
            value: playlistHandler,
            child: Builder(
              builder: (context) {
                resultFromPlaylist = context.watchIsPlayingAlbum(
                  albumId: 'alb-1',
                  albumTitle: 'Test Album',
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(resultFromPlaylist, isFalse);

        final albumHandler = _FakeQueueAudioHandler(
          [track],
          isPlaying: true,
          playbackContext: PlaybackContext(
            type: PlaybackContextType.album,
            id: 'alb-1',
            name: 'Test Album',
            source: 'spotify',
          ),
        );

        bool? resultFromAlbum;
        await tester.pumpWidget(
          ChangeNotifierProvider<WispAudioHandler>.value(
            value: albumHandler,
            child: Builder(
              builder: (context) {
                resultFromAlbum = context.watchIsPlayingAlbum(
                  albumId: 'alb-1',
                  albumTitle: 'Test Album',
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(resultFromAlbum, isTrue);
      },
    );
  });
}
