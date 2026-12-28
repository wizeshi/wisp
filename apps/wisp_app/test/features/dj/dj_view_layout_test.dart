// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/cartridges/js_cartridge_bridge.dart';
import 'package:wisp/data/sources/cartridges/shared_js_runtime.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/dj/services/dj_session_controller.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/navigation/views/dj/view.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/widgets/full_player/components/clickable_artist_names.dart';
import 'package:wisp/features/playback/widgets/full_player/components/full_player_lyrics_view.dart';
import 'package:wisp/features/playback/widgets/player_bar.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/rows/song_row.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp_audio_output_info/models/types.dart';
import 'package:wisp_playback_engine/wisp_playback_engine.dart';

class _FakePlaybackEngine implements WispPlaybackEngine {
  PlaybackEngineSettings _settings = PlaybackEngineSettings();
  final PlaybackEngineState _state = PlaybackEngineState.initial;
  final StreamController<PlaybackEngineState> _states =
      StreamController<PlaybackEngineState>.broadcast();
  final StreamController<void> _completed = StreamController<void>.broadcast();
  final StreamController<List<AudioOutputDevice>> _devices =
      StreamController<List<AudioOutputDevice>>.broadcast();
  final StreamController<AudioOutputDevice?> _activeDevice =
      StreamController<AudioOutputDevice?>.broadcast();

  @override
  PlaybackEngineSettings get settings => _settings;
  @override
  PlaybackEngineState get state => _state;
  @override
  Stream<PlaybackEngineState> get states => _states.stream;
  @override
  Stream<void> get completed => _completed.stream;
  @override
  Stream<List<AudioOutputDevice>> get outputDevices => _devices.stream;
  @override
  Stream<AudioOutputDevice?> get activeOutputDevice => _activeDevice.stream;
  @override
  Future<void> updateSettings(PlaybackEngineSettings settings) async {
    _settings = settings;
  }
  @override
  Future<void> loadCurrent(
    PlaybackSource source, {
    Duration position = Duration.zero,
    bool play = false,
  }) async {}
  @override
  Future<void> preloadNext(PlaybackSource source) async {}
  @override
  Future<void> clearPreload() async {}
  @override
  Future<void> transitionToPreloaded({bool play = true}) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setPlaybackRate(double rate) async {}
  @override
  Future<void> setOutputDevice(String deviceId) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {
    await _states.close();
    await _completed.close();
    await _devices.close();
    await _activeDevice.close();
  }
}

class _FakeMetadataManager extends Fake
    with ChangeNotifier
    implements MetadataManager {
  @override
  List<MetadataCartridge> get djCapableCartridges => const [];

  @override
  bool get isAuthenticated => false;

  @override
  bool hasLoadedLikedTracksFor({String? cartridgeId, String? source}) => true;

  @override
  bool isTrackLiked(String trackId, {String? cartridgeId, String? source}) => false;

  @override
  Future<void> ensureLikedTracksLoaded({String? cartridgeId, String? source}) async {}
}

class _UnlockedHabitsService extends Fake
    with ChangeNotifier
    implements ListeningHabitsService {
  @override
  bool get hasEnoughData => true;

  @override
  List<TrackListeningRecord> get history => const [];

  @override
  void bindMetadataManager(MetadataManager manager) {}
}

class _StubSuggestionsDJController extends DJSessionController {
  final DJCapabilities caps;

  _StubSuggestionsDJController({
    required super.habits,
    required this.caps,
  });

  @override
  DJCapabilities get activeCapabilities => caps;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    const audioSessionChannel = MethodChannel('com.ryanheise.audio_session');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioSessionChannel, (_) async => null);
  });

  testWidgets('DJView input row controls match 48px height and info dialog is constrained on desktop', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final engine = _FakePlaybackEngine();
    final audio = WispAudioHandler(engine: engine);
    final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
    final habits = _UnlockedHabitsService();
    final djController = DJSessionController(habits: habits);
    addTearDown(() {
      djController.dispose();
      coordinator.dispose();
      audio.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DJSessionController>.value(value: djController),
          ChangeNotifierProvider<ListeningHabitsService>.value(value: habits),
          ChangeNotifierProvider<WispAudioHandler>.value(value: audio),
          ChangeNotifierProvider<PlaybackCoordinator>.value(value: coordinator),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DJView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final textFieldSize = tester.getSize(find.byType(TextField));
    expect(textFieldSize.height, 48.0);

    final rowFinder = find.ancestor(
      of: find.byType(TextField),
      matching: find.byType(Row),
    ).first;
    final rowChildren = tester.widget<Row>(rowFinder).children;
    final firstBox = rowChildren.first as SizedBox;
    final lastBox = rowChildren.last as SizedBox;

    expect(tester.getSize(find.byWidget(firstBox)).height, 48.0);
    if (isDesktopPlatform) {
      final pickButtonSize = tester.getSize(find.byType(GenericFilledButton));
      expect(pickButtonSize.height, 48.0);
    }

    final infoButtonSize = tester.getSize(find.byWidget(lastBox));
    expect(infoButtonSize.height, 48.0);
    expect(infoButtonSize.width, 48.0);

    // Open info dialog via its enclosing GenericIconButton
    await tester.tap(find.byWidget(lastBox.child!));
    await tester.pumpAndSettle();

    expect(find.text('DJ Feature Info'), findsOneWidget);
    final infoTextFinder = find.textContaining('wisp supports cartridge-backed DJ overrides');
    expect(infoTextFinder, findsOneWidget);
    final infoTextSize = tester.getSize(infoTextFinder);
    expect(infoTextSize.width, lessThanOrEqualTo(420.0));
  });

  test('JsCartridgeBridge.decodeResponseBody decodes Portuguese UTF-8 JSON without charset header', () {
    const sample = '{"text":"E aí, que bom que você está aqui. Não começa."}';
    final res = http.Response.bytes(
      utf8.encode(sample),
      200,
      headers: {'content-type': 'application/json'},
    );
    expect(JsCartridgeBridge.decodeResponseBody(res), equals(sample));
  });

  testWidgets('DJArtworkAvatar renders circular primary-colored headphones badge', (tester) async {
    const primary = Color(0xFF1DB954);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: primary).copyWith(
            primary: primary,
            onPrimary: Colors.black,
          ),
        ),
        home: const Scaffold(
          body: Center(child: DJArtworkAvatar(size: 56)),
        ),
      ),
    );

    final container = tester.widget<Container>(find.byType(Container).first);
    final decoration = container.decoration as BoxDecoration;
    expect(decoration.shape, BoxShape.circle);
    expect(decoration.color, primary);
    final icon = tester.widget<Icon>(find.byType(Icon));
    expect(icon.icon, Symbols.headphones);
    expect(icon.color, Colors.black);
  });

  testWidgets('WispPlayerBar shows DJArtworkAvatar, indeterminate progress, and DJ button replacing Queue during narration in DJ mode', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final engine = _FakePlaybackEngine();
    final audio = WispAudioHandler(engine: engine);
    final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
    final prefs = PreferencesProvider();
    final nav = NavigationState();
    final connect = ConnectSessionProvider();
    final palette = CoverArtPaletteProvider();
    final metadata = _FakeMetadataManager();
    final habits = _UnlockedHabitsService();
    final djController = DJSessionController(habits: habits);
    final prefsForDj = PreferencesProvider();
    djController.bind(
      metadataManager: metadata,
      preferences: prefsForDj,
      audioHandler: audio,
      coordinator: coordinator,
      habits: habits,
    );
    addTearDown(() {
      prefsForDj.dispose();
      djController.dispose();
      metadata.dispose();
      connect.dispose();
      palette.dispose();
      nav.dispose();
      prefs.dispose();
      coordinator.dispose();
      audio.dispose();
    });

    await audio.setQueue(
      [
        GenericSong(
          id: 'wisp:dj:1',
          source: 'spotify',
          title: 'DJ is speaking',
          artists: [
            GenericSimpleArtist(
              id: 'spotify_dj',
              source: 'spotify',
              name: 'Spotify DJ',
              thumbnailUrl: '',
            ),
          ],
          thumbnailUrl: '',
          explicit: false,
          durationSecs: 0,
          isNarration: true,
          narrationText: 'E aí, que bom que você está aqui.',
        ),
      ],
      startIndex: 0,
      play: false,
      playbackContext: PlaybackContext(
        type: PlaybackContextType.dj,
        id: '37i9dQZF1EYkqdzj48dyYq',
        name: 'Spotify DJ',
        source: 'spotify',
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WispAudioHandler>.value(value: audio),
          ChangeNotifierProvider<PlaybackCoordinator>.value(value: coordinator),
          ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
          ChangeNotifierProvider<NavigationState>.value(value: nav),
          ChangeNotifierProvider<ConnectSessionProvider>.value(value: connect),
          ChangeNotifierProvider<CoverArtPaletteProvider>.value(value: palette),
          ChangeNotifierProvider<MetadataManager>.value(value: metadata),
          ChangeNotifierProvider<DJSessionController>.value(value: djController),
        ],
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: [WispColors.fromTheme(Brightness.dark, AppStyle.Original)],
          ),
          home: const Scaffold(
            bottomNavigationBar: WispPlayerBar(),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(DJArtworkAvatar), findsOneWidget);
    // Narration caption is shown as title instead of "DJ is speaking" (MarqueeText may render duplicate Text nodes)
    expect(find.text('E aí, que bom que você está aqui.'), findsAtLeastNWidgets(1));
    expect(find.text('DJ is speaking'), findsNothing);
    // LikeButton is hidden during DJ narration
    expect(find.byIcon(Icons.favorite_border), findsNothing);
    expect(find.byIcon(Icons.favorite), findsNothing);
    // Switch vibe refresh button appears in DJ mode
    expect(find.byIcon(Symbols.refresh), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == 'Switch vibe',
      ),
      findsOneWidget,
    );

    final progressFinder = find.byType(LinearProgressIndicator);
    expect(progressFinder, findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(progressFinder).value, isNull);

    // One headphones icon inside DJArtworkAvatar, one on the DJ button replacing Queue
    expect(
      find.descendant(
        of: find.byType(DJArtworkAvatar),
        matching: find.byIcon(Symbols.headphones),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Symbols.headphones), findsNWidgets(2));
    expect(find.byTooltip('Queue'), findsNothing);
    expect(find.byTooltip('DJ'), findsOneWidget);
    await tester.pump(Duration.zero);
  });

  testWidgets('LikeButton hides itself during narration and DJArtworkAvatar pulses while speaking', (tester) async {
    final metadata = _FakeMetadataManager();
    addTearDown(metadata.dispose);

    final narrationTrack = GenericSong(
      id: 'wisp:dj:9',
      source: 'spotify',
      title: 'DJ is speaking',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
      isNarration: true,
      narrationText: 'Próxima faixa chegando!',
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<MetadataManager>.value(
        value: metadata,
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                LikeButton(track: narrationTrack),
                const DJArtworkAvatar(size: 56, isSpeaking: true),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byIcon(Icons.favorite_border), findsNothing);
    expect(find.byIcon(Icons.favorite), findsNothing);
    expect(find.byType(DJArtworkAvatar), findsOneWidget);
    expect(find.byIcon(Symbols.headphones), findsOneWidget);
  });

  test('DJSessionController merges consecutive narration clips into one bubble', () async {
    final engine = _FakePlaybackEngine();
    final audio = WispAudioHandler(engine: engine);
    final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
    final prefs = PreferencesProvider();
    final metadata = _FakeMetadataManager();
    final habits = _UnlockedHabitsService();
    final controller = DJSessionController(habits: habits);
    addTearDown(() {
      controller.dispose();
      prefs.dispose();
      metadata.dispose();
      coordinator.dispose();
      audio.dispose();
    });

    controller.bind(
      metadataManager: metadata,
      preferences: prefs,
      audioHandler: audio,
      coordinator: coordinator,
      habits: habits,
    );

    final clip1 = GenericSong(
      id: 'wisp:dj:1',
      source: 'spotify',
      title: 'DJ is speaking',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
      isNarration: true,
      narrationText: 'E aí, que bom que você está aqui.',
    );
    final clip2 = GenericSong(
      id: 'wisp:dj:2',
      source: 'spotify',
      title: 'DJ is speaking',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
      isNarration: true,
      narrationText: 'Vamos começar com algo leve.',
    );
    final music = GenericSong(
      id: 'song_1',
      source: 'spotify',
      title: 'Song 1',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 180,
    );
    final clip3 = GenericSong(
      id: 'wisp:dj:3',
      source: 'spotify',
      title: 'DJ is speaking',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
      isNarration: true,
      narrationText: 'Agora mudando o clima!',
    );

    await audio.setQueue([clip1, clip2, music, clip3], startIndex: 0, play: false);
    controller.recordSpokenNarration(clip1);
    controller.recordSpokenNarration(clip2);
    controller.recordSpokenNarration(clip3);

    expect(controller.messages, hasLength(2));
    expect(
      controller.messages[0].text,
      'E aí, que bom que você está aqui.\nVamos começar com algo leve.',
    );
    expect(controller.messages[1].text, 'Agora mudando o clima!');
  });

  test('JsCartridgeBridge.toAsciiJsonLiteral escapes Portuguese UTF-8 and emoji losslessly', () {
    const sample = {
      'text':
          'E aí, que bom que você está aqui. A seguinte tem um estilo natural que não precisa de muito para conquistar quem escuta. Panic! At The Disco começa. 🎧',
    };
    final literal = JsCartridgeBridge.toAsciiJsonLiteral(sample);
    for (var i = 0; i < literal.length; i++) {
      expect(
        literal.codeUnitAt(i),
        lessThanOrEqualTo(0x7F),
        reason: 'Expected pure 7-bit ASCII at index $i',
      );
    }
    expect(jsonDecode(literal), equals(sample));
  });

  testWidgets('TrackRow and SongRow render DJArtworkAvatar for narration tracks', (tester) async {
    final engine = _FakePlaybackEngine();
    final audio = WispAudioHandler(engine: engine);
    final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
    addTearDown(() {
      coordinator.dispose();
      audio.dispose();
    });

    final narrationTrack = GenericSong(
      id: 'wisp:dj:42',
      source: 'spotify',
      title: 'DJ is speaking',
      artists: [
        GenericSimpleArtist(
          id: 'spotify_dj',
          source: 'spotify',
          name: 'Spotify DJ',
          thumbnailUrl: '',
        ),
      ],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
      isNarration: true,
      narrationText: 'Próxima faixa chegando!',
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WispAudioHandler>.value(value: audio),
          ChangeNotifierProvider<PlaybackCoordinator>.value(value: coordinator),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TrackRow(track: narrationTrack),
                SongRow(song: narrationTrack),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(DJArtworkAvatar), findsNWidgets(2));
  });

  testWidgets('DJView suggestions are uncapped in width and tightly spaced above input row', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const longSuggestion =
        'Something upbeat with warm synths, funky basslines, and late-night driving energy';
    final engine = _FakePlaybackEngine();
    final audio = WispAudioHandler(engine: engine);
    final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
    final habits = _UnlockedHabitsService();
    final djController = _StubSuggestionsDJController(
      habits: habits,
      caps: const DJCapabilities(
        available: true,
        providerId: 'test',
        displayName: 'Test DJ',
        supportsPrompts: true,
        supportsVibeSwitch: true,
        supportsCommentary: false,
        suggestions: [longSuggestion, 'Chill'],
      ),
    );
    addTearDown(() {
      djController.dispose();
      coordinator.dispose();
      audio.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<DJSessionController>.value(value: djController),
          ChangeNotifierProvider<ListeningHabitsService>.value(value: habits),
          ChangeNotifierProvider<WispAudioHandler>.value(value: audio),
          ChangeNotifierProvider<PlaybackCoordinator>.value(value: coordinator),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DJView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final suggestionButton = find.ancestor(
      of: find.text(longSuggestion),
      matching: find.byType(GenericElevatedButton),
    );
    expect(suggestionButton, findsOneWidget);

    final buttonRect = tester.getRect(suggestionButton);
    final inputRect = tester.getRect(find.byType(TextField));

    // Old 5-column desktop cap on 1280px width was ~(1280 - 32 - 24) / 5 = 244.8px
    expect(buttonRect.width, greaterThan(300.0));
    // Old CardRail added ~20px dead gap; new gap is 8px (+ up to 4px alignment diff for 40px vs 48px)
    final verticalGap = inputRect.top - buttonRect.bottom;
    expect(verticalGap, lessThanOrEqualTo(12.0));
  });

  test('LyricsCartridge skips fetching and returns fetched-empty state for narration tracks', () async {
    final lyricsCartridge = LyricsCartridge();
    addTearDown(lyricsCartridge.dispose);

    final narrationTrack = GenericSong(
      id: 'wisp:dj:99',
      source: 'spotify',
      title: 'DJ is speaking',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
      isNarration: true,
      narrationText: 'Agora vamos ouvir um clássico.',
    );

    final state = lyricsCartridge.getState(narrationTrack, LyricsSyncMode.word);
    expect(state.isLoading, isFalse);
    expect(state.hasFetched, isTrue);
    expect(state.lyrics, isNull);
    expect(state.error, isNull);

    await lyricsCartridge.ensureLyrics(narrationTrack, LyricsSyncMode.word);
    final afterState =
        lyricsCartridge.getState(narrationTrack, LyricsSyncMode.word);
    expect(afterState.isLoading, isFalse);
    expect(afterState.hasFetched, isTrue);
    expect(afterState.lyrics, isNull);
  });

  testWidgets('FullPlayerLyricsView shows DJ narration transcript without loading or "No lyrics found"', (tester) async {
    final engine = _FakePlaybackEngine();
    final audio = WispAudioHandler(engine: engine);
    final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
    final lyricsCartridge = LyricsCartridge();
    final prefs = PreferencesProvider();
    addTearDown(() {
      prefs.dispose();
      lyricsCartridge.dispose();
      coordinator.dispose();
      audio.dispose();
    });

    final narrationTrack = GenericSong(
      id: 'wisp:dj:101',
      source: 'spotify',
      title: 'DJ is speaking',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
      isNarration: true,
      narrationText: 'Preparando uma vibe bem tranquila agora.',
    );
    await audio.setQueue([narrationTrack], startIndex: 0, play: false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WispAudioHandler>.value(value: audio),
          ChangeNotifierProvider<PlaybackCoordinator>.value(value: coordinator),
          ChangeNotifierProvider<LyricsCartridge>.value(value: lyricsCartridge),
          ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: FullPlayerLyricsSection(
              player: audio,
              lyricsCartridge: lyricsCartridge,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Preparando uma vibe bem tranquila agora.'), findsOneWidget);
    expect(find.text('No lyrics found'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Skip speech'), findsOneWidget);
  });

  testWidgets('FullPlayerLyricsSection Skip speech advances past narration to next music track', (tester) async {
    final engine = _FakePlaybackEngine();
    final audio = WispAudioHandler(engine: engine);
    final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
    final lyricsCartridge = LyricsCartridge();
    final prefs = PreferencesProvider();
    addTearDown(() {
      prefs.dispose();
      lyricsCartridge.dispose();
      coordinator.dispose();
      audio.dispose();
    });

    final narrationTrack = GenericSong(
      id: 'wisp:dj:201',
      source: 'spotify',
      title: 'DJ is speaking',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
      isNarration: true,
      narrationText: 'Próxima faixa chegando.',
    );
    final musicTrack = GenericSong(
      id: 'track_202',
      source: 'spotify',
      title: 'Real Song',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 200,
    );
    await audio.setQueue([narrationTrack, musicTrack], startIndex: 0, play: false);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WispAudioHandler>.value(value: audio),
          ChangeNotifierProvider<PlaybackCoordinator>.value(value: coordinator),
          ChangeNotifierProvider<LyricsCartridge>.value(value: lyricsCartridge),
          ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: FullPlayerLyricsSection(
              player: audio,
              lyricsCartridge: lyricsCartridge,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Skip speech'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(audio.currentTrack?.id, equals('track_202'));
  });

  testWidgets('EntityContextMenus.showTrackMenu shows DJ actions only for narration tracks', (tester) async {
    final engine = _FakePlaybackEngine();
    final audio = WispAudioHandler(engine: engine);
    final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
    final prefs = PreferencesProvider();
    addTearDown(() {
      prefs.dispose();
      coordinator.dispose();
      audio.dispose();
    });

    final narrationTrack = GenericSong(
      id: 'wisp:dj:301',
      source: 'spotify',
      title: 'DJ is speaking',
      artists: [
        GenericSimpleArtist(
          id: 'spotify_dj',
          source: 'spotify',
          name: 'Spotify DJ',
          thumbnailUrl: '',
        ),
      ],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 0,
      isNarration: true,
      narrationText: 'Falando agora.',
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WispAudioHandler>.value(value: audio),
          ChangeNotifierProvider<PlaybackCoordinator>.value(value: coordinator),
          ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => EntityContextMenus.showTrackMenu(
                  context,
                  track: narrationTrack,
                  globalPosition: const Offset(100, 100),
                ),
                child: const Text('Open Menu'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Menu'));
    await tester.pumpAndSettle();

    expect(find.text('Skip speech'), findsOneWidget);
    expect(find.text('Open DJ'), findsOneWidget);
    expect(find.text('Add to Playlist'), findsNothing);
    expect(find.text('Add to Likes'), findsNothing);
    expect(find.text('Add to Audio Cache'), findsNothing);
    expect(find.text('Go to Artist'), findsNothing);
  });

  testWidgets('ClickableArtistNames disables tap recognizers when enabled is false', (tester) async {
    final artist = GenericSimpleArtist(
      id: 'spotify_dj',
      source: 'spotify',
      name: 'Spotify DJ',
      thumbnailUrl: '',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClickableArtistNames(
            artists: [artist],
            enabled: false,
            style: const TextStyle(color: Colors.white),
          ),
        ),
      ),
    );

    final richText = tester.widget<RichText>(find.byType(RichText));
    final foundSpans = <TextSpan>[];
    void collect(InlineSpan span) {
      if (span is TextSpan) {
        if (span.text == 'Spotify DJ') {
          foundSpans.add(span);
        }
        span.children?.forEach(collect);
      }
    }
    collect(richText.text);
    expect(foundSpans, hasLength(1));
    expect(foundSpans.single.recognizer, isNull);
    expect(foundSpans.single.mouseCursor, SystemMouseCursors.basic);
  });

  test('SharedJsRuntime.globalPolyfillsSource preserves JS unicode escapes verbatim', () {
    const src = SharedJsRuntime.globalPolyfillsSource;
    expect(src, contains(r'/[\u007f-\uffff]/g'));
    expect(src, contains(r"return '\\u' +"));
    expect(src, isNot(contains(r"return '\u' +")));
  });
}
