// Copyright © 2026 wizeshi

import 'dart:ui' show ImageFilter;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';

class RotatingBlurredCoverBackground extends StatefulWidget {
  final String imageUrl;
  final double blurSigma;

  const RotatingBlurredCoverBackground({
    super.key,
    required this.imageUrl,
    this.blurSigma = 48,
  });

  @override
  State<RotatingBlurredCoverBackground> createState() =>
      _RotatingBlurredCoverBackgroundState();
}

class _RotatingBlurredCoverBackgroundState
    extends State<RotatingBlurredCoverBackground>
    with SingleTickerProviderStateMixin, WindowListener {
  late final AnimationController _rotationController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 50),
  );

  bool _isMinimized = false;
  bool _isPlaying = false;

  // Whether the "freeze while unfocused" behavior is turned on for this
  // widget, per the user's preference. Kept in sync from build().
  bool _freezeWhenUnfocused = false;

  bool get _isDesktop => isDesktopPlatform;

  /// Whether the rotation should be running: actively playing, not minimized,
  /// and either the freeze-when-unfocused preference is off or the app/window
  /// currently has focus.
  bool get _shouldAnimate =>
      _isPlaying &&
      !_isMinimized &&
      (!_freezeWhenUnfocused || AppFocusService.instance.isFocused.value);

  @override
  void initState() {
    super.initState();
    AppFocusService.instance.isFocused.addListener(_syncAnimationState);
    if (_isDesktop) {
      windowManager.addListener(this);
      _syncMinimizedState();
    }
  }

  Future<void> _syncMinimizedState() async {
    try {
      final minimized = await windowManager.isMinimized();
      if (!mounted) return;
      _isMinimized = minimized;
      _syncAnimationState();
    } catch (_) {}
  }

  void _syncAnimationState() {
    if (!mounted) return;
    if (_shouldAnimate) {
      if (!_rotationController.isAnimating) {
        _rotationController.repeat();
      }
    } else {
      _rotationController.stop(canceled: false);
    }
  }

  @override
  void onWindowMinimize() {
    _isMinimized = true;
    _syncAnimationState();
  }

  @override
  void onWindowRestore() {
    _isMinimized = false;
    _syncAnimationState();
  }

  @override
  void dispose() {
    AppFocusService.instance.isFocused.removeListener(_syncAnimationState);
    if (_isDesktop) {
      windowManager.removeListener(this);
    }
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPlaying = context.select<PlaybackCoordinator, bool>(
      (coordinator) => coordinator.effectiveIsPlaying,
    );
    final freezeWhenUnfocused = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.pausedBackgroundWidgetsEnabled.contains(
        PausedBackgroundWidget.rotatingAlbumArtFullScreen,
      ),
    );
    if (freezeWhenUnfocused != _freezeWhenUnfocused || isPlaying != _isPlaying) {
      _freezeWhenUnfocused = freezeWhenUnfocused;
      _isPlaying = isPlaying;
      _syncAnimationState();
    }

    if (widget.imageUrl.isEmpty) {
      return Container(color: const Color(0xFF101010));
    }

    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final maxSide = width > height ? width : height;
          final imageSize = maxSide * 2.4;
          const double preBlurTextureSize = 240.0;
          final double scaledSigma = maxSide > 0
              ? (widget.blurSigma * (preBlurTextureSize / imageSize))
                    .clamp(6.0, widget.blurSigma)
              : widget.blurSigma;

          return AnimatedBuilder(
            animation: _rotationController,
            builder: (context, child) {
              final angle = _rotationController.value * 6.283185307179586;
              final centerX = width;
              final centerY = 0.0;

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: centerX - (imageSize / 2),
                    top: centerY - (imageSize / 2),
                    width: imageSize,
                    height: imageSize,
                    child: Transform.rotate(
                      angle: angle,
                      child: child!,
                    ),
                  ),
                ],
              );
            },
            child: RepaintBoundary(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: preBlurTextureSize,
                  height: preBlurTextureSize,
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: scaledSigma,
                      sigmaY: scaledSigma,
                      tileMode: TileMode.clamp,
                    ),
                    child: ArtworkThumbnail(
                      source: ArtworkSource.fromUrl(widget.imageUrl),
                      size: ArtworkSize.large,
                      sizeOverride: preBlurTextureSize,
                      borderRadius: BorderRadius.zero,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
