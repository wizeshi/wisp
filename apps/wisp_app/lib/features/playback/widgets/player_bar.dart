// Copyright © 2026 wizeshi

/// Player bar widget with playback controls
library;

import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/cover_art_palette_provider.dart';
import 'package:wisp/features/dj/services/dj_session_controller.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/data/sources/audio/models/audio_quality_info.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/connect/connect_device_indicator.dart';
import 'package:wisp/shared/widgets/display/marquee_text.dart';
import 'package:wisp/shared/widgets/display/focus_freeze_builder.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart'
    as global_audio_player;
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/overlay/hover.dart';
import 'full_player.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;
import 'package:wisp/shared/widgets/display/hover_underline.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/widgets/connect_menu.dart';
import 'package:wisp/shared/widgets/playback/track_cache_indicator.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/audio_quality_badge.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/mobile_swipe_track_switcher.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/playback_speed_popup.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/skip_button_preview.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';

part 'player_bar/components/progress_components.dart';
part 'player_bar/styles/spotify_style.dart';
part 'player_bar/styles/original_style.dart';
part 'player_bar/styles/apple_music_style.dart';

class WispPlayerBar extends StatelessWidget {
  const WispPlayerBar({super.key});

  bool get _isMobile => isMobilePlatform;

  @override
  Widget build(BuildContext context) {
    final currentTrack = context
        .select<global_audio_player.WispAudioHandler, GenericSong?>(
          (player) => player.currentTrack,
        );

    final appStyle = context.select<PreferencesProvider, AppStyle>(
      (p) => p.style,
    );

    switch (appStyle) {
      case AppStyle.Spotify:
        if (_isMobile) {
          return _MobilePlayerBarAnimated(
            currentTrack: currentTrack,
            appStyle: appStyle,
          );
        }
        return _DesktopPlayerBar(
          currentTrack: currentTrack,
          appStyle: appStyle,
        );
      case AppStyle.AppleMusic:
        if (_isMobile) {
          return _AppleMusicMobilePlayerBar(currentTrack: currentTrack);
        }
        return _AppleMusicDesktopPlayerBar(currentTrack: currentTrack);
      case AppStyle.Original:
        if (_isMobile) {
          return _OriginalMobilePlayerBar(currentTrack: currentTrack);
        }
        return _OriginalDesktopPlayerBar(currentTrack: currentTrack);
    }
  }
}

const double desktopPlayerBarHeight = 90.0;

String _formatTrackQualityLabel(
  ActiveTrackQualityInfo? quality, [
  AppLocalizations? l10n,
]) {
  if (quality == null) return l10n?.playerQualityStandard ?? 'Standard';
  if (quality.isHiRes) return l10n?.playerQualityHiResLossless ?? 'Hi-Res Lossless';
  if (quality.isLossless) return l10n?.playerQualityLossless ?? 'Lossless';
  if (quality.bitrate != null && quality.bitrate! >= 320) {
    return l10n?.playerQualityHigh ?? 'High Quality';
  }
  return l10n?.playerQualityStandard ?? 'Standard';
}

bool _isPlayPauseOfflineBlocked(
  _PlayPauseData data,
  bool useHandoffState,
) {
  return !useHandoffState &&
      !data.isOnline &&
      data.currentTrackId != null &&
      !data.currentTrackCached;
}

VoidCallback? _resolvePlayPauseAction(
  BuildContext context,
  _PlayPauseData data,
  bool useHandoffState,
) {
  if (_isPlayPauseOfflineBlocked(data, useHandoffState)) {
    return null;
  }
  final coordinator = context.read<PlaybackCoordinator>();
  if (data.isPlaying) {
    return () => coordinator.pause();
  }
  if (data.currentTrackId != null || data.queueNotEmpty) {
    return () {
      final audio = context.read<global_audio_player.WispAudioHandler>();
      if (!useHandoffState &&
          (audio.isLoading ||
              audio.isBuffering ||
              audio.isTrackTransitioning)) {
        return;
      }
      coordinator.play();
    };
  }
  return null;
}

class _SwipePreviewData {
  final GenericSong? previousTrack;
  final GenericSong? nextTrack;

  const _SwipePreviewData({
    required this.previousTrack,
    required this.nextTrack,
  });

  @override
  bool operator ==(Object other) {
    return other is _SwipePreviewData &&
        other.previousTrack?.id == previousTrack?.id &&
        other.nextTrack?.id == nextTrack?.id;
  }

  @override
  int get hashCode => Object.hash(previousTrack?.id, nextTrack?.id);
}

_SwipePreviewData _selectSwipePreview(
  global_audio_player.WispAudioHandler player,
) {
  final queue = player.queueTracks;
  final currentIndex = player.currentIndex;
  GenericSong? previousTrack;
  GenericSong? nextTrack;

  if (queue.isNotEmpty && currentIndex >= 0 && currentIndex < queue.length) {
    if (currentIndex > 0) {
      previousTrack = queue[currentIndex - 1];
    } else if (player.repeatMode == global_audio_player.RepeatMode.all &&
        queue.length > 1) {
      previousTrack = queue.last;
    }

    if (currentIndex + 1 < queue.length) {
      nextTrack = queue[currentIndex + 1];
    } else if (player.repeatMode == global_audio_player.RepeatMode.all &&
        queue.length > 1) {
      nextTrack = queue.first;
    }
  }

  return _SwipePreviewData(
    previousTrack: previousTrack,
    nextTrack: nextTrack,
  );
}

class _HandoffStatusIndicator extends StatelessWidget {
  final String message;
  final Color backgroundColor;
  final bool mobile;

  const _HandoffStatusIndicator({
    required this.message,
    required this.backgroundColor,
    this.mobile = false,
  });

  @override
  Widget build(BuildContext context) {
    final fgColor = context.colors.onColor(backgroundColor);
    return IgnorePointer(
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: mobile ? 8 : 10,
          vertical: mobile ? 3 : 4,
        ),
        decoration: BoxDecoration(
          color: backgroundColor.withValues(alpha: 1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cast, size: 14, color: fgColor),
            const SizedBox(width: 6),
            Text(
              message,
              style: TextStyle(
                color: fgColor,
                fontSize: mobile ? 10 : 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopProgressBar extends StatefulWidget {
  const _DesktopProgressBar();

  @override
  State<_DesktopProgressBar> createState() => _DesktopProgressBarState();
}

class _DesktopProgressBarState extends State<_DesktopProgressBar> {
  double? _dragProgress;

  @override
  Widget build(BuildContext context) {
    final coordinator = context.read<PlaybackCoordinator>();
    final player = context.read<global_audio_player.WispAudioHandler>();

    return RepaintBoundary(
      child: Selector<global_audio_player.WispAudioHandler, ({Duration duration, bool isLoading})>(
        selector: (context, p) => (
          duration: p.duration,
          isLoading: p.isLoading || p.isBuffering || (p.currentTrack?.isNarration ?? false),
        ),
        builder: (context, meta, child) {
          if (meta.isLoading) {
            return Center(
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 4,
                    child: LinearProgressIndicator(
                      backgroundColor: Colors.transparent,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        context.colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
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
          final useWrapper = prefState.checked || prefState.throttleFocused;

          return ValueListenableBuilder<Duration>(
            valueListenable: coordinator.effectivePositionListenable,
            builder: (context, position, _) {
              final data = _PositionData(
                position: position,
                bufferedPosition: player.bufferedPosition,
                duration: meta.duration,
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
                    return _buildBar(context, frozenData);
                  },
                );
              }

              return _buildBar(context, data);
            },
          );
        },
      ),
    );
  }

  Widget _buildBar(BuildContext context, _PositionData data) {
    final duration = data.duration;
    final progress = duration.inMilliseconds > 0
        ? (data.position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final bufferedProgress = duration.inMilliseconds > 0
        ? (data.bufferedPosition.inMilliseconds / duration.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;
    return buildBaseProgressBar(
      context,
      duration,
      data.position,
      progress,
      bufferedProgress,
    );
  }

  Widget buildBaseProgressBar(
    BuildContext context,
    Duration duration,
    Duration position,
    double progress,
    double bufferedProgress,
  ) {
    final colors = context.colors;
    final clampedProgress = (_dragProgress ?? progress).clamp(0.0, 1.0);
    final displayedPosition = _dragProgress != null
        ? Duration(milliseconds: (clampedProgress * duration.inMilliseconds).toInt())
        : position;

    return Center(
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8.0),
            child: SizedBox(
              width: 56,
              child: Text(
                _formatDuration(displayedPosition),
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
                textAlign: TextAlign.right,
              ),
            ),
          ),
          Expanded(
            child: GenericSlider(
              value: clampedProgress,
              secondaryTrackValue: bufferedProgress.clamp(0.0, 1.0),
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 6,
              ),
              overlayShape: const RoundSliderOverlayShape(
                overlayRadius: 12,
              ),
              activeTrackColor: Theme.of(context).colorScheme.primary,
              secondaryActiveTrackColor: colors.textPrimary.withValues(
                alpha: 0.25,
              ),
              inactiveTrackColor: colors.trackInactive,
              thumbColor: colors.textPrimary,
              overlayColor: (Theme.of(
                context,
              ).colorScheme.primary).withValues(alpha: 0.2),
              onChanged: (value) {
                setState(() => _dragProgress = value);
              },
              onChangeEnd: (value) {
                setState(() => _dragProgress = null);
                final newPosition = Duration(
                  milliseconds: (value * duration.inMilliseconds).toInt(),
                );
                context.read<PlaybackCoordinator>().seek(newPosition);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: SizedBox(
              width: 56,
              child: Text(
                _formatDuration(duration),
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
                textAlign: TextAlign.left,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatDuration(Duration duration) {
  String twoDigits(int n) => n.toString().padLeft(2, '0');
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = duration.inSeconds.remainder(60);

  if (hours > 0) {
    return '$hours:${twoDigits(minutes)}:${twoDigits(seconds)}';
  }
  return '$minutes:${twoDigits(seconds)}';
}

class _LiveDJArtworkAvatar extends StatelessWidget {
  final double? size;

  const _LiveDJArtworkAvatar({this.size});

  @override
  Widget build(BuildContext context) {
    return Selector<global_audio_player.WispAudioHandler, bool>(
      selector: (context, player) => player.isPlaying,
      builder: (context, isPlaying, _) =>
          DJArtworkAvatar(size: size, isSpeaking: isPlaying),
    );
  }
}

class _DesktopSwitchVibeButton extends StatelessWidget {
  final AppStyle appStyle;
  final bool hasLeadingSibling;

  const _DesktopSwitchVibeButton({
    required this.appStyle,
    required this.hasLeadingSibling,
  });

  @override
  Widget build(BuildContext context) {
    final isDJMode = context.select<global_audio_player.WispAudioHandler, bool>(
      (p) => p.isDJMode,
    );
    if (!isDJMode) {
      return const SizedBox.shrink();
    }
    DJSessionController? dj;
    try {
      dj = context.watch<DJSessionController>();
    } on ProviderNotFoundException {
      dj = null;
    }
    if (dj == null || !dj.activeCapabilities.supportsVibeSwitch) {
      return const SizedBox.shrink();
    }
    final activeDj = dj;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasLeadingSibling) const SizedBox(width: 6),
        GenericIconButton(
          style: appStyle,
          tooltip: context.l10n.playerSwitchVibe,
          padding: const EdgeInsets.all(2),
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          icon: activeDj.isBusy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: WispSpinner(size: 16, strokeWidth: 2),
                )
              : Icon(
                  Symbols.refresh,
                  size: 18,
                  color: context.colors.textSecondary,
                ),
          onPressed: activeDj.isBusy ? null : () => activeDj.switchVibe(),
        ),
      ],
    );
  }
}

class _DesktopTrackName extends StatelessWidget {
  final GenericSong track;

  const _DesktopTrackName({required this.track});

  @override
  Widget build(BuildContext context) {
    final album = track.album;
    final hasAlbum = !track.isNarration && album != null && album.id.isNotEmpty;
    final displayTitle = track.displayTitle;
    final style = TextStyle(
      color: context.colors.textPrimary,
      fontSize: 14,
      fontWeight: FontWeight.w500,
    );

    return MarqueeText(
      text: displayTitle,
      style: style,
      builder: (context, textStyle) => HoverUnderline(
        cursor: hasAlbum ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onTap: hasAlbum
            ? () {
                AppNavigation.instance.openSharedList(
                  context,
                  id: album.id,
                  type: SharedListType.album,
                  initialTitle: album.title,
                  initialThumbnailUrl: album.thumbnailUrl,
                );
              }
            : null,
        onSecondaryTapDown: (details) {
          EntityContextMenus.showTrackMenu(
            context,
            track: track,
            globalPosition: details.globalPosition,
          );
        },
        builder: (isHovering) => Text(
          displayTitle,
          style: textStyle.copyWith(
            decoration: isHovering && hasAlbum
                ? TextDecoration.underline
                : TextDecoration.none,
          ),
        ),
      ),
    );
  }
}

class _DesktopTrackArtists extends StatelessWidget {
  final GenericSong track;

  const _DesktopTrackArtists({required this.track});

  @override
  Widget build(BuildContext context) {
    final artists = track.artists;
    if (artists.isEmpty) return const SizedBox.shrink();

    final joinedText = artists.map((a) => a.name).join(', ');
    final style = TextStyle(color: context.colors.textSecondary, fontSize: 12);

    return LayoutBuilder(
      builder: (context, constraints) {
        final textPainter = TextPainter(
          text: TextSpan(text: joinedText, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();

        final textWidth = textPainter.width;
        textPainter.dispose();

        final overflows =
            constraints.hasBoundedWidth &&
            textWidth > constraints.maxWidth;

        if (overflows) {
          return MarqueeText(text: joinedText, style: style);
        }

        return Wrap(
          children: [
            for (int i = 0; i < artists.length; i++) ...[
              HoverUnderline(
                onTap: () {
                  AppNavigation.instance.openArtist(
                    context,
                    artistId: artists[i].id,
                    initialArtist: artists[i],
                  );
                },
                onSecondaryTapDown: (details) {
                  EntityContextMenus.showArtistMenu(
                    context,
                    artist: artists[i],
                    globalPosition: details.globalPosition,
                  );
                },
                builder: (isHovering) => Text(
                  artists[i].name,
                  style: style.copyWith(
                    decoration: isHovering
                        ? TextDecoration.underline
                        : TextDecoration.none,
                  ),
                ),
              ),
              if (i < artists.length - 1) Text(', ', style: style),
            ],
          ],
        );
      },
    );
  }
}

class _DesktopTrackInfo extends StatelessWidget {
  final GenericSong? currentTrack;
  final AppStyle appStyle;

  const _DesktopTrackInfo({required this.currentTrack, required this.appStyle});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (currentTrack == null) {
      return SizedBox(
        width: 200,
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: colors.artworkPlaceholder,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Icon(Icons.music_note, color: colors.textMuted),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.playerNoTrackPlaying,
                    style: TextStyle(color: colors.textMuted, fontSize: 14),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final track = currentTrack!;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        track.isNarration
            ? const _LiveDJArtworkAvatar(size: 56)
            : ArtworkThumbnail(
                source: ArtworkSource.fromUrl(currentTrack!.thumbnailUrl),
                size: ArtworkSize.small,
                sizeOverride: 56,
                borderRadius: BorderRadius.circular(4),
                fallbackIcon: Icons.music_note,
              ),
        SizedBox(width: 12),
        Flexible(
          fit: FlexFit.loose,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DesktopTrackName(track: track),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TrackBadges(track: track),
                  Flexible(
                    fit: FlexFit.loose,
                    child: _DesktopTrackArtists(track: track),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 24),
        LikeButton(
          track: currentTrack,
          iconSize: 18,
          padding: const EdgeInsets.all(2),
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          color: Theme.of(context).colorScheme.primary,
        ),
        _DesktopSwitchVibeButton(
          appStyle: appStyle,
          hasLeadingSibling: !track.isNarration,
        ),
      ],
    );
  }
}

class _DesktopPlaybackControls extends StatelessWidget {
  final AppStyle appStyle;

  const _DesktopPlaybackControls({required this.appStyle});

  @override
  Widget build(BuildContext context) {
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
        final tokens = context.tokens;
        final colors = context.colors;
        final controlSpacing = tokens.playerControlSpacing;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Shuffle
            GenericIconButton(
              style: appStyle,
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(),
              tooltip: data.isDJMode ? context.l10n.artistUnavailableInDj : context.l10n.listShuffle,
              icon: Icon(
                tokens.shuffleIcon,
                color: data.isDJMode
                    ? colors.textMuted
                    : (data.shuffleEnabled
                          ? Theme.of(context).colorScheme.primary
                          : colors.textSecondary),
                size: 20,
              ),
              onPressed: data.isDJMode
                  ? null
                  : () {
                      context.read<PlaybackCoordinator>().toggleShuffle();
                    },
            ),

            SizedBox(width: controlSpacing),

            // Previous
            SkipButtonPreviewHost(
              direction: SkipPreviewDirection.previous,
              child: GenericIconButton(
                style: appStyle,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(),
                icon: Icon(
                  tokens.playPrevIcon,
                  color: data.queueNotEmpty
                      ? colors.textPrimary
                      : colors.textMuted,
                  size: 24,
                ),
                onPressed: data.queueNotEmpty
                    ? () {
                        context.read<PlaybackCoordinator>().skipPrevious();
                      }
                    : null,
              ),
            ),

            SizedBox(width: controlSpacing),

            // Play/Pause
            _DesktopPlayPauseButton(data: data, appStyle: appStyle),

            SizedBox(width: controlSpacing),

            // Next
            SkipButtonPreviewHost(
              direction: SkipPreviewDirection.next,
              child: GenericIconButton(
                style: appStyle,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(),
                icon: Icon(
                  tokens.playNextIcon,
                  color: data.queueNotEmpty
                      ? colors.textPrimary
                      : colors.textMuted,
                  size: 24,
                ),
                onPressed: data.queueNotEmpty
                    ? () {
                        context.read<PlaybackCoordinator>().skipNext();
                      }
                    : null,
              ),
            ),

            SizedBox(width: controlSpacing),

            // Repeat
            GenericIconButton(
              style: appStyle,
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints(),
              tooltip: data.isDJMode ? context.l10n.artistUnavailableInDj : context.l10n.listRepeat,
              icon: Icon(
                data.repeatMode == global_audio_player.RepeatMode.one
                    ? tokens.repeatOneIcon
                    : tokens.repeatIcon,
                color: data.isDJMode
                    ? colors.textMuted
                    : (data.repeatMode != global_audio_player.RepeatMode.off
                          ? Theme.of(context).colorScheme.primary
                          : colors.textSecondary),
                size: 20,
              ),
              onPressed: data.isDJMode
                  ? null
                  : () {
                      context.read<PlaybackCoordinator>().toggleRepeat();
                    },
            ),
          ],
        );
      },
    );
  }
}

class _DesktopPlayPauseButton extends StatelessWidget {
  final _PlayPauseData data;
  final AppStyle appStyle;

  const _DesktopPlayPauseButton({required this.data, required this.appStyle});

  @override
  Widget build(BuildContext context) {
    final useHandoffState = context.select<PlaybackCoordinator, bool>(
      (coordinator) => coordinator.useLinkedPlaybackState,
    );
    final effectiveIsPlaying = context.select<PlaybackCoordinator, bool>(
      (coordinator) => coordinator.effectiveIsPlaying,
    );

    if (data.isLoading || data.isBuffering || data.isTransitioning) {
      return RepaintBoundary(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              valueColor: AlwaysStoppedAnimation<Color>(
                Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ),
      );
    }

    final isOfflineBlocked =
        !useHandoffState &&
        !data.isOnline &&
        data.currentTrackId != null &&
        !data.currentTrackCached;
    final tokens = context.tokens;
    IconData icon = effectiveIsPlaying
        ? (tokens.isApple ? tokens.pauseIcon : Icons.pause_circle_filled)
        : (tokens.isApple ? tokens.playIcon : Icons.play_circle_filled);
    VoidCallback? onPressed;

    if (!isOfflineBlocked) {
      if (effectiveIsPlaying) {
        onPressed = () {
          context.read<PlaybackCoordinator>().pause();
        };
      } else if (data.currentTrackId != null) {
        onPressed = () {
          final audio = context.read<global_audio_player.WispAudioHandler>();
          if (!useHandoffState &&
              (audio.isLoading ||
                  audio.isBuffering ||
                  audio.isTrackTransitioning)) {
            return;
          }
          context.read<PlaybackCoordinator>().play();
        };
      } else if (data.queueNotEmpty) {
        onPressed = () {
          final audio = context.read<global_audio_player.WispAudioHandler>();
          if (!useHandoffState &&
              (audio.isLoading ||
                  audio.isBuffering ||
                  audio.isTrackTransitioning)) {
            return;
          }
          context.read<PlaybackCoordinator>().play();
        };
      }
    }

    if (isOfflineBlocked) {
      return GenericIconButton(
        style: appStyle,
        padding: const EdgeInsets.all(4),
        constraints: const BoxConstraints(),
        icon: Icon(icon, color: context.colors.textMuted, size: 40),
        onPressed: null,
      );
    }

    return GenericIconButton(
      style: appStyle,
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints(),
      icon: Icon(
        icon,
        color: tokens.isApple
            ? context.colors.textPrimary
            : Theme.of(context).colorScheme.primary,
        size: 40,
      ),
      onPressed: onPressed,
    );
  }
}

class _DesktopRightControls extends StatelessWidget {
  final GenericSong? currentTrack;
  final AppStyle appStyle;

  const _DesktopRightControls({
    required this.currentTrack,
    required this.appStyle,
  });

  @override
  Widget build(BuildContext context) {
    final rightSidebarVisible = context.select<NavigationState, bool>(
      (n) => n.rightSidebarVisible,
    );
    final isDesktopImmersive = context.select<NavigationState, bool>(
      (n) => n.desktopImmersiveMode,
    );
    final isDJMode = context.select<global_audio_player.WispAudioHandler, bool>(
      (player) => player.isDJMode,
    );
    return ValueListenableBuilder<Route<dynamic>?>(
      valueListenable: NavigationHistory.instance.currentRoute,
      builder: (context, route, child) {
        final routeName = route?.settings.name;
        final tokens = context.tokens;
        final controlSpacing = tokens.playerControlSpacing;
        final volumeSpacing = tokens.playerVolumeSpacing;
        final isLyricsRouteOpen = routeName == '/lyrics';
        final isQueueOpen = routeName == '/queue';
        final isFullScreenOpen = isDesktopImmersive || routeName == '/player';
        final hasTrack = currentTrack != null;
        final isSidebarOpen = hasTrack && rightSidebarVisible;
        final activeColor = Theme.of(context).colorScheme.primary;
        final inactiveColor = context.colors.textSecondary;

        void openOrToggleDJ() {
          if (isFullScreenOpen) {
            if (isDesktopImmersive) {
              context.read<NavigationState>().exitDesktopImmersiveMode();
            } else {
              NavigationHistory.instance.goBack();
            }
            AppNavigation.instance.navigateToDJView(context);
            return;
          }
          NavigationHistory.instance.currentRoute.value?.settings.name == '/dj'
              ? NavigationHistory.instance.goBack()
              : AppNavigation.instance.navigateToDJView(context);
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final showLyricsButton = width >= 270;
            final showQueueButton = width >= 320;
            final showVolumeSlider = width >= 435;

            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isFullScreenOpen) ...[
                  GenericIconButton(
                    style: appStyle,
                    icon: Icon(
                      tokens.sidebarIcon,
                      color: isSidebarOpen ? activeColor : inactiveColor,
                      size: 20,
                    ),
                    onPressed: hasTrack
                        ? () =>
                              context.read<NavigationState>().toggleRightSidebar()
                        : null,
                  ),
                  SizedBox(width: controlSpacing),
                ],
                ValueListenableBuilder<FullPlayerDesktopMode>(
                  valueListenable: AppNavigation.instance.fullPlayerDesktopMode,
                  builder: (context, fullPlayerMode, child) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (currentTrack?.isNarration == true) ...[
                          GenericIconButton(
                            style: appStyle,
                            tooltip: context.l10n.playerSkipSpeech,
                            icon: Icon(
                              Symbols.skip_next,
                              color: activeColor,
                              size: 20,
                            ),
                            onPressed: () =>
                                context.read<PlaybackCoordinator>().skipDJSpeech(),
                          ),
                          SizedBox(width: controlSpacing),
                        ],
                        if (showLyricsButton) ...[
                          GenericIconButton(
                            style: appStyle,
                            tooltip: currentTrack?.isNarration == true
                                ? context.l10n.playerUnavailableDuringDjSpeech
                                : null,
                            icon: Icon(
                              tokens.lyricsIcon,
                              color: currentTrack?.isNarration == true
                                  ? inactiveColor.withValues(alpha: 0.4)
                                  : isFullScreenOpen
                                  ? fullPlayerMode ==
                                            FullPlayerDesktopMode.lyrics
                                        ? activeColor
                                        : inactiveColor
                                  : isLyricsRouteOpen
                                  ? activeColor
                                  : inactiveColor,
                              size: 20,
                            ),
                            onPressed: currentTrack == null ||
                                    currentTrack?.isNarration == true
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
                          SizedBox(width: controlSpacing),
                        ],
                        if (showQueueButton) ...[
                          if (isDJMode)
                            GenericIconButton(
                              style: appStyle,
                              tooltip: context.l10n.playerDjLabel,
                              icon: Icon(
                                Symbols.headphones,
                                color: activeColor,
                                size: 20,
                              ),
                              onPressed: openOrToggleDJ,
                            )
                          else
                            GenericIconButton(
                              style: appStyle,
                              icon: Icon(
                                tokens.queueIcon,
                                color: isFullScreenOpen
                                    ? fullPlayerMode ==
                                              FullPlayerDesktopMode.queue
                                          ? activeColor
                                          : inactiveColor
                                    : isQueueOpen
                                    ? activeColor
                                    : inactiveColor,
                                size: 20,
                              ),
                              onPressed: () {
                                if (isFullScreenOpen) {
                                  if (fullPlayerMode ==
                                      FullPlayerDesktopMode.queue) {
                                    AppNavigation.instance
                                        .restorePreviousFullPlayerDesktopMode();
                                  } else {
                                    AppNavigation.instance
                                        .setFullPlayerDesktopMode(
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
                          SizedBox(width: controlSpacing),
                        ],
                      ],
                    );
                  },
                ),
                _ConnectMenuButton(
                  iconSize: 20,
                  appStyle: appStyle,
                  inactiveColor: inactiveColor,
                  activeColorOverride: activeColor,
                ),
                SizedBox(width: controlSpacing / 2),
                PlaybackSpeedButton(
                  popupOrientation: Axis.horizontal,
                  color: inactiveColor,
                  activeColor: activeColor,
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  borderRadius: tokens.buttonRadius,
                ),
                SizedBox(width: controlSpacing / 2),
                Selector2<
                  global_audio_player.WispAudioHandler,
                  ConnectSessionProvider,
                  _VolumeControlState
                >(
                  selector: (context, player, connect) =>
                      _VolumeControlState.from(player, connect),
                  builder: (context, volState, child) {
                    final player = context
                        .read<global_audio_player.WispAudioHandler>();
                    final connect = context.read<ConnectSessionProvider>();
                    final volume = volState.volume;
                    if (!showVolumeSlider) {
                      return _VolumePopupButton(
                        inactiveColor: inactiveColor,
                        accentColor: activeColor,
                      );
                    }

                    final iconColor = volState.enabled
                        ? inactiveColor
                        : inactiveColor.withValues(alpha: 0.4);

                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GenericIconButton(
                          style: appStyle,
                          mouseCursor: volState.enabled
                              ? SystemMouseCursors.click
                              : SystemMouseCursors.basic,
                          tooltip: volume <= 0.001
                              ? context.l10n.playerUnmute
                              : context.l10n.playerMute,
                          onPressed: volState.enabled
                              ? (volState.isRemote
                                    ? connect.toggleRemoteMute
                                    : player.toggleMute)
                              : null,
                          icon: Icon(
                            volume <= 0.001
                                ? tokens.volumeOffIcon
                                : volume < 0.5
                                ? tokens.volumeDownIcon
                                : tokens.volumeUpIcon,
                            color: iconColor,
                            size: 20,
                          ),
                        ),
                        SizedBox(width: volumeSpacing),
                        SizedBox(
                          width: 100,
                          child: _HoverVolumeSlider(
                            value: volume,
                            onChanged: volState.enabled
                                ? (value) => volState.isRemote
                                      ? connect.setRemoteVolume(value)
                                      : player.setVolume(value)
                                : null,
                            primaryColor: activeColor,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (!isFullScreenOpen) ...[
                  SizedBox(width: controlSpacing / 2),
                  GenericIconButton(
                    style: appStyle,
                    icon: Icon(
                      tokens.fullscreenIcon,
                      color: inactiveColor,
                      size: 20,
                    ),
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
                  SizedBox(width: controlSpacing / 2),
                ],
              ],
            );
          },
        );
      },
    );
  }
}

Future<void> _openFullPlayer(BuildContext context) async {
  final currentRoute = ModalRoute.of(context);
  if (currentRoute?.settings.name == '/player') {
    return;
  }
  await AppNavigation.instance.openFullPlayer();
}

void _openLyrics(BuildContext context) {
  final currentRoute = ModalRoute.of(context);
  if (currentRoute?.settings.name == '/lyrics') {
    return;
  }
  AppNavigation.instance.openLyrics();
}

void _openQueue(BuildContext context) {
  final currentRoute = ModalRoute.of(context);
  if (currentRoute?.settings.name == '/queue') {
    return;
  }
  AppNavigation.instance.openQueue();
}

Future<void> _openConnectMenuWithAccent(BuildContext context) async {
  final connect = context.read<ConnectSessionProvider>();
  connect.startDiscovery();

  final isMobile = isMobilePlatform;

  if (isMobile) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final mediaQuery = MediaQuery.of(sheetContext);
        final maxHeight = mediaQuery.size.height * 0.75;
        return SafeArea(
          top: false,
          child: Container(
            height: maxHeight,
            decoration: BoxDecoration(
              color: sheetContext.colors.surfaceElevated,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
            ),
            child: ConnectMenu(
              compact: true,
              onClose: () => Navigator.of(sheetContext).pop(),
            ),
          ),
        );
      },
    );
    return;
  }

  final navigation = context.read<NavigationState>();
  if (navigation.desktopImmersiveMode) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: dialogContext.colors.surfaceElevated,
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 360,
          height: 480,
          child: ConnectMenu(
            compact: true,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    );
    return;
  }
  final isConnectSidebarOpen =
      navigation.rightSidebarVisible &&
      navigation.rightSidebarContent == RightSidebarContent.connect;
  if (isConnectSidebarOpen) {
    navigation.showLibrarySidebar();
    return;
  }
  navigation.showConnectSidebar();
}

class _ConnectMenuButton extends StatelessWidget {
  final double iconSize;
  final Color? inactiveColor;
  final Color? activeColorOverride;
  final AppStyle appStyle;

  const _ConnectMenuButton({
    required this.iconSize,
    required this.appStyle,
    this.inactiveColor,
    this.activeColorOverride,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor =
        activeColorOverride ?? Theme.of(context).colorScheme.primary;
    final icon = context.tokens.connectIcon;

    Widget buildIconButton(bool isActive) {
      return GenericIconButton(
        style: appStyle,
        icon: Icon(
          icon,
          color: isActive
              ? activeColor
              : (inactiveColor ?? context.colors.textSecondary),
          size: iconSize,
        ),
        tooltip: context.l10n.playerHandoff,
        onPressed: () => _openConnectMenuWithAccent(context),
      );
    }

    if (isMobilePlatform) {
      return Selector<ConnectSessionProvider, bool>(
        selector: (context, connect) {
          return connect.isLinked;
        },
        builder: (context, isActive, child) {
          return buildIconButton(isActive);
        },
      );
    } else {
      return Selector2<ConnectSessionProvider, NavigationState, bool>(
        selector: (context, connect, navigation) {
          final isDesktopConnectMenuOpen =
              !isMobilePlatform &&
              navigation.rightSidebarVisible &&
              navigation.rightSidebarContent == RightSidebarContent.connect;
          return connect.isLinked || isDesktopConnectMenuOpen;
        },
        builder: (context, isActive, child) {
          return buildIconButton(isActive);
        },
      );
    }
  }
}

class _VolumeControlState {
  final double volume;
  final bool isRemote;
  final bool enabled;

  const _VolumeControlState({
    required this.volume,
    required this.isRemote,
    required this.enabled,
  });

  factory _VolumeControlState.from(
    global_audio_player.WispAudioHandler player,
    ConnectSessionProvider connect,
  ) {
    if (connect.isHost && connect.isLinked) {
      return _VolumeControlState(
        volume: connect.effectiveRemoteVolume,
        isRemote: true,
        enabled: connect.canControlRemoteVolume,
      );
    }
    return _VolumeControlState(
      volume: player.userVolume,
      isRemote: false,
      enabled: true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _VolumeControlState &&
      other.volume == volume &&
      other.isRemote == isRemote &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(volume, isRemote, enabled);
}

class _VolumePopupButton extends StatelessWidget {
  final Color? inactiveColor;
  final Color? accentColor;

  const _VolumePopupButton({this.inactiveColor, this.accentColor});

  @override
  Widget build(BuildContext context) {
    return Selector2<
      global_audio_player.WispAudioHandler,
      ConnectSessionProvider,
      _VolumeControlState
    >(
      selector: (context, player, connect) =>
          _VolumeControlState.from(player, connect),
      builder: (context, volState, child) {
        final volume = volState.volume;
        final baseColor = inactiveColor ?? context.colors.textSecondary;
        return GenericIconButton(
          mouseCursor: SystemMouseCursors.click,
          tooltip: context.l10n.playerVolume,
          onPressed: () => _openVolumeMenu(context, accentColor: accentColor),
          icon: Icon(
            volume <= 0.001
                ? Icons.volume_off
                : volume < 0.5
                ? Icons.volume_down
                : Icons.volume_up,
            color: volState.enabled
                ? baseColor
                : baseColor.withValues(alpha: 0.4),
            size: 20,
          ),
        );
      },
    );
  }
}

Future<void> _openVolumeMenu(BuildContext context, {Color? accentColor}) async {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final button = context.findRenderObject() as RenderBox;
  final buttonRect = Rect.fromPoints(
    button.localToGlobal(Offset.zero, ancestor: overlay),
    button.localToGlobal(
      button.size.bottomRight(Offset.zero),
      ancestor: overlay,
    ),
  );

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.l10n.commonDismiss,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return _VolumeQuickPanel(
        anchorRect: buttonRect,
        overlaySize: overlay.size,
        accentColor: accentColor,
      );
    },
  );
}

class _VolumeQuickPanel extends StatelessWidget {
  final Rect anchorRect;
  final Size overlaySize;
  final Color? accentColor;

  const _VolumeQuickPanel({
    required this.anchorRect,
    required this.overlaySize,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final themePrimary = accentColor ?? Theme.of(context).colorScheme.primary;
    const panelWidth = 76.0;
    const panelHeight = 196.0;
    const margin = 8.0;

    final left = (anchorRect.center.dx - (panelWidth / 2)).clamp(
      margin,
      overlaySize.width - panelWidth - margin,
    );
    final top = (anchorRect.top - panelHeight - margin).clamp(
      margin,
      overlaySize.height - panelHeight - margin,
    );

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
            color: context.colors.surfaceElevated,
            borderRadius: BorderRadius.circular(12),
            elevation: 10,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.colors.borderSubtle),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 0,
                  vertical: 16,
                ),
                child: Selector2<
                  global_audio_player.WispAudioHandler,
                  ConnectSessionProvider,
                  _VolumeControlState
                >(
                  selector: (context, player, connect) =>
                      _VolumeControlState.from(player, connect),
                  builder: (context, volState, child) {
                    final player = context
                        .read<global_audio_player.WispAudioHandler>();
                    final connect = context.read<ConnectSessionProvider>();
                    final volume = volState.volume;
                    final colors = context.colors;
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: Text(
                            '${(volume * 100).round()}%',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: volState.enabled
                                  ? colors.textSecondary
                                  : colors.textSecondary.withValues(alpha: 0.45),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: RotatedBox(
                            quarterTurns: 3,
                            child: _HoverVolumeSlider(
                              value: volume,
                              onChanged: volState.enabled
                                  ? (value) => volState.isRemote
                                        ? connect.setRemoteVolume(value)
                                        : player.setVolume(value)
                                  : null,
                              primaryColor: themePrimary,
                            ),
                          ),
                        ),
                        GenericIconButton(
                          tooltip: volume <= 0.001
                              ? context.l10n.playerUnmute
                              : context.l10n.playerMute,
                          onPressed: volState.enabled
                              ? (volState.isRemote
                                    ? connect.toggleRemoteMute
                                    : player.toggleMute)
                              : null,
                          icon: Icon(
                            volume <= 0.001
                                ? Icons.volume_off
                                : volume < 0.5
                                ? Icons.volume_down
                                : Icons.volume_up,
                            color: volState.enabled
                                ? colors.textSecondary
                                : colors.textSecondary.withValues(alpha: 0.4),
                            size: 18,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HoverVolumeSlider extends StatefulWidget {
  final double value;
  final ValueChanged<double>? onChanged;
  final Color primaryColor;

  const _HoverVolumeSlider({
    required this.value,
    required this.onChanged,
    required this.primaryColor,
  });

  @override
  State<_HoverVolumeSlider> createState() => _HoverVolumeSliderState();
}

class _HoverVolumeSliderState extends State<_HoverVolumeSlider> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = widget.onChanged != null;
    final activeColor =
        enabled && _isHovering ? widget.primaryColor : colors.textMuted;

    final slider = GenericSlider(
      min: 0,
      max: 1,
      value: widget.value,
      divisions: 100,
      label: '${(widget.value.clamp(0.0, 1.0) * 100).round()}%',
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      activeTrackColor: activeColor,
      inactiveTrackColor: colors.trackInactive,
      thumbColor: colors.textPrimary,
      overlayColor: widget.primaryColor.withValues(alpha: 0.2),
      onChanged: widget.onChanged,
    );

    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovering = true),
        onExit: (_) => setState(() => _isHovering = false),
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: enabled ? slider : Opacity(opacity: 0.45, child: slider),
      ),
    );
  }
}

String? _linkedDeviceLabel(ConnectSessionProvider connect) {
  final cachedName = connect.linkedPeerName;
  if (cachedName != null && cachedName.trim().isNotEmpty) {
    return cachedName;
  }

  final linkedId = connect.linkedDeviceId;
  if (linkedId == null || linkedId.isEmpty) return null;

  for (final device in connect.discoveredDevices) {
    if (device.id == linkedId) {
      return device.name;
    }
  }

  if (linkedId.length > 10) {
    return 'Device ${linkedId.substring(0, 10)}';
  }

  return 'Device $linkedId';
}

String? _handoffStatusMessage(
  BuildContext context,
  ConnectSessionProvider connect,
) {
  final l10n = context.l10n;
  if (connect.phase == ConnectPhase.pairing && !connect.isLinked) {
    return l10n.handoffBannerWaiting;
  }

  if (connect.isLinked) {
    final label = _linkedDeviceLabel(connect) ?? l10n.playerDeviceLabel;
    if (connect.isTarget) {
      return l10n.handoffBannerControllingFrom(label);
    }
    final source = connect.activeHandoffCartridgeName ?? l10n.handoffTitle;
    return l10n.handoffBannerListeningOn(source, label);
  }

  return null;
}

class _PositionData {
  final Duration position;
  final Duration bufferedPosition;
  final Duration duration;
  final bool isLoading;

  const _PositionData({
    required this.position,
    this.bufferedPosition = Duration.zero,
    required this.duration,
    this.isLoading = false,
  });

  @override
  bool operator ==(Object other) =>
      other is _PositionData &&
      other.position.inMilliseconds == position.inMilliseconds &&
      other.bufferedPosition.inMilliseconds ==
          bufferedPosition.inMilliseconds &&
      other.duration.inMilliseconds == duration.inMilliseconds &&
      other.isLoading == isLoading;

  @override
  int get hashCode => Object.hash(
    position.inMilliseconds,
    bufferedPosition.inMilliseconds,
    duration.inMilliseconds,
    isLoading,
  );
}

class _PlayPauseData {
  final bool isPlaying;
  final bool isLoading;
  final bool isBuffering;
  final bool isTransitioning;
  final bool isOnline;
  final String? currentTrackId;
  final bool currentTrackCached;
  final bool queueNotEmpty;
  final String? queueFirstId;
  final bool shuffleEnabled;
  final global_audio_player.RepeatMode? repeatMode;
  final bool isDJMode;
  final bool isNarration;

  const _PlayPauseData({
    required this.isPlaying,
    required this.isLoading,
    required this.isBuffering,
    required this.isTransitioning,
    required this.isOnline,
    required this.currentTrackId,
    required this.currentTrackCached,
    required this.queueNotEmpty,
    required this.queueFirstId,
    this.shuffleEnabled = false,
    this.repeatMode,
    this.isDJMode = false,
    this.isNarration = false,
  });

  @override
  bool operator ==(Object other) =>
      other is _PlayPauseData &&
      other.isPlaying == isPlaying &&
      other.isLoading == isLoading &&
      other.isBuffering == isBuffering &&
      other.isTransitioning == isTransitioning &&
      other.isOnline == isOnline &&
      other.currentTrackId == currentTrackId &&
      other.currentTrackCached == currentTrackCached &&
      other.queueNotEmpty == queueNotEmpty &&
      other.queueFirstId == queueFirstId &&
      other.shuffleEnabled == shuffleEnabled &&
      other.repeatMode == repeatMode &&
      other.isDJMode == isDJMode &&
      other.isNarration == isNarration;

  @override
  int get hashCode => Object.hash(
    isPlaying,
    isLoading,
    isBuffering,
    isTransitioning,
    isOnline,
    currentTrackId,
    currentTrackCached,
    queueNotEmpty,
    queueFirstId,
    shuffleEnabled,
    repeatMode,
    isDJMode,
    isNarration,
  );
}
