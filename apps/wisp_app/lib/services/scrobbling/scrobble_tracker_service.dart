// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/models/scrobble_models.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/scrobbling/scrobble_queue_store.dart';
import 'package:wisp/services/system/connectivity_service.dart';

class _ActivePlaySession {
  final GenericSong track;
  final int trackChangeToken;
  final PlaybackContext? playbackContext;
  final int contextIndex;
  bool shuffle;
  final int startedAtMs;
  int durationMs;
  int accumulatedMs = 0;
  DateTime? playingSince;
  bool nowPlayingSent = false;
  bool scrobbled = false;

  _ActivePlaySession({
    required this.track,
    required this.trackChangeToken,
    required this.playbackContext,
    required this.contextIndex,
    required this.shuffle,
    required this.startedAtMs,
    required this.durationMs,
  });

  int totalListenedMs(DateTime now) {
    final since = playingSince;
    if (since == null) return accumulatedMs;
    final delta = now.difference(since).inMilliseconds;
    return delta > 0 ? accumulatedMs + delta : accumulatedMs;
  }

  void pauseAccumulation(DateTime now) {
    final since = playingSince;
    if (since == null) return;
    final delta = now.difference(since).inMilliseconds;
    if (delta > 0) {
      accumulatedMs += delta;
    }
    playingSince = null;
  }
}

/// Host-owned playback tracker that fans out `updateNowPlaying` and `scrobble`
/// events to all enabled scrobbling cartridges with persistent offline retries.
class ScrobbleTrackerService extends ChangeNotifier
    with WidgetsBindingObserver {
  static final ScrobbleTrackerService instance = ScrobbleTrackerService._();

  static const Duration nowPlayingDebounce = Duration(milliseconds: 2500);
  static const int minScrobbleMs = 30000;

  ScrobbleQueueStore _queueStore;
  ScrobbleSourceManager _sourceManager;
  DateTime Function() _now;

  WispAudioHandler? _audioHandler;
  PlaybackCoordinator? _playbackCoordinator;
  PreferencesProvider? _preferences;
  StreamSubscription<bool>? _connectivitySub;

  _ActivePlaySession? _session;
  Timer? _nowPlayingTimer;
  bool _initialized = false;
  bool _lifecycleObserved = false;
  bool _disposed = false;
  bool _flushingRetryQueue = false;
  final Map<String, ScrobbleCartridgeStatus> _statuses = {};
  final Set<Future<void>> _inFlightDispatches = {};

  ScrobbleTrackerService._()
    : _queueStore = ScrobbleQueueStore(),
      _sourceManager = ScrobbleSourceManager.instance,
      _now = DateTime.now;

  @visibleForTesting
  ScrobbleTrackerService.forTesting({
    required this._queueStore,
    required this._sourceManager,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  Map<String, ScrobbleCartridgeStatus> get statuses =>
      Map.unmodifiable(_statuses);

  int get pendingQueueCount => _queueStore.totalPendingCount;

  int pendingCountFor(String cartridgeId) =>
      _queueStore.pendingCountFor(cartridgeId);

  bool get _isScrobblingEnabled => _preferences?.scrobblingEnabled ?? true;

  /// Canonical eligibility rule: >= 30s played, OR >= 50% of known duration.
  static bool shouldScrobble(int listenedMs, int durationMs) {
    if (listenedMs >= minScrobbleMs) return true;
    if (durationMs > 0 && listenedMs * 2 >= durationMs) return true;
    return false;
  }

  static bool isScrobbleableTrack(GenericSong track) {
    final id = track.id.trim();
    if (id.isEmpty) return false;
    final src = track.source.trim().toLowerCase();
    if (src == 'narration') return false;
    if (id.startsWith('rustify:dj:') || id.startsWith('wisp:dj:')) {
      return false;
    }
    return true;
  }

  static String? buildCanonicalUri(GenericSong track) {
    if (track.id.startsWith('spotify:')) return track.id;
    if (track.source.trim().toLowerCase() == 'spotify' &&
        track.id.trim().isNotEmpty) {
      return 'spotify:track:${track.id.trim()}';
    }
    return null;
  }

  static String? buildContextUri(
    PlaybackContext? ctx,
    String? fallbackTrackUri,
  ) {
    if (ctx != null &&
        ctx.source.trim().toLowerCase() == 'spotify' &&
        ctx.id.trim().isNotEmpty) {
      final id = ctx.id.trim();
      if (id.startsWith('spotify:')) return id;
      switch (ctx.type) {
        case PlaybackContextType.playlist:
          return 'spotify:playlist:$id';
        case PlaybackContextType.album:
          return 'spotify:album:$id';
        case PlaybackContextType.artist:
          return 'spotify:artist:$id';
        case PlaybackContextType.dj:
        case PlaybackContextType.searchResults:
        case PlaybackContextType.unknown:
          break;
      }
    }
    return fallbackTrackUri;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    await _queueStore.initialize(now: _now());
    try {
      WidgetsBinding.instance.addObserver(this);
      _lifecycleObserved = true;
    } catch (_) {}
    _connectivitySub ??= ConnectivityService.instance.onConnectivityChanged
        .listen((online) {
          if (online && _isScrobblingEnabled) {
            unawaited(flushRetryQueueNow());
          }
        });
    _sourceManager.addListener(_onSourcesChanged);
    if (_isScrobblingEnabled && _queueStore.totalPendingCount > 0) {
      unawaited(flushRetryQueueNow());
    }
    _safeNotify();
  }

  void bind({
    required WispAudioHandler audioHandler,
    required PlaybackCoordinator playbackCoordinator,
    required PreferencesProvider preferences,
  }) {
    if (!identical(_audioHandler, audioHandler)) {
      _audioHandler?.removeListener(_onPlaybackStateChanged);
      _audioHandler = audioHandler;
      _audioHandler?.addListener(_onPlaybackStateChanged);
    }
    if (!identical(_playbackCoordinator, playbackCoordinator)) {
      _playbackCoordinator?.removeListener(_onPlaybackStateChanged);
      _playbackCoordinator = playbackCoordinator;
      _playbackCoordinator?.addListener(_onPlaybackStateChanged);
    }
    if (!identical(_preferences, preferences)) {
      _preferences?.removeListener(_onPreferencesChanged);
      _preferences = preferences;
      _preferences?.addListener(_onPreferencesChanged);
    }
    _onPlaybackStateChanged();
  }

  void _onSourcesChanged() {
    if (_isScrobblingEnabled && _queueStore.totalPendingCount > 0) {
      unawaited(flushRetryQueueNow());
    }
    _safeNotify();
  }

  void _onPreferencesChanged() {
    if (!_isScrobblingEnabled) {
      _nowPlayingTimer?.cancel();
      _nowPlayingTimer = null;
      final session = _session;
      if (session != null) {
        session.pauseAccumulation(_now());
      }
    } else {
      _onPlaybackStateChanged();
      if (_queueStore.totalPendingCount > 0) {
        unawaited(flushRetryQueueNow());
      }
    }
    _safeNotify();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(flushOnLifecycle(reason: ScrobbleReason.shutdown));
      case AppLifecycleState.resumed:
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _onPlaybackStateChanged() {
    final audio = _audioHandler;
    if (audio == null) return;
    observePlaybackState(
      track: audio.currentTrack,
      trackChangeToken: audio.trackChangeToken,
      isPlaying: audio.isPlaying && !audio.isLoading,
      durationMs: audio.duration.inMilliseconds > 0
          ? audio.duration.inMilliseconds
          : (audio.currentTrack?.durationSecs ?? 0) * 1000,
      playbackContext: audio.playbackContext,
      contextIndex: audio.currentIndex < 0 ? 0 : audio.currentIndex,
      shuffle: audio.shuffleEnabled,
      isRemoteHost: _playbackCoordinator?.isHost ?? false,
    );
  }

  /// Deterministic state transition entrypoint used both by listeners and unit tests.
  @visibleForTesting
  void observePlaybackState({
    required GenericSong? track,
    required int trackChangeToken,
    required bool isPlaying,
    required int durationMs,
    PlaybackContext? playbackContext,
    int contextIndex = 0,
    bool shuffle = false,
    bool isRemoteHost = false,
  }) {
    final now = _now();

    if (isRemoteHost || !_isScrobblingEnabled) {
      _nowPlayingTimer?.cancel();
      _nowPlayingTimer = null;
      _session?.pauseAccumulation(now);
      return;
    }

    final existing = _session;
    final trackChanged =
        existing != null &&
        (track == null ||
            existing.track.id != track.id ||
            existing.trackChangeToken != trackChangeToken);

    if (trackChanged) {
      existing.pauseAccumulation(now);
      _nowPlayingTimer?.cancel();
      _nowPlayingTimer = null;

      if (!existing.scrobbled &&
          shouldScrobble(existing.accumulatedMs, existing.durationMs)) {
        existing.scrobbled = true;
        final nearEnd =
            existing.durationMs > 0 &&
            existing.accumulatedMs + 5000 >= existing.durationMs;
        final reason = track == null
            ? ScrobbleReason.stopped
            : (nearEnd ? ScrobbleReason.trackDone : ScrobbleReason.skipped);
        final payload = _buildScrobblePayload(existing, now, reason);
        _trackDispatch(_dispatchScrobble(payload));
      }
      _session = null;
    }

    if (track == null || !isScrobbleableTrack(track)) {
      _session = null;
      _nowPlayingTimer?.cancel();
      _nowPlayingTimer = null;
      return;
    }

    var current = _session;
    if (current == null) {
      final effectiveDuration = durationMs > 0
          ? durationMs
          : (track.durationSecs > 0 ? track.durationSecs * 1000 : 0);
      current = _ActivePlaySession(
        track: track,
        trackChangeToken: trackChangeToken,
        playbackContext: playbackContext,
        contextIndex: contextIndex,
        shuffle: shuffle,
        startedAtMs: now.millisecondsSinceEpoch,
        durationMs: effectiveDuration,
      );
      _session = current;
    } else {
      if (durationMs > 0) {
        current.durationMs = durationMs;
      }
      current.shuffle = shuffle;
    }

    if (isPlaying) {
      current.playingSince ??= now;
      if (!current.nowPlayingSent && _nowPlayingTimer == null) {
        final captured = current;
        _nowPlayingTimer = Timer(nowPlayingDebounce, () {
          _nowPlayingTimer = null;
          if (!identical(_session, captured) || captured.nowPlayingSent) return;
          if (captured.playingSince == null) return;
          if ((_playbackCoordinator?.isHost ?? false) || !_isScrobblingEnabled) {
            return;
          }
          captured.nowPlayingSent = true;
          final payload = _buildNowPlayingPayload(captured);
          _trackDispatch(_dispatchNowPlaying(payload));
        });
      }
    } else {
      current.pauseAccumulation(now);
      _nowPlayingTimer?.cancel();
      _nowPlayingTimer = null;
    }
  }

  /// Flushes an eligible active play (e.g. on app pause/detach/shutdown) and
  /// persists the retry queue. Marks the session as already scrobbled so
  /// resuming does not emit a duplicate.
  Future<void> flushOnLifecycle({
    ScrobbleReason reason = ScrobbleReason.shutdown,
  }) async {
    _nowPlayingTimer?.cancel();
    _nowPlayingTimer = null;
    final now = _now();
    final session = _session;
    if (session != null && _isScrobblingEnabled) {
      session.pauseAccumulation(now);
      if (!session.scrobbled &&
          shouldScrobble(session.accumulatedMs, session.durationMs)) {
        session.scrobbled = true;
        final payload = _buildScrobblePayload(session, now, reason);
        await _dispatchScrobble(payload);
      }
    }
    await waitForInFlight();
    await _queueStore.flushToDisk();
  }

  /// Immediately fires pending `updateNowPlaying` for unit tests without waiting for debounce.
  @visibleForTesting
  Future<void> triggerNowPlayingForTesting() async {
    _nowPlayingTimer?.cancel();
    _nowPlayingTimer = null;
    final session = _session;
    if (session == null || session.nowPlayingSent) return;
    if (session.playingSince == null || !_isScrobblingEnabled) return;
    session.nowPlayingSent = true;
    await _dispatchNowPlaying(_buildNowPlayingPayload(session));
  }

  @visibleForTesting
  Future<void> waitForInFlight() async {
    while (_inFlightDispatches.isNotEmpty) {
      await Future.wait(List<Future<void>>.from(_inFlightDispatches));
    }
  }

  void _trackDispatch(Future<void> future) {
    _inFlightDispatches.add(future);
    unawaited(
      future.whenComplete(() {
        _inFlightDispatches.remove(future);
      }),
    );
  }

  NowPlayingPayload _buildNowPlayingPayload(_ActivePlaySession session) {
    final track = session.track;
    final uri = buildCanonicalUri(track);
    final contextUri = buildContextUri(session.playbackContext, uri);
    return NowPlayingPayload(
      trackId: track.id,
      source: track.source.trim().toLowerCase(),
      uri: uri,
      title: track.title,
      artists: track.artists
          .map((a) => {'id': a.id, 'name': a.name})
          .toList(growable: false),
      album: track.album != null
          ? {'id': track.album!.id, 'name': track.album!.title}
          : null,
      durationMs: session.durationMs,
      startedAtMs: session.startedAtMs,
      contextUri: contextUri,
      contextIndex: session.contextIndex,
      shuffle: session.shuffle,
    );
  }

  ScrobblePayload _buildScrobblePayload(
    _ActivePlaySession session,
    DateTime now,
    ScrobbleReason reason,
  ) {
    final base = _buildNowPlayingPayload(session);
    return ScrobblePayload(
      trackId: base.trackId,
      source: base.source,
      uri: base.uri,
      title: base.title,
      artists: base.artists,
      album: base.album,
      durationMs: base.durationMs,
      startedAtMs: base.startedAtMs,
      contextUri: base.contextUri,
      contextIndex: base.contextIndex,
      shuffle: base.shuffle,
      listenedMs: session.accumulatedMs,
      endedAtMs: now.millisecondsSinceEpoch,
      reason: reason,
    );
  }

  Future<void> _dispatchNowPlaying(NowPlayingPayload payload) async {
    if (!_isScrobblingEnabled) return;
    final sources = _sourceManager.getEnabledSources(_preferences);
    await Future.wait(
      sources.map((source) => _sendNowPlayingToSource(source, payload)),
    );
  }

  Future<void> _sendNowPlayingToSource(
    ScrobbleSource source,
    NowPlayingPayload payload,
  ) async {
    if (!source.supportsNowPlaying || !source.supportsSource(payload.source)) {
      return;
    }
    try {
      if (!await source.isConfigured()) return;
      final res = await source.updateNowPlaying(payload);
      if (!res.ok) {
        _recordStatus(source.id, res, incrementCount: false);
      }
    } catch (e) {
      logger.w(
        '[ScrobbleTrackerService] updateNowPlaying failed on ${source.id}: $e',
      );
    }
  }

  Future<void> _dispatchScrobble(ScrobblePayload payload) async {
    if (!_isScrobblingEnabled) return;
    final sources = _sourceManager.getEnabledSources(_preferences);
    await Future.wait(
      sources.map((source) => _sendScrobbleToSource(source, payload)),
    );
    await _queueStore.flushToDisk();
    _safeNotify();
  }

  Future<void> _sendScrobbleToSource(
    ScrobbleSource source,
    ScrobblePayload payload, {
    bool fromQueue = false,
  }) async {
    if (!source.supportsSource(payload.source)) return;
    try {
      if (!await source.isConfigured()) return;
      final res = await source.scrobble(payload);
      _recordStatus(source.id, res, incrementCount: res.ok);
      if (res.ok) {
        if (fromQueue) {
          _queueStore.markSucceeded(source.id, payload.dedupeKey);
        } else if (_queueStore.pendingCountFor(source.id) > 0) {
          unawaited(_flushQueueForSource(source));
        }
      } else if (res.retryable) {
        if (fromQueue) {
          _queueStore.markFailed(
            source.id,
            payload.dedupeKey,
            retryable: true,
            now: _now(),
          );
        } else {
          _queueStore.enqueue(source.id, payload, now: _now());
        }
      } else if (fromQueue) {
        _queueStore.markFailed(
          source.id,
          payload.dedupeKey,
          retryable: false,
          now: _now(),
        );
      }
    } catch (e) {
      final errRes = ScrobbleResult(
        ok: false,
        retryable: true,
        error: e.toString(),
      );
      _recordStatus(source.id, errRes, incrementCount: false);
      if (fromQueue) {
        _queueStore.markFailed(
          source.id,
          payload.dedupeKey,
          retryable: true,
          now: _now(),
        );
      } else {
        _queueStore.enqueue(source.id, payload, now: _now());
      }
      logger.w('[ScrobbleTrackerService] scrobble failed on ${source.id}: $e');
    }
  }

  void _recordStatus(
    String cartridgeId,
    ScrobbleResult res, {
    required bool incrementCount,
  }) {
    final prev =
        _statuses[cartridgeId] ??
        ScrobbleCartridgeStatus(cartridgeId: cartridgeId);
    _statuses[cartridgeId] = prev.copyWith(
      lastSuccessAt: res.ok ? _now() : prev.lastSuccessAt,
      lastError: res.ok ? null : (res.error ?? 'Failed'),
      clearError: res.ok,
      lastStatusCode: res.status ?? prev.lastStatusCode,
      scrobbledCount: incrementCount
          ? prev.scrobbledCount + 1
          : prev.scrobbledCount,
    );
  }

  Future<void> flushRetryQueueNow() async {
    if (_flushingRetryQueue || !_isScrobblingEnabled) return;
    _flushingRetryQueue = true;
    try {
      final sources = _sourceManager.getEnabledSources(_preferences);
      for (final source in sources) {
        await _flushQueueForSource(source, ignoreBackoff: true);
      }
      await _queueStore.flushToDisk();
      _safeNotify();
    } finally {
      _flushingRetryQueue = false;
    }
  }

  Future<void> _flushQueueForSource(
    ScrobbleSource source, {
    bool ignoreBackoff = false,
  }) async {
    final items = ignoreBackoff
        ? _queueStore.pendingForCartridge(source.id, now: _now())
        : _queueStore.dueForCartridge(source.id, now: _now());
    if (items.isEmpty) return;
    for (final item in items) {
      await _sendScrobbleToSource(source, item.payload, fromQueue: true);
    }
    await _queueStore.flushToDisk();
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @visibleForTesting
  void resetForTesting({
    required ScrobbleQueueStore queueStore,
    required ScrobbleSourceManager sourceManager,
    DateTime Function()? now,
  }) {
    _nowPlayingTimer?.cancel();
    _nowPlayingTimer = null;
    _audioHandler?.removeListener(_onPlaybackStateChanged);
    _audioHandler = null;
    _playbackCoordinator?.removeListener(_onPlaybackStateChanged);
    _playbackCoordinator = null;
    _preferences?.removeListener(_onPreferencesChanged);
    _preferences = null;
    _sourceManager.removeListener(_onSourcesChanged);
    _session = null;
    _statuses.clear();
    _inFlightDispatches.clear();
    _queueStore = queueStore;
    _sourceManager = sourceManager;
    _now = now ?? DateTime.now;
    _flushingRetryQueue = false;
    _initialized = false;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _nowPlayingTimer?.cancel();
    _connectivitySub?.cancel();
    _connectivitySub = null;
    _audioHandler?.removeListener(_onPlaybackStateChanged);
    _playbackCoordinator?.removeListener(_onPlaybackStateChanged);
    _preferences?.removeListener(_onPreferencesChanged);
    _sourceManager.removeListener(_onSourcesChanged);
    if (_lifecycleObserved) {
      WidgetsBinding.instance.removeObserver(this);
      _lifecycleObserved = false;
    }
    super.dispose();
  }
}
