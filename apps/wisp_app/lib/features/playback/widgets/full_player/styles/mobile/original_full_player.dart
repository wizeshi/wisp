// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/connect/widgets/connect_menu.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/views/queue_view.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/audio_quality_badge.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/playback_speed_popup.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart'
    as global_audio_player;
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/connect/connect_device_indicator.dart';
import 'package:wisp/shared/widgets/display/focus_freeze_builder.dart';
import 'package:wisp/shared/widgets/display/marquee_text.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/lyrics/word_fill_lyrics_line.dart';
import 'package:wisp/shared/widgets/playback/track_cache_indicator.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';

import '../../components/canvas_video.dart';
import '../../components/clickable_artist_names.dart';
import '../../components/full_player_lyrics_view.dart';
import '../../components/inline_delay_editor.dart';
import 'package:wisp/features/playback/widgets/lyrics_share/lyrics_share_dialog.dart';
import '../../components/player_hero.dart';
import '../../components/rotating_blurred_cover_background.dart';

enum OriginalMobilePlayerMode { player, lyrics, queue }

/// Material 3 Expressive mobile full-screen player for the Original style.
class OriginalMobileFullScreenPlayer extends StatefulWidget {
  final ScrollController scrollController;

  const OriginalMobileFullScreenPlayer({
    required this.scrollController,
    super.key,
  });

  @override
  State<OriginalMobileFullScreenPlayer> createState() =>
      _OriginalMobileFullScreenPlayerState();
}

class _OriginalMobileFullScreenPlayerState
    extends State<OriginalMobileFullScreenPlayer> {
  static final Map<String, Future<String?>> _canvasUrlFutureCache =
      <String, Future<String?>>{};

  OriginalMobilePlayerMode _mode = OriginalMobilePlayerMode.player;
  LyricsResult? _cachedLyricsForNonEmpty;
  List<LyricsLine> _cachedNonEmptyLines = const [];

  List<LyricsLine> _nonEmptyLines(LyricsResult lyrics) {
    if (!identical(_cachedLyricsForNonEmpty, lyrics)) {
      _cachedLyricsForNonEmpty = lyrics;
      _cachedNonEmptyLines = nonEmptyLyricsLines(lyrics.lines);
    }
    return _cachedNonEmptyLines;
  }

  void _setMode(OriginalMobilePlayerMode mode) {
    if (_mode == mode) return;
    setState(() {
      _mode = mode;
    });
  }

  Future<String?>? _getCanvasUrlFuture(
    MetadataManager metadataManager,
    GenericSong? currentTrack,
    bool canUseCanvas,
  ) {
    if (!canUseCanvas ||
        currentTrack == null ||
        currentTrack.isNarration ||
        currentTrack.isEpisode) {
      return null;
    }
    final cached = _canvasUrlFutureCache[currentTrack.id];
    if (cached != null) {
      return cached;
    }
    while (_canvasUrlFutureCache.length > 48) {
      _canvasUrlFutureCache.remove(_canvasUrlFutureCache.keys.first);
    }
    final future = metadataManager.getCanvasUrl(
      currentTrack.id,
      source: currentTrack.source,
    );
    _canvasUrlFutureCache[currentTrack.id] = future;
    future.then(
      (_) {},
      onError: (_) {
        if (identical(_canvasUrlFutureCache[currentTrack.id], future)) {
          _canvasUrlFutureCache.remove(currentTrack.id);
        }
      },
    );
    return future;
  }

  Future<void> _openAlbumFromPlayer(GenericSimpleAlbum album) async {
    await AppNavigation.instance.closeFullPlayer();
    if (!mounted) return;
    AppNavigation.instance.openSharedList(
      context,
      id: album.id,
      type: SharedListType.album,
      initialTitle: album.title,
      source: album.source,
    );
  }

  Future<void> _openHandoffSheet(BuildContext context) async {
    final connect = context.read<ConnectSessionProvider>();
    connect.startDiscovery();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.75;
        return SafeArea(
          top: false,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: Container(
              height: maxHeight,
              color: sheetContext.colors.surfaceElevated,
              child: ConnectMenu(
                compact: true,
                onClose: () => Navigator.of(sheetContext).pop(),
              ),
            ),
          ),
        );
      },
    );
  }

  String? _resolveHandoffPeerName(ConnectSessionProvider connect) {
    final cachedName = connect.linkedPeerName;
    if (cachedName != null && cachedName.trim().isNotEmpty) {
      return cachedName;
    }
    final peerId = connect.linkedDeviceId;
    if (peerId == null) return null;
    for (final device in connect.discoveredDevices) {
      if (device.id == peerId) {
        return device.name;
      }
    }
    return null;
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

  bool _isUiLoading(
    global_audio_player.WispAudioHandler player,
    bool useHandoffState, [
    Duration? position,
  ]) {
    if (useHandoffState) return false;
    if (player.isLoading || player.isBuffering || player.isTrackTransitioning) {
      return true;
    }
    if (player.currentTrack == null) return false;
    return !player.isPlaying &&
        player.duration.inMilliseconds == 0 &&
        (position ?? player.position).inMilliseconds <= 0;
  }

  Widget _buildHeader(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
  ) {
    final tonalDecoration = M3EIconButtonDecoration(
      backgroundColor: WidgetStatePropertyAll(
        Colors.white.withValues(alpha: 0.12),
      ),
    );

    return Selector2<
      global_audio_player.WispAudioHandler,
      ConnectSessionProvider,
      (String, String, bool)
    >(
      selector: (context, p, connect) {
        final contextType = p.playbackContext?.type;
        final contextName = p.playbackContext?.name;

        String firstLine = context.l10n.playerPlayingFrom.toUpperCase();
        String secondLine = '';

        if (contextType != null &&
            contextName != null &&
            contextName.isNotEmpty) {
          secondLine =
              contextType == global_audio_player.PlaybackContextType.artist
              ? 'Top 10 - $contextName'
              : contextName;
        }

        if (connect.phase == ConnectPhase.pairing) {
          firstLine = 'HANDOFF | PAIRING';
          secondLine = connect.pendingPairRequest != null
              ? context.l10n.playerIncomingPairing
              : context.l10n.playerWaitingForDevice;
        } else if (connect.isLinked) {
          if (connect.isHost) {
            firstLine = 'HANDOFF | LISTENING ON';
            secondLine = _resolveHandoffPeerName(connect) ??
          context.l10n.playerLinkedDevice;
          } else if (connect.isTarget) {
            firstLine = 'HANDOFF | CONTROLLING FROM';
            secondLine = _resolveHandoffPeerName(connect) ??
          context.l10n.playerHostDevice;
          }
        }

        return (firstLine, secondLine, p.currentTrack != null);
      },
      builder: (context, header, _) {
        final firstLine = header.$1;
        final secondLine = header.$2;
        final hasTrack = header.$3;

        return Stack(
          alignment: Alignment.center,
          children: [
            if (secondLine.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 92),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      firstLine,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8,
                      ),
                    ),
                    Text(
                      secondLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                M3EIconButton(
                  variant: M3EIconButtonVariant.tonal,
                  decoration: tonalDecoration,
                  size: M3EIconButtonSize.sm,
                  shape: M3EIconButtonShapeVariant.round,
                  icon: const Icon(
                    Symbols.keyboard_arrow_down,
                    color: Colors.white,
                    size: 24,
                  ),
                  tooltip: context.l10n.playerCollapse,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const Spacer(),
                PlaybackSpeedButton(
                  popupOrientation: Axis.vertical,
                  darkSurface: true,
                  color: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  fontSize: 11.5,
                ),
                const SizedBox(width: 6),
                M3EIconButton(
                  variant: M3EIconButtonVariant.tonal,
                  decoration: tonalDecoration,
                  size: M3EIconButtonSize.sm,
                  shape: M3EIconButtonShapeVariant.round,
                  icon: const Icon(
                    Symbols.more_vert,
                    color: Colors.white,
                    size: 22,
                  ),
                  tooltip: context.l10n.playerMoreOptions,
                  onPressed: !hasTrack
                      ? null
                      : () {
                          final track = context
                              .read<global_audio_player.WispAudioHandler>()
                              .currentTrack;
                          if (track == null) return;
                          unawaited(
                            EntityContextMenus.showTrackMenuWithCanvasToggle(
                              context,
                              track: track,
                            ),
                          );
                        },
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildCoverImage(
    String imageUrl,
    double radius, {
    bool isLarge = true,
    bool isNarration = false,
  }) {
    if (isNarration) {
      return Selector<global_audio_player.WispAudioHandler, bool>(
        selector: (_, p) => p.isPlaying,
        builder: (_, isPlaying, _) => isLarge
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: DJArtworkAvatar(isSpeaking: isPlaying),
              )
            : DJArtworkAvatar(size: 48, isSpeaking: isPlaying),
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ArtworkThumbnail(
        source: ArtworkSource.fromUrl(imageUrl),
        size: isLarge ? ArtworkSize.full : ArtworkSize.small,
        width: double.infinity,
        height: double.infinity,
        borderRadius: BorderRadius.circular(radius),
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        useOldImageOnUrlChange: true,
        placeholder: Container(
          color: const Color(0xFF1F1F1F),
          child: const Center(
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
        errorWidget: _buildPlaceholderArtwork(isLarge: isLarge),
      ),
    );
  }

  Widget _buildPlaceholderArtwork({bool isLarge = true}) {
    return Container(
      color: const Color(0xFF1F1F1F),
      child: Center(
        child: Icon(
          Symbols.music_note,
          size: isLarge ? 64 : 26,
          color: Colors.white30,
        ),
      ),
    );
  }

  Widget _buildArtworkSection(
    BuildContext context, {
    required GenericSong? currentTrack,
    required String imageUrl,
    required bool hideNowPlayingCover,
    required double maxCoverSize,
    required LyricsCartridge lyricsCartridge,
  }) {
    final isPlayerMode = _mode == OriginalMobilePlayerMode.player;
    const compactSize = 56.0;
    final targetSize = isPlayerMode ? maxCoverSize : compactSize;
    final targetRadius = isPlayerMode ? 20.0 : 10.0;
    final shouldHide = isPlayerMode && hideNowPlayingCover;
    final artists = currentTrack?.artists ?? const <GenericSimpleArtist>[];
    final album = currentTrack?.album;
    final hasAlbum = album != null && album.id.isNotEmpty;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeInOutCubic,
      height: targetSize,
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeInOutCubic,
            alignment: isPlayerMode ? Alignment.center : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeInOutCubic,
              width: targetSize,
              height: targetSize,
              child: shouldHide
                  ? const SizedBox.expand()
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: isPlayerMode
                          ? null
                          : () => _setMode(OriginalMobilePlayerMode.player),
                      child: PlayerArtworkHero(
                        enabled: true,
                        borderRadius: BorderRadius.circular(targetRadius),
                        child: _buildCoverImage(
                          imageUrl,
                          targetRadius,
                          isLarge: isPlayerMode,
                          isNarration: currentTrack?.isNarration ?? false,
                        ),
                      ),
                    ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              ignoring: isPlayerMode,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: isPlayerMode ? 0 : 1,
                child: Padding(
                  padding: const EdgeInsets.only(left: compactSize + 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: GestureDetector(
                                    onTap: hasAlbum
                                        ? () => unawaited(
                                            _openAlbumFromPlayer(album),
                                          )
                                        : null,
                                    child: Text(
                                      currentTrack?.title ?? context.l10n.playerNoTrackPlaying,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                if (currentTrack != null)
                                  TrackBadges(
                                    track: currentTrack,
                                    leadingSpacing: 6,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            ClickableArtistNames(
                              artists: artists,
                              enabled: !(currentTrack?.isNarration ?? false),
                              emptyText: context.l10n.playerNoArtist,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_mode == OriginalMobilePlayerMode.lyrics &&
                          currentTrack != null &&
                          !currentTrack.isNarration) ...[
                        const SizedBox(width: 6),
                        LyricsShareButton(
                          track: currentTrack,
                          color: Colors.white,
                          iconSize: 18,
                          minSize: 30,
                        ),
                        const SizedBox(width: 4),
                        InlineDelayEditor(
                          lyricsCartridge: lyricsCartridge,
                          trackId: currentTrack.id,
                          visible: true,
                          liquidGlass: true,
                          showLabel: false,
                        ),
                        const SizedBox(width: 4),
                      ],
                      LikeButton(
                        track: currentTrack,
                        iconSize: 22,
                        color: Colors.white,
                        padding: const EdgeInsets.all(2),
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSingleLyricsLine(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    LyricsCartridge lyricsCartridge,
  ) {
    final currentTrack = player.currentTrack;
    if (currentTrack == null || currentTrack.isNarration) {
      return const SizedBox.shrink();
    }

    final wordState = lyricsCartridge.getState(
      currentTrack,
      LyricsSyncMode.word,
    );
    final lineState = lyricsCartridge.getState(
      currentTrack,
      LyricsSyncMode.line,
    );
    if (!wordState.isLoading &&
        wordState.lyrics == null &&
        wordState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        lyricsCartridge.ensureLyrics(currentTrack, LyricsSyncMode.word);
      });
    }

    lyricsCartridge.ensureDelayLoaded(currentTrack.id);

    final wordLyrics = wordState.lyrics;
    final lyrics = wordLyrics?.isWordSynced == true
        ? wordLyrics
        : wordState.hasFetched && !wordState.isLoading
        ? lineState.lyrics ?? wordLyrics
        : null;

    if ((wordLyrics == null || !wordLyrics.isWordSynced) &&
        !lineState.isLoading &&
        lineState.lyrics == null &&
        lineState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        lyricsCartridge.ensureLyrics(currentTrack, LyricsSyncMode.line);
      });
    }

    if (lyrics == null || lyrics.lines.isEmpty || !lyrics.isSynced) {
      return const SizedBox.shrink();
    }

    final lines = _nonEmptyLines(lyrics);
    if (lines.isEmpty) {
      return const SizedBox.shrink();
    }
    final delayMs =
        (lyricsCartridge.getDelaySecondsCached(currentTrack.id) * 1000).round();
    final pauseLyricsWhenUnfocused = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.pausedBackgroundWidgetsEnabled.contains(
        PausedBackgroundWidget.lyricsFullscreen,
      ),
    );

    return _OriginalSingleLineLyricsGate(
      positionListenable:
          context.read<PlaybackCoordinator>().effectivePositionListenable,
      lyrics: lyrics,
      lines: lines,
      delayMs: delayMs,
      pauseLyricsWhenUnfocused: pauseLyricsWhenUnfocused,
    );
  }

  Widget _buildTrackInfo(
    BuildContext context,
    GenericSong? currentTrack, {
    bool showMiniCover = false,
    String imageUrl = '',
  }) {
    final title = currentTrack?.title ?? context.l10n.playerNoTrackPlaying;
    final artists = currentTrack?.artists ?? const <GenericSimpleArtist>[];
    final album = currentTrack?.album;
    final hasAlbum = album != null && album.id.isNotEmpty;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (showMiniCover) ...[
          PlayerArtworkHero(
            enabled: true,
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 48,
              height: 48,
              child: _buildCoverImage(
                imageUrl,
                10,
                isLarge: false,
                isNarration: currentTrack?.isNarration ?? false,
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: GestureDetector(
                      onTap: hasAlbum
                          ? () => unawaited(
                              _openAlbumFromPlayer(album),
                            )
                          : null,
                      child: MarqueeText(
                        text: title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ),
                  if (currentTrack != null)
                    TrackBadges(track: currentTrack, leadingSpacing: 6),
                ],
              ),
              const SizedBox(height: 4),
              ClickableArtistNames(
                artists: artists,
                album: album,
                enabled: !(currentTrack?.isNarration ?? false),
                emptyText: 'No Artist',
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        LikeButton(
          track: currentTrack,
          iconSize: 24,
          color: Colors.white,
        ),
      ],
    );
  }

  Widget _buildModeContent(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    LyricsCartridge lyricsCartridge,
  ) {
    switch (_mode) {
      case OriginalMobilePlayerMode.lyrics:
        return SizedBox.expand(
          child: FullPlayerLyricsSection(
            player: player,
            lyricsCartridge: lyricsCartridge,
            activeFontSize: 28.0,
            inactiveFontSize: 23.0,
            waitingDotColor: Theme.of(context).colorScheme.primary,
            topPadding: 12.0,
          ),
        );
      case OriginalMobilePlayerMode.queue:
        return const SizedBox.expand(
          child: ClipRRect(
            borderRadius: BorderRadius.all(Radius.circular(16)),
            child: QueueView(
              contentOnly: true,
              hideHeader: true,
              backgroundColor: Colors.transparent,
              listPadding: EdgeInsets.zero,
            ),
          ),
        );
      case OriginalMobilePlayerMode.player:
        return const SizedBox.shrink();
    }
  }

  Widget _buildProgressBar(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
  ) {
    final coordinator = context.read<PlaybackCoordinator>();
    final useHandoffState = context.select<PlaybackCoordinator, bool>(
      (c) => c.useLinkedPlaybackState,
    );
    final primaryColor = Theme.of(context).colorScheme.primary;

    final prefState = context.select<
      PreferencesProvider,
      ({
        bool freezeProgress,
        BackgroundWidgetBehavior behavior,
        bool throttleFocused,
        int fps,
      })
    >(
      (prefs) => (
        freezeProgress: prefs.pausedBackgroundWidgetsEnabled.contains(
          PausedBackgroundWidget.playerProgressBar,
        ),
        behavior: prefs.backgroundWidgetBehavior,
        throttleFocused: prefs.throttleFocusedPlaybackAnimations,
        fps: prefs.throttledAnimationFps,
      ),
    );
    final qualityBadge = AudioQualityBadge(
      preferredColor: Colors.white,
      child: AudioQualityPill(
        foregroundColor: Colors.white,
        backgroundColor: primaryColor.withValues(alpha: 0.2),
        borderColor: primaryColor.withValues(alpha: 0.4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        borderRadius: 999,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        highQualityIcon: Symbols.check_circle_filled,
        highQualityIconFill: 1,
      ),
    );

    return RepaintBoundary(
      child: Selector<
        global_audio_player.WispAudioHandler,
        ({
          Duration duration,
          bool isLoading,
          bool isBuffering,
          bool isTrackTransitioning,
          bool hasTrack,
          bool isPlaying,
        })
      >(
        selector: (context, p) => (
          duration: p.duration,
          isLoading: p.isLoading,
          isBuffering: p.isBuffering,
          isTrackTransitioning: p.isTrackTransitioning,
          hasTrack: p.currentTrack != null,
          isPlaying: p.isPlaying,
        ),
        child: qualityBadge,
        builder: (context, playbackState, qualityChild) {
          final duration = playbackState.duration;
          return _OriginalMobileProgressScrubber(
            player: player,
            coordinator: coordinator,
            useHandoffState: useHandoffState,
            duration: duration,
            primaryColor: primaryColor,
            qualityChild: qualityChild!,
            freezeProgress: prefState.freezeProgress,
            behavior: prefState.behavior,
            throttleFocused: prefState.throttleFocused,
            fps: prefState.fps,
            isUiLoading: _isUiLoading,
            formatDuration: _formatDuration,
          );
        },
      ),
    );
  }

  Widget _buildPlaybackControls(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
  ) {
    final tokens = context.tokens;
    final coordinator = context.read<PlaybackCoordinator>();
    final colorScheme = Theme.of(context).colorScheme;
    final useHandoffState = context.select<PlaybackCoordinator, bool>(
      (c) => c.useLinkedPlaybackState,
    );
    final isPlaying = context.select<PlaybackCoordinator, bool>(
      (c) => c.effectiveIsPlaying,
    );

    final tonalDecoration = M3EIconButtonDecoration(
      backgroundColor: WidgetStatePropertyAll(
        Colors.white.withValues(alpha: 0.12),
      ),
    );

    return Selector<
      global_audio_player.WispAudioHandler,
      ({
        bool isDJMode,
        bool isNarration,
        bool shuffleEnabled,
        global_audio_player.RepeatMode repeatMode,
        bool hasQueue,
        bool isLoading,
        bool isBuffering,
        bool isTrackTransitioning,
        bool hasTrack,
        bool isPlaying,
        Duration duration,
      })
    >(
      selector: (context, p) => (
        isDJMode: p.isDJMode,
        isNarration: p.isCurrentTrackNarration,
        shuffleEnabled: p.shuffleEnabled,
        repeatMode: p.repeatMode,
        hasQueue: p.queueTracks.isNotEmpty,
        isLoading: p.isLoading,
        isBuffering: p.isBuffering,
        isTrackTransitioning: p.isTrackTransitioning,
        hasTrack: p.currentTrack != null,
        isPlaying: p.isPlaying,
        duration: p.duration,
      ),
      builder: (context, state, _) {
        final isLoading = _isUiLoading(player, useHandoffState);
        final shuffleActive = !state.isDJMode && state.shuffleEnabled;
        final repeatActive =
            !state.isDJMode &&
            state.repeatMode != global_audio_player.RepeatMode.off;
        final repeatIcon =
            state.repeatMode == global_audio_player.RepeatMode.one
            ? tokens.repeatOneIcon
            : tokens.repeatIcon;

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            M3EIconButton(
              variant: shuffleActive
                  ? M3EIconButtonVariant.filled
                  : M3EIconButtonVariant.tonal,
              decoration: shuffleActive ? null : tonalDecoration,
              shape: M3EIconButtonShapeVariant.round,
              size: M3EIconButtonSize.sm,
              tooltip: state.isDJMode ? context.l10n.artistUnavailableInDj : context.l10n.listShuffle,
              icon: Icon(
                tokens.shuffleIcon,
                color: state.isDJMode
                    ? Colors.white30
                    : (shuffleActive ? colorScheme.onPrimary : Colors.white70),
                size: 20,
              ),
              onPressed: state.isDJMode ? null : coordinator.toggleShuffle,
            ),
            M3EIconButton(
              variant: M3EIconButtonVariant.tonal,
              decoration: tonalDecoration,
              shape: M3EIconButtonShapeVariant.round,
              size: M3EIconButtonSize.md,
              tooltip: context.l10n.playerPrevious,
              icon: Icon(
                tokens.playPrevIcon,
                color: !state.hasQueue ? Colors.white30 : Colors.white,
                size: 28,
              ),
              onPressed: !state.hasQueue ? null : coordinator.skipPrevious,
            ),
            _buildExpressivePlayPause(
              context,
              isPlaying: isPlaying,
              isLoading: isLoading,
              useHandoffState: useHandoffState,
              colorScheme: colorScheme,
              tokens: tokens,
            ),
            M3EIconButton(
              variant: M3EIconButtonVariant.tonal,
              decoration: tonalDecoration,
              shape: M3EIconButtonShapeVariant.round,
              size: M3EIconButtonSize.md,
              tooltip: state.isNarration ? context.l10n.playerSkipSpeech : context.l10n.playerNext,
              icon: Icon(
                tokens.playNextIcon,
                color: !state.hasQueue ? Colors.white30 : Colors.white,
                size: 28,
              ),
              onPressed: !state.hasQueue
                  ? null
                  : (state.isNarration
                        ? coordinator.skipDJSpeech
                        : coordinator.skipNext),
            ),
            M3EIconButton(
              variant: repeatActive
                  ? M3EIconButtonVariant.filled
                  : M3EIconButtonVariant.tonal,
              decoration: repeatActive ? null : tonalDecoration,
              shape: M3EIconButtonShapeVariant.round,
              size: M3EIconButtonSize.sm,
              tooltip: state.isDJMode ? context.l10n.artistUnavailableInDj : context.l10n.listRepeat,
              icon: Icon(
                repeatIcon,
                color: state.isDJMode
                    ? Colors.white30
                    : (repeatActive ? colorScheme.onPrimary : Colors.white70),
                size: 20,
              ),
              onPressed: state.isDJMode ? null : coordinator.toggleRepeat,
            ),
          ],
        );
      },
    );
  }

  Widget _buildExpressivePlayPause(
    BuildContext context, {
    required bool isPlaying,
    required bool isLoading,
    required bool useHandoffState,
    required ColorScheme colorScheme,
    required WispStyleTokens tokens,
  }) {
    final borderRadius = BorderRadius.circular(isPlaying ? 20 : 34);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      width: 68,
      height: 68,
      decoration: BoxDecoration(
        color: colorScheme.primary,
        borderRadius: borderRadius,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: borderRadius,
          onTap: isLoading
              ? null
              : () {
                  final coordinator = context.read<PlaybackCoordinator>();
                  if (isPlaying) {
                    coordinator.pause();
                  } else {
                    final audio = context
                        .read<global_audio_player.WispAudioHandler>();
                    if (!useHandoffState &&
                        (audio.isLoading ||
                            audio.isBuffering ||
                            audio.isTrackTransitioning)) {
                      return;
                    }
                    coordinator.play();
                  }
                },
          child: Center(
            child: isLoading
                ? M3EProgressIndicator.circularWavy(
                    size: 28,
                    strokeWidth: 2.5,
                    color: colorScheme.onPrimary,
                  )
                : Icon(
                    isPlaying ? tokens.pauseIcon : tokens.playIcon,
                    color: colorScheme.onPrimary,
                    size: 34,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomUtilities(BuildContext context) {
    return ConnectDeviceIndicator(
      detailedBuilder:
          (
            context,
            showConnectStatus,
            connectStatusWidget,
            deviceName,
            deviceIcon,
          ) {
            return OriginalMobileUtilitiesRow(
              showConnectStatus: showConnectStatus,
              deviceName: deviceName,
              deviceIcon: deviceIcon,
              onConnectTap: () => unawaited(_openHandoffSheet(context)),
              selectedMode: _mode,
              onModeChanged: _setMode,
            );
          },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<global_audio_player.WispAudioHandler, GenericSong?>(
      selector: (context, p) => p.currentTrack,
      builder: (context, currentTrack, child) {
        final player = context.read<global_audio_player.WispAudioHandler>();
        final imageUrl = currentTrack?.thumbnailUrl ?? '';
        final useCanvas = context.select<PreferencesProvider, bool>(
          (prefs) => prefs.animatedCanvasEnabled,
        );
        final metadataManager = context.read<MetadataManager>();
        final canUseCanvas =
            useCanvas &&
            currentTrack != null &&
            metadataManager.hasCapability(
              MetadataCapability.canvas,
              source: currentTrack.source,
            );
        final canvasFuture = _getCanvasUrlFuture(
          metadataManager,
          currentTrack,
          canUseCanvas,
        );

        final viewPadding = MediaQuery.viewPaddingOf(context);
        final windowPadding = MediaQueryData.fromView(
          WidgetsBinding.instance.platformDispatcher.views.first,
        ).padding;
        final topInset = viewPadding.top == 0
            ? windowPadding.top
            : viewPadding.top;
        final bottomInset = viewPadding.bottom == 0
            ? windowPadding.bottom
            : viewPadding.bottom;

        return FutureBuilder<String?>(
          future: canvasFuture,
          builder: (context, canvasSnapshot) {
            final canvasUrl =
                canUseCanvas &&
                    canvasFuture != null &&
                    canvasSnapshot.connectionState == ConnectionState.done
                ? (canvasSnapshot.data ?? '')
                : '';
            final hasCanvas = canvasUrl.isNotEmpty;
            final isPlayerMode = _mode == OriginalMobilePlayerMode.player;
            final useCanvasBg = isPlayerMode && hasCanvas;

            return Stack(
              fit: StackFit.expand,
              children: [
                if (!useCanvasBg)
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: RotatingBlurredCoverBackground(
                        imageUrl: imageUrl,
                        blurSigma: 72,
                      ),
                    ),
                  ),
                if (useCanvasBg)
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CanvasVideo(
                        url: canvasUrl,
                        fallbackUrl: imageUrl,
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.48),
                  ),
                ),
                WispSingleChildScrollView(
                  controller: widget.scrollController,
                  physics: const ClampingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  child: SizedBox(
                    height: MediaQuery.sizeOf(context).height,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        24,
                        topInset + 8,
                        24,
                        bottomInset + 16,
                      ),
                      child: Column(
                        children: [
                          _buildHeader(context, player),
                          const SizedBox(height: 12),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final availableForCover = math.max(
                                  160.0,
                                  constraints.maxHeight - 124.0,
                                );
                                final maxCoverSize = math
                                    .min(
                                      constraints.maxWidth,
                                      availableForCover,
                                    )
                                    .clamp(160.0, 360.0);
                                final topSpacerHeight = isPlayerMode
                                    ? math.max(
                                        0.0,
                                        (availableForCover - maxCoverSize) /
                                            2.0,
                                      )
                                    : 0.0;

                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 320,
                                      ),
                                      curve: Curves.easeInOutCubic,
                                      height: topSpacerHeight,
                                    ),
                                    KeyedSubtree(
                                      key: const ValueKey(
                                        'original-cover-section',
                                      ),
                                      child: _buildArtworkSection(
                                        context,
                                        currentTrack: currentTrack,
                                        imageUrl: imageUrl,
                                        hideNowPlayingCover: useCanvasBg,
                                        maxCoverSize: maxCoverSize,
                                        lyricsCartridge:
                                            context.read<LyricsCartridge>(),
                                      ),
                                    ),
                                    if (isPlayerMode) ...[
                                      const Spacer(),
                                      Consumer<LyricsCartridge>(
                                        builder: (ctx, lyricsCartridge, _) =>
                                            _buildSingleLyricsLine(
                                              ctx,
                                              player,
                                              lyricsCartridge,
                                            ),
                                      ),
                                      const Spacer(),
                                      _buildTrackInfo(
                                        context,
                                        currentTrack,
                                        showMiniCover: useCanvasBg,
                                        imageUrl: imageUrl,
                                      ),
                                      const SizedBox(height: 12),
                                    ] else ...[
                                      const SizedBox(height: 12),
                                      Expanded(
                                        child: AnimatedSwitcher(
                                          duration: const Duration(
                                            milliseconds: 240,
                                          ),
                                          child: KeyedSubtree(
                                            key:
                                                ValueKey<
                                                  OriginalMobilePlayerMode
                                                >(_mode),
                                            child: _buildModeContent(
                                              context,
                                              player,
                                              context.read<LyricsCartridge>(),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                    ],
                                  ],
                                );
                              },
                            ),
                          ),
                          _buildProgressBar(context, player),
                          const SizedBox(height: 14),
                          _buildPlaybackControls(context, player),
                          const SizedBox(height: 14),
                          _buildBottomUtilities(context),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Bottom utilities row for [OriginalMobileFullScreenPlayer]: a shrinking,
/// ellipsis-truncated Connect pill on the left and an icon-only segmented mode
/// selector on the right.
class OriginalMobileUtilitiesRow extends StatelessWidget {
  final bool showConnectStatus;
  final String? deviceName;
  final IconData? deviceIcon;
  final VoidCallback onConnectTap;
  final OriginalMobilePlayerMode selectedMode;
  final ValueChanged<OriginalMobilePlayerMode> onModeChanged;

  const OriginalMobileUtilitiesRow({
    super.key,
    required this.showConnectStatus,
    required this.deviceName,
    required this.deviceIcon,
    required this.onConnectTap,
    required this.selectedMode,
    required this.onModeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: showConnectStatus
                  ? primaryColor.withValues(alpha: 0.25)
                  : Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: onConnectTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        showConnectStatus
                            ? (deviceIcon ?? Symbols.cast_connected)
                            : Symbols.cast_connected,
                        size: 18,
                        color: showConnectStatus
                            ? primaryColor
                            : Colors.white70,
                      ),
                      if (showConnectStatus &&
                          deviceName != null &&
                          deviceName!.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            deviceName!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            softWrap: false,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.12),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildModeTab(
                mode: OriginalMobilePlayerMode.player,
                tooltip: context.l10n.playerTabPlayer,
                icon: Symbols.album,
                primaryColor: primaryColor,
                onPrimary: onPrimary,
              ),
              Selector<global_audio_player.WispAudioHandler, bool>(
                selector: (context, p) => p.currentTrack?.isNarration ?? false,
                builder: (context, isNarration, _) => _buildModeTab(
                  mode: OriginalMobilePlayerMode.lyrics,
                  tooltip: isNarration
                      ? context.l10n.playerUnavailableDuringDjSpeech
                      : context.l10n.playerLyrics,
                  icon: Symbols.lyrics,
                  primaryColor: primaryColor,
                  onPrimary: onPrimary,
                  enabled: !isNarration,
                ),
              ),
              _buildModeTab(
                mode: OriginalMobilePlayerMode.queue,
                tooltip: context.l10n.playerQueue,
                icon: Symbols.queue_music,
                primaryColor: primaryColor,
                onPrimary: onPrimary,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildModeTab({
    required OriginalMobilePlayerMode mode,
    required String tooltip,
    required IconData icon,
    required Color primaryColor,
    required Color onPrimary,
    bool enabled = true,
  }) {
    final isSelected = enabled && selectedMode == mode;
    final fg = !enabled
        ? Colors.white.withValues(alpha: 0.3)
        : (isSelected ? onPrimary : Colors.white70);

    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: enabled ? () => onModeChanged(mode) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? primaryColor.withValues(alpha: 0.92)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(icon, size: 20, color: fg),
        ),
      ),
    );
  }
}

class _OriginalSingleLineLyricsGate extends StatefulWidget {
  final ValueListenable<Duration> positionListenable;
  final LyricsResult lyrics;
  final List<LyricsLine> lines;
  final int delayMs;
  final bool pauseLyricsWhenUnfocused;

  const _OriginalSingleLineLyricsGate({
    required this.positionListenable,
    required this.lyrics,
    required this.lines,
    required this.delayMs,
    required this.pauseLyricsWhenUnfocused,
  });

  @override
  State<_OriginalSingleLineLyricsGate> createState() =>
      _OriginalSingleLineLyricsGateState();
}

class _OriginalSingleLineLyricsGateState
    extends State<_OriginalSingleLineLyricsGate> {
  late ({LyricsLine? line, int effectivePosition}) _current;
  String? _currentKey;

  ({LyricsLine? line, int effectivePosition}) _evaluate() {
    final rawMs = widget.positionListenable.value.inMilliseconds - widget.delayMs;
    final effectivePosition = rawMs < 0 ? 0 : rawMs;
    final timing = resolveSyncedLyricsTiming(widget.lines, effectivePosition);
    LyricsLine? line;
    if (timing.activeIndex >= 0 && timing.activeIndex < widget.lines.length) {
      line = widget.lines[timing.activeIndex];
    } else if (timing.nextIndex != null &&
        timing.nextIndex! < widget.lines.length) {
      final nextLine = widget.lines[timing.nextIndex!];
      if (nextLine.startTimeMs - effectivePosition <= 1800) {
        line = nextLine;
      }
    }
    return (line: line, effectivePosition: effectivePosition);
  }

  String _keyFor(({LyricsLine? line, int effectivePosition}) state) {
    final line = state.line;
    if (line != null && line.content.trim().isNotEmpty) {
      final isActive = state.effectivePosition >= line.startTimeMs;
      return '${line.startTimeMs}_${line.content.trim()}_$isActive';
    }
    return '__empty__';
  }

  @override
  void initState() {
    super.initState();
    _current = _evaluate();
    _currentKey = _keyFor(_current);
    widget.positionListenable.addListener(_onPositionChanged);
    AppFocusService.instance.isFocused.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _OriginalSingleLineLyricsGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionListenable != widget.positionListenable) {
      oldWidget.positionListenable.removeListener(_onPositionChanged);
      widget.positionListenable.addListener(_onPositionChanged);
    }
    _current = _evaluate();
    _currentKey = _keyFor(_current);
  }

  @override
  void dispose() {
    AppFocusService.instance.isFocused.removeListener(_onFocusChanged);
    widget.positionListenable.removeListener(_onPositionChanged);
    super.dispose();
  }

  void _onFocusChanged() {
    if (AppFocusService.instance.isFocused.value && mounted) {
      _syncNow();
    }
  }

  void _onPositionChanged() {
    if (widget.pauseLyricsWhenUnfocused &&
        !AppFocusService.instance.isFocused.value) {
      return;
    }
    _syncNow();
  }

  void _syncNow() {
    final next = _evaluate();
    final nextKey = _keyFor(next);
    if (nextKey != _currentKey && mounted) {
      setState(() {
        _current = next;
        _currentKey = nextKey;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final line = _current.line;
    if (line == null || line.content.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    final effectivePosition = _current.effectivePosition;

    return RepaintBoundary(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        child: SizedBox(
          key: ValueKey<String>('${line.startTimeMs}_${line.content.trim()}'),
          width: double.infinity,
          child: Align(
            alignment: line.isRightSpeaker
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: WordFillLyricsLine(
              line: line,
              positionMs: effectivePosition,
              isActive: effectivePosition >= line.startTimeMs,
              maxLines: 2,
              overflow: TextOverflow.clip,
              textAlign: line.isRightSpeaker ? TextAlign.right : TextAlign.left,
              textStyle: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
              activeColor: Colors.white,
              inactiveColor: Colors.white.withValues(alpha: 0.45),
              enableTicker: true,
              pauseWhenUnfocused: widget.pauseLyricsWhenUnfocused,
            ),
          ),
        ),
      ),
    );
  }
}

class _OriginalMobileProgressScrubber extends StatefulWidget {
  final global_audio_player.WispAudioHandler player;
  final PlaybackCoordinator coordinator;
  final bool useHandoffState;
  final Duration duration;
  final Color primaryColor;
  final Widget qualityChild;
  final bool freezeProgress;
  final BackgroundWidgetBehavior behavior;
  final bool throttleFocused;
  final int fps;
  final bool Function(
    global_audio_player.WispAudioHandler player,
    bool useHandoffState,
    Duration displayPos,
  ) isUiLoading;
  final String Function(Duration) formatDuration;

  const _OriginalMobileProgressScrubber({
    required this.player,
    required this.coordinator,
    required this.useHandoffState,
    required this.duration,
    required this.primaryColor,
    required this.qualityChild,
    required this.freezeProgress,
    required this.behavior,
    required this.throttleFocused,
    required this.fps,
    required this.isUiLoading,
    required this.formatDuration,
  });

  @override
  State<_OriginalMobileProgressScrubber> createState() =>
      _OriginalMobileProgressScrubberState();
}

class _OriginalMobileProgressScrubberState
    extends State<_OriginalMobileProgressScrubber> {
  double? _dragProgress;

  Widget _buildDurationRow(Duration elapsed, Duration duration) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          widget.formatDuration(elapsed),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.72),
            fontSize: 12,
          ),
        ),
        widget.qualityChild,
        Text(
          widget.formatDuration(duration),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.72),
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  Widget _buildContent(Duration displayPos) {
    final duration = widget.duration;
    final isLoading = widget.isUiLoading(
      widget.player,
      widget.useHandoffState,
      displayPos,
    );
    final bufferedPosition = widget.coordinator.effectiveBufferedPosition;
    final clampedPosition = displayPos > duration ? duration : displayPos;
    final progress = duration.inMilliseconds > 0
        ? (displayPos.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final bufferedProgress = duration.inMilliseconds > 0
        ? (bufferedPosition.inMilliseconds / duration.inMilliseconds).clamp(
            0.0,
            1.0,
          )
        : 0.0;

    if (isLoading) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: RepaintBoundary(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: SizedBox(
                  height: 4,
                  child: LinearProgressIndicator(
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      widget.primaryColor,
                    ),
                  ),
                ),
              ),
            ),
          ),
          _buildDurationRow(clampedPosition, duration),
        ],
      );
    }

    final displayedProgress = (_dragProgress ?? progress).clamp(0.0, 1.0);
    final displayedElapsed = _dragProgress != null
        ? Duration(
            milliseconds: (displayedProgress * duration.inMilliseconds).toInt(),
          )
        : clampedPosition;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: GenericSlider(
            padding: EdgeInsets.zero,
            value: displayedProgress,
            secondaryTrackValue: bufferedProgress,
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            activeTrackColor: widget.primaryColor,
            secondaryActiveTrackColor: Colors.white.withValues(alpha: 0.32),
            inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
            thumbColor: Colors.white,
            overlayColor: widget.primaryColor.withValues(alpha: 0.2),
            onChanged: (value) {
              setState(() => _dragProgress = value);
            },
            onChangeEnd: (value) {
              setState(() => _dragProgress = null);
              final newPosition = Duration(
                milliseconds: (value * duration.inMilliseconds).toInt(),
              );
              widget.coordinator.seek(newPosition);
            },
          ),
        ),
        _buildDurationRow(displayedElapsed, duration),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.coordinator.effectivePositionListenable,
      builder: (context, position, _) {
        if ((widget.freezeProgress || widget.throttleFocused) &&
            _dragProgress == null) {
          return FocusFreezeBuilder<Duration>(
            value: position,
            freezeWhenUnfocused: widget.freezeProgress,
            throttledFps: widget.behavior == BackgroundWidgetBehavior.throttle
                ? widget.fps
                : null,
            throttleWhenFocused: widget.throttleFocused,
            focusedThrottledFps: widget.throttleFocused ? widget.fps : null,
            builder: (context, frozenPos) => _buildContent(frozenPos),
          );
        }
        return _buildContent(position);
      },
    );
  }
}
