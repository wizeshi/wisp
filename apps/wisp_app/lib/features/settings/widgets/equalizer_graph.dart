// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp_playback_engine/wisp_playback_engine.dart'
    show
        kEqualizerBandFrequencies,
        kEqualizerMaxGainDb,
        kEqualizerMinGainDb,
        normalizeEqualizerBands;

/// Interactive 5-band graphic equalizer curve editor shared across desktop and
/// mobile Playback settings.
class EqualizerGraphWidget extends StatefulWidget {
  final List<double> bands;
  final String preset;
  final ValueChanged<List<double>> onLiveBandsChanged;
  final void Function(List<double> bands, String? preset) onBandsCommitted;
  final bool compact;

  const EqualizerGraphWidget({
    super.key,
    required this.bands,
    required this.preset,
    required this.onLiveBandsChanged,
    required this.onBandsCommitted,
    this.compact = false,
  });

  @override
  State<EqualizerGraphWidget> createState() => _EqualizerGraphWidgetState();
}

class _EqualizerGraphWidgetState extends State<EqualizerGraphWidget> {
  static const List<String> _bandLabels = ['60', '230', '910', '3.6k', '14k'];
  static const Duration _liveThrottle = Duration(milliseconds: 100);

  late List<double> _localBands;
  int? _draggingIndex;
  int? _hoveredIndex;
  Timer? _throttleTimer;
  List<double>? _pendingLiveBands;
  int _lastTapBand = -1;
  int _lastTapMs = 0;

  @override
  void initState() {
    super.initState();
    _localBands = normalizeEqualizerBands(widget.bands).toList(growable: false);
  }

  @override
  void didUpdateWidget(covariant EqualizerGraphWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_draggingIndex == null) {
      final incoming = normalizeEqualizerBands(widget.bands);
      var differs = false;
      for (var i = 0; i < incoming.length; i++) {
        if ((incoming[i] - _localBands[i]).abs() > 0.001) {
          differs = true;
          break;
        }
      }
      if (differs) {
        _localBands = incoming.toList(growable: false);
      }
    }
  }

  @override
  void dispose() {
    _throttleTimer?.cancel();
    super.dispose();
  }

  void _scheduleLiveUpdate(List<double> bands) {
    _pendingLiveBands = List<double>.from(bands, growable: false);
    if (_throttleTimer != null) return;
    _throttleTimer = Timer(_liveThrottle, () {
      _throttleTimer = null;
      final pending = _pendingLiveBands;
      _pendingLiveBands = null;
      if (pending != null && mounted) {
        widget.onLiveBandsChanged(pending);
      }
    });
  }

  void _flushAndCommit({String? preset}) {
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _pendingLiveBands = null;
    final snapshot = List<double>.from(_localBands, growable: false);
    widget.onBandsCommitted(snapshot, preset);
  }

  int _findNearestBand(Offset localPosition, Rect plotRect) {
    final step = plotRect.width / (kEqualizerBandFrequencies.length - 1);
    var bestIdx = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < kEqualizerBandFrequencies.length; i++) {
      final x = plotRect.left + step * i;
      final dist = (localPosition.dx - x).abs();
      if (dist < bestDist) {
        bestDist = dist;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  double _gainFromDy(double dy, Rect plotRect) {
    final clamped = dy.clamp(plotRect.top, plotRect.bottom);
    final t = (clamped - plotRect.top) / plotRect.height;
    final raw =
        kEqualizerMaxGainDb - t * (kEqualizerMaxGainDb - kEqualizerMinGainDb);
    return (raw * 2).round() / 2.0; // Snap to 0.5 dB steps for clean control.
  }

  Rect _plotRectForSize(Size size) {
    final leftPad = widget.compact ? 32.0 : 38.0;
    const rightPad = 18.0;
    const topPad = 16.0;
    final bottomPad = widget.compact ? 26.0 : 28.0;
    return Rect.fromLTRB(
      leftPad,
      topPad,
      math.max(leftPad + 40, size.width - rightPad),
      math.max(topPad + 40, size.height - bottomPad),
    );
  }

  void _updateBand(int index, double gain) {
    final clamped = gain
        .clamp(kEqualizerMinGainDb, kEqualizerMaxGainDb)
        .toDouble();
    if ((_localBands[index] - clamped).abs() < 0.001) return;
    final next = List<double>.from(_localBands, growable: false);
    next[index] = clamped;
    setState(() => _localBands = next);
    _scheduleLiveUpdate(next);
  }

  void _handlePointerDown(Offset localPos, Size size) {
    final plotRect = _plotRectForSize(size);
    final idx = _findNearestBand(localPos, plotRect);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (_lastTapBand == idx && nowMs - _lastTapMs < 320) {
      _lastTapBand = -1;
      _lastTapMs = 0;
      _updateBand(idx, 0.0);
      _flushAndCommit();
      return;
    }
    _lastTapBand = idx;
    _lastTapMs = nowMs;
    setState(() => _draggingIndex = idx);
    _updateBand(idx, _gainFromDy(localPos.dy, plotRect));
  }

  void _handlePointerMove(Offset localPos, Size size) {
    final idx = _draggingIndex;
    if (idx == null) return;
    final plotRect = _plotRectForSize(size);
    _updateBand(idx, _gainFromDy(localPos.dy, plotRect));
  }

  void _handlePointerEnd() {
    if (_draggingIndex == null) return;
    setState(() => _draggingIndex = null);
    _flushAndCommit();
  }

  void _applyPreset(String presetName) {
    final presetBands = PreferencesProvider.equalizerPresets[presetName];
    if (presetBands == null) return;
    setState(() {
      _localBands = List<double>.from(presetBands, growable: false);
      _draggingIndex = null;
    });
    _flushAndCommit(preset: presetName);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final isFlat = _localBands.every((v) => v.abs() < 0.05);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.compact ? 16 : 18,
        widget.compact ? 12 : 14,
        widget.compact ? 16 : 18,
        widget.compact ? 16 : 18,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.preset == 'Custom'
                      ? 'Custom curve · double-tap node to reset'
                      : context.l10n.palettePresetValue(
                          localizedEqualizerPresetName(
                            widget.preset,
                            context.l10n,
                          ),
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: isFlat ? null : () => _applyPreset('Flat'),
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: Text(context.l10n.ytEnginesReset),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: widget.compact ? 176 : 196,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                final plotRect = _plotRectForSize(size);
                return MouseRegion(
                  cursor: _draggingIndex != null
                      ? SystemMouseCursors.grabbing
                      : (_hoveredIndex != null
                            ? SystemMouseCursors.grab
                            : SystemMouseCursors.basic),
                  onHover: (event) {
                    final idx = _findNearestBand(event.localPosition, plotRect);
                    if (idx != _hoveredIndex) {
                      setState(() => _hoveredIndex = idx);
                    }
                  },
                  onExit: (_) {
                    if (_hoveredIndex != null) {
                      setState(() => _hoveredIndex = null);
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: (d) =>
                        _handlePointerDown(d.localPosition, size),
                    onVerticalDragUpdate: (d) =>
                        _handlePointerMove(d.localPosition, size),
                    onVerticalDragEnd: (_) => _handlePointerEnd(),
                    onVerticalDragCancel: _handlePointerEnd,
                    onTapDown: (d) => _handlePointerDown(d.localPosition, size),
                    onTapUp: (_) => _handlePointerEnd(),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.inputFill.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: colors.borderSubtle,
                          width: 0.8,
                        ),
                      ),
                      child: CustomPaint(
                        size: size,
                        painter: _EqualizerGraphPainter(
                          bands: _localBands,
                          labels: _bandLabels,
                          plotRect: plotRect,
                          accentColor: primary,
                          gridColor: colors.borderSubtle,
                          labelColor: colors.textSecondary,
                          surfaceColor: colors.surfaceElevated,
                          activeIndex: _draggingIndex ?? _hoveredIndex,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final presetName
                    in PreferencesProvider.equalizerPresets.keys) ...[
                  _PresetChip(
                    label: localizedEqualizerPresetName(
                      presetName,
                      context.l10n,
                    ),
                    selected: widget.preset == presetName,
                    accentColor: primary,
                    onTap: () => _applyPreset(presetName),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  const _PresetChip({
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: selected
          ? accentColor.withValues(alpha: 0.16)
          : colors.inputFill.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? accentColor.withValues(alpha: 0.6)
                  : colors.borderSubtle,
              width: 0.8,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? accentColor : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _EqualizerGraphPainter extends CustomPainter {
  final List<double> bands;
  final List<String> labels;
  final Rect plotRect;
  final Color accentColor;
  final Color gridColor;
  final Color labelColor;
  final Color surfaceColor;
  final int? activeIndex;

  _EqualizerGraphPainter({
    required this.bands,
    required this.labels,
    required this.plotRect,
    required this.accentColor,
    required this.gridColor,
    required this.labelColor,
    required this.surfaceColor,
    required this.activeIndex,
  });

  double _yForGain(double gain) {
    final t =
        (kEqualizerMaxGainDb - gain) /
        (kEqualizerMaxGainDb - kEqualizerMinGainDb);
    return plotRect.top + t * plotRect.height;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.55)
      ..strokeWidth = 0.8;

    final zeroPaint = Paint()
      ..color = labelColor.withValues(alpha: 0.35)
      ..strokeWidth = 1.0;

    // Horizontal dB grid lines and labels.
    const stops = [12.0, 6.0, 0.0, -6.0, -12.0];
    for (final db in stops) {
      final y = _yForGain(db);
      canvas.drawLine(
        Offset(plotRect.left, y),
        Offset(plotRect.right, y),
        db == 0 ? zeroPaint : gridPaint,
      );
      if (db == 12 || db == 0 || db == -12) {
        final text = db > 0 ? '+${db.toInt()}' : '${db.toInt()}';
        final tp = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontSize: 10,
              color: labelColor.withValues(alpha: 0.8),
              fontWeight: FontWeight.w500,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(plotRect.left - tp.width - 8, y - tp.height / 2));
      }
    }

    final count = bands.length;
    final step = plotRect.width / (count - 1);
    final points = List<Offset>.generate(
      count,
      (i) => Offset(plotRect.left + step * i, _yForGain(bands[i])),
      growable: false,
    );

    // Subtle vertical guides & frequency labels.
    for (var i = 0; i < count; i++) {
      final x = points[i].dx;
      canvas.drawLine(
        Offset(x, plotRect.top),
        Offset(x, plotRect.bottom),
        gridPaint..color = gridColor.withValues(alpha: 0.25),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            fontSize: 10,
            color: i == activeIndex ? accentColor : labelColor,
            fontWeight: i == activeIndex ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, plotRect.bottom + 7));
    }

    // Build smooth Catmull-Rom cubic curve through band control points.
    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < count - 1; i++) {
      final p0 = i == 0 ? points[i] : points[i - 1];
      final p1 = points[i];
      final p2 = points[i + 1];
      final p3 = i + 2 < count ? points[i + 2] : points[i + 1];

      final cp1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 6.0,
        (p1.dy + (p2.dy - p0.dy) / 6.0).clamp(plotRect.top, plotRect.bottom),
      );
      final cp2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 6.0,
        (p2.dy - (p3.dy - p1.dy) / 6.0).clamp(plotRect.top, plotRect.bottom),
      );
      linePath.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }

    // Fill area between curve and 0 dB line.
    final zeroY = _yForGain(0);
    final fillPath = Path.from(linePath)
      ..lineTo(points.last.dx, zeroY)
      ..lineTo(points.first.dx, zeroY)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          accentColor.withValues(alpha: 0.30),
          accentColor.withValues(alpha: 0.06),
        ],
      ).createShader(plotRect);
    canvas.drawPath(fillPath, fillPaint);

    // Draw main response curve.
    final curvePaint = Paint()
      ..color = accentColor
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, curvePaint);

    // Draw interactive control nodes and active dB badge.
    for (var i = 0; i < count; i++) {
      final isActive = i == activeIndex;
      final pt = points[i];
      if (isActive) {
        canvas.drawCircle(
          pt,
          13,
          Paint()..color = accentColor.withValues(alpha: 0.18),
        );
      }
      canvas.drawCircle(
        pt,
        isActive ? 7.5 : 6.0,
        Paint()..color = accentColor,
      );
      canvas.drawCircle(
        pt,
        isActive ? 4.0 : 3.0,
        Paint()..color = surfaceColor,
      );

      if (isActive || bands[i].abs() >= 0.05) {
        final db = bands[i];
        final label = db > 0
            ? '+${db.toStringAsFixed(db == db.roundToDouble() ? 0 : 1)}'
            : db.toStringAsFixed(db == db.roundToDouble() ? 0 : 1);
        final tp = TextPainter(
          text: TextSpan(
            text: '${label}dB',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: isActive ? accentColor : labelColor,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final placeBelow = pt.dy - plotRect.top < 20;
        final labelY = placeBelow ? pt.dy + 11 : pt.dy - tp.height - 9;
        tp.paint(canvas, Offset(pt.dx - tp.width / 2, labelY));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EqualizerGraphPainter oldDelegate) {
    if (oldDelegate.activeIndex != activeIndex ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.surfaceColor != surfaceColor ||
        oldDelegate.plotRect != plotRect ||
        oldDelegate.bands.length != bands.length) {
      return true;
    }
    for (var i = 0; i < bands.length; i++) {
      if (oldDelegate.bands[i] != bands[i]) return true;
    }
    return false;
  }
}
