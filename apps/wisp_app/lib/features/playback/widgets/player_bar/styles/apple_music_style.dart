// Copyright © 2026 wizeshi

part of '../../player_bar.dart';

/// True liquid glass surface (refracting [LiquidGlassLens]) used by the Apple
/// Music mobile player bar.
class _AppleGlassLens extends StatelessWidget {
  final double cornerRadius;
  final Widget child;

  const _AppleGlassLens({required this.cornerRadius, required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = context.colors.isDark;
    return LiquidGlassLens(
      style: LiquidGlassStyle(
        shape: LiquidGlassShape.continuousRoundedRectangle(
          cornerRadius: cornerRadius,
        ),
        blur: 6,
        color: isDark
            ? Colors.black.withValues(alpha: 0.18)
            : Colors.white.withValues(alpha: 0.72),
      ),
      child: child,
    );
  }
}

/// Apple Music desktop player bar: opaque surface, monochrome accents (primary
/// color is disregarded), top-margin scrubbing bar.
class _AppleMusicDesktopPlayerBar extends StatelessWidget {
  final GenericSong? currentTrack;

  const _AppleMusicDesktopPlayerBar({required this.currentTrack});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final handoffMessage = context.select<ConnectSessionProvider, String?>(
      (connect) => _handoffStatusMessage(connect),
    );

    final barContent = Container(
      height: desktopPlayerBarHeight,
      decoration: BoxDecoration(
        color: colors.playerBar,
        border: Border(
          top: BorderSide(
            color: colors.borderSubtle,
            width: 1,
          ),
        ),
      ),
      child: Stack(
        children: [
          // Top margin progress bar sits on the border between bar & content
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _PlayerBarTopProgressBar(accentColor: colors.textPrimary),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: _DesktopTrackInfo(
                        currentTrack: currentTrack,
                        appStyle: AppStyle.AppleMusic,
                      ),
                    ),
                  ),
                ),

                // Center playback controls: natural width, dead center
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: _AppleMusicDesktopPlaybackControls(),
                ),

                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: _DesktopRightControls(
                        currentTrack: currentTrack,
                        appStyle: AppStyle.AppleMusic,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return SizedBox(
      height: 88,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          barContent,
          if (handoffMessage != null)
            Positioned(
              top: -32,
              right: 16,
              child: _HandoffStatusIndicator(
                message: handoffMessage,
                backgroundColor: colors.surfaceElevated,
              ),
            ),
        ],
      ),
    );
  }
}

/// Center playback controls for the Apple Music desktop player bar.
class _AppleMusicDesktopPlaybackControls extends StatelessWidget {
  const _AppleMusicDesktopPlaybackControls();

  static Widget _controlButton(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    required double size,
    bool active = false,
  }) {
    final colors = context.colors;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? colors.textPrimary : Colors.transparent,
      ),
      child: GenericIconButton(
        style: AppStyle.AppleMusic,
        mouseCursor: onPressed == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        padding: EdgeInsets.zero,
        tooltip: tooltip,
        iconSize: size,
        icon: Icon(
          icon,
          color: active ? colors.canvas : colors.textSecondary,
        ),
        onPressed: onPressed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = context.colors;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Selector<global_audio_player.WispAudioHandler, _PlayPauseData>(
          selector: (context, player) {
            final track = player.currentTrack;
            final queueFirst = player.queueTracks.isNotEmpty
                ? player.queueTracks.first
                : null;
            return _PlayPauseData(
              isPlaying: player.isPlaying,
              isLoading: player.isLoading,
              isBuffering: player.isBuffering,
              isTransitioning: player.isTrackTransitioning,
              isOnline: player.isOnline,
              currentTrackId: track?.id,
              currentTrackCached: track == null
                  ? true
                  : player.isTrackCached(track.id),
              queueNotEmpty: player.queueTracks.isNotEmpty,
              queueFirstId: queueFirst?.id,
              shuffleEnabled: player.shuffleEnabled,
              repeatMode: player.repeatMode,
              isDJMode: player.isDJMode,
            );
          },
          builder: (context, data, child) {
            final coordinator = context.read<PlaybackCoordinator>();
            final shuffleActive = !data.isDJMode && data.shuffleEnabled;
            final repeatActive =
                !data.isDJMode &&
                data.repeatMode != global_audio_player.RepeatMode.off;
            final repeatIcon =
                data.repeatMode == global_audio_player.RepeatMode.one
                ? tokens.repeatOneIcon
                : tokens.repeatIcon;

            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: 24,
              children: [
                _controlButton(
                  context,
                  icon: tokens.shuffleIcon,
                  tooltip: data.isDJMode ? 'Unavailable in DJ mode' : 'Shuffle',
                  size: 20,
                  active: shuffleActive,
                  onPressed: data.isDJMode ? null : coordinator.toggleShuffle,
                ),
                Column(
                  children: [
                    Row(
                      spacing: 16,
                      children: [
                        GenericIconButton(
                          style: AppStyle.AppleMusic,
                          mouseCursor: data.queueNotEmpty
                              ? SystemMouseCursors.click
                              : SystemMouseCursors.basic,
                          tooltip: 'Previous',
                          icon: Icon(
                            tokens.playPrevIcon,
                            color: data.queueNotEmpty
                                ? colors.textPrimary
                                : colors.textMuted,
                            size: 22,
                          ),
                          onPressed: data.queueNotEmpty
                              ? coordinator.skipPrevious
                              : null,
                        ),
                        const _AppleMusicDesktopPlayPauseButton(),
                        GenericIconButton(
                          style: AppStyle.AppleMusic,
                          mouseCursor: data.queueNotEmpty
                              ? SystemMouseCursors.click
                              : SystemMouseCursors.basic,
                          tooltip: 'Next',
                          icon: Icon(
                            tokens.playNextIcon,
                            color: data.queueNotEmpty
                                ? colors.textPrimary
                                : colors.textMuted,
                            size: 22,
                          ),
                          onPressed: data.queueNotEmpty
                              ? coordinator.skipNext
                              : null,
                        ),
                      ],
                    ),

                    const SizedBox(height: 4),

                    AudioQualityBadge(
                      preferredColor: colors.textPrimary,
                      child:
                          Selector<
                            global_audio_player.WispAudioHandler,
                            ActiveTrackQualityInfo?
                          >(
                            selector: (context, player) =>
                                player.activeTrackQuality,
                            builder: (context, quality, child) {
                              if (quality == null) {
                                return const SizedBox.shrink();
                              }

                              String label = 'Standard';

                              if (quality.isHiRes) {
                                label = 'Hi-Res Lossless';
                              } else if (quality.isLossless) {
                                label = 'Lossless';
                              } else if (quality.bitrate != null) {
                                if (quality.bitrate! >= 320) {
                                  label = 'High Quality';
                                } else if (quality.bitrate! < 320) {
                                  label = 'Standard';
                                }
                              }

                              Widget? icon;

                              if (quality.isHiRes || quality.isLossless) {
                                icon = SvgPicture.network(
                                  "https://upload.wikimedia.org/wikipedia/commons/0/0d/Apple_Lossless_logo.svg",
                                  fit: BoxFit.fill,
                                  colorFilter: ColorFilter.mode(
                                    colors.textPrimary,
                                    BlendMode.srcIn,
                                  ),
                                );
                              } else if (quality.bitrate != null &&
                                  quality.bitrate! >= 320) {
                                icon = Icon(
                                  CupertinoIcons.checkmark_seal_fill,
                                  color: colors.textPrimary,
                                  size: 12,
                                );
                              }

                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.inputFill,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: colors.borderSubtle,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (icon != null) ...[
                                      icon,
                                      const SizedBox(width: 4),
                                    ],

                                    Text(
                                      label,
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                    ),
                  ],
                ),
                _controlButton(
                  context,
                  icon: repeatIcon,
                  tooltip: data.isDJMode ? 'Unavailable in DJ mode' : 'Repeat',
                  size: 20,
                  active: repeatActive,
                  onPressed: data.isDJMode ? null : coordinator.toggleRepeat,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Center Play/Pause button for the Apple Music desktop player bar.
class _AppleMusicDesktopPlayPauseButton extends StatelessWidget {
  const _AppleMusicDesktopPlayPauseButton();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = context.colors;

    return Selector2<
      global_audio_player.WispAudioHandler,
      PlaybackCoordinator,
      _PlayPauseData
    >(
      selector: (context, player, coordinator) {
        final track = player.currentTrack;
        final queueFirst = player.queueTracks.isNotEmpty
            ? player.queueTracks.first
            : null;
        return _PlayPauseData(
          isPlaying: coordinator.effectiveIsPlaying,
          isLoading: player.isLoading,
          isBuffering: player.isBuffering,
          isTransitioning: player.isTrackTransitioning,
          isOnline: player.isOnline,
          currentTrackId: track?.id,
          currentTrackCached: track == null
              ? true
              : player.isTrackCached(track.id),
          queueNotEmpty: player.queueTracks.isNotEmpty,
          queueFirstId: queueFirst?.id,
        );
      },
      builder: (context, data, child) {
        final useHandoffState = context.select<PlaybackCoordinator, bool>(
          (coordinator) => coordinator.useLinkedPlaybackState,
        );
        final isOfflineBlocked = _isPlayPauseOfflineBlocked(
          data,
          useHandoffState,
        );
        final isLoading =
            !useHandoffState &&
            (data.isLoading || data.isBuffering || data.isTransitioning);

        final VoidCallback? onPressed = isLoading
            ? null
            : _resolvePlayPauseAction(context, data, useHandoffState);

        final IconData icon = data.isPlaying
            ? tokens.pauseIcon
            : tokens.playIcon;

        if (isLoading) {
          return SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(colors.textPrimary),
                ),
              ),
            ),
          );
        }

        return GenericIconButton(
          style: AppStyle.AppleMusic,
          mouseCursor: SystemMouseCursors.click,
          padding: EdgeInsets.zero,
          iconSize: 44,
          icon: Icon(
            icon,
            color: isOfflineBlocked ? colors.textMuted : colors.textPrimary,
          ),
          onPressed: onPressed,
          tooltip: isOfflineBlocked
              ? 'Offline: track not cached'
              : (data.isPlaying ? 'Pause' : 'Play'),
        );
      },
    );
  }
}

/// Play button with a circular progress ring for the Apple Music mobile bar.
class _AppleMusicCircularPlayButton extends StatelessWidget {
  const _AppleMusicCircularPlayButton();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Selector2<
      global_audio_player.WispAudioHandler,
      PlaybackCoordinator,
      _PlayPauseData
    >(
      selector: (context, player, coordinator) {
        final track = player.currentTrack;
        final queueFirst = player.queueTracks.isNotEmpty
            ? player.queueTracks.first
            : null;
        return _PlayPauseData(
          isPlaying: coordinator.effectiveIsPlaying,
          isLoading: player.isLoading,
          isBuffering: player.isBuffering,
          isTransitioning: player.isTrackTransitioning,
          isOnline: player.isOnline,
          currentTrackId: track?.id,
          currentTrackCached: track == null
              ? true
              : player.isTrackCached(track.id),
          queueNotEmpty: player.queueTracks.isNotEmpty,
          queueFirstId: queueFirst?.id,
        );
      },
      builder: (context, data, child) {
        final useHandoffState = context.select<PlaybackCoordinator, bool>(
          (coordinator) => coordinator.useLinkedPlaybackState,
        );
        final isOfflineBlocked = _isPlayPauseOfflineBlocked(
          data,
          useHandoffState,
        );
        final isLoading =
            !useHandoffState &&
            (data.isLoading || data.isBuffering || data.isTransitioning);

        final VoidCallback? onPressed = isLoading
            ? null
            : _resolvePlayPauseAction(context, data, useHandoffState);

        final IconData icon = data.isPlaying
            ? context.tokens.pauseIcon
            : context.tokens.playIcon;

        return SizedBox(
          width: 44,
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: [
              _PlayerBarCircularProgressRing(
                ringColor: colors.textPrimary,
                isLoading: isLoading,
              ),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.isDark
                      ? Colors.white.withValues(alpha: 0.15)
                      : Colors.black.withValues(alpha: 0.08),
                ),
                child: GenericIconButton(
                  style: AppStyle.AppleMusic,
                  padding: EdgeInsets.zero,
                  iconSize: 20,
                  icon: Icon(
                    icon,
                    color: isOfflineBlocked
                        ? colors.textMuted
                        : colors.textPrimary,
                  ),
                  onPressed: onPressed,
                  tooltip: isOfflineBlocked
                      ? 'Offline: track not cached'
                      : (data.isPlaying ? 'Pause' : 'Play'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Apple Music mobile player bar: a see-through liquid glass card.
class _AppleMusicMobilePlayerBar extends StatefulWidget {
  final dynamic currentTrack;

  const _AppleMusicMobilePlayerBar({required this.currentTrack});

  @override
  State<_AppleMusicMobilePlayerBar> createState() =>
      _AppleMusicMobilePlayerBarState();
}

class _AppleMusicMobilePlayerBarState
    extends State<_AppleMusicMobilePlayerBar> {
  @override
  Widget build(BuildContext context) {
    final swipePreview = context
        .select<global_audio_player.WispAudioHandler, _SwipePreviewData>(
          _selectSwipePreview,
        );
    final quality = context
        .select<global_audio_player.WispAudioHandler, ActiveTrackQualityInfo?>(
          (player) => player.activeTrackQuality,
        );
    final playback = context.read<PlaybackCoordinator>();
    final primary = Theme.of(context).colorScheme.primary;
    final colors = context.colors;

    final handoffMessage = context.select<ConnectSessionProvider, String?>(
      (connect) => _handoffStatusMessage(connect),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Center(
          child: MobileSwipeablePlayerBar(
            currentTrack: widget.currentTrack is GenericSong
                ? widget.currentTrack as GenericSong
                : null,
            previousTrack: swipePreview.previousTrack,
            nextTrack: swipePreview.nextTrack,
            onSkipNext: playback.skipNext,
            onSkipPrevious: playback.skipPrevious,
            builder: (builderContext, swipe) {
              // Transparent body: the lens provides the glass material.
              final cardBody = SizedBox(
                width: MediaQuery.sizeOf(builderContext).width - 32,
                height: 60,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10.0,
                    vertical: 6.0,
                  ),
                  child: Row(
                    children: [
                      MobileSwipeArtworkOverlay(
                        swipe: swipe,
                        size: 46,
                        borderRadius: BorderRadius.circular(10),
                        child: _buildMobileArt(
                          builderContext,
                          widget.currentTrack,
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Track title & artist (with swipe animation)
                      Expanded(
                        child: MobileSwipeTrackInfoStack(
                          swipe: swipe,
                          accentColor: primary,
                          secondaryColor: colors.textSecondary,
                          currentChild: _buildMobileTrackInfo(
                            builderContext,
                            widget.currentTrack,
                            quality: quality,
                          ),
                          previewChild: swipe.previewTrack == null
                              ? null
                              : _buildMobileTrackInfo(
                                  builderContext,
                                  swipe.previewTrack,
                                  quality: quality,
                                ),
                        ),
                      ),

                      _ConnectMenuButton(
                        iconSize: 22,
                        appStyle: AppStyle.AppleMusic,
                        inactiveColor: colors.textSecondary,
                        activeColorOverride: colors.textPrimary,
                      ),
                      LikeButton(
                        track: widget.currentTrack as GenericSong?,
                        iconSize: 22,
                        padding: const EdgeInsets.all(2),
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        color: colors.textPrimary,
                      ),
                      const SizedBox(width: 4),

                      // Circular progress indicator surrounding the play button
                      const _AppleMusicCircularPlayButton(),
                    ],
                  ),
                ),
              );

              return ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => FullScreenPlayer.show(builderContext),
                    child: _AppleGlassLens(cornerRadius: 16, child: cardBody),
                  ),
                ),
              );
            },
          ),
        ),
        if (handoffMessage != null)
          Positioned(
            top: -24,
            left: 0,
            right: 0,
            child: Center(
              child: _HandoffStatusIndicator(
                message: handoffMessage,
                backgroundColor: colors.surfaceElevated,
                mobile: true,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMobileArt(BuildContext context, dynamic currentTrack) {
    final imageUrl = currentTrack?.thumbnailUrl ?? '';
    return PlayerArtworkHero(
      borderRadius: BorderRadius.circular(10),
      child: ArtworkThumbnail(
        source: ArtworkSource.fromUrl(imageUrl),
        size: ArtworkSize.small,
        sizeOverride: 46,
        borderRadius: BorderRadius.circular(10),
        fallbackIcon: Icons.music_note,
      ),
    );
  }

  Widget _buildMobileTrackInfo(
    BuildContext context,
    dynamic currentTrack, {
    ActiveTrackQualityInfo? quality,
  }) {
    final colors = context.colors;
    if (currentTrack == null || currentTrack is! GenericSong) {
      return Text(
        'No track playing',
        style: TextStyle(color: colors.textMuted, fontSize: 14),
      );
    }

    final GenericSong track = currentTrack;
    final qualityLabel = _formatTrackQualityLabel(quality);

    return ConnectDeviceIndicator(
      builder: (context, showConnectStatus, connectStatusWidget) {
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MarqueeText(
              text: showConnectStatus
                  ? "${track.title}  •  ${track.artists.map((a) => a.name).join(', ')}"
                  : track.title,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            Row(
              children: [
                TrackBadges(track: track),
                showConnectStatus
                    ? Expanded(child: connectStatusWidget)
                    : Expanded(
                        child: MarqueeText(
                          text:
                              "${track.artists.map((a) => a.name).join(', ')} • $qualityLabel",
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
              ],
            ),
          ],
        );
      },
    );
  }
}
