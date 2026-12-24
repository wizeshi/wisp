// Copyright © 2026 wizeshi

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Reference monitor logical shortest side (`2560x1440` at 100% OS scaling)
/// where automatic UI scaling resolves to `1.0x`.
const double kUiScaleReferenceShortestSide = 1440.0;

/// Lower clamp for monitor-driven automatic UI scaling (e.g. `1920x1080` -> `0.75`).
const double kUiScaleAutoMin = 0.75;

/// Upper clamp for monitor-driven automatic UI scaling (e.g. `3840x2160` -> `1.50`).
const double kUiScaleAutoMax = 1.50;

/// Discrete user-selectable UI scale percentages shown in desktop Settings.
const List<int> kUiScalePercentOptions = <int>[
  70,
  80,
  90,
  100,
  110,
  120,
  130,
];

/// Default user-selectable UI scale percentage.
const int kDefaultUiScalePercent = 100;

/// Baseline desktop startup window dimensions (at `1.0x` scale).
const Size kDesktopBaseWindowSize = Size(1280, 800);

/// Baseline desktop minimum window dimensions (at `1.0x` scale).
const Size kDesktopBaseMinWindowSize = Size(800, 600);

/// Fixed height of the custom desktop title bar (kept unscaled on Windows and macOS).
const double kDesktopTitleBarHeight = 32.0;

/// Computes the automatic UI scale factor for a monitor's logical resolution
/// (`display.size / display.devicePixelRatio`), anchored to `2560x1440 = 1.0`.
double computeAutoScaleForLogicalDisplaySize(Size logicalDisplaySize) {
  if (!logicalDisplaySize.width.isFinite ||
      !logicalDisplaySize.height.isFinite ||
      logicalDisplaySize.shortestSide <= 0) {
    return 1.0;
  }
  return (logicalDisplaySize.shortestSide / kUiScaleReferenceShortestSide)
      .clamp(kUiScaleAutoMin, kUiScaleAutoMax)
      .toDouble();
}

/// Returns a [ui.Display]'s logical pixel dimensions, respecting OS DPI scaling.
Size logicalDisplaySizeForDisplay(ui.Display display) {
  final dpr = display.devicePixelRatio;
  final physicalSize = display.size;
  if (!dpr.isFinite ||
      dpr <= 0 ||
      !physicalSize.width.isFinite ||
      !physicalSize.height.isFinite ||
      physicalSize.width <= 0 ||
      physicalSize.height <= 0) {
    return Size.zero;
  }
  return physicalSize / dpr;
}

/// Computes the automatic UI scale factor for [display].
double computeAutoScaleForDisplay(ui.Display display) {
  return computeAutoScaleForLogicalDisplaySize(
    logicalDisplaySizeForDisplay(display),
  );
}

/// Normalizes a stored or requested scale percentage to one of
/// [kUiScalePercentOptions], snapping out-of-set values to the nearest stop.
int normalizeUiScalePercent(int? value) {
  if (value == null) return kDefaultUiScalePercent;
  if (kUiScalePercentOptions.contains(value)) return value;

  var best = kUiScalePercentOptions.first;
  var bestDistance = (value - best).abs();
  for (final option in kUiScalePercentOptions.skip(1)) {
    final distance = (value - option).abs();
    if (distance < bestDistance) {
      best = option;
      bestDistance = distance;
    }
  }
  return best;
}

/// Steps [currentPercent] by [deltaSteps] stops within [kUiScalePercentOptions].
int stepUiScalePercentValue(int currentPercent, int deltaSteps) {
  final normalized = normalizeUiScalePercent(currentPercent);
  final currentIndex = kUiScalePercentOptions.indexOf(normalized);
  final nextIndex = (currentIndex + deltaSteps).clamp(
    0,
    kUiScalePercentOptions.length - 1,
  );
  return kUiScalePercentOptions[nextIndex];
}

/// Computes the effective UI scale combining monitor auto-scale and user setting.
double computeEffectiveUiScale({
  required double autoScale,
  required int userScalePercent,
  required bool enabled,
}) {
  if (!enabled) return 1.0;
  final normalizedPercent = normalizeUiScalePercent(userScalePercent);
  final safeAutoScale =
      autoScale.isFinite && autoScale > 0 ? autoScale : 1.0;
  return safeAutoScale * (normalizedPercent / 100.0);
}

/// Computes startup and minimum desktop window sizes scaled by [autoScale]
/// and clamped within [logicalDisplaySize].
({Size initialSize, Size minimumSize}) computeDesktopWindowSizes(
  Size logicalDisplaySize,
  double autoScale,
) {
  final safeScale = autoScale.isFinite && autoScale > 0 ? autoScale : 1.0;
  var minW = (kDesktopBaseMinWindowSize.width * safeScale).roundToDouble();
  var minH = (kDesktopBaseMinWindowSize.height * safeScale).roundToDouble();
  var initW = (kDesktopBaseWindowSize.width * safeScale).roundToDouble();
  var initH = (kDesktopBaseWindowSize.height * safeScale).roundToDouble();

  if (logicalDisplaySize.width.isFinite &&
      logicalDisplaySize.height.isFinite &&
      logicalDisplaySize.width > 0 &&
      logicalDisplaySize.height > 0) {
    final maxMinW = (logicalDisplaySize.width * 0.85).floorToDouble();
    final maxMinH = (logicalDisplaySize.height * 0.85).floorToDouble();
    minW = math.min(minW, maxMinW).clamp(1.0, maxMinW).toDouble();
    minH = math.min(minH, maxMinH).clamp(1.0, maxMinH).toDouble();

    final maxInitW = (logicalDisplaySize.width * 0.92).floorToDouble();
    final maxInitH = (logicalDisplaySize.height * 0.92).floorToDouble();
    initW = initW
        .clamp(minW, math.max(minW, maxInitW))
        .roundToDouble();
    initH = initH
        .clamp(minH, math.max(minH, maxInitH))
        .roundToDouble();
  }

  return (
    initialSize: Size(initW, initH),
    minimumSize: Size(minW, minH),
  );
}

/// Adjusts [MediaQueryData] to match the binding's scaled logical coordinate space.
MediaQueryData scaleMediaQueryData(MediaQueryData data, double uiScale) {
  if (!uiScale.isFinite || uiScale <= 0 || (uiScale - 1.0).abs() < 1e-6) {
    return data;
  }
  return data.copyWith(
    size: data.size / uiScale,
    devicePixelRatio: data.devicePixelRatio * uiScale,
    padding: data.padding / uiScale,
    viewInsets: data.viewInsets / uiScale,
    viewPadding: data.viewPadding / uiScale,
    systemGestureInsets: data.systemGestureInsets / uiScale,
  );
}

/// Restores unscaled OS-logical [MediaQueryData] for widgets that opt out of
/// UI scaling (such as the fixed 32px Windows title bar).
MediaQueryData unscaleMediaQueryData(MediaQueryData data, double uiScale) {
  if (!uiScale.isFinite || uiScale <= 0 || (uiScale - 1.0).abs() < 1e-6) {
    return data;
  }
  return data.copyWith(
    size: data.size * uiScale,
    devicePixelRatio: data.devicePixelRatio / uiScale,
    padding: data.padding * uiScale,
    viewInsets: data.viewInsets * uiScale,
    viewPadding: data.viewPadding * uiScale,
    systemGestureInsets: data.systemGestureInsets * uiScale,
  );
}

/// Provides the active UI scale values down the widget tree.
class WispUiScaleScope extends InheritedWidget {
  final double effectiveScale;
  final double autoScale;
  final int userScalePercent;

  const WispUiScaleScope({
    super.key,
    required this.effectiveScale,
    required this.autoScale,
    required this.userScalePercent,
    required super.child,
  });

  static WispUiScaleScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<WispUiScaleScope>();
  }

  static double scaleOf(BuildContext context) {
    return maybeOf(context)?.effectiveScale ?? 1.0;
  }

  @override
  bool updateShouldNotify(covariant WispUiScaleScope oldWidget) {
    return effectiveScale != oldWidget.effectiveScale ||
        autoScale != oldWidget.autoScale ||
        userScalePercent != oldWidget.userScalePercent;
  }
}
