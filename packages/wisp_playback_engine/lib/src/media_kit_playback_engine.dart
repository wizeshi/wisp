import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:wisp_audio_output_info/models/types.dart';
import 'package:wisp_audio_output_info/wisp_audio_output_info.dart';

import 'playback_engine.dart';
import 'playback_models.dart';

void log(String message) {
  if (kDebugMode) {
    print('[MediaKitPlaybackEngine]: $message');
  }
  return;
}

/// A two-slot MediaKit engine. The inactive slot is private so callers cannot
/// accidentally disrupt a preload or a transition.
class MediaKitPlaybackEngine implements WispPlaybackEngine {
  static const PlayerConfiguration _playerConfig = PlayerConfiguration(
    bufferSize: 4 * 1024 * 1024,
  );
  static const Duration defaultStandbyIdleTimeout = Duration(seconds: 60);
  static const Duration defaultActiveStandbyIdleTimeout = Duration(seconds: 10);
  static const int defaultBackBufferBytes = 3 * 1024 * 1024;

  final Duration _standbyIdleTimeout;
  final int _backBufferBytes;
  static const Duration _positionPublishInterval = Duration(milliseconds: 100);
  Timer? _standbyIdleTimer;
  Timer? _throttledPublishTimer;
  Timer? _pendingCompletionTimer;
  int _activeSourceGeneration = 0;
  final Stopwatch _publishStopwatch = Stopwatch()..start();
  int _lastPublishMs = -1000;

  @visibleForTesting
  static bool detectIosSimulator({
    required bool isIOS,
    required Map<String, String> environment,
  }) {
    if (!isIOS) return false;
    return environment.containsKey('SIMULATOR_DEVICE_NAME') ||
        environment.containsKey('SIMULATOR_UDID') ||
        environment.containsKey('SIMULATOR_MODEL_IDENTIFIER');
  }

  @visibleForTesting
  static bool mpvBuildLacksIosAudioDriver(String mpvConfiguration) {
    if (mpvConfiguration.isEmpty) return false;
    final hasAudioUnit = mpvConfiguration.contains('-Daudiounit=enabled');
    final hasCoreAudio = mpvConfiguration.contains('-Dcoreaudio=enabled');
    final audioUnitDisabled =
        mpvConfiguration.contains('-Daudiounit=disabled');
    return audioUnitDisabled && !hasAudioUnit && !hasCoreAudio;
  }

  static bool get isIosSimulator => detectIosSimulator(
    isIOS: Platform.isIOS,
    environment: Platform.environment,
  );

  late Player _active;
  Player? _standby;

  PlaybackEngineSettings _settings;
  PlaybackEngineState _state = PlaybackEngineState.initial;
  PlaybackSource? _preloadedSource;
  PlaybackSource? _activeSource;
  PlaybackEngineError? _lastError;
  double _volume = 1;
  double _playbackRate = 1.0;
  String _appliedAudioFilter = '';
  bool _appliedLoudnessNorm = false;
  bool _disposed = false;
  int _transitionGeneration = 0;
  bool _isTransitioning = false;
  Future<void> _operations = Future.value();

  // While a crossfade is running, `_active`/`_standby` still refer to the
  // outgoing/incoming *players* (they only swap once the fade physically
  // finishes, since that's when it's safe to reuse the outgoing slot for
  // the next preload). But callers should see position/duration/source for
  // the incoming track from the moment the fade starts, not from whenever
  // the swap happens — otherwise `state` keeps reporting the outgoing
  // track's numbers for the entire crossfade window, which makes it look
  // like nothing has changed until the fade finishes. `_reportingPlayer`
  // and `_fadeOutgoingSource` let `_publishState()`/`_cancelTransition()`
  // report (and restore, on abort) the correct track independently of
  // when the underlying slot swap actually occurs.
  Player? _reportingPlayer;
  PlaybackSource? _fadeOutgoingSource;
  AudioDevice? _selectedAudioDevice;

  final _states = StreamController<PlaybackEngineState>.broadcast();
  final _completed = StreamController<void>.broadcast();
  final Map<Player, List<StreamSubscription<dynamic>>> _playerSubscriptions = {};

  MediaKitPlaybackEngine({
    PlaybackEngineSettings? settings,
    this._standbyIdleTimeout = defaultStandbyIdleTimeout,
    this._backBufferBytes = defaultBackBufferBytes,
  }) : _settings = settings ?? PlaybackEngineSettings() {
    MediaKit.ensureInitialized();
    
    log('[MediaKitPlaybackEngine]: initialized with settings: ${_settings.toString()}');
    
    _active = Player(configuration: _playerConfig);
    _attachPlayerListeners(_active);
    _appliedAudioFilter = buildAudioFilterString(_settings);
    _appliedLoudnessNorm = _settings.loudnessNormalizationEnabled;
    unawaited(
      _enqueue(() async {
        await _configureAudioOnlyPlayer(_active);
        if (_appliedAudioFilter.isNotEmpty) {
          await _applyAudioFiltersToPlayer(_active, _appliedAudioFilter);
        }
        if (_appliedLoudnessNorm) {
          await _applyLoudnessNormalizationToPlayer(_active, true);
        }
      }),
    );
  }

  @override
  PlaybackEngineSettings get settings => _settings;

  @override
  PlaybackEngineState get state => _state;

  @override
  Stream<PlaybackEngineState> get states => _states.stream;

  @override
  Stream<void> get completed => _completed.stream;

  @override
  Stream<List<AudioOutputDevice>> get outputDevices => WispAudioOutputInfo.outputDevices;

  @override
  Stream<AudioOutputDevice?> get activeOutputDevice => WispAudioOutputInfo.activeOutputDevice;

  Future<Player> _ensureStandbyPlayer() async {
    final existing = _standby;
    if (existing != null) return existing;
    final standby = Player(configuration: _playerConfig);
    _attachPlayerListeners(standby);
    await _configureAudioOnlyPlayer(standby);
    final selectedDevice = _selectedAudioDevice;
    if (selectedDevice != null) {
      await standby.setAudioDevice(selectedDevice);
    }
    if (_appliedAudioFilter.isNotEmpty) {
      await _applyAudioFiltersToPlayer(standby, _appliedAudioFilter);
    }
    if (_appliedLoudnessNorm) {
      await _applyLoudnessNormalizationToPlayer(standby, true);
    }
    if (_playbackRate != 1.0) {
      await standby.setRate(_playbackRate);
    }
    _standby = standby;
    return standby;
  }

  void _cancelStandbyIdleTimer() {
    _standbyIdleTimer?.cancel();
    _standbyIdleTimer = null;
  }

  void _scheduleStandbyIdleDisposal({Duration? delay}) {
    _cancelStandbyIdleTimer();
    if (_disposed ||
        _standby == null ||
        _preloadedSource != null ||
        _isTransitioning) {
      return;
    }
    final timeout = delay ??
        (_active.state.playing
            ? defaultActiveStandbyIdleTimeout
            : _standbyIdleTimeout);
    _standbyIdleTimer = Timer(timeout, () {
      _standbyIdleTimer = null;
      if (_disposed) return;
      unawaited(
        _enqueue(() async {
          if (_disposed ||
              _preloadedSource != null ||
              _isTransitioning ||
              _standby == null) {
            return;
          }
          await _standby!.stop();
          await _disposeStandbyPlayer();
          _publishState();
        }),
      );
    });
  }

  Future<void> _disposeStandbyPlayer() async {
    _cancelStandbyIdleTimer();
    final standby = _standby;
    if (standby == null) return;
    _standby = null;
    await _detachPlayerListeners(standby);
    await standby.dispose();
  }

  Future<void> _maybeDisposeStandbyPlayer() async {
    if (_settings.gaplessEnabled ||
        _settings.crossfadeEnabled ||
        _isTransitioning ||
        _standby == null) {
      return;
    }
    _preloadedSource = null;
    await _disposeStandbyPlayer();
  }

  @override
  Future<void> updateSettings(PlaybackEngineSettings settings) =>
      _enqueue(() async {
        _settings = settings;
        final nextFilter = buildAudioFilterString(settings);
        if (nextFilter != _appliedAudioFilter) {
          _appliedAudioFilter = nextFilter;
          await _applyAudioFiltersToPlayer(_active, nextFilter);
          final standby = _standby;
          if (standby != null) {
            await _applyAudioFiltersToPlayer(standby, nextFilter);
          }
        }
        if (settings.loudnessNormalizationEnabled != _appliedLoudnessNorm) {
          _appliedLoudnessNorm = settings.loudnessNormalizationEnabled;
          await _applyLoudnessNormalizationToPlayer(
            _active,
            _appliedLoudnessNorm,
          );
          final standby = _standby;
          if (standby != null) {
            await _applyLoudnessNormalizationToPlayer(
              standby,
              _appliedLoudnessNorm,
            );
          }
        }
        if (!settings.gaplessEnabled && !settings.crossfadeEnabled) {
          _preloadedSource = null;
          if (!_isTransitioning && _standby != null) {
            await _standby!.stop();
            await _disposeStandbyPlayer();
          }
        }
        _publishState();
      });

  void _cancelPendingCompletion({bool bumpGeneration = false}) {
    _pendingCompletionTimer?.cancel();
    _pendingCompletionTimer = null;
    if (bumpGeneration) {
      _activeSourceGeneration++;
    }
  }

  @override
  Future<void> loadCurrent(
    PlaybackSource source, {
    Duration position = Duration.zero,
    bool play = false,
  }) {
    _cancelTransition();
    return _enqueue(() async {
      try {
        _cancelPendingCompletion(bumpGeneration: true);
        _isTransitioning = false;
        _preloadedSource = null;
        _activeSource = source;
        _lastError = null;
        if (_standby != null) {
          await _standby!.stop();
          await _maybeDisposeStandbyPlayer();
        }
        await _applyBufferForSource(_active, source);
        await _active.open(
          _media(source, start: position > Duration.zero ? position : null),
          play: false,
        );
        await _active.setVolume(_volume * 100);
        if (_playbackRate != 1.0) {
          await _active.setRate(_playbackRate);
        }
        if (play) {
          _cancelStandbyIdleTimer();
          await _active.play();
        }
        if (_standby != null && _preloadedSource == null) {
          _scheduleStandbyIdleDisposal();
        }
        _publishState();
      } catch (error) {
        _publishFailure('loadCurrent', error);
        rethrow;
      }
    });
  }

  @override
  Future<void> preloadNext(PlaybackSource source) => _enqueue(() async {
        if (!_settings.gaplessEnabled && !_settings.crossfadeEnabled) return;
        _cancelStandbyIdleTimer();
        try {
          final standby = await _ensureStandbyPlayer();
          await _applyBufferForSource(standby, source);
          await standby.open(_media(source), play: false);
          await standby.setVolume(
            _settings.crossfadeEnabled ? 0 : _volume * 100,
          );
          if (_playbackRate != 1.0) {
            await standby.setRate(_playbackRate);
          }
          _preloadedSource = source;
          _lastError = null;
          _publishState();
        } catch (error) {
          _publishFailure('preloadNext', error);
          rethrow;
        }
      });

  @override
  Future<void> clearPreload() {
    _cancelTransition();
    return _enqueue(() async {
      _isTransitioning = false;
      _preloadedSource = null;
      if (_standby != null) {
        await _standby!.stop();
        await _maybeDisposeStandbyPlayer();
        _scheduleStandbyIdleDisposal();
      }
      _publishState();
    });
  }

  @override
  Future<void> transitionToPreloaded({bool play = true}) => _enqueue(() async {
        _cancelStandbyIdleTimer();
        final standby = _standby;
        if (_preloadedSource == null || standby == null) return;

        try {
          final shouldFade = _settings.crossfadeEnabled &&
              _settings.crossfadeDuration > Duration.zero &&
              _active.state.playing &&
              play;
          final incomingSource = _preloadedSource!;

          if (shouldFade) {
            // The fade is starting now: as far as callers are concerned the
            // incoming track is "current" from this instant, even though
            // internally we keep fading the outgoing player in the
            // background under the old `_active` reference until the fade
            // completes and the slots swap.
            _fadeOutgoingSource = _activeSource;
            _reportingPlayer = standby;
            _activeSource = incomingSource;
          }
          _lastError = null;
          _isTransitioning = shouldFade;
          _publishState();

          if (shouldFade) {
            if (!await _crossfade()) return;
          } else {
            await _active.stop();
            _swapSlots();
            await _active.setVolume(_volume * 100);
            if (play) await _active.play();
            _activeSource = incomingSource;
          }
          _preloadedSource = null;
          _isTransitioning = false;
          _reportingPlayer = null;
          _fadeOutgoingSource = null;
          await _maybeDisposeStandbyPlayer();
          _scheduleStandbyIdleDisposal();
          _publishState();
        } catch (error) {
          _isTransitioning = false;
          _reportingPlayer = null;
          _fadeOutgoingSource = null;
          await _maybeDisposeStandbyPlayer();
          _scheduleStandbyIdleDisposal();
          _publishFailure('transitionToPreloaded', error);
          rethrow;
        }
      });

  @override
  Future<void> play() => _enqueue(() async {
        _cancelStandbyIdleTimer();
        try {
          _lastError = null;
          await _active.play();
          _publishState();
        } catch (error) {
          _publishFailure('play', error);
          rethrow;
        }
      });

  @override
  Future<void> pause() {
    if (_isTransitioning && _fadeOutgoingSource != null) {
      // Paused mid-crossfade: commit the incoming track as active, stop the outgoing
      // track, and pause the incoming track so queue state stays aligned.
      _transitionGeneration++;
      final outgoing = _active;
      return _enqueue(() async {
        await outgoing.stop();
        _swapSlots();
        _isTransitioning = false;
        _reportingPlayer = null;
        _fadeOutgoingSource = null;
        _preloadedSource = null;
        await _active.setVolume(_volume * 100);
        await _active.pause();
        await _maybeDisposeStandbyPlayer();
        _scheduleStandbyIdleDisposal();
        _publishState();
      });
    }

    _cancelTransition();
    return _enqueue(() async {
      await _active.pause();
      await _maybeDisposeStandbyPlayer();
      _scheduleStandbyIdleDisposal();
      _publishState();
    });
  }

  @override
  Future<void> seek(Duration position) {
    if (_isTransitioning && _fadeOutgoingSource != null) {
      // Seeked mid-crossfade: commit the incoming track as active, stop the outgoing
      // track, and seek the incoming track.
      _transitionGeneration++;
      final outgoing = _active;
      return _enqueue(() async {
        await outgoing.stop();
        _swapSlots();
        _isTransitioning = false;
        _reportingPlayer = null;
        _fadeOutgoingSource = null;
        _preloadedSource = null;
        await _active.setVolume(_volume * 100);
        await _active.seek(position);
        await _maybeDisposeStandbyPlayer();
        _scheduleStandbyIdleDisposal();
        _publishState();
      });
    }

    _cancelTransition();
    return _enqueue(() async {
      await _active.seek(position);
      await _maybeDisposeStandbyPlayer();
      _scheduleStandbyIdleDisposal();
      _publishState();
    });
  }

  @override
  Future<void> setVolume(double volume) {
    _volume = volume.clamp(0, 1).toDouble();
    if (_isTransitioning) {
      _publishState();
      return Future.value();
    }
    return _enqueue(() async {
      final standby = _standby;
      await Future.wait([
        _active.setVolume(_volume * 100),
        if (standby != null &&
            _preloadedSource != null &&
            !_settings.crossfadeEnabled)
          standby.setVolume(_volume * 100),
      ]);
      _publishState();
    });
  }

  @override
  Future<void> setPlaybackRate(double rate) {
    final clamped = rate.isFinite
        ? rate.clamp(kMinPlaybackRate, kMaxPlaybackRate).toDouble()
        : 1.0;
    _playbackRate = clamped;
    return _enqueue(() async {
      final standby = _standby;
      // Keep pitch: false in PlayerConfiguration so mpv sets 'speed' directly
      // (preserving pitch via audio-pitch-correction) without touching 'af'.
      await Future.wait([
        _active.setRate(_playbackRate),
        if (standby != null) standby.setRate(_playbackRate),
      ]);
      _publishState();
    });
  }

  Future<void> _applyAudioFiltersToPlayer(
    Player player,
    String filterChain,
  ) async {
    try {
      final platform = player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty('af', filterChain);
      }
    } catch (error) {
      log('[MediaKitPlaybackEngine] Failed to set audio filters: $error');
    }
  }

  Future<void> _applyLoudnessNormalizationToPlayer(
    Player player,
    bool enabled,
  ) async {
    try {
      final platform = player.platform;
      if (platform is NativePlayer) {
        if (enabled) {
          await platform.setProperty('replaygain', 'track');
          await platform.setProperty('replaygain-clip', 'no');
          await platform.setProperty('replaygain-preamp', '0');
          await platform.setProperty('replaygain-fallback', '-3');
        } else {
          await platform.setProperty('replaygain', 'no');
          await platform.setProperty('replaygain-fallback', '0');
        }
      }
    } catch (error) {
      log(
        '[MediaKitPlaybackEngine] Failed to set loudness normalization: $error',
      );
    }
  }

  @override
  Future<void> setOutputDevice(String deviceId) => _enqueue(() async {
    log('[MediaKitPlaybackEngine] setOutputDevice: $deviceId');

    if (kDebugMode) {
      log('[MediaKitPlaybackEngine] _active.state.audioDevices: ${_active.state.audioDevices.map((d) => d.name).toList()}');

      unawaited((() async {
        final audioDevices = await (_active.platform as NativePlayer).getProperty('audio-device-list');
        log('[MediaKitPlaybackEngine] mpv inner state: $audioDevices');
      })());
    }

    if (Platform.isIOS) {
      log('[MediaKitPlaybackEngine] Output device switching is OS-managed on iOS; ignoring setOutputDevice($deviceId)');
      return;
    }

    String filteredDeviceId = deviceId;

    if (Platform.isWindows) {
      filteredDeviceId = "wasapi/${deviceId.split('.').last}";
    } else if (Platform.isMacOS && !deviceId.startsWith('coreaudio/')) {
      filteredDeviceId = 'coreaudio/$deviceId';
    }

    AudioDevice? device = _active.state.audioDevices
        .where((candidate) => candidate.name == filteredDeviceId)
        .firstOrNull;
    if (device == null && Platform.isMacOS) {
      device = _active.state.audioDevices
          .where(
            (candidate) =>
                candidate.name == deviceId ||
                candidate.name.endsWith('/$deviceId'),
          )
          .firstOrNull;
    }
    if (device == null) {
      throw ArgumentError.value(filteredDeviceId, 'deviceId', 'Unknown audio device');
    }
    _selectedAudioDevice = device;
    // Both slots must use the same route or a crossfade can split between
    // hardware outputs.
    await _active.setAudioDevice(device);
    if (_standby != null) {
      await _standby!.setAudioDevice(device);
    }
  });

  @override
  Future<void> stop() {
    _cancelTransition();
    return _enqueue(() async {
      _cancelPendingCompletion(bumpGeneration: true);
      _isTransitioning = false;
      _preloadedSource = null;
      _activeSource = null;
      final standby = _standby;
      await Future.wait([
        _active.stop(),
        if (standby != null) standby.stop(),
      ]);
      await _maybeDisposeStandbyPlayer();
      _scheduleStandbyIdleDisposal();
      _publishState();
    });
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _cancelStandbyIdleTimer();
    _throttledPublishTimer?.cancel();
    _throttledPublishTimer = null;
    _cancelPendingCompletion(bumpGeneration: true);
    _cancelTransition();
    await _operations.catchError((_) {});
    final players = _playerSubscriptions.keys.toList(growable: false);
    for (final player in players) {
      await _detachPlayerListeners(player);
    }
    final standby = _standby;
    _standby = null;
    await Future.wait([
      _active.dispose(),
      if (standby != null) standby.dispose(),
    ]);
    await _states.close();
    await _completed.close();
  }

  Future<bool> _crossfade() async {
    final outgoing = _active;
    final incoming = _standby;
    if (incoming == null) return false;
    await incoming.setVolume(0);
    final generation = ++_transitionGeneration;
    await incoming.play();

    const frame = Duration(milliseconds: 32);
    final frames = (_settings.crossfadeDuration.inMilliseconds /
            frame.inMilliseconds)
        .ceil()
        .clamp(1, 10000);
    final frameCount = frames.toInt();
    for (var frameIndex = 1; frameIndex <= frameCount; frameIndex++) {
      if (generation != _transitionGeneration || _disposed) {
        if (_fadeOutgoingSource != null) {
          return _abortCrossfade(outgoing, incoming);
        }
        return false;
      }
      final progress = frameIndex / frameCount;
      await Future.wait([
        outgoing.setVolume((1 - progress) * _volume * 100),
        incoming.setVolume(progress * _volume * 100),
      ]);
      if (frameIndex < frameCount) await Future<void>.delayed(frame);
    }
    if (generation != _transitionGeneration || _disposed) {
      if (_fadeOutgoingSource != null) {
        return _abortCrossfade(outgoing, incoming);
      }
      return false;
    }
    await outgoing.stop();
    _swapSlots();
    // `_active` now *is* the former incoming player, so the reporting
    // override is no longer needed — `_active` alone is accurate again.
    _reportingPlayer = null;
    _fadeOutgoingSource = null;
    await _active.setVolume(_volume * 100);
    return true;
  }

  void _cancelTransition() {
    _transitionGeneration++;
    _isTransitioning = false;
    if (_reportingPlayer != null) {
      // A fade was reporting the incoming track as active; since it's being
      // cancelled before the slots ever swapped, the outgoing track is
      // still the one genuinely playing (or about to be paused/stopped/
      // seeked by whichever command triggered this cancellation), so put
      // the reported source back.
      _reportingPlayer = null;
      _activeSource = _fadeOutgoingSource;
      _fadeOutgoingSource = null;
    }
  }

  Future<bool> _abortCrossfade(Player outgoing, Player incoming) async {
    // A command can invalidate a fade while its operation is still awaiting
    // a native volume update. Restore the source that remains active before
    // the queued command (pause, seek, stop, or load) is allowed to run.
    await Future.wait([
      outgoing.setVolume(_volume * 100),
      incoming.stop(),
    ]);
    _isTransitioning = false;
    _reportingPlayer = null;
    _activeSource = _fadeOutgoingSource ?? _activeSource;
    _fadeOutgoingSource = null;
    _publishState();
    return false;
  }

  void _swapSlots() {
    final standby = _standby;
    if (standby == null) return;
    _cancelPendingCompletion(bumpGeneration: true);
    final previous = _active;
    _active = standby;
    _standby = previous;
    _publishState();
  }

  static bool _isLoopbackHttpUri(Uri uri) {
    if (!uri.isScheme('http') && !uri.isScheme('https')) return false;
    final host = uri.host.toLowerCase();
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  Future<void> _configureAudioOnlyPlayer(Player player) async {
    try {
      final platform = player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty('vid', 'no');
        await platform.setProperty('audio-display', 'no');
        await platform.setProperty('sub', 'no');
        await platform.setProperty('vo', 'null');
        if (Platform.isIOS) {
          try {
            await platform.setProperty('audiounit-skip-session-management', 'yes');
          } catch (_) {}
          final mpvConfig = await platform.getProperty('mpv-configuration');
          if (mpvBuildLacksIosAudioDriver(mpvConfig) ||
              (mpvConfig.isEmpty && isIosSimulator)) {
            // media_kit_libs_ios_audio's iossimulator slice is compiled with
            // -Daudiounit=disabled -Dcoreaudio=disabled (no hardware AO drivers).
            // Select ao=null directly so mpv does not emit "Could not
            // open/initialize audio device -> no sound." and plays in real time.
            log(
              'libmpv iOS build has no hardware audio driver (-Daudiounit=disabled); '
              'selecting ao=null for silent real-time playback.',
            );
            await platform.setProperty('ao', 'null');
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _applyBufferForSource(Player player, PlaybackSource source) async {
    try {
      final isLocalFile = source.uri.isScheme('file');
      final isLoopbackProxy = _isLoopbackHttpUri(source.uri);
      final bufferBytes = isLocalFile
          ? 2 * 1024 * 1024
          : isLoopbackProxy
              ? (source.isLossless ? 4 * 1024 * 1024 : 3 * 1024 * 1024)
              : (source.isLossless ? 12 * 1024 * 1024 : 8 * 1024 * 1024);
      final backBytes = (isLocalFile || isLoopbackProxy)
          ? 1024 * 1024
          : _backBufferBytes;
      final platform = player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty('demuxer-max-bytes', bufferBytes.toString());
        await platform.setProperty(
          'demuxer-max-back-bytes',
          backBytes.toString(),
        );
        if (isLocalFile || isLoopbackProxy) {
          await platform.setProperty('cache-on-disk', 'no');
        }
      }
    } catch (_) {}
  }

  Media _media(PlaybackSource source, {Duration? start}) => Media(
    source.uri.isScheme('file') ? source.uri.toFilePath() : source.uri.toString(),
    httpHeaders: source.headers.isEmpty ? null : source.headers,
    start: start,
  );

  void _attachPlayerListeners(Player player) {
    final subs = <StreamSubscription<dynamic>>[];
    void publishIfReported() {
      if (!identical(player, _reportingPlayer ?? _active)) return;
      _publishState();
    }

    subs.add(player.stream.playing.listen((_) => publishIfReported()));
    subs.add(player.stream.buffering.listen((_) => publishIfReported()));
    subs.add(player.stream.position.listen((_) {
      if (!identical(player, _reportingPlayer ?? _active)) return;
      _scheduleThrottledStatePublish();
    }));
    subs.add(player.stream.buffer.listen((_) {
      if (!identical(player, _reportingPlayer ?? _active)) return;
      _scheduleThrottledStatePublish();
    }));
    subs.add(player.stream.duration.listen((_) => publishIfReported()));
    subs.add(player.stream.log.listen((entry) {
      if (entry.prefix == 'ao' || entry.prefix.startsWith('ao/')) {
        log('mpv [${entry.prefix}] (${entry.level}): ${entry.text}');
      }
    }));
    subs.add(player.stream.completed.listen((didComplete) {
      if (!didComplete ||
          !identical(player, _active) ||
          _disposed ||
          _lastError != null) {
        return;
      }
      if (player.state.position < const Duration(milliseconds: 500)) {
        _cancelPendingCompletion();
        final generation = _activeSourceGeneration;
        _pendingCompletionTimer = Timer(const Duration(milliseconds: 25), () {
          _pendingCompletionTimer = null;
          if (_disposed ||
              !identical(player, _active) ||
              _activeSourceGeneration != generation ||
              _lastError != null) {
            return;
          }
          _completed.add(null);
        });
        return;
      }
      _completed.add(null);
    }));
    subs.add(player.stream.error.listen((error) {
      if (identical(player, _active)) {
        _cancelPendingCompletion();
        _publishFailure('nativePlayback', error);
      }
    }));
    _playerSubscriptions[player] = subs;
  }

  Future<void> _detachPlayerListeners(Player player) async {
    final subs = _playerSubscriptions.remove(player);
    if (subs == null) return;
    for (final subscription in subs) {
      await subscription.cancel();
    }
  }

  void _publishFailure(String operation, Object error) {
    _lastError = PlaybackEngineError(
      operation: operation,
      message: error.toString(),
      cause: error,
    );
    _publishState();
  }

  void _scheduleThrottledStatePublish() {
    if (_disposed) return;
    final nowMs = _publishStopwatch.elapsedMilliseconds;
    final elapsed = nowMs - _lastPublishMs;
    if (elapsed >= _positionPublishInterval.inMilliseconds) {
      _throttledPublishTimer?.cancel();
      _throttledPublishTimer = null;
      _publishState();
      return;
    }
    if (_throttledPublishTimer != null) return;
    final remainingMs = _positionPublishInterval.inMilliseconds - elapsed;
    _throttledPublishTimer = Timer(Duration(milliseconds: remainingMs), () {
      _throttledPublishTimer = null;
      _publishState();
    });
  }

  void _publishState() {
    if (_disposed) return;
    _throttledPublishTimer?.cancel();
    _throttledPublishTimer = null;
    _lastPublishMs = _publishStopwatch.elapsedMilliseconds;
    // During a crossfade this is the incoming player, so position/duration/
    // isPlaying line up with `_activeSource` (also already flipped to the
    // incoming track) instead of lagging behind until the slots swap.
    final reportingPlayer = _reportingPlayer ?? _active;
    final nextState = PlaybackEngineState(
      isPlaying: reportingPlayer.state.playing,
      isBuffering: reportingPlayer.state.buffering,
      position: reportingPlayer.state.position,
      bufferedPosition: reportingPlayer.state.buffer,
      duration: _reportedDuration(reportingPlayer),
      volume: _volume,
      playbackRate: _playbackRate,
      source: _activeSource,
      preloadedSource: _preloadedSource,
      isTransitioning: _isTransitioning,
      audioBitrate: reportingPlayer.state.audioBitrate,
      audioSampleRate: reportingPlayer.state.audioParams.sampleRate,
      error: _lastError,
    );
    if (nextState == _state) return;
    _state = nextState;
    _states.add(nextState);
  }

  Duration _reportedDuration(Player player) {
    final expected = _activeSource?.expectedDuration;
    if (expected != null && expected > Duration.zero) {
      return expected;
    }
    return player.state.duration;
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _operations.then((_) {
      if (_disposed) throw StateError('Playback engine has been disposed');
      return action();
    });
    _operations = next.catchError((_) {});
    return next;
  }
}