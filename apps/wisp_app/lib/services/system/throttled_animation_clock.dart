// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter/foundation.dart';

/// A single shared, timer-driven [Listenable] used to batch and rate-limit
/// ambient playback animations (waveform, word-fill lyrics, marquee, progress
/// bar, rotating cover) without keeping Flutter's VSYNC scheduler waking up at
/// 60/120/144+ Hz.
///
/// The underlying periodic timer automatically starts when the first listener
/// attaches and cancels immediately when the last listener detaches, ensuring
/// zero idle wakeups when nothing is animating or when widgets are frozen.
class ThrottledAnimationClock extends ChangeNotifier {
  ThrottledAnimationClock._({int initialFps = defaultFps})
    : _defaultFps = initialFps,
      _fps = initialFps;

  static final ThrottledAnimationClock instance = ThrottledAnimationClock._();

  /// Dedicated shared clock enforcing a hard 60 FPS ceiling for ambient
  /// widgets (e.g., [PlayingWaveform]) when focused throttling is disabled.
  static final ThrottledAnimationClock cap60 =
      ThrottledAnimationClock._(initialFps: maxFps);

  static const int defaultFps = 30;
  static const int minFps = 5;
  static const int maxFps = 60;

  final int _defaultFps;
  final Stopwatch _stopwatch = Stopwatch();
  Timer? _timer;
  int _fps;
  int _frameCount = 0;

  /// Current target frame rate in frames per second.
  int get fps => _fps;

  /// Monotonically increasing tick counter incremented on each timer wakeup.
  int get frameCount => _frameCount;

  /// Elapsed time since the clock started running.
  Duration get elapsed => _stopwatch.elapsed;

  /// Whether the periodic timer is currently active.
  @visibleForTesting
  bool get isRunning => _timer?.isActive ?? false;

  /// Updates the clock frame rate live. If listeners are attached, the timer
  /// is rescheduled immediately at the new cadence.
  void setFps(int fps) {
    final clamped = fps.clamp(minFps, maxFps);
    if (clamped == _fps) return;
    _fps = clamped;
    if (_timer != null) {
      _restartTimer();
    }
  }

  void _ensureRunning() {
    if (_timer != null) return;
    if (!_stopwatch.isRunning) {
      _stopwatch.start();
    }
    _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    final intervalUs = (1000000 / _fps).round().clamp(1000, 1000000);
    _timer = Timer.periodic(Duration(microseconds: intervalUs), (_) {
      _frameCount++;
      notifyListeners();
    });
  }

  void _stopIfIdle() {
    if (hasListeners) return;
    _timer?.cancel();
    _timer = null;
    _stopwatch.stop();
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _ensureRunning();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _stopIfIdle();
  }

  /// Resets internal state between unit tests.
  @visibleForTesting
  void resetForTesting() {
    _timer?.cancel();
    _timer = null;
    _stopwatch
      ..stop()
      ..reset();
    _fps = _defaultFps;
    _frameCount = 0;
  }
}
