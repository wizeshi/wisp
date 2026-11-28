// Copyright © 2026 wizeshi

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';

/// An option inside a [GenericHorizontalRadioGroup].
class GenericRadioOption<T> {
  final T value;
  final String label;

  const GenericRadioOption({
    required this.value,
    required this.label,
  });
}

/// Style-aware radio button that participates in an ancestor [RadioGroup].
class GenericRadio<T> extends StatelessWidget {
  final T value;
  final AppStyle? style;
  final Color? activeColor;
  final bool enabled;

  const GenericRadio({
    super.key,
    required this.value,
    this.style,
    this.activeColor,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style ?? context.appStyle;
    final effectiveActiveColor =
        activeColor ?? Theme.of(context).colorScheme.primary;
    final cursor = enabled ? SystemMouseCursors.click : SystemMouseCursors.basic;

    switch (effectiveStyle) {
      case AppStyle.AppleMusic:
        return CupertinoRadio<T>(
          value: value,
          enabled: enabled,
          activeColor: effectiveActiveColor,
          mouseCursor: cursor,
        );
      case AppStyle.Original:
      case AppStyle.Spotify:
        return Radio<T>(
          value: value,
          enabled: enabled,
          activeColor: effectiveActiveColor,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          mouseCursor: cursor,
        );
    }
  }
}

/// Evenly spaced horizontal radio group with centered labels below each radio.
class GenericHorizontalRadioGroup<T> extends StatelessWidget {
  static const double _radioSlotHeight = 32.0;
  static const double _itemVerticalPadding = 4.0;

  final List<GenericRadioOption<T>> options;
  final T groupValue;
  final ValueChanged<T> onChanged;
  final AppStyle? style;
  final bool showConnector;

  const GenericHorizontalRadioGroup({
    super.key,
    required this.options,
    required this.groupValue,
    required this.onChanged,
    this.style,
    this.showConnector = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final effectiveStyle = style ?? context.appStyle;
    final radioClearance =
        effectiveStyle == AppStyle.AppleMusic ? 13.0 : 15.0;

    return RadioGroup<T>(
      groupValue: groupValue,
      onChanged: (value) {
        if (value != null && value != groupValue) {
          onChanged(value);
        }
      },
      child: Stack(
        children: [
          if (showConnector && options.length > 1)
            Positioned(
              top: _itemVerticalPadding,
              left: 0,
              right: 0,
              height: _radioSlotHeight,
              child: IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey('generic-horizontal-radio-connector'),
                  painter: _HorizontalRadioDottedConnectorPainter(
                    count: options.length,
                    color: colors.border,
                    radioClearance: radioClearance,
                  ),
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final option in options)
                Expanded(
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      mouseCursor: SystemMouseCursors.click,
                      onTap: () {
                        if (option.value != groupValue) {
                          onChanged(option.value);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: _itemVerticalPadding,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            SizedBox(
                              height: _radioSlotHeight,
                              child: Center(
                                child: GenericRadio<T>(
                                  value: option.value,
                                  style: style,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              option.label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: option.value == groupValue
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: option.value == groupValue
                                    ? primary
                                    : colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HorizontalRadioDottedConnectorPainter extends CustomPainter {
  final int count;
  final Color color;
  final double radioClearance;

  const _HorizontalRadioDottedConnectorPainter({
    required this.count,
    required this.color,
    required this.radioClearance,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (count < 2 || size.width <= 0) return;

    final step = size.width / count;
    final cy = size.height / 2;
    const dotRadius = 1.25;
    const dotPitch = 6.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (var i = 0; i < count - 1; i++) {
      final startX = (i + 0.5) * step + radioClearance;
      final endX = (i + 1.5) * step - radioClearance;
      if (endX <= startX) continue;

      final span = endX - startX;
      final dotCount = math.max(1, (span / dotPitch).floor() + 1);
      final totalRun = (dotCount - 1) * dotPitch;
      final firstX = startX + (span - totalRun) / 2;
      for (var k = 0; k < dotCount; k++) {
        canvas.drawCircle(
          Offset(firstX + k * dotPitch, cy),
          dotRadius,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(
    covariant _HorizontalRadioDottedConnectorPainter oldDelegate,
  ) {
    return count != oldDelegate.count ||
        color != oldDelegate.color ||
        radioClearance != oldDelegate.radioClearance;
  }
}
