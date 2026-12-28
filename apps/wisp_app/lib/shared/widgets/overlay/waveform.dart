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

class _WaveformPhase {
  double value = 0.0;
}

class _PlayingWaveformState extends State<PlayingWaveform> {
  final _WaveformPhase _phase = _WaveformPhase();

  bool _tickerEnabled = true;

  static const _minHeightFactor = 0.25;
  static const _maxHeightFactor = 0.875;

  @override
  void initState() {
    super.initState();
    AppFocusService.instance.isFocused.addListener(_handleFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (tickerEnabled != _tickerEnabled) {
      _tickerEnabled = tickerEnabled;
    }
  }

  @override
  void dispose() {
    AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
    super.dispose();
  }

  void _handleFocusChanged() {
    if (!mounted) return;
    setState(() {});
  }

  ThrottledAnimationClock? _resolveClock({
    required bool freezeWhenUnfocused,
    required BackgroundWidgetBehavior backgroundBehavior,
    required bool throttleFocused,
  }) {
    if (!_tickerEnabled || !widget.active) return null;
    final focused = AppFocusService.instance.isFocused.value;
    if (!focused && freezeWhenUnfocused) {
      return backgroundBehavior == BackgroundWidgetBehavior.throttle
          ? ThrottledAnimationClock.instance
          : null;
    }
    if (focused && throttleFocused) {
      return ThrottledAnimationClock.instance;
    }
    return ThrottledAnimationClock.cap60;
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

    final clock = _resolveClock(
      freezeWhenUnfocused: prefState.checked,
      backgroundBehavior: prefState.behavior,
      throttleFocused: prefState.throttleFocused,
    );

    final minHeight = widget.size * _minHeightFactor;
    final maxHeight = widget.size * _maxHeightFactor;
    final barWidth = widget.size * 0.19;
    final spacing = widget.size * 0.125;

    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _PlayingWaveformPainter(
            clock: clock,
            phase: _phase,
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
  final ThrottledAnimationClock? clock;
  final _WaveformPhase phase;
  final int periodUs;
  final Color color;
  final double minHeight;
  final double maxHeight;
  final double barWidth;
  final double spacing;

  static const _phases = [0.0, 1.4, 2.8];

  _PlayingWaveformPainter({
    required this.clock,
    required this.phase,
    required this.periodUs,
    required this.color,
    required this.minHeight,
    required this.maxHeight,
    required this.barWidth,
    required this.spacing,
  }) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    final activeClock = clock;
    final double normalized;
    if (activeClock != null && periodUs > 0) {
      normalized = (activeClock.elapsed.inMicroseconds % periodUs) / periodUs;
      phase.value = normalized;
    } else {
      normalized = phase.value;
    }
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
        oldDelegate.periodUs != periodUs ||
        !identical(oldDelegate.clock, clock);
  }
}
