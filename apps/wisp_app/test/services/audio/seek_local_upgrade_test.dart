// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp_audio_output_info/models/types.dart';
import 'package:wisp_playback_engine/wisp_playback_engine.dart';

class _FakePlaybackEngine implements WispPlaybackEngine {
  PlaybackEngineState _state = PlaybackEngineState.initial;
  final _states = StreamController<PlaybackEngineState>.broadcast();
  final _completed = StreamController<void>.broadcast();
  final _outputDevices = StreamController<List<AudioOutputDevice>>.broadcast();
  final _activeOutputDevice = StreamController<AudioOutputDevice?>.broadcast();

  final List<({PlaybackSource source, Duration position, bool play})>
  loadCurrentCalls = [];
  final List<Duration> seekCalls = [];

  void setEngineState(PlaybackEngineState next) {
    _state = next;
    _states.add(next);
  }

  @override
  PlaybackEngineSettings get settings => PlaybackEngineSettings();

  @override
  PlaybackEngineState get state => _state;

  @override
  Stream<PlaybackEngineState> get states => _states.stream;

  @override
  Stream<void> get completed => _completed.stream;

  @override
  Stream<List<AudioOutputDevice>> get outputDevices => _outputDevices.stream;

  @override
  Stream<AudioOutputDevice?> get activeOutputDevice =>
      _activeOutputDevice.stream;

  @override
  Future<void> updateSettings(PlaybackEngineSettings settings) async {}

  @override
  Future<void> loadCurrent(
    PlaybackSource source, {
    Duration position = Duration.zero,
    bool play = false,
  }) async {
    loadCurrentCalls.add((source: source, position: position, play: play));
    _state = _state.copyWith(
      source: source,
      position: position,
      isPlaying: play,
      isBuffering: false,
    );
    _states.add(_state);
  }

  @override
  Future<void> preloadNext(PlaybackSource source) async {}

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
    seekCalls.add(position);
    _state = _state.copyWith(position: position);
    _states.add(_state);
  }

  @override
  Future<void> setVolume(double volume) async {
    _state = _state.copyWith(volume: volume);
  }

  @override
  Future<void> setPlaybackRate(double rate) async {
    _state = _state.copyWith(playbackRate: rate);
  }

  @override
  Future<void> setOutputDevice(String deviceId) async {}

  @override
  Future<void> stop() async {
    _state = PlaybackEngineState.initial;
    _states.add(_state);
  }

  @override
  Future<void> dispose() async {
    await _states.close();
    await _completed.close();
    await _outputDevices.close();
    await _activeOutputDevice.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('wisp_seek_upgrade_test_');
    SharedPreferences.setMockInitialValues({});
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async => tempDir.path);
    const connectivityChannel = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(connectivityChannel, (call) async {
          if (call.method == 'check') return ['wifi'];
          return null;
        });
    const sessionChannel = MethodChannel('com.ryanheise.audio_session');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(sessionChannel, (call) async => null);

    AudioStorageService.instance.resetForTesting();
    await AudioStorageService.instance.initialize(
      supportDirectory: tempDir,
      cacheDirectory: tempDir,
    );
    await AudioCacheManager.instance.setNetworkOnlyMode(false);
  });

  tearDownAll(() async {
    await AudioCacheManager.instance.setNetworkOnlyMode(false);
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  GenericSong buildTrack(String id) => GenericSong(
    id: id,
    source: 'spotify',
    title: 'Track $id',
    artists: [
      GenericSimpleArtist(
        id: 'a1',
        source: 'spotify',
        name: 'Artist',
        thumbnailUrl: '',
      ),
    ],
    thumbnailUrl: '',
    explicit: false,
    durationSecs: 240,
  );

  Future<String> registerCachedFile(String trackId) async {
    final partPath = p.join(tempDir.path, '$trackId.part');
    final finalPath = p.join(tempDir.path, '$trackId.flac');
    File(partPath).writeAsBytesSync([0x66, 0x4c, 0x61, 0x43, 1, 2, 3, 4]);
    await AudioStorageService.instance.registerCompletedDownload(
      trackId: trackId,
      videoId: '${trackId}_vid',
      tempPartPath: partPath,
      finalFilePath: finalPath,
      trackTitle: 'Track $trackId',
      artistName: 'Artist',
      isUserDownload: false,
    );
    return finalPath;
  }

  test(
    'upgrades active loopback proxy stream to cached local file on seek, then seeks directly',
    () async {
      final engine = _FakePlaybackEngine();
      final handler = WispAudioHandler(engine: engine);
      addTearDown(handler.dispose);

      // Let async _init settle enough to attach listeners safely.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final track = buildTrack('upgrade_seek_1');
      await handler.setQueue([track], play: false);
      final proxySource = PlaybackSource(
        uri: Uri.parse(
          'http://127.0.0.1:45678/stream?trackId=${track.id}&videoId=${track.id}_vid',
        ),
        expectedDuration: const Duration(seconds: 240),
        debugLabel: track.title,
      );
      final playingState = PlaybackEngineState(
        isPlaying: true,
        isBuffering: false,
        position: const Duration(seconds: 5),
        bufferedPosition: const Duration(seconds: 15),
        duration: const Duration(seconds: 240),
        volume: 1.0,
        source: proxySource,
      );
      engine.setEngineState(playingState);
      handler.handleEngineStateForTesting(playingState);

      final cachedPath = await registerCachedFile(track.id);
      const target1 = Duration(seconds: 120);
      await handler.seek(target1);

      expect(engine.loadCurrentCalls, hasLength(1));
      expect(engine.loadCurrentCalls.single.source.uri, equals(Uri.file(cachedPath)));
      expect(engine.loadCurrentCalls.single.position, equals(target1));
      expect(engine.loadCurrentCalls.single.play, isTrue);
      expect(engine.seekCalls, isEmpty);

      // Second seek is already on file:// so it should call engine.seek directly.
      const target2 = Duration(seconds: 180);
      await handler.seek(target2);

      expect(engine.loadCurrentCalls, hasLength(1));
      expect(engine.seekCalls, equals([target2]));
    },
  );

  test('preserves paused state when upgrading loopback proxy stream on seek', () async {
    final engine = _FakePlaybackEngine();
    final handler = WispAudioHandler(engine: engine);
    addTearDown(handler.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final track = buildTrack('upgrade_seek_paused');
    await handler.setQueue([track], play: false);
    final proxySource = PlaybackSource(
      uri: Uri.parse(
        'http://127.0.0.1:45678/stream?trackId=${track.id}&videoId=${track.id}_vid',
      ),
      expectedDuration: const Duration(seconds: 240),
      debugLabel: track.title,
    );
    final pausedState = PlaybackEngineState(
      isPlaying: false,
      isBuffering: false,
      position: const Duration(seconds: 5),
      bufferedPosition: const Duration(seconds: 15),
      duration: const Duration(seconds: 240),
      volume: 1.0,
      source: proxySource,
    );
    engine.setEngineState(pausedState);
    handler.handleEngineStateForTesting(pausedState);

    final cachedPath = await registerCachedFile(track.id);
    const target = Duration(seconds: 90);
    await handler.seek(target);

    expect(engine.loadCurrentCalls, hasLength(1));
    expect(engine.loadCurrentCalls.single.source.uri, equals(Uri.file(cachedPath)));
    expect(engine.loadCurrentCalls.single.position, equals(target));
    expect(engine.loadCurrentCalls.single.play, isFalse);
    expect(engine.seekCalls, isEmpty);
  });

  test('falls back to direct engine.seek when uncached or in networkOnlyMode', () async {
    final engine = _FakePlaybackEngine();
    final handler = WispAudioHandler(engine: engine);
    addTearDown(handler.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final track = buildTrack('upgrade_seek_uncached');
    await handler.setQueue([track], play: false);
    final proxySource = PlaybackSource(
      uri: Uri.parse(
        'http://127.0.0.1:45678/stream?trackId=${track.id}&videoId=${track.id}_vid',
      ),
      expectedDuration: const Duration(seconds: 240),
      debugLabel: track.title,
    );
    final state = PlaybackEngineState(
      isPlaying: true,
      isBuffering: false,
      position: const Duration(seconds: 5),
      bufferedPosition: const Duration(seconds: 15),
      duration: const Duration(seconds: 240),
      volume: 1.0,
      source: proxySource,
    );
    engine.setEngineState(state);
    handler.handleEngineStateForTesting(state);

    // Uncached -> direct seek
    await handler.seek(const Duration(seconds: 60));
    expect(engine.loadCurrentCalls, isEmpty);
    expect(engine.seekCalls, equals([const Duration(seconds: 60)]));

    // Cached but networkOnlyMode enabled -> direct seek
    await registerCachedFile(track.id);
    await AudioCacheManager.instance.setNetworkOnlyMode(true);
    try {
      await handler.seek(const Duration(seconds: 95));
      expect(engine.loadCurrentCalls, isEmpty);
      expect(
        engine.seekCalls,
        equals([const Duration(seconds: 60), const Duration(seconds: 95)]),
      );
    } finally {
      await AudioCacheManager.instance.setNetworkOnlyMode(false);
    }
  });
}
