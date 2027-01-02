// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide RepeatMode;
import 'package:audio_service/audio_service.dart' as audio_service;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/handoff_models.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/handoff/handoff_source.dart';
import 'package:wisp/data/sources/handoff/handoff_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/connect/services/connect_packet_models.dart';
import 'package:wisp/features/playback/services/audio_command_applier.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/services/playback_transport.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/services/lan_connect_service.dart';
import 'package:wisp/features/connect/services/connect_transport.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp_audio_output_info/models/types.dart';

// Structured error codes so the UI can react without brittle string matching.
// Add new codes here as needed.
enum ConnectErrorCode { generic, securityLevelTooLow }

class RemoteVolumeFeedbackEvent {
  final String deviceName;
  final HandoffDeviceType handoffType;
  final HandoffRemoteDeviceKind? cartridgeDeviceKind;
  final double volume01;

  const RemoteVolumeFeedbackEvent({
    required this.deviceName,
    required this.handoffType,
    this.cartridgeDeviceKind,
    required this.volume01,
  });
}

class ConnectSessionProvider extends ChangeNotifier
    with WidgetsBindingObserver
    implements PlaybackTransport {
  static const MethodChannel _remoteVolumeChannel = MethodChannel(
    'dev.wizeshi.wisp/remote_volume',
  );
  static const String _keyLocalDeviceId = 'connect_local_device_id';
  static const String _keyPreferredModesByDevice =
      'connect_preferred_modes_by_device';
  static const String _cmdPlay = 'play';
  static const String _cmdPause = 'pause';
  static const String _cmdSeek = 'seek';
  static const String _cmdSkipNext = 'skip_next';
  static const String _cmdSkipPrevious = 'skip_previous';
  static const String _cmdToggleShuffle = 'toggle_shuffle';
  static const String _cmdToggleRepeat = 'toggle_repeat';
  static const String _cmdSetPlaybackSpeed = 'set_playback_speed';
  static const String _cmdSetVolume = 'set_volume';
  static const String _cmdPlayQueueIndex = 'play_queue_index';
  static const String _cmdRemoveFromQueue = 'remove_from_queue';
  static const String _cmdClearQueue = 'clear_queue';
  static const String _cmdReorderQueue = 'reorder_queue';
  static const String _cmdRequestSnapshot = 'request_snapshot';
  static const String _cmdSetQueue = 'set_queue';

  ConnectPhase _phase = ConnectPhase.idle;
  ConnectPhase get phase => _phase;

  ConnectRole _role = ConnectRole.none;
  ConnectRole get role => _role;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;
  ConnectErrorCode? _errorCode;
  ConnectErrorCode? get errorCode => _errorCode;

  String _localDeviceId = '';
  String get localDeviceId => _localDeviceId;

  String _localDeviceName = '';
  String get localDeviceName => _localDeviceName;

  final Map<String, ConnectDevice> _discoveredById = {};
  List<ConnectDevice> get discoveredDevices =>
      _discoveredById.values.toList()
        ..sort((a, b) => b.lastSeenAt.compareTo(a.lastSeenAt));

  String? _linkedDeviceId;
  String? get linkedDeviceId => _linkedDeviceId;

  String? _linkedPeerName;
  String? get linkedPeerName => _linkedPeerName;

  String? _linkedPeerAddress;
  String? get linkedPeerAddress => _linkedPeerAddress;

  int _lastAppliedSequence = -1;
  int get lastAppliedSequence => _lastAppliedSequence;

  int _lastAckedSequence = -1;
  int get lastAckedSequence => _lastAckedSequence;

  int _nextPositionPulseSeq = 0;
  int _nextStateDeltaSeq = 1;

  final ValueNotifier<Duration> _linkedPositionNotifier =
      ValueNotifier<Duration>(Duration.zero);
  @override
  ValueListenable<Duration> get linkedPositionListenable =>
      _linkedPositionNotifier;

  Duration _linkedPosition = Duration.zero;
  Duration get linkedPosition => _linkedPosition;
  @override
  Duration get linkedInterpolatedPosition {
    final updatedAt = _linkedPositionUpdatedAt;
    if (!_linkedIsPlaying || updatedAt == null) {
      return _linkedPosition;
    }
    final elapsed = DateTime.now().difference(updatedAt);
    if (elapsed.isNegative) {
      return _linkedPosition;
    }
    final scaled = Duration(
      microseconds: (elapsed.inMicroseconds * _linkedPlaybackSpeed).round(),
    );
    return _linkedPosition + scaled;
  }

  bool _linkedIsPlaying = false;
  @override
  bool get linkedIsPlaying => _linkedIsPlaying;

  double _linkedPlaybackSpeed = 1.0;
  @override
  double get linkedPlaybackSpeed => _linkedPlaybackSpeed;

  ConnectLinkMode _activeLinkMode = ConnectLinkMode.fullHandoff;
  ConnectLinkMode get activeLinkMode => _activeLinkMode;
  bool get isControlOnlyLinked =>
      isLinked && _activeLinkMode == ConnectLinkMode.controlOnly;

  ConnectLinkMode _nextOutgoingLinkMode = ConnectLinkMode.fullHandoff;
  ConnectLinkMode get nextOutgoingLinkMode => _nextOutgoingLinkMode;

  // Audio (local output-device switching) and Handoff (linked-device
  // control) are mutually exclusive; `_activeConnectionKind` says which one,
  // if either, currently "owns" where playback is going.
  ConnectionKind _activeConnectionKind = ConnectionKind.none;
  ConnectionKind get activeConnectionKind => _activeConnectionKind;

  AudioOutputDevice? _activeAudioOutputDevice;
  AudioOutputDevice? get activeAudioOutputDevice => _activeAudioOutputDevice;

  HandoffDeviceType? _linkedDeviceType;
  HandoffDeviceType? get linkedDeviceType => _linkedDeviceType;

  /// Convenience label for whichever destination (audio device or handoff
  /// peer) is currently active, or null if neither is.
  String? get activeOutputDeviceName {
    switch (_activeConnectionKind) {
      case ConnectionKind.audio:
        return _activeAudioOutputDevice?.name;
      case ConnectionKind.handoff:
        return _linkedPeerName;
      case ConnectionKind.none:
        return null;
    }
  }

  List<AudioOutputDevice> _availableOutputDevices = const [];
  List<AudioOutputDevice> get availableOutputDevices =>
      List.unmodifiable(_availableOutputDevices);

  AudioOutputDevice? _manualAudioOutputDevice;

  bool get hasExternalOutput => _activeConnectionKind != ConnectionKind.none;

  bool _rememberModeForNextLink = false;
  bool get rememberModeForNextLink => _rememberModeForNextLink;

  Map<String, String> _sessionResolvedYoutubeIds = {};
  Map<String, String> get sessionResolvedYoutubeIds =>
      Map.unmodifiable(_sessionResolvedYoutubeIds);

  late final ConnectTransport _transport;
  final AudioCommandApplier _audioCommandApplier = const AudioCommandApplier();
  Future<void>? _initFuture;
  StreamSubscription<ConnectDevice>? _deviceSubscription;
  StreamSubscription<ConnectPairRequest>? _pairRequestSubscription;
  Timer? _pairingTimeoutTimer;
  StreamSubscription<ConnectPairResponse>? _pairResponseSubscription;
  StreamSubscription<ConnectSnapshotSync>? _snapshotSubscription;
  StreamSubscription<ConnectStateDeltaSync>? _stateDeltaSubscription;
  StreamSubscription<ConnectPositionPulseSync>? _positionPulseSubscription;
  StreamSubscription<ConnectCommandIntent>? _commandIntentSubscription;
  StreamSubscription<ConnectCommandApply>? _commandApplySubscription;
  StreamSubscription<ConnectCommandAck>? _commandAckSubscription;
  StreamSubscription<ConnectUnlinkEvent>? _unlinkSubscription;
  StreamSubscription<String>? _deviceLeftSubscription;
  // legacy playback pulse subscription removed
  Timer? _pruneTimer;
  Timer? _targetPulseTimer;
  Timer? _hostInterpolationTimer;
  Object? _lastTargetQueueSignature;
  Object? _lastTargetStateSignature;
  DateTime? _lastTargetSnapshotSentAt;
  int _lastHostDeltaSeq = -1;
  int _lastHostDeltaTs = -1;
  int? _lastHostSnapshotAckSequence;
  int _lastHostSnapshotFingerprint = -1;
  DateTime? _lastHostSnapshotAppliedAt;
  DateTime? _linkedPositionUpdatedAt;
  ConnectPairRequest? _pendingPairRequest;
  ConnectPairRequest? get pendingPairRequest => _pendingPairRequest;
  String? get pairingTargetDeviceId => _pairingTargetDeviceId;
  String? _pairingTargetDeviceId;
  String? _pairingTargetAddress;
  String? _lastRejectedPairingTargetDeviceId;
  int _hostCommandSequence = 0;
  WispAudioHandler? _audioHandler;
  PlaybackCoordinator? _playbackCoordinator;
  bool _discoveryStarted = false;
  bool get discoveryStarted => _discoveryStarted;
  SharedPreferences? _prefs;
  final Map<String, ConnectLinkMode> _preferredModesByDevice =
      <String, ConnectLinkMode>{};
  PreferencesProvider? _preferences;
  String? _pendingTrustPromptDeviceId;
  String? _pendingTrustPromptDeviceName;
  String? _pendingTrustPromptDevicePlatform;
  String? _pendingSecurityWarningMessage;
  String? get pendingTrustPromptDeviceId => _pendingTrustPromptDeviceId;
  String? get pendingTrustPromptDeviceName => _pendingTrustPromptDeviceName;
  String? get pendingTrustPromptDevicePlatform =>
      _pendingTrustPromptDevicePlatform;
  String? get pendingSecurityWarningMessage => _pendingSecurityWarningMessage;
  bool get hasPendingSecurityWarning => _pendingSecurityWarningMessage != null;
  String? get lastRejectedPairingTargetDeviceId =>
      _lastRejectedPairingTargetDeviceId;
  bool get hasPendingTrustPrompt =>
      _pendingTrustPromptDeviceId != null &&
      _pendingTrustPromptDeviceName != null;

  Future<void>? _discoveryStartFuture;
  bool _transportDisposed = false;
  bool _isAppForegrounded = true;
  bool _firstFrameReady = false;
  bool _lifecycleObserverRegistered = false;

  bool get _isLanConnectEnabled => _preferences?.lanConnectEnabled ?? true;
  bool get _isHandoffCartridgesEnabled =>
      _preferences?.handoffCartridgesEnabled ?? true;

  HandoffSourceManager? _handoffManager;
  MetadataManager? _metadataManager;
  void Function(PlaybackContext context)? _onTransferredDJContext;
  String? _activeHandoffCartridgeId;

  void bindOnTransferredDJContext(
    void Function(PlaybackContext context)? callback,
  ) {
    _onTransferredDJContext = callback;
  }
  String? get activeHandoffCartridgeId => _activeHandoffCartridgeId;
  bool get isCartridgeHandoffActive => _activeHandoffCartridgeId != null;

  String? get activeHandoffCartridgeName {
    final cartridgeId = _activeHandoffCartridgeId;
    if (cartridgeId == null) return null;
    final name = _handoffManager?.getSource(cartridgeId)?.name.trim();
    if (name == null || name.isEmpty) return null;
    return name;
  }

  final Map<String, HandoffSource> _startedHandoffCartridges = {};
  final List<StreamSubscription<dynamic>> _handoffSubs = [];
  Timer? _outboundPublishDebounce;
  Timer? _outboundKeepaliveTimer;
  Timer? _remoteVolumeThrottleTimer;
  double? _pendingRemoteVolume;
  double? _activeRemoteVolume;
  double? _lastNonZeroRemoteVolume;
  double? get activeRemoteVolume => _activeRemoteVolume;

  ConnectDevice? findMatchingLanPeerForCartridgeDevice(
    HandoffRemoteDevice remote,
  ) {
    final remoteCartridgeId = remote.cartridgeId.trim().toLowerCase();
    final remoteNameRaw = remote.name.trim();
    final remoteNameLower = remoteNameRaw.toLowerCase();
    final hasWispPrefix = remoteNameLower.startsWith('wisp | ');
    final strippedWispName =
        hasWispPrefix ? remoteNameLower.substring(7).trim() : '';
    final remoteDeviceType = remote.kind.toHandoffDeviceType();

    for (final peer in _discoveredById.values) {
      final advertisedId = peer.cartridgeDeviceIds[remoteCartridgeId];
      if (advertisedId != null &&
          advertisedId.isNotEmpty &&
          advertisedId == remote.id) {
        return peer;
      }
      if (hasWispPrefix &&
          strippedWispName.isNotEmpty &&
          peer.name.trim().toLowerCase() == strippedWispName &&
          remoteDeviceType == HandoffDeviceTypeUi.fromPlatform(peer.platform)) {
        return peer;
      }
    }
    return null;
  }

  List<HandoffRemoteDevice> get allCartridgeDevices {
    final manager = _handoffManager;
    if (manager == null) return const [];
    final out = <HandoffRemoteDevice>[];
    for (final cluster in manager.latestClusters.values) {
      for (final d in cluster.devices) {
        if (!d.isLocal) out.add(d);
      }
    }
    out.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  List<HandoffRemoteDevice> get cartridgeDevices {
    final all = allCartridgeDevices;
    if (_discoveredById.isEmpty) return all;
    return all.where((d) {
      final isActivelyLinked =
          isCartridgeHandoffActive &&
          _activeHandoffCartridgeId == d.cartridgeId &&
          _linkedDeviceId == d.id;
      if (isActivelyLinked) return true;
      return findMatchingLanPeerForCartridgeDevice(d) == null;
    }).toList(growable: false);
  }

  Map<String, HandoffConnectionStatus> get cartridgeStatuses =>
      _handoffManager?.latestStatuses ?? const {};

  HandoffRemoteDevice? get activeCartridgeDevice {
    final cartridgeId = _activeHandoffCartridgeId;
    final linkedId = _linkedDeviceId;
    if (cartridgeId == null || linkedId == null) return null;
    final cluster = _handoffManager?.latestClusters[cartridgeId];
    if (cluster == null) return null;
    for (final d in cluster.devices) {
      if (d.id == linkedId) return d;
    }
    return null;
  }

  List<HandoffSource> get enabledHandoffCartridges {
    final manager = _handoffManager;
    if (manager == null) return const [];
    return manager.getEnabledSources(_preferences);
  }

  ConnectSessionProvider({
    PreferencesProvider? preferences,
    ConnectTransport? transport,
  }) {
    _preferences = preferences;
    _preferences?.addListener(_onPreferencesChanged);
    WidgetsBinding.instance.addObserver(this);
    _lifecycleObserverRegistered = true;
    _transport = transport ?? LanConnectService();
    _initFuture = _initialize();
    unawaited(
      Future<void>(() async {
        final initFuture = _initFuture;
        if (initFuture != null) {
          await initFuture;
        }
        // Don't touch permission_handler before the first frame — the
        // Activity may not be attached to the engine yet on cold start,
        // which throws PlatformException('PermissionHandler.PermissionManager',
        // 'Unable to detect current Android Activity.'). Mirrors the
        // addPostFrameCallback gating main.dart already uses for the
        // notification-permission request.
        await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
        _firstFrameReady = true;
        if (!_disposed && _isLanConnectEnabled && _isAppForegrounded) {
          startDiscovery();
        }
      }),
    );
  }

  void bindPreferencesProvider(PreferencesProvider preferences) {
    if (identical(_preferences, preferences)) {
      return;
    }
    _preferences?.removeListener(_onPreferencesChanged);
    _preferences = preferences;
    _preferences?.addListener(_onPreferencesChanged);
    if (_firstFrameReady || !_isLanConnectEnabled) {
      _reconcileDiscoveryWithPreferences();
    }
    notifyListeners();
  }

  void _onPreferencesChanged() {
    _reconcileDiscoveryWithPreferences();
    unawaited(_reconcileHandoffCartridges());
  }

  void bindMetadataManager(MetadataManager metadataManager) {
    _metadataManager = metadataManager;
  }

  void bindHandoffSourceManager(HandoffSourceManager manager) {
    if (identical(_handoffManager, manager)) return;
    _detachHandoffManager();
    _handoffManager = manager;
    manager.addListener(_onHandoffManagerChanged);
    _handoffSubs.addAll([
      manager.onCluster.listen(_onCartridgeCluster),
      manager.onStatus.listen(_onCartridgeStatus),
      manager.onCommand.listen(_onCartridgeCommand),
      manager.onYield.listen(_onCartridgeYield),
    ]);
    unawaited(_reconcileHandoffCartridges());
  }

  void _detachHandoffManager() {
    final manager = _handoffManager;
    if (manager != null) {
      manager.removeListener(_onHandoffManagerChanged);
    }
    for (final sub in _handoffSubs) {
      unawaited(sub.cancel());
    }
    _handoffSubs.clear();
  }

  void _onHandoffManagerChanged() {
    unawaited(_reconcileHandoffCartridges());
    notifyListeners();
  }

  Future<void> _reconcileHandoffCartridges() async {
    final manager = _handoffManager;
    if (_disposed || manager == null) return;

    final initFuture = _initFuture;
    if (initFuture != null) {
      await initFuture;
    }
    if (_disposed || !identical(_handoffManager, manager)) return;

    if (!_isHandoffCartridgesEnabled) {
      await _stopAllHandoffCartridges(detachActive: true);
      return;
    }

    final enabled = manager.getEnabledSources(_preferences);
    final enabledIds = enabled.map((s) => s.id).toSet();

    // Stop any cartridges that are no longer enabled/installed or were reloaded
    // with a new HandoffSource instance under the same id.
    final toStop = _startedHandoffCartridges.entries
        .where(
          (entry) =>
              !enabledIds.contains(entry.key) ||
              !identical(manager.getSource(entry.key), entry.value),
        )
        .toList(growable: false);
    for (final entry in toStop) {
      final id = entry.key;
      final oldSource = entry.value;
      _startedHandoffCartridges.remove(id);
      if (_activeHandoffCartridgeId == id && !enabledIds.contains(id)) {
        unlink(localResumed: false, notifyPeer: false);
      }
      try {
        await oldSource.stop();
      } catch (e) {
        logger.w('[Handoff] Failed to stop handoff cartridge "$id": $e');
      }
    }

    // Start newly enabled, reloaded, & configured cartridges
    final trimmedName = _localDeviceName.trim();
    final displayName = trimmedName.isEmpty ? 'wisp' : 'wisp | $trimmedName';
    final deviceKind = isMobilePlatform ? 'smartphone' : 'computer';
    for (final source in enabled) {
      if (identical(_startedHandoffCartridges[source.id], source)) continue;
      bool configured = false;
      try {
        configured = await source.isConfigured();
      } catch (_) {}
      if (!configured ||
          _disposed ||
          !_isHandoffCartridgesEnabled ||
          !identical(manager.getSource(source.id), source) ||
          identical(_startedHandoffCartridges[source.id], source)) {
        continue;
      }
      _startedHandoffCartridges[source.id] = source;
      final res = await source.start(
        deviceName: displayName,
        deviceKind: deviceKind,
      );
      if (!res.ok) {
        if (identical(_startedHandoffCartridges[source.id], source)) {
          _startedHandoffCartridges.remove(source.id);
        }
        logger.w(
          '[Handoff] Handoff cartridge "${source.id}" failed to start: ${res.error}',
        );
      } else if (!isHost) {
        _scheduleOutboundPublish();
      }
    }

    if (_startedHandoffCartridges.isNotEmpty) {
      _ensureOutboundKeepaliveTimer();
    } else {
      _stopOutboundKeepaliveTimer();
    }
    _syncLocalCartridgeDeviceIdsToTransport();
    notifyListeners();
  }

  Future<void> _stopAllHandoffCartridges({bool detachActive = false}) async {
    _stopOutboundKeepaliveTimer();
    _outboundPublishDebounce?.cancel();
    _outboundPublishDebounce = null;
    if (detachActive && isCartridgeHandoffActive) {
      unlink(localResumed: false, notifyPeer: false);
    }
    final sources = _startedHandoffCartridges.values.toList(growable: false);
    _startedHandoffCartridges.clear();
    for (final source in sources) {
      try {
        await source.stop();
      } catch (e) {
        logger.w('[Handoff] Error stopping cartridge "${source.id}": $e');
      }
    }
  }

  void _ensureOutboundKeepaliveTimer() {
    _outboundKeepaliveTimer ??= Timer.periodic(const Duration(seconds: 30), (
      _,
    ) {
      if (_disposed || isHost || _startedHandoffCartridges.isEmpty) return;
      final audio = _audioHandler;
      if (audio == null || !audio.isPlaying) return;
      unawaited(_publishLocalStateToCartridges());
    });
  }

  void _stopOutboundKeepaliveTimer() {
    _outboundKeepaliveTimer?.cancel();
    _outboundKeepaliveTimer = null;
  }

  void _scheduleOutboundPublish() {
    if (_disposed || isHost || _startedHandoffCartridges.isEmpty) return;
    _outboundPublishDebounce?.cancel();
    _outboundPublishDebounce = Timer(const Duration(milliseconds: 250), () {
      _outboundPublishDebounce = null;
      if (_disposed || isHost || _startedHandoffCartridges.isEmpty) return;
      unawaited(_publishLocalStateToCartridges());
    });
  }

  HandoffLocalState? _buildLocalStateSnapshot() {
    final audio = _audioHandler;
    if (audio == null) return null;
    final current = audio.currentTrack;
    HandoffRemoteTrack toRemoteTrack(GenericSong song) {
      return HandoffRemoteTrack(
        id: song.id,
        source: song.source,
        title: song.title,
        artists: song.artists
            .map((a) => {'id': a.id, 'name': a.name})
            .toList(growable: false),
        album: song.album != null
            ? {
                'id': song.album!.id,
                'name': song.album!.title,
                if (song.album!.thumbnailUrl.isNotEmpty)
                  'thumbnailUrl': song.album!.thumbnailUrl,
              }
            : null,
        thumbnailUrl: song.thumbnailUrl.isNotEmpty ? song.thumbnailUrl : null,
        durationMs: song.durationSecs * 1000,
      );
    }

    final idx = audio.currentIndex;
    final queue = audio.queueTracks;
    final prevTracks = <HandoffRemoteTrack>[];
    if (idx > 0 && idx <= queue.length) {
      for (var i = idx - 1; i >= 0 && prevTracks.length < 5; i--) {
        if (queue[i].isNarration) continue;
        prevTracks.insert(0, toRemoteTrack(queue[i]));
      }
    }
    final nextTracks = <HandoffRemoteTrack>[];
    if (idx >= 0 && idx + 1 < queue.length) {
      for (var i = idx + 1; i < queue.length && nextTracks.length < 10; i++) {
        if (queue[i].isNarration) continue;
        nextTracks.add(toRemoteTrack(queue[i]));
      }
    }

    final repeatMode = switch (audio.repeatMode) {
      RepeatMode.one => 'track',
      RepeatMode.all => 'context',
      RepeatMode.off => 'off',
    };
    final ctx = audio.playbackContext;
    final serializedCtx = _serializeContext(ctx);

    return HandoffLocalState(
      isPlaying: audio.isPlaying,
      isPaused: !audio.isPlaying && current != null,
      isBuffering: audio.isBuffering || audio.isLoading,
      positionMs: audio.position.inMilliseconds,
      durationMs: audio.duration.inMilliseconds,
      shuffle: audio.shuffleEnabled,
      repeatMode: repeatMode,
      volume: audio.volume,
      track: current != null ? toRemoteTrack(current) : null,
      prevTracks: prevTracks,
      nextTracks: nextTracks,
      contextType: serializedCtx.type,
      contextId: serializedCtx.id,
      contextSource: serializedCtx.source,
      contextName: (ctx != null && ctx.name.isNotEmpty) ? ctx.name : null,
      contextIndex: idx < 0 ? 0 : idx,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  static ({String? type, String? id, String? source}) _serializeContext(
    PlaybackContext? ctx,
  ) {
    if (ctx == null || ctx.id.trim().isEmpty) {
      return (type: null, id: null, source: null);
    }
    final id = ctx.id.trim();
    final src = ctx.source.trim().toLowerCase();
    final source = src.isNotEmpty ? src : null;
    switch (ctx.type) {
      case PlaybackContextType.playlist:
        return (
          type: id == likedSongsPlaylistId ? 'liked_songs' : 'playlist',
          id: id,
          source: source,
        );
      case PlaybackContextType.album:
        return (type: 'album', id: id, source: source);
      case PlaybackContextType.artist:
        return (type: 'artist', id: id, source: source);
      case PlaybackContextType.show:
        return (type: 'show', id: id, source: source);
      case PlaybackContextType.dj:
        return (type: 'dj', id: id, source: source);
      case PlaybackContextType.searchResults:
      case PlaybackContextType.unknown:
        return (type: null, id: null, source: null);
    }
  }

  @visibleForTesting
  HandoffLocalState? buildLocalStateSnapshotForTesting() =>
      _buildLocalStateSnapshot();

  @visibleForTesting
  Future<void> handleCartridgeCommandForTesting(HandoffIncomingCommand cmd) =>
      _onCartridgeCommand(cmd);

  Future<void> _publishLocalStateToCartridges() async {
    final manager = _handoffManager;
    if (manager == null || isHost || _startedHandoffCartridges.isEmpty) return;
    if (_audioHandler?.currentTrack?.isNarration == true) {
      // Hold outbound cartridge handoff state updates during brief DJ speech clips.
      return;
    }
    final state = _buildLocalStateSnapshot();
    if (state == null) return;
    for (final id in _startedHandoffCartridges.keys.toList(growable: false)) {
      final source = manager.getSource(id);
      if (source == null) continue;
      final trackSource = state.track?.source.toLowerCase();
      if (trackSource != null &&
          source.supportedSources.isNotEmpty &&
          !source.supportedSources.contains('*') &&
          !source.supportedSources.contains(trackSource)) {
        // Still publish playback/pause state without foreign track URI
        final stripped = HandoffLocalState(
          isPlaying: state.isPlaying,
          isPaused: state.isPaused,
          isBuffering: state.isBuffering,
          positionMs: state.positionMs,
          durationMs: state.durationMs,
          shuffle: state.shuffle,
          repeatMode: state.repeatMode,
          volume: state.volume,
          timestampMs: state.timestampMs,
        );
        await source.publishLocalState(stripped);
      } else {
        await source.publishLocalState(state);
      }
    }
  }

  void _reconcileDiscoveryWithPreferences() {
    if (_disposed) return;
    if (!_isLanConnectEnabled) {
      if (isLinked) {
        unlink(localResumed: false);
      }
      if (_discoveryStarted || _discoveryStartFuture != null) {
        stopDiscovery();
      }
      return;
    }
    if (_isAppForegrounded &&
        !_discoveryStarted &&
        _discoveryStartFuture == null) {
      startDiscovery();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    handleAppLifecycleState(state);
  }

  void handleAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _isAppForegrounded = true;
        if (_isLanConnectEnabled &&
            !_discoveryStarted &&
            _discoveryStartFuture == null) {
          startDiscovery();
        }
        unawaited(_reconcileHandoffCartridges());
        for (final source in _startedHandoffCartridges.values.toList(
          growable: false,
        )) {
          if (!source.status.isConnected) {
            unawaited(source.refresh());
          }
        }
        _syncPlatformRemoteVolumeControl();
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _isAppForegrounded = false;
        _syncPlatformRemoteVolumeControl();
        if (!isLinked &&
            _phase != ConnectPhase.pairing &&
            (_discoveryStarted || _discoveryStartFuture != null)) {
          stopDiscovery();
        }
      case AppLifecycleState.inactive:
        break;
    }
  }

  Future<void> _initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    var deviceId = prefs.getString(_keyLocalDeviceId);
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = _generateDeviceId();
      await prefs.setString(_keyLocalDeviceId, deviceId);
    }

    _localDeviceId = deviceId;
    _localDeviceName = await _resolveLocalDeviceName();
    final loweredHost = _localDeviceName.trim().toLowerCase();
    if (loweredHost == 'localhost' || loweredHost == 'localhost.localdomain') {
      if (Platform.isAndroid) {
        _localDeviceName = 'Android device';
      } else if (Platform.isIOS) {
        _localDeviceName = 'iPhone';
      }
    }
    if (_localDeviceName.trim().endsWith(".local")) {
      // macOS has a weird tendency of ending MacBook names with .local. No idea why.
      _localDeviceName = _localDeviceName.trim().replaceAll(
        RegExp(r'\.local$'),
        '',
      );
    }
    if (_localDeviceName.trim().isEmpty) {
      _localDeviceName = '${Platform.operatingSystem} device';
    }

    final preferredJson = prefs.getString(_keyPreferredModesByDevice);
    if (preferredJson != null && preferredJson.isNotEmpty) {
      try {
        final decoded = json.decode(preferredJson) as Map<String, dynamic>;
        _preferredModesByDevice
          ..clear()
          ..addEntries(
            decoded.entries.map(
              (entry) => MapEntry(
                entry.key,
                ConnectLinkModeJson.fromJson(entry.value as String?),
              ),
            ),
          );
      } catch (_) {
        _preferredModesByDevice.clear();
      }
    }

    logger.d(
      '[Handoff] Initialized local device id=$_localDeviceId name=$_localDeviceName platform=$localPlatform',
    );
    await _startOutputRouteMonitoring();
    notifyListeners();
  }

  Future<String> _resolveLocalDeviceName() async {
    if (Platform.isAndroid) {
      try {
        final info = await DeviceInfoPlugin().androidInfo;
        final model = info.model.trim();
        if (model.isNotEmpty) return model;
        return 'Android device';
      } catch (error) {
        logger.w(
          '[Handoff] Failed to resolve Android make/model',
          error: error,
        );
      }
    }

    if (Platform.isIOS) {
      try {
        final info = await DeviceInfoPlugin().iosInfo;
        final name = info.name.trim();
        if (name.isNotEmpty && name.toLowerCase() != 'iphone') {
          return name;
        }
        final modelName = info.modelName.trim();
        if (modelName.isNotEmpty) return modelName;
        final model = info.model.trim();
        if (model.isNotEmpty) return model;
        return 'iOS device';
      } catch (error) {
        logger.w(
          '[Handoff] Failed to resolve iOS device name',
          error: error,
        );
      }
    }

    final host = Platform.localHostname.trim();
    if (host.isNotEmpty) return host;
    return '${Platform.operatingSystem} device';
  }

  @override
  bool get isLinked => _linkedDeviceId != null;

  @override
  bool get isHost => _role == ConnectRole.host;

  @override
  bool get isTarget => _role == ConnectRole.target;
  String get localPlatform => Platform.operatingSystem;

  final StreamController<RemoteVolumeFeedbackEvent>
  _remoteVolumeFeedbackController =
      StreamController<RemoteVolumeFeedbackEvent>.broadcast();
  Stream<RemoteVolumeFeedbackEvent> get remoteVolumeFeedbackStream =>
      _remoteVolumeFeedbackController.stream;
  bool _remoteVolumeInterceptorEnabled = false;
  bool _remoteVolumeChannelBound = false;
  String? _suppressedAutoLinkCartridgeId;
  String? _suppressedAutoLinkDeviceId;
  bool _lastLocalIsPlaying = false;
  final Map<String, GenericSong> _remoteHydratedTracks =
      <String, GenericSong>{};
  final Set<String> _remoteHydratingKeys = <String>{};
  final Map<String, DateTime> _remoteHydrateFailedAt = <String, DateTime>{};
  final Map<String, String> _remoteContextTitles = <String, String>{};
  final Set<String> _remoteContextTitleFetching = <String>{};
  DateTime? _lastRemoteHydrateAt;
  Timer? _remoteHydrateRetryTimer;
  HandoffRemotePlayerState? _lastMirroredRemoteState;

  void _ensureRemoteVolumeChannelBound() {
    if ((!Platform.isIOS && !Platform.isAndroid) || _remoteVolumeChannelBound) {
      return;
    }
    _remoteVolumeChannelBound = true;
    _remoteVolumeChannel.setMethodCallHandler((call) async {
      if (call.method == 'onHardwareVolumeDelta') {
        final args = call.arguments;
        final delta = args is Map ? (args['delta'] as num?)?.toDouble() : null;
        if (delta == null || !delta.isFinite) return;
        _adjustRemoteVolumeByDelta(delta > 0 ? 0.05 : -0.05);
      }
    });
  }

  bool get canControlRemoteVolume {
    if (!isHost || !isLinked) return false;
    if (isCartridgeHandoffActive) {
      return activeCartridgeDevice?.supportsVolume ?? false;
    }
    return true;
  }

  bool get _canControlRemoteVolume => canControlRemoteVolume;

  double get effectiveRemoteVolume =>
      (_activeRemoteVolume ?? activeCartridgeDevice?.volume ?? 0.5)
          .clamp(0.0, 1.0)
          .toDouble();

  void _emitRemoteVolumeFeedback(double volume01) {
    if (_disposed || _remoteVolumeFeedbackController.isClosed) return;
    final name =
        activeOutputDeviceName ??
        activeCartridgeDevice?.name ??
        _linkedPeerName ??
        'Remote Device';
    _remoteVolumeFeedbackController.add(
      RemoteVolumeFeedbackEvent(
        deviceName: name,
        handoffType: _linkedDeviceType ?? HandoffDeviceType.desktop,
        cartridgeDeviceKind: isCartridgeHandoffActive
            ? activeCartridgeDevice?.kind
            : null,
        volume01: volume01.clamp(0.0, 1.0).toDouble(),
      ),
    );
  }

  void adjustRemoteVolume(double delta, {bool showHud = false}) {
    if (!canControlRemoteVolume) return;
    setRemoteVolume(
      (effectiveRemoteVolume + delta).clamp(0.0, 1.0).toDouble(),
      showHud: showHud,
    );
  }

  void _adjustRemoteVolumeByDelta(double delta) =>
      adjustRemoteVolume(delta, showHud: true);

  void toggleRemoteMute({bool showHud = false}) {
    if (!canControlRemoteVolume) return;
    final current = effectiveRemoteVolume;
    if (current > 0.001) {
      _lastNonZeroRemoteVolume = current;
      setRemoteVolume(0.0, showHud: showHud);
    } else {
      final restored =
          (_lastNonZeroRemoteVolume != null &&
              _lastNonZeroRemoteVolume! > 0.001)
          ? _lastNonZeroRemoteVolume!
          : 0.5;
      setRemoteVolume(restored, showHud: showHud);
    }
  }

  void _syncPlatformRemoteVolumeControl() {
    if (!isMobilePlatform) return;
    final active = _canControlRemoteVolume;
    final volume = (_activeRemoteVolume ?? activeCartridgeDevice?.volume ?? 0.5)
        .clamp(0.0, 1.0)
        .toDouble();

    if (Platform.isAndroid) {
      _audioHandler?.syncRemoteAndroidPlaybackInfo(
        active: active,
        volume01: volume,
      );
    }
    if (Platform.isIOS || Platform.isAndroid) {
      _ensureRemoteVolumeChannelBound();
      final shouldEnable = active && _isAppForegrounded;
      if (shouldEnable != _remoteVolumeInterceptorEnabled) {
        _remoteVolumeInterceptorEnabled = shouldEnable;
        unawaited(
          _remoteVolumeChannel
              .invokeMethod<bool>(shouldEnable ? 'enable' : 'disable')
              .catchError((_) => false),
        );
      }
    }
  }

  void bindAudioHandler(WispAudioHandler audioHandler) {
    if (identical(_audioHandler, audioHandler)) return;
    _audioHandler?.removeListener(_onAudioHandlerChanged);
    _audioHandler = audioHandler;
    audioHandler.addListener(_onAudioHandlerChanged);
    audioHandler.bindRemoteVolumeHandlers(
      onSet: (volume01) {
        if (!_canControlRemoteVolume) return;
        setRemoteVolume(volume01, showHud: true);
      },
      onAdjust: (direction) {
        if (!_canControlRemoteVolume) return;
        double delta = 0.0;
        if (direction == audio_service.AndroidVolumeDirection.raise) {
          delta = 0.05;
        } else if (direction == audio_service.AndroidVolumeDirection.lower) {
          delta = -0.05;
        }
        if (delta == 0.0) {
          _emitRemoteVolumeFeedback(
            _activeRemoteVolume ?? activeCartridgeDevice?.volume ?? 0.5,
          );
          return;
        }
        _adjustRemoteVolumeByDelta(delta);
      },
    );
    _onAudioHandlerChanged();
    _syncPlatformRemoteVolumeControl();
  }

  /// Fires on every WispAudioHandler.notifyListeners() call (playback
  /// state, queue, volume, output devices, etc.) — not just output-device
  /// changes. That's fine: _updateAvailableOutputDevices() is cheap and
  /// only notifies our own listeners when something it cares about
  /// actually changed, so unrelated handler updates are a no-op here.
  List<AudioOutputDevice>? _lastAudioOutputDevices;
  String? _lastActiveOutputDeviceId;

  void _onAudioHandlerChanged() {
    final audio = _audioHandler;
    if (audio == null) return;
    final playing = audio.isPlaying;
    if (!isHost && playing != _lastLocalIsPlaying) {
      _lastLocalIsPlaying = playing;
      _suppressedAutoLinkCartridgeId = null;
      _suppressedAutoLinkDeviceId = null;
    } else {
      _lastLocalIsPlaying = playing;
    }
    if (!isHost && _startedHandoffCartridges.isNotEmpty) {
      _scheduleOutboundPublish();
    }
    final devices = audio.outputDevices;
    final activeId = audio.activeOutputDevice?.id;
    if (identical(devices, _lastAudioOutputDevices) &&
        activeId == _lastActiveOutputDeviceId) {
      return;
    }
    _lastAudioOutputDevices = devices;
    _lastActiveOutputDeviceId = activeId;
    _updateAvailableOutputDevices(devices.toSet());
  }

  void bindPlaybackCoordinator(PlaybackCoordinator playbackCoordinator) {
    if (identical(_playbackCoordinator, playbackCoordinator)) return;
    _playbackCoordinator = playbackCoordinator;
    playbackCoordinator.bindTransport(this);
  }

  Future<void> requestPlay() async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.play();
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;
    if (!isLinked) {
      if (audio.currentTrack != null) {
        await audio.play();
      } else if (audio.queueTracks.isNotEmpty) {
        await audio.playTrack(audio.queueTracks.first);
      }
      return;
    }

    await _requestCommand(_cmdPlay);
  }

  Future<void> requestPause() async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.pause();
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;
    if (!isLinked) {
      await audio.pause();
      return;
    }

    await _requestCommand(_cmdPause);
  }

  Future<void> requestSeek(Duration position) async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.seek(position);
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;
    if (!isLinked) {
      await audio.seek(position);
      return;
    }

    await _requestCommand(
      _cmdSeek,
      payload: {'position_ms': position.inMilliseconds},
    );
  }

  Future<void> requestSkipNext() async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.skipNext();
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;
    if (!isLinked) {
      await audio.skipNext();
      return;
    }

    await _requestCommand(_cmdSkipNext);
  }

  Future<void> requestSkipPrevious() async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.skipPrevious();
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;
    if (!isLinked) {
      await audio.skipPrevious();
      return;
    }

    await _requestCommand(_cmdSkipPrevious);
  }

  Future<void> requestToggleShuffle() async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.toggleShuffle();
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;
    if (!isLinked) {
      audio.toggleShuffle();
      return;
    }

    await _requestCommand(_cmdToggleShuffle);
  }

  Future<void> requestToggleRepeat() async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.toggleRepeat();
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;
    if (!isLinked) {
      audio.toggleRepeat();
      return;
    }

    await _requestCommand(_cmdToggleRepeat);
  }

  Future<void> requestPlayQueueIndex(int index) async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.playQueueIndex(index);
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;

    if (!isLinked) {
      if (index < 0 || index >= audio.queueTracks.length) return;
      await audio.playTrack(audio.queueTracks[index], addToQueue: false);
      return;
    }

    await _requestCommand(_cmdPlayQueueIndex, payload: {'index': index});
  }

  Future<void> requestRemoveFromQueue(int index) async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.removeFromQueue(index);
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;

    if (!isLinked) {
      audio.removeFromQueue(index);
      return;
    }

    await _requestCommand(_cmdRemoveFromQueue, payload: {'index': index});
  }

  Future<void> requestClearQueue() async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.clearQueue();
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;

    if (!isLinked) {
      audio.clearQueue();
      return;
    }

    await _requestCommand(_cmdClearQueue);
  }

  Future<void> requestReorderQueue(int oldIndex, int newIndex) async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.reorderQueue(oldIndex, newIndex);
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;

    if (!isLinked) {
      audio.reorderQueue(oldIndex, newIndex);
      return;
    }

    await _requestCommand(
      _cmdReorderQueue,
      payload: {'old_index': oldIndex, 'new_index': newIndex},
    );
  }

  Future<void> requestSetQueue(
    List<GenericSong> tracks, {
    int startIndex = 0,
    bool play = true,
    PlaybackContext? playbackContext,
    bool shuffleEnabled = false,
    List<GenericSong>? originalQueue,
  }) async {
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.setQueue(
        tracks,
        startIndex: startIndex,
        play: play,
        playbackContext: playbackContext,
        shuffleEnabled: shuffleEnabled,
        originalQueue: originalQueue,
      );
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;

    if (!isLinked) {
      await audio.setQueue(
        tracks,
        startIndex: startIndex,
        play: play,
        playbackContext: playbackContext,
        shuffleEnabled: shuffleEnabled,
        originalQueue: originalQueue,
      );
      return;
    }

    await _requestCommand(
      _cmdSetQueue,
      payload: {
        'tracks': tracks.map((t) => t.toJson()).toList(growable: false),
        'start_index': startIndex,
        'play': play,
        'context': playbackContext?.toJson(),
        'shuffle_enabled': shuffleEnabled,
        'original_queue': originalQueue
            ?.map((t) => t.toJson())
            .toList(growable: false),
      },
    );
  }

  Future<void> _sendLinkedCommand(
    String command, {
    Map<String, dynamic> payload = const {},
  }) async {
    if (!isLinked) return;
    if (isCartridgeHandoffActive) {
      await _sendCartridgeCommand(command, payload);
      return;
    }
    await _requestCommand(command, payload: payload);
  }

  Future<void> selectCartridgeDevice(
    String cartridgeId,
    String targetDeviceId,
  ) async {
    final manager = _handoffManager;
    final source = manager?.getSource(cartridgeId);
    if (manager == null || source == null) {
      setError('Handoff cartridge "$cartridgeId" is not available.');
      return;
    }

    // Mutually exclusive with LAN Handoff
    if (isLinked && !isCartridgeHandoffActive) {
      unlink(localResumed: false);
    }
    _manualAudioOutputDevice = null;
    _clearError();

    final cluster = manager.latestClusters[cartridgeId];
    HandoffRemoteDevice? targetDevice;
    if (cluster != null) {
      for (final d in cluster.devices) {
        if (d.id == targetDeviceId) {
          targetDevice = d;
          break;
        }
      }
    }

    final shouldPlay = _audioHandler?.isPlaying ?? true;
    final alreadyActive =
        cluster != null && cluster.activeDeviceId == targetDeviceId;
    if (!alreadyActive && source.supportsTransfer) {
      final result = await source.transferTo(targetDeviceId, play: shouldPlay);
      if (!result.ok) {
        setError(result.error ?? 'Failed to transfer playback to remote device.');
        return;
      }
    }

    _suppressedAutoLinkCartridgeId = null;
    _suppressedAutoLinkDeviceId = null;
    _activeHandoffCartridgeId = cartridgeId;
    _linkedDeviceId = targetDeviceId;
    _linkedPeerName = targetDevice?.name ?? targetDeviceId;
    _linkedDeviceType =
        targetDevice?.kind.toHandoffDeviceType() ?? HandoffDeviceType.desktop;
    _activeConnectionKind = ConnectionKind.handoff;
    _role = ConnectRole.host;
    _activeLinkMode = ConnectLinkMode.controlOnly;
    _activeRemoteVolume = targetDevice?.volume;
    _lastNonZeroRemoteVolume =
        (targetDevice?.volume != null && targetDevice!.volume! > 0.001)
        ? targetDevice.volume
        : null;
    _audioHandler?.setIsHandoffHost(true);
    _setPhase(ConnectPhase.linkedSyncing);

    unawaited(_pauseLocalPlaybackAsHost());

    if (cluster?.remotePlayer != null) {
      _mirrorRemotePlayerState(cluster!.remotePlayer!);
    } else {
      markLinkedPlaying(
        isPlaying: shouldPlay,
        position: _audioHandler?.position ?? Duration.zero,
      );
    }
    _syncPlatformRemoteVolumeControl();
    notifyListeners();
  }

  Future<void> _sendCartridgeCommand(
    String command,
    Map<String, dynamic> payload,
  ) async {
    final cartridgeId = _activeHandoffCartridgeId;
    final targetDeviceId = _linkedDeviceId;
    final source = cartridgeId == null
        ? null
        : _handoffManager?.getSource(cartridgeId);
    if (source == null || targetDeviceId == null) return;

    String? action;
    var mappedPayload = <String, dynamic>{};

    switch (command) {
      case _cmdPlay:
        action = 'resume';
        _setLinkedPlaybackState(
          isPlaying: true,
          position: linkedInterpolatedPosition,
        );
        break;
      case _cmdPause:
        action = 'pause';
        _setLinkedPlaybackState(
          isPlaying: false,
          position: linkedInterpolatedPosition,
        );
        break;
      case _cmdSeek:
        final posMs = (payload['position_ms'] as num?)?.toInt() ?? 0;
        action = 'seek';
        mappedPayload = {'positionMs': posMs};
        _setLinkedPlaybackState(
          isPlaying: _linkedIsPlaying,
          position: Duration(milliseconds: posMs),
        );
        break;
      case _cmdSkipNext:
        action = 'skip_next';
        break;
      case _cmdSkipPrevious:
        action = 'skip_prev';
        break;
      case _cmdToggleShuffle:
        action = 'set_shuffle';
        mappedPayload = {'enabled': !(_audioHandler?.shuffleEnabled ?? false)};
        break;
      case _cmdToggleRepeat:
        final current = _audioHandler?.repeatMode ?? RepeatMode.off;
        final (next, nextLocal) = switch (current) {
          RepeatMode.off => ('context', RepeatMode.all),
          RepeatMode.all => ('track', RepeatMode.one),
          RepeatMode.one => ('off', RepeatMode.off),
        };
        _audioHandler?.setPassiveRepeatMode(nextLocal);
        action = 'set_repeat';
        mappedPayload = {'mode': next};
        break;
      case _cmdSetQueue:
        action = 'play_context';
        final ctxMap = payload['context'];
        final ctx = ctxMap is Map<String, dynamic>
            ? PlaybackContext.fromJson(ctxMap)
            : null;
        final serializedCtx = _serializeContext(ctx);
        String? trackId;
        String? trackSource;
        final rawTracks = payload['tracks'];
        final startIdx = (payload['start_index'] as num?)?.toInt() ?? 0;
        if (rawTracks is List &&
            startIdx >= 0 &&
            startIdx < rawTracks.length &&
            rawTracks[startIdx] is Map) {
          final tm = (rawTracks[startIdx] as Map).cast<String, dynamic>();
          final tId = tm['id']?.toString() ?? '';
          final tSrc = tm['source']?.toString().toLowerCase() ?? '';
          if (tId.isNotEmpty) {
            trackId = tId;
            if (tSrc.isNotEmpty) {
              trackSource = tSrc;
            }
          }
        }
        mappedPayload = {
          if (serializedCtx.type != null) 'contextType': serializedCtx.type,
          if (serializedCtx.id != null) 'contextId': serializedCtx.id,
          if (serializedCtx.source != null)
            'contextSource': serializedCtx.source,
          'trackId': ?trackId,
          'trackSource': ?trackSource,
          'play': payload['play'] != false,
        };
        break;
      default:
        return;
    }

    final result = await source.sendCommand(
      action,
      mappedPayload,
      targetDeviceId: targetDeviceId,
    );
    if (!result.ok) {
      logger.w(
        '[Handoff] Cartridge command $action failed on $cartridgeId: ${result.error}',
      );
    }
  }

  void setRemoteVolume(double volume01, {bool showHud = false}) {
    final cartridgeId = _activeHandoffCartridgeId;
    final targetDeviceId = _linkedDeviceId;
    final isLanHost =
        cartridgeId == null && isHost && isLinked && targetDeviceId != null;
    if ((cartridgeId == null || targetDeviceId == null) && !isLanHost) {
      return;
    }

    final clamped = volume01.clamp(0.0, 1.0).toDouble();
    if (clamped > 0.001) {
      _lastNonZeroRemoteVolume = clamped;
    }
    _activeRemoteVolume = clamped;
    _pendingRemoteVolume = clamped;
    _syncPlatformRemoteVolumeControl();
    if (showHud) {
      _emitRemoteVolumeFeedback(clamped);
    }
    notifyListeners();

    _remoteVolumeThrottleTimer ??= Timer(const Duration(milliseconds: 150), () {
      _remoteVolumeThrottleTimer = null;
      final vol = _pendingRemoteVolume;
      _pendingRemoteVolume = null;
      if (vol == null) return;
      final cid = _activeHandoffCartridgeId;
      final tid = _linkedDeviceId;
      if (cid != null && tid != null) {
        final src = _handoffManager?.getSource(cid);
        if (src == null) return;
        unawaited(src.setVolume(tid, vol));
      } else if (isHost && isLinked) {
        unawaited(sendSetVolumeCommand(vol));
      }
    });
  }

  void _syncLocalCartridgeDeviceIdsToTransport() {
    final manager = _handoffManager;
    final ids = <String, String>{};
    if (manager != null) {
      for (final entry in manager.latestStatuses.entries) {
        final localId = entry.value.localDeviceId?.trim();
        if (localId != null && localId.isNotEmpty) {
          ids[entry.key.trim().toLowerCase()] = localId;
        }
      }
      for (final entry in manager.latestClusters.entries) {
        final localId = entry.value.localDeviceId?.trim();
        if (localId != null && localId.isNotEmpty) {
          ids[entry.key.trim().toLowerCase()] = localId;
        }
      }
    }
    _transport.setLocalCartridgeDeviceIds(ids);
  }

  void _onCartridgeStatus(HandoffConnectionStatus status) {
    _syncLocalCartridgeDeviceIdsToTransport();
    notifyListeners();
  }

  @visibleForTesting
  void handleCartridgeClusterForTesting(HandoffClusterSnapshot cluster) {
    _onCartridgeCluster(cluster);
  }

  void _attachCartridgeRemoteSession(
    HandoffClusterSnapshot cluster,
    HandoffRemoteDevice activeDevice,
  ) {
    _manualAudioOutputDevice = null;
    _clearError();
    _activeHandoffCartridgeId = cluster.cartridgeId;
    _linkedDeviceId = activeDevice.id;
    _linkedPeerName = activeDevice.name;
    _linkedDeviceType = activeDevice.kind.toHandoffDeviceType();
    _activeConnectionKind = ConnectionKind.handoff;
    _role = ConnectRole.host;
    _activeLinkMode = ConnectLinkMode.controlOnly;
    _activeRemoteVolume = activeDevice.volume;
    _lastNonZeroRemoteVolume =
        (activeDevice.volume != null && activeDevice.volume! > 0.001)
        ? activeDevice.volume
        : null;
    _audioHandler?.setIsHandoffHost(true);
    _setPhase(ConnectPhase.linkedSyncing);

    unawaited(_pauseLocalPlaybackAsHost());

    if (cluster.remotePlayer != null) {
      _mirrorRemotePlayerState(cluster.remotePlayer!);
    }
    _syncPlatformRemoteVolumeControl();
    logger.i(
      '[Handoff] Auto-linked to active remote device "${activeDevice.name}" on "${cluster.cartridgeId}".',
    );
  }

  void _onCartridgeCluster(HandoffClusterSnapshot cluster) {
    _syncLocalCartridgeDeviceIdsToTransport();
    if (isCartridgeHandoffActive &&
        _activeHandoffCartridgeId == cluster.cartridgeId) {
      final activeId = cluster.activeDeviceId;
      final localId = cluster.localDeviceId;
      if (activeId != null &&
          localId != null &&
          activeId.isNotEmpty &&
          activeId == localId) {
        logger.i(
          '[Handoff] Active device moved back to local wisp device for "${cluster.cartridgeId}".',
        );
        unlink(localResumed: true, notifyPeer: false);
        return;
      }

      final active = cluster.activeDevice;
      if (activeId == null || activeId.isEmpty || active == null) {
        logger.i(
          '[Handoff] Remote active device disappeared for "${cluster.cartridgeId}"; detaching locally.',
        );
        unlink(localResumed: true, notifyPeer: false, resumePlaying: false);
        return;
      }
      _linkedPeerName = active.name;
      _linkedDeviceType = active.kind.toHandoffDeviceType();
      if (active.volume != null && _pendingRemoteVolume == null) {
        _activeRemoteVolume = active.volume;
      }
      if (cluster.remotePlayer != null) {
        _mirrorRemotePlayerState(cluster.remotePlayer!);
      }
      _syncPlatformRemoteVolumeControl();
    } else if (!isLinked) {
      final activeId = cluster.activeDeviceId;
      final localId = cluster.localDeviceId;
      if (_suppressedAutoLinkCartridgeId == cluster.cartridgeId &&
          _suppressedAutoLinkDeviceId != activeId) {
        _suppressedAutoLinkCartridgeId = null;
        _suppressedAutoLinkDeviceId = null;
      }

      final active = cluster.activeDevice;
      final rp = cluster.remotePlayer;
      final localBusy =
          (_audioHandler?.isPlaying ?? false) ||
          (_audioHandler?.isLoading ?? false);
      final isSuppressed =
          _suppressedAutoLinkCartridgeId == cluster.cartridgeId &&
          _suppressedAutoLinkDeviceId == activeId;
      final reachableViaLan =
          active != null && findMatchingLanPeerForCartridgeDevice(active) != null;

      if (activeId != null &&
          activeId.isNotEmpty &&
          activeId != localId &&
          active != null &&
          !active.isLocal &&
          active.canControl &&
          rp != null &&
          rp.isPlaying &&
          !rp.isPaused &&
          !localBusy &&
          !isSuppressed &&
          !reachableViaLan) {
        _attachCartridgeRemoteSession(cluster, active);
      }
    }
    notifyListeners();
  }

  String _remoteTrackCacheKey(HandoffRemoteTrack t) {
    final rawUri = (t.uri ?? '').trim();
    if (rawUri.isNotEmpty) return rawUri.toLowerCase();
    final source = t.source.trim().toLowerCase();
    return '$source:track:${t.id.trim()}';
  }

  bool _needsMetadataHydration(HandoffRemoteTrack t) {
    final id = t.id.trim();
    if (id.isEmpty) return false;
    final title = t.title.trim();
    if (title.isEmpty || title == id) return true;
    if (t.artists.isEmpty) return true;
    if (t.thumbnailUrl == null || t.thumbnailUrl!.trim().isEmpty) return true;
    return false;
  }

  void _scheduleRemoteTrackHydration(List<HandoffRemoteTrack> items) {
    if (_disposed || _metadataManager == null || items.isEmpty) return;
    final now = DateTime.now();
    final pending = <HandoffRemoteTrack>[];
    final seen = <String>{};
    for (final item in items) {
      final key = _remoteTrackCacheKey(item);
      if (!seen.add(key)) continue;
      if (_remoteHydratedTracks.containsKey(key)) continue;
      if (_remoteHydratingKeys.contains(key)) continue;
      final failedAt = _remoteHydrateFailedAt[key];
      if (failedAt != null && now.difference(failedAt).inSeconds < 15) {
        continue;
      }
      pending.add(item);
    }
    if (pending.isEmpty) return;

    final lastAt = _lastRemoteHydrateAt;
    if (lastAt != null) {
      final elapsed = now.difference(lastAt);
      const minInterval = Duration(milliseconds: 800);
      if (elapsed < minInterval) {
        _remoteHydrateRetryTimer?.cancel();
        _remoteHydrateRetryTimer = Timer(minInterval - elapsed, () {
          if (_disposed || !isCartridgeHandoffActive) return;
          final state = _lastMirroredRemoteState;
          if (state != null) {
            _mirrorRemotePlayerState(state);
          }
        });
        return;
      }
    }

    _lastRemoteHydrateAt = now;
    final batchKeys = <String>[];
    for (final item in pending) {
      final key = _remoteTrackCacheKey(item);
      _remoteHydratingKeys.add(key);
      batchKeys.add(key);
    }
    unawaited(_hydrateRemoteTracks(pending, batchKeys));
  }

  bool _isPlayableRemoteTrack(HandoffRemoteTrack t) {
    final uri = (t.uri ?? '').trim().toLowerCase();
    if (uri.isEmpty) return t.id.trim().isNotEmpty;
    if (uri == 'spotify:delimiter' ||
        uri.startsWith('spotify:ad:') ||
        uri.startsWith('spotify:local:') ||
        uri.startsWith('spotify:meta:')) {
      return false;
    }
    return t.id.trim().isNotEmpty;
  }

  Future<void> _hydrateRemoteTracks(
    List<HandoffRemoteTrack> pending,
    List<String> batchKeys,
  ) async {
    final metadata = _metadataManager;
    try {
      if (metadata == null) return;
      final tracksBySource = <String, List<HandoffRemoteTrack>>{};
      final episodes = <HandoffRemoteTrack>[];
      for (final item in pending) {
        final uri = (item.uri ?? '').toLowerCase();
        if (uri.contains(':episode:')) {
          episodes.add(item);
        } else {
          final src = item.source.trim().toLowerCase();
          tracksBySource.putIfAbsent(src, () => <HandoffRemoteTrack>[]).add(item);
        }
      }

      void emitProgressiveUpdate() {
        if (isCartridgeHandoffActive &&
            !_disposed &&
            _lastMirroredRemoteState != null) {
          _mirrorRemotePlayerState(_lastMirroredRemoteState!);
        }
      }

      const chunkSize = 6;
      for (final entry in tracksBySource.entries) {
        final source = entry.key.isEmpty ? null : entry.key;
        final allItems = entry.value;
        for (var i = 0; i < allItems.length; i += chunkSize) {
          if (_disposed || !isCartridgeHandoffActive) return;
          final end = (i + chunkSize) > allItems.length
              ? allItems.length
              : (i + chunkSize);
          final chunk = allItems.sublist(i, end);
          final ids = chunk.map((e) => e.id).toList(growable: false);
          final resolvedById = <String, GenericSong>{};
          try {
            final songs = await metadata
                .getTracks(ids, source: source)
                .timeout(const Duration(seconds: 10));
            for (final song in songs) {
              final cleanId = song.id.contains(':')
                  ? song.id.split(':').last
                  : song.id;
              resolvedById[cleanId] = song;
            }
          } catch (e) {
            logger.d('[Handoff] Chunk getTracks hydration fallback: $e');
          }

          final missingItems = chunk
              .where((item) => !resolvedById.containsKey(item.id))
              .toList(growable: false);
          for (var j = 0; j < missingItems.length; j += 3) {
            final subEnd = (j + 3) > missingItems.length
                ? missingItems.length
                : (j + 3);
            final sub = missingItems.sublist(j, subEnd);
            await Future.wait(
              sub.map((item) async {
                try {
                  final song = await metadata
                      .getTrackInfo(item.id, source: source)
                      .timeout(const Duration(seconds: 6));
                  resolvedById[item.id] = song;
                } catch (_) {}
              }),
            );
          }

          var chunkResolvedAny = false;
          for (final item in chunk) {
            final key = _remoteTrackCacheKey(item);
            var resolved = resolvedById[item.id];
            if (resolved != null && resolved.thumbnailUrl.trim().isEmpty) {
              var fallbackCover =
                  (resolved.album?.thumbnailUrl.trim().isNotEmpty == true)
                      ? resolved.album!.thumbnailUrl.trim()
                      : (item.thumbnailUrl?.trim() ?? '');
              if (fallbackCover.isEmpty) {
                try {
                  final refreshed = await metadata
                      .getTrackInfo(
                        item.id,
                        source: source,
                        policy: MetadataFetchPolicy.refreshAlways,
                      )
                      .timeout(const Duration(seconds: 6));
                  if (refreshed.thumbnailUrl.trim().isNotEmpty) {
                    resolved = refreshed;
                    fallbackCover = refreshed.thumbnailUrl.trim();
                  } else if (refreshed.album?.thumbnailUrl.trim().isNotEmpty ==
                      true) {
                    fallbackCover = refreshed.album!.thumbnailUrl.trim();
                  }
                } catch (_) {}
              }
              if (resolved != null &&
                  fallbackCover.isNotEmpty &&
                  resolved.thumbnailUrl.trim().isEmpty) {
                resolved = GenericSong(
                  id: resolved.id,
                  source: resolved.source,
                  title: resolved.title,
                  artists: resolved.artists,
                  thumbnailUrl: fallbackCover,
                  explicit: resolved.explicit,
                  album: resolved.album,
                  durationSecs: resolved.durationSecs,
                  languages: resolved.languages,
                );
              }
            }
            if (resolved != null) {
              _remoteHydratedTracks[key] = resolved;
              _remoteHydrateFailedAt.remove(key);
              chunkResolvedAny = true;
            } else {
              _remoteHydrateFailedAt[key] = DateTime.now();
            }
          }
          if (chunkResolvedAny) {
            emitProgressiveUpdate();
          }
        }
      }

      var episodeResolvedAny = false;
      for (final ep in episodes) {
        if (_disposed || !isCartridgeHandoffActive) return;
        final key = _remoteTrackCacheKey(ep);
        final source = ep.source.trim().isEmpty
            ? null
            : ep.source.trim().toLowerCase();
        try {
          final resolved = await metadata
              .getEpisodeInfo(ep.id, source: source)
              .timeout(const Duration(seconds: 6));
          _remoteHydratedTracks[key] = resolved.toSong();
          _remoteHydrateFailedAt.remove(key);
          episodeResolvedAny = true;
        } catch (_) {
          _remoteHydrateFailedAt[key] = DateTime.now();
        }
      }
      if (episodeResolvedAny) {
        emitProgressiveUpdate();
      }
    } finally {
      for (final key in batchKeys) {
        _remoteHydratingKeys.remove(key);
      }
    }
  }

  PlaybackContext? _buildPlaybackContextFromRemote(
    HandoffRemotePlayerState state,
  ) {
    final rawUri = (state.contextUri ?? '').trim();
    if (rawUri.isEmpty) return null;
    final lower = rawUri.toLowerCase();
    final fallbackSource = (_activeHandoffCartridgeId ??
            state.track?.source ??
            'spotify')
        .toLowerCase();

    PlaybackContextType? type;
    String? id;
    String source = fallbackSource;

    final parts = rawUri.split(':');
    if (parts.length >= 3) {
      source = parts[0].toLowerCase();
    }
    if (lower.endsWith(':collection') && lower.contains(':user:')) {
      type = PlaybackContextType.playlist;
      id = likedSongsPlaylistId;
    } else if (parts.length >= 3) {
      switch (parts[1].toLowerCase()) {
        case 'playlist':
          type = PlaybackContextType.playlist;
          id = parts.last;
        case 'album':
          type = PlaybackContextType.album;
          id = parts.last;
        case 'artist':
          type = PlaybackContextType.artist;
          id = parts.last;
        case 'show':
          type = PlaybackContextType.show;
          id = parts.last;
      }
    }
    if (type == null || id == null || id.isEmpty) return null;

    final inlineTitle = (state.contextTitle ?? '').trim();
    final cachedTitle = _remoteContextTitles[rawUri] ?? '';
    final name = inlineTitle.isNotEmpty
        ? inlineTitle
        : (cachedTitle.isNotEmpty
              ? cachedTitle
              : (id == likedSongsPlaylistId ? likedSongsTitle : ''));
    if (inlineTitle.isNotEmpty) {
      _remoteContextTitles[rawUri] = inlineTitle;
    }
    final ctx = PlaybackContext(type: type, id: id, name: name, source: source);
    if (name.isEmpty) {
      unawaited(_hydrateRemoteContextTitle(ctx, rawUri));
    }
    return ctx;
  }

  Future<void> _hydrateRemoteContextTitle(
    PlaybackContext ctx,
    String rawUri,
  ) async {
    final metadata = _metadataManager;
    if (_disposed ||
        metadata == null ||
        _remoteContextTitleFetching.contains(rawUri)) {
      return;
    }
    _remoteContextTitleFetching.add(rawUri);
    try {
      String? resolvedName;
      switch (ctx.type) {
        case PlaybackContextType.playlist:
          if (isLikedSongsPlaylistId(ctx.id)) {
            resolvedName = likedSongsTitle;
          } else {
            final pl = await metadata
                .getPlaylistInfo(ctx.id, source: ctx.source, limit: 1)
                .timeout(const Duration(seconds: 6));
            resolvedName = pl.title.trim();
          }
        case PlaybackContextType.album:
          final alb = await metadata
              .getAlbumInfo(ctx.id, source: ctx.source)
              .timeout(const Duration(seconds: 6));
          resolvedName = alb.title.trim();
        case PlaybackContextType.artist:
          final art = await metadata
              .getArtistInfo(ctx.id, source: ctx.source)
              .timeout(const Duration(seconds: 6));
          resolvedName = art.name.trim();
        case PlaybackContextType.show:
          final showPage = await metadata
              .getShowInfo(ctx.id, source: ctx.source, limit: 1)
              .timeout(const Duration(seconds: 6));
          resolvedName = showPage.show.title.trim();
        default:
          break;
      }
      if (resolvedName != null && resolvedName.isNotEmpty) {
        _remoteContextTitles[rawUri] = resolvedName;
        if (isCartridgeHandoffActive &&
            !_disposed &&
            _lastMirroredRemoteState != null) {
          _mirrorRemotePlayerState(_lastMirroredRemoteState!);
        }
      }
    } catch (e) {
      logger.d('[Handoff] Failed to resolve remote context title for $rawUri: $e');
    } finally {
      _remoteContextTitleFetching.remove(rawUri);
    }
  }

  Future<void> _expandLocalQueueFromContext(
    PlaybackContext ctx,
    GenericSong anchorTrack,
  ) async {
    final metadata = _metadataManager;
    final audio = _audioHandler;
    if (_disposed || metadata == null || audio == null) return;
    if (ctx.id.isEmpty) return;

    GenericSong playlistItemToSong(PlaylistItem item) => GenericSong(
      id: item.id,
      source: item.source,
      title: item.title,
      artists: item.artists,
      thumbnailUrl: item.thumbnailUrl,
      explicit: item.explicit,
      album: item.album,
      durationSecs: item.durationSecs,
    );

    try {
      final songs = <GenericSong>[];
      switch (ctx.type) {
        case PlaybackContextType.playlist:
          if (isLikedSongsPlaylistId(ctx.id)) {
            final items = await metadata
                .getUserSavedTracks(limit: 200, source: ctx.source)
                .timeout(const Duration(seconds: 10));
            for (final item in items) {
              songs.add(playlistItemToSong(item));
            }
          } else {
            final firstPage = await metadata
                .getPlaylistInfo(ctx.id, source: ctx.source, limit: 100, offset: 0)
                .timeout(const Duration(seconds: 10));
            for (final item in firstPage.songs ?? const <PlaylistItem>[]) {
              songs.add(playlistItemToSong(item));
            }
            if (firstPage.hasMore == true && songs.length < 200) {
              final nextPage = await metadata
                  .getPlaylistInfo(
                    ctx.id,
                    source: ctx.source,
                    limit: 100,
                    offset: songs.length,
                  )
                  .timeout(const Duration(seconds: 10));
              for (final item in nextPage.songs ?? const <PlaylistItem>[]) {
                songs.add(playlistItemToSong(item));
              }
            }
          }
        case PlaybackContextType.album:
          final album = await metadata
              .getAlbumInfo(ctx.id, source: ctx.source)
              .timeout(const Duration(seconds: 10));
          songs.addAll(album.songs ?? const <GenericSong>[]);
        case PlaybackContextType.artist:
          final artist = await metadata
              .getArtistInfo(ctx.id, source: ctx.source)
              .timeout(const Duration(seconds: 10));
          songs.addAll(artist.topSongs);
        case PlaybackContextType.show:
          final showPage = await metadata
              .getShowInfo(ctx.id, source: ctx.source, limit: 100)
              .timeout(const Duration(seconds: 10));
          for (final ep in showPage.episodes) {
            songs.add(ep.toSong());
          }
        default:
          break;
      }
      if (songs.isNotEmpty) {
        audio.appendRemainingContextTracks(
          songs,
          anchorTrackId: anchorTrack.id,
          expectedContext: ctx,
        );
      }
    } catch (e) {
      logger.d('[Handoff] Failed to expand local queue from context ${ctx.id}: $e');
    }
  }

  void _mirrorRemotePlayerState(HandoffRemotePlayerState state) {
    _lastMirroredRemoteState = state;
    final audio = _audioHandler;
    final nearKeys = <String>{};
    final toHydrate = <HandoffRemoteTrack>[];

    GenericSong resolveSongFor(HandoffRemoteTrack t) {
      final key = _remoteTrackCacheKey(t);
      nearKeys.add(key);
      final cached = _remoteHydratedTracks[key];
      if (cached != null) return cached;
      if (_needsMetadataHydration(t)) {
        toHydrate.add(t);
        return t.toFallbackSong();
      }
      final inline = t.toFallbackSong();
      _remoteHydratedTracks[key] = inline;
      return inline;
    }

    final queueSongs = <GenericSong>[];
    final current = state.track;
    if (current != null && _isPlayableRemoteTrack(current)) {
      queueSongs.add(resolveSongFor(current));
    }
    var added = 0;
    for (final q in state.queue) {
      if (added >= 24) break;
      if (!_isPlayableRemoteTrack(q)) continue;
      if (q.id != current?.id || queueSongs.isEmpty) {
        queueSongs.add(resolveSongFor(q));
        added++;
      }
    }

    _remoteHydratedTracks.removeWhere((k, _) => !nearKeys.contains(k));
    if (toHydrate.isNotEmpty) {
      _scheduleRemoteTrackHydration(toHydrate);
    }

    if (audio != null) {
      final repeatStr = switch (state.repeatMode) {
        'track' => RepeatMode.one.toJson(),
        'context' => RepeatMode.all.toJson(),
        _ => RepeatMode.off.toJson(),
      };
      final posMs = state.extrapolatedPositionMs();
      final snapshot = ConnectPlaybackSnapshot(
        queue: queueSongs,
        originalQueue: queueSongs,
        currentIndex: queueSongs.isEmpty ? -1 : 0,
        positionMs: posMs,
        durationMs: state.durationMs > 0 ? state.durationMs : null,
        isPlaying: state.isPlaying && !state.isPaused,
        shuffleEnabled: state.shuffle,
        repeatMode: repeatStr,
        playbackContext: _buildPlaybackContextFromRemote(state),
        volume: state.volume ?? _activeRemoteVolume,
        resolvedYoutubeIds: const {},
      );
      audio.applyPassiveConnectSnapshot(snapshot);
    }
    if (state.volume != null && _pendingRemoteVolume == null) {
      _activeRemoteVolume = state.volume;
    }
    markLinkedPlaying(
      isPlaying: state.isPlaying && !state.isPaused,
      position: Duration(milliseconds: state.extrapolatedPositionMs()),
    );
  }

  void _onCartridgeYield(({String cartridgeId, String reason}) event) {
    if (isHost) return;
    final audio = _audioHandler;
    if (audio != null && audio.isPlaying) {
      logger.i(
        '[Handoff] Yielding local playback due to "${event.cartridgeId}" (${event.reason}).',
      );
      unawaited(audio.pause());
    }
  }

  Future<GenericSong?> _resolveRemoteTrack(
    dynamic raw, {
    required String fallbackSource,
  }) async {
    if (raw == null) return null;
    HandoffRemoteTrack? remote;
    if (raw is Map) {
      remote = HandoffRemoteTrack.fromJson(
        raw.cast<String, dynamic>(),
        fallbackSource: fallbackSource,
      );
    } else if (raw is String && raw.isNotEmpty) {
      final parts = raw.split(':');
      final id = parts.length >= 3 ? parts.last : raw;
      final source = parts.length >= 3 ? parts.first.toLowerCase() : fallbackSource;
      remote = HandoffRemoteTrack(
        id: id,
        source: source,
        uri: raw,
        title: id,
      );
    }
    if (remote == null || remote.id.isEmpty) return null;
    final metadata = _metadataManager;
    if (metadata != null) {
      try {
        final resolved = await metadata
            .getTrackInfo(remote.id, source: remote.source)
            .timeout(const Duration(seconds: 4));
        if (resolved.thumbnailUrl.trim().isEmpty) {
          final fallbackThumb = (resolved.album?.thumbnailUrl.trim().isNotEmpty == true)
              ? resolved.album!.thumbnailUrl.trim()
              : (remote.thumbnailUrl?.trim() ?? '');
          if (fallbackThumb.isNotEmpty) {
            return GenericSong(
              id: resolved.id,
              source: resolved.source,
              title: resolved.title,
              artists: resolved.artists,
              thumbnailUrl: fallbackThumb,
              explicit: resolved.explicit,
              durationSecs: resolved.durationSecs,
              album: resolved.album,
              languages: resolved.languages,
            );
          }
        }
        return resolved;
      } catch (e) {
        logger.d('[Handoff] Metadata lookup fallback for ${remote.id}: $e');
      }
    }
    return remote.toFallbackSong();
  }

  Future<({List<GenericSong> songs, PlaybackContext context})?>
  _resolveRemoteContext({
    String? contextType,
    String? contextId,
    String? contextSource,
    String? contextUri,
    required String fallbackSource,
  }) async {
    final metadata = _metadataManager;
    final cleanType = contextType?.trim().toLowerCase() ?? '';
    final cleanId = contextId?.trim() ?? '';
    final cleanSource = contextSource?.trim().toLowerCase() ?? '';
    final cleanUri = contextUri?.trim() ?? '';
    if (metadata == null || (cleanType.isEmpty && cleanUri.isEmpty)) {
      return null;
    }

    GenericSong ensureThumb(GenericSong s) {
      if (s.thumbnailUrl.trim().isNotEmpty) return s;
      final albThumb = s.album?.thumbnailUrl.trim() ?? '';
      if (albThumb.isEmpty) return s;
      return GenericSong(
        id: s.id,
        source: s.source,
        title: s.title,
        artists: s.artists,
        thumbnailUrl: albThumb,
        explicit: s.explicit,
        durationSecs: s.durationSecs,
        album: s.album,
        languages: s.languages,
      );
    }

    GenericSong playlistItemToSong(PlaylistItem item) {
      final thumb = item.thumbnailUrl.trim().isNotEmpty
          ? item.thumbnailUrl.trim()
          : (item.album?.thumbnailUrl.trim() ?? '');
      return GenericSong(
        id: item.id,
        source: item.source,
        title: item.title,
        artists: item.artists,
        thumbnailUrl: thumb,
        explicit: item.explicit,
        durationSecs: item.durationSecs,
        album: item.album,
      );
    }

    try {
      String kind = cleanType;
      String id = cleanId;
      String source = cleanSource.isNotEmpty ? cleanSource : fallbackSource;

      if (kind.isEmpty && cleanUri.isNotEmpty) {
        final parts = cleanUri.split(':');
        if (parts.length < 3) return null;
        source = parts[0].toLowerCase();
        kind = parts[1].toLowerCase();
        id = parts.last;
      }

      if (kind == 'liked_songs') {
        final items = await metadata
            .getUserSavedTracks(limit: 100, source: source)
            .timeout(const Duration(seconds: 8));
        final songs = items.map(playlistItemToSong).toList();
        return (
          songs: songs,
          context: PlaybackContext(
            type: PlaybackContextType.playlist,
            id: likedSongsPlaylistId,
            name: 'Liked Songs',
            source: source,
          ),
        );
      }

      if (id.isEmpty) return null;

      switch (kind) {
        case 'playlist':
          final pl = await metadata
              .getPlaylistInfo(id, source: source)
              .timeout(const Duration(seconds: 8));
          final songs = (pl.songs ?? const <PlaylistItem>[])
              .map(playlistItemToSong)
              .toList();
          return (
            songs: songs,
            context: PlaybackContext(
              type: PlaybackContextType.playlist,
              id: id,
              name: pl.title,
              source: source,
            ),
          );
        case 'album':
          final alb = await metadata
              .getAlbumInfo(id, source: source)
              .timeout(const Duration(seconds: 8));
          final songs = (alb.songs ?? const <GenericSong>[])
              .map((s) {
                if (s.thumbnailUrl.trim().isNotEmpty) return s;
                if (alb.thumbnailUrl.trim().isEmpty) return s;
                return GenericSong(
                  id: s.id,
                  source: s.source,
                  title: s.title,
                  artists: s.artists,
                  thumbnailUrl: alb.thumbnailUrl,
                  explicit: s.explicit,
                  durationSecs: s.durationSecs,
                  album: s.album,
                  languages: s.languages,
                );
              })
              .toList();
          return (
            songs: songs,
            context: PlaybackContext(
              type: PlaybackContextType.album,
              id: id,
              name: alb.title,
              source: source,
            ),
          );
        case 'artist':
          final art = await metadata
              .getArtistInfo(id, source: source)
              .timeout(const Duration(seconds: 8));
          final songs = art.topSongs.map(ensureThumb).toList();
          return (
            songs: songs,
            context: PlaybackContext(
              type: PlaybackContextType.artist,
              id: id,
              name: art.name,
              source: source,
            ),
          );
        default:
          return null;
      }
    } catch (e) {
      logger.w(
        '[Handoff] Failed to resolve remote context ${cleanUri.isNotEmpty ? cleanUri : '$cleanType:$cleanId'}: $e',
      );
      return null;
    }
  }

  RepeatMode? _parseRemoteRepeatMode(String? raw) {
    if (raw == null) return null;
    switch (raw.trim().toLowerCase()) {
      case 'track':
      case 'one':
        return RepeatMode.one;
      case 'context':
      case 'all':
        return RepeatMode.all;
      case 'off':
      case 'none':
        return RepeatMode.off;
      default:
        return null;
    }
  }

  String _extractTrackIdFromUri(String uri) {
    final idx = uri.lastIndexOf(':');
    return idx >= 0 ? uri.substring(idx + 1) : uri;
  }

  Future<void> _onCartridgeCommand(HandoffIncomingCommand cmd) async {
    final audio = _audioHandler;
    if (audio == null) return;
    final fallbackSource =
        _handoffManager?.getSource(cmd.cartridgeId)?.serviceId ??
        cmd.cartridgeId;
    final payload = cmd.payload;

    try {
      switch (cmd.action) {
        case 'pause':
          await audio.pause();
          break;
        case 'resume':
          await audio.play();
          break;
        case 'seek':
          final posMs = (payload['positionMs'] as num?)?.toInt() ?? 0;
          await audio.seek(Duration(milliseconds: max(0, posMs)));
          break;
        case 'skip_next':
          final targetUri = payload['trackUri']?.toString() ?? '';
          if (targetUri.isNotEmpty) {
            final targetId = _extractTrackIdFromUri(targetUri);
            final queue = audio.queueTracks;
            final startIdx = max(0, audio.currentIndex + 1);
            var foundIdx = -1;
            for (var i = startIdx; i < queue.length; i++) {
              if (queue[i].id == targetId) {
                foundIdx = i;
                break;
              }
            }
            if (foundIdx >= 0) {
              await audio.skipToQueueItem(foundIdx);
              break;
            }
          }
          await audio.skipToNext();
          break;
        case 'skip_prev':
          await audio.skipToPrevious();
          break;
        case 'set_shuffle':
          audio.setShuffleEnabled(payload['enabled'] == true);
          break;
        case 'set_repeat':
          final mode = (payload['mode'] ?? 'off').toString().toLowerCase();
          final serviceMode = switch (mode) {
            'track' || 'one' => audio_service.AudioServiceRepeatMode.one,
            'context' || 'all' => audio_service.AudioServiceRepeatMode.all,
            _ => audio_service.AudioServiceRepeatMode.none,
          };
          await audio.setRepeatMode(serviceMode);
          break;
        case 'set_options':
          if (payload['shuffle'] is bool) {
            audio.setShuffleEnabled(payload['shuffle'] == true);
          }
          final optRepeat = _parseRemoteRepeatMode(
            payload['repeatMode']?.toString(),
          );
          if (optRepeat != null) {
            final serviceMode = switch (optRepeat) {
              RepeatMode.one => audio_service.AudioServiceRepeatMode.one,
              RepeatMode.all => audio_service.AudioServiceRepeatMode.all,
              RepeatMode.off => audio_service.AudioServiceRepeatMode.none,
            };
            await audio.setRepeatMode(serviceMode);
          }
          break;
        case 'set_volume':
          final vol = (payload['volume'] as num?)?.toDouble();
          if (vol != null) {
            await audio.setVolume(vol.clamp(0.0, 1.0));
          }
          break;
        case 'add_to_queue':
        case 'play_next':
          final song = await _resolveRemoteTrack(
            payload['track'] ?? payload['uri'],
            fallbackSource: fallbackSource,
          );
          if (song != null) {
            audio.addToQueue(song);
          }
          break;
        case 'set_queue':
          final rawNext = payload['nextTracks'] as List?;
          if (rawNext == null) break;
          final resolvedNext = <GenericSong>[];
          final limit = min(rawNext.length, 25);
          for (var i = 0; i < limit; i++) {
            final song = await _resolveRemoteTrack(
              rawNext[i],
              fallbackSource: fallbackSource,
            );
            if (song != null) resolvedNext.add(song);
          }
          final curIdx = audio.currentIndex;
          if (curIdx >= 0) {
            for (var i = audio.queueTracks.length - 1; i > curIdx; i--) {
              audio.removeFromQueue(i);
            }
            if (resolvedNext.isNotEmpty) {
              audio.addTracksToQueue(resolvedNext);
            }
          } else if (resolvedNext.isNotEmpty) {
            await audio.setQueue(resolvedNext, startIndex: 0, play: false);
          }
          break;
        case 'play':
        case 'transfer':
          final rawTracks = payload['tracks'] as List?;
          final contextType =
              payload['contextType']?.toString().trim().toLowerCase() ?? '';
          final contextId = payload['contextId']?.toString().trim() ?? '';
          final contextName = payload['contextName']?.toString().trim() ?? '';
          final contextSource =
              payload['contextSource']?.toString().trim().toLowerCase() ?? '';
          final contextUri = payload['contextUri']?.toString() ?? '';
          final requestedTrackId = payload['trackId']?.toString().trim() ?? '';
          final requestedTrackUri = payload['trackUri']?.toString() ?? '';
          final rawQueueUris = payload['queueUris'] as List?;
          final rawStartIndex =
              (payload['startIndex'] as num?)?.toInt() ??
              (payload['trackIndex'] as num?)?.toInt() ??
              0;
          final posMs = (payload['positionMs'] as num?)?.toInt() ?? 0;
          final autoPlay = payload['play'] != false;
          final rawOptions = payload['options'] is Map
              ? (payload['options'] as Map).cast<String, dynamic>()
              : const <String, dynamic>{};
          final optShuffle = rawOptions['shuffle'] is bool
              ? rawOptions['shuffle'] == true
              : audio.shuffleEnabled;
          final optRepeat = _parseRemoteRepeatMode(
            rawOptions['repeatMode']?.toString(),
          );

          final songs = <GenericSong>[];
          PlaybackContext? resolvedContext;
          var startIndex = rawStartIndex;

          // 1. Resolve full context (playlist / album / artist / collection) first.
          // DJ contexts cannot be resolved via getPlaylistInfo — preserve DJ mode directly.
          if (contextType == 'dj') {
            final djSource =
                contextSource.isNotEmpty ? contextSource : fallbackSource;
            resolvedContext = PlaybackContext(
              type: PlaybackContextType.dj,
              id: contextId.isNotEmpty ? contextId : contextUri,
              name: contextName.isNotEmpty ? contextName : 'DJ',
              source: djSource,
            );
          } else if (contextType.isNotEmpty || contextUri.isNotEmpty) {
            final ctxResult = await _resolveRemoteContext(
              contextType: contextType,
              contextId: contextId,
              contextSource: contextSource,
              contextUri: contextUri,
              fallbackSource: fallbackSource,
            );
            if (ctxResult != null && ctxResult.songs.isNotEmpty) {
              songs.addAll(ctxResult.songs);
              resolvedContext = ctxResult.context;
            }
          }

          // 2. Match requested track inside resolved context (or insert if missing)
          final targetUri = requestedTrackUri.isNotEmpty
              ? requestedTrackUri
              : (rawTracks != null && rawTracks.isNotEmpty
                    ? rawTracks.first.toString()
                    : '');
          final targetId = requestedTrackId.isNotEmpty
              ? requestedTrackId
              : (targetUri.isNotEmpty ? _extractTrackIdFromUri(targetUri) : '');
          if (songs.isNotEmpty && targetId.isNotEmpty) {
            final matchedIdx = songs.indexWhere((s) => s.id == targetId);
            if (matchedIdx >= 0) {
              startIndex = matchedIdx;
            } else {
              final single = await _resolveRemoteTrack(
                targetUri.isNotEmpty ? targetUri : targetId,
                fallbackSource: fallbackSource,
              );
              if (single != null) {
                songs.insert(0, single);
                startIndex = 0;
              }
            }
          }

          // 3. Fallback to explicit track list when no context resolved
          if (songs.isEmpty) {
            if (rawTracks != null && rawTracks.isNotEmpty) {
              final maxToResolve = min(rawTracks.length, 25);
              for (var i = 0; i < maxToResolve; i++) {
                final song = await _resolveRemoteTrack(
                  rawTracks[i],
                  fallbackSource: fallbackSource,
                );
                if (song != null) songs.add(song);
              }
            } else if (payload['track'] != null ||
                payload['uri'] != null ||
                requestedTrackUri.isNotEmpty) {
              final single = await _resolveRemoteTrack(
                payload['track'] ?? payload['uri'] ?? requestedTrackUri,
                fallbackSource: fallbackSource,
              );
              if (single != null) songs.add(single);
            }
            startIndex = rawStartIndex;
          }

          // 4. Splice extra queued tracks from transfer state right after startIndex
          if (rawQueueUris != null &&
              rawQueueUris.isNotEmpty &&
              songs.isNotEmpty) {
            final existingIds = songs.map((s) => s.id).toSet();
            final extras = <GenericSong>[];
            final maxExtras = min(rawQueueUris.length, 15);
            for (var i = 0; i < maxExtras; i++) {
              final song = await _resolveRemoteTrack(
                rawQueueUris[i],
                fallbackSource: fallbackSource,
              );
              if (song != null && existingIds.add(song.id)) {
                extras.add(song);
              }
            }
            if (extras.isNotEmpty) {
              final insertAt = (startIndex + 1).clamp(0, songs.length);
              songs.insertAll(insertAt, extras);
            }
          }

          if (songs.isNotEmpty) {
            if (isCartridgeHandoffActive) {
              unlink(localResumed: true, notifyPeer: false);
            }
            final safeIdx = startIndex.clamp(0, songs.length - 1);
            await audio.setQueue(
              songs,
              startIndex: safeIdx,
              play: autoPlay,
              playbackContext: resolvedContext,
              shuffleEnabled: optShuffle,
              repeatMode: optRepeat,
            );
            if (resolvedContext != null &&
                resolvedContext.type == PlaybackContextType.dj) {
              _onTransferredDJContext?.call(resolvedContext);
            }
            if (posMs > 0) {
              await audio.seek(Duration(milliseconds: posMs));
            }
          } else if (cmd.action == 'transfer' && autoPlay) {
            if (isCartridgeHandoffActive) {
              unlink(localResumed: true, notifyPeer: false);
            }
            await audio.play();
          }
          break;
        default:
          logger.d('[Handoff] Unhandled cartridge command: ${cmd.action}');
      }
    } catch (e) {
      logger.w('[Handoff] Failed applying command "${cmd.action}": $e');
    } finally {
      if (!isHost) {
        _scheduleOutboundPublish();
      }
    }
  }

  @override
  Future<void> sendPlayCommand() => _sendLinkedCommand(_cmdPlay);

  @override
  Future<void> sendPauseCommand() => _sendLinkedCommand(_cmdPause);

  @override
  Future<void> sendSeekCommand(Duration position) => _sendLinkedCommand(
    _cmdSeek,
    payload: {'position_ms': position.inMilliseconds},
  );

  @override
  Future<void> sendSkipNextCommand() => _sendLinkedCommand(_cmdSkipNext);

  @override
  Future<void> sendSkipPreviousCommand() =>
      _sendLinkedCommand(_cmdSkipPrevious);

  @override
  Future<void> sendToggleShuffleCommand() =>
      _sendLinkedCommand(_cmdToggleShuffle);

  @override
  Future<void> sendToggleRepeatCommand() =>
      _sendLinkedCommand(_cmdToggleRepeat);

  @override
  Future<void> sendSetPlaybackSpeedCommand(double speed) {
    final clamped = speed.clamp(0.5, 2.0).toDouble();
    return _sendLinkedCommand(
      _cmdSetPlaybackSpeed,
      payload: {'speed': clamped},
    );
  }

  @override
  Future<void> sendSetVolumeCommand(double volume01) {
    final clamped = volume01.clamp(0.0, 1.0).toDouble();
    return _sendLinkedCommand(
      _cmdSetVolume,
      payload: {'volume': clamped},
    );
  }

  Future<void> requestSetPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0).toDouble();
    final coordinator = _playbackCoordinator;
    if (coordinator != null) {
      await coordinator.setPlaybackSpeed(clamped);
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;
    if (!isLinked) {
      await audio.setPlaybackSpeed(clamped);
      return;
    }

    await _requestCommand(_cmdSetPlaybackSpeed, payload: {'speed': clamped});
  }

  @override
  Future<void> sendPlayQueueIndexCommand(int index) =>
      _sendLinkedCommand(_cmdPlayQueueIndex, payload: {'index': index});

  @override
  Future<void> sendRemoveFromQueueCommand(int index) =>
      _sendLinkedCommand(_cmdRemoveFromQueue, payload: {'index': index});

  @override
  Future<void> sendClearQueueCommand() => _sendLinkedCommand(_cmdClearQueue);

  @override
  Future<void> sendReorderQueueCommand(int oldIndex, int newIndex) =>
      _sendLinkedCommand(
        _cmdReorderQueue,
        payload: {'old_index': oldIndex, 'new_index': newIndex},
      );

  @override
  Future<void> sendSetQueueCommand(
    List<GenericSong> tracks, {
    int startIndex = 0,
    bool play = true,
    PlaybackContext? playbackContext,
    bool shuffleEnabled = false,
    List<GenericSong>? originalQueue,
  }) => _sendLinkedCommand(
    _cmdSetQueue,
    payload: {
      'tracks': tracks.map((t) => t.toJson()).toList(growable: false),
      'start_index': startIndex,
      'play': play,
      'context': playbackContext?.toJson(),
      'shuffle_enabled': shuffleEnabled,
      'original_queue': originalQueue
          ?.map((t) => t.toJson())
          .toList(growable: false),
    },
  );

  void setNextOutgoingLinkMode(ConnectLinkMode mode) {
    if (_nextOutgoingLinkMode == mode) return;
    _nextOutgoingLinkMode = mode;
    notifyListeners();
  }

  /// Switches this device's own audio output to [device] (by its platform
  /// id), or back to the default/built-in output when [device] is null.
  ///
  /// Audio and Handoff are non-simultaneous: if a handoff link is currently
  /// active, it's torn down first.
  Future<void> setActiveAudioOutput(AudioOutputDevice? device) async {
    if (isLinked) {
      unlink();
    }

    if (device == null) {
      _manualAudioOutputDevice = null;
      final builtInId = _builtInOutputDevice?.id;
      if (builtInId == null) {
        logger.w(
          '[Audio] No built-in output device known; cannot reset to default.',
        );
      } else {
        try {
          await _audioHandler?.setOutputDevice(builtInId);
        } catch (error, stackTrace) {
          logger.e(
            '[Audio] Failed to reset output device to default.',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      if (_activeConnectionKind == ConnectionKind.audio) {
        _activeConnectionKind = ConnectionKind.none;
        _activeAudioOutputDevice = null;
        notifyListeners();
      }
      return;
    }

    final deviceId = device.id;
    if (deviceId == null) {
      logger.w('[Audio] Cannot switch output: device has no id.');
      setError('That output device is unavailable.');
      return;
    }

    _manualAudioOutputDevice = device;
    if (_activeConnectionKind == ConnectionKind.audio &&
        _activeAudioOutputDevice?.id == deviceId) {
      return;
    }

    try {
      await _audioHandler?.setOutputDevice(deviceId);
    } catch (error, stackTrace) {
      logger.e(
        '[Audio] Failed to switch output device id=$deviceId.',
        error: error,
        stackTrace: stackTrace,
      );
      setError('Failed to switch audio output device.');
      return;
    }

    _activeConnectionKind = ConnectionKind.audio;
    _activeAudioOutputDevice = device;
    notifyListeners();
  }

  /// The device the platform considers "built-in" (integrated), used as the
  /// target when resetting away from a manually-selected output.
  AudioOutputDevice? get _builtInOutputDevice {
    final matches = _availableOutputDevices.where(
      (d) => d.connectionType == AudioConnectionType.integrated,
    );
    return matches.isNotEmpty ? matches.first : null;
  }

  void setRememberModeForNextLink(bool remember) {
    if (_rememberModeForNextLink == remember) return;
    _rememberModeForNextLink = remember;
    notifyListeners();
  }

  ConnectLinkMode preferredModeForDevice(String deviceId) {
    return _preferredModesByDevice[deviceId] ?? ConnectLinkMode.fullHandoff;
  }

  HandoffSecurityLevel get _localSecurityLevel {
    return _preferences?.handoffSecurityLevel ??
        HandoffSecurityLevel.keyExchange;
  }

  bool isTrustedIncomingDevice(String deviceId) {
    final trustedDevices =
        _preferences?.trustedDevices ?? const <TrustedDevice>[];
    return trustedDevices.any((device) => device.id == deviceId);
  }

  Future<void> setTrustedIncomingDevice(
    String deviceId, {
    required bool trusted,
    String? name,
    String? platform,
  }) async {
    if (deviceId.trim().isEmpty) return;
    final preferences = _preferences;
    if (preferences == null) {
      return;
    }
    if (trusted) {
      await preferences.upsertTrustedDevice(
        TrustedDevice(
          id: deviceId,
          name: name ?? deviceId,
          platform: platform ?? 'unknown',
          trustedAt: DateTime.now(),
          lastConnectionAt: DateTime.now(),
        ),
      );
    } else {
      await preferences.forgetTrustedDevice(deviceId);
    }
    notifyListeners();
  }

  Future<void> trustPendingIncomingDevice() async {
    final deviceId = _pendingTrustPromptDeviceId;
    if (deviceId == null) return;
    await setTrustedIncomingDevice(
      deviceId,
      trusted: true,
      name: _pendingTrustPromptDeviceName,
      platform: _pendingTrustPromptDevicePlatform,
    );
    clearPendingTrustPrompt();
  }

  void clearPendingTrustPrompt() {
    if (_pendingTrustPromptDeviceId == null &&
        _pendingTrustPromptDeviceName == null) {
      return;
    }
    _pendingTrustPromptDeviceId = null;
    _pendingTrustPromptDeviceName = null;
    _pendingTrustPromptDevicePlatform = null;
    notifyListeners();
  }

  void clearPendingSecurityWarning() {
    if (_pendingSecurityWarningMessage == null) {
      return;
    }
    _pendingSecurityWarningMessage = null;
    notifyListeners();
  }

  Future<void> retryRejectedPairingWithLowerSecurity() async {
    final targetDeviceId = _lastRejectedPairingTargetDeviceId;
    if (targetDeviceId == null) {
      return;
    }
    if (!_discoveredById.containsKey(targetDeviceId)) {
      setError('Target device is no longer available.');
      return;
    }

    final preferences = _preferences;
    if (preferences != null) {
      await preferences.setHandoffSecurityLevel(
        HandoffSecurityLevel.keyExchange,
      );
    }

    beginPairing(
      targetDeviceId,
      mode: preferredModeForDevice(targetDeviceId),
      rememberForDevice: _rememberModeForNextLink,
    );
  }

  void startDiscovery() {
    _syncLocalCartridgeDeviceIdsToTransport();
    unawaited(_startDiscoveryInternal());
  }

  void stopDiscovery() {
    unawaited(_stopDiscoveryInternal());
  }

  void refreshDiscovery() {
    unawaited(_refreshDiscoveryInternal());
  }

  void refreshOutputDevices() {
    unawaited(_refreshOutputDevicesInternal());
  }

  void refreshConnectMenuData() {
    refreshDiscovery();
    refreshOutputDevices();
    unawaited(_reconcileHandoffCartridges());
    final manager = _handoffManager;
    if (manager != null) {
      for (final id in _startedHandoffCartridges.keys.toList(growable: false)) {
        final src = manager.getSource(id);
        if (src != null) {
          unawaited(src.refresh());
        }
      }
    }
  }

  void upsertDiscoveredDevice(ConnectDevice device) {
    final previous = _discoveredById[device.id];
    _discoveredById[device.id] = device;
    var linkedChanged = false;
    if (_linkedDeviceId == device.id) {
      if (_linkedPeerName != device.name) {
        _linkedPeerName = device.name;
        linkedChanged = true;
      }
      final nextAddress = device.address ?? _linkedPeerAddress;
      if (_linkedPeerAddress != nextAddress) {
        _linkedPeerAddress = nextAddress;
        linkedChanged = true;
      }
    }
    if (previous != null &&
        !linkedChanged &&
        previous.name == device.name &&
        previous.address == device.address &&
        previous.platform == device.platform) {
      return;
    }
    notifyListeners();
  }

  void pruneDiscoveredDevicesOlderThan(Duration maxAge) {
    final now = DateTime.now();
    final idsToRemove = _discoveredById.values
        .where((device) => now.difference(device.lastSeenAt) > maxAge)
        .map((device) => device.id)
        .toList();

    if (idsToRemove.isEmpty) return;
    for (final id in idsToRemove) {
      _discoveredById.remove(id);
    }

    if (_linkedDeviceId != null && idsToRemove.contains(_linkedDeviceId)) {
      logger.w(
        '[Handoff] Linked device $_linkedDeviceId timed out (> ${maxAge.inSeconds}s); performing local unlink.',
      );
      final audio = _audioHandler;
      final resumePosition = audio?.throttledPosition ?? _linkedPosition;
      final resumePlaying = audio?.isPlaying ?? _linkedIsPlaying;
      unlink(
        localResumed: true,
        resumePosition: resumePosition,
        resumePlaying: resumePlaying,
        notifyPeer: false,
      );
    }

    notifyListeners();
  }

  void _onDeviceLeft(String deviceId) {
    final removed = _discoveredById.remove(deviceId);
    if (removed != null) {
      logger.d('[Handoff] Peer device $deviceId left the network.');
      if (_linkedDeviceId == deviceId) {
        logger.i(
          '[Handoff] Linked peer $deviceId departed; performing local unlink.',
        );
        final audio = _audioHandler;
        final resumePosition = audio?.throttledPosition ?? _linkedPosition;
        final resumePlaying = audio?.isPlaying ?? _linkedIsPlaying;
        unlink(
          localResumed: true,
          resumePosition: resumePosition,
          resumePlaying: resumePlaying,
          notifyPeer: false,
        );
      }
      notifyListeners();
    }
  }

  void beginPairing(
    String deviceId, {
    ConnectLinkMode? mode,
    bool? rememberForDevice,
  }) {
    final target = _discoveredById[deviceId];
    if (target == null) {
      setError('Target device is no longer available.');
      return;
    }

    final selectedMode = mode ?? preferredModeForDevice(deviceId);
    final shouldRemember = rememberForDevice ?? _rememberModeForNextLink;
    if (shouldRemember) {
      _preferredModesByDevice[deviceId] = selectedMode;
      unawaited(_persistPreferredModesByDevice());
    }

    _clearError();
    _pairingTargetDeviceId = deviceId;
    _pairingTargetAddress = target.address;
    _setPhase(ConnectPhase.pairing);
    logger.d(
      '[Handoff] Begin pairing targetId=$deviceId targetName=${target.name} targetAddress=${target.address} mode=${selectedMode.toJson()}',
    );

    _transport.requestPair(
      target: target,
      fromDeviceId: _localDeviceId,
      fromDeviceName: _localDeviceName,
      fromPlatform: localPlatform,
      mode: selectedMode,
      securityLevel: _localSecurityLevel,
    );

    // Start a 15s timeout for the pairing request; if no response, cancel.
    _pairingTimeoutTimer?.cancel();
    _pairingTimeoutTimer = Timer(const Duration(seconds: 15), () {
      logger.d('[Handoff] Pairing request timed out for device=$deviceId');
      // Cancel pairing locally and return to idle.
      _pairingTimeoutTimer?.cancel();
      _pairingTimeoutTimer = null;
      _pairingTargetDeviceId = null;
      _pairingTargetAddress = null;
      _linkedPeerName = null;
      _setPhase(ConnectPhase.idle);
      notifyListeners();
    });
  }

  /// Cancel an in-flight pairing request initiated by this device.
  void cancelPairing({bool notifyRemote = true}) {
    if (_pairingTargetDeviceId == null && _pairingTargetAddress == null) {
      return;
    }

    final address = _pairingTargetAddress;
    // Optionally notify the remote device that we cancelled the request.
    if (notifyRemote && address != null && address.isNotEmpty) {
      try {
        _transport.respondPair(
          targetAddress: address,
          accepted: false,
          localDeviceId: _localDeviceId,
          localDeviceName: _localDeviceName,
          localPlatform: localPlatform,
          mode: ConnectLinkMode.fullHandoff,
          rejectionReason: 'cancelled',
        );
      } catch (_) {}
    }

    _pairingTimeoutTimer?.cancel();
    _pairingTimeoutTimer = null;
    _pairingTargetDeviceId = null;
    _pairingTargetAddress = null;
    _linkedPeerName = null;
    _setPhase(ConnectPhase.idle);
    notifyListeners();
  }

  void acceptIncomingPair() {
    final request = _pendingPairRequest;
    if (request == null) return;
    _acceptIncomingPairRequest(request, manual: true);
  }

  void rejectIncomingPair() {
    final request = _pendingPairRequest;
    if (request == null) return;

    _transport.respondPair(
      targetAddress: request.fromAddress,
      accepted: false,
      localDeviceId: _localDeviceId,
      localDeviceName: _localDeviceName,
      localPlatform: localPlatform,
      mode: request.requestedMode,
      rejectionReason: '', // User declined (not a security issue)
    );
    _pendingPairRequest = null;
    _pendingSecurityWarningMessage = null;
    _pairingTargetAddress = null;
    _linkedPeerAddress = null;
    _linkedPeerName = null;
    _pairingTargetDeviceId = null;
    logger.d('[Handoff] Rejected incoming pair request.');
    if (_phase == ConnectPhase.pairing) {
      _setPhase(ConnectPhase.idle);
    } else {
      notifyListeners();
    }
  }

  void markLinkedSyncingAsHost(String targetDeviceId, String targetDeviceName) {
    _role = ConnectRole.host;
    _linkedDeviceId = targetDeviceId;
    _linkedPeerName = targetDeviceName;
    logger.d('[Handoff] Role=host linkedDeviceId=$targetDeviceId');
    _stopTargetPulseTimer();
    _clearError();
    _syncLinkedOutputDestination();
    _audioHandler?.setIsHandoffHost(true);
    _setPhase(ConnectPhase.linkedSyncing);
  }

  void markLinkedSyncingAsTarget(String hostDeviceId, String hostDeviceName) {
    _role = ConnectRole.target;
    _linkedDeviceId = hostDeviceId;
    _linkedPeerName = hostDeviceName;
    logger.d('[Handoff] Role=target linkedDeviceId=$hostDeviceId');
    _ensureTargetPulseTimer();
    _clearError();
    _syncLinkedOutputDestination();
    _audioHandler?.setIsHandoffHost(false);
    _setPhase(ConnectPhase.linkedSyncing);
  }

  void markLinkedPlaying({
    required bool isPlaying,
    required Duration position,
  }) {
    _setLinkedPlaybackState(isPlaying: isPlaying, position: position);
    logger.d(
      '[Handoff] Linked state isPlaying=$isPlaying positionMs=${position.inMilliseconds}',
    );
    _setPhase(ConnectPhase.linkedPlaying);
  }

  void _setLinkedPlaybackState({
    required bool isPlaying,
    required Duration position,
    bool notify = true,
  }) {
    _linkedIsPlaying = isPlaying;
    _linkedPosition = position;
    _linkedPositionUpdatedAt = DateTime.now();
    if (!_disposed) {
      _linkedPositionNotifier.value = linkedInterpolatedPosition;
    }

    if (isHost && isLinked && _linkedIsPlaying) {
      _ensureHostInterpolationTimer();
    } else {
      _stopHostInterpolationTimer();
    }

    if (notify) {
      notifyListeners();
    }
  }

  void applyResolvedYoutubeIds(Map<String, String> resolvedIds) {
    if (resolvedIds.isEmpty) return;
    final next = <String, String>{..._sessionResolvedYoutubeIds};
    for (final entry in resolvedIds.entries) {
      next.remove(entry.key);
      next[entry.key] = entry.value;
    }
    const maxEntries = 500;
    while (next.length > maxEntries) {
      next.remove(next.keys.first);
    }
    _sessionResolvedYoutubeIds = next;
    notifyListeners();
  }

  void markCommandApplied(int sequence) {
    if (sequence <= _lastAppliedSequence) return;
    _lastAppliedSequence = sequence;
    notifyListeners();
  }

  void markCommandAcked(int sequence) {
    if (sequence <= _lastAckedSequence) return;
    _lastAckedSequence = sequence;
    notifyListeners();
  }

  void unlink({
    bool localResumed = true,
    Duration resumePosition = Duration.zero,
    bool resumePlaying = false,
    bool notifyPeer = true,
  }) {
    final peerAddress = _linkedPeerAddress ?? _pairingTargetAddress;
    final peerDeviceId = _linkedDeviceId;
    final activeCartridgeId = _activeHandoffCartridgeId;
    final lastContext = _audioHandler?.playbackContext;
    final lastTrack = _audioHandler?.currentTrack;
    _activeHandoffCartridgeId = null;
    _activeRemoteVolume = null;
    _lastNonZeroRemoteVolume = null;
    _pendingRemoteVolume = null;
    _remoteVolumeThrottleTimer?.cancel();
    _remoteVolumeThrottleTimer = null;
    if (activeCartridgeId != null &&
        peerDeviceId != null &&
        (notifyPeer || !localResumed)) {
      _suppressedAutoLinkCartridgeId = activeCartridgeId;
      _suppressedAutoLinkDeviceId = peerDeviceId;
    }
    _remoteHydratedTracks.clear();
    _remoteHydratingKeys.clear();
    _remoteHydrateFailedAt.clear();
    _remoteContextTitles.clear();
    _remoteContextTitleFetching.clear();
    _remoteHydrateRetryTimer?.cancel();
    _remoteHydrateRetryTimer = null;
    _lastMirroredRemoteState = null;
    _audioHandler?.syncRemoteAndroidPlaybackInfo(active: false);
    if ((Platform.isIOS || Platform.isAndroid) &&
        _remoteVolumeInterceptorEnabled) {
      _remoteVolumeInterceptorEnabled = false;
      unawaited(
        _remoteVolumeChannel
            .invokeMethod<bool>('disable')
            .catchError((_) => false),
      );
    }

    if (activeCartridgeId != null) {
      if (notifyPeer && localResumed) {
        final source = _handoffManager?.getSource(activeCartridgeId);
        final localId =
            _handoffManager?.latestClusters[activeCartridgeId]?.localDeviceId ??
            _handoffManager?.latestStatuses[activeCartridgeId]?.localDeviceId;
        if (source != null && localId != null && localId.isNotEmpty) {
          unawaited(source.transferTo(localId, play: resumePlaying));
        }
      }
      logger.d(
        '[Handoff] Detached cartridge handoff "$activeCartridgeId" (localResumed=$localResumed)',
      );
    } else if (notifyPeer &&
        peerAddress != null &&
        peerAddress.isNotEmpty &&
        peerDeviceId != null) {
      _transport.sendUnlink(
        targetAddress: peerAddress,
        fromDeviceId: _localDeviceId,
      );
      logger.d(
        '[Handoff] Sent unlink to peer id=$peerDeviceId address=$peerAddress',
      );
    }

    logger.d(
      '[Handoff] Unlink localResumed=$localResumed resumePositionMs=${resumePosition.inMilliseconds} resumePlaying=$resumePlaying',
    );
    _audioHandler?.setIsHandoffHost(false);
    _sessionResolvedYoutubeIds.clear();
    _setPhase(ConnectPhase.unlinking);
    _linkedDeviceId = null;
    _linkedPeerName = null;
    _role = ConnectRole.none;
    _pairingTargetDeviceId = null;
    _pairingTargetAddress = null;
    _linkedPeerAddress = null;
    _activeLinkMode = ConnectLinkMode.fullHandoff;
    _pendingPairRequest = null;
    _linkedPosition = resumePosition;
    _linkedIsPlaying = resumePlaying;
    _linkedPositionUpdatedAt = DateTime.now();
    if (!_disposed) {
      _linkedPositionNotifier.value = resumePosition;
    }
    if (!isLinked) {
      _clearHandoffOutputDestination();
      // A physical output device may already be attached; re-detect it now
      // that the handoff link is no longer claiming the "active" slot.
      unawaited(_refreshOutputDevicesInternal());
    }
    if (activeCartridgeId != null &&
        localResumed &&
        lastContext != null &&
        lastTrack != null) {
      unawaited(_expandLocalQueueFromContext(lastContext, lastTrack));
    }
    _lastAppliedSequence = -1;
    _lastAckedSequence = -1;
    _lastTargetQueueSignature = null;
    _lastTargetStateSignature = null;
    _lastTargetSnapshotSentAt = null;
    _lastHostDeltaSeq = -1;
    _lastHostDeltaTs = -1;
    _lastHostSnapshotAckSequence = null;
    _lastHostSnapshotFingerprint = -1;
    _lastHostSnapshotAppliedAt = null;
    _stopTargetPulseTimer();
    _stopHostInterpolationTimer();

    if (localResumed) {
      _setPhase(ConnectPhase.localResumed);
    } else {
      _setPhase(ConnectPhase.idle);
    }
  }

  void clearSessionState() {
    _linkedDeviceId = null;
    _role = ConnectRole.none;
    _phase = ConnectPhase.idle;
    _lastAppliedSequence = -1;
    _lastAckedSequence = -1;
    _linkedPosition = Duration.zero;
    _linkedIsPlaying = false;
    _linkedPlaybackSpeed = 1.0;
    _linkedPositionUpdatedAt = null;
    if (!_disposed) {
      _linkedPositionNotifier.value = Duration.zero;
    }
    _sessionResolvedYoutubeIds = {};
    _pendingPairRequest = null;
    _pairingTargetDeviceId = null;
    _pairingTargetAddress = null;
    _linkedPeerAddress = null;
    _linkedPeerName = null;
    _activeLinkMode = ConnectLinkMode.fullHandoff;
    _lastTargetQueueSignature = null;
    _lastTargetStateSignature = null;
    _lastTargetSnapshotSentAt = null;
    _lastHostDeltaSeq = -1;
    _lastHostDeltaTs = -1;
    _lastHostSnapshotAckSequence = null;
    _lastHostSnapshotFingerprint = -1;
    _lastHostSnapshotAppliedAt = null;
    _clearError();
    _stopTargetPulseTimer();
    _stopHostInterpolationTimer();
    _pairingTimeoutTimer?.cancel();
    _pairingTimeoutTimer = null;
    _clearHandoffOutputDestination();
    notifyListeners();
  }

  void setError(String message, [ConnectErrorCode? code]) {
    _errorMessage = message;
    _errorCode = code ?? ConnectErrorCode.generic;
    _phase = ConnectPhase.error;
    notifyListeners();
  }

  void clearErrorMessage() {
    _clearError();
    notifyListeners();
  }

  void _clearError() {
    if (_errorMessage == null && _phase != ConnectPhase.error) {
      return;
    }
    _errorMessage = null;
    _errorCode = null;
    if (_phase == ConnectPhase.error) {
      _phase = isLinked ? ConnectPhase.linkedPlaying : ConnectPhase.idle;
    }
  }

  void _setPhase(ConnectPhase next) {
    if (_phase == next) {
      notifyListeners();
      return;
    }
    _phase = next;
    notifyListeners();
  }

  String _generateDeviceId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    final buffer = StringBuffer('wisp_');
    for (var i = 0; i < 16; i++) {
      buffer.write(chars[random.nextInt(chars.length)]);
    }
    return buffer.toString();
  }

  Future<void> _startDiscoveryInternal() {
    if (_disposed || _phase == ConnectPhase.unlinking || !_isLanConnectEnabled) {
      return Future<void>.value();
    }
    _clearError();

    final activeStart = _discoveryStartFuture;
    if (activeStart != null) {
      return activeStart;
    }

    if (_discoveryStarted) {
      _pruneTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
        pruneDiscoveredDevicesOlderThan(const Duration(seconds: 15));
      });
      pruneDiscoveredDevicesOlderThan(const Duration(seconds: 15));
      notifyListeners();
      logger.d('[Handoff] Discovery already running; reusing current session.');
      return Future<void>.value();
    }

    late final Future<void> runFuture;
    runFuture = _runStartDiscovery().whenComplete(() {
      if (identical(_discoveryStartFuture, runFuture)) {
        _discoveryStartFuture = null;
      }
    });
    _discoveryStartFuture = runFuture;
    return runFuture;
  }

  Future<void> _runStartDiscovery() async {
    final initFuture = _initFuture;
    if (initFuture != null) {
      await initFuture;
    }

    if (_disposed ||
        _discoveryStarted ||
        !_isLanConnectEnabled ||
        (!_isAppForegrounded && !isLinked && _phase != ConnectPhase.pairing)) {
      return;
    }

    _deviceSubscription ??= _transport.discoveredDeviceStream.listen(
      upsertDiscoveredDevice,
    );
    _deviceLeftSubscription ??= _transport.deviceLeftStream.listen(
      _onDeviceLeft,
    );
    _pairRequestSubscription ??= _transport.pairRequestStream.listen(
      _onPairRequest,
    );
    _pairResponseSubscription ??= _transport.pairResponseStream.listen(
      _onPairResponse,
    );
    _snapshotSubscription ??= _transport.snapshotStream.listen(_onSnapshotSync);
    _stateDeltaSubscription ??= _transport.stateDeltaStream.listen(
      _onStateDelta,
    );
    _positionPulseSubscription ??= _transport.positionPulseStream.listen(
      _onPositionPulse,
    );
    _commandIntentSubscription ??= _transport.commandIntentStream.listen(
      _onCommandIntent,
    );
    _commandApplySubscription ??= _transport.commandApplyStream.listen(
      _onCommandApply,
    );
    _commandAckSubscription ??= _transport.commandAckStream.listen(
      _onCommandAck,
    );
    _unlinkSubscription ??= _transport.unlinkStream.listen(_onUnlinkEvent);
    // legacy playback pulse removed

    _pruneTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
      pruneDiscoveredDevicesOlderThan(const Duration(seconds: 15));
    });

    try {
      await _transport.start(
        localDeviceId: _localDeviceId,
        localDeviceName: _localDeviceName,
        localPlatform: localPlatform,
      );
      _discoveryStarted = true;
      logger.d('[Handoff] Discovery started.');
      if (!isLinked && _phase != ConnectPhase.pairing) {
        _setPhase(ConnectPhase.discovering);
      } else {
        notifyListeners();
      }
    } catch (_) {
      setError('Could not start LAN discovery.');
      logger.e('[Handoff] Could not start LAN discovery.');
    }
  }

  Future<void> _stopDiscoveryInternal() async {
    final activeStart = _discoveryStartFuture;
    if (activeStart != null) {
      try {
        await activeStart;
      } catch (_) {}
    }
    _pruneTimer?.cancel();
    _pruneTimer = null;
    await _deviceLeftSubscription?.cancel();
    _deviceLeftSubscription = null;
    _stopTargetPulseTimer();
    _stopHostInterpolationTimer();

    await _transport.stop();
    _discoveryStarted = false;
    _discoveryStartFuture = null;
    logger.d('[Handoff] Discovery stopped.');

    if (_phase == ConnectPhase.discovering || _phase == ConnectPhase.pairing) {
      _setPhase(ConnectPhase.idle);
    }
  }

  Future<void> _refreshDiscoveryInternal() async {
    logger.d('[Handoff] Refresh discovery requested.');
    if (_linkedDeviceId != null &&
        _discoveredById.containsKey(_linkedDeviceId)) {
      final linkedDevice = _discoveredById[_linkedDeviceId]!;
      _discoveredById.clear();
      _discoveredById[_linkedDeviceId!] = linkedDevice;
    } else {
      _discoveredById.clear();
    }
    notifyListeners();

    if (!_discoveryStarted) {
      await _startDiscoveryInternal();
    } else {
      _transport.broadcastDiscovery();
    }
  }

  void _onPairRequest(ConnectPairRequest request) {
    logger.d(
      '[Handoff] Incoming pair request from ${request.fromDeviceName} (${request.fromDeviceId}) @ ${request.fromAddress} mode=${request.requestedMode.toJson()}',
    );

    final localSecurity = _localSecurityLevel;
    final remoteSecurity = request.securityLevel;

    // Correct semantic: if the remote device's security is LOWER than our
    // configured local security, reject the incoming pair.
    // Use explicit index comparison but keep tests small and obvious.
    if (remoteSecurity.index > localSecurity.index) {
      logger.d(
        '[Handoff] Rejected incoming pair from ${request.fromDeviceId} due to lower security level ${remoteSecurity.toJson()} < ${localSecurity.toJson()}.',
      );
      _transport.respondPair(
        targetAddress: request.fromAddress,
        accepted: false,
        localDeviceId: _localDeviceId,
        localDeviceName: _localDeviceName,
        localPlatform: localPlatform,
        mode: request.requestedMode,
        rejectionReason: 'security_level_too_low',
      );
      return;
    }

    // If remote security is stronger than our configured level, no warning is
    // necessary. If remote security is weaker (but not rejected), surface a
    // non-blocking warning to the user.
    if (remoteSecurity.index < localSecurity.index) {
      _pendingSecurityWarningMessage =
          'Connection is less secure than your configured level.';
    } else {
      _pendingSecurityWarningMessage = null;
    }

    if (isTrustedIncomingDevice(request.fromDeviceId)) {
      logger.d(
        '[Handoff] Auto-accept incoming pair from trusted device=${request.fromDeviceId}',
      );
      _acceptIncomingPairRequest(request, manual: false);
      return;
    }

    _pendingPairRequest = request;
    _setPhase(ConnectPhase.pairing);
  }

  void _onPairResponse(ConnectPairResponse response) {
    if (_pairingTargetDeviceId == null ||
        response.fromDeviceId != _pairingTargetDeviceId) {
      return;
    }

    // Cancel any outstanding pairing timeout
    _pairingTimeoutTimer?.cancel();
    _pairingTimeoutTimer = null;

    if (response.accepted) {
      logger.d(
        '[Handoff] Pair accepted by ${response.fromDeviceName} (${response.fromDeviceId}) @ ${response.fromAddress} mode=${response.linkMode.toJson()}',
      );
      _activeLinkMode = response.linkMode;
      markLinkedSyncingAsHost(response.fromDeviceId, response.fromDeviceName);
      _pairingTargetAddress = response.fromAddress;
      _linkedPeerAddress = response.fromAddress;
      _linkedPeerName = response.fromDeviceName;
      _syncLinkedOutputDestination();

      // For full handoff: Host sends its snapshot to Target
      // For control-only: Target will send its snapshot to Host, so don't send
      if (response.linkMode == ConnectLinkMode.fullHandoff) {
        _sendCurrentSnapshotToTarget(response.fromAddress);
      }

      unawaited(_pauseLocalPlaybackAsHost());
    } else {
      logger.d(
        '[Handoff] Pair rejected by ${response.fromDeviceName} (${response.fromDeviceId})',
      );
      _lastRejectedPairingTargetDeviceId = response.fromDeviceId;
      _linkedDeviceId = null;
      _linkedPeerName = null;
      _activeLinkMode = ConnectLinkMode.fullHandoff;
      _pairingTargetDeviceId = null;
      _pairingTargetAddress = null;
      _linkedPeerAddress = null;
      _setPhase(ConnectPhase.idle);
      if (response.rejectionReason == 'security_level_too_low') {
        setError(
          'Target device\'s connection security level is too low. Want to try again with lower, but equal, level security?',
          ConnectErrorCode.securityLevelTooLow,
        );
      } else {
        setError('Pair request rejected by target device.');
      }
    }
  }

  void _onSnapshotSync(ConnectSnapshotSync sync) {
    if (sync.fromDeviceId == _localDeviceId) return;

    logger.d(
      '[Handoff] Snapshot sync from ${sync.fromDeviceId} queue=${sync.snapshot.queue.length} index=${sync.snapshot.currentIndex}',
    );

    _linkedPeerAddress = sync.fromAddress;
    final isHostSnapshot =
        isHost ||
        (_pairingTargetDeviceId != null &&
            sync.fromDeviceId == _pairingTargetDeviceId &&
            _role != ConnectRole.target);
    if (isHostSnapshot) {
      if (!isHost) {
        markLinkedSyncingAsHost(
          sync.fromDeviceId,
          _discoveredById[sync.fromDeviceId]?.name ?? sync.fromDeviceId,
        );
      }
      if (!_shouldApplyHostSnapshot(sync.snapshot)) {
        logger.d('[Handoff] Ignored duplicate snapshot_sync from target.');
        return;
      }
      unawaited(_applyIncomingSnapshotAsHost(sync));
      return;
    }

    _applyIncomingSnapshot(sync);
  }

  void _onStateDelta(ConnectStateDeltaSync deltasync) {
    if (deltasync.delta.deviceId == _localDeviceId) return;

    _linkedPeerAddress = deltasync.fromAddress;
    if (isHost) {
      if (_linkedDeviceId != null &&
          deltasync.fromDeviceId != _linkedDeviceId) {
        return;
      }

      if (_isStaleHostDelta(deltasync.delta)) {
        logger.d(
          '[Handoff] Ignored stale state delta seq=${deltasync.delta.seq} ts=${deltasync.delta.ts}',
        );
        return;
      }

      // Host receives deltas from Target to update UI.
      final mergedPlaying = deltasync.delta.isPlaying ?? _linkedIsPlaying;
      if (deltasync.delta.playbackSpeed != null) {
        _linkedPlaybackSpeed = deltasync.delta.playbackSpeed!
            .clamp(0.5, 2.0)
            .toDouble();
      }
      final mergedPosition = Duration(
        milliseconds:
            deltasync.delta.positionMs ?? _linkedPosition.inMilliseconds,
      );
      _setLinkedPlaybackState(
        isPlaying: mergedPlaying,
        position: mergedPosition,
        notify: true,
      );

      final audio = _audioHandler;
      if (_activeLinkMode == ConnectLinkMode.controlOnly && audio != null) {
        _applyHostDeltaToPassiveSnapshot(audio, deltasync.delta);
      }
      return;
    }

    // Target should not typically receive deltas; this is for future use
    logger.d('[Handoff] Target received delta (unexpected)');
  }

  void _onPositionPulse(ConnectPositionPulseSync pulsesync) {
    if (pulsesync.pulse.deviceId == _localDeviceId) return;

    _linkedPeerAddress = pulsesync.fromAddress;
    if (!isHost) return; // Only Host processes position pulses from Target

    final pulse = pulsesync.pulse;

    // Update host UI with target's current position for interpolation
    // Apply pulse to linked playback state without notifying non-position listeners.
    _setLinkedPlaybackState(
      isPlaying: _linkedIsPlaying,
      position: Duration(milliseconds: pulse.positionMs),
      notify: false,
    );
  }

  void _onCommandIntent(ConnectCommandIntent intent) {
    if (!isHost) return;
    if (_linkedDeviceId == null || intent.fromDeviceId != _linkedDeviceId) {
      return;
    }

    logger.d(
      '[Handoff] Command intent from target ${intent.fromDeviceId}: ${intent.command}',
    );
    _linkedPeerAddress = intent.fromAddress;
    _linkedPeerName ??= _discoveredById[intent.fromDeviceId]?.name;

    // In control-only mode: Target is the authority. Don't re-issue commands.
    // Instead, just acknowledge and update UI state for sync.
    if (_activeLinkMode == ConnectLinkMode.controlOnly) {
      logger.d(
        '[Handoff] Control-only mode: Host received target command ${intent.command} - acknowledging without re-issuing',
      );
      // Request snapshot from target to sync UI
      unawaited(_requestCommand(_cmdRequestSnapshot));
      return;
    }

    // In full handoff mode: Host is the authority. Re-issue the command to target.
    _issueHostCommand(intent.command, intent.payload);
  }

  void _onCommandApply(ConnectCommandApply apply) {
    if (!isTarget) return;
    if (_linkedDeviceId == null || apply.fromDeviceId != _linkedDeviceId) {
      return;
    }

    logger.i(
      '[Handoff] Command apply from host seq=${apply.sequence} cmd=${apply.command}',
    );
    _linkedPeerAddress = apply.fromAddress;
    _linkedPeerName ??= _discoveredById[apply.fromDeviceId]?.name;
    _applyCommandAsTarget(apply);
  }

  void _onCommandAck(ConnectCommandAck ack) {
    if (!isHost) return;
    if (_linkedDeviceId == null || ack.fromDeviceId != _linkedDeviceId) {
      return;
    }

    logger.d('[Handoff] Command ack from target seq=${ack.sequence}');
    _linkedPeerAddress = ack.fromAddress;
    _linkedPeerName ??= _discoveredById[ack.fromDeviceId]?.name;
    markCommandAcked(ack.sequence);
    _setLinkedPlaybackState(
      isPlaying: ack.isPlaying,
      position: Duration(milliseconds: ack.positionMs),
      notify: true,
    );
    if (ack.snapshot != null) {
      logger.d(
        '[Handoff] Command ack has snapshot: queue=${ack.snapshot!.queue.length} index=${ack.snapshot!.currentIndex} playing=${ack.snapshot!.isPlaying}',
      );
      if (isHost && _activeLinkMode == ConnectLinkMode.controlOnly) {
        if (_lastHostSnapshotAckSequence == ack.sequence ||
            !_shouldApplyHostSnapshot(ack.snapshot!, sequence: ack.sequence)) {
          logger.d(
            '[Handoff] Ignored duplicate command_ack snapshot seq=${ack.sequence}.',
          );
          return;
        }
        _lastHostSnapshotAckSequence = ack.sequence;
        logger.d(
          '[Handoff] Applying ack snapshot in control-only mode to sync Host UI',
        );
        unawaited(
          _applyIncomingSnapshotAsHost(
            ConnectSnapshotSync(
              fromDeviceId: ack.fromDeviceId,
              fromAddress: ack.fromAddress,
              snapshot: ack.snapshot!,
            ),
          ),
        );
      } else {
        applyResolvedYoutubeIds(ack.snapshot!.resolvedYoutubeIds);
      }
    }
    if (_phase == ConnectPhase.linkedSyncing) {
      _setPhase(ConnectPhase.linkedPlaying);
    } else {
      notifyListeners();
    }
  }

  // legacy playback pulse handler removed; use position_pulse instead

  void _onUnlinkEvent(ConnectUnlinkEvent event) {
    final matchesLinkedPeer =
        event.fromDeviceId == _linkedDeviceId ||
        event.fromDeviceId == _pairingTargetDeviceId;
    if (!matchesLinkedPeer) {
      return;
    }

    final audio = _audioHandler;
    final resumePosition = audio?.throttledPosition ?? _linkedPosition;
    final resumePlaying = audio?.isPlaying ?? _linkedIsPlaying;

    logger.d(
      '[Handoff] Incoming unlink from ${event.fromDeviceId} @ ${event.fromAddress}; applying local disconnect.',
    );
    unlink(
      localResumed: true,
      resumePosition: resumePosition,
      resumePlaying: resumePlaying,
      notifyPeer: false,
    );
  }

  /// Handoff owns the "active destination" slot for as long as a link is up;
  /// this just reflects that into `_activeConnectionKind`/`_linkedDeviceType`.
  /// It never touches this device's own audio-output routing.
  void _syncLinkedOutputDestination() {
    final linkedId = _linkedDeviceId;
    if (linkedId == null || linkedId.isEmpty) {
      _clearHandoffOutputDestination();
      return;
    }

    final device = _discoveredById[linkedId];
    final type = HandoffDeviceTypeUi.fromPlatform(device?.platform);
    if (_activeConnectionKind == ConnectionKind.handoff &&
        _linkedDeviceType == type) {
      return;
    }
    _activeConnectionKind = ConnectionKind.handoff;
    _linkedDeviceType = type;
    notifyListeners();
  }

  void _clearHandoffOutputDestination() {
    if (_activeConnectionKind != ConnectionKind.handoff) return;
    _activeConnectionKind = ConnectionKind.none;
    _linkedDeviceType = null;
    notifyListeners();
  }

  Future<void> _startOutputRouteMonitoring() async {
    try {
      if (_audioHandler == null) return;

      final devices = _audioHandler!.outputDevices.toSet();

      _updateAvailableOutputDevices(devices);
    } catch (error) {
      logger.w('[Audio] Output route monitoring unavailable.', error: error);
      _availableOutputDevices = const [];
    }
  }

  Future<void> _refreshOutputDevicesInternal() async {
    try {
      if (_audioHandler == null) return;

      final devices = _audioHandler!.outputDevices.toSet();

      _updateAvailableOutputDevices(devices);
    } catch (error) {
      logger.w('[Audio] Failed to refresh output routes.', error: error);
    }
  }

  /// Reconciles the platform's reported output devices with local state.
  ///
  /// Audio-device auto-detection (reflecting whatever the OS already
  /// considers "current", e.g. the user paired Bluetooth headphones outside
  /// the app) is skipped while a handoff link is active, since handoff owns
  /// the active destination slot until it's unlinked.
  void _updateAvailableOutputDevices(Set<AudioOutputDevice> devices) {
    final nextDevices = devices.toList()
      ..sort((a, b) => (a.name ?? '').compareTo(b.name ?? ''));

    final wasChanged = !_sameOutputDevices(
      _availableOutputDevices,
      nextDevices,
    );
    _availableOutputDevices = nextDevices;

    var activeChanged = false;
    if (_activeConnectionKind != ConnectionKind.handoff) {
      // Prefer the handler's own `activeOutputDevice` — it's fed by the
      // engine's dedicated "active device changed" stream, so it's the
      // authoritative signal for what the OS currently considers active.
      // Falling back to scanning each device's own `isCurrent` flag is
      // what caused the original bug: that flag can lag or be unset for a
      // beat right after startup, well before the device list itself goes
      // stale, so it isn't safe to treat as the source of truth on its own.
      AudioOutputDevice? nextOutput = _audioHandler?.activeOutputDevice;
      if (nextOutput == null) {
        final currentMatches = nextDevices.where((d) => d.isCurrent);
        nextOutput = currentMatches.isNotEmpty ? currentMatches.first : null;
      }
      // Guard against the handler's pick having fallen out of the latest
      // device list (e.g. it was just unplugged and the list updated
      // first).
      if (nextOutput != null &&
          !nextDevices.any((d) => d.id == nextOutput!.id)) {
        nextOutput = null;
      }

      final manual = _manualAudioOutputDevice;
      if (manual != null) {
        final manualMatch = nextDevices.where((d) => d.id == manual.id);
        if (manualMatch.isEmpty) {
          _manualAudioOutputDevice = null;
        } else if (nextOutput == null || nextOutput.id != manual.id) {
          // The OS hasn't confirmed our manual pick as "current" yet (or
          // can't report it); keep showing what the user chose.
          nextOutput = manualMatch.first;
        }
      }

      // Desktop platforms have no meaningful "no external device" state —
      // whatever output the OS reports as current (even the built-in
      // speakers) IS the active audio device. Only mobile collapses an
      // integrated device (phone earpiece/speaker) down to "none".
      final isMobile = isMobilePlatform;
      final isBuiltIn =
          nextOutput == null ||
          (isMobile &&
              nextOutput.connectionType == AudioConnectionType.integrated);
      final nextKind = isBuiltIn ? ConnectionKind.none : ConnectionKind.audio;
      final nextDevice = isBuiltIn ? null : nextOutput;

      if (_activeConnectionKind != nextKind ||
          _activeAudioOutputDevice?.id != nextDevice?.id) {
        _activeConnectionKind = nextKind;
        _activeAudioOutputDevice = nextDevice;
        activeChanged = true;
      }
    }

    if (wasChanged || activeChanged) {
      notifyListeners();
    }
  }

  bool _sameOutputDevices(
    List<AudioOutputDevice> previous,
    List<AudioOutputDevice> next,
  ) {
    if (previous.length != next.length) {
      return false;
    }
    for (var i = 0; i < previous.length; i++) {
      if (previous[i].id != next[i].id ||
          previous[i].name != next[i].name ||
          previous[i].isCurrent != next[i].isCurrent) {
        return false;
      }
    }
    return true;
  }

  Future<void> _applyIncomingSnapshot(ConnectSnapshotSync sync) async {
    try {
      logger.d(
        '[Handoff] Applying incoming snapshot from ${sync.fromDeviceId}.',
      );
      markLinkedSyncingAsTarget(
        sync.fromDeviceId,
        _discoveredById[sync.fromDeviceId]?.name ?? sync.fromDeviceId,
      );
      applyResolvedYoutubeIds(sync.snapshot.resolvedYoutubeIds);

      final audioHandler = _audioHandler;
      if (audioHandler != null) {
        await _audioCommandApplier.applySnapshot(
          audioHandler,
          sync.snapshot,
          autoPlay: true,
          preserveVolume: true,
        );
        logger.d(
          '[Handoff] _applyIncomingSnapshot: applied snapshot -> audio.currentIndex=${audioHandler.currentIndex} isPlaying=${audioHandler.isPlaying} positionMs=${audioHandler.position.inMilliseconds}',
        );
      }

      markLinkedPlaying(
        isPlaying: sync.snapshot.isPlaying,
        position: Duration(milliseconds: sync.snapshot.positionMs),
      );
      if (sync.snapshot.playbackSpeed != null) {
        _linkedPlaybackSpeed = sync.snapshot.playbackSpeed!
            .clamp(0.5, 2.0)
            .toDouble();
      }
      _sendTargetPlaybackPulse();
    } catch (_) {
      setError('Failed to apply snapshot from host device.');
      logger.e('[Handoff] Failed to apply incoming snapshot.');
    }
  }

  Future<void> _applyIncomingSnapshotAsHost(ConnectSnapshotSync sync) async {
    final audioHandler = _audioHandler;
    if (audioHandler != null) {
      try {
        logger.d(
          '[Handoff] Applying incoming snapshot as host: queue=${sync.snapshot.queue.length} index=${sync.snapshot.currentIndex} isPlaying=${sync.snapshot.isPlaying}',
        );
        audioHandler.applyPassiveConnectSnapshot(sync.snapshot);
        logger.d(
          '[Handoff] Applied snapshot successfully. Audio handler currentIndex=${audioHandler.currentIndex}',
        );
      } catch (e) {
        logger.e(
          '[Handoff] Failed to apply incoming snapshot as host',
          error: e,
        );
      }
    } else {
      logger.w('[Handoff] Audio handler is null, cannot apply snapshot');
    }

    applyResolvedYoutubeIds(sync.snapshot.resolvedYoutubeIds);
    if (sync.snapshot.playbackSpeed != null) {
      _linkedPlaybackSpeed = sync.snapshot.playbackSpeed!
          .clamp(0.5, 2.0)
          .toDouble();
    }
    if (sync.snapshot.volume != null && _pendingRemoteVolume == null) {
      _activeRemoteVolume = sync.snapshot.volume!.clamp(0.0, 1.0).toDouble();
    }
    markLinkedPlaying(
      isPlaying: sync.snapshot.isPlaying,
      position: Duration(milliseconds: sync.snapshot.positionMs),
    );
    _syncPlatformRemoteVolumeControl();
    unawaited(_pauseLocalPlaybackAsHost());
  }

  bool _isStaleHostDelta(ConnectStateDelta delta) {
    if (delta.seq <= _lastHostDeltaSeq) {
      return true;
    }
    if (_lastHostDeltaTs >= 0 && delta.ts > 0 && delta.ts < _lastHostDeltaTs) {
      return true;
    }
    _lastHostDeltaSeq = delta.seq;
    if (delta.ts > 0) {
      _lastHostDeltaTs = delta.ts;
    }
    return false;
  }

  bool _shouldApplyHostSnapshot(
    ConnectPlaybackSnapshot snapshot, {
    int? sequence,
  }) {
    if (sequence != null && _lastHostSnapshotAckSequence == sequence) {
      return false;
    }

    final fingerprint = Object.hash(
      snapshot.queue.length,
      snapshot.currentIndex,
      snapshot.isPlaying,
      snapshot.positionMs,
      snapshot.durationMs,
    );
    final now = DateTime.now();
    final lastAppliedAt = _lastHostSnapshotAppliedAt;
    final appliedRecently =
        lastAppliedAt != null &&
        now.difference(lastAppliedAt).inMilliseconds < 900;

    if (appliedRecently && fingerprint == _lastHostSnapshotFingerprint) {
      return false;
    }

    _lastHostSnapshotFingerprint = fingerprint;
    _lastHostSnapshotAppliedAt = now;
    return true;
  }

  void _applyHostDeltaToPassiveSnapshot(
    WispAudioHandler audio,
    ConnectStateDelta delta,
  ) {
    final base = audio.buildConnectSnapshot();
    final merged = ConnectPlaybackSnapshot(
      queue: delta.queue ?? base.queue,
      originalQueue: base.originalQueue,
      currentIndex: delta.currentIndex ?? base.currentIndex,
      positionMs: delta.positionMs ?? base.positionMs,
      durationMs: delta.durationMs ?? base.durationMs,
      isPlaying: delta.isPlaying ?? base.isPlaying,
      shuffleEnabled: delta.shuffleEnabled ?? base.shuffleEnabled,
      repeatMode: delta.repeatMode ?? base.repeatMode,
      playbackContext: audio.playbackContext ?? base.playbackContext,
      volume: delta.volume ?? base.volume,
      playbackSpeed: delta.playbackSpeed ?? base.playbackSpeed,
      resolvedYoutubeIds: base.resolvedYoutubeIds,
    );
    audio.applyPassiveConnectSnapshot(merged);
    if (delta.volume != null && _pendingRemoteVolume == null) {
      _activeRemoteVolume = delta.volume!.clamp(0.0, 1.0).toDouble();
      _syncPlatformRemoteVolumeControl();
      notifyListeners();
    }
  }

  void _ensureTargetPulseTimer() {
    _targetPulseTimer ??= Timer.periodic(const Duration(milliseconds: 500), (
      _,
    ) {
      _sendTargetPlaybackPulse();
    });
  }

  void _stopTargetPulseTimer() {
    _targetPulseTimer?.cancel();
    _targetPulseTimer = null;
  }

  void _ensureHostInterpolationTimer() {
    _hostInterpolationTimer ??= Timer.periodic(
      const Duration(milliseconds: 250),
      (_) {
        if (!isHost || !isLinked || !_linkedIsPlaying) {
          _stopHostInterpolationTimer();
          return;
        }
        if (!_disposed) {
          _linkedPositionNotifier.value = linkedInterpolatedPosition;
        }
      },
    );
  }

  void _stopHostInterpolationTimer() {
    _hostInterpolationTimer?.cancel();
    _hostInterpolationTimer = null;
  }

  void _sendTargetPlaybackPulse({String? peerAddressOverride}) {
    if (!isTarget) return;
    final peerAddress =
        peerAddressOverride ?? _linkedPeerAddress ?? _pairingTargetAddress;
    if (peerAddress == null || peerAddress.isEmpty) {
      logger.w(
        '[Handoff] _sendTargetPlaybackPulse: no valid peer address (linked=$_linkedPeerAddress, pairing=$_pairingTargetAddress)',
      );
      return;
    }

    final audio = _audioHandler;
    if (audio == null) return;

    logger.d('[Handoff] _sendTargetPlaybackPulse to=$peerAddress');
    // Get current position and playing state
    final positionMs = audio.position.inMilliseconds;
    final isPlaying = audio.isPlaying;

    _setLinkedPlaybackState(
      isPlaying: isPlaying,
      position: Duration(milliseconds: positionMs),
      notify: false,
    );

    // Send new format position pulse with seq and ts
    _transport.sendPositionPulse(
      targetAddress: peerAddress,
      fromDeviceId: _localDeviceId,
      pulse: ConnectPositionPulse(
        deviceId: _localDeviceId,
        seq: _nextPositionPulseSeq++,
        ts: DateTime.now().millisecondsSinceEpoch,
        positionMs: positionMs,
      ),
    );

    final currentTrackId = audio.currentTrack?.id;
    final currentIndex = audio.currentIndex;
    final queue = audio.queueTracks;
    final queueSignature = (queue.length, identityHashCode(queue));
    final stateSignature = (
      currentTrackId,
      currentIndex,
      audio.isPlaying,
      audio.shuffleEnabled,
      audio.repeatMode,
      audio.volume,
      audio.playbackSpeed,
    );
    final now = DateTime.now();
    final shouldSendSnapshot =
        queueSignature != _lastTargetQueueSignature ||
        _lastTargetSnapshotSentAt == null;
    if (shouldSendSnapshot) {
      _lastTargetQueueSignature = queueSignature;
      _lastTargetStateSignature = stateSignature;
      _lastTargetSnapshotSentAt = now;
      _sendCurrentSnapshotToHost(peerAddress);
    } else if (stateSignature != _lastTargetStateSignature) {
      _lastTargetStateSignature = stateSignature;
      _transport.sendStateDelta(
        targetAddress: peerAddress,
        fromDeviceId: _localDeviceId,
        delta: ConnectStateDelta(
          deviceId: _localDeviceId,
          seq: _nextStateDeltaSeq++,
          ts: now.millisecondsSinceEpoch,
          positionMs: positionMs,
          currentIndex: currentIndex,
          isPlaying: isPlaying,
          shuffleEnabled: audio.shuffleEnabled,
          repeatMode: audio.repeatMode.toJson(),
          durationMs: audio.duration.inMilliseconds,
          volume: audio.volume,
          playbackSpeed: audio.playbackSpeed,
        ),
      );
    }
  }

  @visibleForTesting
  void sendTargetPlaybackPulseForTesting({String? peerAddress}) =>
      _sendTargetPlaybackPulse(peerAddressOverride: peerAddress);

  void _sendCurrentSnapshotToTarget(String? targetAddress) {
    final address = targetAddress ?? _pairingTargetAddress;
    final audioHandler = _audioHandler;
    if (address == null || address.isEmpty || audioHandler == null) {
      return;
    }

    final snapshot = audioHandler.buildConnectSnapshot(
      includeOriginalQueue: false,
    );
    logger.d(
      '[Handoff] Sending snapshot to target=$address queue=${snapshot.queue.length} index=${snapshot.currentIndex} playing=${snapshot.isPlaying}',
    );
    applyResolvedYoutubeIds(snapshot.resolvedYoutubeIds);
    // Use lean parameters to avoid oversized UDP datagrams on target (Windows UDP limit)
    _transport.sendSnapshot(
      targetAddress: address,
      fromDeviceId: _localDeviceId,
      snapshot: snapshot,
      includeOriginalQueue: false,
      includeResolvedYoutubeIds: false,
    );

    markLinkedPlaying(
      isPlaying: snapshot.isPlaying,
      position: Duration(milliseconds: snapshot.positionMs),
    );
  }

  Future<void> _requestCommand(
    String command, {
    Map<String, dynamic> payload = const {},
  }) async {
    if (!isLinked) return;

    final payloadSummary = _summarizePayload(command, payload);
    logger.d(
      '[Handoff] Request command role=$_role linked=$isLinked cmd=$command $payloadSummary peer=$_linkedPeerAddress pairTarget=$_pairingTargetAddress',
    );

    if (isHost) {
      await _issueHostCommand(command, payload);
      return;
    }

    final peerAddress = _linkedPeerAddress;
    if (!isTarget || peerAddress == null || peerAddress.isEmpty) {
      return;
    }

    _transport.sendCommandIntent(
      targetAddress: peerAddress,
      fromDeviceId: _localDeviceId,
      command: command,
      payload: payload,
    );
  }

  Future<void> _issueHostCommand(
    String command,
    Map<String, dynamic> payload,
  ) async {
    if (!isHost) return;
    final peerAddress = _linkedPeerAddress ?? _pairingTargetAddress;
    if (peerAddress == null || peerAddress.isEmpty) return;

    final sequence = ++_hostCommandSequence;
    final payloadSummary = _summarizePayload(command, payload);
    logger.d(
      '[Handoff] Host issue seq=$sequence cmd=$command $payloadSummary target=$peerAddress',
    );
    markCommandApplied(sequence);
    _transport.sendCommandApply(
      targetAddress: peerAddress,
      fromDeviceId: _localDeviceId,
      sequence: sequence,
      command: command,
      payload: payload,
    );
  }

  String _summarizePayload(String command, Map<String, dynamic> payload) {
    if (payload.isEmpty) return 'payload={}';

    switch (command) {
      case 'set_queue':
        final trackCount = (payload['tracks'] is List)
            ? (payload['tracks'] as List).length
            : 0;
        return 'payloadSize=set_queue(tracks=$trackCount)';
      case 'seek':
        final posMs = payload['position_ms'];
        return 'payloadSize=seek(posMs=$posMs)';
      default:
        return 'payloadSize=$command(keys=${payload.keys.length})';
    }
  }

  Future<void> _pauseLocalPlaybackAsHost() async {
    final audio = _audioHandler;
    if (audio == null) return;

    try {
      if (!audio.isPlaying && !audio.isLoading && !audio.isBuffering) {
        return;
      }
      await audio.pause();
      logger.d(
        '[Handoff] Paused local controller playback after linking as host.',
      );
    } catch (_) {
      logger.w(
        '[Handoff] Failed to pause local controller playback after linking as host.',
      );
    }
  }

  Future<void> _applyCommandAsTarget(ConnectCommandApply apply) async {
    final audio = _audioHandler;
    if (audio == null) {
      logger.w('[Handoff] Target cannot apply command: audio handler null');
      return;
    }

    try {
      if (apply.command == _cmdRequestSnapshot) {
        final snapshot = audio.buildConnectSnapshot();
        logger.d(
          '[Handoff] Target responding to snapshot request seq=${apply.sequence}',
        );
        _transport.sendCommandAck(
          targetAddress: apply.fromAddress,
          fromDeviceId: _localDeviceId,
          sequence: apply.sequence,
          isPlaying: snapshot.isPlaying,
          positionMs: snapshot.positionMs,
          snapshot: snapshot,
        );
        markLinkedPlaying(
          isPlaying: snapshot.isPlaying,
          position: Duration(milliseconds: snapshot.positionMs),
        );
        return;
      }

      var applyFailed = false;
      logger.d(
        '[Handoff] Target apply seq=${apply.sequence} cmd=${apply.command} payload=${apply.payload}',
      );
      try {
        await _audioCommandApplier.apply(
          audio: audio,
          command: apply.command,
          payload: apply.payload,
        );
      } catch (e, st) {
        applyFailed = true;
        setError('Failed to apply remote command.');
        logger.e(
          '[Handoff] Failed to apply remote command seq=${apply.sequence} cmd=${apply.command} error=$e',
          error: e,
          stackTrace: st,
        );
      }

      markCommandApplied(apply.sequence);
      const lightweightCommands = <String>{
        'play',
        'pause',
        'toggle',
        'toggle_play_pause',
        'seek',
        'set_volume',
        'volume',
        'set_shuffle',
        'shuffle',
        'set_repeat',
        'repeat',
        'next',
        'skip_next',
        'previous',
        'skip_previous',
      };
      final sendFullSnapshot = !lightweightCommands.contains(apply.command);
      final snapshot = sendFullSnapshot ? audio.buildConnectSnapshot() : null;
      final isPlayingNow = snapshot?.isPlaying ?? audio.isPlaying;
      final positionMsNow = snapshot?.positionMs ?? audio.position.inMilliseconds;
      logger.d(
        '[Handoff] Target ack seq=${apply.sequence} applied=${!applyFailed} playing=$isPlayingNow posMs=$positionMsNow fullSnapshot=$sendFullSnapshot to=${apply.fromAddress}',
      );
      // Resolve a safe target address to reply to. Prefer the packet's
      // source address, but fall back to our linked peer or discovered
      // device entry if the source looks invalid (eg. 0.0.0.0).
      String? targetAddr = apply.fromAddress;
      logger.d(
        '[Handoff] Preparing command_ack: packet.fromAddress=${apply.fromAddress} linkedPeer=$_linkedPeerAddress discovered=${_discoveredById[apply.fromDeviceId]?.address} pairingTarget=$_pairingTargetAddress',
      );
      if (targetAddr.isEmpty || targetAddr == '0.0.0.0') {
        targetAddr = _linkedPeerAddress;
      }
      if (targetAddr == null || targetAddr.isEmpty || targetAddr == '0.0.0.0') {
        targetAddr =
            _discoveredById[apply.fromDeviceId]?.address ??
            _pairingTargetAddress;
      }

      if (targetAddr == null || targetAddr.isEmpty || targetAddr == '0.0.0.0') {
        logger.w(
          '[Handoff] No valid address to send command_ack for seq=${apply.sequence} to ${apply.fromDeviceId}; resolved targetAddr=$targetAddr',
        );
      } else {
        logger.d(
          '[Handoff] Sending command_ack seq=${apply.sequence} to $targetAddr (fromDevice=${apply.fromDeviceId})',
        );
        _transport.sendCommandAck(
          targetAddress: targetAddr,
          fromDeviceId: _localDeviceId,
          sequence: apply.sequence,
          isPlaying: isPlayingNow,
          positionMs: positionMsNow,
          snapshot: snapshot,
        );
      }
      markLinkedPlaying(
        isPlaying: isPlayingNow,
        position: Duration(milliseconds: positionMsNow),
      );
      _sendTargetPlaybackPulse();
    } catch (e, st) {
      logger.e(
        '[Handoff] Target command ack failed seq=${apply.sequence} cmd=${apply.command}',
        error: e,
        stackTrace: st,
      );
    }
  }

  void _acceptIncomingPairRequest(
    ConnectPairRequest request, {
    required bool manual,
  }) {
    _pendingSecurityWarningMessage = null;
    _activeLinkMode = request.requestedMode;
    _transport.respondPair(
      targetAddress: request.fromAddress,
      accepted: true,
      localDeviceId: _localDeviceId,
      localDeviceName: _localDeviceName,
      localPlatform: localPlatform,
      mode: request.requestedMode,
    );
    markLinkedSyncingAsTarget(request.fromDeviceId, request.fromDeviceName);
    _pairingTargetAddress = request.fromAddress;
    _linkedPeerAddress = request.fromAddress;
    _linkedPeerName = request.fromDeviceName;
    unawaited(
      _preferences?.recordTrustedDeviceConnection(
        id: request.fromDeviceId,
        name: request.fromDeviceName,
        platform: request.fromPlatform,
      ),
    );
    logger.d(
      '[Handoff] Accepted incoming pair from ${request.fromDeviceName} (${request.fromDeviceId}) @ ${request.fromAddress} mode=${request.requestedMode.toJson()} manual=$manual',
    );
    _pendingPairRequest = null;

    // For control-only: Target sends its snapshot to Host for UI sync
    if (request.requestedMode == ConnectLinkMode.controlOnly) {
      _sendCurrentSnapshotToHost(request.fromAddress);
    }

    if (manual && !isTrustedIncomingDevice(request.fromDeviceId)) {
      _pendingTrustPromptDeviceId = request.fromDeviceId;
      _pendingTrustPromptDeviceName = request.fromDeviceName;
      _pendingTrustPromptDevicePlatform = request.fromPlatform;
    }
    notifyListeners();
  }

  void _sendCurrentSnapshotToHost(String targetAddress) {
    final audioHandler = _audioHandler;
    if (audioHandler == null) {
      return;
    }
    final snapshot = audioHandler.buildConnectSnapshot(
      includeOriginalQueue: false,
    );
    try {
      logger.d(
        '[Handoff] Sending snapshot to host target=$targetAddress queue=${snapshot.queue.length} index=${snapshot.currentIndex} playing=${snapshot.isPlaying}',
      );
      _transport.sendSnapshot(
        targetAddress: targetAddress,
        fromDeviceId: _localDeviceId,
        snapshot: snapshot,
        includeOriginalQueue: false,
        includeResolvedYoutubeIds: false,
      );
      markLinkedPlaying(
        isPlaying: snapshot.isPlaying,
        position: Duration(milliseconds: snapshot.positionMs),
      );
    } catch (error, stackTrace) {
      logger.e(
        '[Handoff] Failed to send initial snapshot to host target=$targetAddress queue=${snapshot.queue.length} index=${snapshot.currentIndex}',
        error: error,
        stackTrace: stackTrace,
      );
      setError('Failed to send initial sync snapshot.');
    }
  }

  Future<void> _persistPreferredModesByDevice() async {
    final serialized = <String, String>{
      for (final entry in _preferredModesByDevice.entries)
        entry.key: entry.value.toJson(),
    };
    await _prefs?.setString(
      _keyPreferredModesByDevice,
      json.encode(serialized),
    );
    notifyListeners();
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _linkedPositionNotifier.dispose();
    _remoteVolumeFeedbackController.close();
    unawaited(shutdown());
    super.dispose();
  }

  Future<void> shutdown() async {
    if (_transportDisposed) return;
    _transportDisposed = true;
    if (_lifecycleObserverRegistered) {
      WidgetsBinding.instance.removeObserver(this);
      _lifecycleObserverRegistered = false;
    }
    _preferences?.removeListener(_onPreferencesChanged);
    _audioHandler?.removeListener(_onAudioHandlerChanged);
    _outboundPublishDebounce?.cancel();
    _outboundKeepaliveTimer?.cancel();
    _remoteVolumeThrottleTimer?.cancel();
    _remoteHydrateRetryTimer?.cancel();
    _remoteHydratedTracks.clear();
    _remoteHydratingKeys.clear();
    _remoteHydrateFailedAt.clear();
    _lastMirroredRemoteState = null;
    await _stopAllHandoffCartridges(detachActive: false);
    _detachHandoffManager();
    _pruneTimer?.cancel();
    _deviceSubscription?.cancel();
    _pairRequestSubscription?.cancel();
    _pairResponseSubscription?.cancel();
    _snapshotSubscription?.cancel();
    _stateDeltaSubscription?.cancel();
    _positionPulseSubscription?.cancel();
    _commandIntentSubscription?.cancel();
    _commandApplySubscription?.cancel();
    _commandAckSubscription?.cancel();
    _unlinkSubscription?.cancel();
    _deviceLeftSubscription?.cancel();
    // legacy playback pulse subscription removed
    _stopTargetPulseTimer();
    _stopHostInterpolationTimer();
    await _transport.dispose();
  }
}

class SystemUi {
  static const _channel = MethodChannel('dev.wizeshi.wisp/system_ui');

  /// Returns false if unsupported (pre-Android 11, or this isn't Android/iOS
  /// at all) — callers should keep their existing fallback UI in that case.
  static Future<bool> showOutputSwitcher({Rect? anchorRect}) async {
    try {
      final args = anchorRect == null
          ? null
          : <String, double>{
              'x': anchorRect.left,
              'y': anchorRect.top,
              'width': anchorRect.width,
              'height': anchorRect.height,
            };
      final opened = await _channel.invokeMethod<bool>(
        'showOutputSwitcher',
        args,
      );
      return opened ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
