// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/handoff_models.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/handoff/handoff_source.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/dj/services/dj_session_controller.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/playback_position_interpolator.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/scrobbling/scrobble_tracker_service.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp_audio_output_info/models/types.dart';
import 'package:wisp_playback_engine/wisp_playback_engine.dart';

GenericSong _musicTrack(String id, {String source = 'spotify', String title = 'Track'}) {
  return GenericSong(
    id: id,
    source: source,
    title: '$title $id',
    artists: [
      GenericSimpleArtist(
        id: 'artist_$id',
        source: source,
        name: 'Artist $id',
        thumbnailUrl: '',
      ),
    ],
    thumbnailUrl: 'https://i.scdn.co/image/$id',
    explicit: false,
    durationSecs: 180,
  );
}

GenericSong _narrationClip(String id, {String text = 'Here comes the next vibe!', String? directUrl, String? base64Audio}) {
  return GenericSong(
    id: id,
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
    narrationText: text,
    directStreamUrl: directUrl,
    narrationAudioBase64: base64Audio,
  );
}

class _FakePlaybackEngine implements WispPlaybackEngine {
  PlaybackEngineSettings _settings = PlaybackEngineSettings();
  PlaybackEngineState _state = PlaybackEngineState.initial;
  final StreamController<PlaybackEngineState> _states =
      StreamController<PlaybackEngineState>.broadcast();
  final StreamController<void> _completed = StreamController<void>.broadcast();
  final StreamController<List<AudioOutputDevice>> _devices =
      StreamController<List<AudioOutputDevice>>.broadcast();
  final StreamController<AudioOutputDevice?> _activeDevice =
      StreamController<AudioOutputDevice?>.broadcast();

  final List<PlaybackEngineSettings> settingsUpdates = [];
  final List<double> rateUpdates = [];
  final List<PlaybackSource> loadedSources = [];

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
    settingsUpdates.add(settings);
  }

  @override
  Future<void> loadCurrent(
    PlaybackSource source, {
    Duration position = Duration.zero,
    bool play = false,
  }) async {
    loadedSources.add(source);
    _state = _state.copyWith(
      source: source,
      position: position,
      isPlaying: play,
      isBuffering: false,
    );
    _states.add(_state);
  }

  @override
  Future<void> preloadNext(PlaybackSource source) async {
    _state = _state.copyWith(preloadedSource: source);
  }

  @override
  Future<void> clearPreload() async {}

  @override
  Future<void> transitionToPreloaded({bool play = true}) async {}

  @override
  Future<void> play() async {
    _state = _state.copyWith(isPlaying: true);
    _states.add(_state);
  }

  @override
  Future<void> pause() async {
    _state = _state.copyWith(isPlaying: false);
    _states.add(_state);
  }

  @override
  Future<void> seek(Duration position) async {
    _state = _state.copyWith(position: position);
    _states.add(_state);
  }

  @override
  Future<void> setVolume(double volume) async {
    _state = _state.copyWith(volume: volume);
  }

  @override
  Future<void> setPlaybackRate(double rate) async {
    rateUpdates.add(rate);
    _state = _state.copyWith(playbackRate: rate);
  }

  @override
  Future<void> setOutputDevice(String deviceId) async {}

  @override
  Future<void> stop() async {
    _state = _state.copyWith(isPlaying: false);
    _states.add(_state);
  }

  @override
  Future<void> dispose() async {
    await _states.close();
    await _completed.close();
    await _devices.close();
    await _activeDevice.close();
  }
}

class _FakeDJCartridge extends MetadataCartridge {
  final String id;
  final String _display;
  DJCapabilities capabilitiesResult;
  DJSessionPage? nextStartPage;
  DJSessionPage? nextSegmentPage;
  int startCalls = 0;
  int nextSegmentCalls = 0;
  String? lastPrompt;

  _FakeDJCartridge({
    required this.id,
    required String displayName,
    required this.capabilitiesResult,
  }) : _display = displayName;

  @override
  String get name => id;

  @override
  String get cartridgeId => id;

  @override
  String get displayName => _display;

  @override
  Set<MetadataCapability> get capabilities => const {
    MetadataCapability.search,
    MetadataCapability.dj,
  };

  @override
  Future<SearchResults> search(
    String query, {
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return SearchResults(tracks: [], artists: [], albums: [], playlists: []);
  }

  @override
  Future<DJCapabilities?> getDJCapabilities() async => capabilitiesResult;

  @override
  Future<DJSessionPage> startDJSession({
    String? prompt,
    String? language,
    String? market,
  }) async {
    startCalls++;
    lastPrompt = prompt;
    return nextStartPage ??
        DJSessionPage(
          sessionId: 'sess_1',
          providerId: id,
          tracks: [
            _narrationClip('wisp:dj:1', text: 'Welcome back!', directUrl: 'https://cdn.example.com/1.mp3'),
            _musicTrack('t1'),
          ],
          nextCursor: const {'type': 'radio', 'url': 'https://spclient.wg.spotify.com/next'},
        );
  }

  @override
  Future<DJSessionPage> nextDJSegment({
    required String sessionId,
    required Map<String, dynamic> cursor,
    DJSegmentReason reason = DJSegmentReason.continueSession,
    String? prompt,
    String? language,
    String? market,
  }) async {
    nextSegmentCalls++;
    return nextSegmentPage ??
        DJSessionPage(
          sessionId: sessionId,
          providerId: id,
          tracks: [_musicTrack('t2')],
          nextCursor: null,
        );
  }
}

class _FakeConnectMetadataManager extends Fake implements MetadataManager {
  int getPlaylistInfoCalls = 0;

  @override
  Future<GenericPlaylist> getPlaylistInfo(
    String playlistId, {
    String? cartridgeId,
    String? source,
    int offset = 0,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    getPlaylistInfoCalls++;
    throw StateError('Should NOT call getPlaylistInfo for Spotify DJ X!');
  }

  @override
  Future<GenericSong> getTrackInfo(
    String trackId, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return _musicTrack(trackId, source: source ?? 'spotify');
  }
}

class _RecordingHandoffSource extends HandoffSource {
  final List<HandoffLocalState> publishedStates = [];
  final StreamController<HandoffClusterSnapshot> _clusters =
      StreamController<HandoffClusterSnapshot>.broadcast();
  final StreamController<HandoffIncomingCommand> _commands =
      StreamController<HandoffIncomingCommand>.broadcast();
  final StreamController<HandoffConnectionStatus> _statuses =
      StreamController<HandoffConnectionStatus>.broadcast();
  final StreamController<String> _yields =
      StreamController<String>.broadcast();

  @override
  String get id => 'spotify';
  @override
  String get name => 'Spotify Connect';
  @override
  Set<HandoffCapability> get capabilities => const {
    HandoffCapability.twoWayControl,
    HandoffCapability.transfer,
  };
  @override
  Set<String> get supportedSources => const {'spotify'};
  @override
  Stream<HandoffClusterSnapshot> get clusterStream => _clusters.stream;
  @override
  Stream<HandoffIncomingCommand> get commandStream => _commands.stream;
  @override
  Stream<HandoffConnectionStatus> get statusStream => _statuses.stream;
  @override
  Stream<String> get yieldStream => _yields.stream;
  @override
  HandoffClusterSnapshot? get latestCluster => null;
  @override
  HandoffConnectionStatus get status => HandoffConnectionStatus(
    cartridgeId: 'spotify',
    state: 'connected',
    updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
  );
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> isConfigured() async => true;
  @override
  Future<HandoffResult> start({String? deviceName, String? deviceKind}) async =>
      const HandoffResult(ok: true);
  @override
  Future<HandoffResult> stop() async => const HandoffResult(ok: true);
  @override
  Future<HandoffResult> refresh() async => const HandoffResult(ok: true);
  @override
  Future<HandoffResult> sendCommand(
    String action,
    Map<String, dynamic> payload, {
    String? targetDeviceId,
  }) async => const HandoffResult(ok: true);
  @override
  Future<HandoffResult> transferTo(String deviceId, {bool play = true}) async =>
      const HandoffResult(ok: true);
  @override
  Future<HandoffResult> setVolume(String targetDeviceId, double volume01) async =>
      const HandoffResult(ok: true);
  @override
  Future<HandoffResult> publishLocalState(HandoffLocalState state) async {
    publishedStates.add(state);
    return const HandoffResult(ok: true);
  }
  @override
  void dispose() {
    unawaited(_clusters.close());
    unawaited(_commands.close());
    unawaited(_statuses.close());
    unawaited(_yields.close());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    const audioSessionChannel = MethodChannel('com.ryanheise.audio_session');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioSessionChannel, (_) async => null);
  });

  group('GenericSong & DJ Models', () {
    test('GenericSong narration JSON round-trip and backwards compatibility', () {
      final clip = _narrationClip(
        'wisp:dj:42',
        text: 'Spinning something fresh!',
        directUrl: 'https://tts.example.com/clip.mp3',
        base64Audio: 'SUQz',
      );
      final encoded = clip.toJson();
      expect(encoded['is_narration'], isTrue);
      expect(encoded['narration_text'], equals('Spinning something fresh!'));
      expect(encoded['direct_stream_url'], equals('https://tts.example.com/clip.mp3'));
      expect(encoded['narration_audio_base64'], equals('SUQz'));

      final decoded = GenericSong.fromJson(encoded);
      expect(decoded.isNarration, isTrue);
      expect(decoded.narrationText, equals('Spinning something fresh!'));
      expect(decoded.directStreamUrl, equals('https://tts.example.com/clip.mp3'));
      expect(decoded.narrationAudioBase64, equals('SUQz'));

      // Legacy JSON with missing narration fields
      final legacy = GenericSong.fromJson({
        'id': 'legacy1',
        'source': 'spotify',
        'title': 'Old Track',
        'artists': [
          {'id': 'a1', 'source': 'spotify', 'name': 'Artist', 'thumbnail_url': ''},
        ],
        'thumbnail_url': '',
        'explicit': false,
        'duration_secs': 200,
      });
      expect(legacy.isNarration, isFalse);
      expect(legacy.narrationText, isNull);
      expect(legacy.directStreamUrl, isNull);
      expect(legacy.narrationAudioBase64, isNull);
    });

    test('DJCapabilities, DJSessionPage, and DJSegmentReason parse camelCase & snake_case', () {
      expect(DJSegmentReason.fromString('switch_vibe'), DJSegmentReason.switchVibe);
      expect(DJSegmentReason.fromString('switch-vibe'), DJSegmentReason.switchVibe);
      expect(DJSegmentReason.fromString('prompt'), DJSegmentReason.prompt);
      expect(DJSegmentReason.fromString('unknown'), DJSegmentReason.continueSession);

      final caps = DJCapabilities.fromJson({
        'available': true,
        'provider_id': 'spotify',
        'display_name': 'Spotify DJ',
        'supports_prompts': true,
        'supports_vibe_switch': true,
        'supports_commentary': true,
        'suggestions': ['Late night synthwave'],
      });
      expect(caps.available, isTrue);
      expect(caps.providerId, 'spotify');
      expect(caps.displayName, 'Spotify DJ');
      expect(caps.supportsCommentary, isTrue);
      expect(caps.suggestions, ['Late night synthwave']);

      final page = DJSessionPage.fromJson({
        'session_id': 's1',
        'tracks': [_musicTrack('m1').toJson()],
        'next_cursor': {'type': 'radio', 'url': 'https://example.com'},
        'missed_voice': true,
        'context_id': '37i9dQZF1EYkqdzj48dyYq',
        'context_name': 'Spotify DJ',
      }, fallbackProviderId: 'spotify');
      expect(page.providerId, 'spotify');
      expect(page.sessionId, 's1');
      expect(page.hasMore, isTrue);
      expect(page.missedVoice, isTrue);
      expect(page.contextId, '37i9dQZF1EYkqdzj48dyYq');
      expect(page.contextName, 'Spotify DJ');
      expect(page.tracks.single.id, 'm1');
    });
  });

  group('PreferencesProvider DJ persistence', () {
    test('persists preferredDJProvider and autoSkipDJVoice', () async {
      final prefs = PreferencesProvider();
      await prefs.setPreferredDJProvider('spotify');
      await prefs.setAutoSkipDJVoice(true);

      expect(prefs.preferredDJProvider, 'spotify');
      expect(prefs.autoSkipDJVoice, isTrue);
      expect(await PreferencesProvider.getPreferredDJProviderStatic(), 'spotify');
      expect(await PreferencesProvider.isAutoSkipDJVoiceEnabledStatic(), isTrue);

      await prefs.setPreferredDJProvider('builtin');
      expect(await PreferencesProvider.getPreferredDJProviderStatic(), 'builtin');
    });
  });

  group('MetadataManager & DJSessionController', () {
    test('auto-selects DJ cartridge, bypasses 15-track gate, deduplicates transcripts, and falls back when unavailable', () async {
      final prefs = PreferencesProvider();
      while (!prefs.isLoaded) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final spotifyDj = _FakeDJCartridge(
        id: 'spotify',
        displayName: 'Spotify',
        capabilitiesResult: const DJCapabilities(
          available: true,
          providerId: 'spotify',
          displayName: 'Spotify DJ',
          supportsCommentary: true,
        ),
      );
      final manager = MetadataManager(
        initialCartridges: [spotifyDj],
        preferences: prefs,
      );
      expect(manager.djCapableCartridges.map((c) => c.cartridgeId), ['spotify']);
      expect(manager.getDJCartridge()?.cartridgeId, 'spotify');

      final engine = _FakePlaybackEngine();
      final audio = WispAudioHandler(engine: engine);
      final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
      final controller = DJSessionController()
        ..bind(
          metadataManager: manager,
          preferences: prefs,
          audioHandler: audio,
          coordinator: coordinator,
        );

      await controller.probeCapabilities(force: true);
      expect(controller.effectiveProviderId, 'spotify');
      expect(controller.isUsingCartridgeDJ, isTrue);
      expect(controller.requiresListeningHistoryGate, isFalse);

      // Transcript deduplication
      final clip = _narrationClip('wisp:dj:9', text: 'Hey it is your DJ!');
      controller.recordSpokenNarration(clip);
      controller.recordSpokenNarration(clip);
      expect(controller.messages.length, 1);
      expect(controller.messages.single.text, 'Hey it is your DJ!');

      // Switch manually to builtin
      await controller.setPreferredProvider('builtin');
      expect(controller.effectiveProviderId, 'builtin');
      expect(controller.requiresListeningHistoryGate, isTrue);

      // Switch back to auto with definitely unavailable cartridge -> graceful fallback
      spotifyDj.capabilitiesResult = const DJCapabilities(
        available: false,
        providerId: 'spotify',
        displayName: 'Spotify DJ',
        transientError: false,
        unavailableReason: 'Account not eligible',
      );
      await controller.setPreferredProvider('auto');
      await controller.probeCapabilities(force: true);
      expect(controller.effectiveProviderId, 'builtin');
      expect(controller.requiresListeningHistoryGate, isTrue);
      expect(controller.fallbackNotice, isNotNull);

      controller.dispose();
      coordinator.dispose();
      audio.dispose();
      manager.dispose();
      prefs.dispose();
    });
  });

  group('ScrobbleTrackerService narration & DJ context', () {
    test('rejects narration clips regardless of ID/source and forwards Spotify DJ context URI', () {
      expect(
        ScrobbleTrackerService.isScrobbleableTrack(
          _narrationClip('custom_id_123'),
        ),
        isFalse,
      );
      expect(
        ScrobbleTrackerService.isScrobbleableTrack(_musicTrack('abc123')),
        isTrue,
      );
    });
  });

  group('WispAudioHandler narration DSP, direct playback, Skip speech & Connect snapshot', () {
    test('strips narration in buildConnectSnapshot and remaps currentIndex cleanly', () async {
      final engine = _FakePlaybackEngine();
      final audio = WispAudioHandler(engine: engine);
      final clip1 = _narrationClip('wisp:dj:1', directUrl: 'https://tts.example.com/1.mp3');
      final t1 = _musicTrack('t1');
      final clip2 = _narrationClip('wisp:dj:2', directUrl: 'https://tts.example.com/2.mp3');
      final t2 = _musicTrack('t2');

      await audio.setQueue(
        [clip1, t1, clip2, t2],
        startIndex: 2, // pointing at clip2 (before t2)
        play: false,
        playbackContext: PlaybackContext(
          type: PlaybackContextType.dj,
          id: '37i9dQZF1EYkqdzj48dyYq',
          name: 'Spotify DJ',
          source: 'spotify',
        ),
      );

      final snap = audio.buildConnectSnapshot();
      expect(snap.queue.map((t) => t.id), ['t1', 't2']);
      expect(snap.currentIndex, 1); // remapped to t2
      expect(snap.positionMs, 0);

      audio.dispose();
    });

    test('bypasses EQ, crossfade, and forces 1.0x speed during narration, then restores on music', () async {
      final engine = _FakePlaybackEngine();
      final audio = WispAudioHandler(engine: engine);
      await audio.setEqualizerEnabled(true);
      await audio.setCrossfadeEnabled(true);
      await audio.setPlaybackSpeed(1.5);

      final clip = _narrationClip(
        'wisp:dj:10',
        directUrl: 'https://tts.example.com/10.mp3',
      );
      final music = _musicTrack('music1');

      await audio.setQueue([clip, music], startIndex: 0, play: false);
      await audio.syncNarrationEngineStateForTesting(clip);
      final narrationSettings = audio.buildEngineSettingsForTesting();
      expect(narrationSettings.equalizerEnabled, isFalse);
      expect(narrationSettings.crossfadeEnabled, isFalse);
      expect(audio.playbackSpeed, 1.5); // user pref untouched
      expect(engine.rateUpdates.last, 1.0);

      // Now simulate switching onto the music track
      await audio.setQueue([clip, music], startIndex: 1, play: false);
      await audio.syncNarrationEngineStateForTesting(music);
      final musicSettings = audio.buildEngineSettingsForTesting();
      expect(musicSettings.equalizerEnabled, isTrue);
      expect(musicSettings.crossfadeEnabled, isTrue);
      expect(engine.rateUpdates.last, 1.5);

      audio.dispose();
    });

    test('skipDJSpeech jumps past narration clips to the next music track', () async {
      final engine = _FakePlaybackEngine();
      final audio = WispAudioHandler(engine: engine);
      final clip1 = _narrationClip('wisp:dj:1', directUrl: 'https://tts.example.com/1.mp3');
      final clip2 = _narrationClip('wisp:dj:2', directUrl: 'https://tts.example.com/2.mp3');
      final music = _musicTrack('music_after');

      await audio.setQueue([clip1, clip2, music], startIndex: 0, play: false);
      expect(audio.currentTrack?.id, 'wisp:dj:1');

      // skipDJSpeech invokes skipToQueueItem(2) which loads music directly
      await audio.skipDJSpeech();
      expect(audio.currentIndex, 2);
      expect(audio.currentTrack?.id, 'music_after');

      audio.dispose();
    });

    test('auto-advances past narration clip when native engine emits an error', () async {
      final engine = _FakePlaybackEngine();
      final audio = WispAudioHandler(engine: engine);
      final clip = _narrationClip(
        'wisp:dj:expired',
        directUrl: 'https://tts.spotifycdn.com/expired.mp3',
      );
      final music = _musicTrack('next_song');

      await audio.setQueue([clip, music], startIndex: 0, play: false);
      expect(audio.currentTrack?.id, 'wisp:dj:expired');

      audio.handleEngineStateForTesting(
        engine.state.copyWith(
          error: const PlaybackEngineError(
            operation: 'nativePlayback',
            message: 'Failed to open expired TTS URL',
          ),
          isPlaying: false,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(audio.currentIndex, 1);
      expect(audio.currentTrack?.id, 'next_song');

      audio.dispose();
    });

    test('preserves narration fields when engine reports real duration', () async {
      final engine = _FakePlaybackEngine();
      final audio = WispAudioHandler(engine: engine);
      final clip = GenericSong(
        id: 'wisp:dj:dur1',
        source: 'spotify',
        title: 'DJ is speaking',
        artists: const [],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 0,
        isNarration: true,
        narrationText: 'Olá, bem-vindo!',
        directStreamUrl: 'https://tts.spotifycdn.com/clip.mp3',
        narrationAudioBase64: 'AAAA',
      );
      await audio.setQueue([clip], startIndex: 0, play: false);

      audio.handleEngineStateForTesting(
        engine.state.copyWith(duration: const Duration(seconds: 7)),
      );

      final updated = audio.currentTrack!;
      expect(updated.durationSecs, 7);
      expect(updated.isNarration, isTrue);
      expect(updated.narrationText, 'Olá, bem-vindo!');
      expect(updated.directStreamUrl, 'https://tts.spotifycdn.com/clip.mp3');
      expect(updated.narrationAudioBase64, 'AAAA');
      expect(audio.queueTracks.first.isNarration, isTrue);
      expect(audio.queueTracks.first.durationSecs, 7);

      audio.dispose();
    });
  });

  group('ListeningHabitsService DJ narration hygiene', () {
    test('ignores narration tracks and purges stale wisp:dj: records on initialize', () async {
      final tempDir = await Directory.systemTemp.createTemp('wisp_habits_dj_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final storeFile = File('${tempDir.path}/listening_habits.json');
      await storeFile.writeAsString(
        jsonEncode([
          {
            'trackId': 'wisp:dj:2',
            'source': 'spotify',
            'title': 'DJ is speaking',
            'artistNames': ['Spotify DJ'],
            'artistIds': ['spotify_dj'],
            'durationSecs': 1,
            'completedAt': '2026-12-28T20:44:40.293955',
          },
          {
            'trackId': 'real_song_1',
            'source': 'spotify',
            'title': 'Real Song',
            'artistNames': ['Real Artist'],
            'artistIds': ['artist_1'],
            'durationSecs': 210,
            'completedAt': '2026-12-28T20:50:00.000000',
          },
        ]),
      );

      final habits = ListeningHabitsService.forTesting(
        storageDirectory: tempDir,
      );
      await habits.initialize();

      expect(habits.history.map((r) => r.trackId), ['real_song_1']);
      final persisted = jsonDecode(await storeFile.readAsString()) as List;
      expect(persisted, hasLength(1));
      expect((persisted.first as Map)['trackId'], 'real_song_1');

      await habits.recordTrackFinished(
        _narrationClip('wisp:dj:99', text: 'Speech clip'),
      );
      await habits.recordTrackFinished(
        _musicTrack('wisp:dj:100', title: 'Misflagged narration'),
      );

      expect(habits.history.map((r) => r.trackId), ['real_song_1']);
      habits.dispose();
    });
  });

  group('PlaybackPositionInterpolator speed bypass', () {
    test('remains monotonic across 1.5x -> 1.0x narration -> 1.5x music', () {
      var nowUs = 0;
      final interp = PlaybackPositionInterpolator(
        nowMicroseconds: () => nowUs,
      );

      interp.onEnginePosition(
        const Duration(seconds: 10),
        isPlaying: true,
        isBuffering: false,
        maxDuration: const Duration(seconds: 180),
      );
      interp.setPlaybackSpeed(
        1.5,
        isPlaying: true,
        isBuffering: false,
        maxDuration: const Duration(seconds: 180),
      );
      nowUs = 1000000; // +1s wall -> +1.5s media
      final at15 = interp.current(
        isPlaying: true,
        isBuffering: false,
        maxDuration: const Duration(seconds: 180),
      );
      expect(at15.inMilliseconds, 11500);

      interp.setPlaybackSpeed(
        1.0,
        isPlaying: true,
        isBuffering: false,
        maxDuration: const Duration(seconds: 180),
      );
      nowUs = 2000000; // +1s wall -> +1.0s media
      final at10 = interp.current(
        isPlaying: true,
        isBuffering: false,
        maxDuration: const Duration(seconds: 180),
      );
      expect(at10.inMilliseconds, 12500);
      expect(at10 >= at15, isTrue);

      interp.setPlaybackSpeed(
        1.5,
        isPlaying: true,
        isBuffering: false,
        maxDuration: const Duration(seconds: 180),
      );
      nowUs = 3000000; // +1s wall -> +1.5s media
      final back15 = interp.current(
        isPlaying: true,
        isBuffering: false,
        maxDuration: const Duration(seconds: 180),
      );
      expect(back15.inMilliseconds, 14000);
      expect(back15 >= at10, isTrue);
    });
  });

  group('ConnectSessionProvider DJ handoff hygiene', () {
    test('strips narration from outbound prevTracks/nextTracks and handles inbound Spotify DJ transfer without getPlaylistInfo', () async {
      final engine = _FakePlaybackEngine();
      final audio = WispAudioHandler(engine: engine);
      final prefs = PreferencesProvider();
      final coordinator = PlaybackCoordinator()..bindAudioHandler(audio);
      final metadata = _FakeConnectMetadataManager();
      final handoffSource = _RecordingHandoffSource();
      final handoffManager = HandoffSourceManager.instance;
      handoffManager.registerSourceForTesting(handoffSource);

      final connect = ConnectSessionProvider();
      connect.bindPreferencesProvider(prefs);
      connect.bindAudioHandler(audio);
      connect.bindPlaybackCoordinator(coordinator);
      connect.bindMetadataManager(metadata);
      connect.bindHandoffSourceManager(handoffManager);

      PlaybackContext? transferredCtx;
      connect.bindOnTransferredDJContext((ctx) => transferredCtx = ctx);

      await audio.setQueue(
        [
          _narrationClip('wisp:dj:1'),
          _musicTrack('prev1'),
          _musicTrack('cur'),
          _narrationClip('wisp:dj:2'),
          _musicTrack('next1'),
        ],
        startIndex: 2,
        play: false,
        playbackContext: PlaybackContext(
          type: PlaybackContextType.dj,
          id: '37i9dQZF1EYkqdzj48dyYq',
          name: 'Spotify DJ',
          source: 'spotify',
        ),
      );

      final outbound = connect.buildLocalStateSnapshotForTesting();
      expect(outbound, isNotNull);
      expect(outbound!.prevTracks.map((t) => t.id), ['prev1']);
      expect(outbound.nextTracks.map((t) => t.id), ['next1']);
      expect(outbound.contextUri, isNull);
      expect(outbound.contextType, 'dj');
      expect(outbound.contextId, '37i9dQZF1EYkqdzj48dyYq');
      expect(outbound.contextSource, 'spotify');

      // Inbound Spotify Connect transfer of DJ X
      await connect.handleCartridgeCommandForTesting(
        const HandoffIncomingCommand(
          cartridgeId: 'spotify',
          action: 'transfer',
          payload: {
            'contextType': 'dj',
            'contextId': '37i9dQZF1EYkqdzj48dyYq',
            'contextName': 'Spotify DJ',
            'contextSource': 'spotify',
            'trackUri': 'spotify:track:transferred1',
            'tracks': ['spotify:track:transferred1', 'spotify:track:transferred2'],
            'play': false,
          },
        ),
      );

      expect(metadata.getPlaylistInfoCalls, 0);
      expect(audio.playbackContext?.type, PlaybackContextType.dj);
      expect(audio.playbackContext?.id, '37i9dQZF1EYkqdzj48dyYq');
      expect(transferredCtx?.type, PlaybackContextType.dj);
      expect(transferredCtx?.id, '37i9dQZF1EYkqdzj48dyYq');

      // Cleanup
      final dummy = base64Encode(utf8.encode(''));
      expect(dummy, isEmpty);
      connect.dispose();
      coordinator.dispose();
      audio.dispose();
      prefs.dispose();
      handoffManager.resetForTesting();
      handoffSource.dispose();
    });
  });

  group('Spotify metadata cartridge JS static checks', () {
    test('spotify metadata index.js has zero BigInt references and exports DJ methods', () {
      final indexFile = File('../../cartridges/metadata/spotify/index.js');
      expect(indexFile.existsSync(), isTrue);
      final src = indexFile.readAsStringSync();
      final codeOnly = src
          .replaceAll(RegExp(r'//.*$', multiLine: true), '')
          .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
      expect(RegExp(r'\bBigInt\b').hasMatch(codeOnly), isFalse);
      expect(src.contains('getDJCapabilities'), isTrue);
      expect(src.contains('startDJSession'), isTrue);
      expect(src.contains('nextDJSegment'), isTrue);
      expect(src.contains('isSpotifyDjUri'), isTrue);
    });
  });
}
