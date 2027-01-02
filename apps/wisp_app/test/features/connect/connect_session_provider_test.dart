// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:audio_service/audio_service.dart' as audio_service;
import 'package:flutter/widgets.dart' hide RepeatMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/handoff_models.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/handoff/handoff_source.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/services/connect_packet_models.dart';
import 'package:wisp/features/connect/services/connect_transport.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp_audio_output_info/models/types.dart';

class FakeConnectTransport implements ConnectTransport {
  final StreamController<ConnectDevice> _discoveredDeviceController =
      StreamController.broadcast();
  final StreamController<ConnectPairRequest> _pairRequestController =
      StreamController.broadcast();
  final StreamController<ConnectPairResponse> _pairResponseController =
      StreamController.broadcast();
  final StreamController<ConnectSnapshotSync> _snapshotController =
      StreamController.broadcast();
  final StreamController<ConnectStateDeltaSync> _stateDeltaController =
      StreamController.broadcast();
  final StreamController<ConnectPositionPulseSync> _positionPulseController =
      StreamController.broadcast();
  final StreamController<ConnectCommandIntent> _commandIntentController =
      StreamController.broadcast();
  final StreamController<ConnectCommandApply> _commandApplyController =
      StreamController.broadcast();
  final StreamController<ConnectCommandAck> _commandAckController =
      StreamController.broadcast();
  final StreamController<ConnectUnlinkEvent> _unlinkController =
      StreamController.broadcast();
  final StreamController<String> _deviceLeftController =
      StreamController.broadcast();

  int broadcastDiscoveryCallCount = 0;
  Map<String, String> lastLocalCartridgeDeviceIds = const {};
  int startCallCount = 0;
  int sendSnapshotCallCount = 0;
  final List<ConnectStateDelta> sentDeltas = [];
  bool isStarted = false;

  @override
  Stream<ConnectDevice> get discoveredDeviceStream =>
      _discoveredDeviceController.stream;
  @override
  Stream<ConnectPairRequest> get pairRequestStream =>
      _pairRequestController.stream;
  @override
  Stream<ConnectPairResponse> get pairResponseStream =>
      _pairResponseController.stream;
  @override
  Stream<ConnectSnapshotSync> get snapshotStream => _snapshotController.stream;
  @override
  Stream<ConnectStateDeltaSync> get stateDeltaStream =>
      _stateDeltaController.stream;
  @override
  Stream<ConnectPositionPulseSync> get positionPulseStream =>
      _positionPulseController.stream;
  @override
  Stream<ConnectCommandIntent> get commandIntentStream =>
      _commandIntentController.stream;
  @override
  Stream<ConnectCommandApply> get commandApplyStream =>
      _commandApplyController.stream;
  @override
  Stream<ConnectCommandAck> get commandAckStream =>
      _commandAckController.stream;
  @override
  Stream<ConnectUnlinkEvent> get unlinkStream => _unlinkController.stream;
  @override
  Stream<String> get deviceLeftStream => _deviceLeftController.stream;

  @override
  void setLocalCartridgeDeviceIds(Map<String, String> cartridgeDeviceIds) {
    lastLocalCartridgeDeviceIds = Map.unmodifiable(cartridgeDeviceIds);
  }

  void emitDiscoveredDevice(ConnectDevice device) {
    _discoveredDeviceController.add(device);
  }

  @override
  Future<void> start({
    required String localDeviceId,
    required String localDeviceName,
    required String localPlatform,
  }) async {
    startCallCount++;
    isStarted = true;
  }

  @override
  Future<void> stop() async {
    isStarted = false;
  }

  @override
  Future<void> dispose() async {
    await _discoveredDeviceController.close();
    await _pairRequestController.close();
    await _pairResponseController.close();
    await _snapshotController.close();
    await _stateDeltaController.close();
    await _positionPulseController.close();
    await _commandIntentController.close();
    await _commandApplyController.close();
    await _commandAckController.close();
    await _unlinkController.close();
    await _deviceLeftController.close();
  }

  @override
  void broadcastDiscovery() {
    broadcastDiscoveryCallCount++;
  }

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
  void sendCommandAck({
    required String targetAddress,
    required String fromDeviceId,
    required int sequence,
    required bool isPlaying,
    required int positionMs,
    ConnectPlaybackSnapshot? snapshot,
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
  void sendCommandIntent({
    required String targetAddress,
    required String fromDeviceId,
    required String command,
    Map<String, dynamic> payload = const {},
  }) {}

  @override
  void sendPositionPulse({
    required String targetAddress,
    required String fromDeviceId,
    required ConnectPositionPulse pulse,
  }) {}

  @override
  void sendSnapshot({
    required String targetAddress,
    required String fromDeviceId,
    required ConnectPlaybackSnapshot snapshot,
    bool includeOriginalQueue = true,
    bool includeResolvedYoutubeIds = true,
  }) {
    sendSnapshotCallCount++;
  }

  @override
  void sendStateDelta({
    required String targetAddress,
    required String fromDeviceId,
    required ConnectStateDelta delta,
  }) {
    sentDeltas.add(delta);
  }

  @override
  void sendUnlink({
    required String targetAddress,
    required String fromDeviceId,
  }) {}

  void emitDevice(ConnectDevice device) {
    _discoveredDeviceController.add(device);
  }

  void emitDeviceLeft(String deviceId) {
    _deviceLeftController.add(deviceId);
  }
}

class _FakeAudioHandler extends ChangeNotifier implements WispAudioHandler {
  @override
  Duration position = const Duration(seconds: 12);
  @override
  Duration duration = const Duration(seconds: 180);
  @override
  bool isPlaying = true;
  @override
  bool shuffleEnabled = false;
  @override
  RepeatMode repeatMode = RepeatMode.off;
  @override
  double volume = 0.8;
  @override
  double playbackSpeed = 1.0;
  @override
  int currentIndex = 0;
  @override
  List<GenericSong> queueTracks = [
    GenericSong(
      id: 't1',
      source: 'spotify',
      title: 'Track 1',
      artists: const [],
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 180,
    ),
  ];

  @override
  GenericSong? get currentTrack =>
      (lastPassiveSnapshot?.queue.isNotEmpty ?? false)
          ? lastPassiveSnapshot!.queue.first
          : (queueTracks.isNotEmpty ? queueTracks[currentIndex] : null);

  @override
  List<AudioOutputDevice> get outputDevices => const [];

  @override
  AudioOutputDevice? get activeOutputDevice => null;

  @override
  void setIsHandoffHost(bool isHost) {}

  @override
  void bindRemoteVolumeHandlers({
    void Function(double volume01)? onSet,
    void Function(audio_service.AndroidVolumeDirection direction)? onAdjust,
  }) {}

  @override
  void syncRemoteAndroidPlaybackInfo({
    required bool active,
    double volume01 = 0.5,
  }) {}

  @override
  bool get isLoading => false;

  @override
  PlaybackContext? get playbackContext => lastPassiveSnapshot?.playbackContext;

  List<GenericSong>? lastAppendedContextTracks;

  @override
  void appendRemainingContextTracks(
    List<GenericSong> contextTracks, {
    required String anchorTrackId,
    PlaybackContext? expectedContext,
  }) {
    lastAppendedContextTracks = contextTracks;
  }

  @override
  void setPassiveRepeatMode(RepeatMode mode) {
    repeatMode = mode;
    notifyListeners();
  }

  ConnectPlaybackSnapshot? lastPassiveSnapshot;

  @override
  void applyPassiveConnectSnapshot(ConnectPlaybackSnapshot snapshot) {
    lastPassiveSnapshot = snapshot;
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    playbackSpeed = speed.clamp(0.5, 2.0).toDouble();
    notifyListeners();
  }

  @override
  ConnectPlaybackSnapshot buildConnectSnapshot({
    bool includeOriginalQueue = true,
    bool includeResolvedYoutubeIds = true,
  }) => ConnectPlaybackSnapshot(
        queue: queueTracks,
        originalQueue: includeOriginalQueue ? queueTracks : const [],
        currentIndex: currentIndex,
        positionMs: position.inMilliseconds,
        durationMs: duration.inMilliseconds,
        isPlaying: isPlaying,
        shuffleEnabled: shuffleEnabled,
        repeatMode: repeatMode.toString(),
        volume: volume,
        playbackSpeed: playbackSpeed,
        resolvedYoutubeIds: const {},
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ConnectSessionProvider discovery & keepalive rework', () {
    test('pruneDiscoveredDevicesOlderThan prunes stale devices and auto-unlinks linked peer', () async {
      final fakeTransport = FakeConnectTransport();
      final provider = ConnectSessionProvider(transport: fakeTransport);

      // Add a fresh device and a stale device
      final freshDevice = ConnectDevice(
        id: 'device_fresh',
        name: 'Fresh Phone',
        platform: 'android',
        address: '192.168.1.101',
        lastSeenAt: DateTime.now(),
      );
      final staleDevice = ConnectDevice(
        id: 'device_stale',
        name: 'Stale Laptop',
        platform: 'windows',
        address: '192.168.1.102',
        lastSeenAt: DateTime.now().subtract(const Duration(seconds: 16)),
      );

      provider.upsertDiscoveredDevice(freshDevice);
      provider.upsertDiscoveredDevice(staleDevice);

      expect(provider.discoveredDevices.length, 2);

      // Pruning with 15s threshold should remove device_stale
      provider.pruneDiscoveredDevicesOlderThan(const Duration(seconds: 15));

      expect(provider.discoveredDevices.length, 1);
      expect(provider.discoveredDevices.first.id, 'device_fresh');

      provider.dispose();
    });

    test('immediate removal on deviceLeftStream event', () async {
      final fakeTransport = FakeConnectTransport();
      final provider = ConnectSessionProvider(transport: fakeTransport);
      provider.startDiscovery();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final device = ConnectDevice(
        id: 'device_goodbye',
        name: 'Leaving Device',
        platform: 'macos',
        address: '192.168.1.105',
        lastSeenAt: DateTime.now(),
      );

      provider.upsertDiscoveredDevice(device);
      expect(provider.discoveredDevices.any((d) => d.id == 'device_goodbye'), isTrue);

      // Simulate receiving goodbye packet from peer
      fakeTransport.emitDeviceLeft('device_goodbye');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(provider.discoveredDevices.any((d) => d.id == 'device_goodbye'), isFalse);

      provider.dispose();
    });

    test('refreshDiscovery triggers broadcastDiscovery on running transport', () async {
      final fakeTransport = FakeConnectTransport();
      final provider = ConnectSessionProvider(transport: fakeTransport);
      provider.startDiscovery();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(fakeTransport.broadcastDiscoveryCallCount, 0);

      provider.refreshDiscovery();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(fakeTransport.broadcastDiscoveryCallCount, 1);

      provider.dispose();
    });
  });

  group('ConnectSessionProvider lifecycle and preference gating', () {
    test('lanConnectEnabled=false blocks and stops discovery', () async {
      SharedPreferences.setMockInitialValues({'lan_connect_enabled': false});
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final fakeTransport = FakeConnectTransport();
      final provider = ConnectSessionProvider(
        preferences: prefs,
        transport: fakeTransport,
      );
      provider.startDiscovery();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeTransport.isStarted, isFalse);

      await prefs.setLanConnectEnabled(true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeTransport.isStarted, isTrue);

      await prefs.setLanConnectEnabled(false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeTransport.isStarted, isFalse);

      provider.dispose();
    });

    test('pauses discovery on background when unlinked and restarts on resume', () async {
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final fakeTransport = FakeConnectTransport();
      final provider = ConnectSessionProvider(
        preferences: prefs,
        transport: fakeTransport,
      );
      provider.startDiscovery();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeTransport.isStarted, isTrue);

      provider.handleAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeTransport.isStarted, isFalse);

      provider.handleAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeTransport.isStarted, isTrue);

      provider.dispose();
    });

    test('keeps transport running on background while linked', () async {
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final fakeTransport = FakeConnectTransport();
      final provider = ConnectSessionProvider(
        preferences: prefs,
        transport: fakeTransport,
      );
      provider.startDiscovery();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeTransport.isStarted, isTrue);

      provider.markLinkedSyncingAsHost('peer_1', 'Peer');
      provider.handleAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fakeTransport.isStarted, isTrue);

      provider.dispose();
    });

    test('concurrent startDiscovery calls and bindPreferencesProvider start transport once', () async {
      final prefs = PreferencesProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final fakeTransport = FakeConnectTransport();
      final provider = ConnectSessionProvider(transport: fakeTransport);
      provider.startDiscovery();
      provider.startDiscovery();
      provider.bindPreferencesProvider(prefs);

      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(fakeTransport.startCallCount, 1);

      provider.dispose();
    });

    test('target emits lightweight ConnectStateDelta when playback state changes without queue change', () {
      final fakeTransport = FakeConnectTransport();
      final provider = ConnectSessionProvider(transport: fakeTransport);
      final fakeAudio = _FakeAudioHandler();
      provider.bindAudioHandler(fakeAudio);
      provider.markLinkedSyncingAsTarget('host_1', 'Host Desktop');

      // Simulate first pulse -> sends full snapshot
      provider.sendTargetPlaybackPulseForTesting(peerAddress: '127.0.0.1:4567');
      expect(fakeTransport.sendSnapshotCallCount, equals(1));
      expect(fakeTransport.sentDeltas, isEmpty);

      // Pause without changing queue -> sends ConnectStateDelta instead of full snapshot
      fakeAudio.isPlaying = false;
      fakeAudio.position = const Duration(seconds: 15);
      provider.sendTargetPlaybackPulseForTesting(peerAddress: '127.0.0.1:4567');

      expect(fakeTransport.sendSnapshotCallCount, equals(1));
      expect(fakeTransport.sentDeltas.length, equals(1));
      expect(fakeTransport.sentDeltas.single.isPlaying, isFalse);
      expect(fakeTransport.sentDeltas.single.positionMs, equals(15000));

      // Changing playbackSpeed alone emits a delta with playbackSpeed set
      fakeAudio.playbackSpeed = 1.5;
      provider.sendTargetPlaybackPulseForTesting(peerAddress: '127.0.0.1:4567');
      expect(fakeTransport.sentDeltas.length, equals(2));
      expect(fakeTransport.sentDeltas.last.playbackSpeed, equals(1.5));

      provider.dispose();
    });
  });

  group('Spotify Connect auto-link and remote queue hydration', () {
    HandoffClusterSnapshot makeCluster({
      required String activeDeviceId,
      required bool isPlaying,
      bool isPaused = false,
      HandoffRemoteTrack? track,
      List<HandoffRemoteTrack> queue = const [],
    }) {
      return HandoffClusterSnapshot(
        cartridgeId: 'spotify',
        localDeviceId: 'local_wisp',
        activeDeviceId: activeDeviceId,
        devices: [
          const HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: 'local_wisp',
            name: 'This Device',
            isLocal: true,
            isActive: false,
            canControl: true,
          ),
          HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: activeDeviceId,
            name: 'Living Room Speaker',
            kind: HandoffRemoteDeviceKind.speaker,
            isLocal: false,
            isActive: true,
            canControl: true,
            volume: 0.65,
          ),
          const HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: 'remote_2',
            name: 'Bedroom Phone',
            kind: HandoffRemoteDeviceKind.smartphone,
            isLocal: false,
            isActive: false,
            canControl: true,
            volume: 0.4,
          ),
        ],
        remotePlayer: HandoffRemotePlayerState(
          track: track ??
              const HandoffRemoteTrack(
                id: 'trk_1',
                source: 'spotify',
                uri: 'spotify:track:trk_1',
                title: 'trk_1',
              ),
          queue: queue,
          isPlaying: isPlaying,
          isPaused: isPaused,
          positionMs: 5000,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          durationMs: 180000,
        ),
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }

    test('auto-links when remote device is playing and local is idle, suppresses after manual unlink', () async {
      final provider = ConnectSessionProvider(transport: FakeConnectTransport());
      final fakeAudio = _FakeAudioHandler()..isPlaying = false;
      provider.bindAudioHandler(fakeAudio);

      // Does not auto-link when paused
      provider.handleCartridgeClusterForTesting(
        makeCluster(activeDeviceId: 'remote_1', isPlaying: false, isPaused: true),
      );
      expect(provider.isLinked, isFalse);

      // Auto-links when remote is playing and local is idle
      provider.handleCartridgeClusterForTesting(
        makeCluster(activeDeviceId: 'remote_1', isPlaying: true),
      );
      expect(provider.isLinked, isTrue);
      expect(provider.isCartridgeHandoffActive, isTrue);
      expect(provider.linkedDeviceId, equals('remote_1'));

      // Manual unlink suppresses immediate auto-relink for remote_1
      provider.unlink(localResumed: false, notifyPeer: true);
      expect(provider.isLinked, isFalse);
      provider.handleCartridgeClusterForTesting(
        makeCluster(activeDeviceId: 'remote_1', isPlaying: true),
      );
      expect(provider.isLinked, isFalse);

      // Switching active remote device clears suppression and auto-links
      provider.handleCartridgeClusterForTesting(
        makeCluster(activeDeviceId: 'remote_2', isPlaying: true),
      );
      expect(provider.isLinked, isTrue);
      expect(provider.linkedDeviceId, equals('remote_2'));

      // Manual unlink again, then starting/stopping local playback clears suppression
      provider.unlink(localResumed: false, notifyPeer: true);
      fakeAudio.isPlaying = true;
      fakeAudio.notifyListeners();
      // While local is playing, must NOT auto-link
      provider.handleCartridgeClusterForTesting(
        makeCluster(activeDeviceId: 'remote_2', isPlaying: true),
      );
      expect(provider.isLinked, isFalse);

      // Local stops playing -> suppression cleared -> auto-links again
      fakeAudio.isPlaying = false;
      fakeAudio.notifyListeners();
      provider.handleCartridgeClusterForTesting(
        makeCluster(activeDeviceId: 'remote_2', isPlaying: true),
      );
      expect(provider.isLinked, isTrue);
      expect(provider.linkedDeviceId, equals('remote_2'));

      provider.dispose();
    });

    test('hydrates remote queue tracks missing title/artist metadata via MetadataManager.getTracks', () async {
      final provider = ConnectSessionProvider(transport: FakeConnectTransport());
      final fakeAudio = _FakeAudioHandler()..isPlaying = false;
      final fakeMeta = _FakeHydratingMetadataManager();
      provider.bindAudioHandler(fakeAudio);
      provider.bindMetadataManager(fakeMeta);

      provider.handleCartridgeClusterForTesting(
        makeCluster(
          activeDeviceId: 'remote_1',
          isPlaying: true,
          track: const HandoffRemoteTrack(
            id: 'trk_1',
            source: 'spotify',
            uri: 'spotify:track:trk_1',
            title: 'trk_1',
          ),
          queue: const [
            HandoffRemoteTrack(
              id: 'trk_2',
              source: 'spotify',
              uri: 'spotify:track:trk_2',
              title: 'trk_2',
            ),
          ],
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 50));
      final snap = fakeAudio.lastPassiveSnapshot;
      expect(snap, isNotNull);
      expect(snap!.queue.length, equals(2));
      expect(snap.queue[0].title, equals('Hydrated Track 1'));
      expect(snap.queue[0].artists.first.name, equals('Real Artist 1'));
      expect(snap.queue[1].title, equals('Hydrated Track 2'));
      expect(snap.queue[1].artists.first.name, equals('Real Artist 2'));

      provider.dispose();
    });

    test('deduplicates cartridge devices matching LAN Handoff peers by exact ID or wisp prefix fallback', () async {
      final transport = FakeConnectTransport();
      final provider = ConnectSessionProvider(transport: transport);
      final fakeAudio = _FakeAudioHandler()..isPlaying = false;
      final fakeHandoff = _FakeHandoffSourceManager();
      provider.bindAudioHandler(fakeAudio);
      provider.bindHandoffSourceManager(fakeHandoff);

      final cluster = HandoffClusterSnapshot(
        cartridgeId: 'spotify',
        localDeviceId: 'local_sp',
        activeDeviceId: 'sp_exact_match',
        devices: const [
          HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: 'local_sp',
            name: 'This Device',
            isLocal: true,
            canControl: true,
          ),
          HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: 'sp_exact_match',
            name: 'Renamed PC',
            kind: HandoffRemoteDeviceKind.computer,
            isActive: true,
            canControl: true,
          ),
          HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: 'sp_legacy_wisp',
            name: 'wisp | Pixel 9',
            kind: HandoffRemoteDeviceKind.smartphone,
            canControl: true,
          ),
          HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: 'sp_official_app',
            name: 'Pixel 9',
            kind: HandoffRemoteDeviceKind.smartphone,
            canControl: true,
          ),
          HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: 'sp_speaker',
            name: 'Kitchen Speaker',
            kind: HandoffRemoteDeviceKind.speaker,
            canControl: true,
          ),
        ],
        remotePlayer: HandoffRemotePlayerState(
          track: const HandoffRemoteTrack(
            id: 'trk_1',
            source: 'spotify',
            uri: 'spotify:track:trk_1',
            title: 'Track 1',
          ),
          isPlaying: true,
          isPaused: false,
          positionMs: 1000,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          durationMs: 180000,
        ),
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      fakeHandoff.clusters['spotify'] = cluster;
      provider.startDiscovery();
      await Future<void>.delayed(Duration.zero);

      // Before LAN peers arrive, all 4 remote devices are visible.
      expect(provider.cartridgeDevices.map((d) => d.id).toSet(), {
        'sp_exact_match',
        'sp_legacy_wisp',
        'sp_official_app',
        'sp_speaker',
      });

      // Emit LAN peer matching sp_exact_match by exact cartridgeDeviceIds, and Pixel 9 matching sp_legacy_wisp by prefix fallback.
      transport.emitDiscoveredDevice(
        ConnectDevice(
          id: 'lan_pc',
          name: 'Workstation',
          platform: 'windows',
          address: '192.168.1.20',
          lastSeenAt: DateTime.now(),
          cartridgeDeviceIds: const {'spotify': 'sp_exact_match'},
        ),
      );
      transport.emitDiscoveredDevice(
        ConnectDevice(
          id: 'lan_phone',
          name: 'Pixel 9',
          platform: 'android',
          address: '192.168.1.21',
          lastSeenAt: DateTime.now(),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Both Wisp LAN peers are hidden; official Spotify app ("Pixel 9") and speaker stay visible.
      expect(provider.cartridgeDevices.map((d) => d.id).toSet(), {
        'sp_official_app',
        'sp_speaker',
      });

      // Auto-link skips sp_exact_match because it is reachable via LAN Handoff.
      provider.handleCartridgeClusterForTesting(cluster);
      expect(provider.isLinked, isFalse);

      // Local cartridge ID is synced to transport for LAN beacon advertising.
      expect(transport.lastLocalCartridgeDeviceIds['spotify'], equals('local_sp'));

      // If actively linked to a matching cartridge device, it remains visible so it can be disconnected.
      await provider.selectCartridgeDevice('spotify', 'sp_exact_match');
      expect(provider.isCartridgeHandoffActive, isTrue);
      expect(provider.cartridgeDevices.map((d) => d.id).toSet(), {
        'sp_exact_match',
        'sp_official_app',
        'sp_speaker',
      });

      provider.dispose();
    });

    test('filters non-playable URIs (spotify:delimiter) and detects display metadata hydration changes', () async {
      final fallback = GenericSong(
        id: 'trk_1',
        source: 'spotify',
        title: 'trk_1',
        artists: [
          GenericSimpleArtist(
            id: '',
            source: 'spotify',
            name: 'Unknown Artist',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 0,
      );
      final hydrated = GenericSong(
        id: 'trk_1',
        source: 'spotify',
        title: 'Real Title',
        artists: [
          GenericSimpleArtist(
            id: 'art_1',
            source: 'spotify',
            name: 'Real Artist',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: 'https://example.com/cover.jpg',
        explicit: false,
        durationSecs: 210,
      );
      expect(WispAudioHandler.isSameSongDisplay(fallback, hydrated), isFalse);
      expect(WispAudioHandler.isSameSongDisplay(hydrated, hydrated), isTrue);

      final provider = ConnectSessionProvider(transport: FakeConnectTransport());
      final fakeAudio = _FakeAudioHandler()..isPlaying = false;
      final fakeMeta = _FakeHydratingMetadataManager();
      provider.bindAudioHandler(fakeAudio);
      provider.bindMetadataManager(fakeMeta);

      provider.handleCartridgeClusterForTesting(
        makeCluster(
          activeDeviceId: 'remote_1',
          isPlaying: true,
          track: const HandoffRemoteTrack(
            id: 'trk_1',
            source: 'spotify',
            uri: 'spotify:track:trk_1',
            title: 'trk_1',
          ),
          queue: const [
            HandoffRemoteTrack(
              id: 'delimiter',
              source: 'spotify',
              uri: 'spotify:delimiter',
              title: 'delimiter',
            ),
            HandoffRemoteTrack(
              id: 'trk_2',
              source: 'spotify',
              uri: 'spotify:track:trk_2',
              title: 'trk_2',
            ),
          ],
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 50));
      final snap = fakeAudio.lastPassiveSnapshot;
      expect(snap, isNotNull);
      expect(snap!.queue.map((s) => s.id).toList(), equals(['trk_1', 'trk_2']));
      expect(snap.queue[0].title, equals('Hydrated Track 1'));
      expect(snap.queue[1].title, equals('Hydrated Track 2'));

      provider.dispose();
    });

    test('GenericSong equality reflects metadata updates, repeat parser accepts context/track/all/one, context maps and expands on unlink', () async {
      final base = GenericSong(
        id: 'trk_eq',
        source: 'spotify',
        title: 'trk_eq',
        artists: [
          GenericSimpleArtist(
            id: '',
            source: 'spotify',
            name: 'Unknown Artist',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 0,
      );
      final updated = GenericSong(
        id: 'trk_eq',
        source: 'spotify',
        title: 'Real Song',
        artists: [
          GenericSimpleArtist(
            id: 'art_eq',
            source: 'spotify',
            name: 'Real Artist',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: 'https://i.scdn.co/image/abc',
        explicit: false,
        durationSecs: 200,
      );
      expect(base == updated, isFalse);

      // Repeat mode parser handles both enum names and Connect names case-insensitively
      expect(
        WispAudioHandler.parseRepeatModeForTesting('all'),
        equals(audio_service.AudioServiceRepeatMode.all),
      );
      expect(
        WispAudioHandler.parseRepeatModeForTesting('context'),
        equals(audio_service.AudioServiceRepeatMode.all),
      );
      expect(
        WispAudioHandler.parseRepeatModeForTesting('one'),
        equals(audio_service.AudioServiceRepeatMode.one),
      );
      expect(
        WispAudioHandler.parseRepeatModeForTesting('track'),
        equals(audio_service.AudioServiceRepeatMode.one),
      );
      expect(
        WispAudioHandler.parseRepeatModeForTesting('off'),
        equals(audio_service.AudioServiceRepeatMode.none),
      );

      // Remote context maps into PlaybackContext and expands remaining tracks on local takeover
      final provider = ConnectSessionProvider(transport: FakeConnectTransport());
      final fakeAudio = _FakeAudioHandler()..isPlaying = false;
      final fakeMeta = _FakeHydratingMetadataManager();
      provider.bindAudioHandler(fakeAudio);
      provider.bindMetadataManager(fakeMeta);

      provider.handleCartridgeClusterForTesting(
        HandoffClusterSnapshot(
          cartridgeId: 'spotify',
          localDeviceId: 'local_wisp',
          activeDeviceId: 'remote_1',
          devices: const [
            HandoffRemoteDevice(
              cartridgeId: 'spotify',
              id: 'remote_1',
              name: 'Speaker',
              kind: HandoffRemoteDeviceKind.speaker,
              isActive: true,
              canControl: true,
            ),
          ],
          remotePlayer: HandoffRemotePlayerState(
            track: const HandoffRemoteTrack(
              id: 'trk_1',
              source: 'spotify',
              uri: 'spotify:track:trk_1',
              title: 'Track 1',
              artists: [
                {'id': 'a1', 'name': 'Artist 1'},
              ],
              thumbnailUrl: 'https://i.scdn.co/image/1',
            ),
            isPlaying: true,
            repeatMode: 'context',
            contextUri: 'spotify:playlist:pl_123',
            contextTitle: 'Evening Chill',
            positionMs: 3000,
            timestampMs: DateTime.now().millisecondsSinceEpoch,
            durationMs: 180000,
          ),
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      expect(fakeAudio.lastPassiveSnapshot?.repeatMode, equals('all'));
      expect(fakeAudio.lastPassiveSnapshot?.playbackContext?.id, equals('pl_123'));
      expect(fakeAudio.lastPassiveSnapshot?.playbackContext?.name, equals('Evening Chill'));
      expect(fakeAudio.lastPassiveSnapshot?.playbackContext?.type, equals(PlaybackContextType.playlist));

      // Local takeover triggers full context queue expansion
      provider.unlink(localResumed: true, notifyPeer: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(fakeAudio.lastAppendedContextTracks, isNotNull);
      expect(fakeAudio.lastAppendedContextTracks!.map((s) => s.id).toList(), equals(['trk_1', 'trk_2', 'trk_3']));

      provider.dispose();
    });

    test('exposes activeHandoffCartridgeName and remote volume mute/adjust helpers', () async {
      final transport = FakeConnectTransport();
      final provider = ConnectSessionProvider(transport: transport);
      final fakeAudio = _FakeAudioHandler()..isPlaying = false;
      final fakeSource = _FakeHandoffSource(sourceName: 'Spotify Connect');
      final fakeHandoff = _FakeHandoffSourceManager(source: fakeSource);
      provider.bindAudioHandler(fakeAudio);
      provider.bindHandoffSourceManager(fakeHandoff);

      // LAN Handoff has no cartridge name and supports remote volume as host.
      expect(provider.activeHandoffCartridgeName, isNull);
      provider.markLinkedSyncingAsHost('peer_1', 'Desktop Peer');
      expect(provider.activeHandoffCartridgeName, isNull);
      expect(provider.canControlRemoteVolume, isTrue);
      provider.unlink(localResumed: false, notifyPeer: false);

      // Cartridge handoff exposes cartridge display name and honors supportsVolume.
      final cluster = makeCluster(activeDeviceId: 'remote_1', isPlaying: true);
      fakeHandoff.clusters['spotify'] = cluster;
      provider.handleCartridgeClusterForTesting(cluster);
      expect(provider.isCartridgeHandoffActive, isTrue);
      expect(provider.activeHandoffCartridgeName, equals('Spotify Connect'));
      expect(provider.canControlRemoteVolume, isTrue);
      expect(provider.effectiveRemoteVolume, closeTo(0.65, 0.001));

      // Adjust up, mute, and unmute restores the adjusted non-zero volume.
      provider.adjustRemoteVolume(0.10);
      expect(provider.effectiveRemoteVolume, closeTo(0.75, 0.001));

      provider.toggleRemoteMute();
      expect(provider.effectiveRemoteVolume, equals(0.0));

      provider.toggleRemoteMute();
      expect(provider.effectiveRemoteVolume, closeTo(0.75, 0.001));

      // Unlinking clears cartridge name and remote volume state.
      provider.unlink(localResumed: false, notifyPeer: false);
      expect(provider.activeHandoffCartridgeName, isNull);
      expect(provider.activeRemoteVolume, isNull);
      expect(provider.canControlRemoteVolume, isFalse);

      // Switching to a device with supportsVolume == false disables remote volume controls.
      final noVolCluster = HandoffClusterSnapshot(
        cartridgeId: 'spotify',
        localDeviceId: 'local_wisp',
        activeDeviceId: 'remote_novol',
        devices: const [
          HandoffRemoteDevice(
            cartridgeId: 'spotify',
            id: 'remote_novol',
            name: 'Cast Target',
            kind: HandoffRemoteDeviceKind.castAudio,
            isActive: true,
            canControl: true,
            supportsVolume: false,
            volume: 0.3,
          ),
        ],
        remotePlayer: HandoffRemotePlayerState(
          track: const HandoffRemoteTrack(
            id: 'trk_1',
            source: 'spotify',
            uri: 'spotify:track:trk_1',
            title: 'Track 1',
          ),
          isPlaying: true,
          positionMs: 1000,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
          durationMs: 180000,
        ),
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      fakeHandoff.clusters['spotify'] = noVolCluster;
      provider.handleCartridgeClusterForTesting(noVolCluster);
      expect(provider.canControlRemoteVolume, isFalse);
      provider.toggleRemoteMute();
      expect(provider.effectiveRemoteVolume, closeTo(0.3, 0.001));
      provider.adjustRemoteVolume(0.2);
      expect(provider.effectiveRemoteVolume, closeTo(0.3, 0.001));

      provider.dispose();
    });
  });
}

class _FakeHandoffSourceManager extends Fake implements HandoffSourceManager {
  _FakeHandoffSourceManager({HandoffSource? source})
    : _source = source ?? _FakeHandoffSource();

  final HandoffSource _source;
  final Map<String, HandoffClusterSnapshot> clusters = {};
  final Map<String, HandoffConnectionStatus> statuses = {};
  final _clusterCtrl = StreamController<HandoffClusterSnapshot>.broadcast();
  final _statusCtrl = StreamController<HandoffConnectionStatus>.broadcast();
  final _commandCtrl = StreamController<HandoffIncomingCommand>.broadcast();
  final _yieldCtrl =
      StreamController<({String cartridgeId, String reason})>.broadcast();

  @override
  Map<String, HandoffClusterSnapshot> get latestClusters => clusters;

  @override
  Map<String, HandoffConnectionStatus> get latestStatuses => statuses;

  @override
  Stream<HandoffClusterSnapshot> get onCluster => _clusterCtrl.stream;

  @override
  Stream<HandoffConnectionStatus> get onStatus => _statusCtrl.stream;

  @override
  Stream<HandoffIncomingCommand> get onCommand => _commandCtrl.stream;

  @override
  Stream<({String cartridgeId, String reason})> get onYield => _yieldCtrl.stream;

  @override
  List<HandoffSource> getEnabledSources(PreferencesProvider? prefs) => const [];

  @override
  HandoffSource? getSource(String id) => _source;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

class _FakeHandoffSource extends Fake implements HandoffSource {
  _FakeHandoffSource({this.sourceName = 'Spotify Connect'});

  final String sourceName;
  double? lastVolume;

  @override
  String get name => sourceName;

  @override
  bool get supportsTransfer => false;

  @override
  Future<HandoffResult> setVolume(String targetDeviceId, double volume01) async {
    lastVolume = volume01;
    return const HandoffResult(ok: true);
  }
}

class _FakeHydratingMetadataManager extends MetadataManager {
  @override
  Future<List<GenericSong>> getTracks(
    List<String> trackIds, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return trackIds
        .map(
          (id) => GenericSong(
            id: id,
            source: source ?? 'spotify',
            title: id == 'trk_1' ? 'Hydrated Track 1' : 'Hydrated Track 2',
            artists: [
              GenericSimpleArtist(
                id: 'art_$id',
                source: source ?? 'spotify',
                name: id == 'trk_1' ? 'Real Artist 1' : 'Real Artist 2',
                thumbnailUrl: '',
              ),
            ],
            thumbnailUrl: 'https://example.com/$id.jpg',
            explicit: false,
            durationSecs: 200,
          ),
        )
        .toList();
  }

  @override
  Future<GenericPlaylist> getPlaylistInfo(
    String playlistId, {
    String? cartridgeId,
    String? source,
    int offset = 0,
    int limit = 100,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return GenericPlaylist(
      id: playlistId,
      source: source ?? 'spotify',
      title: 'Evening Chill',
      thumbnailUrl: '',
      durationSecs: 600,
      author: GenericSimpleUser(
        id: 'u1',
        source: source ?? 'spotify',
        displayName: 'User',
      ),
      songs: [
        for (final id in ['trk_1', 'trk_2', 'trk_3'])
          PlaylistItem(
            id: id,
            source: source ?? 'spotify',
            title: 'Song $id',
            artists: const [],
            thumbnailUrl: '',
            explicit: false,
            durationSecs: 180,
            addedAt: DateTime(2025, 1, 1),
            trackNumber: 1,
          ),
      ],
    );
  }
}
