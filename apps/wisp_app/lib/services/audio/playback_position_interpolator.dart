// Copyright © 2026 wizeshi

/// Monotonic, phase-locked playback position interpolator.
///
/// Prevents karaoke lyrics and high-frequency UI consumers from flickering
/// backward due to:
/// 1. Non-position engine events (buffer, volume, bitrate, preload) re-sending
///    a stale position sample and resetting the interpolation stopwatch.
/// 2. Audio backend timestamp jitter arriving slightly behind the smoothly
///    extrapolated playhead.
///
/// When a sample arrives slightly behind the predicted position (within
/// [seekThresholdMs]), the playhead holds monotonic at the predicted position
/// and gently trims its advance rate (`0.85–0.98×`) to absorb real clock drift
/// over ~1 second. Larger discontinuities (`|delta| > seekThresholdMs`) and
/// [forcePosition] calls snap immediately.
class PlaybackPositionInterpolator {
  PlaybackPositionInterpolator({
    int Function()? nowMicroseconds,
    this.seekThresholdMs = 350,
    this.deadbandMs = 15,
    this.maxExtrapolationMs = 5000,
  }) : _nowMicroseconds = nowMicroseconds ?? _defaultStopwatchClock();

  final int Function() _nowMicroseconds;
  final int seekThresholdMs;
  final int deadbandMs;
  final int maxExtrapolationMs;

  Duration _lastRawPosition = Duration.zero;
  Duration _anchorPosition = Duration.zero;
  double _rateScale = 1.0;
  double _playbackSpeed = 1.0;
  bool _hasPosition = false;
  bool _isRunning = false;
  int _anchorWallUs = 0;

  static int Function() _defaultStopwatchClock() {
    final sw = Stopwatch()..start();
    return () => sw.elapsedMicroseconds;
  }

  Duration get lastRawPosition => _lastRawPosition;
  double get rateScale => _rateScale;
  double get playbackSpeed => _playbackSpeed;
  bool get isRunning => _isRunning;

  void _resetWall() {
    _anchorWallUs = _nowMicroseconds();
  }

  Duration current({
    required bool isPlaying,
    required bool isBuffering,
    Duration maxDuration = Duration.zero,
  }) {
    if (!_hasPosition) return Duration.zero;
    if (!isPlaying || isBuffering || !_isRunning) {
      return _anchorPosition;
    }

    final rawElapsedUs = _nowMicroseconds() - _anchorWallUs;
    final maxUs = maxExtrapolationMs * 1000;
    final elapsedUs = rawElapsedUs < 0
        ? 0
        : (rawElapsedUs > maxUs ? maxUs : rawElapsedUs);
    final scaledUs = (elapsedUs * _playbackSpeed * _rateScale).round();

    var predicted = _anchorPosition + Duration(microseconds: scaledUs);
    if (maxDuration > Duration.zero && predicted > maxDuration) {
      predicted = maxDuration;
    }
    return predicted;
  }

  /// Records a position sample from the playback engine.
  ///
  /// Returns `false` if the sample was an unchanged duplicate received during
  /// continuous playback (so callers can skip resetting timers or extra work).
  bool onEnginePosition(
    Duration position, {
    required bool isPlaying,
    required bool isBuffering,
    Duration maxDuration = Duration.zero,
  }) {
    final active = isPlaying && !isBuffering;
    if (active && _isRunning && _hasPosition && position == _lastRawPosition) {
      return false;
    }

    final predicted = current(
      isPlaying: isPlaying,
      isBuffering: isBuffering,
      maxDuration: maxDuration,
    );
    final hadPosition = _hasPosition;
    _lastRawPosition = position;
    _hasPosition = true;

    if (!active || !_isRunning || !hadPosition) {
      _anchorPosition = position;
      _rateScale = 1.0;
      _resetWall();
      return true;
    }

    final deltaMs = position.inMilliseconds - predicted.inMilliseconds;
    if (deltaMs.abs() > seekThresholdMs || deltaMs >= 0) {
      _anchorPosition = position;
      _rateScale = 1.0;
      _resetWall();
    } else {
      // Slightly behind prediction: hold monotonic and gently trim advance rate.
      _anchorPosition = predicted;
      _resetWall();
      _rateScale = deltaMs >= -deadbandMs
          ? 1.0
          : (1.0 + (deltaMs / 1000.0)).clamp(0.85, 0.98);
    }
    return true;
  }

  /// Unconditionally snaps the playhead (used for explicit seeks and loads).
  void forcePosition(
    Duration position, {
    required bool isPlaying,
    required bool isBuffering,
  }) {
    _lastRawPosition = position;
    _anchorPosition = position;
    _rateScale = 1.0;
    _hasPosition = true;
    _isRunning = isPlaying && !isBuffering;
    _resetWall();
  }

  /// Updates running state without snapping backward on pause/buffering.
  void setPlayingState({
    required bool isPlaying,
    required bool isBuffering,
    Duration maxDuration = Duration.zero,
  }) {
    final shouldRun = isPlaying && !isBuffering;
    if (shouldRun && !_isRunning) {
      _isRunning = true;
      _rateScale = 1.0;
      _resetWall();
    } else if (!shouldRun && _isRunning) {
      _anchorPosition = current(
        isPlaying: true,
        isBuffering: false,
        maxDuration: maxDuration,
      );
      _isRunning = false;
      _rateScale = 1.0;
      _resetWall();
    }
  }

  /// Re-anchors the playhead BEFORE applying [speed] so already-elapsed time
  /// is never retroactively scaled by the new speed.
  void setPlaybackSpeed(
    double speed, {
    required bool isPlaying,
    required bool isBuffering,
    Duration maxDuration = Duration.zero,
  }) {
    final nowPos = current(
      isPlaying: isPlaying,
      isBuffering: isBuffering,
      maxDuration: maxDuration,
    );
    _playbackSpeed = speed;
    if (_hasPosition) {
      _anchorPosition = nowPos;
      _lastRawPosition = nowPos;
    }
    _rateScale = 1.0;
    _isRunning = isPlaying && !isBuffering;
    _resetWall();
  }
}
