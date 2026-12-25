// Copyright © 2026 wizeshi

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';

class PlayingWaveform extends StatefulWidget {
  final Color color;
  final double size;
  final Duration period;
  final bool active;

  const PlayingWaveform({
    super.key,
    required this.color,
    this.size = 16,
    this.period = const Duration(milliseconds: 900),
    this.active = true,
  });

  @override
  State<PlayingWaveform> createState() => _PlayingWaveformState();
}

class _PlayingWaveformState extends State<PlayingWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  bool _freezeWhenUnfocused = false;
  BackgroundWidgetBehavior _backgroundBehavior = BackgroundWidgetBehavior.pause;
  bool _throttleFocused = false;
  bool _useThrottledClock = false;
  bool _tickerEnabled = true;

  static const _minHeightFactor = 0.25;
  static const _maxHeightFactor = 0.875;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.period);
    if (widget.active) {
      _controller.repeat();
    }
    AppFocusService.instance.isFocused.addListener(_handleFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (tickerEnabled != _tickerEnabled) {
      _tickerEnabled = tickerEnabled;
      _useThrottledClock = _computeUseThrottledClock();
      _applyFocusState();
    }
  }

  @override
  void didUpdateWidget(covariant PlayingWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _applyFocusState();
    }
  }

  @override
  void dispose() {
    AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
    _controller.dispose();
    super.dispose();
  }

  void _handleFocusChanged() {
    if (!mounted) return;
    final nextUseClock = _computeUseThrottledClock();
    if (nextUseClock != _useThrottledClock) {
      setState(() => _useThrottledClock = nextUseClock);
    }
    _applyFocusState();
  }

  bool _computeUseThrottledClock() {
    if (!_tickerEnabled || !widget.active) return false;
    final focused = AppFocusService.instance.isFocused.value;
    if (focused) return _throttleFocused;
    return _freezeWhenUnfocused &&
        _backgroundBehavior == BackgroundWidgetBehavior.throttle;
  }

  bool _computeShouldAnimateVsync() {
    if (!_tickerEnabled || !widget.active) return false;
    final focused = AppFocusService.instance.isFocused.value;
    if (focused) return !_throttleFocused;
    return !_freezeWhenUnfocused;
  }

  void _applyFocusState() {
    if (_computeShouldAnimateVsync()) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop(canceled: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefState = context.select<
      PreferencesProvider,
      ({bool checked, BackgroundWidgetBehavior behavior, bool throttleFocused})
    >(
      (prefs) => (
        checked: prefs.pausedBackgroundWidgetsEnabled.contains(
          PausedBackgroundWidget.animatedWaveform,
        ),
        behavior: prefs.backgroundWidgetBehavior,
        throttleFocused: prefs.throttleFocusedPlaybackAnimations,
      ),
    );
    if (prefState.checked != _freezeWhenUnfocused ||
        prefState.behavior != _backgroundBehavior ||
        prefState.throttleFocused != _throttleFocused) {
      _freezeWhenUnfocused = prefState.checked;
      _backgroundBehavior = prefState.behavior;
      _throttleFocused = prefState.throttleFocused;
      _useThrottledClock = _computeUseThrottledClock();
      _applyFocusState();
    } else {
      _useThrottledClock = _computeUseThrottledClock();
    }

    final minHeight = widget.size * _minHeightFactor;
    final maxHeight = widget.size * _maxHeightFactor;
    final barWidth = widget.size * 0.19;
    final spacing = widget.size * 0.125;

    final Listenable repaint = _useThrottledClock
        ? ThrottledAnimationClock.instance
        : _controller;

    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _PlayingWaveformPainter(
            repaint: repaint,
            controller: _controller,
            useClock: _useThrottledClock,
            periodUs: widget.period.inMicroseconds,
            color: widget.color,
            minHeight: minHeight,
            maxHeight: maxHeight,
            barWidth: barWidth,
            spacing: spacing,
          ),
        ),
      ),
    );
  }
}

class _PlayingWaveformPainter extends CustomPainter {
  final Listenable repaint;
  final Animation<double> controller;
  final bool useClock;
  final int periodUs;
  final Color color;
  final double minHeight;
  final double maxHeight;
  final double barWidth;
  final double spacing;

  static const _phases = [0.0, 1.4, 2.8];

  _PlayingWaveformPainter({
    required this.repaint,
    required this.controller,
    required this.useClock,
    required this.periodUs,
    required this.color,
    required this.minHeight,
    required this.maxHeight,
    required this.barWidth,
    required this.spacing,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final double normalized = useClock && periodUs > 0
        ? (ThrottledAnimationClock.instance.elapsed.inMicroseconds % periodUs) /
            periodUs
        : controller.value;
    final t = normalized * 2 * pi;
    final totalWidth =
        barWidth * _phases.length + spacing * (_phases.length - 1);
    var x = (size.width - totalWidth) / 2;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final radius = Radius.circular(barWidth / 2);

    for (var i = 0; i < _phases.length; i++) {
      final barHeight =
          minHeight + ((sin(t + _phases[i]) + 1) / 2) * (maxHeight - minHeight);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - barHeight, barWidth, barHeight),
        radius,
      );
      canvas.drawRRect(rect, paint);
      x += barWidth + spacing;
    }
  }

  @override
  bool shouldRepaint(covariant _PlayingWaveformPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.minHeight != minHeight ||
        oldDelegate.maxHeight != maxHeight ||
        oldDelegate.barWidth != barWidth ||
        oldDelegate.spacing != spacing ||
        oldDelegate.useClock != useClock ||
        oldDelegate.periodUs != periodUs ||
        !identical(oldDelegate.repaint, repaint);
  }
}
