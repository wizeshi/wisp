import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';

class GenericSlider extends StatelessWidget {
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final Color? activeTrackColor;
  final Color? secondaryActiveTrackColor;
  final Color? inactiveTrackColor;
  final Color? thumbColor;
  final Color? overlayColor;
  final double? trackHeight;
  final SliderComponentShape? thumbShape;
  final SliderComponentShape? overlayShape;
  final SliderTrackShape? trackShape;
  final EdgeInsetsGeometry? padding;
  final double value;
  final double? secondaryTrackValue;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final AppStyle? style;

  const GenericSlider({
    super.key,
    required this.value,
    this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.activeTrackColor,
    this.secondaryActiveTrackColor,
    this.inactiveTrackColor,
    this.thumbColor,
    this.overlayColor,
    this.trackHeight,
    this.thumbShape,
    this.overlayShape,
    this.trackShape,
    this.padding,
    this.secondaryTrackValue,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.label,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style ?? context.appStyle;
    final effectiveMax = max > min ? max : min + 1.0;
    final effectiveValue = value.clamp(min, effectiveMax).toDouble();
    final effectiveSecondary = secondaryTrackValue
        ?.clamp(min, effectiveMax)
        .toDouble();
    final theme = Theme.of(context);
    final colors = context.colors;

    switch (effectiveStyle) {
      case AppStyle.Original:
        final m3eColorScheme =
            (activeTrackColor != null ||
                inactiveTrackColor != null ||
                thumbColor != null)
            ? theme.colorScheme.copyWith(
                primary:
                    activeTrackColor ?? thumbColor ?? theme.colorScheme.primary,
                secondaryContainer:
                    inactiveTrackColor ?? theme.colorScheme.secondaryContainer,
              )
            : null;

        final double? effectiveThumbLength;
        if (thumbShape is RoundSliderThumbShape) {
          final radius = (thumbShape as RoundSliderThumbShape).enabledThumbRadius;
          effectiveThumbLength = (radius * 2.6).clamp(14.0, 24.0);
        } else if (trackHeight != null) {
          effectiveThumbLength = (trackHeight! * 3.0).clamp(16.0, 28.0);
        } else {
          effectiveThumbLength = null;
        }
        final double? effectiveCornerRadius =
            trackHeight != null ? (trackHeight! / 2) : null;

        Widget slider = M3ESlider(
          value: effectiveValue,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
          divisions: divisions,
          label: label,
          min: min,
          max: effectiveMax,
          trackThickness: trackHeight,
          cornerRadius: effectiveCornerRadius,
          thumbLength: effectiveThumbLength,
          enabled: onChanged != null,
        );

        if (m3eColorScheme != null || effectiveThumbLength != null) {
          final innerSlider = slider;
          slider = Builder(
            builder: (innerContext) {
              final m3eTheme = M3ETheme.of(innerContext);
              return M3ETheme(
                data: m3eTheme.copyWith(
                  colorScheme: m3eColorScheme != null
                      ? M3EColorScheme.fromColorScheme(m3eColorScheme)
                      : m3eTheme.colorScheme,
                  sliderTheme: effectiveThumbLength != null
                      ? m3eTheme.sliderTheme.copyWith(
                          height: math.max(
                            effectiveThumbLength + 4,
                            (trackHeight ?? 4) + 12,
                          ),
                          handleHeight: effectiveThumbLength,
                        )
                      : m3eTheme.sliderTheme,
                ),
                child: innerSlider,
              );
            },
          );
        }

        if (m3eColorScheme != null) {
          slider = Theme(
            data: theme.copyWith(colorScheme: m3eColorScheme),
            child: slider,
          );
        }

        if (onChangeStart != null && onChanged != null) {
          slider = Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              if (event.buttons == kPrimaryButton) {
                onChangeStart!(effectiveValue);
              }
            },
            child: slider,
          );
        }

        if (padding != null) {
          slider = Padding(padding: padding!, child: slider);
        }

        return slider;
      case AppStyle.Spotify:
        return SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: activeTrackColor ?? theme.colorScheme.primary,
            secondaryActiveTrackColor: secondaryActiveTrackColor,
            inactiveTrackColor: inactiveTrackColor ?? colors.trackInactive,
            thumbColor: thumbColor ?? theme.colorScheme.primary,
            overlayColor:
                overlayColor ?? theme.colorScheme.primary.withValues(alpha: 0.2),
            trackHeight: trackHeight ?? 4,
            thumbShape: thumbShape,
            overlayShape: overlayShape,
            trackShape: trackShape,
          ),
          child: Slider(
            value: effectiveValue,
            secondaryTrackValue: effectiveSecondary,
            min: min,
            max: effectiveMax,
            divisions: divisions,
            label: label,
            padding: padding,
            onChangeStart: onChangeStart,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        );
      case AppStyle.AppleMusic:
        final enabled = onChanged != null;
        final double restW;
        final double restH;
        final double liftedW;
        final double liftedH;
        if (thumbShape is RoundSliderThumbShape) {
          final r = (thumbShape as RoundSliderThumbShape).enabledThumbRadius;
          restH = (r * 2).clamp(8.0, 18.0);
          restW = r <= 4 ? restH : (r * 2.5).clamp(12.0, 24.0);
          liftedW = (restW * 1.45).clamp(14.0, 34.0);
          liftedH = (restH * 1.45).clamp(12.0, 24.0);
        } else {
          restW = 28.0;
          restH = 18.0;
          liftedW = 40.0;
          liftedH = 26.0;
        }
        final layoutHeight = math.max(liftedH + 4, (trackHeight ?? 6) + 12);

        double snapValue(double raw) {
          final count = divisions;
          if (count == null || count <= 0) {
            return raw.clamp(min, effectiveMax).toDouble();
          }
          final step = (effectiveMax - min) / count;
          final snapped = min + ((raw - min) / step).round() * step;
          return snapped.clamp(min, effectiveMax).toDouble();
        }

        Widget glassSlider = LayoutBuilder(
          builder: (context, constraints) {
            final width =
                constraints.hasBoundedWidth &&
                    constraints.maxWidth.isFinite &&
                    constraints.maxWidth > 0
                ? constraints.maxWidth
                : 280.0;
            return LiquidGlassSlider(
              value: effectiveValue,
              minimumValue: min,
              maximumValue: effectiveMax,
              onChangeStart: onChangeStart,
              onChanged: enabled ? (v) => onChanged!(snapValue(v)) : (_) {},
              onChangeEnd: onChangeEnd != null
                  ? (v) => onChangeEnd!(snapValue(v))
                  : null,
              activeColor: activeTrackColor ?? theme.colorScheme.primary,
              inactiveColor: inactiveTrackColor ?? colors.trackInactive,
              thumbColor: thumbColor ?? colors.textSecondary,
              isContinuous: true,
              layout: LiquidGlassSliderLayout(
                width: width,
                height: layoutHeight,
                horizontalInset: 0,
                thumbWidth: restW,
                thumbHeight: restH,
                liftedThumbWidth: liftedW,
                liftedThumbHeight: liftedH,
                trackHeight: trackHeight ?? 6,
              ),
            );
          },
        );
        if (!enabled) {
          glassSlider = IgnorePointer(
            child: Opacity(opacity: 0.5, child: glassSlider),
          );
        }
        if (padding != null) {
          glassSlider = Padding(padding: padding!, child: glassSlider);
        }
        return glassSlider;
    }
  }
}
