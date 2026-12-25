// Copyright © 2026 wizeshi

import 'package:flutter/widgets.dart';

import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';

/// Freezes or throttles a fast-changing, value-driven part of the UI while the
/// app or window is unfocused (and optionally while focused).
///
/// Whenever a rebuild is skipped, [FocusFreezeBuilder] returns the exact same
/// cached widget instance so Flutter treats the child subtree as a no-op and
/// skips layout/paint work entirely. When throttling is active, updates flush
/// on ticks from the shared [ThrottledAnimationClock].
class FocusFreezeBuilder<T> extends StatefulWidget {
  const FocusFreezeBuilder({
    super.key,
    required this.value,
    required this.builder,
    this.freezeWhenUnfocused = true,
    this.throttledFps,
    this.throttleWhenFocused = false,
    this.focusedThrottledFps,
  });

  /// The latest value driving this part of the UI.
  final T value;

  /// Builds the actual (potentially expensive) widget for [value].
  final Widget Function(BuildContext context, T value) builder;

  /// Whether unfocused behavior (freeze or [throttledFps]) applies. Defaults to
  /// `true` for backwards compatibility.
  final bool freezeWhenUnfocused;

  /// Optional frame-rate cap while unfocused (`null` or `<= 0` = full freeze
  /// when [freezeWhenUnfocused] is `true`).
  final int? throttledFps;

  /// Whether to also rate-limit rebuilds while focused.
  final bool throttleWhenFocused;

  /// Optional explicit FPS cap while focused. Falls back to [throttledFps] when
  /// [throttleWhenFocused] is `true`.
  final int? focusedThrottledFps;

  @override
  State<FocusFreezeBuilder<T>> createState() => _FocusFreezeBuilderState<T>();
}

class _FocusFreezeBuilderState<T> extends State<FocusFreezeBuilder<T>> {
  // Never-stopped monotonic clock so throttle cadence stays accurate even when
  // ThrottledAnimationClock is stopped between idle intervals.
  static final Stopwatch _monotonicClock = Stopwatch()..start();

  Widget? _cached;
  bool _hasPending = false;
  T? _lastEmittedValue;
  bool _hasEmitted = false;
  int _lastEmitUs = 0;
  bool _listeningToClock = false;

  bool get _isFocused => AppFocusService.instance.isFocused.value;

  int? get _activeThrottleFps {
    if (_isFocused) {
      if (!widget.throttleWhenFocused) return null;
      final fps = widget.focusedThrottledFps ?? widget.throttledFps;
      return (fps != null && fps > 0) ? fps : null;
    }
    if (!widget.freezeWhenUnfocused) return null;
    final fps = widget.throttledFps;
    return (fps != null && fps > 0) ? fps : null;
  }

  bool get _isFullyFrozen =>
      !_isFocused &&
      widget.freezeWhenUnfocused &&
      (widget.throttledFps == null || widget.throttledFps! <= 0);

  @override
  void initState() {
    super.initState();
    AppFocusService.instance.isFocused.addListener(_handleFocusChanged);
  }

  @override
  void dispose() {
    _detachClock();
    AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
    super.dispose();
  }

  void _attachClock() {
    if (_listeningToClock) return;
    _listeningToClock = true;
    ThrottledAnimationClock.instance.addListener(_handleClockTick);
  }

  void _detachClock() {
    if (!_listeningToClock) return;
    _listeningToClock = false;
    ThrottledAnimationClock.instance.removeListener(_handleClockTick);
  }

  void _handleFocusChanged() {
    if (!mounted) return;
    if (_isFocused) {
      if (_activeThrottleFps == null) {
        _detachClock();
      }
      // Regained focus: rebuild only if updates were deferred while unfocused.
      if (_hasPending) {
        setState(() {});
      }
    } else if (_isFullyFrozen) {
      _detachClock();
    }
  }

  void _handleClockTick() {
    if (!mounted) return;
    if (!_hasPending || _isFullyFrozen) {
      _detachClock();
      return;
    }
    final fps = _activeThrottleFps;
    if (fps == null) {
      _detachClock();
      setState(() {});
      return;
    }
    final nowUs = _monotonicClock.elapsedMicroseconds;
    final intervalUs = (1000000 / fps).round();
    if (fps == ThrottledAnimationClock.instance.fps ||
        nowUs - _lastEmitUs >= intervalUs) {
      _lastEmitUs = nowUs - intervalUs;
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final cached = _cached;
    if (cached != null) {
      final valueChanged = !_hasEmitted || _lastEmittedValue != widget.value;
      if (_isFullyFrozen) {
        if (valueChanged) {
          _hasPending = true;
        }
        _detachClock();
        return cached;
      }

      final throttleFps = _activeThrottleFps;
      if (throttleFps != null) {
        final nowUs = _monotonicClock.elapsedMicroseconds;
        final intervalUs = (1000000 / throttleFps).round();
        if (nowUs - _lastEmitUs < intervalUs) {
          _hasPending = _hasPending || valueChanged;
          if (_hasPending) {
            _attachClock();
          }
          return cached;
        }
        if (!valueChanged && !_hasPending) {
          _detachClock();
          return cached;
        }
      }
    }

    _hasPending = false;
    _hasEmitted = true;
    _lastEmittedValue = widget.value;
    _detachClock();
    _lastEmitUs = _monotonicClock.elapsedMicroseconds;
    final built = RepaintBoundary(child: widget.builder(context, widget.value));
    _cached = built;
    return built;
  }
}
