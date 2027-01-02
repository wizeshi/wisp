// Copyright © 2026 wizeshi

part of '../../player_bar.dart';

/// Top-margin edge-to-edge scrubbing bar shared by the Original (M3E) and
/// Apple Music desktop player bars. Only the accent color differs.
class _PlayerBarTopProgressBar extends StatefulWidget {
  final Color accentColor;

  const _PlayerBarTopProgressBar({required this.accentColor});

  @override
  State<_PlayerBarTopProgressBar> createState() =>
      _PlayerBarTopProgressBarState();
}

class _PlayerBarTopProgressBarState
    extends State<_PlayerBarTopProgressBar> {
  final ValueNotifier<bool> _interactingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double?> _hoverRelativeXNotifier =
      ValueNotifier<double?>(null);
  bool _isHovering = false;
  bool _isDragging = false;

  @override
  void dispose() {
    _interactingNotifier.dispose();
    _hoverRelativeXNotifier.dispose();
    super.dispose();
  }

  void _syncInteracting() {
    _interactingNotifier.value = _isHovering || _isDragging;
  }

  void _seekTo(double relativeX, Duration duration) {
    final clamped = relativeX.clamp(0.0, 1.0);
    final target = Duration(
      milliseconds: (clamped * duration.inMilliseconds).round(),
    );
    context.read<PlaybackCoordinator>().seek(target);
  }

  @override
  Widget build(BuildContext context) {
    final activeColor = widget.accentColor;
    final coordinator = context.read<PlaybackCoordinator>();
    final player = context.read<global_audio_player.WispAudioHandler>();

    return Selector<global_audio_player.WispAudioHandler, ({Duration duration, bool isLoading, bool isNarration})>(
      selector: (context, p) => (
        duration: p.duration,
        isLoading: p.isLoading || p.isBuffering,
        isNarration: p.currentTrack?.isNarration ?? false,
      ),
      builder: (context, meta, child) {
        if (meta.isNarration) {
          return RepaintBoundary(
            child: SizedBox(
              height: 14,
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  height: 3,
                  width: double.infinity,
                  child: LinearProgressIndicator(
                    backgroundColor: context.colors.borderSubtle,
                    valueColor: AlwaysStoppedAnimation<Color>(activeColor),
                  ),
                ),
              ),
            ),
          );
        }
        final prefState = context.select<
          PreferencesProvider,
          ({
            bool checked,
            BackgroundWidgetBehavior behavior,
            bool throttleFocused,
            int fps,
          })
        >(
          (prefs) => (
            checked: prefs.pausedBackgroundWidgetsEnabled.contains(
              PausedBackgroundWidget.playerProgressBar,
            ),
            behavior: prefs.backgroundWidgetBehavior,
            throttleFocused: prefs.throttleFocusedPlaybackAnimations,
            fps: prefs.throttledAnimationFps,
          ),
        );

        return RepaintBoundary(
          child: ValueListenableBuilder<bool>(
            valueListenable: _interactingNotifier,
            builder: (context, interacting, _) {
              final useWrapper =
                  (prefState.checked || prefState.throttleFocused) &&
                  !interacting;

              return ValueListenableBuilder<Duration>(
                valueListenable: coordinator.effectivePositionListenable,
                builder: (context, position, _) {
                  final data = _PositionData(
                    position: position,
                    bufferedPosition: player.bufferedPosition,
                    duration: meta.duration,
                    isLoading: meta.isLoading,
                  );

                  if (useWrapper) {
                    return FocusFreezeBuilder<_PositionData>(
                      value: data,
                      freezeWhenUnfocused: prefState.checked,
                      throttledFps:
                          prefState.behavior == BackgroundWidgetBehavior.throttle
                          ? prefState.fps
                          : null,
                      throttleWhenFocused: prefState.throttleFocused,
                      focusedThrottledFps: prefState.throttleFocused
                          ? prefState.fps
                          : null,
                      builder: (context, frozenData) {
                        return _buildBarContent(
                          context,
                          frozenData,
                          activeColor,
                          interacting,
                        );
                      },
                    );
                  }

                  return _buildBarContent(
                    context,
                    data,
                    activeColor,
                    interacting,
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildBarContent(
    BuildContext context,
    _PositionData data,
    Color activeColor,
    bool interacting,
  ) {
    final duration = data.duration;
    final position = data.position;
    final rawProgress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final bufferedProgress = duration.inMilliseconds > 0
        ? (data.bufferedPosition.inMilliseconds / duration.inMilliseconds)
              .clamp(0.0, 1.0)
        : 0.0;

    final colors = context.colors;
    final barHeight = interacting ? 6.0 : 3.0;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        _isHovering = true;
        _syncInteracting();
      },
      onExit: (_) {
        _isHovering = false;
        _hoverRelativeXNotifier.value = null;
        _syncInteracting();
      },
      onHover: (event) {
        final box = context.findRenderObject() as RenderBox?;
        if (box != null && box.size.width > 0) {
          _hoverRelativeXNotifier.value = (event.localPosition.dx /
                  box.size.width)
              .clamp(0.0, 1.0);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) {
          final box = context.findRenderObject() as RenderBox?;
          if (box != null && box.size.width > 0) {
            final rel = details.localPosition.dx / box.size.width;
            _seekTo(rel, duration);
          }
        },
        onHorizontalDragStart: (details) {
          final box = context.findRenderObject() as RenderBox?;
          final rel = (box != null && box.size.width > 0)
              ? (details.localPosition.dx / box.size.width).clamp(0.0, 1.0)
              : null;
          _isDragging = true;
          if (rel != null) _hoverRelativeXNotifier.value = rel;
          _syncInteracting();
        },
        onHorizontalDragUpdate: (details) {
          final box = context.findRenderObject() as RenderBox?;
          if (box != null && box.size.width > 0) {
            _hoverRelativeXNotifier.value = (details.localPosition.dx /
                    box.size.width)
                .clamp(0.0, 1.0);
          }
        },
        onHorizontalDragEnd: (_) {
          final targetRel = _hoverRelativeXNotifier.value;
          _isDragging = false;
          if (!_isHovering) _hoverRelativeXNotifier.value = null;
          _syncInteracting();
          if (targetRel != null) {
            _seekTo(targetRel, duration);
          }
        },
        onHorizontalDragCancel: () {
          _isDragging = false;
          if (!_isHovering) _hoverRelativeXNotifier.value = null;
          _syncInteracting();
        },
        child: SizedBox(
          height: 14, // Generous interactive hit target along the top border
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              // Single CustomPaint bar skips repaints below 1 physical pixel.
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: barHeight),
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                builder: (context, animatedHeight, _) {
                  return ValueListenableBuilder<double?>(
                    valueListenable: _hoverRelativeXNotifier,
                    builder: (context, hoverRelX, _) {
                      final progress = (_isDragging && hoverRelX != null)
                          ? hoverRelX
                          : rawProgress;
                      return SizedBox(
                        height: animatedHeight,
                        width: double.infinity,
                        child: CustomPaint(
                          painter: _TopProgressBarPainter(
                            progress: progress,
                            bufferedProgress: bufferedProgress,
                            trackColor: colors.borderSubtle,
                            bufferedColor: colors.textPrimary.withValues(
                              alpha: 0.22,
                            ),
                            activeColor: activeColor,
                            showGlow: interacting,
                            devicePixelRatio: dpr,
                          ),
                        ),
                      );
                    },
                  );
                },
              ),

              // Hover scrub thumbnail tooltip
              if (interacting && duration.inMilliseconds > 0)
                ValueListenableBuilder<double?>(
                  valueListenable: _hoverRelativeXNotifier,
                  builder: (context, hoverRelX, _) {
                    if (hoverRelX == null) return const SizedBox.shrink();
                    return Positioned.fill(
                      child: IgnorePointer(
                        child: CustomSingleChildLayout(
                          delegate: _CenteredHoverTooltipDelegate(
                            relativeX: hoverRelX,
                            topOffset: 10.0,
                            edgeMargin: 8.0,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: colors.borderSubtle,
                                width: 0.6,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: colors.shadow,
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                            child: Text(
                              _formatDuration(
                                Duration(
                                  milliseconds:
                                      (hoverRelX * duration.inMilliseconds)
                                          .round(),
                                ),
                              ),
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CenteredHoverTooltipDelegate extends SingleChildLayoutDelegate {
  final double relativeX;
  final double topOffset;
  final double edgeMargin;

  const _CenteredHoverTooltipDelegate({
    required this.relativeX,
    required this.topOffset,
    required this.edgeMargin,
  });

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final anchorX = relativeX * size.width;
    final maxLeft =
        (size.width - childSize.width - edgeMargin).clamp(edgeMargin, double.infinity);
    final left = (anchorX - childSize.width / 2).clamp(edgeMargin, maxLeft);
    return Offset(left, topOffset);
  }

  @override
  bool shouldRelayout(_CenteredHoverTooltipDelegate oldDelegate) =>
      oldDelegate.relativeX != relativeX ||
      oldDelegate.topOffset != topOffset ||
      oldDelegate.edgeMargin != edgeMargin;
}

class _PlayerBarCircularProgressRing extends StatelessWidget {
  final Color ringColor;
  final bool isLoading;

  const _PlayerBarCircularProgressRing({
    required this.ringColor,
    required this.isLoading,
  });

  @override
  Widget build(BuildContext context) {
    final trackColor = context.colors.borderSubtle;
    if (isLoading) {
      return RepaintBoundary(
        child: SizedBox(
          width: 40,
          height: 40,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            backgroundColor: trackColor,
            valueColor: AlwaysStoppedAnimation<Color>(ringColor),
          ),
        ),
      );
    }

    final coordinator = context.read<PlaybackCoordinator>();
    return Selector<global_audio_player.WispAudioHandler, Duration>(
      selector: (context, player) => player.duration,
      builder: (context, duration, _) {
        final prefState = context.select<
          PreferencesProvider,
          ({
            bool checked,
            BackgroundWidgetBehavior behavior,
            bool throttleFocused,
            int fps,
          })
        >(
          (prefs) => (
            checked: prefs.pausedBackgroundWidgetsEnabled.contains(
              PausedBackgroundWidget.playerProgressBar,
            ),
            behavior: prefs.backgroundWidgetBehavior,
            throttleFocused: prefs.throttleFocusedPlaybackAnimations,
            fps: prefs.throttledAnimationFps,
          ),
        );
        final useWrapper = prefState.checked || prefState.throttleFocused;

        return ValueListenableBuilder<Duration>(
          valueListenable: coordinator.effectivePositionListenable,
          builder: (context, position, _) {
            final data = _PositionData(
              position: position,
              duration: duration,
              isLoading: false,
            );

            if (useWrapper) {
              return FocusFreezeBuilder<_PositionData>(
                value: data,
                freezeWhenUnfocused: prefState.checked,
                throttledFps:
                    prefState.behavior == BackgroundWidgetBehavior.throttle
                    ? prefState.fps
                    : null,
                throttleWhenFocused: prefState.throttleFocused,
                focusedThrottledFps: prefState.throttleFocused
                    ? prefState.fps
                    : null,
                builder: (context, frozenData) {
                  final fDuration = frozenData.duration;
                  final fProgress = fDuration.inMilliseconds > 0
                      ? (frozenData.position.inMilliseconds /
                              fDuration.inMilliseconds)
                          .clamp(0.0, 1.0)
                      : 0.0;
                  return _buildRing(fProgress, trackColor);
                },
              );
            }

            final progress = duration.inMilliseconds > 0
                ? (position.inMilliseconds / duration.inMilliseconds)
                    .clamp(0.0, 1.0)
                : 0.0;
            return _buildRing(progress, trackColor);
          },
        );
      },
    );
  }

  Widget _buildRing(double progress, Color trackColor) {
    return RepaintBoundary(
      child: SizedBox(
        width: 40,
        height: 40,
        child: CircularProgressIndicator(
          value: progress,
          strokeWidth: 2.5,
          backgroundColor: trackColor,
          valueColor: AlwaysStoppedAnimation<Color>(ringColor),
        ),
      ),
    );
  }
}

class _TopProgressBarPainter extends CustomPainter {
  final double progress;
  final double bufferedProgress;
  final Color trackColor;
  final Color bufferedColor;
  final Color activeColor;
  final bool showGlow;
  final double devicePixelRatio;

  double _lastWidth = 0;

  _TopProgressBarPainter({
    required this.progress,
    required this.bufferedProgress,
    required this.trackColor,
    required this.bufferedColor,
    required this.activeColor,
    required this.showGlow,
    required this.devicePixelRatio,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _lastWidth = size.width;
    final trackRect = Offset.zero & size;
    final paint = Paint()..style = PaintingStyle.fill;

    paint.color = trackColor;
    canvas.drawRect(trackRect, paint);

    if (bufferedProgress > progress) {
      paint.color = bufferedColor;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * bufferedProgress, size.height),
        paint,
      );
    }

    if (progress > 0) {
      final activeRect = Rect.fromLTWH(
        0,
        0,
        size.width * progress,
        size.height,
      );
      if (showGlow) {
        final glowPaint = Paint()
          ..color = activeColor.withValues(alpha: 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
        canvas.drawRect(activeRect.inflate(1), glowPaint);
      }
      paint.color = activeColor;
      canvas.drawRect(activeRect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _TopProgressBarPainter oldDelegate) {
    if (oldDelegate.trackColor != trackColor ||
        oldDelegate.bufferedColor != bufferedColor ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.showGlow != showGlow ||
        oldDelegate.devicePixelRatio != devicePixelRatio) {
      return true;
    }
    final width = _lastWidth > 0 ? _lastWidth : oldDelegate._lastWidth;
    if (width <= 0) {
      return oldDelegate.progress != progress ||
          oldDelegate.bufferedProgress != bufferedProgress;
    }
    final minDelta = 1.0 / (width * devicePixelRatio);
    final shouldRepaint =
        (oldDelegate.progress - progress).abs() >= minDelta ||
        (oldDelegate.bufferedProgress - bufferedProgress).abs() >= minDelta;
    if (!shouldRepaint) {
      // Preserve last known width on the retained painter so the next frame
      // does not see _lastWidth == 0 and bypass the sub-pixel skip.
      _lastWidth = width;
    }
    return shouldRepaint;
  }
}

class _MiniProgressBarPainter extends CustomPainter {
  final double progress;
  final double bufferedProgress;
  final Color trackColor;
  final Color bufferedColor;
  final Color progressColor;

  const _MiniProgressBarPainter({
    required this.progress,
    required this.bufferedProgress,
    required this.trackColor,
    required this.bufferedColor,
    required this.progressColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    paint.color = trackColor;
    canvas.drawRect(Offset.zero & size, paint);
    if (bufferedProgress > progress) {
      paint.color = bufferedColor;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * bufferedProgress.clamp(0.0, 1.0), size.height),
        paint,
      );
    }
    if (progress > 0) {
      paint.color = progressColor;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * progress.clamp(0.0, 1.0), size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniProgressBarPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.bufferedProgress != bufferedProgress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.bufferedColor != bufferedColor ||
        oldDelegate.progressColor != progressColor;
  }
}
