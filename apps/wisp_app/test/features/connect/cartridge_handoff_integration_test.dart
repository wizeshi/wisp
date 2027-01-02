// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/handoff_models.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/models/scrobble_models.dart';
import 'package:wisp/data/sources/handoff/handoff_source.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/services/connect_packet_models.dart';
import 'package:wisp/features/connect/services/connect_transport.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/scrobbling/scrobble_tracker_service.dart';
import 'package:audio_service/audio_service.dart' as audio_service;

class _FakeAudioHandler extends WispAudioHandler {
  PlaybackContext? _fakeContext;
  List<GenericSong> _fakeQueue = [];
  int _fakeIndex = -1;
  bool _fakeShuffle = false;
  RepeatMode _fakeRepeat = RepeatMode.off;

  @override
  PlaybackContext? get playbackContext => _fakeContext;
  @override
  List<GenericSong> get queueTracks => _fakeQueue;
  @override
  int get currentIndex => _fakeIndex;
  @override
  GenericSong? get currentTrack =>
      (_fakeIndex >= 0 && _fakeIndex < _fakeQueue.length)
          ? _fakeQueue[_fakeIndex]
          : null;
  @override
  bool get shuffleEnabled => _fakeShuffle;
  @override
  RepeatMode get repeatMode => _fakeRepeat;
  @override
  bool get isPlaying => false;
  @override
  bool get isBuffering => false;
  @override
  bool get isLoading => false;
  @override
  double get volume => 0.8;
  @override
  Duration get position => const Duration(seconds: 12);
  @override
  Duration get duration => const Duration(seconds: 180);

  int? lastStartIndex;
  bool? lastPlay;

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
    _fakeQueue = List.from(tracks);
    _fakeIndex = startIndex;
    _fakeContext = playbackContext;
    _fakeShuffle = shuffleEnabled;
    if (repeatMode != null) _fakeRepeat = repeatMode;
    lastStartIndex = startIndex;
    lastPlay = play;
  }

  @override
  void setShuffleEnabled(bool enabled) {
    _fakeShuffle = enabled;
  }

  @override
  Future<void> setRepeatMode(audio_service.AudioServiceRepeatMode repeatMode) async {
    _fakeRepeat = switch (repeatMode) {
      audio_service.AudioServiceRepeatMode.one => RepeatMode.one,
      audio_service.AudioServiceRepeatMode.all => RepeatMode.all,
      _ => RepeatMode.off,
    };
  }
}

class _FakeMetadataManager extends Fake implements MetadataManager {
  final GenericPlaylist playlist;
  _FakeMetadataManager(this.playlist);

  @override
  Future<GenericPlaylist> getPlaylistInfo(
    String playlistId, {
    String? cartridgeId,
    String? source,
    int offset = 0,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return playlist;
  }
}

class _NoopTransport implements ConnectTransport {
  final _emptyDev = StreamController<ConnectDevice>.broadcast();
  final _emptyReq = StreamController<ConnectPairRequest>.broadcast();
  final _emptyResp = StreamController<ConnectPairResponse>.broadcast();
  final _emptySnap = StreamController<ConnectSnapshotSync>.broadcast();
  final _emptyDelta = StreamController<ConnectStateDeltaSync>.broadcast();
  final _emptyPulse = StreamController<ConnectPositionPulseSync>.broadcast();
  final _emptyIntent = StreamController<ConnectCommandIntent>.broadcast();
  final _emptyApply = StreamController<ConnectCommandApply>.broadcast();
  final _emptyAck = StreamController<ConnectCommandAck>.broadcast();
  final _emptyUnlink = StreamController<ConnectUnlinkEvent>.broadcast();
  final _emptyLeft = StreamController<String>.broadcast();

  @override
  Stream<ConnectDevice> get discoveredDeviceStream => _emptyDev.stream;
  @override
  Stream<ConnectPairRequest> get pairRequestStream => _emptyReq.stream;
  @override
  Stream<ConnectPairResponse> get pairResponseStream => _emptyResp.stream;
  @override
  Stream<ConnectSnapshotSync> get snapshotStream => _emptySnap.stream;
  @override
  Stream<ConnectStateDeltaSync> get stateDeltaStream => _emptyDelta.stream;
  @override
  Stream<ConnectPositionPulseSync> get positionPulseStream => _emptyPulse.stream;
  @override
  Stream<ConnectCommandIntent> get commandIntentStream => _emptyIntent.stream;
  @override
  Stream<ConnectCommandApply> get commandApplyStream => _emptyApply.stream;
  @override
  Stream<ConnectCommandAck> get commandAckStream => _emptyAck.stream;

  @override
  void setLocalCartridgeDeviceIds(Map<String, String> cartridgeDeviceIds) {}
  @override
  Stream<ConnectUnlinkEvent> get unlinkStream => _emptyUnlink.stream;
  @override
  Stream<String> get deviceLeftStream => _emptyLeft.stream;

  @override
  Future<void> start({
    required String localDeviceId,
    required String localDeviceName,
    required String localPlatform,
  }) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {
    await _emptyDev.close();
    await _emptyReq.close();
    await _emptyResp.close();
    await _emptySnap.close();
    await _emptyDelta.close();
    await _emptyPulse.close();
    await _emptyIntent.close();
    await _emptyApply.close();
    await _emptyAck.close();
    await _emptyUnlink.close();
    await _emptyLeft.close();
  }
  @override
  void broadcastDiscovery() {}
  @override
  void requestPair({
    required ConnectDevice target,
    required String fromDeviceId,
    required String fromDeviceName,
    required String fromPlatform,
    required ConnectLinkMode mode,
    required HandoffSecurityLevel securityLevel,
  }) {}
  @override
  void respondPair({
    required String targetAddress,
    required bool accepted,
    required String localDeviceId,
    required String localDeviceName,
    required String localPlatform,
    required ConnectLinkMode mode,
    String? rejectionReason,
  }) {}
  @override
  void sendSnapshot({
    required String targetAddress,
    required String fromDeviceId,
    required ConnectPlaybackSnapshot snapshot,
    bool includeOriginalQueue = true,
    bool includeResolvedYoutubeIds = true,
  }) {}
  @override
  void sendStateDelta({
    required String targetAddress,
    required String fromDeviceId,
    required ConnectStateDelta delta,
  }) {}
  @override
  void sendPositionPulse({
    required String targetAddress,
    required String fromDeviceId,
    required ConnectPositionPulse pulse,
  }) {}
  @override
  void sendCommandIntent({
    required String targetAddress,
    required String fromDeviceId,
    required String command,
    Map<String, dynamic> payload = const {},
  }) {}
  @override
  void sendCommandApply({
    required String targetAddress,
    required String fromDeviceId,
    required int sequence,
    required String command,
    Map<String, dynamic> payload = const {},
  }) {}
  @override
  void sendCommandAck({
    required String targetAddress,
    required String fromDeviceId,
    required int sequence,
    required bool isPlaying,
    required int positionMs,
    ConnectPlaybackSnapshot? snapshot,
  }) {}
  @override
  void sendUnlink({required String targetAddress, required String fromDeviceId}) {}
}

class _FakeConnectSource extends HandoffSource {
  @override
  final String id = 'spotify';
  @override
  final String name = 'Spotify Connect';
  @override
  final Set<HandoffCapability> capabilities = const {
    HandoffCapability.twoWayControl,
    HandoffCapability.transfer,
    HandoffCapability.remoteVolume,
    HandoffCapability.deviceDiscovery,
  };

  final _clusterCtrl = StreamController<HandoffClusterSnapshot>.broadcast();
  final _statusCtrl = StreamController<HandoffConnectionStatus>.broadcast();
  final _commandCtrl = StreamController<HandoffIncomingCommand>.broadcast();
  final _yieldCtrl = StreamController<String>.broadcast();
  HandoffClusterSnapshot? _latestCluster;
  HandoffConnectionStatus _status = HandoffConnectionStatus.disconnected('spotify');

  int startCalls = 0;
  int stopCalls = 0;
  String? lastStartDeviceName;
  String? lastStartDeviceKind;
  final List<({String deviceId, bool play})> transfers = [];
  final List<({String action, Map<String, dynamic> payload, String? target})> commands = [];
  final List<({String target, double volume})> volumeCalls = [];

  @override
  Stream<HandoffClusterSnapshot> get clusterStream => _clusterCtrl.stream;
  @override
  Stream<HandoffConnectionStatus> get statusStream => _statusCtrl.stream;
  @override
  Stream<HandoffIncomingCommand> get commandStream => _commandCtrl.stream;
  @override
  Stream<String> get yieldStream => _yieldCtrl.stream;
  @override
  HandoffClusterSnapshot? get latestCluster => _latestCluster;
  @override
  HandoffConnectionStatus get status => _status;

  void emitCluster(HandoffClusterSnapshot c) {
    _latestCluster = c;
    _clusterCtrl.add(c);
  }

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> isConfigured() async => true;
  @override
  Future<HandoffResult> start({String? deviceName, String? deviceKind}) async {
    startCalls++;
    lastStartDeviceName = deviceName;
    lastStartDeviceKind = deviceKind;
    _status = HandoffConnectionStatus(
      cartridgeId: id,
      state: 'connected',
      localDeviceId: 'wisp-local',
      updatedAt: DateTime.now(),
    );
    _statusCtrl.add(_status);
    return const HandoffResult(ok: true);
  }
  @override
  Future<HandoffResult> stop() async {
    stopCalls++;
    return const HandoffResult(ok: true);
  }
  @override
  Future<HandoffResult> refresh() async => const HandoffResult(ok: true);
  @override
  Future<HandoffResult> publishLocalState(HandoffLocalState state) async =>
      const HandoffResult(ok: true);
  @override
  Future<HandoffResult> transferTo(String deviceId, {bool play = true}) async {
    transfers.add((deviceId: deviceId, play: play));
    return const HandoffResult(ok: true);
  }
  @override
  Future<HandoffResult> sendCommand(
    String action,
    Map<String, dynamic> payload, {
    String? targetDeviceId,
  }) async {
    commands.add((action: action, payload: payload, target: targetDeviceId));
    return const HandoffResult(ok: true);
  }
  @override
  Future<HandoffResult> setVolume(String targetDeviceId, double volume01) async {
    volumeCalls.add((target: targetDeviceId, volume: volume01));
    return const HandoffResult(ok: true);
  }

  @override
  void dispose() {
    unawaited(_clusterCtrl.close());
    unawaited(_statusCtrl.close());
    unawaited(_commandCtrl.close());
    unawaited(_yieldCtrl.close());
  }
}

class _SpyScrobbleSource extends ScrobbleSource {
  @override
  final String id = 'spy';
  @override
  final String name = 'Spy';
  @override
  String? get description => null;
  @override
  String? get serviceId => null;
  @override
  int get priority => 0;
  @override
  Set<String> get supportedSources => const {};
  @override
  final Set<ScrobbleCapability> capabilities = const {
    ScrobbleCapability.scrobble,
    ScrobbleCapability.nowPlaying,
  };
  final List<ScrobblePayload> scrobbles = [];

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> isConfigured() async => true;
  @override
  Future<ScrobbleResult> scrobble(ScrobblePayload payload) async {
    scrobbles.add(payload);
    return const ScrobbleResult(ok: true);
  }
  @override
  Future<ScrobbleResult> updateNowPlaying(NowPlayingPayload payload) async =>
      const ScrobbleResult(ok: true);
  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'lan_connect_enabled': false});
    HandoffSourceManager.instance.resetForTesting();
    ScrobbleSourceManager.instance.resetForTesting();
  });

  tearDown(() {
    HandoffSourceManager.instance.resetForTesting();
    ScrobbleSourceManager.instance.resetForTesting();
  });

  test('ConnectSessionProvider routes transfer, playback commands, volume, unlink, and suppresses local scrobbling while host', () async {
    final prefs = PreferencesProvider();
    final fakeSource = _FakeConnectSource();
    final spyScrobbler = _SpyScrobbleSource();
    HandoffSourceManager.instance.registerSourceForTesting(fakeSource);
    ScrobbleSourceManager.instance.registerSourceForTesting(spyScrobbler);

    final connect = ConnectSessionProvider(
      preferences: prefs,
      transport: _NoopTransport(),
    );
    final coordinator = PlaybackCoordinator();
    coordinator.bindTransport(connect);
    connect.bindPlaybackCoordinator(coordinator);
    connect.bindHandoffSourceManager(HandoffSourceManager.instance);

    // Wait for auto-start
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(fakeSource.startCalls, 1);
    final expectedName = connect.localDeviceName.trim().isEmpty
        ? 'wisp'
        : 'wisp | ${connect.localDeviceName.trim()}';
    expect(fakeSource.lastStartDeviceName, expectedName);
    expect(fakeSource.lastStartDeviceKind, 'computer');

    // Emit cluster with a remote speaker
    fakeSource.emitCluster(
      const HandoffClusterSnapshot(
        cartridgeId: 'spotify',
        activeDeviceId: 'other-device',
        localDeviceId: 'wisp-local',
        devices: [
          HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: 'speaker-1',
            name: 'Studio Speaker',
            kind: HandoffRemoteDeviceKind.speaker,
            volume: 0.4,
            supportsVolume: true,
          ),
        ],
        remotePlayer: HandoffRemotePlayerState(
          track: HandoffRemoteTrack(
            id: 'track_1',
            source: 'spotify',
            uri: 'spotify:track:track_1',
            title: 'Remote Track',
            artists: [{'id': 'a1', 'name': 'Remote Artist'}],
            durationMs: 180000,
          ),
          isPlaying: true,
          positionMs: 10000,
          durationMs: 180000,
        ),
        updatedAtMs: 1000,
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(connect.cartridgeDevices.single.id, 'speaker-1');

    // Select remote device -> transfers & becomes host
    await connect.selectCartridgeDevice('spotify', 'speaker-1');
    expect(fakeSource.transfers.single.deviceId, 'speaker-1');
    expect(connect.isCartridgeHandoffActive, isTrue);
    expect(connect.isHost, isTrue);
    expect(connect.activeConnectionKind, ConnectionKind.handoff);
    expect(connect.linkedPeerName, 'Studio Speaker');
    expect(coordinator.isHost, isTrue);

    // Verify ScrobbleTrackerService suppresses local scrobbling while isHost == true
    final tracker = ScrobbleTrackerService.instance;
    final song = GenericSong(
      id: 'track_1',
      source: 'spotify',
      title: 'Remote Track',
      artists: [
        GenericSimpleArtist(id: 'a1', source: 'spotify', name: 'Remote Artist', thumbnailUrl: ''),
      ],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 180,
    );
    tracker.observePlaybackState(
      track: song,
      trackChangeToken: 1,
      isPlaying: true,
      durationMs: 180000,
      isRemoteHost: coordinator.isHost,
    );
    await tracker.flushOnLifecycle();
    await tracker.waitForInFlight();
    expect(spyScrobbler.scrobbles, isEmpty);

    // PlaybackTransport commands route to cartridge
    await connect.sendPauseCommand();
    await connect.sendPlayCommand();
    await connect.sendSeekCommand(const Duration(seconds: 30));
    await connect.sendSkipNextCommand();
    await connect.sendSkipPreviousCommand();
    expect(fakeSource.commands.map((c) => c.action).toList(), [
      'pause',
      'resume',
      'seek',
      'skip_next',
      'skip_prev',
    ]);
    expect(fakeSource.commands[2].payload['positionMs'], 30000);

    // Remote volume is throttled to the last value
    connect.setRemoteVolume(0.2);
    connect.setRemoteVolume(0.8);
    expect(connect.activeRemoteVolume, 0.8);
    await Future<void>.delayed(const Duration(milliseconds: 220));
    expect(fakeSource.volumeCalls, hasLength(1));
    expect(fakeSource.volumeCalls.single.volume, 0.8);

    // Unlink with localResumed transfers back to wisp-local
    connect.unlink(localResumed: true);
    await Future<void>.delayed(Duration.zero);
    expect(connect.isCartridgeHandoffActive, isFalse);
    expect(connect.isHost, isFalse);
    expect(fakeSource.transfers.last.deviceId, 'wisp-local');

    await connect.shutdown();
    expect(fakeSource.stopCalls, 1);
  });

  test('formats PlaybackContext URIs properly and resolves incoming playlist play command', () async {
    final prefs = PreferencesProvider();
    final connect = ConnectSessionProvider(
      preferences: prefs,
      transport: _NoopTransport(),
    );
    final fakeAudio = _FakeAudioHandler();
    final t1 = PlaylistItem(
      id: 't1',
      source: 'spotify',
      title: 'First',
      artists: [GenericSimpleArtist(id: 'a1', source: 'spotify', name: 'A1', thumbnailUrl: '')],
      thumbnailUrl: 'https://i.scdn.co/image/1',
      explicit: false,
      durationSecs: 180,
      addedAt: DateTime(2026),
      trackNumber: 1,
    );
    final t2 = PlaylistItem(
      id: 't2',
      source: 'spotify',
      title: 'Second',
      artists: [GenericSimpleArtist(id: 'a2', source: 'spotify', name: 'A2', thumbnailUrl: '')],
      thumbnailUrl: 'https://i.scdn.co/image/2',
      explicit: false,
      durationSecs: 200,
      addedAt: DateTime(2026),
      trackNumber: 2,
    );
    final fakePlaylist = GenericPlaylist(
      id: 'pl123',
      source: 'spotify',
      title: 'My Playlist',
      thumbnailUrl: '',
      author: GenericSimpleUser(id: 'u1', source: 'spotify', displayName: 'User'),
      songs: [t1, t2],
      durationSecs: 380,
    );

    connect.bindAudioHandler(fakeAudio);
    connect.bindMetadataManager(_FakeMetadataManager(fakePlaylist));

    // Incoming play command with playlist context resolves full playlist and sets PlaybackContext
    await connect.handleCartridgeCommandForTesting(
      const HandoffIncomingCommand(
        cartridgeId: 'spotify',
        action: 'play',
        payload: {
          'contextType': 'playlist',
          'contextId': 'pl123',
          'contextSource': 'spotify',
          'trackUri': 'spotify:track:t2',
          'play': true,
          'options': {'shuffle': true, 'repeatMode': 'context'},
        },
      ),
    );

    expect(fakeAudio.playbackContext?.type, PlaybackContextType.playlist);
    expect(fakeAudio.playbackContext?.id, 'pl123');
    expect(fakeAudio.playbackContext?.name, 'My Playlist');
    expect(fakeAudio.queueTracks.map((s) => s.id).toList(), ['t1', 't2']);
    expect(fakeAudio.lastStartIndex, 1);
    expect(fakeAudio.shuffleEnabled, isTrue);
    expect(fakeAudio.repeatMode, RepeatMode.all);

    // Outbound snapshot emits structured playlist context instead of hardcoded spotify: URI
    final snap = connect.buildLocalStateSnapshotForTesting();
    expect(snap?.contextUri, isNull);
    expect(snap?.contextType, 'playlist');
    expect(snap?.contextId, 'pl123');
    expect(snap?.contextSource, 'spotify');
    expect(snap?.contextName, 'My Playlist');
    expect(snap?.contextIndex, 1);
    expect(snap?.prevTracks.map((t) => t.id).toList(), ['t1']);

    // Liked songs emits structured liked_songs context
    await fakeAudio.setQueue(
      [
        GenericSong(
          id: t1.id,
          source: t1.source,
          title: t1.title,
          artists: t1.artists,
          thumbnailUrl: t1.thumbnailUrl,
          explicit: t1.explicit,
          durationSecs: t1.durationSecs,
        ),
      ],
      startIndex: 0,
      play: false,
      playbackContext: PlaybackContext(
        type: PlaybackContextType.playlist,
        id: 'liked_songs',
        name: 'Liked Songs',
        source: 'spotify',
      ),
    );
    final likedSnap = connect.buildLocalStateSnapshotForTesting();
    expect(likedSnap?.contextUri, isNull);
    expect(likedSnap?.contextType, 'liked_songs');
    expect(likedSnap?.contextId, 'liked_songs');
    expect(likedSnap?.contextSource, 'spotify');

    await connect.shutdown();
  });

  test('restarts reloaded HandoffSource instance registered under the same id', () async {
    final prefs = PreferencesProvider();
    final firstSource = _FakeConnectSource();
    HandoffSourceManager.instance.registerSourceForTesting(firstSource);

    final connect = ConnectSessionProvider(
      preferences: prefs,
      transport: _NoopTransport(),
    );
    connect.bindHandoffSourceManager(HandoffSourceManager.instance);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(firstSource.startCalls, 1);
    final expectedName = connect.localDeviceName.trim().isEmpty
        ? 'wisp'
        : 'wisp | ${connect.localDeviceName.trim()}';
    expect(firstSource.lastStartDeviceName, expectedName);
    expect(firstSource.lastStartDeviceKind, 'computer');

    // Simulate HandoffSourceManager.reload() replacing the instance under 'spotify'
    final secondSource = _FakeConnectSource();
    HandoffSourceManager.instance.registerSourceForTesting(secondSource);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(firstSource.stopCalls, 1);
    expect(secondSource.startCalls, 1);
    expect(secondSource.lastStartDeviceName, expectedName);
    expect(secondSource.lastStartDeviceKind, 'computer');

    await connect.shutdown();
    expect(secondSource.stopCalls, 1);
  });
}
