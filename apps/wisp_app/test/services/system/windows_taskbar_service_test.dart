// Copyright © 2026 wizeshi

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/windows_taskbar_service.dart';

GenericSong _makeSong(
  String id, {
  String source = 'spotify',
  bool isNarration = false,
}) {
  return GenericSong(
    id: id,
    source: source,
    title: 'Track $id',
    artists: [
      GenericSimpleArtist(
        id: 'artist1',
        source: source,
        name: 'Artist',
        thumbnailUrl: '',
      ),
    ],
    thumbnailUrl: '',
    explicit: false,
    durationSecs: 180,
    isNarration: isNarration,
  );
}

class _FakeAudioHandler extends Fake with ChangeNotifier implements WispAudioHandler {
  GenericSong? _track;
  List<GenericSong> _queue = const [];
  bool _playing = false;

  @override
  GenericSong? get currentTrack => _track;

  @override
  List<GenericSong> get queueTracks => _queue;

  @override
  bool get isPlaying => _playing;

  void setTrack(GenericSong? track, {List<GenericSong>? queue, bool? playing}) {
    _track = track;
    if (queue != null) _queue = queue;
    if (playing != null) _playing = playing;
    notifyListeners();
  }
}

class _FakePlaybackCoordinator extends Fake
    with ChangeNotifier
    implements PlaybackCoordinator {
  bool _playing = false;
  int playCount = 0;
  int pauseCount = 0;
  int nextCount = 0;
  int previousCount = 0;

  @override
  bool get effectiveIsPlaying => _playing;

  void setPlaying(bool value) {
    _playing = value;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    playCount++;
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    pauseCount++;
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> skipNext() async {
    nextCount++;
  }

  @override
  Future<void> skipPrevious() async {
    previousCount++;
  }
}

class _FakeMetadataManager extends Fake
    with ChangeNotifier
    implements MetadataManager {
  final Set<String> likedIds = {};
  final Set<String> loadedSources = {};
  final List<String> ensureLoadedCalls = [];
  final List<String> toggledIds = [];

  @override
  bool hasLoadedLikedTracksFor({String? cartridgeId, String? source}) {
    return loadedSources.contains(source ?? '');
  }

  @override
  Future<void> ensureLikedTracksLoaded({
    String? cartridgeId,
    String? source,
  }) async {
    ensureLoadedCalls.add(source ?? '');
    loadedSources.add(source ?? '');
  }

  @override
  bool isTrackLiked(String trackId, {String? cartridgeId, String? source}) {
    return likedIds.contains(trackId);
  }

  @override
  Future<void> toggleTrackLike(
    GenericSong track, {
    String? cartridgeId,
    String? source,
  }) async {
    toggledIds.add(track.id);
    if (!likedIds.remove(track.id)) {
      likedIds.add(track.id);
    }
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = WindowsTaskbarService.channelName;
  const channel = MethodChannel(channelName);

  late List<MethodCall> sentCalls;
  late _FakeAudioHandler audioHandler;
  late _FakePlaybackCoordinator coordinator;
  late _FakeMetadataManager metadataManager;
  late WindowsTaskbarService service;

  setUp(() {
    sentCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          sentCalls.add(call);
          return null;
        });

    audioHandler = _FakeAudioHandler();
    coordinator = _FakePlaybackCoordinator();
    metadataManager = _FakeMetadataManager();
    service = WindowsTaskbarService.forTesting(
      channel: channel,
      isWindows: true,
    );
  });

  tearDown(() {
    service.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> invokeNativeButton(String action) async {
    const codec = StandardMethodCodec();
    final data = codec.encodeMethodCall(MethodCall('onButtonClicked', action));
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(channelName, data, (_) {});
  }

  test('idle state disables all four taskbar buttons and deduplicates', () async {
    service.bindPlayback(
      audioHandler: audioHandler,
      playbackCoordinator: coordinator,
    );
    service.bindMetadataManager(metadataManager);
    await pumpEventQueue();

    expect(sentCalls, hasLength(1));
    expect(sentCalls.single.method, 'updateState');
    expect(sentCalls.single.arguments, {
      'canLike': false,
      'isLiked': false,
      'canPrevious': false,
      'canPlayPause': false,
      'isPlaying': false,
      'canNext': false,
    });

    // Repeated identical notifications should not emit another platform call.
    audioHandler.setTrack(null);
    coordinator.setPlaying(false);
    await pumpEventQueue();
    expect(sentCalls, hasLength(1));
  });

  test('updates play/pause, liked, and narration states correctly', () async {
    final track = _makeSong('track_1', source: 'spotify');
    final narration = _makeSong('dj_1', source: 'spotify', isNarration: true);

    service.bindPlayback(
      audioHandler: audioHandler,
      playbackCoordinator: coordinator,
    );
    service.bindMetadataManager(metadataManager);
    await pumpEventQueue();
    sentCalls.clear();

    audioHandler.setTrack(track, queue: [track]);
    await pumpEventQueue();

    expect(metadataManager.ensureLoadedCalls, ['spotify']);
    expect(sentCalls.last.arguments, {
      'canLike': true,
      'isLiked': false,
      'canPrevious': true,
      'canPlayPause': true,
      'isPlaying': false,
      'canNext': true,
    });

    coordinator.setPlaying(true);
    await pumpEventQueue();
    expect(sentCalls.last.arguments, {
      'canLike': true,
      'isLiked': false,
      'canPrevious': true,
      'canPlayPause': true,
      'isPlaying': true,
      'canNext': true,
    });

    metadataManager.likedIds.add(track.id);
    metadataManager.notifyListeners();
    await pumpEventQueue();
    expect(sentCalls.last.arguments, {
      'canLike': true,
      'isLiked': true,
      'canPrevious': true,
      'canPlayPause': true,
      'isPlaying': true,
      'canNext': true,
    });

    audioHandler.setTrack(narration, queue: [track, narration]);
    await pumpEventQueue();
    expect(sentCalls.last.arguments, {
      'canLike': false,
      'isLiked': false,
      'canPrevious': true,
      'canPlayPause': true,
      'isPlaying': true,
      'canNext': true,
    });
  });

  test('routes taskbar button clicks to coordinator and metadata manager', () async {
    final track = _makeSong('track_2', source: 'spotify');
    audioHandler.setTrack(track, queue: [track]);
    metadataManager.loadedSources.add('spotify');

    service.bindPlayback(
      audioHandler: audioHandler,
      playbackCoordinator: coordinator,
    );
    service.bindMetadataManager(metadataManager);
    await pumpEventQueue();

    await invokeNativeButton('like');
    expect(metadataManager.toggledIds, ['track_2']);
    expect(metadataManager.likedIds, contains('track_2'));

    await invokeNativeButton('playPause');
    expect(coordinator.playCount, 1);
    expect(coordinator.effectiveIsPlaying, isTrue);

    await invokeNativeButton('playPause');
    expect(coordinator.pauseCount, 1);
    expect(coordinator.effectiveIsPlaying, isFalse);

    await invokeNativeButton('previous');
    expect(coordinator.previousCount, 1);

    await invokeNativeButton('next');
    expect(coordinator.nextCount, 1);
  });
}
