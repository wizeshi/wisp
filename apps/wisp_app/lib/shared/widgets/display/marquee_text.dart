// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';

class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.text,
    required this.style,
    this.builder,
    this.gap = 24.0,
    this.scrollSpeed = 40.0,
    this.pauseDuration = const Duration(seconds: 3),
    this.pauseWhenUnfocused,
  });

  final String text;
  final TextStyle style;
  final Widget Function(BuildContext context, TextStyle style)? builder;
  final double gap;
  final double scrollSpeed;
  final Duration pauseDuration;
  final bool? pauseWhenUnfocused;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this)
    ..addStatusListener(_handleAnimationStatus);
  final ValueNotifier<double> _scrollOffsetNotifier = ValueNotifier<double>(0);

  Timer? _pauseTimer;
  double _viewportWidth = 0;
  double _textWidth = 0;
  double _textHeight = 0;
  double _pendingViewportWidth = 0;
  double _pendingTextWidth = 0;
  double _pendingTextHeight = 0;
  bool _pendingHasOverflow = false;
  bool _hasOverflow = false;
  bool _metricsUpdateScheduled = false;
  bool _focusListenerAttached = false;
  bool _listeningToClock = false;
  int _lastClockUs = 0;
  bool _isHolding = false;
  bool _effectivePauseWhenUnfocused = true;
  BackgroundWidgetBehavior _backgroundBehavior = BackgroundWidgetBehavior.pause;
  bool _throttleFocused = false;
  bool _tickerEnabled = true;

  String? _cachedText;
  TextStyle? _cachedStyle;
  TextDirection? _cachedDirection;
  TextScaler? _cachedScaler;
  TextHeightBehavior? _cachedHeightBehavior;
  double _cachedMeasuredWidth = 0;
  double _cachedMeasuredHeight = 0;

  bool get _canAnimate => _hasOverflow && mounted && _tickerEnabled;

  bool _resolvePauseWhenUnfocused() {
    final explicit = widget.pauseWhenUnfocused;
    if (explicit != null) return explicit;
    if (!mounted) return _effectivePauseWhenUnfocused;
    try {
      return context.read<PreferencesProvider>().pausedBackgroundWidgetsEnabled
          .contains(PausedBackgroundWidget.marqueeText);
    } catch (_) {
      return true;
    }
  }

  bool get _shouldPauseForFocus =>
      _effectivePauseWhenUnfocused &&
      _backgroundBehavior == BackgroundWidgetBehavior.pause &&
      !AppFocusService.instance.isFocused.value;

  bool get _shouldThrottle {
    if (AppFocusService.instance.isFocused.value) {
      return _throttleFocused;
    }
    return _effectivePauseWhenUnfocused &&
        _backgroundBehavior == BackgroundWidgetBehavior.throttle;
  }

  @override
  void initState() {
    super.initState();
    _effectivePauseWhenUnfocused = widget.pauseWhenUnfocused ?? true;
    _controller.addListener(_syncOffsetFromController);
    _attachFocusListenerIfNeeded();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (tickerEnabled != _tickerEnabled) {
      _tickerEnabled = tickerEnabled;
      _applyFocusState();
    }
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);

    final nextPause = _resolvePauseWhenUnfocused();
    if (nextPause != _effectivePauseWhenUnfocused ||
        oldWidget.pauseWhenUnfocused != widget.pauseWhenUnfocused) {
      _effectivePauseWhenUnfocused = nextPause;
      _attachFocusListenerIfNeeded();
      _applyFocusState();
    }

    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _resetAnimationState();
    }
  }

  @override
  void dispose() {
    if (_focusListenerAttached) {
      AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
    }
    _detachClock();
    _pauseTimer?.cancel();
    _controller
      ..removeListener(_syncOffsetFromController)
      ..removeStatusListener(_handleAnimationStatus)
      ..dispose();
    _scrollOffsetNotifier.dispose();
    super.dispose();
  }

  void _syncOffsetFromController() {
    if (_listeningToClock) return;
    final singleWidth = _textWidth + widget.gap;
    _scrollOffsetNotifier.value = _controller.value * singleWidth;
  }

  void _attachClock() {
    if (_listeningToClock) return;
    _listeningToClock = true;
    _lastClockUs = ThrottledAnimationClock.instance.elapsed.inMicroseconds;
    ThrottledAnimationClock.instance.addListener(_onClockTick);
  }

  void _detachClock() {
    if (!_listeningToClock) return;
    _listeningToClock = false;
    ThrottledAnimationClock.instance.removeListener(_onClockTick);
  }

  void _onClockTick() {
    if (!mounted || !_canAnimate || _shouldPauseForFocus || _isHolding) {
      _detachClock();
      return;
    }
    final nowUs = ThrottledAnimationClock.instance.elapsed.inMicroseconds;
    final dtSec = ((nowUs - _lastClockUs) / 1000000.0).clamp(0.0, 0.25);
    _lastClockUs = nowUs;
    final singleWidth = _textWidth + widget.gap;
    if (singleWidth <= 0) return;

    final nextOffset = _scrollOffsetNotifier.value + dtSec * widget.scrollSpeed;
    if (nextOffset >= singleWidth) {
      _scrollOffsetNotifier.value = 0;
      _controller.value = 0;
      _detachClock();
      _startHoldPhase();
    } else if ((nextOffset - _scrollOffsetNotifier.value).abs() >= 0.5) {
      _scrollOffsetNotifier.value = nextOffset;
      _controller.value = (nextOffset / singleWidth).clamp(0.0, 1.0);
    }
  }

  void _attachFocusListenerIfNeeded() {
    if (_effectivePauseWhenUnfocused) {
      if (!_focusListenerAttached) {
        AppFocusService.instance.isFocused.addListener(_handleFocusChanged);
        _focusListenerAttached = true;
      }
    } else if (_focusListenerAttached) {
      AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
      _focusListenerAttached = false;
    }
  }

  void _handleFocusChanged() {
    _applyFocusState();
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _controller.value = 0.0;
      _scrollOffsetNotifier.value = 0.0;
      _startHoldPhase();
    }
  }

  void _applyFocusState() {
    if (!mounted) return;

    if (!_tickerEnabled || _shouldPauseForFocus) {
      _pauseTimer?.cancel();
      _pauseTimer = null;
      _detachClock();
      if (_controller.isAnimating) {
        _controller.stop(canceled: false);
      }
      return;
    }

    if (_isHolding) {
      if (_pauseTimer == null || !_pauseTimer!.isActive) {
        _startHoldPhase();
      }
    } else if (_canAnimate) {
      _startScrolling();
    }
  }

  void _startHoldPhase() {
    if (!mounted) return;
    _isHolding = true;
    _detachClock();
    _pauseTimer?.cancel();

    if (!_canAnimate || _shouldPauseForFocus) return;

    _pauseTimer = Timer(widget.pauseDuration, () {
      if (!mounted) return;
      _isHolding = false;
      _pauseTimer = null;
      _startScrolling();
    });
  }

  void _startScrolling() {
    if (!_canAnimate || _shouldPauseForFocus || _isHolding) return;

    if (_shouldThrottle) {
      if (_controller.isAnimating) {
        _controller.stop(canceled: false);
      }
      _attachClock();
      return;
    }

    _detachClock();
    final distance = _textWidth + widget.gap;
    final durationMs = (distance / widget.scrollSpeed * 1000).round();
    _controller.duration = Duration(
      milliseconds: durationMs < 1 ? 1 : durationMs,
    );
    if (!_controller.isAnimating) {
      _controller.forward(from: _controller.value);
    }
  }

  void _resetAnimationState() {
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _detachClock();
    _isHolding = false;
    _controller
      ..stop(canceled: false)
      ..value = 0;
    _scrollOffsetNotifier.value = 0;
  }

  void _scheduleMetricsUpdate({
    required double viewportWidth,
    required double textWidth,
    required double textHeight,
    required bool hasOverflow,
  }) {
    final unchanged =
        _viewportWidth == viewportWidth &&
        _textWidth == textWidth &&
        _textHeight == textHeight &&
        _hasOverflow == hasOverflow;
    if (unchanged) return;

    _pendingViewportWidth = viewportWidth;
    _pendingTextWidth = textWidth;
    _pendingTextHeight = textHeight;
    _pendingHasOverflow = hasOverflow;

    if (_metricsUpdateScheduled) return;

    _metricsUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _metricsUpdateScheduled = false;
      if (!mounted) return;

      final changed =
          _viewportWidth != _pendingViewportWidth ||
          _textWidth != _pendingTextWidth ||
          _textHeight != _pendingTextHeight ||
          _hasOverflow != _pendingHasOverflow;
      if (!changed) return;

      final overflowChanged = _hasOverflow != _pendingHasOverflow;
      _viewportWidth = _pendingViewportWidth;
      _textWidth = _pendingTextWidth;
      _textHeight = _pendingTextHeight;
      _hasOverflow = _pendingHasOverflow;

      _resetAnimationState();
      if (overflowChanged) {
        setState(() {});
      }
      _startHoldPhase();
    });
  }

  Widget _buildTextChild(BuildContext context, TextStyle effectiveStyle) {
    if (widget.builder != null) {
      return widget.builder!(context, effectiveStyle);
    }
    return Text(
      widget.text,
      maxLines: 1,
      overflow: TextOverflow.visible,
      softWrap: false,
      style: effectiveStyle,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool nextPause = widget.pauseWhenUnfocused ?? true;
    BackgroundWidgetBehavior nextBehavior = _backgroundBehavior;
    bool nextThrottleFocused = _throttleFocused;
    try {
      final prefState = context.select<
        PreferencesProvider,
        ({
          bool checked,
          BackgroundWidgetBehavior behavior,
          bool throttleFocused,
        })
      >(
        (prefs) => (
          checked: prefs.pausedBackgroundWidgetsEnabled.contains(
            PausedBackgroundWidget.marqueeText,
          ),
          behavior: prefs.backgroundWidgetBehavior,
          throttleFocused: prefs.throttleFocusedPlaybackAnimations,
        ),
      );
      if (widget.pauseWhenUnfocused == null) {
        nextPause = prefState.checked;
      }
      nextBehavior = prefState.behavior;
      nextThrottleFocused = prefState.throttleFocused;
    } catch (_) {}
    if (nextPause != _effectivePauseWhenUnfocused ||
        nextBehavior != _backgroundBehavior ||
        nextThrottleFocused != _throttleFocused) {
      _effectivePauseWhenUnfocused = nextPause;
      _backgroundBehavior = nextBehavior;
      _throttleFocused = nextThrottleFocused;
      _attachFocusListenerIfNeeded();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyFocusState();
      });
    }

    final defaultTextStyle = DefaultTextStyle.of(context);
    var effectiveStyle = widget.style;
    if (effectiveStyle.inherit) {
      effectiveStyle = defaultTextStyle.style.merge(effectiveStyle);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final textDirection = Directionality.of(context);
        final textScaler = MediaQuery.textScalerOf(context);
        final heightBehavior = defaultTextStyle.textHeightBehavior;

        final double textWidth;
        final double textHeight;
        if (_cachedText == widget.text &&
            _cachedStyle == effectiveStyle &&
            _cachedDirection == textDirection &&
            _cachedScaler == textScaler &&
            _cachedHeightBehavior == heightBehavior) {
          textWidth = _cachedMeasuredWidth;
          textHeight = _cachedMeasuredHeight;
        } else {
          final textPainter = TextPainter(
            text: TextSpan(text: widget.text, style: effectiveStyle),
            maxLines: 1,
            textDirection: textDirection,
            textScaler: textScaler,
            textHeightBehavior: heightBehavior,
          )..layout();

          textWidth = textPainter.width;
          textHeight = textPainter.height;
          textPainter.dispose();

          _cachedText = widget.text;
          _cachedStyle = effectiveStyle;
          _cachedDirection = textDirection;
          _cachedScaler = textScaler;
          _cachedHeightBehavior = heightBehavior;
          _cachedMeasuredWidth = textWidth;
          _cachedMeasuredHeight = textHeight;
        }

        final viewportWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : textWidth;
        final hasOverflow =
            constraints.hasBoundedWidth && textWidth > viewportWidth;

        _scheduleMetricsUpdate(
          viewportWidth: viewportWidth,
          textWidth: textWidth,
          textHeight: textHeight,
          hasOverflow: hasOverflow,
        );

        final textChild = _buildTextChild(context, effectiveStyle);

        if (!hasOverflow) {
          return textChild;
        }

        // Keep SizedBox and ClipRect outside the per-frame listener so only
        // the Transform layer offset updates while scrolling.
        return RepaintBoundary(
          child: SizedBox(
            width: viewportWidth,
            height: textHeight,
            child: ClipRect(
              clipper: const _HorizontalMarqueeClipper(),
              child: AnimatedBuilder(
                animation: _scrollOffsetNotifier,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(-_scrollOffsetNotifier.value, 0),
                    child: child,
                  );
                },
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: 0,
                  maxWidth: double.infinity,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      textChild,
                      SizedBox(width: widget.gap),
                      textChild,
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HorizontalMarqueeClipper extends CustomClipper<Rect> {
  const _HorizontalMarqueeClipper();

  static const double _verticalPadding = 8.0;

  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(
      0,
      -_verticalPadding,
      size.width,
      size.height + (_verticalPadding * 2),
    );
  }

  @override
  bool shouldReclip(covariant _HorizontalMarqueeClipper oldClipper) => false;
}
