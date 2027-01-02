// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart' as audio_service;
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/services/system/connectivity_service.dart';
import 'package:wisp_audio_output_info/models/types.dart';
import 'package:wisp_playback_engine/wisp_playback_engine.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/data/cache/audio/audio_mapping_store.dart';
import 'package:wisp/data/sources/audio/audio_resolver.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/services/audio/episode_progress_store.dart';
import 'package:wisp/services/audio/playback_position_interpolator.dart';
import 'package:wisp/services/audio/streaming_server.dart';
import 'package:wisp/services/audio/playback_session_store.dart';
import 'package:wisp/services/system/android_background_audio_service.dart';

class OfflineTrackNotCachedException implements Exception {
  const OfflineTrackNotCachedException();
  @override
  String toString() => 'Exception: Offline and track not cached';
}

enum PlaybackState {
  idle,
  loading,
  playing,
  paused,
  error;

  String toJson() => name;

  static PlaybackState fromJson(String json) {
    return PlaybackState.values.firstWhere(
      (e) => e.name == json,
      orElse: () => PlaybackState.idle,
    );
  }
}

enum RepeatMode {
  off,
  all,
  one;

  String toJson() => name;

  static RepeatMode fromJson(String json) {
    return RepeatMode.values.firstWhere(
      (e) => e.name == json,
      orElse: () => RepeatMode.off,
    );
  }
}

enum PlaybackContextType {
  artist,
  album,
  playlist,
  show,
  searchResults,
  dj,
  unknown;

  String toJson() => name;

  static PlaybackContextType fromJson(String json) {
    return PlaybackContextType.values.firstWhere(
      (e) => e.name == json,
      orElse: () => PlaybackContextType.unknown,
    );
  }
}

class PlaybackContext {
  final PlaybackContextType type;
  final String id;
  final String name;
  final String source;

  bool get isDJ => type == PlaybackContextType.dj;

  PlaybackContext({
    required this.type,
    required this.id,
    required this.name,
    required this.source,
  });

  Map<String, dynamic> toJson() {
    return {'type': type.toJson(), 'id': id, 'name': name, 'source': source};
  }

  static PlaybackContext? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    return PlaybackContext(
      type: PlaybackContextType.fromJson(
        json['type'] as String? ?? PlaybackContextType.unknown.toJson(),
      ),
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      source: normalizeSource(json['source']),
    );
  }

  /// Whether [other] refers to the same playback context as this one —
  /// the single matching rule other code used to reimplement per-screen
  /// (`_isCurrentListPlaying` in list_detail.dart, `_isCurrentArtistPlaying`
  /// in artist_detail.dart, the track-row selectors in
  /// `playback_selectors.dart`). Prefers matching by [id] when both sides
  /// have a non-empty one; falls back to [name] otherwise, since some
  /// sources only ever surface a context name.
  bool matches(PlaybackContext other) {
    if (type != other.type) return false;
    if (id.isNotEmpty && other.id.isNotEmpty) return id == other.id;
    final thisName = name.trim();
    final otherName = other.name.trim();
    return thisName.isNotEmpty && thisName == otherName;
  }
}

class WispAudioHandler extends audio_service.BaseAudioHandler
    with ChangeNotifier {
  final WispPlaybackEngine _engine;

  double _lastVolume = 1.0;
  double? _savedVolume;

  // State
  PlaybackState _state = PlaybackState.idle;
  GenericSong? _currentTrack;
  List<GenericSong> _queue = [];
  List<GenericSong> _originalQueue = [];
  List<GenericSong> _cachedUnmodifiableQueue = const [];
  List<GenericSong> _cachedUnmodifiableOriginalQueue = const [];
  int _currentIndex = -1;
  bool _shuffleEnabled = false;
  RepeatMode _repeatMode = RepeatMode.off;
  bool _isOnline = true;
  String? _errorMessage;
  bool _gaplessPlaybackEnabled = false;
  bool _crossfadeEnabled = false;
  double _crossfadeDurationSeconds = 3.0;
  bool _equalizerEnabled = false;
  List<double> _equalizerBands = defaultEqualizerBands();
  bool _loudnessNormalizationEnabled = false;
  double _playbackSpeed = 1.0;
  double _lastAppliedEngineRate = 1.0;
  bool _lastAppliedEngineNarration = false;
  bool _autoSkipDJVoice = false;
  Future<bool> Function()? _djRefillHandler;
  void Function(GenericSong track)? _onNarrationObserved;
  final List<String> _tempNarrationFiles = [];
  bool _keepPositionBetweenRestarts = false;
  AudioQuality _preferredAudioQuality = AudioQuality.auto;
  ActiveTrackQualityInfo? _activeTrackQuality;
  static const int _maxTrackQualityCacheEntries = 200;
  final Map<String, ActiveTrackQualityInfo> _trackQualityCache = {};

  void _cacheTrackQuality(String key, ActiveTrackQualityInfo quality) {
    if (key.isEmpty) return;
    _trackQualityCache.remove(key);
    _trackQualityCache[key] = quality;
    while (_trackQualityCache.length > _maxTrackQualityCacheEntries) {
      _trackQualityCache.remove(_trackQualityCache.keys.first);
    }
  }
  int _savedPositionMs = 0;
  int _lastSessionSaveMs = 0;

  // Playback context
  PlaybackContext? _playbackContext;

  // Mirrors the engine's own PlaybackEngineState so getters stay cheap and
  // synchronous. This handler never reaches into the engine's players —
  // only into this cached snapshot and `_engine.state`/public methods.
  double _engineVolume = 1.0;
  bool _engineIsPlaying = false;
  bool _engineIsBuffering = false;
  bool _engineIsTransitioning = false;
  double? _engineAudioBitrate;
  int? _engineAudioSampleRate;
  PlaybackEngineError? _lastEngineError;
  List<AudioOutputDevice> _availableOutputDevices = const [];
  AudioOutputDevice? _activeOutputDevice;

  // Preload bookkeeping. Unlike the old handler, this is index/track
  // bookkeeping only — the engine owns whatever slots/players it needs to
  // actually hold the preloaded audio.
  int _preloadGeneration = 0;
  Future<void>? _preloadFuture;
  bool get _isPreloadInProgress => _preloadFuture != null;
  bool _isCrossfadePending = false;
  int? _preloadedNextIndex;
  GenericSong? _preloadedNextTrack;
  String? _lastFailedPreloadTrackId;
  int _lastPreloadFailureMs = 0;
  bool _lastPreloadFailedOffline = false;
  static const Duration _preloadRetryCooldown = Duration(seconds: 2);
  static const Duration _offlinePreloadRetryCooldown = Duration(seconds: 30);
  Duration get _currentPreloadRetryCooldown => _lastPreloadFailedOffline
      ? _offlinePreloadRetryCooldown
      : _preloadRetryCooldown;
  static const int _audioServiceQueueWindowRadius = 25;
  List<String> _lastBroadcastQueueIds = const [];
  int _lastBroadcastWindowStart = -1;
  int _lastBroadcastWindowEnd = -1;

  // Explicit "the user asked to pause" intent. A position tick from the
  // engine can arrive just as pause() is being processed; without this a
  // late crossfade-transition check could ignore the pause and start
  // transitioning into the next track anyway.
  bool _userPaused = false;

  // Subscriptions
  StreamSubscription<PlaybackEngineState>? _engineStateSubscription;
  StreamSubscription<void>? _engineCompletedSubscription;
  StreamSubscription<List<AudioOutputDevice>>? _outputDevicesSubscription;
  StreamSubscription<AudioOutputDevice?>? _activeOutputDeviceSubscription;
  StreamSubscription<bool>? _connectivitySubscription;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSubscription;
  StreamSubscription<void>? _becomingNoisySubscription;
  AudioSession? _audioSession;
  bool _wasPlayingBeforeInterruption = false;
  double? _volumeBeforeDuck;
  Timer? _rpcTimer;
  Timer? _mprisTimer;
  Timer? _volumeSaveDebounceTimer;
  bool? _androidLocksDesired;
  (bool, audio_service.AudioProcessingState, bool, bool, RepeatMode, double)?
  _lastBroadcastSignature;

  static const Duration _positionNotifyInterval = Duration(milliseconds: 200);
  final PlaybackPositionInterpolator _positionInterpolator =
      PlaybackPositionInterpolator();
  final ValueNotifier<Duration> _positionNotifier =
      ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> _bufferedPositionNotifier =
      ValueNotifier<Duration>(Duration.zero);
  Duration _lastNotifiedPosition = Duration.zero;
  int _lastPositionNotifyMs = 0;
  int _lastPositionUpdateMs = 0;
  int _lastEpisodeProgressSaveMs = 0;
  int _lastMediaPositionMs = -1;
  int _lastMediaUpdateMs = 0;
  Duration? _lastKnownDuration;
  bool _disposed = false;

  int _trackChangeToken = 0;
  int? _lastRecordedFinishToken;
  // Set while _prepareCurrentTrackOnStartup() is in-flight so that play()
  // can wait for it instead of racing to call loadCurrent() concurrently.
  Future<void>? _startupPrepareFuture;
  Duration? _pendingStartupSeekPosition;
  bool _isHandlingCompletion = false;
  bool _isTrackTransitioning = false;
  bool _engineDisposed = false;

  static const int _prefetchWindowSize = 5;
  int _prefetchGeneration = 0;
  final Map<String, PlaybackSource> _prefetchedSources = {};
  final Map<String, Future<PlaybackSource?>> _prefetchSourceTasks = {};

  // Handoff state: true when this device is the host (requesting) device in a handoff link
  bool _isHandoffHost = false;

  // Getters
  PlaybackState get state => _state;
  GenericSong? get currentTrack => _currentTrack;
  List<GenericSong> get queueTracks => _cachedUnmodifiableQueue;
  List<GenericSong> get originalQueueTracks =>
      _cachedUnmodifiableOriginalQueue;
  ValueListenable<Duration> get positionListenable => _positionNotifier;
  ValueListenable<Duration> get bufferedPositionListenable =>
      _bufferedPositionNotifier;
  int get currentIndex => _currentIndex;
  int get trackChangeToken => _trackChangeToken;
  bool get shuffleEnabled => _shuffleEnabled;
  RepeatMode get repeatMode => _repeatMode;
  bool get isPlaying => _state == PlaybackState.playing;
  bool get isLoading => _state == PlaybackState.loading;
  bool get isBuffering => _state == PlaybackState.loading;
  bool get isTrackTransitioning => _isTrackTransitioning;
  bool get gaplessPlaybackEnabled => _gaplessPlaybackEnabled;
  bool get crossfadeEnabled => _crossfadeEnabled;
  double get crossfadeDurationSeconds => _crossfadeDurationSeconds;
  bool get equalizerEnabled => _equalizerEnabled;
  List<double> get equalizerBands => List.unmodifiable(_equalizerBands);
  bool get loudnessNormalizationEnabled => _loudnessNormalizationEnabled;
  double get playbackSpeed => _playbackSpeed;
  bool get autoSkipDJVoice => _autoSkipDJVoice;
  bool get isCurrentTrackNarration => _currentTrack?.isNarration ?? false;
  bool get keepPositionBetweenRestarts => _keepPositionBetweenRestarts;

  double? get audioBitrate => _engineAudioBitrate;
  int? get audioSampleRate => _engineAudioSampleRate;
  AudioQuality get preferredAudioQuality => _preferredAudioQuality;
  ActiveTrackQualityInfo? get activeTrackQuality => _activeTrackQuality;

  void _updateActiveQualityForTrack(GenericSong track) {
    _activeTrackQuality = _trackQualityCache[track.id] ??
        AudioCacheManager.instance.getEntry(track.id)?.qualityInfo ??
        (AudioCacheManager.instance.getCachedPath(track.id) != null
            ? ActiveTrackQualityInfo.inferFromCachedPath(
                filePath: AudioCacheManager.instance.getCachedPath(track.id)!,
                trackId: track.id,
              )
            : null);
  }

  void setPreferredAudioQuality(AudioQuality quality) {
    if (_preferredAudioQuality == quality) return;
    _preferredAudioQuality = quality;
    notifyListeners();
  }

  void setKeepPositionBetweenRestarts(bool enabled) {
    if (_keepPositionBetweenRestarts == enabled) return;
    _keepPositionBetweenRestarts = enabled;
    if (!enabled) {
      _savedPositionMs = 0;
    }
    _saveQueue(queueChanged: false);
    notifyListeners();
  }

  bool get _playlistPlaybackEnabled =>
      _gaplessPlaybackEnabled || _crossfadeEnabled;
  Duration get position => _engine.state.position;
  Duration get bufferedPosition => _engine.state.bufferedPosition;
  Duration get throttledPosition => _lastNotifiedPosition;
  Duration get interpolatedPosition => _getInterpolatedPosition();
  Duration get duration {
    if (_isHandoffHost) {
      return _lastKnownDuration ?? _engine.state.duration;
    }
    if (_currentTrack != null && _currentTrack!.durationSecs > 0) {
      return Duration(seconds: _currentTrack!.durationSecs);
    }
    if (_lastKnownDuration != null && _lastKnownDuration! > Duration.zero) {
      return _lastKnownDuration!;
    }
    return _engine.state.duration;
  }
  double get volume => _engineVolume;
  double get userVolume => _savedVolume ?? _lastVolume;
  bool get isOnline => _isOnline;
  String? get errorMessage => _errorMessage;
  PlaybackContext? get playbackContext => _playbackContext;
  bool get isDJMode => _playbackContext?.type == PlaybackContextType.dj;

  MetadataManager? _metadataManager;

  void bindMetadataManager(MetadataManager metadataManager) {
    if (identical(_metadataManager, metadataManager)) return;
    _metadataManager = metadataManager;
  }

  void bindDJHandlers({
    Future<bool> Function()? refillHandler,
    void Function(GenericSong track)? onNarrationObserved,
  }) {
    _djRefillHandler = refillHandler;
    _onNarrationObserved = onNarrationObserved;
  }

  void setAutoSkipDJVoice(bool enabled) {
    if (_autoSkipDJVoice == enabled) return;
    _autoSkipDJVoice = enabled;
    notifyListeners();
  }

  Future<bool> _tryRefillDJQueue() async {
    final handler = _djRefillHandler;
    if (handler != null) {
      final handled = await handler();
      if (handled) return true;
    }
    return await _tryAppendDJSimilarTracks();
  }

  void _maybeTriggerProactiveDJRefill() {
    if (!isDJMode || _queue.isEmpty) return;
    final remaining = _queue.length - 1 - _currentIndex;
    if (remaining <= 7 && _djRefillHandler != null) {
      unawaited(_djRefillHandler!());
    }
  }

  Future<void> _syncNarrationEngineState(GenericSong track) async {
    final isNarration = track.isNarration;
    if (_lastAppliedEngineNarration != isNarration) {
      _lastAppliedEngineNarration = isNarration;
      await _engine.updateSettings(_buildEngineSettings());
    }
    final effectiveRate = isNarration ? 1.0 : _playbackSpeed;
    if ((_lastAppliedEngineRate - effectiveRate).abs() >= 0.001) {
      _lastAppliedEngineRate = effectiveRate;
      _positionInterpolator.setPlaybackSpeed(
        effectiveRate,
        isPlaying: isPlaying,
        isBuffering: isBuffering,
        maxDuration: duration,
      );
      await _engine.setPlaybackRate(effectiveRate);
    }
  }

  Future<void> skipDJSpeech() async {
    if (_queue.isEmpty) return;
    for (var i = _currentIndex + 1; i < _queue.length; i++) {
      if (!_queue[i].isNarration) {
        await skipToQueueItem(i);
        return;
      }
    }
    if (isDJMode) {
      final appended = await _tryRefillDJQueue();
      if (appended) {
        for (var i = _currentIndex + 1; i < _queue.length; i++) {
          if (!_queue[i].isNarration) {
            await skipToQueueItem(i);
            return;
          }
        }
      }
    }
    await skipNext();
  }

  Future<void> _advancePastFailedNarration(
    int failedIndex,
    int failedToken,
  ) async {
    if (_disposed ||
        failedToken != _trackChangeToken ||
        _currentIndex != failedIndex) {
      return;
    }
    if (failedIndex < _queue.length - 1) {
      await skipNext();
      return;
    }
    if (isDJMode) {
      final appended = await _tryRefillDJQueue();
      if (appended &&
          !_disposed &&
          failedToken == _trackChangeToken &&
          _currentIndex == failedIndex &&
          failedIndex < _queue.length - 1) {
        await skipNext();
      }
    }
  }

  Future<String> _writeTempNarrationFile(String base64Audio) async {
    final bytes = base64Decode(base64Audio);
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}wisp_dj_${DateTime.now().microsecondsSinceEpoch}.mp3',
    );
    await file.writeAsBytes(bytes, flush: true);
    _tempNarrationFiles.add(file.path);
    _cleanupTempNarrationFiles(removeAll: false);
    return file.path;
  }

  void _cleanupTempNarrationFiles({required bool removeAll}) {
    final keepCount = removeAll ? 0 : 3;
    while (_tempNarrationFiles.length > keepCount) {
      final path = _tempNarrationFiles.removeAt(0);
      try {
        final f = File(path);
        if (f.existsSync()) {
          f.deleteSync();
        }
      } catch (_) {}
    }
  }

  List<AudioOutputDevice> get outputDevices => _availableOutputDevices;
  AudioOutputDevice? get activeOutputDevice => _activeOutputDevice;

  /// Strips ephemeral DJ narration tracks and remaps [currentIndex] to the
  /// nearest non-narration track.
  ({List<GenericSong> queue, List<GenericSong> originalQueue, int index})
  _stripNarrationFromQueues({bool includeOriginal = true}) {
    final filteredQueue = <GenericSong>[];
    int mappedIndex = -1;
    for (var i = 0; i < _queue.length; i++) {
      final t = _queue[i];
      if (t.isNarration) continue;
      if (mappedIndex == -1 && i >= _currentIndex) {
        mappedIndex = filteredQueue.length;
      }
      filteredQueue.add(t);
    }
    if (filteredQueue.isEmpty) {
      mappedIndex = 0;
    } else if (mappedIndex < 0) {
      mappedIndex = filteredQueue.length - 1;
    }

    final filteredOriginal = includeOriginal
        ? _originalQueue.where((t) => !t.isNarration).toList(growable: false)
        : const <GenericSong>[];
    return (
      queue: filteredQueue,
      originalQueue: filteredOriginal,
      index: mappedIndex,
    );
  }

  /// Builds a clean queue snapshot with ephemeral DJ narration clips stripped
  /// and [currentIndex] remapped to the nearest non-narration track.
  ConnectPlaybackSnapshot buildConnectSnapshot({
    bool includeOriginalQueue = true,
    bool includeResolvedYoutubeIds = true,
  }) {
    final stripped = _stripNarrationFromQueues(
      includeOriginal: includeOriginalQueue,
    );

    return ConnectPlaybackSnapshot(
      queue: stripped.queue,
      originalQueue: stripped.originalQueue,
      currentIndex: stripped.index,
      positionMs: isCurrentTrackNarration ? 0 : position.inMilliseconds,
      durationMs: isCurrentTrackNarration ? 0 : duration.inMilliseconds,
      isPlaying: isPlaying,
      shuffleEnabled: _shuffleEnabled,
      repeatMode: _repeatMode.toString(),
      playbackContext: _playbackContext,
      volume: _engineVolume,
      playbackSpeed: _playbackSpeed,
      resolvedYoutubeIds: includeResolvedYoutubeIds
          ? getResolvedYoutubeIdsForTracks(stripped.queue)
          : const <String, String>{},
    );
  }

  Map<String, String> getResolvedYoutubeIdsForTracks(List<GenericSong> tracks) {
    final ids = <String, String>{};
    for (final track in tracks) {
      final resolved = YouTubeCartridge.getCachedVideoId(
        track.id,
        title: track.title,
        artists: track.artists.map((a) => a.name),
      );
      if (resolved != null && resolved.isNotEmpty) {
        ids[track.id] = resolved;
      }
    }

    return ids;
  }

  Future<void> applyConnectSnapshot(
    ConnectPlaybackSnapshot snapshot, {
    bool autoPlay = true,
    bool preserveVolume = false,
  }) async {
    logger.d(
      '[Handoff] WispAudioHandler.applyConnectSnapshot: incoming snapshot queue=${snapshot.queue.length} index=${snapshot.currentIndex} playing=${snapshot.isPlaying}',
    );
    await YouTubeCartridge.mergeVideoIdCache(snapshot.resolvedYoutubeIds);

    await setQueue(
      snapshot.queue,
      startIndex: snapshot.currentIndex < 0 ? 0 : snapshot.currentIndex,
      play: autoPlay,
      playbackContext: snapshot.playbackContext,
      shuffleEnabled: snapshot.shuffleEnabled,
      originalQueue: snapshot.originalQueue,
    );

    await setRepeatMode(_repeatModeFromString(snapshot.repeatMode));

    if (!preserveVolume && snapshot.volume != null) {
      await setVolume(snapshot.volume!.clamp(0.0, 1.0));
    }

    if (snapshot.playbackSpeed != null) {
      await setPlaybackSpeed(snapshot.playbackSpeed!);
    }

    final targetPosition = Duration(milliseconds: snapshot.positionMs);
    if (targetPosition > Duration.zero) {
      await seek(targetPosition);
    }

    if (!snapshot.isPlaying) {
      await pause();
    } else if (autoPlay) {
      await play();
    }
    logger.d(
      '[Handoff] WispAudioHandler.applyConnectSnapshot: applied snapshot currentIndex=$_currentIndex isPlaying=$isPlaying positionMs=${position.inMilliseconds}',
    );
  }

  /// Applies remote snapshot metadata without reloading audio sources.
  ///
  static bool isSameSongDisplay(GenericSong? a, GenericSong? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.id != b.id ||
        a.title != b.title ||
        a.thumbnailUrl != b.thumbnailUrl ||
        a.durationSecs != b.durationSecs ||
        a.album?.title != b.album?.title ||
        a.artists.length != b.artists.length) {
      return false;
    }
    for (var i = 0; i < a.artists.length; i++) {
      if (a.artists[i].name != b.artists[i].name) return false;
    }
    return true;
  }

  /// Applies a passive playback snapshot without triggering local audio loading.
  /// Used by host/controller devices in linked modes so UI stays in sync
  /// without triggering stream URL fetching on every snapshot refresh.
  void applyPassiveConnectSnapshot(ConnectPlaybackSnapshot snapshot) {
    logger.d(
      '[Handoff] WispAudioHandler.applyPassiveConnectSnapshot: incoming passive snapshot queue=${snapshot.queue.length} index=${snapshot.currentIndex} playing=${snapshot.isPlaying}',
    );
    bool sameQueueDisplay(List<GenericSong> a, List<GenericSong> b) {
      if (identical(a, b)) return true;
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!isSameSongDisplay(a[i], b[i])) return false;
      }
      return true;
    }

    var changed = false;

    if (!sameQueueDisplay(_queue, snapshot.queue)) {
      _queue = List<GenericSong>.from(snapshot.queue);
      changed = true;
    }

    if (!sameQueueDisplay(_originalQueue, snapshot.originalQueue)) {
      _originalQueue = List<GenericSong>.from(snapshot.originalQueue);
      changed = true;
    }

    if (changed) {
      _refreshCachedQueues();
    }

    final nextIndex = _queue.isEmpty
        ? -1
        : snapshot.currentIndex.clamp(0, _queue.length - 1);
    if (_currentIndex != nextIndex) {
      _currentIndex = nextIndex;
      changed = true;
    }

    final nextTrack = (_currentIndex >= 0 && _currentIndex < _queue.length)
        ? _queue[_currentIndex]
        : null;
    if (!isSameSongDisplay(_currentTrack, nextTrack)) {
      _currentTrack = nextTrack;
      changed = true;
    }

    if (_shuffleEnabled != snapshot.shuffleEnabled) {
      _shuffleEnabled = snapshot.shuffleEnabled;
      changed = true;
    }

    final serviceRepeatMode = _repeatModeFromString(snapshot.repeatMode);
    final repeatMode = switch (serviceRepeatMode) {
      audio_service.AudioServiceRepeatMode.one => RepeatMode.one,
      audio_service.AudioServiceRepeatMode.all => RepeatMode.all,
      audio_service.AudioServiceRepeatMode.none => RepeatMode.off,
      _ => RepeatMode.off,
    };
    if (_repeatMode != repeatMode) {
      _repeatMode = repeatMode;
      changed = true;
    }

    if (_playbackContext?.type != snapshot.playbackContext?.type ||
        _playbackContext?.name != snapshot.playbackContext?.name ||
        _playbackContext?.id != snapshot.playbackContext?.id ||
        _playbackContext?.source != snapshot.playbackContext?.source) {
      _playbackContext = snapshot.playbackContext;
      changed = true;
    }

    final nextDuration = snapshot.durationMs != null && snapshot.durationMs! > 0
        ? Duration(milliseconds: snapshot.durationMs!)
        : null;
    if (_lastKnownDuration != nextDuration) {
      _lastKnownDuration = nextDuration;
      changed = true;
    }

    _forcePositionUpdate(Duration(milliseconds: snapshot.positionMs));
    if (changed) {
      _broadcastQueue();
      _broadcastPlaybackState();
      _updateMediaItem();
      notifyListeners();
      logger.d(
        '[Handoff] WispAudioHandler.applyPassiveConnectSnapshot: applied passive snapshot updated currentIndex=$_currentIndex isPlaying=$isPlaying',
      );
    }
  }

  /// Applies a delta (partial state update) to reduce unnecessary reloads.
  /// Only updates fields that are present in the delta.
  Future<void> applyDelta(ConnectStateDelta delta) async {
    bool changed = false;

    if (delta.positionMs != null) {
      final targetPosition = Duration(milliseconds: delta.positionMs!);
      await seek(targetPosition);
      changed = true;
    }

    if (delta.currentIndex != null) {
      if (delta.currentIndex != _currentIndex &&
          delta.currentIndex! >= 0 &&
          delta.currentIndex! < _queue.length) {
        await skipToQueueItem(delta.currentIndex!);
        changed = true;
      }
    }

    if (delta.isPlaying != null) {
      if (delta.isPlaying!) {
        if (!isPlaying) {
          await play();
          changed = true;
        }
      } else {
        if (isPlaying) {
          await pause();
          changed = true;
        }
      }
    }

    if (delta.shuffleEnabled != null) {
      if (delta.shuffleEnabled != _shuffleEnabled) {
        setShuffleEnabled(delta.shuffleEnabled!);
        changed = true;
      }
    }

    if (delta.repeatMode != null) {
      final mode = _repeatModeFromString(delta.repeatMode!);

      final internalMode = RepeatMode.fromJson(delta.repeatMode!);

      if (internalMode != _repeatMode) {
        await setRepeatMode(mode);
        changed = true;
      }
    }

    if (delta.queue != null) {
      await setQueue(
        delta.queue!,
        startIndex:
            delta.currentIndex ??
            _currentIndex.clamp(0, delta.queue!.length - 1),
        play: delta.isPlaying ?? isPlaying,
      );
      changed = true;
    }

    if (delta.volume != null) {
      await setVolume(delta.volume!.clamp(0.0, 1.0));
      changed = true;
    }

    if (delta.playbackSpeed != null) {
      await setPlaybackSpeed(delta.playbackSpeed!);
      changed = true;
    }

    if (delta.durationMs != null) {
      final nextDuration = delta.durationMs! > 0
          ? Duration(milliseconds: delta.durationMs!)
          : null;
      if (_lastKnownDuration != nextDuration) {
        _lastKnownDuration = nextDuration;
        changed = true;
      }
    }

    if (changed) {
      // Sub-calls above (seek, skipToQueueItem, play, pause, setShuffleEnabled,
      // setRepeatMode, setQueue, setVolume) already broadcast/notify for their
      // own mutations; only emit directly when duration changed directly.
      if (delta.durationMs != null && delta.queue == null) {
        _updateMediaItem();
        notifyListeners();
      }
    }
  }

  bool isTrackCached(String trackId) =>
      AudioCacheManager.instance.isTrackCached(trackId);

  WispAudioHandler({WispPlaybackEngine? engine})
    : _engine = engine ?? MediaKitPlaybackEngine() {
    _init();
  }

  Future<void> _init() async {
    await _configureAudioSession();
    _keepPositionBetweenRestarts =
        await PreferencesProvider.isKeepPositionBetweenRestartsEnabled();
    await _loadQueue();
    await AudioMappingStore.instance.initialize();
    await AudioSourceManager.instance.initialize();
    await YouTubeCartridge.loadVideoIdCache();
    _gaplessPlaybackEnabled =
        await PreferencesProvider.isGaplessPlaybackEnabled();
    _crossfadeEnabled = await PreferencesProvider.isCrossfadeEnabled();
    _crossfadeDurationSeconds =
        await PreferencesProvider.isCrossfadeDurationSeconds();
    _equalizerEnabled = await PreferencesProvider.isEqualizerEnabledStatic();
    _equalizerBands = normalizeEqualizerBands(
      await PreferencesProvider.getEqualizerBandsStatic(),
    );
    _loudnessNormalizationEnabled =
        await PreferencesProvider.isLoudnessNormalizationEnabledStatic();
    _playbackSpeed = await PreferencesProvider.getPlaybackSpeedStatic();
    _lastAppliedEngineRate = _playbackSpeed;
    _autoSkipDJVoice =
        await PreferencesProvider.isAutoSkipDJVoiceEnabledStatic();
    _preferredAudioQuality =
        await PreferencesProvider.getPreferredAudioQualityStatic();
    await _engine.updateSettings(_buildEngineSettings());
    if (_playbackSpeed != 1.0) {
      await _engine.setPlaybackRate(_playbackSpeed);
    }
    _attachEngineListeners();

    await ConnectivityService.instance.initialize();
    _connectivitySubscription =
        ConnectivityService.instance.onConnectivityChanged.listen((online) {
      final wasOffline = !_isOnline;
      _isOnline = online;
      if (online && wasOffline) {
        _lastFailedPreloadTrackId = null;
        _lastPreloadFailureMs = 0;
        _lastPreloadFailedOffline = false;
      }
      notifyListeners();
    });
    _isOnline = await ConnectivityService.instance.checkOnline();
    AudioCacheManager.instance.addListener(_handleCacheSettingsChanged);

    if (_savedVolume != null) {
      final initialVolume = _savedVolume!.clamp(0.0, 1.0);
      await _engine.setVolume(initialVolume);
      if (initialVolume > 0) {
        _lastVolume = initialVolume;
      }
    }

    _startupPrepareFuture = _prepareCurrentTrackOnStartup();
    try {
      await _startupPrepareFuture;
    } finally {
      _startupPrepareFuture = null;
    }
  }

  static const MethodChannel _systemUiChannel = MethodChannel(
    'dev.wizeshi.wisp/system_ui',
  );

  void Function(double volume01)? _onAndroidSetRemoteVolume;
  void Function(audio_service.AndroidVolumeDirection direction)?
  _onAndroidAdjustRemoteVolume;
  bool _remoteAndroidPlaybackActive = false;

  void bindRemoteVolumeHandlers({
    void Function(double volume01)? onSet,
    void Function(audio_service.AndroidVolumeDirection direction)? onAdjust,
  }) {
    _onAndroidSetRemoteVolume = onSet;
    _onAndroidAdjustRemoteVolume = onAdjust;
  }

  void syncRemoteAndroidPlaybackInfo({
    required bool active,
    double volume01 = 0.5,
  }) {
    if (!Platform.isAndroid) return;
    try {
      if (active) {
        _remoteAndroidPlaybackActive = true;
        final clamped = volume01.clamp(0.0, 1.0);
        androidPlaybackInfo.add(
          audio_service.RemoteAndroidPlaybackInfo(
            volumeControlType: audio_service.AndroidVolumeControlType.absolute,
            maxVolume: 20,
            volume: (clamped * 20).round(),
          ),
        );
      } else if (_remoteAndroidPlaybackActive) {
        _remoteAndroidPlaybackActive = false;
        androidPlaybackInfo.add(audio_service.LocalAndroidPlaybackInfo());
      }
    } catch (e) {
      logger.d('[Audio/RemoteVolume] syncRemoteAndroidPlaybackInfo failed: $e');
    }
  }

  @override
  Future<void> androidSetRemoteVolume(int volumeIndex) async {
    final normalized = (volumeIndex / 20.0).clamp(0.0, 1.0).toDouble();
    _onAndroidSetRemoteVolume?.call(normalized);
  }

  @override
  Future<void> androidAdjustRemoteVolume(
    audio_service.AndroidVolumeDirection direction,
  ) async {
    _onAndroidAdjustRemoteVolume?.call(direction);
  }

  Future<void> _reassertIosPlaybackSession({
    bool refreshNowPlaying = false,
  }) async {
    if (!Platform.isIOS) return;
    try {
      await _systemUiChannel.invokeMethod<bool>('assertPlaybackAudioSession');
      if (kDebugMode) {
        final info = await _systemUiChannel.invokeMapMethod<String, dynamic>(
          'getAudioSessionDebugInfo',
        );
        logger.d('[Audio/iOS] AudioSession state: $info');
      }
    } catch (e) {
      logger.d('[Audio/iOS] assertPlaybackAudioSession failed: $e');
    }
    if (refreshNowPlaying) {
      _updateMediaItem();
      _broadcastPlaybackState();
    }
  }

  Future<void> _configureAudioSession() async {
    final session = await AudioSession.instance;
    _audioSession = session;
    await session.configure(
      AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.none,
        avAudioSessionMode: AVAudioSessionMode.defaultMode,
        avAudioSessionRouteSharingPolicy:
            AVAudioSessionRouteSharingPolicy.longFormAudio,
        avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
        androidAudioAttributes: const AndroidAudioAttributes(
          contentType: AndroidAudioContentType.music,
          flags: AndroidAudioFlags.none,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
        androidWillPauseWhenDucked: false,
      ),
    );
    await _reassertIosPlaybackSession();

    await _interruptionSubscription?.cancel();
    _interruptionSubscription = session.interruptionEventStream.listen((event) {
      if (_disposed) return;
      if (event.begin) {
        switch (event.type) {
          case AudioInterruptionType.duck:
            if (_volumeBeforeDuck == null && _engineIsPlaying) {
              _volumeBeforeDuck = _engineVolume;
              unawaited(_engine.setVolume((_engineVolume * 0.3).clamp(0.0, 1.0)));
            }
            break;
          case AudioInterruptionType.pause:
          case AudioInterruptionType.unknown:
            _wasPlayingBeforeInterruption = _engineIsPlaying && !_userPaused;
            if (_wasPlayingBeforeInterruption) {
              unawaited(_engine.pause());
            }
            break;
        }
      } else {
        final restoredVolume = _volumeBeforeDuck;
        _volumeBeforeDuck = null;
        if (restoredVolume != null) {
          unawaited(_engine.setVolume(restoredVolume));
        }
        final shouldResume = _wasPlayingBeforeInterruption;
        _wasPlayingBeforeInterruption = false;
        switch (event.type) {
          case AudioInterruptionType.pause:
          case AudioInterruptionType.unknown:
            if (shouldResume && !_userPaused) {
              unawaited(play());
            }
            break;
          case AudioInterruptionType.duck:
            break;
        }
      }
    });

    await _becomingNoisySubscription?.cancel();
    _becomingNoisySubscription = session.becomingNoisyEventStream.listen((_) {
      if (_disposed) return;
      if (_engineIsPlaying) {
        unawaited(pause());
      }
    });
  }

  PlaybackEngineSettings _buildEngineSettings() {
    final isNarration = isCurrentTrackNarration;
    return PlaybackEngineSettings(
      gaplessEnabled: _gaplessPlaybackEnabled,
      crossfadeEnabled: isNarration ? false : _crossfadeEnabled,
      crossfadeDuration: Duration(
        milliseconds: (_crossfadeDurationSeconds * 1000).round(),
      ),
      equalizerEnabled: isNarration ? false : _equalizerEnabled,
      equalizerBands: _equalizerBands,
      loudnessNormalizationEnabled: _loudnessNormalizationEnabled,
    );
  }

  @visibleForTesting
  PlaybackEngineSettings buildEngineSettingsForTesting() =>
      _buildEngineSettings();

  @visibleForTesting
  Future<void> syncNarrationEngineStateForTesting(GenericSong track) =>
      _syncNarrationEngineState(track);

  @visibleForTesting
  void handleEngineStateForTesting(PlaybackEngineState engineState) =>
      _handleEngineState(engineState);

  // ENGINE WIRING
  //
  // Everything below this point is the only place this handler looks at the
  // engine's stream of state. There is no volume ramp, no second player, and
  // no fade timer here — those live inside whichever WispPlaybackEngine is
  // injected. This handler just reacts to state (for UI/session/RPC) and
  // decides, based on queue position, when to call preloadNext() and
  // transitionToPreloaded().
  void _attachEngineListeners() {
    _engineStateSubscription?.cancel();
    _engineCompletedSubscription?.cancel();
    _outputDevicesSubscription?.cancel();
    _activeOutputDeviceSubscription?.cancel();

    _engineStateSubscription = _engine.states.listen(
      _handleEngineState,
      onError: (Object e, StackTrace st) {
        logger.e('[Audio/Engine] state stream error', error: e, stackTrace: st);
      },
    );

    // The engine only emits this when the active source finishes on its
    // own. If a crossfade already moved us onto the next source ahead of
    // time, this simply won't fire for the track that got faded out.
    _engineCompletedSubscription = _engine.completed.listen((_) {
      _onCompleted();
    });

    _outputDevicesSubscription = _engine.outputDevices.listen((devices) {
      _availableOutputDevices = devices;
      notifyListeners();
    });

    _activeOutputDeviceSubscription = _engine.activeOutputDevice.listen((
      device,
    ) {
      _activeOutputDevice = device;
      notifyListeners();
    });
  }

  void _handleEngineState(PlaybackEngineState engineState) {
    _engineVolume = engineState.volume;
    _engineIsTransitioning = engineState.isTransitioning;
    _engineIsBuffering = engineState.isBuffering;
    _engineIsPlaying = engineState.isPlaying;

    _engineAudioBitrate = engineState.audioBitrate; 
    _engineAudioSampleRate = engineState.audioSampleRate;

    if (engineState.duration > Duration.zero) {
      final hadZeroDuration =
          (_lastKnownDuration ?? Duration.zero) <= Duration.zero;
      final hasPredeterminedDuration =
          _currentTrack != null && _currentTrack!.durationSecs > 0;
      final effectiveDuration = hasPredeterminedDuration
          ? Duration(seconds: _currentTrack!.durationSecs)
          : engineState.duration;
      final durationChanged = _lastKnownDuration != effectiveDuration;
      _lastKnownDuration = effectiveDuration;
      if (_currentTrack != null && _currentTrack!.durationSecs == 0) {
        final updatedTrack = _currentTrack!.copyWith(
          durationSecs: engineState.duration.inSeconds,
        );
        _currentTrack = updatedTrack;
        if (_currentIndex >= 0 && _currentIndex < _queue.length) {
          _queue[_currentIndex] = updatedTrack;
          _refreshCachedQueues();
        }
        _updateMediaItem();
      } else if (durationChanged &&
          (mediaItem.value?.duration == null ||
              mediaItem.value?.duration == Duration.zero)) {
        _updateMediaItem();
      }
      if (hadZeroDuration && durationChanged && _currentTrack != null) {
        unawaited(_updateDiscordPresence(force: true));
      }
    }

    if (engineState.error != null &&
        !identical(engineState.error, _lastEngineError)) {
      _lastEngineError = engineState.error;
      logger.e('[Audio/Engine] ${engineState.error}');
      _errorMessage = engineState.error!.message;
      _setState(PlaybackState.error);
      _setTrackTransitioning(false);
      if (_currentTrack?.isNarration == true) {
        final failedIndex = _currentIndex;
        final failedToken = _trackChangeToken;
        logger.w(
          '[Audio/Player] Narration clip failed to play; auto-advancing past speech',
        );
        unawaited(_advancePastFailedNarration(failedIndex, failedToken));
      }
    }

    _handlePositionUpdate(engineState.position);

    // Don't let a mid-transition buffering/playing blip flip our
    // higher-level state — _transitionToNext()/_loadTrackAtIndex() already
    // own state transitions while a transition/load is in flight.
    if (!_engineIsTransitioning &&
        !_isTrackTransitioning &&
        _currentTrack != null) {
      if (_engineIsBuffering) {
        if (!_userPaused) {
          _setState(PlaybackState.loading);
        }
      } else if (_engineIsPlaying) {
        _setState(PlaybackState.playing);
      } else if (_state == PlaybackState.playing ||
          _state == PlaybackState.loading) {
        _setState(PlaybackState.paused);
      }
    }

    _maybeBroadcastPlaybackStateFromEngine();

    if (!_engineIsTransitioning) {
      final effectiveTrackDuration = duration > Duration.zero ? duration : engineState.duration;
      _maybeSchedulePreload(engineState.position, effectiveTrackDuration);
      if (_crossfadeEnabled) {
        _maybeStartCrossfadeTransition(
          engineState.position,
          effectiveTrackDuration,
        );
      }
    }
  }

  void _handlePositionUpdate(Duration position) {
    final updated = _positionInterpolator.onEnginePosition(
      position,
      isPlaying: isPlaying,
      isBuffering: isBuffering,
      maxDuration: duration,
    );
    if (!updated) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _updateMediaSessionPosition(position, nowMs);
    if (nowMs - _lastPositionNotifyMs <
        _positionNotifyInterval.inMilliseconds) {
      return;
    }
    final previousPos = _lastNotifiedPosition;
    _lastNotifiedPosition = position;
    _lastPositionNotifyMs = nowMs;
    _lastPositionUpdateMs = nowMs;
    if (_keepPositionBetweenRestarts && nowMs - _lastSessionSaveMs > 10000) {
      _lastSessionSaveMs = nowMs;
      _saveQueue(queueChanged: false);
    }
    final activeTrack = _currentTrack;
    if (activeTrack != null &&
        activeTrack.isEpisode &&
        isPlaying &&
        nowMs - _lastEpisodeProgressSaveMs >= 1000) {
      _lastEpisodeProgressSaveMs = nowMs;
      final trackDurMs = duration.inMilliseconds > 0
          ? duration.inMilliseconds
          : activeTrack.durationSecs * 1000;
      EpisodeProgressStore.instance.recordProgress(
        activeTrack.id,
        position.inMilliseconds,
        trackDurMs,
      );
    }
    if (!_disposed) {
      _positionNotifier.value = position;
      _bufferedPositionNotifier.value = _engine.state.bufferedPosition;
    }
    if (previousPos <= Duration.zero && position > Duration.zero) {
      notifyListeners();
    }
  }

  void _forcePositionUpdate(Duration position) {
    _positionInterpolator.forcePosition(
      position,
      isPlaying: isPlaying,
      isBuffering: isBuffering,
    );
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _updateMediaSessionPosition(position, nowMs, force: true);
    _lastNotifiedPosition = position;
    _lastPositionNotifyMs = nowMs;
    _lastPositionUpdateMs = nowMs;
    if (!_disposed) {
      _positionNotifier.value = position;
      _bufferedPositionNotifier.value = _engine.state.bufferedPosition;
    }
    notifyListeners();
  }

  void _updateMediaSessionPosition(
    Duration position,
    int nowMs, {
    bool force = false,
  }) {
    if (_currentTrack == null) return;
    if (!force && nowMs - _lastMediaUpdateMs < 1000) return;
    final posMs = position.inMilliseconds;
    if (!force && posMs == _lastMediaPositionMs) return;
    _lastMediaPositionMs = posMs;
    _lastMediaUpdateMs = nowMs;

    try {
      playbackState.add(
        playbackState.value.copyWith(
          playing: isPlaying,
          processingState: _mapProcessingState(),
          updatePosition: position,
        ),
      );
    } catch (_) {}
  }

  Duration _getInterpolatedPosition() {
    return _positionInterpolator.current(
      isPlaying: isPlaying,
      isBuffering: isBuffering,
      maxDuration: duration,
    );
  }

  // Slow reconnect check (30s) when playing in case the Discord gateway
  // needs a reconnect after a transient drop; active presence stays event-driven.
  void _ensureRpcTimer() {
    if (!isPlaying || _currentTrack == null || _rpcTimer != null) return;
    _rpcTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_currentTrack == null) {
        _clearDiscordPresence();
        return;
      }
      if (!isPlaying || DiscordService.instance.isConnected) return;
      unawaited(_reconnectAndRefreshDiscordPresence());
    });
  }

  Future<void> _reconnectAndRefreshDiscordPresence() async {
    final connected = await DiscordService.instance.ensureConnected();
    if (connected && isPlaying && _currentTrack != null && !_disposed) {
      await _updateDiscordPresence(force: true);
    }
  }

  void _handleMprisTick() {
    if (_currentTrack == null) return;
    if (!isPlaying) return;
    _updateMediaSessionPosition(
      position,
      DateTime.now().millisecondsSinceEpoch,
      force: false,
    );
  }

  void _ensureMprisTimer() {
    if (!Platform.isLinux) return;
    if (!isPlaying || _currentTrack == null || _mprisTimer != null) return;
    _mprisTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_currentTrack == null) return;
      _handleMprisTick();
    });
  }

  void _stopMprisTimer() {
    _mprisTimer?.cancel();
    _mprisTimer = null;
  }

  void _stopRpcTimer() {
    _rpcTimer?.cancel();
    _rpcTimer = null;
  }

  void _setState(PlaybackState newState) {
    if (_state != newState) {
      _state = newState;
      _positionInterpolator.setPlayingState(
        isPlaying: isPlaying,
        isBuffering: isBuffering,
        maxDuration: duration,
      );
      notifyListeners();
      _broadcastPlaybackState();
      if (_currentTrack == null || newState == PlaybackState.idle) {
        _clearDiscordPresence();
        _stopMprisTimer();
      } else {
        if (isPlaying) {
          _ensureRpcTimer();
          _ensureMprisTimer();
        } else {
          _stopRpcTimer();
          _stopMprisTimer();
        }
        _updateDiscordPresence(force: true);
      }
    }
  }

  void _setTrackTransitioning(bool value) {
    if (_isTrackTransitioning == value) return;
    _isTrackTransitioning = value;
    notifyListeners();
  }

  // PRELOAD + TRANSITION SCHEDULING
  //
  // This is the "queue owner" half of the crossfade contract: decide what
  // the next track is and when it's time to switch to it. The engine does
  // the actual mixing once transitionToPreloaded() is called.
  int? _nextQueueIndex() {
    if (_queue.isEmpty || _currentIndex < 0) {
      return null;
    }

    if (!isDJMode && _repeatMode == RepeatMode.one) {
      return _currentIndex;
    }

    final nextIndex = _currentIndex + 1;
    if (nextIndex < _queue.length) {
      return nextIndex;
    }

    if (!isDJMode && _repeatMode == RepeatMode.all) {
      return 0;
    }

    return null;
  }

  int? _queueIndexAfter(int index, int offset) {
    if (_queue.isEmpty || index < 0 || index >= _queue.length) {
      return null;
    }

    final nextIndex = index + offset;
    if (nextIndex < _queue.length) {
      return nextIndex;
    }

    if (isDJMode || _repeatMode != RepeatMode.all) {
      return null;
    }

    return nextIndex % _queue.length;
  }

  void _clearPreloadBookkeeping() {
    _preloadGeneration++;
    _preloadedNextIndex = null;
    _preloadedNextTrack = null;
  }

  bool _isPreloadReady(int nextIndex, GenericSong nextTrack) {
    return _preloadedNextIndex == nextIndex &&
        _preloadedNextTrack?.id == nextTrack.id &&
        _engine.state.preloadedSource != null;
  }

  Future<bool> _waitForPreloadReady(
    int nextIndex,
    GenericSong nextTrack, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (_isPreloadReady(nextIndex, nextTrack)) return true;
    final pending = _preloadFuture;
    if (pending != null) {
      try {
        await pending.timeout(timeout);
      } catch (_) {}
    }
    return _isPreloadReady(nextIndex, nextTrack);
  }

  void _maybeSchedulePreload(
    Duration position,
    Duration trackDuration,
  ) {
    if (!_playlistPlaybackEnabled ||
        !_engineIsPlaying ||
        _userPaused ||
        _currentTrack == null ||
        _repeatMode == RepeatMode.one) {
      return;
    }
    if (trackDuration <= Duration.zero) return;

    final crossfadeWindow = Duration(
      milliseconds: (_crossfadeDurationSeconds * 1000 * _playbackSpeed).round(),
    );
    final crossfadePlus15 = crossfadeWindow + const Duration(seconds: 15);
    final preloadLead = crossfadePlus15 > const Duration(seconds: 25)
        ? crossfadePlus15
        : const Duration(seconds: 25);
    final remaining = trackDuration - position;
    final isShortTrack = trackDuration < const Duration(seconds: 30);
    if (!isShortTrack && remaining > preloadLead) return;

    if (isDJMode && _currentIndex >= _queue.length - 1) {
      unawaited(_tryRefillDJQueue());
    } else {
      _maybeTriggerProactiveDJRefill();
    }

    final nextIndex = _nextQueueIndex();
    if (nextIndex == null) return;
    final nextTrack = _queue[nextIndex];
    if (_currentTrack!.isNarration || nextTrack.isNarration) return;

    if (_isPreloadReady(nextIndex, nextTrack)) return;
    if (_preloadFuture != null) return;
    if (_lastFailedPreloadTrackId == nextTrack.id &&
        DateTime.now().millisecondsSinceEpoch - _lastPreloadFailureMs <
            _currentPreloadRetryCooldown.inMilliseconds) {
      return;
    }

    unawaited(_scheduleNextTrackPreload());
  }

  Future<void> _scheduleNextTrackPreload() {
    if (!_playlistPlaybackEnabled ||
        _queue.isEmpty ||
        _currentIndex < 0 ||
        _repeatMode == RepeatMode.one) {
      return Future<void>.value();
    }
    final existing = _preloadFuture;
    if (existing != null) return existing;

    final nextIndex = _nextQueueIndex();
    if (nextIndex == null) {
      _clearPreloadBookkeeping();
      unawaited(_engine.clearPreload());
      return Future<void>.value();
    }

    final generation = ++_preloadGeneration;
    final trackChangeToken = _trackChangeToken;
    final nextTrack = _queue[nextIndex];

    if (_lastFailedPreloadTrackId == nextTrack.id &&
        DateTime.now().millisecondsSinceEpoch - _lastPreloadFailureMs <
            _currentPreloadRetryCooldown.inMilliseconds) {
      return Future<void>.value();
    }

    _preloadedNextIndex = nextIndex;
    _preloadedNextTrack = nextTrack;

    late final Future<void> run;
    run = () async {
      try {
        final source = await _getPlaybackSourceWithRetry(nextTrack);
        if (source == null) {
          throw Exception('Could not get audio source for ${nextTrack.title}');
        }

        // Validate before handing anything to the engine — a track change or
        // queue mutation may have made this preload stale while we awaited
        // network I/O above.
        final stillValid =
            generation == _preloadGeneration &&
            trackChangeToken == _trackChangeToken &&
            _preloadedNextIndex == nextIndex &&
            _preloadedNextTrack?.id == nextTrack.id;
        if (!stillValid) return;

        await _engine.preloadNext(source);
        _lastFailedPreloadTrackId = null;
        _lastPreloadFailedOffline = false;
      } catch (e) {
        logger.w('[Audio/Player] Preload failed', error: e);
        _clearPreloadBookkeeping();
        _lastFailedPreloadTrackId = nextTrack.id;
        _lastPreloadFailureMs = DateTime.now().millisecondsSinceEpoch;
        _lastPreloadFailedOffline = e is OfflineTrackNotCachedException;
        unawaited(_engine.clearPreload());
      } finally {
        if (identical(_preloadFuture, run)) {
          _preloadFuture = null;
        }
      }
    }();
    _preloadFuture = run;
    return run;
  }

  void _maybeStartCrossfadeTransition(
    Duration position,
    Duration trackDuration,
  ) {
    if (_isCrossfadePending || _isTrackTransitioning || _engineIsTransitioning) {
      return;
    }
    if (!_crossfadeEnabled || _currentTrack == null || _userPaused) return;
    if (_repeatMode == RepeatMode.one) return;
    if (trackDuration <= Duration.zero) return;

    final crossfadeWindow = Duration(
      milliseconds: (_crossfadeDurationSeconds * 1000 * _playbackSpeed).round(),
    );
    if (trackDuration <= crossfadeWindow) return;

    const startLead = Duration(milliseconds: 600);
    final remaining = trackDuration - position;
    if (remaining > crossfadeWindow + startLead) return;

    final nextIndex = _nextQueueIndex();
    if (nextIndex == null) return;
    final nextTrack = _queue[nextIndex];
    if (_currentTrack!.isNarration || nextTrack.isNarration) return;

    _isCrossfadePending = true;
    unawaited(
      () async {
        try {
          if (!_isPreloadReady(nextIndex, nextTrack)) {
            _preloadedNextIndex = nextIndex;
            _preloadedNextTrack = nextTrack;
            await _scheduleNextTrackPreload();
            if (!await _waitForPreloadReady(nextIndex, nextTrack)) return;
          }

          if (_engineIsTransitioning || _userPaused) return;
          _markTrackFinished(_currentTrack, _trackChangeToken);
          await _transitionToNext();
        } finally {
          _isCrossfadePending = false;
        }
      }(),
    );
  }

  /// Asks the engine to swap onto whatever it already has preloaded. All
  /// fading (or the lack of it, for gapless) happens inside the engine.
  ///
  /// The next track is *already preloaded* by the time this is called (both
  /// callers verify that via `_isPreloadReady`), so as far as the UI/session
  /// is concerned the swap is effectively immediate — the engine is fading
  /// into it right now. We update our bookkeeping synchronously up front
  /// instead of waiting on `_engine.transitionToPreloaded()` to resolve:
  /// that future's completion is tied to the engine's own fade/output
  /// lifecycle and isn't a reliable signal for "the new track is now
  /// current" — gating the UI update on it is what caused the old bug
  /// where the player bar would flicker toward the next track, revert to
  /// the outgoing one, and only actually switch once the outgoing track's
  /// full duration had elapsed.
  ///
  /// Because nothing here is a real load (the source is already buffered),
  /// we deliberately do NOT flip `_isTrackTransitioning` — that flag exists
  /// for genuine hard loads in `_loadTrackAtIndex()` where the UI should
  /// show a spinner while waiting on network/buffering. A crossfade/gapless
  /// swap has nothing to spin for.
  Future<void> _transitionToNext({int? token}) async {
    final nextIndex = _preloadedNextIndex;
    final nextTrack = _preloadedNextTrack;
    if (nextIndex == null || nextTrack == null) return;

    final requestToken = token ?? ++_trackChangeToken;

    // Clear + commit bookkeeping immediately (and before any `await`) so a
    // second, concurrently-triggered call to this method sees
    // `_preloadedNextIndex == null` and bails out at the guard above,
    // rather than racing on the engine call below.
    _preloadedNextIndex = null;
    _preloadedNextTrack = null;
    _currentIndex = nextIndex;
    _currentTrack = nextTrack;
    if (nextTrack.isNarration) {
      _onNarrationObserved?.call(nextTrack);
    }
    unawaited(_syncNarrationEngineState(nextTrack));
    _updateActiveQualityForTrack(nextTrack);
    _lastKnownDuration = nextTrack.durationSecs > 0
        ? Duration(seconds: nextTrack.durationSecs)
        : null;
    _errorMessage = null;
    _updateMediaItem();
    _maybeRefreshBroadcastQueueWindow();
    final stateChanged = _state != PlaybackState.playing;
    _setState(PlaybackState.playing);
    if (!stateChanged) {
      _broadcastPlaybackState();
      _ensureRpcTimer();
      _ensureMprisTimer();
      _updateDiscordPresence(force: true);
      notifyListeners();
    }
    _saveQueue(queueChanged: false);
    _queueCaching(nextTrack);
    _maybeTriggerProactiveDJRefill();
    unawaited(_schedulePlaybackPrefetchWindow(anchorIndex: nextIndex));
    _maybeSchedulePreload(Duration.zero, _lastKnownDuration ?? duration);

    try {
      await _engine.transitionToPreloaded(play: true);
    } catch (e) {
      logger.w('[Audio/Player] Transition to preloaded track failed, falling back to full load', error: e);
      if (requestToken == _trackChangeToken) {
        await _loadTrackAtIndex(nextIndex, play: true, token: requestToken);
      }
    }
  }

  Future<void> setGaplessPlaybackEnabled(bool enabled) async {
    if (_gaplessPlaybackEnabled == enabled) return;
    _gaplessPlaybackEnabled = enabled;
    await _engine.updateSettings(_buildEngineSettings());
    if (_playlistPlaybackEnabled) {
      _maybeSchedulePreload(position, duration);
    } else {
      _clearPreloadBookkeeping();
      unawaited(_engine.clearPreload());
    }
    notifyListeners();
  }

  Future<void> setCrossfadeEnabled(bool enabled) async {
    if (_crossfadeEnabled == enabled) return;
    _crossfadeEnabled = enabled;
    await _engine.updateSettings(_buildEngineSettings());
    if (_playlistPlaybackEnabled) {
      _maybeSchedulePreload(position, duration);
    } else {
      _clearPreloadBookkeeping();
      unawaited(_engine.clearPreload());
    }
    notifyListeners();
  }

  Future<void> setCrossfadeDurationSeconds(double seconds) async {
    final normalized = seconds.clamp(1.0, 6.0).toDouble();
    if (_crossfadeDurationSeconds == normalized) return;
    _crossfadeDurationSeconds = normalized;
    await _engine.updateSettings(_buildEngineSettings());
    notifyListeners();
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    if (_equalizerEnabled == enabled) return;
    _equalizerEnabled = enabled;
    await _engine.updateSettings(_buildEngineSettings());
    notifyListeners();
  }

  Future<void> setEqualizerBands(List<double> bands) async {
    final normalized = normalizeEqualizerBands(bands);
    var changed = false;
    for (var i = 0; i < normalized.length; i++) {
      if (normalized[i] != _equalizerBands[i]) {
        changed = true;
        break;
      }
    }
    if (!changed) return;
    _equalizerBands = normalized;
    await _engine.updateSettings(_buildEngineSettings());
    notifyListeners();
  }

  Future<void> setLoudnessNormalizationEnabled(bool enabled) async {
    if (_loudnessNormalizationEnabled == enabled) return;
    _loudnessNormalizationEnabled = enabled;
    await _engine.updateSettings(_buildEngineSettings());
    notifyListeners();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final normalized = speed.isFinite
        ? speed.clamp(kMinPlaybackRate, kMaxPlaybackRate).toDouble()
        : 1.0;
    if ((_playbackSpeed - normalized).abs() < 0.001) return;
    _playbackSpeed = normalized;
    if (!isCurrentTrackNarration) {
      _lastAppliedEngineRate = normalized;
      _positionInterpolator.setPlaybackSpeed(
        normalized,
        isPlaying: isPlaying,
        isBuffering: isBuffering,
        maxDuration: duration,
      );
      await _engine.setPlaybackRate(normalized);
    }
    _broadcastPlaybackState();
    notifyListeners();
  }

  @override
  Future<void> setSpeed(double speed) => setPlaybackSpeed(speed);

  void _maybeBroadcastPlaybackStateFromEngine() {
    final signature = (
      isPlaying,
      _mapProcessingState(),
      isDJMode,
      _shuffleEnabled,
      _repeatMode,
      _playbackSpeed,
    );
    if (signature == _lastBroadcastSignature) return;
    _broadcastPlaybackState();
  }

  void _broadcastPlaybackState() {
    try {
      final processingState = _mapProcessingState();
      _lastBroadcastSignature = (
        isPlaying,
        processingState,
        isDJMode,
        _shuffleEnabled,
        _repeatMode,
        _playbackSpeed,
      );

      final shouldHoldLocks = isPlaying || isLoading;
      if (_androidLocksDesired != shouldHoldLocks) {
        _androidLocksDesired = shouldHoldLocks;
        if (shouldHoldLocks) {
          unawaited(AndroidBackgroundAudioService.instance.acquireLocks());
        } else {
          unawaited(AndroidBackgroundAudioService.instance.releaseLocks());
        }
      }

      playbackState.add(
        audio_service.PlaybackState(
          playing: isPlaying,
          processingState: processingState,
          controls: [
            if (!isDJMode) _shuffleControl(_shuffleEnabled),
            audio_service.MediaControl.skipToPrevious,
            if (isPlaying)
              audio_service.MediaControl.pause
            else
              audio_service.MediaControl.play,
            audio_service.MediaControl.skipToNext,
            if (!isDJMode)
              _repeatControl(
                _repeatMode == RepeatMode.one
                    ? audio_service.AudioServiceRepeatMode.one
                    : _repeatMode == RepeatMode.all
                    ? audio_service.AudioServiceRepeatMode.all
                    : audio_service.AudioServiceRepeatMode.none,
              ),
          ],
          systemActions: {
            audio_service.MediaAction.seek,
            audio_service.MediaAction.seekForward,
            audio_service.MediaAction.seekBackward,
            audio_service.MediaAction.setSpeed,
            if (!isDJMode) ...{
              audio_service.MediaAction.setShuffleMode,
              audio_service.MediaAction.setRepeatMode,
            },
          },
          speed: isPlaying ? _playbackSpeed : 0.0,
          shuffleMode: isDJMode
              ? audio_service.AudioServiceShuffleMode.none
              : (_shuffleEnabled
                    ? audio_service.AudioServiceShuffleMode.all
                    : audio_service.AudioServiceShuffleMode.none),
          repeatMode: isDJMode
              ? audio_service.AudioServiceRepeatMode.none
              : (_repeatMode == RepeatMode.one
                    ? audio_service.AudioServiceRepeatMode.one
                    : _repeatMode == RepeatMode.all
                    ? audio_service.AudioServiceRepeatMode.all
                    : audio_service.AudioServiceRepeatMode.none),
          updatePosition: position,
        ),
      );
    } catch (_) {}
  }

  audio_service.AudioProcessingState _mapProcessingState() {
    if (_isHandoffHost) {
      return audio_service.AudioProcessingState.ready;
    }
    if (_state == PlaybackState.error) {
      return audio_service.AudioProcessingState.error;
    }
    if (isLoading) {
      return audio_service.AudioProcessingState.loading;
    }
    if (_state == PlaybackState.idle) {
      return audio_service.AudioProcessingState.idle;
    }
    if (_engineIsBuffering) {
      return audio_service.AudioProcessingState.buffering;
    }

    return audio_service.AudioProcessingState.ready;
  }

  void _updateMediaItem() {
    if (_currentTrack == null) return;
    try {
      mediaItem.add(_toMediaItem(_currentTrack!));
    } catch (_) {}
  }

  void _refreshCachedQueues() {
    _cachedUnmodifiableQueue = List<GenericSong>.unmodifiable(_queue);
    _cachedUnmodifiableOriginalQueue =
        List<GenericSong>.unmodifiable(_originalQueue);
  }

  void _broadcastQueue() {
    _refreshCachedQueues();
    _pushMediaSessionQueueWindow(force: false);
  }

  void _maybeRefreshBroadcastQueueWindow() {
    if (_queue.isEmpty) return;
    final anchor = _currentIndex < 0 ? 0 : _currentIndex;
    final needsRefresh =
        _lastBroadcastWindowStart < 0 ||
        (anchor - _lastBroadcastWindowStart < 5 && _lastBroadcastWindowStart > 0) ||
        (_lastBroadcastWindowEnd - anchor < 5 && _lastBroadcastWindowEnd < _queue.length);
    if (needsRefresh) {
      _pushMediaSessionQueueWindow(force: false);
    }
  }

  void _pushMediaSessionQueueWindow({required bool force}) {
    try {
      if (_queue.isEmpty) {
        if (!force && _lastBroadcastQueueIds.isEmpty) return;
        _lastBroadcastQueueIds = const [];
        _lastBroadcastWindowStart = 0;
        _lastBroadcastWindowEnd = 0;
        queue.add(const []);
        return;
      }
      final anchor = _currentIndex.clamp(0, _queue.length - 1);
      final start = (anchor - _audioServiceQueueWindowRadius).clamp(0, _queue.length);
      final end = (anchor + _audioServiceQueueWindowRadius + 1).clamp(start, _queue.length);
      final windowLen = end - start;
      var same = !force &&
          windowLen == _lastBroadcastQueueIds.length &&
          start == _lastBroadcastWindowStart &&
          end == _lastBroadcastWindowEnd;
      if (same) {
        for (var i = 0; i < windowLen; i++) {
          if (_queue[start + i].id != _lastBroadcastQueueIds[i]) {
            same = false;
            break;
          }
        }
      }
      if (same) return;
      _lastBroadcastWindowStart = start;
      _lastBroadcastWindowEnd = end;
      _lastBroadcastQueueIds = [
        for (var i = start; i < end; i++) _queue[i].id,
      ];
      queue.add([
        for (var i = start; i < end; i++) _toMediaItem(_queue[i]),
      ]);
    } catch (_) {}
  }

  audio_service.MediaItem _toMediaItem(GenericSong track) {
    Duration? trackDuration;
    if (track.durationSecs > 0) {
      trackDuration = Duration(seconds: track.durationSecs);
    } else if (_currentTrack?.id == track.id) {
      if (_lastKnownDuration != null && _lastKnownDuration! > Duration.zero) {
        trackDuration = _lastKnownDuration;
      } else if (_engine.state.duration > Duration.zero) {
        trackDuration = _engine.state.duration;
      }
    }
    
    return audio_service.MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artists.map((a) => a.name).join(', '),
      album: track.album?.title ?? '',
      artUri: _parseArtUri(track.thumbnailUrl, track.album?.thumbnailUrl),
      duration: trackDuration,
    );
  }

  Uri? _parseArtUri(String? primary, String? fallback) =>
      parseArtUri(primary, fallback);

  /// Parses artwork URIs for Lock Screen / Control Center Now Playing.
  /// Supports remote URLs, `file://` URIs (whose host is empty), and bare
  /// local filesystem paths.
  @visibleForTesting
  static Uri? parseArtUri(String? primary, String? fallback) {
    final windowsDrivePattern = RegExp(r'^[a-zA-Z]:[\\/]');
    for (final raw in [primary, fallback]) {
      final trimmed = raw?.trim() ?? '';
      if (trimmed.isEmpty) continue;
      final parsed = Uri.tryParse(trimmed);
      if (parsed != null && parsed.hasScheme) {
        if (parsed.scheme == 'file' && parsed.path.isNotEmpty) {
          return parsed;
        }
        if (parsed.host.isNotEmpty) {
          return parsed;
        }
      }
      if (trimmed.startsWith('/') || windowsDrivePattern.hasMatch(trimmed)) {
        return Uri.file(trimmed);
      }
    }
    return null;
  }

  /// Handle track completion. This only fires for a source that reached its
  /// natural end without us pre-empting it with a transition — i.e. gapless
  /// mode (where the swap happens right at the end instead of early), no
  /// special mode at all, or a crossfade whose preload wasn't ready in time.
  void _onCompleted() {
    if (_isHandlingCompletion) return;
    if (_engineIsTransitioning || _isTrackTransitioning) return;
    if (_state == PlaybackState.error) return;

    _isHandlingCompletion = true;
    final token = _trackChangeToken;
    final finishedTrack = _currentTrack;
    () async {
      logger.i('[Audio/Player] Track completed: ${finishedTrack?.title}');
      _markTrackFinished(finishedTrack, token);

      if (_repeatMode == RepeatMode.one) {
        await _engine.seek(Duration.zero);
        if (token != _trackChangeToken) return;
        ++_trackChangeToken;
        await _engine.play();
        _broadcastPlaybackState();
        return;
      }

      if (_playlistPlaybackEnabled && _queue.isNotEmpty) {
        var nextIndex = _nextQueueIndex();
        if (nextIndex == null && isDJMode) {
          await _tryRefillDJQueue();
          nextIndex = _nextQueueIndex();
        }
        if (nextIndex != null) {
          final nextTrack = _queue[nextIndex];
          if (!nextTrack.isNarration) {
            if (_isPreloadReady(nextIndex, nextTrack)) {
              await _transitionToNext(token: token);
              return;
            }

            unawaited(_scheduleNextTrackPreload());
            if (await _waitForPreloadReady(nextIndex, nextTrack)) {
              if (token != _trackChangeToken) return;
              await _transitionToNext(token: token);
              return;
            }
          }
        }
      }

      if (_queue.isNotEmpty) {
        await _advanceToNext(token: token);
      } else {
        _setState(PlaybackState.idle);
      }
    }().whenComplete(() {
      _isHandlingCompletion = false;
    });
  }

  void _markTrackFinished(GenericSong? track, int token) {
    if (track == null || track.isNarration) return;
    if (_lastRecordedFinishToken == token) return;
    _lastRecordedFinishToken = token;
    unawaited(ListeningHabitsService.instance.recordTrackFinished(track));
  }

  Future<void> _prepareCurrentTrackOnStartup() async {
    if (_disposed || _currentTrack == null || _engine.state.source != null) {
      return;
    }
    try {
      await AudioCacheManager.instance.initialize();
    } catch (_) {}
    if (_disposed || _currentTrack == null || _engine.state.source != null) {
      return;
    }
    final track = _currentTrack!;
    final initialPosition =
        (_keepPositionBetweenRestarts && _savedPositionMs > 0)
        ? Duration(milliseconds: _savedPositionMs)
        : Duration.zero;
    _lastKnownDuration = track.durationSecs > 0
        ? Duration(seconds: track.durationSecs)
        : null;
    _updateActiveQualityForTrack(track);
    _forcePositionUpdate(initialPosition);
    _updateMediaItem();
    _setState(PlaybackState.paused);
    _broadcastPlaybackState();
  }

  Future<void> _schedulePlaybackPrefetchWindow({int? anchorIndex}) async {
    if (_queue.isEmpty) return;

    final currentIndex = anchorIndex ?? _currentIndex;
    if (currentIndex < 0 || currentIndex >= _queue.length) return;

    // When in handoff host mode, only prefetch the current track (for smooth
    // unlinking). Skip prefetching the full window since playback happens
    // on the target device.
    if (_isHandoffHost) {
      final track = _queue[currentIndex];
      if (!_prefetchedSources.containsKey(track.id) &&
          !_prefetchSourceTasks.containsKey(track.id)) {
        final generation = _prefetchGeneration;
        final task = _prefetchTrackSource(track, generation);
        _prefetchSourceTasks[track.id] = task;
        final source = await task;
        _prefetchSourceTasks.remove(track.id);
        if (generation != _prefetchGeneration) return;
        if (source != null) {
          _prefetchedSources[track.id] = source;
        }
      }
      return;
    }

    final generation = _prefetchGeneration;
    final indices = <int>[];
    final seen = <int>{};

    for (var offset = 1; offset <= _prefetchWindowSize; offset++) {
      final nextIndex = _queueIndexAfter(currentIndex, offset);
      if (nextIndex == null) break;
      if (nextIndex == currentIndex) continue;
      if (!seen.add(nextIndex)) continue;
      indices.add(nextIndex);
    }

    final keepIds = <String>{for (final index in indices) _queue[index].id};
    _prefetchedSources.removeWhere((trackId, _) => !keepIds.contains(trackId));

    for (final index in indices) {
      if (generation != _prefetchGeneration) return;
      final track = _queue[index];
      if (_prefetchedSources.containsKey(track.id) ||
          _prefetchSourceTasks.containsKey(track.id)) {
        continue;
      }

      final task = _prefetchTrackSource(track, generation);
      _prefetchSourceTasks[track.id] = task;
      final source = await task;
      _prefetchSourceTasks.remove(track.id);
      if (generation != _prefetchGeneration) return;
      if (source != null) {
        _prefetchedSources[track.id] = source;
      }
    }
    _schedulePreCacheUpcomingTracks();
  }

  Future<PlaybackSource?> _prefetchTrackSource(
    GenericSong track,
    int generation,
  ) async {
    if (!_isOnline) return null;

    try {
      final source = await _getPlaybackSource(track, allowPrefetched: false);
      if (generation != _prefetchGeneration) return null;
      return source;
    } catch (e) {
      logger.w('[Audio/Player] Failed to prefetch track source', error: e);
      return null;
    }
  }

  void invalidatePrefetchedSources() {
    _invalidatePlaybackPrefetch(clearSources: true);
    _preloadedNextTrack = null;
    unawaited(_engine.clearPreload());
  }

  void _invalidatePlaybackPrefetch({bool clearSources = false}) {
    _prefetchGeneration++;
    _prefetchSourceTasks.clear();
    if (clearSources) {
      _prefetchedSources.clear();
      _trackQualityCache.clear();
    }
  }

  /// Loads `_queue[index]` as the engine's current (active) source. This
  /// replaces the old handler's `_playAtIndex`/`_loadPlaylistPlayback` split
  /// — with a single-active-slot engine API there is no separate "playlist"
  /// vs "single track" load path any more.
  Future<void> _loadTrackAtIndex(
    int index, {
    required bool play,
    Duration position = Duration.zero,
    int? token,
  }) async {
    if (_queue.isEmpty) return;
    final requestToken = token ?? ++_trackChangeToken;
    final safeIndex = index.clamp(0, _queue.length - 1);
    final track = _queue[safeIndex];

    if (track.isNarration) {
      _onNarrationObserved?.call(track);
      if (_autoSkipDJVoice) {
        for (var i = safeIndex + 1; i < _queue.length; i++) {
          if (!_queue[i].isNarration) {
            await _loadTrackAtIndex(
              i,
              play: play,
              position: Duration.zero,
              token: requestToken,
            );
            return;
          }
        }
        if (isDJMode) {
          final appended = await _tryRefillDJQueue();
          if (requestToken != _trackChangeToken) return;
          if (appended) {
            for (var i = safeIndex + 1; i < _queue.length; i++) {
              if (!_queue[i].isNarration) {
                await _loadTrackAtIndex(
                  i,
                  play: play,
                  position: Duration.zero,
                  token: requestToken,
                );
                return;
              }
            }
          }
        }
        logger.i('[Audio/Player] Auto-skip voice found no upcoming music track');
        _setState(PlaybackState.idle);
        return;
      }
    }

    logger.i(
      '[Audio/Player] Loading [${safeIndex + 1}/${_queue.length}]: ${track.title}',
    );

    _currentIndex = safeIndex;
    _currentTrack = track;
    _pendingStartupSeekPosition = null;
    _lastKnownDuration = track.durationSecs > 0
        ? Duration(seconds: track.durationSecs)
        : null;
    _errorMessage = null;
    _clearPreloadBookkeeping();
    unawaited(_engine.clearPreload());
    _setTrackTransitioning(true);
    _setState(PlaybackState.loading);
    _updateMediaItem();

    var effectivePosition = position;
    if (track.isEpisode) {
      if (track.playedMs > 0 || track.finished) {
        EpisodeProgressStore.instance.learnFromServer(
          track.id,
          ms: track.playedMs,
          done: track.finished,
        );
      }
      if (effectivePosition.inMilliseconds <
          EpisodeProgressStore.kEpisodeBegunMs) {
        final resumeMs = EpisodeProgressStore.instance.resumeOffsetMs(track.id);
        final durationMs = track.durationSecs * 1000;
        final withinBounds =
            resumeMs >= EpisodeProgressStore.kEpisodeBegunMs &&
            (durationMs <= 0 ||
                resumeMs < durationMs - EpisodeProgressStore.kEpisodeOverMs);
        if (withinBounds) {
          effectivePosition = Duration(milliseconds: resumeMs);
        }
      }
    }

    try {
      await _syncNarrationEngineState(track);
      final source = await _getPlaybackSourceWithRetry(track);
      if (requestToken != _trackChangeToken) return;
      if (source == null) {
        throw Exception('Could not get audio source for ${track.title}');
      }

      if (play) {
        try {
          await _audioSession?.setActive(true);
        } catch (e) {
          logger.d('[Audio/Session] setActive(true) on load failed: $e');
        }
      }
      await _engine.loadCurrent(
        source,
        position: effectivePosition,
        play: play,
      );
      if (requestToken != _trackChangeToken) return;

      _currentIndex = safeIndex;
      _currentTrack = track;
      _updateActiveQualityForTrack(track);
      _forcePositionUpdate(effectivePosition);
      _maybeRefreshBroadcastQueueWindow();
      final nextState = play ? PlaybackState.playing : PlaybackState.paused;
      final stateChanged = _state != nextState;
      _setState(nextState);
      if (play) {
        unawaited(_reassertIosPlaybackSession(refreshNowPlaying: true));
      }
      if (!stateChanged) {
        _broadcastPlaybackState();
        if (play) {
          _ensureRpcTimer();
          _ensureMprisTimer();
        } else {
          _stopMprisTimer();
        }
        _updateDiscordPresence(force: true);
        notifyListeners();
      }
      _saveQueue(queueChanged: false);
      _queueCaching(track);
      if (play) {
        _maybeTriggerProactiveDJRefill();
        unawaited(_schedulePlaybackPrefetchWindow(anchorIndex: safeIndex));
        _maybeSchedulePreload(position, _lastKnownDuration ?? duration);
      }
    } catch (e) {
      logger.e('[Audio/Player] Track load error', error: e);
      _errorMessage = e.toString();
      _setState(PlaybackState.error);

      if (safeIndex < _queue.length - 1) {
        await Future.delayed(const Duration(seconds: 2));
        if (_state == PlaybackState.error &&
            requestToken == _trackChangeToken) {
          await _advanceToNext();
        }
      }
    } finally {
      if (requestToken == _trackChangeToken) {
        _setTrackTransitioning(false);
      }
    }
  }

  Future<void> _advanceToNext({int? token}) async {
    int nextIndex = _currentIndex + 1;

    if (nextIndex >= _queue.length) {
      if (isDJMode) {
        final appended = await _tryRefillDJQueue();
        if (appended && nextIndex < _queue.length) {
          // Successfully appended tracks to DJ queue
        } else {
          logger.i(
            '[Audio/Player] Reached end of DJ queue, could not append tracks',
          );
          _setState(PlaybackState.idle);
          return;
        }
      } else if (_repeatMode == RepeatMode.all) {
        nextIndex = 0;
      } else {
        logger.i('[Audio/Player] Reached end of queue');
        _setState(PlaybackState.idle);
        return;
      }
    }

    await _loadTrackAtIndex(
      nextIndex,
      play: true,
      token: token ?? ++_trackChangeToken,
    );
  }

  Future<bool>? _djFetchFuture;

  Future<bool> _tryAppendDJSimilarTracks() {
    if (!isDJMode || _queue.isEmpty) return Future<bool>.value(false);
    final existing = _djFetchFuture;
    if (existing != null) return existing;

    final metadata = _metadataManager;
    if (metadata == null) {
      logger.w(
        '[Audio/DJ] Cannot fetch similar tracks: MetadataManager not bound',
      );
      return Future<bool>.value(false);
    }

    final lastTrack = _queue.last;
    if (!metadata.hasCapability(
      MetadataCapability.recommendations,
      source: lastTrack.source,
    )) {
      logger.d(
        '[Audio/DJ] Cartridge for ${lastTrack.source} does not support recommendations, skipping similar tracks',
      );
      return Future<bool>.value(false);
    }

    final cleanId = lastTrack.id.contains(':')
        ? lastTrack.id.split(':').last
        : lastTrack.id;

    late final Future<bool> run;
    run = () async {
      try {
        logger.i(
          '[Audio/DJ] Fetching similar tracks for end of queue: ${lastTrack.title} ($cleanId)',
        );
        final similar = await metadata.getSimilarTracks(
          cleanId,
          source: lastTrack.source,
        );
        if (similar == null || similar.isEmpty) {
          logger.w('[Audio/DJ] getSimilarTracks returned null or empty');
          return false;
        }

        final existingIds = _queue.map((t) => t.id).toSet();
        final newTracks = <GenericSong>[];

        for (final item in similar) {
          if (!existingIds.contains(item.id)) {
            newTracks.add(
              GenericSong(
                id: item.id,
                source: item.source,
                title: item.title,
                artists: item.artists,
                thumbnailUrl: item.thumbnailUrl,
                explicit: item.explicit,
                durationSecs: item.durationSecs,
                album: item.album,
              ),
            );
          }
        }

        final tracksToAdd = newTracks.isNotEmpty
            ? newTracks
            : similar
                  .where((t) => t.id != lastTrack.id)
                  .map(
                    (item) => GenericSong(
                      id: item.id,
                      source: item.source,
                      title: item.title,
                      artists: item.artists,
                      thumbnailUrl: item.thumbnailUrl,
                      explicit: item.explicit,
                      durationSecs: item.durationSecs,
                      album: item.album,
                    ),
                  )
                  .toList();

        if (tracksToAdd.isEmpty) {
          return false;
        }

        _queue.addAll(tracksToAdd);
        _broadcastQueue();
        _saveQueue();
        _invalidatePlaybackPrefetch();
        notifyListeners();
        _maybeSchedulePreload(position, duration);
        logger.i(
          '[Audio/DJ] Appended ${tracksToAdd.length} similar tracks to queue',
        );
        return true;
      } catch (e, stack) {
        logger.e(
          '[Audio/DJ] Failed to fetch and append similar tracks',
          error: e,
          stackTrace: stack,
        );
        return false;
      } finally {
        if (identical(_djFetchFuture, run)) {
          _djFetchFuture = null;
        }
      }
    }();
    _djFetchFuture = run;
    return run;
  }

  Future<void> _reloadCurrentTrackSource() async {
    final track = _currentTrack;
    if (track == null) return;
    final wasPlaying = _engineIsPlaying;
    final targetPosition = _engine.state.position;
    await _loadTrackAtIndex(
      _currentIndex,
      play: wasPlaying,
      position: targetPosition,
    );
  }

  bool _shouldRefreshSourceOnLoadError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('403') ||
        message.contains('forbidden') ||
        message.contains('expired') ||
        message.contains('socket') ||
        message.contains('connection') ||
        message.contains('timeout') ||
        message.contains('network') ||
        message.contains('failed to get stream url') ||
        message.contains('all methods failed');
  }

  Future<void> _invalidateTrackSourceCaches(GenericSong track) async {
    _prefetchedSources.remove(track.id);
    _prefetchSourceTasks.remove(track.id);
    _trackQualityCache.remove(track.id);
  }

  Future<PlaybackSource?> _getPlaybackSourceWithRetry(
    GenericSong track, {
    bool allowPrefetched = true,
  }) async {
    try {
      return await _getPlaybackSource(track, allowPrefetched: allowPrefetched);
    } catch (e) {
      if (!_shouldRefreshSourceOnLoadError(e)) {
        rethrow;
      }

      await _invalidateTrackSourceCaches(track);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return await _getPlaybackSource(track, allowPrefetched: false);
    }
  }

  static bool _isLoopbackHttpUri(Uri uri) {
    if (!uri.isScheme('http') && !uri.isScheme('https')) return false;
    final host = uri.host.toLowerCase();
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  Future<bool> _isValidCachedAudioFile(String cacheTrackId, String path) async {
    final file = File(path);
    if (!await file.exists()) return false;
    if (path.toLowerCase().endsWith('.ogg') &&
        await AudioStreamingProxy.isUnstrippedSpotifyOggFile(file)) {
      logger.w(
        '[Audio/Player] Evicting legacy unstripped Spotify Ogg cache file for $cacheTrackId',
      );
      await AudioCacheManager.instance.removeFromCache(cacheTrackId);
      return false;
    }
    return true;
  }

  Future<PlaybackSource?> _getPlaybackSource(
    GenericSong track, {
    bool allowPrefetched = true,
  }) async {
    final expectedDuration = track.durationSecs > 0
        ? Duration(seconds: track.durationSecs)
        : null;

    // 0. DJ narration clips play directly — never cached persistently and never
    // cascaded across AudioResolver sources.
    if (track.isNarration) {
      final directUrl = track.directStreamUrl?.trim() ?? '';
      if (directUrl.isNotEmpty) {
        return PlaybackSource(
          uri: Uri.parse(directUrl),
          expectedDuration: expectedDuration,
          debugLabel: track.title,
          isLossless: false,
        );
      }
      final b64 = track.narrationAudioBase64?.trim() ?? '';
      if (b64.isNotEmpty) {
        final tempPath = await _writeTempNarrationFile(b64);
        return PlaybackSource(
          uri: Uri.file(tempPath),
          expectedDuration: expectedDuration,
          debugLabel: track.title,
          isLossless: false,
        );
      }
      return null;
    }

    final cacheManager = AudioCacheManager.instance;

    // 1. ALWAYS check local cache first by track.id before using any prefetched network stream!
    final cachedPath = track.id.isNotEmpty
        ? cacheManager.getCachedPath(track.id)
        : null;
    if (cachedPath != null && await _isValidCachedAudioFile(track.id, cachedPath)) {
      await cacheManager.updateLastPlayed(track.id);
      final cacheEntry = cacheManager.getEntry(track.id);
      final quality = cacheEntry?.qualityInfo ??
          ActiveTrackQualityInfo.inferFromCachedPath(
            filePath: cachedPath,
            trackId: track.id,
            videoId: cacheEntry?.videoId,
          );
      _cacheTrackQuality(track.id, quality);
      if (track.id == _currentTrack?.id) {
        _activeTrackQuality = quality;
        notifyListeners();
      }
      return PlaybackSource(
        uri: Uri.file(cachedPath),
        expectedDuration: expectedDuration,
        debugLabel: track.title,
        isLossless: quality.isLossless,
      );
    }

    // 2. Check prefetched source if allowed
    if (allowPrefetched && track.id.isNotEmpty) {
      final prefetched = _prefetchedSources[track.id];
      if (prefetched != null) {
        // If prefetched is a network stream, double check if it was downloaded meanwhile
        if (!prefetched.uri.isScheme('file')) {
          final lateCachedPath = cacheManager.getCachedPath(track.id);
          if (lateCachedPath != null &&
              await _isValidCachedAudioFile(track.id, lateCachedPath)) {
            await cacheManager.updateLastPlayed(track.id);
            final cacheEntry = cacheManager.getEntry(track.id);
            final quality = cacheEntry?.qualityInfo ??
                ActiveTrackQualityInfo.inferFromCachedPath(
                  filePath: lateCachedPath,
                  trackId: track.id,
                  videoId: cacheEntry?.videoId,
                );
            _cacheTrackQuality(track.id, quality);
            if (track.id == _currentTrack?.id) {
              _activeTrackQuality = quality;
              notifyListeners();
            }
            _prefetchedSources.remove(track.id);
            return PlaybackSource(
              uri: Uri.file(lateCachedPath),
              expectedDuration: expectedDuration,
              debugLabel: track.title,
              isLossless: quality.isLossless,
            );
          }
        }
        return prefetched;
      }
    }

    final orderedAudioSources =
        await AudioSourceManager.instance.getOrderedSourcesAsync();

    if (orderedAudioSources.isEmpty) {
      throw Exception('All audio cartridges are disabled in Preferences.');
    }

    if (!_isOnline) {
      final recoveredOnline = await ConnectivityService.instance.checkOnline();
      if (recoveredOnline) {
        _isOnline = true;
        _lastFailedPreloadTrackId = null;
        _lastPreloadFailureMs = 0;
        _lastPreloadFailedOffline = false;
        notifyListeners();
      } else {
        throw const OfflineTrackNotCachedException();
      }
    }

    final resolved = await AudioResolver.instance.resolveTrack(
      track,
      preferredQuality: _preferredAudioQuality,
      orderedSources: orderedAudioSources,
    );
    if (resolved == null) return null;

    // 3. Re-check disk cache by resolved.mediaId! (e.g. Spotify track ID or YouTube video ID)
    if (resolved.mediaId.isNotEmpty && resolved.mediaId != track.id) {
      final resolvedCachedPath = cacheManager.getCachedPath(resolved.mediaId);
      if (resolvedCachedPath != null &&
          await _isValidCachedAudioFile(resolved.mediaId, resolvedCachedPath)) {
        await cacheManager.updateLastPlayed(resolved.mediaId);
        final cacheEntry = cacheManager.getEntry(resolved.mediaId) ??
            cacheManager.getEntry(track.id);
        final quality = cacheEntry?.qualityInfo ??
            ActiveTrackQualityInfo.create(
              cartridgeId: resolved.cartridgeId,
              cartridgeName: resolved.cartridgeName,
              targetQuality: _preferredAudioQuality,
              format: resolved.stream.format,
              bitDepth: resolved.stream.bitDepth,
              sampleRate: resolved.stream.sampleRate,
              bitrate: resolved.stream.bitrate,
            );
        _cacheTrackQuality(track.id, quality);
        _cacheTrackQuality(resolved.mediaId, quality);
        if (track.id == _currentTrack?.id) {
          _activeTrackQuality = quality;
          if (!_isTrackTransitioning) notifyListeners();
        }
        return PlaybackSource(
          uri: Uri.file(resolvedCachedPath),
          expectedDuration: expectedDuration,
          debugLabel: track.title,
          isLossless: quality.isLossless,
        );
      }
    }

    final streamUrl = resolved.stream.url;

    // Record resolved track quality in local cache
    final quality = ActiveTrackQualityInfo.create(
      cartridgeId: resolved.cartridgeId,
      cartridgeName: resolved.cartridgeName,
      targetQuality: _preferredAudioQuality,
      format: resolved.stream.format,
      bitDepth: resolved.stream.bitDepth,
      sampleRate: resolved.stream.sampleRate,
      bitrate: resolved.stream.bitrate,
    );
    _cacheTrackQuality(track.id, quality);
    if (resolved.mediaId.isNotEmpty) {
      _cacheTrackQuality(resolved.mediaId, quality);
    }
    if (track.id == _currentTrack?.id) {
      _activeTrackQuality = quality;
      if (!_isTrackTransitioning) notifyListeners();
    }

    // Stream through AudioStreamingProxy to assemble HLS playlists / decrypt / spool
    // audio chunks into cache without double-downloading. media_kit_libs_audio/libmpv
    // cannot play fMP4 HLS .m3u8 playlists with #EXT-X-MAP directly, so live HLS streams
    // must also go through AudioStreamingProxy._handleHlsStream.
    final proxy = AudioStreamingProxy.instance;
    await proxy.ensureRunning();

    final playUri = proxy.isRunning
        ? Uri.parse(
            proxy.buildProxyUrl(
              trackId: track.id,
              videoId: resolved.mediaId,
              trackTitle: track.title,
              artistName: track.artists.map((a) => a.name).join(', '),
              targetUrl: streamUrl,
              headers: resolved.stream.headers,
              cartridgeId: resolved.cartridgeId,
              cartridgeName: resolved.cartridgeName,
              qualityInfo: quality,
              segmentedDescriptor: resolved.stream.segmented,
              customData: resolved.stream.customData,
            ),
          )
        : Uri.parse(streamUrl);

    return PlaybackSource(
      uri: playUri,
      headers: resolved.stream.headers,
      expectedDuration: expectedDuration,
      debugLabel: track.title,
      isLossless: quality.isLossless,
    );
  }

  void _handleCacheSettingsChanged() {
    final cacheManager = AudioCacheManager.instance;
    _prefetchedSources.removeWhere((trackId, source) {
      if (!source.uri.isScheme('file') && cacheManager.isTrackCached(trackId)) {
        return true;
      }
      return false;
    });

    final nextTrack = _preloadedNextTrack;
    if (nextTrack != null && cacheManager.isTrackCached(nextTrack.id)) {
      final cachedPath = cacheManager.getCachedPath(nextTrack.id);
      if (cachedPath != null) {
        unawaited(_preloadCachedNextIfReady(nextTrack, cachedPath));
      }
    }

    _schedulePreCacheUpcomingTracks();
  }

  Future<void> _preloadCachedNextIfReady(
    GenericSong nextTrack,
    String cachedPath,
  ) async {
    if (!await File(cachedPath).exists()) return;
    if (_preloadedNextTrack?.id != nextTrack.id) return;
    final expectedDuration = nextTrack.durationSecs > 0
        ? Duration(seconds: nextTrack.durationSecs)
        : null;
    final cachedQuality =
        AudioCacheManager.instance.getEntry(nextTrack.id)?.qualityInfo ??
        ActiveTrackQualityInfo.inferFromCachedPath(
          filePath: cachedPath,
          trackId: nextTrack.id,
        );
    await _engine.preloadNext(
      PlaybackSource(
        uri: Uri.file(cachedPath),
        expectedDuration: expectedDuration,
        debugLabel: nextTrack.title,
        isLossless: cachedQuality.isLossless,
      ),
    );
  }

  void _schedulePreCacheUpcomingTracks() {
    if (!_isOnline || _queue.isEmpty) return;
    final cacheManager = AudioCacheManager.instance;
    final count = cacheManager.preCacheCount;
    if (count <= 0) return;

    final currentIndex = _currentIndex;
    if (currentIndex < 0 || currentIndex >= _queue.length) return;

    for (var offset = 1; offset <= count; offset++) {
      final nextIndex = _queueIndexAfter(currentIndex, offset);
      if (nextIndex == null || nextIndex == currentIndex) break;
      final nextTrack = _queue[nextIndex];
      if (nextTrack.isNarration) continue;
      if (!cacheManager.isTrackCached(nextTrack.id) &&
          !cacheManager.isDownloading(nextTrack.id)) {
        unawaited(_queueTrackCache(nextTrack));
      }
    }
  }

  void _queueCaching(GenericSong track) {
    if (track.isNarration) {
      _schedulePreCacheUpcomingTracks();
      return;
    }
    final cacheManager = AudioCacheManager.instance;
    if (!cacheManager.autoCacheEnabled) return;

    // When AudioStreamingProxy is active, it spools and caches audio chunks
    // concurrently as they are played, eliminating the duplicate Dio download.
    // We only trigger background queue caching as a fallback if proxy is inactive.
    if (!AudioStreamingProxy.instance.isRunning) {
      _queueTrackCache(track);
    }

    _schedulePreCacheUpcomingTracks();
  }

  Future<void> _queueTrackCache(GenericSong track) async {
    final cacheManager = AudioCacheManager.instance;
    if (cacheManager.isTrackCached(track.id) ||
        cacheManager.isDownloading(track.id)) {
      return;
    }

    final artistNames = track.artists.map((a) => a.name).join(', ');
    cacheManager.queueDownload(
      trackId: track.id,
      trackTitle: track.title,
      artistName: artistNames,
      isUserDownload: false,
      resolveAndGetStream: () async {
        final resolved = await AudioResolver.instance.resolveTrack(
          track,
          preferredQuality: _preferredAudioQuality,
        );
        if (resolved == null) throw Exception('Could not resolve audio stream');

        final format = resolved.stream.format ?? 'm4a';

        final qualityInfo = ActiveTrackQualityInfo.create(
          cartridgeId: resolved.cartridgeId,
          cartridgeName: resolved.cartridgeName,
          targetQuality: _preferredAudioQuality,
          format: resolved.stream.format,
          bitDepth: resolved.stream.bitDepth,
          sampleRate: resolved.stream.sampleRate,
          bitrate: resolved.stream.bitrate,
        );

        final proxy = AudioStreamingProxy.instance;
        final needsProxy = resolved.stream.customData?['cipher'] != null ||
            resolved.stream.segmented != null ||
            _isHlsStream(resolved.stream);

        String streamUrl = resolved.stream.url;
        if (needsProxy || proxy.isRunning) {
          await proxy.ensureRunning();
          if (proxy.isRunning) {
            streamUrl = proxy.buildProxyUrl(
              trackId: track.id,
              videoId: resolved.mediaId,
              trackTitle: track.title,
              artistName: artistNames,
              targetUrl: resolved.stream.url,
              headers: resolved.stream.headers,
              cartridgeId: resolved.cartridgeId,
              cartridgeName: resolved.cartridgeName,
              qualityInfo: qualityInfo,
              segmentedDescriptor: resolved.stream.segmented,
              customData: resolved.stream.customData,
              spool: false,
            );
          }
        }

        return DownloadStreamInfo(
          videoId: resolved.mediaId,
          streamUrl: streamUrl,
          format: format,
          headers: resolved.stream.headers,
          qualityInfo: qualityInfo,
        );
      },
    );
  }

  Future<void> _updateDiscordPresence({bool force = false}) async {
    final track = _currentTrack;
    if (track == null) {
      await _clearDiscordPresence();
      return;
    }
    if (track.isNarration) {
      return;
    }

    await DiscordService.instance.updatePresence(
      track: track,
      isPlaying: isPlaying,
      position: position,
      duration: duration,
      contextId: _playbackContext?.id,
    );
  }

  Future<void> _clearDiscordPresence() async {
    await DiscordService.instance.clearPresence();
    _stopRpcTimer();
  }

  static audio_service.MediaControl _shuffleControl(bool enabled) =>
      audio_service.MediaControl.custom(
        androidIcon: enabled
            ? 'drawable/ic_shuffle_on'
            : 'drawable/ic_shuffle_off',
        label: AppLocaleService.instance.l10n.mediaShuffleLabel,
        name: 'toggleShuffle',
      );

  static audio_service.MediaControl _repeatControl(
    audio_service.AudioServiceRepeatMode mode,
  ) {
    final icon = mode == audio_service.AudioServiceRepeatMode.one
        ? 'drawable/ic_repeat_one'
        : mode == audio_service.AudioServiceRepeatMode.all
        ? 'drawable/ic_repeat_on'
        : 'drawable/ic_repeat';
    return audio_service.MediaControl.custom(
      androidIcon: icon,
      label: AppLocaleService.instance.l10n.mediaRepeatLabel,
      name: 'toggleRepeat',
    );
  }

  void setPassiveRepeatMode(RepeatMode mode) {
    if (_repeatMode == mode) return;
    _repeatMode = mode;
    _broadcastPlaybackState();
    notifyListeners();
  }

  void appendRemainingContextTracks(
    List<GenericSong> contextTracks, {
    required String anchorTrackId,
    PlaybackContext? expectedContext,
  }) {
    if (_isHandoffHost || _currentTrack == null || contextTracks.isEmpty) {
      return;
    }
    if (_currentTrack!.id != anchorTrackId) return;
    if (expectedContext != null &&
        _playbackContext != null &&
        _playbackContext!.id.isNotEmpty &&
        expectedContext.id.isNotEmpty &&
        _playbackContext!.id != expectedContext.id) {
      return;
    }

    final existingIds = <String>{for (final s in _queue) s.id};
    final anchorIdx = contextTracks.indexWhere((s) => s.id == anchorTrackId);
    final candidates = <GenericSong>[];
    if (anchorIdx >= 0) {
      for (var i = anchorIdx + 1; i < contextTracks.length; i++) {
        candidates.add(contextTracks[i]);
      }
      if (_shuffleEnabled) {
        for (var i = 0; i < anchorIdx; i++) {
          candidates.add(contextTracks[i]);
        }
      }
    } else {
      candidates.addAll(contextTracks);
    }

    var addedCount = 0;
    for (final song in candidates) {
      if (song.id.isEmpty || existingIds.contains(song.id)) continue;
      existingIds.add(song.id);
      _queue.add(song);
      _originalQueue.add(song);
      addedCount++;
    }
    if (addedCount == 0) return;
    _refreshCachedQueues();
    _broadcastQueue();
    _saveQueue();
    notifyListeners();
    logger.d(
      '[Handoff] Appended $addedCount remaining context tracks after "$anchorTrackId".',
    );
  }

  @visibleForTesting
  static audio_service.AudioServiceRepeatMode parseRepeatModeForTesting(
    String value,
  ) => _repeatModeFromString(value);

  static audio_service.AudioServiceRepeatMode _repeatModeFromString(
    String value,
  ) {
    switch (value.trim().toLowerCase()) {
      case 'repeatmode.one':
      case 'one':
      case 'track':
        return audio_service.AudioServiceRepeatMode.one;
      case 'repeatmode.all':
      case 'all':
      case 'context':
        return audio_service.AudioServiceRepeatMode.all;
      case 'repeatmode.off':
      case 'off':
      case 'none':
      default:
        return audio_service.AudioServiceRepeatMode.none;
    }
  }

  // AUDIO_SERVICE OVERRIDES
  @override
  Future<void> play() async {
    _userPaused = false;

    if (isTrackTransitioning) {
      logger.d('[Audio/Player] Ignoring play intent while track is transitioning');
      return;
    }

    // If the startup source-prepare is still running, wait for it before
    // checking whether we need to load a source ourselves. Without this,
    // both _prepareCurrentTrackOnStartup() and play() can race to call
    // loadCurrent() concurrently.
    if (_engine.state.source == null && _currentTrack != null) {
      final startupFuture = _startupPrepareFuture;
      if (startupFuture != null) {
        await startupFuture;
      }
    }

    if (_engine.state.source == null && _currentTrack != null) {
      final requestToken = ++_trackChangeToken;
      final initialPosition = _pendingStartupSeekPosition ??
          ((_keepPositionBetweenRestarts && _savedPositionMs > 0)
              ? Duration(milliseconds: _savedPositionMs)
              : Duration.zero);
      _pendingStartupSeekPosition = null;
      await _loadTrackAtIndex(
        _currentIndex < 0 ? 0 : _currentIndex,
        play: true,
        position: initialPosition,
        token: requestToken,
      );
      return;
    }

    try {
      try {
        await _audioSession?.setActive(true);
      } catch (e) {
        logger.d('[Audio/Session] setActive(true) failed: $e');
      }
      await _engine.play();
    } catch (e) {
      _errorMessage = e.toString();
      _setState(PlaybackState.error);
      return;
    }
    _setState(PlaybackState.playing);
    unawaited(_reassertIosPlaybackSession(refreshNowPlaying: true));
    _ensureRpcTimer();
    _ensureMprisTimer();
    _updateDiscordPresence(force: true);
    unawaited(_schedulePlaybackPrefetchWindow(anchorIndex: _currentIndex));
    _maybeSchedulePreload(position, duration);
  }

  @override
  Future<void> pause() async {
    _userPaused = true;
    try {
      await _engine.pause();
    } catch (_) {}
    _setState(PlaybackState.paused);
    _saveQueue(immediate: true, queueChanged: false);
  }

  Future<void> togglePlayPause() async {
    if (isPlaying) {
      await pause();
      return;
    }

    if (isLoading || isBuffering || isTrackTransitioning) {
      logger.d(
        '[Audio/Player] Ignoring toggle play intent while track is loading',
      );
      return;
    }

    await play();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_engine.state.source == null && _currentTrack != null) {
      _pendingStartupSeekPosition = position;
      _savedPositionMs = position.inMilliseconds;
      _forcePositionUpdate(position);
      _broadcastPlaybackState();
      _saveQueue(queueChanged: false);
      return;
    }

    final activeSource = _engine.state.source;
    final track = _currentTrack;
    final requestToken = _trackChangeToken;
    var upgradedToLocalFile = false;
    var shouldPlayAfterUpgrade = _engineIsPlaying;

    if (activeSource != null &&
        _isLoopbackHttpUri(activeSource.uri) &&
        track != null &&
        !track.isNarration) {
      final cacheManager = AudioCacheManager.instance;
      var cachedPath = track.id.isNotEmpty
          ? cacheManager.getCachedPath(track.id)
          : null;
      if (cachedPath == null) {
        final videoId = activeSource.uri.queryParameters['videoId'];
        if (videoId != null && videoId.isNotEmpty) {
          cachedPath = cacheManager.getCachedPath(videoId);
        }
      }
      if (cachedPath != null &&
          await _isValidCachedAudioFile(track.id, cachedPath)) {
        if (_disposed ||
            requestToken != _trackChangeToken ||
            _currentTrack?.id != track.id ||
            !identical(_engine.state.source, activeSource)) {
          return;
        }
        shouldPlayAfterUpgrade =
            !_userPaused &&
            (_engineIsPlaying ||
                _state == PlaybackState.playing ||
                _state == PlaybackState.loading);
        final quality =
            cacheManager.getEntry(track.id)?.qualityInfo ??
            _activeTrackQuality ??
            ActiveTrackQualityInfo.inferFromCachedPath(
              filePath: cachedPath,
              trackId: track.id,
            );
        final localSource = PlaybackSource(
          uri: Uri.file(cachedPath),
          expectedDuration:
              activeSource.expectedDuration ??
              (track.durationSecs > 0
                  ? Duration(seconds: track.durationSecs)
                  : null),
          debugLabel: track.title,
          isLossless: quality.isLossless,
        );
        logger.i(
          '[Audio/Player] Upgrading active loopback stream to local file on seek: ${track.title} @ ${position.inMilliseconds}ms',
        );
        await _engine.loadCurrent(
          localSource,
          position: position,
          play: shouldPlayAfterUpgrade,
        );
        if (_disposed || requestToken != _trackChangeToken) return;
        upgradedToLocalFile = true;
      }
    }

    if (!upgradedToLocalFile) {
      await _engine.seek(position);
    }
    _forcePositionUpdate(position);
    _ensureRpcTimer();
    _ensureMprisTimer();
    _updateDiscordPresence(force: true);
    _clearPreloadBookkeeping();
    unawaited(_engine.clearPreload());
    unawaited(_schedulePlaybackPrefetchWindow(anchorIndex: _currentIndex));
    if (upgradedToLocalFile ? shouldPlayAfterUpgrade : _engineIsPlaying) {
      _maybeSchedulePreload(position, duration);
    }
  }

  void _scheduleVolumeSave() {
    _volumeSaveDebounceTimer?.cancel();
    _volumeSaveDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      _volumeSaveDebounceTimer = null;
      unawaited(_saveVolumePrefs());
    });
  }

  Future<void> setVolume(double volume) async {
    await _engine.setVolume(volume);
    _savedVolume = volume;
    if (volume > 0) {
      _lastVolume = volume;
    }
    _scheduleVolumeSave();
    notifyListeners();
  }

  Future<void> toggleMute() async {
    final current = _savedVolume ?? _engineVolume;
    if (current <= 0) {
      final restore = _lastVolume <= 0 ? 1.0 : _lastVolume.clamp(0.0, 1.0);
      await setVolume(restore);
    } else {
      _lastVolume = current.clamp(0.0, 1.0);
      await setVolume(0);
    }
  }

  Future<void> setOutputDevice(String deviceId) =>
      _engine.setOutputDevice(deviceId);

  @override
  Future<void> skipToNext() async => skipNext();

  @override
  Future<void> skipToPrevious() async => skipPrevious();

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _queue.length) return;
    final token = ++_trackChangeToken;
    await _loadTrackAtIndex(index, play: true, token: token);
  }

  Future<void> skipNext() async {
    if (_queue.isEmpty) return;
    final token = ++_trackChangeToken;
    await _advanceToNext(token: token);
  }

  Future<void> skipPrevious() async {
    if (_queue.isEmpty) return;
    final token = ++_trackChangeToken;
    if (position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    int prevIndex = _currentIndex - 1;
    if (prevIndex < 0) {
      prevIndex = _repeatMode == RepeatMode.all ? _queue.length - 1 : 0;
    }
    await _loadTrackAtIndex(prevIndex, play: true, token: token);
  }

  @override
  Future<void> setShuffleMode(
    audio_service.AudioServiceShuffleMode shuffleMode,
  ) async {
    if (isDJMode) return;
    final shouldEnable =
        shuffleMode == audio_service.AudioServiceShuffleMode.all;
    setShuffleEnabled(shouldEnable);
  }

  @override
  Future<void> setRepeatMode(
    audio_service.AudioServiceRepeatMode repeatMode,
  ) async {
    if (isDJMode) return;
    switch (repeatMode) {
      case audio_service.AudioServiceRepeatMode.one:
        setRepeatModeUi(RepeatMode.one);
        break;
      case audio_service.AudioServiceRepeatMode.all:
        setRepeatModeUi(RepeatMode.all);
        break;
      case audio_service.AudioServiceRepeatMode.none:
      default:
        setRepeatModeUi(RepeatMode.off);
        break;
    }
  }

  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (isDJMode) return;
    switch (name) {
      case 'toggleShuffle':
        toggleShuffle();
        break;
      case 'toggleRepeat':
        toggleRepeat();
        break;
      default:
        break;
    }
  }

  // PUBLIC API
  Future<void> playTrack(GenericSong track, {bool addToQueue = true}) async {
    final token = ++_trackChangeToken;
    _clearPreloadBookkeeping();
    unawaited(_engine.clearPreload());
    var queueMutated = false;
    if (addToQueue && !_queue.any((t) => t.id == track.id)) {
      _queue.add(track);
      _broadcastQueue();
      _invalidatePlaybackPrefetch();
      queueMutated = true;
    }
    final index = _queue.indexWhere((t) => t.id == track.id);
    if (index >= 0) {
      if (queueMutated) {
        _currentIndex = index;
        _currentTrack = _queue[index];
        _saveQueue(queueChanged: true);
      }
      await _loadTrackAtIndex(index, play: true, token: token);
    } else {
      _queue.add(track);
      _broadcastQueue();
      final newIndex = _queue.length - 1;
      _currentIndex = newIndex;
      _currentTrack = _queue[newIndex];
      _saveQueue(queueChanged: true);
      await _loadTrackAtIndex(newIndex, play: true, token: token);
    }
  }

  Future<void> setQueue(
    List<GenericSong> tracks, {
    int startIndex = 0,
    bool play = true,
    PlaybackContext? playbackContext,
    bool shuffleEnabled = false,
    List<GenericSong>? originalQueue,
    RepeatMode? repeatMode,
  }) async {
    final token = ++_trackChangeToken;
    _pendingStartupSeekPosition = null;
    try {
      await _engine.stop();
    } catch (_) {}
    _clearPreloadBookkeeping();
    _invalidatePlaybackPrefetch(clearSources: true);

    _queue = List.from(tracks);
    _originalQueue = originalQueue ?? [];
    _shuffleEnabled = shuffleEnabled;
    if (repeatMode != null) {
      _repeatMode = repeatMode;
    }
    if (playbackContext != null) {
      _playbackContext = playbackContext;
    }
    if (isDJMode) {
      _shuffleEnabled = false;
      _repeatMode = RepeatMode.off;
    }

    _broadcastQueue();

    if (_queue.isEmpty) {
      _currentIndex = -1;
      _currentTrack = null;
      _saveQueue();
      notifyListeners();
      return;
    }

    if (play) {
      final safeStartIndex = startIndex.clamp(0, _queue.length - 1);
      _currentIndex = safeStartIndex;
      _currentTrack = _queue[safeStartIndex];
      _saveQueue(queueChanged: true);
      await _loadTrackAtIndex(
        safeStartIndex,
        play: true,
        token: token,
      );
    } else {
      _currentIndex = startIndex.clamp(0, _queue.length - 1);
      _currentTrack = _queue[_currentIndex];
      _updateMediaItem();
      _broadcastPlaybackState();
      _saveQueue();
      notifyListeners();
    }
  }

  void addToQueue(GenericSong track) {
    _queue.add(track);
    _broadcastQueue();
    _saveQueue();
    _clearPreloadBookkeeping();
    unawaited(_engine.clearPreload());
    _invalidatePlaybackPrefetch();
    notifyListeners();
    _schedulePreCacheUpcomingTracks();
  }

  void addTracksToQueue(List<GenericSong> tracks) {
    if (tracks.isEmpty) return;
    _queue.addAll(tracks);
    if (_originalQueue.isNotEmpty) {
      _originalQueue.addAll(tracks);
    }
    _broadcastQueue();
    _saveQueue();
    _clearPreloadBookkeeping();
    unawaited(_engine.clearPreload());
    _invalidatePlaybackPrefetch();
    notifyListeners();
    _schedulePreCacheUpcomingTracks();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    if (index == _currentIndex) {
      unawaited(_engine.stop());
      _clearPreloadBookkeeping();
      _invalidatePlaybackPrefetch(clearSources: true);
      _currentTrack = null;
      _activeTrackQuality = null;
      _currentIndex = -1;
      _setState(PlaybackState.idle);
      _clearDiscordPresence();
    } else if (index < _currentIndex) {
      _currentIndex--;
    }
    final removedTrack = _queue[index];
    _queue.removeAt(index);
    _broadcastQueue();
    _saveQueue();
    _clearPreloadBookkeeping();
    unawaited(_engine.clearPreload());
    _prefetchedSources.remove(removedTrack.id);
    _prefetchSourceTasks.remove(removedTrack.id);
    _trackQualityCache.remove(removedTrack.id);
    _invalidatePlaybackPrefetch();
    notifyListeners();
  }

  void clearQueue() {
    _queue.clear();
    _currentIndex = -1;
    _currentTrack = null;
    _activeTrackQuality = null;
    _trackQualityCache.clear();
    unawaited(_engine.stop());
    _clearPreloadBookkeeping();
    _invalidatePlaybackPrefetch(clearSources: true);
    _setState(PlaybackState.idle);
    _broadcastQueue();
    _saveQueue();
    notifyListeners();
    _clearDiscordPresence();
  }

  /// Maps a visual post-removal offset in a wrapped queue view to the
  /// post-removal insertion index in `_queue`.
  ///
  /// When [currentIndex] is valid (`0 <= currentIndex < queueLength`),
  /// [targetVisualOffset] is `1..queueLength - 1` (position after the active
  /// track). When [currentIndex] is invalid, [targetVisualOffset] is treated
  /// directly as the unwrapped `0..queueLength - 1` insertion index.
  static int computeWrappedReorderTargetIndex({
    required int queueLength,
    required int currentIndex,
    required int oldQueueIndex,
    required int targetVisualOffset,
  }) {
    if (queueLength <= 1) return 0;
    final maxPostRemovalIndex = queueLength - 1;
    if (currentIndex < 0 || currentIndex >= queueLength) {
      return targetVisualOffset.clamp(0, maxPostRemovalIndex);
    }

    final adjustedCurrent = oldQueueIndex < currentIndex
        ? currentIndex - 1
        : currentIndex;
    final offset = targetVisualOffset.clamp(1, maxPostRemovalIndex);
    final rawSum = adjustedCurrent + offset;
    return rawSum <= maxPostRemovalIndex
        ? rawSum
        : rawSum - maxPostRemovalIndex;
  }

  /// Reorders a queued item from [oldIndex] to post-removal insertion index
  /// [newIndex] (`0..queue.length - 1`).
  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (oldIndex == _currentIndex) return;

    final item = _queue.removeAt(oldIndex);
    var adjustedCurrent = _currentIndex;
    if (oldIndex < adjustedCurrent) {
      adjustedCurrent--;
    }

    final insertIndex = newIndex.clamp(0, _queue.length);
    _queue.insert(insertIndex, item);
    if (adjustedCurrent >= 0 && insertIndex <= adjustedCurrent) {
      adjustedCurrent++;
    }
    _currentIndex = adjustedCurrent;

    _broadcastQueue();
    _saveQueue();
    _clearPreloadBookkeeping();
    unawaited(_engine.clearPreload());
    _invalidatePlaybackPrefetch();
    notifyListeners();
  }

  /// Set whether this device is the host (requesting) device in a handoff
  /// link. When true, stream URL prefetching for the queue is skipped
  /// (playback happens on the target device). Only the current track is
  /// prefetched to smooth unlinking.
  void setIsHandoffHost(bool value) {
    if (_isHandoffHost != value) {
      _isHandoffHost = value;
      if (value) {
        _invalidatePlaybackPrefetch(clearSources: true);
      }
    }
  }

  void toggleShuffle() {
    if (isDJMode) return;
    setShuffleEnabled(!_shuffleEnabled);
  }

  void setShuffleEnabled(bool enabled) {
    if (isDJMode && enabled) return;
    if (_shuffleEnabled == enabled) {
      _broadcastPlaybackState();
      return;
    }

    if (_queue.isEmpty) {
      _shuffleEnabled = enabled;
      _saveQueue();
      notifyListeners();
      _broadcastPlaybackState();
      return;
    }

    final currentTrack = (_currentIndex >= 0 && _currentIndex < _queue.length)
        ? _queue[_currentIndex]
        : _currentTrack;

    _shuffleEnabled = enabled;
    if (_shuffleEnabled && _queue.length > 1) {
      _originalQueue = List.from(_queue);
      final others = List<GenericSong>.from(_queue);
      if (currentTrack != null) {
        others.removeWhere((track) => track.id == currentTrack.id);
      }
      others.shuffle();
      _queue = currentTrack != null ? [currentTrack, ...others] : others;
      _currentIndex = 0;
    } else if (!_shuffleEnabled && _originalQueue.isNotEmpty) {
      _queue = List.from(_originalQueue);
      if (currentTrack != null) {
        _currentIndex = _queue.indexWhere((t) => t.id == currentTrack.id);
      } else {
        _currentIndex = 0;
      }
      if (_currentIndex < 0 || _currentIndex >= _queue.length) {
        _currentIndex = 0;
      }
      _originalQueue = [];
    }

    if (_currentIndex >= 0 && _currentIndex < _queue.length) {
      _currentTrack = _queue[_currentIndex];
    } else {
      _currentTrack = _queue.isNotEmpty ? _queue.first : null;
      _currentIndex = _currentTrack == null ? -1 : 0;
    }

    _broadcastQueue();
    _updateMediaItem();
    _saveQueue();
    notifyListeners();
    _clearPreloadBookkeeping();
    unawaited(_engine.clearPreload());
    _invalidatePlaybackPrefetch();
    _broadcastPlaybackState();
  }

  void toggleRepeat() {
    if (isDJMode) return;
    final next =
        RepeatMode.values[(_repeatMode.index + 1) % RepeatMode.values.length];
    setRepeatModeUi(next);
  }

  void setRepeatModeUi(RepeatMode mode) {
    if (isDJMode && mode != RepeatMode.off) return;
    if (_repeatMode == mode) {
      _broadcastPlaybackState();
      return;
    }
    _repeatMode = mode;
    _saveQueue(queueChanged: false);
    notifyListeners();
    _clearPreloadBookkeeping();
    unawaited(_engine.clearPreload());
    _invalidatePlaybackPrefetch();
    _broadcastPlaybackState();
  }

  // DOWNLOADS
  Future<QueueDownloadResult> downloadTrack(GenericSong track) async {
    final artistNames = track.artists.map((a) => a.name).join(', ');

    return AudioCacheManager.instance.queueDownload(
      trackId: track.id,
      trackTitle: track.title,
      artistName: artistNames,
      resolveAndGetStream: () async {
        final resolved = await AudioResolver.instance.resolveTrack(
          track,
          preferredQuality: _preferredAudioQuality,
        );
        if (resolved == null) throw Exception('Could not resolve audio stream');

        final format = resolved.stream.format ?? 'm4a';

        final qualityInfo = ActiveTrackQualityInfo.create(
          cartridgeId: resolved.cartridgeId,
          cartridgeName: resolved.cartridgeName,
          targetQuality: _preferredAudioQuality,
          format: resolved.stream.format,
          bitDepth: resolved.stream.bitDepth,
          sampleRate: resolved.stream.sampleRate,
          bitrate: resolved.stream.bitrate,
        );

        final proxy = AudioStreamingProxy.instance;
        final needsProxy = resolved.stream.customData?['cipher'] != null ||
            resolved.stream.segmented != null ||
            _isHlsStream(resolved.stream);

        String streamUrl = resolved.stream.url;
        if (needsProxy || proxy.isRunning) {
          await proxy.ensureRunning();
          if (proxy.isRunning) {
            streamUrl = proxy.buildProxyUrl(
              trackId: track.id,
              videoId: resolved.mediaId,
              trackTitle: track.title,
              artistName: artistNames,
              targetUrl: resolved.stream.url,
              headers: resolved.stream.headers,
              cartridgeId: resolved.cartridgeId,
              cartridgeName: resolved.cartridgeName,
              qualityInfo: qualityInfo,
              segmentedDescriptor: resolved.stream.segmented,
              customData: resolved.stream.customData,
              spool: false,
            );
          }
        }

        return DownloadStreamInfo(
          videoId: resolved.mediaId,
          streamUrl: streamUrl,
          format: format,
          headers: resolved.stream.headers,
          qualityInfo: qualityInfo,
        );
      },
    );
  }

  static bool _isHlsStream(AudioStreamResult stream) {
    if (stream.customData?['protocol']?.toString().toLowerCase() == 'hls') {
      return true;
    }
    if (stream.format?.toLowerCase() == 'hls') return true;
    final path = Uri.tryParse(stream.url)?.path.toLowerCase() ?? '';
    return path.endsWith('.m3u8');
  }

  Future<Map<QueueDownloadResult, int>> downloadTracks(
    List<GenericSong> tracks,
  ) async {
    final results = <QueueDownloadResult, int>{};
    for (final track in tracks) {
      try {
        final result = await downloadTrack(track);
        results.update(result, (count) => count + 1, ifAbsent: () => 1);
      } catch (_) {}
    }
    return results;
  }

  void cancelDownload(String trackId) =>
      AudioCacheManager.instance.cancelDownload(trackId);

  Future<void> removeFromCache(String trackId) async =>
      AudioCacheManager.instance.removeFromCache(trackId);

  Future<void> onAudioAlternativeUpdated(
    String trackId, {
    String? cartridgeId,
    String? mediaId,
    String? previousMediaId,
  }) async {
    await removeFromCache(trackId);
    _prefetchedSources.remove(trackId);
    _prefetchSourceTasks.remove(trackId);

    if (_currentTrack?.id != trackId) return;
    await _reloadCurrentTrackSource();
  }

  Future<void> onYouTubeAlternativeUpdated(
    String trackId, {
    String? previousVideoId,
  }) => onAudioAlternativeUpdated(trackId, previousMediaId: previousVideoId);

  double? getDownloadProgress(String trackId) =>
      AudioCacheManager.instance.getDownloadProgress(trackId);

  bool isTrackDownloading(String trackId) =>
      AudioCacheManager.instance.isDownloading(trackId);

  // PERSISTENCE
  Future<void> _loadQueue() async {
    try {
      final session = await PlaybackSessionStore.instance.loadSession();
      if (session != null) {
        _queue = List<GenericSong>.from(session.queue);
        _originalQueue = List<GenericSong>.from(session.originalQueue);
        _currentIndex = session.currentIndex;
        _shuffleEnabled = session.shuffleEnabled;
        _repeatMode = session.repeatMode;
        _playbackContext = session.playbackContext;
        _savedPositionMs = session.positionMs;
      }

      final prefs = await SharedPreferences.getInstance();
      _savedVolume = prefs.getDouble('player_volume');
      final savedLastVolume = prefs.getDouble('player_last_volume');
      if (savedLastVolume != null) {
        _lastVolume = savedLastVolume;
      }
      if (_currentIndex >= 0 && _currentIndex < _queue.length) {
        _currentTrack = _queue[_currentIndex];
      }
      _broadcastQueue();
      _updateMediaItem();
      notifyListeners();
    } catch (e) {
      logger.e('[Audio/Player] Load queue error', error: e);
    }
  }

  Future<void> _saveQueue({
    bool immediate = false,
    bool queueChanged = true,
  }) async {
    try {
      final currentPosMs = !_keepPositionBetweenRestarts
          ? 0
          : (_engine.state.source != null
                ? _engine.state.position.inMilliseconds
                : (_pendingStartupSeekPosition?.inMilliseconds ?? _savedPositionMs));

      final stripped = _stripNarrationFromQueues(includeOriginal: true);
      final savedIndex = stripped.queue.isEmpty ? -1 : stripped.index;
      final session = PlaybackSession(
        queue: stripped.queue,
        originalQueue: stripped.originalQueue,
        currentIndex: savedIndex,
        positionMs: isCurrentTrackNarration ? 0 : currentPosMs,
        shuffleEnabled: _shuffleEnabled,
        repeatMode: _repeatMode,
        playbackContext: _playbackContext,
      );
      PlaybackSessionStore.instance.saveSession(
        session,
        immediate: immediate,
        queueChanged: queueChanged,
      );
    } catch (e) {
      logger.e('[Audio/Player] Save queue error', error: e);
    }
  }

  Future<void> _saveVolumePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('player_volume', _engineVolume);
      await prefs.setDouble('player_last_volume', _lastVolume);
    } catch (e) {
      logger.e('[Audio/Player] Save volume error', error: e);
    }
  }

  Map<String, dynamic> dumpInfo() {
    final engineState = _engine.state;
    return {
      'state': _state.toJson(),
      'isPlaying': isPlaying,
      'isLoading': isLoading,
      'isBuffering': isBuffering,
      'isOnline': _isOnline,
      'errorMessage': _errorMessage,
      'currentTrack': _currentTrack?.toJson(),
      'queue': _queue.map((track) => track.toJson()).toList(),
      'originalQueue': _originalQueue.map((track) => track.toJson()).toList(),
      'currentIndex': _currentIndex,
      'trackChangeToken': _trackChangeToken,
      'shuffleEnabled': _shuffleEnabled,
      'repeatMode': _repeatMode.toString(),
      'gaplessPlaybackEnabled': _gaplessPlaybackEnabled,
      'crossfadeEnabled': _crossfadeEnabled,
      'crossfadeDurationSeconds': _crossfadeDurationSeconds,
      'isTrackTransitioning': _isTrackTransitioning,
      'preloadedNextIndex': _preloadedNextIndex,
      'preloadedNextTrack': _preloadedNextTrack?.toJson(),
      'isPreloadInProgress': _isPreloadInProgress,
      'preloadGeneration': _preloadGeneration,
      'engine': {
        'isPlaying': engineState.isPlaying,
        'isBuffering': engineState.isBuffering,
        'positionMs': engineState.position.inMilliseconds,
        'durationMs': engineState.duration.inMilliseconds,
        'volume': engineState.volume,
        'sourceUri': engineState.source?.uri.toString(),
        'preloadedSourceUri': engineState.preloadedSource?.uri.toString(),
        'isTransitioning': engineState.isTransitioning,
        'error': engineState.error?.toString(),
      },
      'savedVolume': _savedVolume,
      'lastVolume': _lastVolume,
      'lastRawPositionMs': _positionInterpolator.lastRawPosition.inMilliseconds,
      'lastNotifiedPositionMs': _lastNotifiedPosition.inMilliseconds,
      'lastPositionNotifyMs': _lastPositionNotifyMs,
      'lastPositionUpdateMs': _lastPositionUpdateMs,
      'lastKnownDurationMs': _lastKnownDuration?.inMilliseconds,
      'playlistPlaybackEnabled': _playlistPlaybackEnabled,
      'playbackContext': _playbackContext?.toJson(),
      'isHandoffHost': _isHandoffHost,
      'prefetchWindowSize': _prefetchWindowSize,
      'prefetchGeneration': _prefetchGeneration,
      'prefetchedSources': _prefetchedSources.keys.toList(),
      'prefetchSourceTasks': _prefetchSourceTasks.keys.toList(),
      'streamUrlCache': const <String, dynamic>{},
      'outputDevices': _availableOutputDevices
          .map((d) => {'id': d.id, 'name': d.name})
          .toList(),
      'activeOutputDevice': _activeOutputDevice == null
          ? null
          : {'id': _activeOutputDevice!.id, 'name': _activeOutputDevice!.name},
      'subscriptions': {
        'engineState': _engineStateSubscription != null,
        'engineCompleted': _engineCompletedSubscription != null,
        'outputDevices': _outputDevicesSubscription != null,
        'activeOutputDevice': _activeOutputDeviceSubscription != null,
        'connectivity': _connectivitySubscription != null,
      },
      'timers': {'rpc': _rpcTimer != null, 'mpris': _mprisTimer != null},
    };
  }

  @override
  Future<void> stop() async {
    _pendingStartupSeekPosition = null;
    await _engine.stop();
    _clearPreloadBookkeeping();
    _setState(PlaybackState.idle);
  }

  Future<void> shutdown() async {
    if (_disposed) {
      await PlaybackSessionStore.instance.flush();
      return;
    }
    _saveQueue(immediate: false);
    _cleanupResources(
      saveQueue: false,
      disposeDiscordRpc: false,
      disposeEngine: false,
    );
    final futures = <Future<void>>[
      PlaybackSessionStore.instance.flush(),
    ];
    if (!_engineDisposed) {
      _engineDisposed = true;
      futures.add(_engine.dispose().catchError((_) {}));
    }
    await Future.wait(futures);
  }

  @override
  Future<void> onTaskRemoved() async {
    try {
      await _saveQueue(immediate: false, queueChanged: false);
      await PlaybackSessionStore.instance.flush(syncToDisk: true);
    } catch (_) {}
    unawaited(AndroidBackgroundAudioService.instance.releaseLocks());
    await super.onTaskRemoved();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _cleanupResources();
    super.dispose();
  }

  void _cleanupResources({
    bool saveQueue = true,
    bool disposeDiscordRpc = true,
    bool disposeEngine = true,
  }) {
    if (_disposed) return;
    _disposed = true;
    _positionNotifier.dispose();
    _bufferedPositionNotifier.dispose();
    unawaited(AndroidBackgroundAudioService.instance.releaseLocks());
    _volumeSaveDebounceTimer?.cancel();
    _volumeSaveDebounceTimer = null;
    _saveVolumePrefs();
    if (saveQueue) {
      _saveQueue(immediate: true);
    }
    _engineStateSubscription?.cancel();
    _engineCompletedSubscription?.cancel();
    _outputDevicesSubscription?.cancel();
    _activeOutputDeviceSubscription?.cancel();
    _connectivitySubscription?.cancel();
    _interruptionSubscription?.cancel();
    _becomingNoisySubscription?.cancel();
    AudioCacheManager.instance.removeListener(_handleCacheSettingsChanged);
    _cleanupTempNarrationFiles(removeAll: true);
    _stopRpcTimer();
    _stopMprisTimer();
    if (disposeDiscordRpc) {
      unawaited(DiscordService.instance.dispose());
    }
    if (disposeEngine && !_engineDisposed) {
      _engineDisposed = true;
      unawaited(_engine.dispose());
    }
  }
}
