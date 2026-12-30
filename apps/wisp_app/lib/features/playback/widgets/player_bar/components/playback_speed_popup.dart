// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp_playback_engine/wisp_playback_engine.dart'
    show kMaxPlaybackRate, kMinPlaybackRate;

/// Formats a playback speed multiplier cleanly (e.g. `1x`, `1.25x`, `1.5x`).
String formatPlaybackSpeed(double speed) {
  final rounded = (speed * 100).round() / 100.0;
  if ((rounded - rounded.roundToDouble()).abs() < 0.001) {
    return '${rounded.toInt()}x';
  }
  final twoDec = rounded.toStringAsFixed(2);
  final trimmed = twoDec.endsWith('0')
      ? twoDec.substring(0, twoDec.length - 1)
      : twoDec;
  return '${trimmed}x';
}

/// Anchored button that opens either a horizontal upward-opening speed popup
/// (desktop player bar) or a vertical downward-opening speed popup (mobile full
/// player headers).
class PlaybackSpeedButton extends StatelessWidget {
  final Axis popupOrientation;
  final Color? color;
  final Color? activeColor;
  final Color? backgroundColor;
  final double height;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final double fontSize;
  final bool darkSurface;

  const PlaybackSpeedButton({
    super.key,
    this.popupOrientation = Axis.horizontal,
    this.color,
    this.activeColor,
    this.backgroundColor,
    this.height = 30,
    this.padding = const EdgeInsets.symmetric(horizontal: 8),
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.fontSize = 12,
    this.darkSurface = false,
  });

  @override
  Widget build(BuildContext context) {
    final speed = context.select<PlaybackCoordinator, double>(
      (c) => c.effectivePlaybackSpeed,
    );
    final isModified = (speed - 1.0).abs() >= 0.01;
    final colors = context.colors;
    final accent = activeColor ?? Theme.of(context).colorScheme.primary;
    final baseFg = color ?? (darkSurface ? Colors.white : colors.textSecondary);
    final fg = isModified ? accent : baseFg;

    return Tooltip(
      message: context.l10n.playerSpeedTooltip(formatPlaybackSpeed(speed)),
      child: Material(
        color:
            backgroundColor ??
            (isModified
                ? accent.withValues(alpha: darkSurface ? 0.22 : 0.14)
                : Colors.transparent),
        borderRadius: borderRadius,
        child: InkWell(
          onTap: () => _openPlaybackSpeedPopup(
            context,
            orientation: popupOrientation,
            darkSurface: darkSurface,
          ),
          borderRadius: borderRadius,
          child: Container(
            height: height,
            constraints: const BoxConstraints(minWidth: 36),
            padding: padding,
            alignment: Alignment.center,
            child: Text(
              formatPlaybackSpeed(speed),
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: isModified ? FontWeight.w700 : FontWeight.w600,
                color: fg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _openPlaybackSpeedPopup(
  BuildContext buttonContext, {
  required Axis orientation,
  required bool darkSurface,
}) async {
  final overlay =
      Overlay.of(buttonContext).context.findRenderObject() as RenderBox?;
  final buttonBox = buttonContext.findRenderObject() as RenderBox?;
  if (overlay == null || buttonBox == null) return;

  final topLeft = buttonBox.localToGlobal(Offset.zero, ancestor: overlay);
  final anchorRect = topLeft & buttonBox.size;
  final overlaySize = overlay.size;

  await showGeneralDialog<void>(
    context: buttonContext,
    barrierDismissible: true,
    barrierLabel: buttonContext.l10n.playerDismissSpeed,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (dialogContext, _, _) {
      return _PlaybackSpeedPopupOverlay(
        anchorRect: anchorRect,
        overlaySize: overlaySize,
        orientation: orientation,
        darkSurface: darkSurface,
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          alignment: orientation == Axis.horizontal
              ? Alignment.bottomCenter
              : Alignment.topCenter,
          child: child,
        ),
      );
    },
  );
}

class _PlaybackSpeedPopupOverlay extends StatelessWidget {
  final Rect anchorRect;
  final Size overlaySize;
  final Axis orientation;
  final bool darkSurface;

  const _PlaybackSpeedPopupOverlay({
    required this.anchorRect,
    required this.overlaySize,
    required this.orientation,
    required this.darkSurface,
  });

  static const double _margin = 8.0;
  static const List<double> _presets = [0.5, 1.0, 1.25, 1.5, 2.0];

  void _applySpeed(BuildContext context, double speed, {bool persist = true}) {
    final clamped = speed
        .clamp(kMinPlaybackRate, kMaxPlaybackRate)
        .toDouble();
    final coordinator = context.read<PlaybackCoordinator>();
    unawaited(coordinator.setPlaybackSpeed(clamped));
    if (persist && !coordinator.isHost) {
      unawaited(context.read<PreferencesProvider>().setPlaybackSpeed(clamped));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final appStyle = context.select<PreferencesProvider, AppStyle>(
      (p) => p.style,
    );
    final primary = Theme.of(context).colorScheme.primary;
    final speed = context.select<PlaybackCoordinator, double>(
      (c) => c.effectivePlaybackSpeed,
    );

    final panelBg = darkSurface
        ? const Color(0xFF1F1F23).withValues(alpha: 0.95)
        : colors.surfaceElevated;
    final borderColor = darkSurface
        ? Colors.white.withValues(alpha: 0.14)
        : colors.borderSubtle;
    final labelColor = darkSurface ? Colors.white70 : colors.textSecondary;
    final strongColor = darkSurface ? Colors.white : colors.textPrimary;

    final isHorizontal = orientation == Axis.horizontal;
    final panelWidth = isHorizontal ? 268.0 : 66.0;
    final panelHeight = isHorizontal ? 124.0 : 236.0;

    final maxLeft = math.max(_margin, overlaySize.width - panelWidth - _margin);
    final desiredLeft = anchorRect.center.dx - panelWidth / 2;
    final left = desiredLeft.clamp(_margin, maxLeft).toDouble();

    final double top;
    if (isHorizontal) {
      final above = anchorRect.top - panelHeight - _margin;
      top = above >= _margin
          ? above
          : math.min(
              anchorRect.bottom + _margin,
              overlaySize.height - panelHeight - _margin,
            );
    } else {
      final below = anchorRect.bottom + _margin;
      final maxTop = math.max(
        _margin,
        overlaySize.height - panelHeight - _margin,
      );
      top = below.clamp(_margin, maxTop).toDouble();
    }

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
        Positioned(
          left: left,
          top: top,
          width: panelWidth,
          height: panelHeight,
          child: Material(
            color: panelBg,
            elevation: 12,
            borderRadius: BorderRadius.circular(isHorizontal ? 14 : 20),
            child: Container(
              padding: isHorizontal
                  ? const EdgeInsets.fromLTRB(14, 12, 14, 10)
                  : const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(isHorizontal ? 14 : 20),
                border: Border.all(color: borderColor, width: 0.9),
              ),
              child: isHorizontal
                  ? _buildHorizontalContent(
                      context,
                      speed: speed,
                      primary: primary,
                      labelColor: labelColor,
                      strongColor: strongColor,
                    )
                  : _buildVerticalContent(
                      context,
                      speed: speed,
                      appStyle: appStyle,
                      primary: primary,
                      labelColor: labelColor,
                      strongColor: strongColor,
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHorizontalContent(
    BuildContext context, {
    required double speed,
    required Color primary,
    required Color labelColor,
    required Color strongColor,
  }) {
    final isModified = (speed - 1.0).abs() >= 0.01;
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Text(
              context.l10n.playerPlaybackSpeed,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: labelColor,
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: isModified ? () => _applySpeed(context, 1.0) : null,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: isModified ? 0.18 : 0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  formatPlaybackSpeed(speed),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isModified ? primary : strongColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        ),
        SizedBox(
          height: 30,
          child: GenericSlider(
            value: speed.clamp(kMinPlaybackRate, kMaxPlaybackRate).toDouble(),
            min: kMinPlaybackRate,
            max: kMaxPlaybackRate,
            divisions: 30,
            activeTrackColor: primary,
            thumbColor: primary,
            onChanged: (v) => _applySpeed(context, v, persist: false),
            onChangeEnd: (v) => _applySpeed(context, v, persist: true),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final preset in _presets)
              _SpeedPresetPill(
                label: formatPlaybackSpeed(preset),
                selected: (speed - preset).abs() < 0.025,
                primary: primary,
                labelColor: labelColor,
                onTap: () => _applySpeed(context, preset),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildVerticalContent(
    BuildContext context, {
    required double speed,
    required AppStyle appStyle,
    required Color primary,
    required Color labelColor,
    required Color strongColor,
  }) {
    final isModified = (speed - 1.0).abs() >= 0.01;
    final sliderValue = speed
        .clamp(kMinPlaybackRate, kMaxPlaybackRate)
        .toDouble();

    // LiquidGlassSlider relies on horizontal drag geometry; use a styled
    // Material Slider inside RotatedBox for Apple Music so vertical dragging
    // works smoothly and reliably in the popup route.
    final sliderWidget = appStyle == AppStyle.AppleMusic
        ? SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: primary,
              inactiveTrackColor: Colors.white24,
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: sliderValue,
              min: kMinPlaybackRate,
              max: kMaxPlaybackRate,
              divisions: 30,
              onChanged: (v) => _applySpeed(context, v, persist: false),
              onChangeEnd: (v) => _applySpeed(context, v, persist: true),
            ),
          )
        : GenericSlider(
            value: sliderValue,
            min: kMinPlaybackRate,
            max: kMaxPlaybackRate,
            divisions: 30,
            activeTrackColor: primary,
            thumbColor: primary,
            onChanged: (v) => _applySpeed(context, v, persist: false),
            onChangeEnd: (v) => _applySpeed(context, v, persist: true),
          );

    return Column(
      children: [
        InkWell(
          onTap: isModified ? () => _applySpeed(context, 1.0) : null,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(
              formatPlaybackSpeed(speed),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isModified ? primary : strongColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '2x',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: labelColor,
          ),
        ),
        Expanded(
          child: Center(
            child: RotatedBox(
              quarterTurns: 3,
              child: sliderWidget,
            ),
          ),
        ),
        Text(
          '0.5x',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: labelColor,
          ),
        ),
      ],
    );
  }
}

class _SpeedPresetPill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color primary;
  final Color labelColor;
  final VoidCallback onTap;

  const _SpeedPresetPill({
    required this.label,
    required this.selected,
    required this.primary,
    required this.labelColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? primary.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? primary : labelColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
