// Copyright © 2026 wizeshi

library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/playback/track_cache_indicator.dart'
    show TrackBadges;

enum SkipPreviewDirection { previous, next }

@immutable
class SkipPreviewTarget {
  final String label;
  final GenericSong track;

  const SkipPreviewTarget({required this.label, required this.track});

  @override
  bool operator ==(Object other) =>
      other is SkipPreviewTarget &&
      other.label == label &&
      other.track.id == track.id &&
      other.track.title == track.title &&
      other.track.thumbnailUrl == track.thumbnailUrl;

  @override
  int get hashCode =>
      Object.hash(label, track.id, track.title, track.thumbnailUrl);
}

/// Resolves the exact track that clicking Previous or Next will act on,
/// matching [WispAudioHandler.skipNext] and [WispAudioHandler.skipPrevious].
///
/// Note: [queue] is already shuffled in-place when shuffle mode is enabled.
SkipPreviewTarget? resolveSkipPreviewTarget({
  required SkipPreviewDirection direction,
  required List<GenericSong> queue,
  required int currentIndex,
  required RepeatMode repeatMode,
  required bool isDJMode,
  Duration? position,
  AppLocalizations? l10n,
}) {
  if (queue.isEmpty) return null;

  final upNextLabel = l10n?.playerUpNext ?? 'Up next';
  final restartLabel = l10n?.playerRestart ?? 'Restart';
  final previousLabel = l10n?.playerPrevious ?? 'Previous';

  if (direction == SkipPreviewDirection.next) {
    final nextIndex = currentIndex + 1;
    if (nextIndex >= queue.length) {
      if (isDJMode) {
        return null;
      }
      if (repeatMode == RepeatMode.all) {
        return SkipPreviewTarget(label: upNextLabel, track: queue[0]);
      }
      return null;
    }
    if (nextIndex < 0) {
      return SkipPreviewTarget(label: upNextLabel, track: queue[0]);
    }
    return SkipPreviewTarget(label: upNextLabel, track: queue[nextIndex]);
  }

  // Previous: position-aware (> 3s restarts current track).
  final safeCurrentIndex =
      (currentIndex >= 0 && currentIndex < queue.length) ? currentIndex : 0;
  if (position != null && position.inSeconds > 3) {
    return SkipPreviewTarget(label: restartLabel, track: queue[safeCurrentIndex]);
  }

  final prevIndex = currentIndex - 1;
  if (prevIndex < 0) {
    if (repeatMode == RepeatMode.all) {
      final wrappedIndex = queue.length - 1;
      return SkipPreviewTarget(
        label: wrappedIndex == safeCurrentIndex ? restartLabel : previousLabel,
        track: queue[wrappedIndex],
      );
    }
    return SkipPreviewTarget(
      label: safeCurrentIndex == 0 ? restartLabel : previousLabel,
      track: queue[0],
    );
  }

  if (prevIndex >= queue.length) {
    return SkipPreviewTarget(label: previousLabel, track: queue.last);
  }
  return SkipPreviewTarget(label: previousLabel, track: queue[prevIndex]);
}

/// Wraps a desktop player bar skip button and displays a non-interactive
/// compact track preview card above it on hover.
class SkipButtonPreviewHost extends StatefulWidget {
  final SkipPreviewDirection direction;
  final Widget child;
  final Duration showDelay;

  const SkipButtonPreviewHost({
    super.key,
    required this.direction,
    required this.child,
    this.showDelay = const Duration(milliseconds: 250),
  });

  @override
  State<SkipButtonPreviewHost> createState() => _SkipButtonPreviewHostState();
}

class _SkipButtonPreviewHostState extends State<SkipButtonPreviewHost>
    with SingleTickerProviderStateMixin {
  Timer? _showTimer;
  OverlayEntry? _overlayEntry;
  late final AnimationController _animController;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;
  bool _isHovering = false;

  ValueListenable<Duration>? _positionListenable;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      reverseDuration: const Duration(milliseconds: 90),
    );
    final curved = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _opacity = curved;
    _scale = Tween<double>(begin: 0.94, end: 1.0).animate(curved);
  }

  @override
  void deactivate() {
    _hideOverlay(immediate: true);
    super.deactivate();
  }

  @override
  void dispose() {
    _showTimer?.cancel();
    _showTimer = null;
    _detachPositionListener();
    _removeOverlayEntry();
    _animController.dispose();
    super.dispose();
  }

  void _attachPositionListener() {
    if (widget.direction != SkipPreviewDirection.previous) return;
    try {
      final listenable = context
          .read<PlaybackCoordinator>()
          .effectivePositionListenable;
      if (!identical(_positionListenable, listenable)) {
        _detachPositionListener();
        _positionListenable = listenable;
        _positionListenable!.addListener(_onPositionTick);
      }
    } catch (_) {}
  }

  void _detachPositionListener() {
    _positionListenable?.removeListener(_onPositionTick);
    _positionListenable = null;
  }

  bool _lastOverRestartThreshold = false;

  void _onPositionTick() {
    if (!_isHovering || _overlayEntry == null) return;
    final overThreshold =
        (_positionListenable?.value.inSeconds ?? 0) > 3;
    if (overThreshold != _lastOverRestartThreshold) {
      _lastOverRestartThreshold = overThreshold;
      _overlayEntry?.markNeedsBuild();
    }
  }

  void _onEnter() {
    if (!isDesktopPlatform) return;
    _isHovering = true;
    _showTimer?.cancel();
    _showTimer = Timer(widget.showDelay, () {
      if (!mounted || !_isHovering) return;
      _showOverlay();
    });
  }

  void _onExit() {
    _isHovering = false;
    _showTimer?.cancel();
    _showTimer = null;
    _hideOverlay(immediate: false);
  }

  void _showOverlay() {
    if (_overlayEntry != null || !mounted) return;
    final overlay = Overlay.maybeOf(context);
    final box = context.findRenderObject() as RenderBox?;
    if (overlay == null || box == null || !box.hasSize) return;

    _attachPositionListener();
    _lastOverRestartThreshold =
        (_positionListenable?.value.inSeconds ?? 0) > 3;

    final theme = Theme.of(context);
    final anchorOffset = box.localToGlobal(Offset.zero);
    final anchorSize = box.size;
    final mediaSize = MediaQuery.sizeOf(context);
    final fallbackLabel = widget.direction == SkipPreviewDirection.next
        ? context.l10n.playerNext
        : context.l10n.playerPrevious;

    _overlayEntry = OverlayEntry(
      builder: (overlayContext) {
        final anchorCenterX = anchorOffset.dx + (anchorSize.width / 2);
        const maxCardWidth = 264.0;
        const edgeMargin = 12.0;
        final desiredLeft = anchorCenterX - (maxCardWidth / 2);
        final maxLeft = (mediaSize.width - maxCardWidth - edgeMargin)
            .clamp(edgeMargin, double.infinity);
        final clampedLeft = desiredLeft.clamp(edgeMargin, maxLeft);
        final bottom = (mediaSize.height - anchorOffset.dy + 10.0)
            .clamp(edgeMargin, mediaSize.height - edgeMargin);

        return Positioned(
          left: clampedLeft,
          bottom: bottom,
          width: maxCardWidth,
          child: IgnorePointer(
            child: Theme(
              data: theme,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FadeTransition(
                  opacity: _opacity,
                  child: ScaleTransition(
                    scale: _scale,
                    alignment: Alignment.bottomCenter,
                    child: Material(
                      color: Colors.transparent,
                      child: _SkipPreviewOverlayContent(
                        direction: widget.direction,
                        fallbackLabel: fallbackLabel,
                        positionListenable: _positionListenable,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    overlay.insert(_overlayEntry!);
    unawaited(_animController.forward(from: 0));
  }

  void _hideOverlay({required bool immediate}) {
    _detachPositionListener();
    if (_overlayEntry == null) return;
    if (immediate) {
      _animController.stop();
      _removeOverlayEntry();
      return;
    }
    unawaited(
      _animController.reverse().whenComplete(() {
        if (!_isHovering && mounted) {
          _removeOverlayEntry();
        } else if (!_isHovering) {
          _removeOverlayEntry();
        }
      }),
    );
  }

  void _removeOverlayEntry() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  @override
  Widget build(BuildContext context) {
    final semanticsLabel = widget.direction == SkipPreviewDirection.next
        ? context.l10n.playerNext
        : context.l10n.playerPrevious;
    if (!isDesktopPlatform) {
      return Semantics(label: semanticsLabel, button: true, child: widget.child);
    }
    return Semantics(
      label: semanticsLabel,
      button: true,
      child: MouseRegion(
        onEnter: (_) => _onEnter(),
        onExit: (_) => _onExit(),
        child: widget.child,
      ),
    );
  }
}

class _SkipPreviewOverlayContent extends StatelessWidget {
  final SkipPreviewDirection direction;
  final String fallbackLabel;
  final ValueListenable<Duration>? positionListenable;

  const _SkipPreviewOverlayContent({
    required this.direction,
    required this.fallbackLabel,
    this.positionListenable,
  });

  @override
  Widget build(BuildContext context) {
    return Selector<WispAudioHandler, SkipPreviewTarget?>(
      selector: (context, player) {
        final pos = direction == SkipPreviewDirection.previous
            ? (positionListenable?.value ?? player.position)
            : null;
        return resolveSkipPreviewTarget(
          direction: direction,
          queue: player.queueTracks,
          currentIndex: player.currentIndex,
          repeatMode: player.repeatMode,
          isDJMode: player.isDJMode,
          position: pos,
          l10n: context.l10n,
        );
      },
      builder: (context, target, _) {
        if (target == null) {
          return _FallbackSkipPill(label: fallbackLabel);
        }
        return _CompactSkipPreviewCard(target: target);
      },
    );
  }
}

class _FallbackSkipPill extends StatelessWidget {
  final String label;

  const _FallbackSkipPill({required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.borderSubtle),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.22),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _CompactSkipPreviewCard extends StatelessWidget {
  final SkipPreviewTarget target;

  const _CompactSkipPreviewCard({required this.target});

  String _formatDuration(int totalSeconds) {
    if (totalSeconds <= 0) return '';
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final track = target.track;
    final artists = track.artists
        .map((a) => a.name.trim())
        .where((n) => n.isNotEmpty)
        .join(', ');
    final durationText = track.isNarration
        ? ''
        : _formatDuration(track.durationSecs);

    return Container(
      constraints: const BoxConstraints(maxWidth: 264, minWidth: 164),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: colors.borderSubtle),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Text(
              target.label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ),
          Row(
            children: [
              SizedBox(
                width: 38,
                height: 38,
                child: track.isNarration
                    ? const DJArtworkAvatar(isSpeaking: false)
                    : ArtworkThumbnail(
                        source: ArtworkSource.fromUrl(track.thumbnailUrl),
                        size: ArtworkSize.small,
                        sizeOverride: 38,
                        borderRadius: BorderRadius.circular(6),
                        fallbackIcon: Icons.music_note,
                      ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (artists.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Row(
                        children: [
                          if (!track.isNarration) TrackBadges(track: track),
                          Expanded(
                            child: Text(
                              artists,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (durationText.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  durationText,
                  style: TextStyle(
                    color: colors.textMuted,
                    fontSize: 11,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
