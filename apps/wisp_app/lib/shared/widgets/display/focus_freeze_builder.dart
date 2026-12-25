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
  Widget? _cached;
  bool _hasPending = false;
  late T _pendingValue;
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
    _pendingValue = widget.value;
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
      // Regained focus: rebuild immediately so we catch up to the latest value.
      setState(() {});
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
    final nowUs = ThrottledAnimationClock.instance.elapsed.inMicroseconds;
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
      if (_isFullyFrozen) {
        _pendingValue = widget.value;
        _hasPending = true;
        _detachClock();
        return cached;
      }

      final throttleFps = _activeThrottleFps;
      if (throttleFps != null) {
        final nowUs = ThrottledAnimationClock.instance.elapsed.inMicroseconds;
        final intervalUs = (1000000 / throttleFps).round();
        final valueChanged = !_hasPending || _pendingValue != widget.value;
        if (nowUs - _lastEmitUs < intervalUs) {
          _pendingValue = widget.value;
          _hasPending = valueChanged || _hasPending;
          if (_hasPending) {
            _attachClock();
          }
          return cached;
        }
      }
    }

    _hasPending = false;
    _pendingValue = widget.value;
    _detachClock();
    _lastEmitUs = ThrottledAnimationClock.instance.elapsed.inMicroseconds;
    final built = widget.builder(context, widget.value);
    _cached = built;
    return built;
  }
}
