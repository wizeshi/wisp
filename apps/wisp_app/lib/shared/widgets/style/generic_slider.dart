import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/rendering.dart'
    show BoxHitTestEntry, BoxHitTestResult, PaintingContext, RenderProxyBox;
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';

class GenericSlider extends StatefulWidget {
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
  final double? minInteractiveHeight;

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
    this.minInteractiveHeight,
  });

  @override
  State<GenericSlider> createState() => _GenericSliderState();
}

class _GenericSliderState extends State<GenericSlider> {
  // Memoized Original (M3E) theme wrappers so value ticks never recreate
  // ThemeData / M3EColorScheme / M3EThemeData.
  ThemeData? _lastBaseTheme;
  M3EThemeData? _lastBaseM3eTheme;
  Color? _lastActiveTrackColor;
  Color? _lastInactiveTrackColor;
  Color? _lastThumbColor;
  double? _lastTrackHeight;
  double? _lastEffectiveThumbLength;
  ThemeData? _cachedTheme;
  M3EThemeData? _cachedM3eTheme;

  void _ensureOriginalThemeCache({
    required ThemeData baseTheme,
    required M3EThemeData baseM3eTheme,
    required double? effectiveThumbLength,
  }) {
    final needsColorOverride =
        widget.activeTrackColor != null ||
        widget.inactiveTrackColor != null ||
        widget.thumbColor != null;
    final needsThemeCache =
        needsColorOverride || effectiveThumbLength != null;
    if (!needsThemeCache) {
      _cachedTheme = null;
      _cachedM3eTheme = null;
      _lastBaseTheme = baseTheme;
      _lastBaseM3eTheme = baseM3eTheme;
      return;
    }

    if (identical(_lastBaseTheme, baseTheme) &&
        identical(_lastBaseM3eTheme, baseM3eTheme) &&
        _lastActiveTrackColor == widget.activeTrackColor &&
        _lastInactiveTrackColor == widget.inactiveTrackColor &&
        _lastThumbColor == widget.thumbColor &&
        _lastTrackHeight == widget.trackHeight &&
        _lastEffectiveThumbLength == effectiveThumbLength) {
      return;
    }

    _lastBaseTheme = baseTheme;
    _lastBaseM3eTheme = baseM3eTheme;
    _lastActiveTrackColor = widget.activeTrackColor;
    _lastInactiveTrackColor = widget.inactiveTrackColor;
    _lastThumbColor = widget.thumbColor;
    _lastTrackHeight = widget.trackHeight;
    _lastEffectiveThumbLength = effectiveThumbLength;

    final ColorScheme? m3eColorScheme = needsColorOverride
        ? baseTheme.colorScheme.copyWith(
            primary:
                widget.activeTrackColor ??
                widget.thumbColor ??
                baseTheme.colorScheme.primary,
            secondaryContainer:
                widget.inactiveTrackColor ??
                baseTheme.colorScheme.secondaryContainer,
          )
        : null;

    _cachedTheme = m3eColorScheme != null
        ? baseTheme.copyWith(colorScheme: m3eColorScheme)
        : null;
    _cachedM3eTheme = baseM3eTheme.copyWith(
      colorScheme: m3eColorScheme != null
          ? M3EColorScheme.fromColorScheme(m3eColorScheme)
          : baseM3eTheme.colorScheme,
      sliderTheme: effectiveThumbLength != null
          ? baseM3eTheme.sliderTheme.copyWith(
              height: math.max(
                effectiveThumbLength + 4,
                (widget.trackHeight ?? 4) + 12,
              ),
              handleHeight: effectiveThumbLength,
            )
          : baseM3eTheme.sliderTheme,
    );
  }

  double _snapValue(double raw, double min, double effectiveMax) {
    final count = widget.divisions;
    if (count == null || count <= 0) {
      return raw.clamp(min, effectiveMax).toDouble();
    }
    final step = (effectiveMax - min) / count;
    final snapped = min + ((raw - min) / step).round() * step;
    return snapped.clamp(min, effectiveMax).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = widget.style ?? context.appStyle;
    final min = widget.min;
    final effectiveMax = widget.max > min ? widget.max : min + 1.0;
    final effectiveValue = widget.value.clamp(min, effectiveMax).toDouble();
    final effectiveSecondary = widget.secondaryTrackValue
        ?.clamp(min, effectiveMax)
        .toDouble();
    final theme = Theme.of(context);
    final colors = context.colors;

    final Widget result;
    switch (effectiveStyle) {
      case AppStyle.Original:
        final double? effectiveThumbLength;
        if (widget.thumbShape is RoundSliderThumbShape) {
          final radius =
              (widget.thumbShape as RoundSliderThumbShape).enabledThumbRadius;
          effectiveThumbLength = (radius * 2.6).clamp(14.0, 24.0);
        } else if (widget.trackHeight != null) {
          effectiveThumbLength = (widget.trackHeight! * 3.0).clamp(16.0, 28.0);
        } else {
          effectiveThumbLength = null;
        }
        final double? effectiveCornerRadius = widget.trackHeight != null
            ? (widget.trackHeight! / 2)
            : null;

        final baseM3eTheme = M3ETheme.of(context);
        _ensureOriginalThemeCache(
          baseTheme: theme,
          baseM3eTheme: baseM3eTheme,
          effectiveThumbLength: effectiveThumbLength,
        );

        Widget slider = M3ESlider(
          value: effectiveValue,
          onChanged: widget.onChanged,
          onChangeEnd: widget.onChangeEnd,
          divisions: widget.divisions,
          label: widget.label,
          min: min,
          max: effectiveMax,
          trackThickness: widget.trackHeight,
          cornerRadius: effectiveCornerRadius,
          thumbLength: effectiveThumbLength,
          enabled: widget.onChanged != null,
        );

        final cachedM3e = _cachedM3eTheme;
        if (cachedM3e != null) {
          slider = M3ETheme(data: cachedM3e, child: slider);
        }

        final cachedTheme = _cachedTheme;
        if (cachedTheme != null) {
          slider = Theme(data: cachedTheme, child: slider);
        }

        if (widget.onChangeStart != null && widget.onChanged != null) {
          slider = Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              if (event.buttons == kPrimaryButton) {
                widget.onChangeStart!(effectiveValue);
              }
            },
            child: slider,
          );
        }

        if (widget.padding != null) {
          slider = Padding(padding: widget.padding!, child: slider);
        }

        result = slider;
      case AppStyle.Spotify:
        result = SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor:
                widget.activeTrackColor ?? theme.colorScheme.primary,
            secondaryActiveTrackColor: widget.secondaryActiveTrackColor,
            inactiveTrackColor:
                widget.inactiveTrackColor ?? colors.trackInactive,
            thumbColor: widget.thumbColor ?? theme.colorScheme.primary,
            overlayColor:
                widget.overlayColor ??
                theme.colorScheme.primary.withValues(alpha: 0.2),
            trackHeight: widget.trackHeight ?? 4,
            thumbShape: widget.thumbShape,
            overlayShape: widget.overlayShape,
            trackShape: widget.trackShape,
          ),
          child: Slider(
            value: effectiveValue,
            secondaryTrackValue: effectiveSecondary,
            min: min,
            max: effectiveMax,
            divisions: widget.divisions,
            label: widget.label,
            padding: widget.padding,
            onChangeStart: widget.onChangeStart,
            onChanged: widget.onChanged,
            onChangeEnd: widget.onChangeEnd,
          ),
        );
      case AppStyle.AppleMusic:
        final enabled = widget.onChanged != null;
        final double restW;
        final double restH;
        final double liftedW;
        final double liftedH;
        if (widget.thumbShape is RoundSliderThumbShape) {
          final r =
              (widget.thumbShape as RoundSliderThumbShape).enabledThumbRadius;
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
        final layoutHeight = math.max(
          liftedH + 4,
          (widget.trackHeight ?? 6) + 12,
        );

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
              onChangeStart: widget.onChangeStart,
              onChanged: enabled
                  ? (v) => widget.onChanged!(_snapValue(v, min, effectiveMax))
                  : (_) {},
              onChangeEnd: widget.onChangeEnd != null
                  ? (v) =>
                        widget.onChangeEnd!(_snapValue(v, min, effectiveMax))
                  : null,
              activeColor: widget.activeTrackColor ?? theme.colorScheme.primary,
              inactiveColor: widget.inactiveTrackColor ?? colors.trackInactive,
              thumbColor: widget.thumbColor ?? colors.textSecondary,
              isContinuous: true,
              layout: LiquidGlassSliderLayout(
                width: width,
                height: layoutHeight,
                horizontalInset: 0,
                thumbWidth: restW,
                thumbHeight: restH,
                liftedThumbWidth: liftedW,
                liftedThumbHeight: liftedH,
                trackHeight: widget.trackHeight ?? 6,
              ),
            );
          },
        );
        if (!enabled) {
          glassSlider = IgnorePointer(
            child: Opacity(opacity: 0.5, child: glassSlider),
          );
        }
        if (widget.padding != null) {
          glassSlider = Padding(padding: widget.padding!, child: glassSlider);
        }
        result = glassSlider;
    }

    final bounded = RepaintBoundary(child: result);
    final minHitHeight = widget.minInteractiveHeight;
    if (minHitHeight != null && minHitHeight > 0 && widget.onChanged != null) {
      return _ExpandedVerticalHitTarget(
        minHitHeight: minHitHeight,
        child: bounded,
      );
    }
    return bounded;
  }
}

class _ExpandedVerticalHitTarget extends SingleChildRenderObjectWidget {
  final double minHitHeight;

  const _ExpandedVerticalHitTarget({
    required this.minHitHeight,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderExpandedVerticalHitTarget(minHitHeight: minHitHeight);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderExpandedVerticalHitTarget renderObject,
  ) {
    renderObject.minHitHeight = minHitHeight;
  }
}

class _RenderExpandedVerticalHitTarget extends RenderProxyBox {
  double _minHitHeight;

  _RenderExpandedVerticalHitTarget({required this._minHitHeight});

  double get minHitHeight => _minHitHeight;
  set minHitHeight(double value) {
    if (_minHitHeight == value) return;
    _minHitHeight = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child!.layout(constraints, parentUsesSize: true);
    final childSize = child!.size;
    final targetHeight = math.max(childSize.height, _minHitHeight);
    size = constraints.constrain(Size(childSize.width, targetHeight));
  }

  double get _childOffsetY =>
      child == null ? 0.0 : (size.height - child!.size.height) / 2.0;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child != null) {
      context.paintChild(child!, offset + Offset(0, _childOffsetY));
    }
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    transform.translateByDouble(0.0, _childOffsetY, 0.0, 1.0);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position) || child == null) return false;
    final mapped = Offset(position.dx, child!.size.height / 2.0);
    if (hitTestChildren(result, position: mapped) || hitTestSelf(mapped)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}
