// Copyright Â© 2026 wizeshi

part of '../../player_bar.dart';

/// Darkened, slightly desaturated variant of the primary color used as the
/// blurred surface of the M3E mobile player bar (mirrors the Spotify style).
Color _originalTintedPrimary(Color color, {double blend = 0.4}) {
  final hsl = HSLColor.fromColor(color);
  final overlay = hsl
      .withLightness(0.22)
      .withSaturation((hsl.saturation * 0.85).clamp(0.0, 1.0))
      .toColor();
  return Color.lerp(color, overlay, blend) ?? color;
}

/// Play button with a circular progress ring for the Original (M3E) mobile bar.
class _OriginalCircularPlayButton extends StatelessWidget {
  const _OriginalCircularPlayButton();

  @override
  Widget build(BuildContext context) {
    final ringColor = Theme.of(context).colorScheme.primary;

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
              // Circular progress ring
              _PlayerBarCircularProgressRing(
                ringColor: ringColor,
                isLoading: isLoading,
              ),

              // Play / Pause Button (M3E)
              M3EIconButton(
                variant: M3EIconButtonVariant.filled,
                size: M3EIconButtonSize.xs,
                shape: M3EIconButtonShapeVariant.round,
                icon: Icon(
                  icon,
                  color: isOfflineBlocked
                      ? context.colors.textMuted
                      : Theme.of(context).colorScheme.onPrimary,
                  size: 18,
                ),
                onPressed: onPressed,
                tooltip: isOfflineBlocked
                    ? 'Offline: track not cached'
                    : (data.isPlaying ? 'Pause' : 'Play'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Original Desktop Player Bar featuring Material 3 Expressive.
class _OriginalDesktopPlayerBar extends StatelessWidget {
  final GenericSong? currentTrack;

  const _OriginalDesktopPlayerBar({required this.currentTrack});

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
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
          // Top margin progress bar sits directly on the border between playerbar & content
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _PlayerBarTopProgressBar(accentColor: primaryColor),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            child: Row(
              children: [
                // Track Area (takes available space on left)
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 16),
                            child: _DesktopTrackInfo(
                              currentTrack: currentTrack,
                              appStyle: AppStyle.Original,
                            ),
                          ),
                        ),
                      ),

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
                                    Symbols.check_circle_filled,
                                    fill: 1,
                                    color: colors.textPrimary,
                                    size: 12,
                                  );
                                }

                                return Selector<
                                  CoverArtPaletteProvider,
                                  Color?
                                >(
                                  selector: (context, palette) =>
                                      palette
                                          .paletteForBrightness(
                                            colors.brightness,
                                          )
                                          ?.primary,
                                  builder: (context, primaryColor, child) {
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: primaryColor?.withValues(
                                          alpha: 0.18,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                        border: primaryColor != null
                                            ? Border.all(
                                                color: primaryColor.withValues(
                                                  alpha: 0.35,
                                                ),
                                                width: 1,
                                              )
                                            : null,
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
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                      ),
                    ],
                  ),
                ),

                // Center Playback Area - natural width, guaranteed in the dead center
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: _OriginalDesktopPlaybackControls(),
                ),

                // Right Control Center (takes available space on right)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: _OriginalDesktopRightControls(
                        currentTrack: currentTrack,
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
                backgroundColor: HSLColor.fromColor(
                  primaryColor,
                ).withLightness(0.4).toColor(),
              ),
            ),
        ],
      ),
    );
  }
}

/// Expressive playback controls for the Original desktop player bar.
class _OriginalDesktopPlaybackControls extends StatelessWidget {
  const _OriginalDesktopPlaybackControls();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;

    return Selector<global_audio_player.WispAudioHandler, _PlayPauseData>(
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
        final colors = context.colors;

        // Shuffle button
        final shuffleActive = !data.isDJMode && data.shuffleEnabled;
        final shuffleColor = data.isDJMode
            ? colors.textMuted
            : (shuffleActive
                  ? Theme.of(context).colorScheme.onPrimary
                  : colors.textSecondary);

        // Repeat button
        final repeatActive =
            !data.isDJMode &&
            data.repeatMode != global_audio_player.RepeatMode.off;
        final repeatColor = data.isDJMode
            ? colors.textMuted
            : (repeatActive
                  ? Theme.of(context).colorScheme.onPrimary
                  : colors.textSecondary);

        final repeatIcon = data.repeatMode == global_audio_player.RepeatMode.one
            ? tokens.repeatOneIcon
            : tokens.repeatIcon;

        const navBtnVariant = M3EIconButtonVariant.tonal;
        final navBtnDecoration = M3EIconButtonDecoration(
          backgroundColor: WidgetStatePropertyAll(colors.inputFill),
        );

        // Active toggles use the filled variant (primary background).
        final shuffleVariant = shuffleActive
            ? M3EIconButtonVariant.filled
            : navBtnVariant;
        final shuffleDecoration = shuffleActive ? null : navBtnDecoration;

        final repeatVariant = repeatActive
            ? M3EIconButtonVariant.filled
            : navBtnVariant;
        final repeatDecoration = repeatActive ? null : navBtnDecoration;

        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Shuffle
            M3EIconButton(
              variant: shuffleVariant,
              decoration: shuffleDecoration,
              shape: M3EIconButtonShapeVariant.round,
              size: M3EIconButtonSize.sm,
              tooltip: data.isDJMode ? 'Unavailable in DJ mode' : 'Shuffle',
              icon: Icon(tokens.shuffleIcon, color: shuffleColor, size: 20),
              onPressed: data.isDJMode ? null : coordinator.toggleShuffle,
            ),
            const SizedBox(width: 8),

            // Previous
            M3EIconButton(
              variant: navBtnVariant,
              decoration: navBtnDecoration,
              shape: M3EIconButtonShapeVariant.round,
              size: M3EIconButtonSize.sm,
              tooltip: 'Previous',
              icon: Icon(
                tokens.playPrevIcon,
                color: data.queueNotEmpty
                    ? colors.textPrimary
                    : colors.textMuted,
                size: 22,
              ),
              onPressed: data.queueNotEmpty ? coordinator.skipPrevious : null,
            ),
            const SizedBox(width: 12),

            // Center Play / Pause
            const _OriginalDesktopPlayPauseButton(),
            const SizedBox(width: 12),

            // Next
            M3EIconButton(
              variant: navBtnVariant,
              decoration: navBtnDecoration,
              shape: M3EIconButtonShapeVariant.round,
              size: M3EIconButtonSize.sm,
              tooltip: 'Next',
              icon: Icon(
                tokens.playNextIcon,
                color: data.queueNotEmpty
                    ? colors.textPrimary
                    : colors.textMuted,
                size: 22,
              ),
              onPressed: data.queueNotEmpty ? coordinator.skipNext : null,
            ),
            const SizedBox(width: 8),

            // Repeat
            M3EIconButton(
              variant: repeatVariant,
              decoration: repeatDecoration,
              shape: M3EIconButtonShapeVariant.round,
              size: M3EIconButtonSize.sm,
              tooltip: data.isDJMode ? 'Unavailable in DJ mode' : 'Repeat',
              icon: Icon(repeatIcon, color: repeatColor, size: 20),
              onPressed: data.isDJMode ? null : coordinator.toggleRepeat,
            ),
          ],
        );
      },
    );
  }
}

/// Center Play/Pause button for Original Desktop.
class _OriginalDesktopPlayPauseButton extends StatelessWidget {
  const _OriginalDesktopPlayPauseButton();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final primaryColor = Theme.of(context).colorScheme.primary;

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
              child: M3EProgressIndicator.circularWavy(
                size: 26,
                strokeWidth: 2.5,
                color: primaryColor,
              ),
            ),
          );
        }

        return M3EIconButton(
          variant: M3EIconButtonVariant.filled,
          size: M3EIconButtonSize.md,
          shape: M3EIconButtonShapeVariant.round,
          icon: Icon(
            icon,
            color: isOfflineBlocked
                ? context.colors.textMuted
                : Theme.of(context).colorScheme.onPrimary,
            size: 28,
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

/// Original Desktop Right Controls: segmented button group with a light
/// background (M3E).
class _OriginalDesktopRightControls extends StatelessWidget {
  final GenericSong? currentTrack;

  const _OriginalDesktopRightControls({required this.currentTrack});

  @override
  Widget build(BuildContext context) {
    final rightSidebarVisible = context.select<NavigationState, bool>(
      (n) => n.rightSidebarVisible,
    );
    return ValueListenableBuilder<Route<dynamic>?>(
      valueListenable: NavigationHistory.instance.currentRoute,
      builder: (context, route, child) {
        final routeName = route?.settings.name;
        final isLyricsRouteOpen = routeName == '/lyrics';
        final isQueueOpen = routeName == '/queue';
        final isFullScreenOpen = routeName == '/player';
        final hasTrack = currentTrack != null;
        final isSidebarOpen = hasTrack && rightSidebarVisible;
        final primaryColor = Theme.of(context).colorScheme.primary;
        final onPrimaryColor = Theme.of(context).colorScheme.onPrimary;
        final colors = context.colors;
        final inactiveColor = colors.textSecondary;
        final tokens = context.tokens;

        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final showLyricsButton = width >= 230;
            final showQueueButton = width >= 280;
            final showVolumeSlider = width >= 390;

            return ValueListenableBuilder<FullPlayerDesktopMode>(
              valueListenable: AppNavigation.instance.fullPlayerDesktopMode,
              builder: (context, fullPlayerMode, child) {
                final isLyricsActive = isFullScreenOpen
                    ? fullPlayerMode == FullPlayerDesktopMode.lyrics
                    : isLyricsRouteOpen;
                final isQueueActive = isFullScreenOpen
                    ? fullPlayerMode == FullPlayerDesktopMode.queue
                    : isQueueOpen;

                final segments = <Widget Function(BorderRadius radius)>[];

                if (!isFullScreenOpen) {
                  // DJ segment
                  segments.add(
                    (radius) =>
                        Selector<global_audio_player.WispAudioHandler, bool>(
                          selector: (context, player) =>
                              player.playbackContext != null &&
                              player.playbackContext!.id
                                  .toLowerCase()
                                  .startsWith('dj'),
                          builder: (context, isDjActive, child) {
                            return _buildSegmentItem(
                              icon: Symbols.headphones,
                              tooltip: 'DJ',
                              isActive: isDjActive,
                              primaryColor: primaryColor,
                              onPrimaryColor: onPrimaryColor,
                              inactiveColor: inactiveColor,
                              colors: colors,
                              borderRadius: radius,
                              onPressed: () {
                                NavigationHistory
                                            .instance
                                            .currentRoute
                                            .value
                                            ?.settings
                                            .name ==
                                        '/dj'
                                    ? NavigationHistory.instance.goBack()
                                    : AppNavigation.instance.navigateToDJView(
                                        context,
                                      );
                              },
                            );
                          },
                        ),
                  );

                  // Sidebar segment
                  segments.add(
                    (radius) => _buildSegmentItem(
                      icon: tokens.sidebarIcon,
                      tooltip: 'Sidebar',
                      isActive: isSidebarOpen,
                      primaryColor: primaryColor,
                      onPrimaryColor: onPrimaryColor,
                      inactiveColor: inactiveColor,
                      colors: colors,
                      borderRadius: radius,
                      onPressed: hasTrack
                          ? () =>
                                context.read<NavigationState>().toggleRightSidebar()
                          : null,
                    ),
                  );
                }

                // Lyrics segment
                if (showLyricsButton) {
                  segments.add(
                    (radius) => _buildSegmentItem(
                      icon: tokens.lyricsIcon,
                      tooltip: 'Lyrics',
                      isActive: isLyricsActive,
                      primaryColor: primaryColor,
                      onPrimaryColor: onPrimaryColor,
                      inactiveColor: inactiveColor,
                      colors: colors,
                      borderRadius: radius,
                      onPressed: currentTrack == null
                          ? null
                          : () {
                              if (isFullScreenOpen) {
                                if (fullPlayerMode ==
                                    FullPlayerDesktopMode.lyrics) {
                                  AppNavigation.instance
                                      .restorePreviousFullPlayerDesktopMode();
                                } else {
                                  AppNavigation.instance
                                      .setFullPlayerDesktopMode(
                                        FullPlayerDesktopMode.lyrics,
                                      );
                                }
                                return;
                              }
                              final currentScreen = NavigationHistory
                                  .instance
                                  .currentRoute
                                  .value
                                  ?.settings
                                  .name;
                              if (currentScreen == '/lyrics') {
                                NavigationHistory.instance.goBack();
                              } else {
                                _openLyrics(context);
                              }
                            },
                    ),
                  );
                }

                // Queue segment
                if (showQueueButton) {
                  segments.add(
                    (radius) => _buildSegmentItem(
                      icon: tokens.queueIcon,
                      tooltip: 'Queue',
                      isActive: isQueueActive,
                      primaryColor: primaryColor,
                      onPrimaryColor: onPrimaryColor,
                      inactiveColor: inactiveColor,
                      colors: colors,
                      borderRadius: radius,
                      onPressed: () {
                        if (isFullScreenOpen) {
                          if (fullPlayerMode == FullPlayerDesktopMode.queue) {
                            AppNavigation.instance
                                .restorePreviousFullPlayerDesktopMode();
                          } else {
                            AppNavigation.instance.setFullPlayerDesktopMode(
                              FullPlayerDesktopMode.queue,
                            );
                          }
                          return;
                        }
                        final currentScreen = NavigationHistory
                            .instance
                            .currentRoute
                            .value
                            ?.settings
                            .name;
                        if (currentScreen == '/queue') {
                          NavigationHistory.instance.goBack();
                        } else {
                          _openQueue(context);
                        }
                      },
                    ),
                  );
                }

                // Connect segment (seamlessly integrated into capsule)
                segments.add(
                  (radius) => Selector2<ConnectSessionProvider, NavigationState, bool>(
                    selector: (context, connect, navigation) {
                      final isDesktopConnectMenuOpen =
                          navigation.rightSidebarVisible &&
                          navigation.rightSidebarContent ==
                              RightSidebarContent.connect;
                      return connect.isLinked || isDesktopConnectMenuOpen;
                    },
                    builder: (context, isConnectActive, child) {
                      return _buildSegmentItem(
                        icon: tokens.connectIcon,
                        tooltip: 'Handoff',
                        isActive: isConnectActive,
                        primaryColor: primaryColor,
                        onPrimaryColor: onPrimaryColor,
                        inactiveColor: inactiveColor,
                        colors: colors,
                        borderRadius: radius,
                        onPressed: () => _openConnectMenuWithAccent(context),
                      );
                    },
                  ),
                );

                if (!isFullScreenOpen) {
                  // Fullscreen segment
                  segments.add(
                    (radius) => _buildSegmentItem(
                      icon: tokens.fullscreenIcon,
                      tooltip: 'Full Screen',
                      isActive: false,
                      primaryColor: primaryColor,
                      onPrimaryColor: onPrimaryColor,
                      inactiveColor: inactiveColor,
                      colors: colors,
                      borderRadius: radius,
                      onPressed: () async {
                        final currentScreen = NavigationHistory
                            .instance
                            .currentRoute
                            .value
                            ?.settings
                            .name;
                        if (currentScreen == '/player') {
                          await AppNavigation.instance.closeFullPlayer();
                        } else {
                          await _openFullPlayer(context);
                        }
                      },
                    ),
                  );
                }

                final segmentWidgets = <Widget>[];
                for (var i = 0; i < segments.length; i++) {
                  final isFirst = i == 0;
                  final isLast = i == segments.length - 1;
                  final radius = isFirst && isLast
                      ? BorderRadius.circular(16)
                      : isFirst
                      ? const BorderRadius.horizontal(left: Radius.circular(16))
                      : isLast
                      ? const BorderRadius.horizontal(
                          right: Radius.circular(16),
                        )
                      : BorderRadius.zero; // Completely square in the middle!

                  segmentWidgets.add(segments[i](radius));
                  if (!isLast) {
                    segmentWidgets.add(_buildSegmentDivider(colors));
                  }
                }

                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Segmented Button Capsule with lighter background and balanced padding
                    Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.inputFill,
                        borderRadius: BorderRadius.circular(19),
                        border: Border.all(
                          color: colors.borderSubtle,
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: segmentWidgets,
                      ),
                    ),

                    const SizedBox(width: 10),

                    // Volume Pill Container with lighter background
                    Selector<global_audio_player.WispAudioHandler, double>(
                      selector: (context, player) => player.userVolume,
                      builder: (context, volume, child) {
                        final player = context
                            .read<global_audio_player.WispAudioHandler>();
                        if (!showVolumeSlider) {
                          return Container(
                            height: 38,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: colors.inputFill,
                              borderRadius: BorderRadius.circular(19),
                              border: Border.all(
                                color: colors.borderSubtle,
                                width: 0.8,
                              ),
                            ),
                            child: _VolumePopupButton(
                              inactiveColor: inactiveColor,
                              accentColor: primaryColor,
                            ),
                          );
                        }

                        return Container(
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: colors.inputFill,
                            borderRadius: BorderRadius.circular(19),
                            border: Border.all(
                              color: colors.borderSubtle,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GenericIconButton(
                                style: AppStyle.Original,
                                mouseCursor: SystemMouseCursors.click,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                tooltip: volume == 0 ? 'Unmute' : 'Mute',
                                onPressed: player.toggleMute,
                                icon: Icon(
                                  volume == 0
                                      ? tokens.volumeOffIcon
                                      : volume < 0.5
                                      ? tokens.volumeDownIcon
                                      : tokens.volumeUpIcon,
                                  color: inactiveColor,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 88,
                                child: _HoverVolumeSlider(
                                  value: volume,
                                  onChanged: (value) => player.setVolume(value),
                                  primaryColor: primaryColor,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  static Widget _buildSegmentItem({
    required IconData icon,
    required String tooltip,
    required bool isActive,
    required Color primaryColor,
    required Color onPrimaryColor,
    required Color? inactiveColor,
    required WispColors colors,
    required VoidCallback? onPressed,
    BorderRadius borderRadius = BorderRadius.zero,
  }) {
    final bool isClickable = onPressed != null;
    return MouseRegion(
      cursor: isClickable ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: isActive ? primaryColor : Colors.transparent,
          borderRadius: borderRadius,
          child: InkWell(
            mouseCursor: isClickable
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            borderRadius: borderRadius,
            onTap: onPressed,
            child: Container(
              constraints: const BoxConstraints(minWidth: 36),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              child: Icon(
                icon,
                color: isActive
                    ? onPrimaryColor
                    : (isClickable
                          ? (inactiveColor ?? colors.textSecondary)
                          : colors.textMuted),
                size: 18,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _buildSegmentDivider(WispColors colors) {
    return Container(
      width: 1,
      margin: const EdgeInsets.symmetric(vertical: 2, horizontal: 1),
      color: colors.borderSubtle,
    );
  }
}

/// Original Mobile Player Bar featuring Liquid Glass / M3E and circular progress ring.
class _OriginalMobilePlayerBar extends StatefulWidget {
  final dynamic currentTrack;

  const _OriginalMobilePlayerBar({required this.currentTrack});

  @override
  State<_OriginalMobilePlayerBar> createState() =>
      _OriginalMobilePlayerBarState();
}

class _OriginalMobilePlayerBarState extends State<_OriginalMobilePlayerBar> {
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

    final handoffMessage = context.select<ConnectSessionProvider, String?>(
      (connect) => _handoffStatusMessage(connect),
    );

    final colors = context.colors;
    final isDark = colors.isDark;
    final primary = Theme.of(context).colorScheme.primary;
    final surfaceColor = isDark
        ? _originalTintedPrimary(primary).withValues(alpha: 0.78)
        : (Color.lerp(Colors.white, primary, 0.16) ?? Colors.white)
              .withValues(alpha: 0.92);
    final fgPrimary = isDark ? Colors.white : colors.textPrimary;
    final fgSecondary = isDark
        ? Colors.white.withValues(alpha: 0.78)
        : colors.textSecondary;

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
              Widget cardBody = Container(
                width: MediaQuery.sizeOf(builderContext).width - 32,
                height: 60,
                decoration: BoxDecoration(
                  // Blurred, tinted primary surface (like the Spotify style).
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : colors.borderSubtle,
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isDark
                          ? Colors.black.withValues(alpha: 0.32)
                          : colors.shadow,
                      blurRadius: isDark ? 14 : 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10.0,
                    vertical: 6.0,
                  ),
                  child: Row(
                    children: [
                      // Track Art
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

                      // Track Title & Artist (with swipe animation)
                      Expanded(
                        child: MobileSwipeTrackInfoStack(
                          swipe: swipe,
                          accentColor: isDark ? Colors.white : primary,
                          secondaryColor: fgSecondary,
                          currentChild: _buildMobileTrackInfo(
                            builderContext,
                            widget.currentTrack,
                            quality: quality,
                            fgPrimary: fgPrimary,
                            fgSecondary: fgSecondary,
                          ),
                          previewChild: swipe.previewTrack == null
                              ? null
                              : _buildMobileTrackInfo(
                                  builderContext,
                                  swipe.previewTrack,
                                  quality: quality,
                                  fgPrimary: fgPrimary,
                                  fgSecondary: fgSecondary,
                                ),
                        ),
                      ),

                      // Connect button
                      _ConnectMenuButton(
                        iconSize: 22,
                        appStyle: AppStyle.Original,
                        inactiveColor: fgSecondary,
                        activeColorOverride: fgPrimary,
                      ),

                      // Like button
                      LikeButton(
                        track: widget.currentTrack as GenericSong?,
                        iconSize: 22,
                        padding: const EdgeInsets.all(2),
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        color: isDark ? Colors.white : primary,
                      ),
                      const SizedBox(width: 4),

                      // Circular progress indicator surrounding the play button!
                      const _OriginalCircularPlayButton(),
                    ],
                  ),
                ),
              );

              cardBody = BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: cardBody,
              );

              return ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => FullScreenPlayer.show(builderContext),
                    child: cardBody,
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
    required Color fgPrimary,
    required Color fgSecondary,
  }) {
    if (currentTrack == null || currentTrack is! GenericSong) {
      return Text(
        'No track playing',
        style: TextStyle(color: context.colors.textMuted, fontSize: 14),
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
                  ? "${track.title} • ${track.artists.map((a) => a.name).join(', ')}"
                  : track.title,
              style: TextStyle(
                color: fgPrimary,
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
                            color: fgSecondary,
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
