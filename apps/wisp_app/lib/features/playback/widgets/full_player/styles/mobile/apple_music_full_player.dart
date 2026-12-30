// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;
import 'package:wisp/features/playback/widgets/player_bar/components/audio_quality_badge.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/playback_speed_popup.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/features/connect/widgets/connect_menu.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/shared/widgets/display/marquee_text.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart'
    as global_audio_player;
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/views/queue_view.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp/shared/widgets/playback/track_cache_indicator.dart';
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/shared/widgets/lyrics/word_fill_lyrics_line.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/focus_freeze_builder.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import '../../components/canvas_video.dart';
import '../../components/clickable_artist_names.dart';
import '../../components/full_player_lyrics_view.dart';
import '../../components/player_hero.dart';
import '../../components/rotating_blurred_cover_background.dart';
import '../../components/inline_delay_editor.dart';
import 'package:wisp/features/playback/widgets/lyrics_share/lyrics_share_dialog.dart';

part '../desktop/apple_music_full_player.dart';

class AppleMusicFullScreenPlayer extends StatelessWidget {
  final ScrollController? scrollController;
  final bool desktop;
  static final ValueNotifier<_ApplePlayerViewMode> _modeNotifier =
      ValueNotifier<_ApplePlayerViewMode>(_ApplePlayerViewMode.nowPlaying);
  static final Map<String, Future<String?>> _canvasUrlFutureCache =
      <String, Future<String?>>{};
  static final Expando<List<LyricsLine>> _nonEmptyLinesCache =
      Expando<List<LyricsLine>>('_appleNonEmptyLines');

  static List<LyricsLine> _cachedNonEmptyLines(LyricsResult lyrics) {
    var cached = _nonEmptyLinesCache[lyrics];
    if (cached == null) {
      cached = nonEmptyLyricsLines(lyrics.lines);
      _nonEmptyLinesCache[lyrics] = cached;
    }
    return cached;
  }

  const AppleMusicFullScreenPlayer({
    this.scrollController,
    this.desktop = false,
    super.key,
  });

  bool get _isDesktop => desktop || isDesktopPlatform;

  void _setMode(_ApplePlayerViewMode mode) {
    _modeNotifier.value = mode;
  }

  Future<void> _openHandoffSheet(BuildContext context) async {
    final connect = context.read<ConnectSessionProvider>();
    connect.startDiscovery();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final mediaQuery = MediaQuery.of(sheetContext);
        final maxHeight = mediaQuery.size.height * 0.75;
        return SafeArea(
          top: false,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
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

  Widget _buildCoverImageBox(
    BuildContext context,
    String imageUrl,
    double size, {
    bool isNarration = false,
  }) {
    if (isNarration) {
      final Widget djAvatar = Selector<global_audio_player.WispAudioHandler, bool>(
        selector: (_, p) => p.isPlaying,
        builder: (_, isPlaying, _) => DJArtworkAvatar(
          size: size.isFinite ? size : null,
          isSpeaking: isPlaying,
        ),
      );
      if (!size.isFinite) {
        return SizedBox.expand(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: djAvatar,
          ),
        );
      }
      return SizedBox(width: size, height: size, child: djAvatar);
    }

    final Widget imageContent = ArtworkThumbnail(
      source: ArtworkSource.fromUrl(imageUrl),
      size: (size.isFinite && size <= 88)
          ? ArtworkSize.small
          : ArtworkSize.full,
      width: double.infinity,
      height: double.infinity,
      borderRadius: BorderRadius.circular(8),
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      useOldImageOnUrlChange: true,
      placeholder: Container(
        color: Colors.grey[900],
        child: const Center(
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
      errorWidget: Container(
        color: Colors.grey[900],
        child: const Icon(
          Icons.music_note,
          size: 40,
          color: Colors.grey,
        ),
      ),
    );

    if (!size.isFinite) {
      return SizedBox.expand(child: imageContent);
    }

    return SizedBox(
      width: size,
      height: size,
      child: imageContent,
    );
  }

  Widget _buildAnimatedCoverSection(
    BuildContext context,
    _ApplePlayerViewMode mode,
    GenericSong? currentTrack,
    String imageUrl,
    bool hideNowPlayingCover, {
    double? maxCoverSize,
    LyricsCartridge? lyricsCartridge,
  }) {
    final isNowPlaying = mode == _ApplePlayerViewMode.nowPlaying;
    final onCoverTap = isNowPlaying
        ? null
        : () => _setMode(_ApplePlayerViewMode.nowPlaying);
    final double expandedSize = math.min(
      MediaQuery.sizeOf(context).width - 48,
      maxCoverSize ?? 360.0,
    );
    final shouldHideCover = isNowPlaying && hideNowPlayingCover;
    final compactSize = 64.0;
    final List<GenericSimpleArtist> compactArtists = currentTrack is GenericSong
        ? currentTrack.artists
        : const <GenericSimpleArtist>[];
    final GenericSimpleAlbum? compactAlbum =
        currentTrack is GenericSong ? currentTrack.album : null;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeInOutCubic,
      height: isNowPlaying ? expandedSize : compactSize,
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 340),
            curve: Curves.easeInOutCubic,
            alignment: isNowPlaying ? Alignment.center : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 340),
              curve: Curves.easeInOutCubic,
              width: isNowPlaying ? expandedSize : compactSize,
              height: isNowPlaying ? expandedSize : compactSize,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  final scale = Tween<double>(
                    begin: 0.98,
                    end: 1.0,
                  ).animate(animation);
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: scale, child: child),
                  );
                },
                child: shouldHideCover
                    ? const SizedBox.expand(key: ValueKey('apple-cover-hidden'))
                    : GestureDetector(
                        key: const ValueKey('apple-cover-visible'),
                        behavior: HitTestBehavior.opaque,
                        onTap: onCoverTap,
                        child: PlayerArtworkHero(
                          enabled: !_isDesktop,
                          borderRadius: BorderRadius.circular(8),
                          child: _buildCoverImageBox(
                            context,
                            imageUrl,
                            double.infinity,
                            isNarration: currentTrack?.isNarration ?? false,
                          ),
                        ),
                      ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              ignoring: isNowPlaying,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeInOut,
                opacity: isNowPlaying ? 0 : 1,
                child: Padding(
                  padding: const EdgeInsets.only(left: 78),
                  child: Align(
                    alignment: Alignment.centerLeft,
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
                                      onTap: compactAlbum != null &&
                                              compactAlbum.id.isNotEmpty
                                          ? () => unawaited(
                                              _openAlbumFromPlayer(
                                                context,
                                                compactAlbum,
                                              ),
                                            )
                                          : null,
                                      child: Text(
                                        currentTrack?.title ??
                                            context.l10n.playerNoTrackPlaying,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 22,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (currentTrack is GenericSong)
                                    TrackBadges(
                                      track: currentTrack,
                                      leadingSpacing: 6,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              ClickableArtistNames(
                                artists: compactArtists,
                                enabled: !(currentTrack?.isNarration ?? false),
                                emptyText: context.l10n.playerNoArtist,
                                style: TextStyle(
                                  color: Colors.grey[300],
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!_isDesktop &&
                            mode == _ApplePlayerViewMode.lyrics &&
                            currentTrack != null &&
                            !currentTrack.isNarration &&
                            lyricsCartridge != null) ...[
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
                        ] else
                          const SizedBox(width: 8),
                        LikeButton(
                          track: currentTrack,
                          iconSize: 22,
                          padding: const EdgeInsets.all(2),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          likedIcon: CupertinoIcons.heart_fill,
                          notLikedIcon: CupertinoIcons.heart,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openAlbumFromPlayer(
    BuildContext context,
    GenericSimpleAlbum album,
  ) async {
    await AppNavigation.instance.closeFullPlayer();
    if (!context.mounted) return;
    AppNavigation.instance.openSharedList(
      context,
      id: album.id,
      type: SharedListType.album,
      initialTitle: album.title,
      source: album.source,
    );
  }

  Widget _buildLyricsModeContent(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    LyricsCartridge lyricsCartridge,
  ) {
    return FullPlayerLyricsSection(
      player: player,
      lyricsCartridge: lyricsCartridge,
    );
  }

  Widget _buildQueueModeContent(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    bool isMobile,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isMobile) ...[
          const SizedBox(height: 14),
          _buildMobileNowPlayingActionButtons(
            context,
            player,
            Theme.of(context).colorScheme.primary,
          ),
        ],
        const SizedBox(height: 14),
        Selector<global_audio_player.WispAudioHandler, (String, bool)>(
          selector: (context, p) => (
            p.playbackContext?.name ?? '',
            p.queueTracks.isNotEmpty,
          ),
          builder: (context, data, _) {
            final (contextName, hasQueue) = data;
            final continuePlayingSource = contextName.isNotEmpty
                ? contextName
                : context.l10n.playerQueue;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.playerContinuePlayingFrom,
                        style: TextStyle(
                          color: Colors.grey[300],
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        continuePlayingSource,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                GenericButton.text(
                  style: AppStyle.AppleMusic,
                  onPressed: !hasQueue
                      ? null
                      : () {
                          context.read<PlaybackCoordinator>().clearQueue();
                        },
                  child: Text(
                    context.l10n.commonClear,
                    style: TextStyle(color: Colors.grey[400], fontSize: 15),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        const Expanded(
          child: QueueView(
            contentOnly: true,
            hideHeader: true,
            includeCurrentTrack: false,
            showDragHandle: true,
            showRemoveButton: false,
            itemHeight: 56.0,
            artworkSize: ArtworkSize.large,
            backgroundColor: Colors.transparent,
            listPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  Widget _buildModeContent(
    BuildContext context,
    _ApplePlayerViewMode mode,
    global_audio_player.WispAudioHandler player,
    LyricsCartridge lyricsCartridge,
    bool isMobile,
  ) {
    Widget child;
    switch (mode) {
      case _ApplePlayerViewMode.lyrics:
        child = Builder(
          builder: (lyricsContext) => _buildLyricsModeContent(
            lyricsContext,
            player,
            lyricsCartridge,
          ),
        );
        break;
      case _ApplePlayerViewMode.queue:
        child = _buildQueueModeContent(context, player, isMobile);
        break;
      case _ApplePlayerViewMode.nowPlaying:
        child = const SizedBox.shrink();
        break;
    }

    return SizedBox.expand(child: child);
  }

  void _pruneFutureCache<T>(Map<String, Future<T>> cache, {int maxSize = 48}) {
    while (cache.length > maxSize) {
      cache.remove(cache.keys.first);
    }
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
    final trackId = currentTrack.id;
    final cached = _canvasUrlFutureCache[trackId];
    if (cached != null) {
      return cached;
    }
    _pruneFutureCache<String?>(_canvasUrlFutureCache);
    final future = metadataManager.getCanvasUrl(
      trackId,
      source: currentTrack.source,
    );
    _canvasUrlFutureCache[trackId] = future;
    future.then(
      (_) {},
      onError: (_) {
        if (identical(_canvasUrlFutureCache[trackId], future)) {
          _canvasUrlFutureCache.remove(trackId);
        }
      },
    );
    return future;
  }

  Widget _buildHeader(BuildContext context) {
    if (_isDesktop) {
      return Align(
        alignment: Alignment.centerRight,
        child: GenericIconButton(
          style: AppStyle.AppleMusic,
          tooltip: context.l10n.playerExitFullscreen,
          icon: const Icon(Icons.fullscreen_exit, size: 18),
          color: Colors.white,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(
            minWidth: 32,
            minHeight: 32,
          ),
          splashRadius: 16,
          onPressed: () {
            unawaited(AppNavigation.instance.closeFullPlayer());
          },
        ),
      );
    }

    return Selector2<
      global_audio_player.WispAudioHandler,
      ConnectSessionProvider,
      (String, String)
    >(
      selector: (context, player, connect) {
        final contextType = player.playbackContext?.type;
        final contextName = player.playbackContext?.name;

        String firstLine = context.l10n.playerPlayingFrom.toLowerCase();
        String secondLine = '';

        if (contextType != null &&
            contextName != null &&
            contextName.isNotEmpty) {
          if (contextType == PlaybackContextType.artist) {
            secondLine = 'Top 10 - $contextName';
          } else {
            secondLine = contextName;
          }
        }

        if (connect.phase == ConnectPhase.pairing) {
          firstLine = 'Handoff | Pairing';
          if (connect.pendingPairRequest != null) {
            secondLine = context.l10n.playerIncomingPairing;
          } else {
            secondLine = context.l10n.playerWaitingForDevice;
          }
        } else if (connect.isLinked) {
          final peerName =
              connect.linkedPeerName ??
              (() {
                final peerId = connect.linkedDeviceId;
                if (peerId == null) return null;
                for (final device in connect.discoveredDevices) {
                  if (device.id == peerId) {
                    return device.name;
                  }
                }
                return null;
              })();

          if (connect.isHost) {
            firstLine = 'Handoff | Listening on';
            secondLine = peerName ?? context.l10n.playerLinkedDevice;
          } else if (connect.isTarget) {
            firstLine = 'Handoff | Controlling from';
            secondLine = peerName ?? context.l10n.playerHostDevice;
          }
        }

        return (firstLine, secondLine);
      },
      builder: (context, header, child) {
        final firstLine = header.$1;
        final secondLine = header.$2;

        final mobileInfo = secondLine.isNotEmpty
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    firstLine,
                    style: TextStyle(
                      color: Colors.grey[400],
                      fontSize: 11,
                      fontWeight: FontWeight.w300,
                      height: 1.3,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          secondLine,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w400,
                            height: 1.3,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              )
            : const SizedBox.shrink();

        return Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 88),
              child: mobileInfo,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 40,
                  child: GenericIconButton(
                    style: AppStyle.AppleMusic,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 32),
                    color: Colors.white,
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const PlaybackSpeedButton(
                      popupOrientation: Axis.vertical,
                      darkSurface: true,
                      color: Colors.white,
                      height: 32,
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      fontSize: 12,
                    ),
                    SizedBox(
                      width: 40,
                      child: GenericIconButton(
                        style: AppStyle.AppleMusic,
                        icon: const Icon(Icons.more_vert, size: 24),
                        color: Colors.white,
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          final player = context
                              .read<global_audio_player.WispAudioHandler>();
                          final currentTrack = player.currentTrack;
                          if (currentTrack == null) return;
                          unawaited(
                            EntityContextMenus.showTrackMenuWithCanvasToggle(
                              context,
                              track: currentTrack,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
      },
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

    if (lyrics == null || lyrics.lines.isEmpty) {
      return const SizedBox.shrink();
    }

    final lines = _cachedNonEmptyLines(lyrics);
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

    return _AppleSingleLineLyricsGate(
      positionListenable:
          context.read<PlaybackCoordinator>().effectivePositionListenable,
      lyrics: lyrics,
      lines: lines,
      delayMs: delayMs,
      pauseLyricsWhenUnfocused: pauseLyricsWhenUnfocused,
      resolveSingleLine: _resolveSingleLineState,
    );
  }

  Widget _buildTrackInfo(
    BuildContext context,
    GenericSong? currentTrack,
    Color likeColor,
    bool isDesktop, {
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
        if (!isDesktop && showMiniCover) ...[
          PlayerArtworkHero(
            enabled: true,
            borderRadius: BorderRadius.circular(8),
            child: _buildCoverImageBox(
              context,
              imageUrl,
              48,
              isNarration: currentTrack?.isNarration ?? false,
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    fit: FlexFit.loose,
                    child: GestureDetector(
                      onTap: hasAlbum
                          ? () => unawaited(
                              _openAlbumFromPlayer(context, album),
                            )
                          : null,
                      child: MarqueeText(
                        text: title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (currentTrack != null)
                    TrackBadges(track: currentTrack, leadingSpacing: 6),
                ],
              ),
              const SizedBox(height: 2),
              SizedBox(
                width: double.infinity,
                child: ClickableArtistNames(
                  artists: artists,
                  album: album,
                  enabled: !(currentTrack?.isNarration ?? false),
                  emptyText: context.l10n.playerNoArtist,
                  style: TextStyle(color: Colors.grey[300], fontSize: 16),
                ),
              ),
            ],
          ),
        ),
        LikeButton(
          track: currentTrack,
          iconSize: 22,
          padding: const EdgeInsets.all(2),
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          likedIcon: CupertinoIcons.heart_fill,
          notLikedIcon: CupertinoIcons.heart,
          color: likeColor,
        ),
        if (isDesktop) ...[
          const SizedBox(width: 4),
          Builder(
            builder: (buttonContext) => _buildDesktopCupertinoButton(
              tooltip: context.l10n.playerMoreOptions,
              minimumSize: 32,
              onPressed: currentTrack == null
                  ? null
                  : () => _openDesktopTrackMenu(buttonContext, currentTrack),
              child: const Icon(CupertinoIcons.ellipsis, size: 22),
            ),
          ),
        ],
      ],
    );
  }

  ({LyricsLine? line, bool showWaiting, int effectivePosition}) _resolveSingleLineState(
    LyricsResult lyrics,
    List<LyricsLine> lines,
    int effectivePosition,
  ) {
    if (lines.isEmpty) {
      return (
        line: null,
        showWaiting: false,
        effectivePosition: effectivePosition,
      );
    }
    if (lyrics.syncMode == LyricsSyncMode.unsynced) {
      return (
        line: lines.first,
        showWaiting: false,
        effectivePosition: effectivePosition,
      );
    }
    final timing = resolveSyncedLyricsTiming(lines, effectivePosition);
    LyricsLine? line;
    if (timing.activeIndex >= 0 && timing.activeIndex < lines.length) {
      line = lines[timing.activeIndex];
    } else if (timing.nextIndex != null && timing.nextIndex! < lines.length) {
      // Lead-in: show next line ahead of time (up to 1800ms) so user can read before singing starts
      final nextLine = lines[timing.nextIndex!];
      final timeToNext = nextLine.startTimeMs - effectivePosition;
      if (timeToNext <= 1800) {
        line = nextLine;
      }
    }
    if (line == null &&
        timing.previousIndex != null &&
        timing.previousIndex! < lines.length) {
      // Hold previous line briefly (up to 800ms) so it doesn't vanish jarringly
      final prevLine = lines[timing.previousIndex!];
      final prevEnd = prevLine.endTimeMs ?? (prevLine.startTimeMs + 3000);
      if (effectivePosition - prevEnd < 800) {
        line = prevLine;
      }
    }
    final showWaiting =
        timing.activeIndex < 0 && timing.nextIndex != null && line == null;
    return (
      line: line,
      showWaiting: showWaiting,
      effectivePosition: effectivePosition,
    );
  }

  Widget _buildPlayerControls(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    Color btnColor,
    _ApplePlayerViewMode mode,
  ) {
    if (_isDesktop) {
      return _buildDesktopPlayerControls(context, player, btnColor, mode);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildProgressBar(context, player),
        const SizedBox(height: 12),
        _buildPlaybackControls(context, player, btnColor),
        const SizedBox(height: 8),
        _buildSecondaryControls(context, btnColor, mode),
      ],
    );
  }

  Widget _buildDesktopPlayerControls(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    Color btnColor,
    _ApplePlayerViewMode mode,
  ) {
    return _buildDesktopPlayerControlsContent(
      context,
      player,
      btnColor,
      mode,
    );
  }

  Widget _buildDesktopPlayerControlsContent(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    Color btnColor,
    _ApplePlayerViewMode mode,
  ) {
    return Column(
      children: [
        _buildProgressBar(context, player),
        const SizedBox(height: 8),
        Row(
          children: [
            _buildModeActionButton(
              tooltip: context.l10n.playerQueue,
              icon: CupertinoIcons.list_bullet,
              selected: mode == _ApplePlayerViewMode.queue,
              onTap: () => _setMode(
                mode == _ApplePlayerViewMode.queue
                    ? _ApplePlayerViewMode.nowPlaying
                    : _ApplePlayerViewMode.queue,
              ),
              activeColor: btnColor,
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  spacing: 24,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Selector<
                      global_audio_player.WispAudioHandler,
                      ({bool isDJMode, bool shuffleEnabled})
                    >(
                      selector: (context, p) => (
                        isDJMode: p.isDJMode,
                        shuffleEnabled: p.shuffleEnabled,
                      ),
                      builder: (context, state, _) => _buildModeActionButton(
                        tooltip: state.isDJMode
                            ? context.l10n.artistUnavailableInDj
                            : context.l10n.listShuffle,
                        icon: CupertinoIcons.shuffle,
                        selected: !state.isDJMode && state.shuffleEnabled,
                        onTap: state.isDJMode
                            ? null
                            : () => context
                                  .read<PlaybackCoordinator>()
                                  .toggleShuffle(),
                        activeColor: btnColor,
                      ),
                    ),
                    _buildDesktopTransportControls(context, player),
                    Selector<
                      global_audio_player.WispAudioHandler,
                      ({
                        bool isDJMode,
                        global_audio_player.RepeatMode repeatMode,
                      })
                    >(
                      selector: (context, p) => (
                        isDJMode: p.isDJMode,
                        repeatMode: p.repeatMode,
                      ),
                      builder: (context, state, _) => _buildModeActionButton(
                        tooltip: state.isDJMode
                            ? context.l10n.artistUnavailableInDj
                            : context.l10n.listRepeat,
                        icon: state.repeatMode ==
                                global_audio_player.RepeatMode.one
                            ? CupertinoIcons.repeat_1
                            : CupertinoIcons.repeat,
                        selected:
                            !state.isDJMode &&
                            state.repeatMode !=
                                global_audio_player.RepeatMode.off,
                        onTap: state.isDJMode
                            ? null
                            : () => context
                                  .read<PlaybackCoordinator>()
                                  .toggleRepeat(),
                        activeColor: btnColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Selector<global_audio_player.WispAudioHandler, bool>(
              selector: (context, p) => p.currentTrack?.isNarration ?? false,
              builder: (context, isNarration, _) => _buildModeActionButton(
                tooltip: isNarration ? context.l10n.playerUnavailableDuringDjSpeech : context.l10n.playerLyrics,
                icon: CupertinoIcons.quote_bubble,
                selected: !isNarration && mode == _ApplePlayerViewMode.lyrics,
                onTap: isNarration
                    ? null
                    : () => _setMode(
                        mode == _ApplePlayerViewMode.lyrics
                            ? _ApplePlayerViewMode.nowPlaying
                            : _ApplePlayerViewMode.lyrics,
                      ),
                activeColor: btnColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Selector<global_audio_player.WispAudioHandler, double>(
          selector: (context, p) => p.userVolume,
          builder: (context, volume, _) => Row(
            children: [
              _buildDesktopCupertinoButton(
                tooltip: volume <= 0.001 ? context.l10n.playerUnmute : context.l10n.playerMute,
                minimumSize: 28,
                onPressed: () => unawaited(
                  context.read<global_audio_player.WispAudioHandler>().toggleMute(),
                ),
                child: Icon(
                  volume <= 0.001 ? Icons.volume_off : Icons.volume_up,
                  size: 18,
                  color: Colors.grey[300],
                ),
              ),
              Expanded(
                child: GenericSlider(
                  value: volume.clamp(0.0, 1.0).toDouble(),
                  trackHeight: 4,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 3,
                  ),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 2),
                  activeTrackColor: Colors.grey[300],
                  inactiveTrackColor: Colors.grey[400],
                  thumbColor: Colors.white,
                  overlayColor: btnColor.withValues(alpha: 0.2),
                  onChanged: (value) => unawaited(
                    context
                        .read<global_audio_player.WispAudioHandler>()
                        .setVolume(value),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const PlaybackSpeedButton(
                popupOrientation: Axis.horizontal,
                darkSurface: true,
                color: Colors.white70,
                height: 28,
                padding: EdgeInsets.symmetric(horizontal: 6),
                fontSize: 11.5,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopTransportControls(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
  ) {
    final useHandoffState = context.select<PlaybackCoordinator, bool>(
      (coordinator) => coordinator.useLinkedPlaybackState,
    );
    final isPlaying = context.select<PlaybackCoordinator, bool>(
      (coordinator) => coordinator.effectiveIsPlaying,
    );

    const mainIconSize = 44.0;

    return Selector<
      global_audio_player.WispAudioHandler,
      ({
        bool hasQueue,
        bool isLoading,
        bool isBuffering,
        bool hasTrack,
        bool isPlaying,
        Duration duration,
      })
    >(
      selector: (context, p) => (
        hasQueue: p.queueTracks.isNotEmpty,
        isLoading: p.isLoading,
        isBuffering: p.isBuffering,
        hasTrack: p.currentTrack != null,
        isPlaying: p.isPlaying,
        duration: p.duration,
      ),
      builder: (context, state, _) {
        final livePlayer = context.read<global_audio_player.WispAudioHandler>();
        final isLoading = _isUiLoading(livePlayer, useHandoffState);

        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            _buildDesktopCupertinoButton(
              tooltip: context.l10n.playerPrevious,
              minimumSize: 44,
              onPressed: !state.hasQueue
                  ? null
                  : () {
                      context.read<PlaybackCoordinator>().skipPrevious();
                    },
              child: const Icon(
                CupertinoIcons.backward_fill,
                size: mainIconSize,
                color: Colors.white,
              ),
            ),
            _buildDesktopCupertinoButton(
              tooltip: isPlaying ? context.l10n.episodePause : context.l10n.episodePlay,
              minimumSize: 44,
              onPressed: isLoading
                  ? null
                  : () {
                      if (isPlaying) {
                        context.read<PlaybackCoordinator>().pause();
                      } else {
                        final audio = context
                            .read<global_audio_player.WispAudioHandler>();
                        if (!useHandoffState &&
                            (audio.isLoading ||
                                audio.isBuffering ||
                                audio.isTrackTransitioning)) {
                          return;
                        }
                        context.read<PlaybackCoordinator>().play();
                      }
                    },
              child: isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      isPlaying
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill,
                      size: mainIconSize,
                      color: Colors.white,
                    ),
            ),
            _buildDesktopCupertinoButton(
              tooltip: context.l10n.playerNext,
              minimumSize: 44,
              onPressed: !state.hasQueue
                  ? null
                  : () {
                      context.read<PlaybackCoordinator>().skipNext();
                    },
              child: const Icon(
                CupertinoIcons.forward_fill,
                size: mainIconSize,
                color: Colors.white,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDesktopCupertinoButton({
    required String tooltip,
    required Widget child,
    required VoidCallback? onPressed,
    double minimumSize = 36,
  }) {
    return GenericIconButton(
      style: AppStyle.AppleMusic,
      tooltip: tooltip,
      icon: child,
      padding: EdgeInsets.zero,
      minimumSize: Size.square(minimumSize),
      onPressed: onPressed,
    );
  }

  void _openDesktopTrackMenu(BuildContext buttonContext, GenericSong track) {
    final overlay = Overlay.of(buttonContext).context.findRenderObject();
    final button = buttonContext.findRenderObject();
    if (overlay is! RenderBox || button is! RenderBox) {
      unawaited(
        EntityContextMenus.showTrackMenuWithCanvasToggle(
          buttonContext,
          track: track,
        ),
      );
      return;
    }

    final anchorRect = Rect.fromPoints(
      button.localToGlobal(Offset.zero, ancestor: overlay),
      button.localToGlobal(
        button.size.bottomRight(Offset.zero),
        ancestor: overlay,
      ),
    );
    unawaited(
      EntityContextMenus.showTrackMenuWithCanvasToggle(
        buttonContext,
        track: track,
        anchorRect: anchorRect,
      ),
    );
  }

  Widget _buildModeActionButton({
    required String tooltip,
    required IconData icon,
    required bool selected,
    required VoidCallback? onTap,
    required Color activeColor,
  }) {
    final secondaryIconSize = 20.0;

    return _buildDesktopCupertinoButton(
      tooltip: tooltip,
      onPressed: onTap,
      child: Icon(
        icon,
        size: secondaryIconSize,
        color: onTap == null
            ? Colors.grey[600]
            : (selected ? activeColor : Colors.grey[300]),
      ),
    );
  }

  Widget _buildMobileNowPlayingActionButtons(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    Color btnColor,
  ) {
    return Selector<
      global_audio_player.WispAudioHandler,
      ({
        bool isDJMode,
        bool isNarration,
        bool shuffleEnabled,
        global_audio_player.RepeatMode repeatMode,
      })
    >(
      selector: (context, p) => (
        isDJMode: p.isDJMode,
        isNarration: p.isCurrentTrackNarration,
        shuffleEnabled: p.shuffleEnabled,
        repeatMode: p.repeatMode,
      ),
      builder: (context, state, _) {
        final repeatMode = state.repeatMode;

        return Row(
          children: [
            Expanded(
              child: _buildMobileNowPlayingActionButton(
                icon: CupertinoIcons.shuffle,
                selected: !state.isDJMode && state.shuffleEnabled,
                activeColor: btnColor,
                onTap: state.isDJMode
                    ? null
                    : () => _deferAsyncAction(
                        () =>
                            context.read<PlaybackCoordinator>().toggleShuffle(),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMobileNowPlayingActionButton(
                icon: repeatMode == global_audio_player.RepeatMode.one
                    ? CupertinoIcons.repeat_1
                    : CupertinoIcons.repeat,
                selected:
                    !state.isDJMode &&
                    repeatMode != global_audio_player.RepeatMode.off,
                activeColor: btnColor,
                onTap: state.isDJMode
                    ? null
                    : () => _deferAsyncAction(
                        () =>
                            context.read<PlaybackCoordinator>().toggleRepeat(),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _deferAsyncAction(Future<void> Function() action) {
    unawaited(Future<void>.delayed(Duration.zero, action));
  }

  Widget _buildMobileNowPlayingActionButton({
    required IconData icon,
    required bool selected,
    required Color activeColor,
    required VoidCallback? onTap,
  }) {
    final isEnabled = onTap != null;
    final color = !isEnabled
        ? Colors.grey[600]!
        : (selected ? Colors.white : Colors.grey[200]!);
    final background = !isEnabled
        ? Colors.white.withValues(alpha: 0.05)
        : (selected
              ? activeColor.withValues(alpha: 0.34)
              : Colors.white.withValues(alpha: 0.13));

    return SizedBox(
      height: 48,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: Colors.white.withValues(alpha: selected ? 0.26 : 0.14),
            width: 1,
          ),
        ),
        child: GenericIconButton(
          style: AppStyle.AppleMusic,
          onPressed: onTap,
          iconSize: 22,
          splashRadius: 18,
          color: color,
          icon: Icon(icon),
        ),
      ),
    );
  }

  Widget _buildSecondaryControls(
    BuildContext context,
    Color btnColor,
    _ApplePlayerViewMode mode,
  ) {
    return SizedBox(
      height: 56,
      child: Selector<ConnectSessionProvider, bool>(
        selector: (context, connect) => connect.isLinked,
        builder: (context, isLinked, child) {
          final handoffColor = isLinked ? btnColor : Colors.grey[200];

          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Selector<global_audio_player.WispAudioHandler, bool>(
                selector: (context, p) => p.currentTrack?.isNarration ?? false,
                builder: (context, isNarration, _) => GenericIconButton(
                  style: AppStyle.AppleMusic,
                  tooltip: isNarration ? context.l10n.playerUnavailableDuringDjSpeech : null,
                  icon: const Icon(CupertinoIcons.quote_bubble),
                  iconSize: 24,
                  color: isNarration
                      ? Colors.grey[200]!.withValues(alpha: 0.35)
                      : (mode == _ApplePlayerViewMode.lyrics
                            ? btnColor
                            : Colors.grey[200]),
                  onPressed: isNarration
                      ? null
                      : () => _setMode(
                          mode == _ApplePlayerViewMode.lyrics
                              ? _ApplePlayerViewMode.nowPlaying
                              : _ApplePlayerViewMode.lyrics,
                        ),
                ),
              ),
              GenericIconButton(
                style: AppStyle.AppleMusic,
                icon: const Icon(CupertinoIcons.antenna_radiowaves_left_right),
                iconSize: 24,
                color: handoffColor,
                onPressed: () {
                  unawaited(_openHandoffSheet(context));
                },
              ),
              GenericIconButton(
                style: AppStyle.AppleMusic,
                icon: const Icon(CupertinoIcons.list_bullet),
                iconSize: 24,
                color: mode == _ApplePlayerViewMode.queue
                    ? btnColor
                    : Colors.grey[200],
                onPressed: () => _setMode(
                  mode == _ApplePlayerViewMode.queue
                      ? _ApplePlayerViewMode.nowPlaying
                      : _ApplePlayerViewMode.queue,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildProgressBar(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
  ) {
    final coordinator = context.read<PlaybackCoordinator>();
    final useHandoffState = context.select<PlaybackCoordinator, bool>(
      (c) => c.useLinkedPlaybackState,
    );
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
    final freezeProgress = prefState.freezeProgress;
    final colorScheme = Theme.of(context).colorScheme;
    final qualityBadge = AudioQualityBadge(
      preferredColor: Colors.white,
      child: AudioQualityPill(
        foregroundColor: Colors.white,
        backgroundColor: Colors.white.withValues(alpha: 0.2),
        borderColor: Colors.white.withValues(alpha: 0.35),
        fontSize: 12,
      ),
    );

    return RepaintBoundary(
      child: Selector<
        global_audio_player.WispAudioHandler,
        ({
          Duration duration,
          bool isLoading,
          bool isBuffering,
          bool hasTrack,
          bool isPlaying,
        })
      >(
        selector: (context, p) => (
          duration: p.duration,
          isLoading: p.isLoading,
          isBuffering: p.isBuffering,
          hasTrack: p.currentTrack != null,
          isPlaying: p.isPlaying,
        ),
        child: qualityBadge,
        builder: (context, playbackState, qualityChild) {
          final duration = playbackState.duration;
          return ValueListenableBuilder<Duration>(
            valueListenable: coordinator.effectivePositionListenable,
            child: qualityChild,
            builder: (context, position, innerQualityChild) {
              Widget buildContent(Duration displayPos) {
                final isLoading = _isUiLoading(
                  player,
                  useHandoffState,
                  displayPos,
                );
                final bufferedPosition = coordinator.effectiveBufferedPosition;
                final clampedPosition = displayPos > duration
                    ? duration
                    : displayPos;
                final progress = duration.inMilliseconds > 0
                    ? (displayPos.inMilliseconds / duration.inMilliseconds)
                          .clamp(0.0, 1.0)
                    : 0.0;
                final bufferedProgress = duration.inMilliseconds > 0
                    ? (bufferedPosition.inMilliseconds /
                              duration.inMilliseconds)
                          .clamp(0.0, 1.0)
                    : 0.0;

                if (isLoading) {
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: RepaintBoundary(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: SizedBox(
                              height: 4,
                              child: LinearProgressIndicator(
                                backgroundColor: Colors.grey[400],
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.grey[300]!,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 0),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _formatDuration(clampedPosition),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              _formatDuration(duration),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }

                return _AppleMobileProgressScrubber(
                  progress: progress,
                  bufferedProgress: bufferedProgress,
                  clampedPosition: clampedPosition,
                  duration: duration,
                  primaryColor: colorScheme.primary,
                  qualityChild: innerQualityChild,
                  formatDuration: _formatDuration,
                  onSeekCommit: (newPosition) {
                    context.read<PlaybackCoordinator>().seek(newPosition);
                  },
                );
              }

              if (freezeProgress || prefState.throttleFocused) {
                return FocusFreezeBuilder<Duration>(
                  value: position,
                  freezeWhenUnfocused: freezeProgress,
                  throttledFps:
                      prefState.behavior == BackgroundWidgetBehavior.throttle
                      ? prefState.fps
                      : null,
                  throttleWhenFocused: prefState.throttleFocused,
                  focusedThrottledFps: prefState.throttleFocused
                      ? prefState.fps
                      : null,
                  builder: (context, frozenPos) => buildContent(frozenPos),
                );
              }
              return buildContent(position);
            },
          );
        },
      ),
    );
  }

  Widget _buildPlaybackControls(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    Color btnColor,
  ) {
    return Selector<
      global_audio_player.WispAudioHandler,
      ({
        bool isDJMode,
        bool isNarration,
        bool shuffleEnabled,
        global_audio_player.RepeatMode repeatMode,
        bool hasQueue,
      })
    >(
      selector: (context, p) => (
        isDJMode: p.isDJMode,
        isNarration: p.isCurrentTrackNarration,
        shuffleEnabled: p.shuffleEnabled,
        repeatMode: p.repeatMode,
        hasQueue: p.queueTracks.isNotEmpty,
      ),
      builder: (context, state, _) {
        final shuffleSelected = !state.isDJMode && state.shuffleEnabled;
        final repeatSelected =
            !state.isDJMode &&
            state.repeatMode != global_audio_player.RepeatMode.off;

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Shuffle
            GenericIconButton(
              style: AppStyle.AppleMusic,
              icon: const Icon(CupertinoIcons.shuffle),
              iconSize: 22,
              color: state.isDJMode
                  ? Colors.grey[600]
                  : (shuffleSelected ? btnColor : Colors.grey[200]),
              padding: const EdgeInsets.all(6),
              minimumSize: const Size(38, 38),
              alignment: Alignment.center,
              tooltip: state.isDJMode ? context.l10n.artistUnavailableInDj : context.l10n.listShuffle,
              onPressed: state.isDJMode
                  ? null
                  : () => _deferAsyncAction(
                      () => context.read<PlaybackCoordinator>().toggleShuffle(),
                    ),
            ),
            // Previous
            GenericIconButton(
              style: AppStyle.AppleMusic,
              icon: const Icon(CupertinoIcons.backward_fill),
              iconSize: 42,
              color: Colors.white,
              padding: const EdgeInsets.all(6),
              minimumSize: const Size(48, 48),
              alignment: Alignment.center,
              onPressed: !state.hasQueue
                  ? null
                  : () {
                      context.read<PlaybackCoordinator>().skipPrevious();
                    },
            ),
            // Play/Pause - Large circular button
            _buildPlayPauseButton(context, player),
            // Next
            GenericIconButton(
              style: AppStyle.AppleMusic,
              tooltip: state.isNarration ? context.l10n.playerSkipSpeech : null,
              icon: const Icon(CupertinoIcons.forward_fill),
              iconSize: 42,
              color: Colors.white,
              padding: const EdgeInsets.all(6),
              minimumSize: const Size(48, 48),
              alignment: Alignment.center,
              onPressed: !state.hasQueue
                  ? null
                  : () {
                      final coordinator = context.read<PlaybackCoordinator>();
                      if (state.isNarration) {
                        coordinator.skipDJSpeech();
                      } else {
                        coordinator.skipNext();
                      }
                    },
            ),
            // Repeat
            GenericIconButton(
              style: AppStyle.AppleMusic,
              icon: Icon(
                state.repeatMode == global_audio_player.RepeatMode.one
                    ? CupertinoIcons.repeat_1
                    : CupertinoIcons.repeat,
              ),
              iconSize: 22,
              color: state.isDJMode
                  ? Colors.grey[600]
                  : (repeatSelected ? btnColor : Colors.grey[200]),
              padding: const EdgeInsets.all(6),
              minimumSize: const Size(38, 38),
              alignment: Alignment.center,
              tooltip: state.isDJMode ? context.l10n.artistUnavailableInDj : context.l10n.listRepeat,
              onPressed: state.isDJMode
                  ? null
                  : () => _deferAsyncAction(
                      () => context.read<PlaybackCoordinator>().toggleRepeat(),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPlayPauseButton(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
  ) {
    final useHandoffState = context.select<PlaybackCoordinator, bool>(
      (coordinator) => coordinator.useLinkedPlaybackState,
    );
    final isPlaying = context.select<PlaybackCoordinator, bool>(
      (coordinator) => coordinator.effectiveIsPlaying,
    );
    return Selector<
      global_audio_player.WispAudioHandler,
      ({
        bool isLoading,
        bool isBuffering,
        bool hasTrack,
        bool isPlaying,
        Duration duration,
      })
    >(
      selector: (context, p) => (
        isLoading: p.isLoading,
        isBuffering: p.isBuffering,
        hasTrack: p.currentTrack != null,
        isPlaying: p.isPlaying,
        duration: p.duration,
      ),
      builder: (context, state, _) {
        final isLoading = _isUiLoading(player, useHandoffState);
        if (isLoading) {
          return const SizedBox(
            width: 76,
            height: 76,
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
            ),
          );
        }

        return Container(
          width: 76,
          height: 76,
          decoration: const BoxDecoration(shape: BoxShape.circle),
          child: GenericIconButton(
            style: AppStyle.AppleMusic,
            icon: Icon(
              isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
            ),
            iconSize: 54,
            color: Colors.white,
            minimumSize: const Size.square(76),
            alignment: Alignment.center,
            padding: EdgeInsets.zero,
            onPressed: () {
              if (isPlaying) {
                context.read<PlaybackCoordinator>().pause();
              } else {
                final audio = context
                    .read<global_audio_player.WispAudioHandler>();
                if (!useHandoffState &&
                    (audio.isLoading || audio.isBuffering)) {
                  return;
                }
                context.read<PlaybackCoordinator>().play();
              }
            },
          ),
        );
      },
    );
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
    if (useHandoffState) {
      return false;
    }

    if (player.isLoading || player.isBuffering) {
      return true;
    }

    if (player.currentTrack == null) {
      return false;
    }

    return !player.isPlaying &&
        player.duration.inMilliseconds == 0 &&
        (position ?? player.position).inMilliseconds <= 0;
  }

  Widget _buildCanvasBackground(
    BuildContext context,
    String url,
    String fallbackUrl,
    double topInset,
  ) {
    return RepaintBoundary(
      child: CanvasVideo(url: url, fallbackUrl: fallbackUrl),
    );
  }

  Widget _buildFallbackBackground(
    BuildContext context,
    String imageUrl,
    double topInset,
  ) {
    return RepaintBoundary(
      child: RotatingBlurredCoverBackground(imageUrl: imageUrl),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<global_audio_player.WispAudioHandler, GenericSong?>(
      selector: (context, p) => p.currentTrack,
      builder: (context, currentTrack, child) {
        final player = context.read<global_audio_player.WispAudioHandler>();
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
        final Future<String?>? canvasFuture = _getCanvasUrlFuture(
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

        final imageUrl = currentTrack?.thumbnailUrl ?? '';
        final btnColor = Theme.of(context).colorScheme.primary;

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

            return ValueListenableBuilder<_ApplePlayerViewMode>(
              valueListenable: _modeNotifier,
              builder: (context, mode, _) {
                final isNowPlaying =
                    mode == _ApplePlayerViewMode.nowPlaying;
                final useNowPlayingCanvas = isNowPlaying && hasCanvas;

                return Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 420),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        layoutBuilder: (currentChild, previousChildren) =>
                            Stack(
                          fit: StackFit.expand,
                          alignment: Alignment.center,
                          children: <Widget>[
                            ...previousChildren,
                            ?currentChild,
                          ],
                        ),
                        transitionBuilder: (child, animation) {
                          final moveAnimation = Tween<Offset>(
                            begin: const Offset(0, 0.06),
                            end: Offset.zero,
                          ).animate(animation);
                          return FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: moveAnimation,
                              child: child,
                            ),
                          );
                        },
                        child: KeyedSubtree(
                          key: ValueKey<bool>(useNowPlayingCanvas),
                          child: useNowPlayingCanvas
                              ? _buildCanvasBackground(
                                  context,
                                  canvasUrl,
                                  imageUrl,
                                  topInset,
                                )
                              : _buildFallbackBackground(
                                  context,
                                  imageUrl,
                                  topInset,
                                ),
                        ),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                      ),
                      child: WispSingleChildScrollView(
                        controller: scrollController,
                        physics: const ClampingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        child: SizedBox(
                          height: MediaQuery.sizeOf(context).height,
                          child: Padding(
                            padding: EdgeInsets.only(bottom: bottomInset + 16),
                            child: Column(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24.0,
                                  ).add(EdgeInsets.only(top: topInset + 8.0)),
                                  child: _buildHeader(context),
                                ),
                            const SizedBox(height: 12),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24.0,
                                ),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final availableForCover = math.max(
                                      160.0,
                                      constraints.maxHeight - 130.0,
                                    );
                                    final maxCoverSize = math
                                        .min(
                                          constraints.maxWidth,
                                          availableForCover,
                                        )
                                        .clamp(160.0, 360.0);
                                    final topSpacerHeight = isNowPlaying
                                        ? math.max(
                                            0.0,
                                            (availableForCover -
                                                    maxCoverSize) /
                                                2.0,
                                          )
                                        : 0.0;
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 340,
                                          ),
                                          curve: Curves.easeInOutCubic,
                                          height: topSpacerHeight,
                                        ),
                                        KeyedSubtree(
                                          key: const ValueKey(
                                            'apple-cover-section',
                                          ),
                                          child: _buildAnimatedCoverSection(
                                            context,
                                            mode,
                                            currentTrack,
                                            imageUrl,
                                            useNowPlayingCanvas,
                                            maxCoverSize: maxCoverSize,
                                            lyricsCartridge:
                                                context.read<LyricsCartridge>(),
                                          ),
                                        ),
                                        if (isNowPlaying) ...[
                                          const Spacer(),
                                          Selector<
                                            LyricsCartridge,
                                            (
                                              LyricsFetchState,
                                              LyricsFetchState,
                                              double,
                                            )
                                          >(
                                            selector: (_, c) =>
                                                currentTrack == null
                                                ? (
                                                    const LyricsFetchState.idle(),
                                                    const LyricsFetchState.idle(),
                                                    0.0,
                                                  )
                                                : (
                                                    c.getState(
                                                      currentTrack,
                                                      LyricsSyncMode.word,
                                                    ),
                                                    c.getState(
                                                      currentTrack,
                                                      LyricsSyncMode.line,
                                                    ),
                                                    c.getDelaySecondsCached(
                                                      currentTrack.id,
                                                    ),
                                                  ),
                                            builder: (ctx, _, _) =>
                                                _buildSingleLyricsLine(
                                                  ctx,
                                                  player,
                                                  ctx.read<LyricsCartridge>(),
                                                ),
                                          ),
                                          const Spacer(),
                                          _buildTrackInfo(
                                            context,
                                            currentTrack,
                                            btnColor,
                                            false,
                                            showMiniCover: useNowPlayingCanvas,
                                            imageUrl: imageUrl,
                                          ),
                                          const SizedBox(height: 12),
                                        ] else ...[
                                          const SizedBox(height: 12),
                                          Expanded(
                                            child: AnimatedSwitcher(
                                              duration: const Duration(
                                                milliseconds: 280,
                                              ),
                                              switchInCurve: Curves.easeOut,
                                              switchOutCurve: Curves.easeIn,
                                              child: KeyedSubtree(
                                                key:
                                                    ValueKey<
                                                      _ApplePlayerViewMode
                                                    >(mode),
                                                child: _buildModeContent(
                                                  context,
                                                  mode,
                                                  player,
                                                  context.read<LyricsCartridge>(),
                                                  true,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                        ],
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24.0,
                              ),
                              child: _buildPlayerControls(
                                context,
                                player,
                                btnColor,
                                mode,
                              ),
                            ),
                          ],
                        ),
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
      },
    );
  }
}

enum _ApplePlayerViewMode { nowPlaying, lyrics, queue }

class _AppleMobileProgressScrubber extends StatefulWidget {
  final double progress;
  final double bufferedProgress;
  final Duration clampedPosition;
  final Duration duration;
  final Color primaryColor;
  final Widget? qualityChild;
  final String Function(Duration) formatDuration;
  final ValueChanged<Duration> onSeekCommit;

  const _AppleMobileProgressScrubber({
    required this.progress,
    required this.bufferedProgress,
    required this.clampedPosition,
    required this.duration,
    required this.primaryColor,
    required this.qualityChild,
    required this.formatDuration,
    required this.onSeekCommit,
  });

  @override
  State<_AppleMobileProgressScrubber> createState() =>
      _AppleMobileProgressScrubberState();
}

class _AppleMobileProgressScrubberState
    extends State<_AppleMobileProgressScrubber> {
  double? _dragProgress;

  @override
  Widget build(BuildContext context) {
    final displayedProgress = (_dragProgress ?? widget.progress).clamp(0.0, 1.0);
    final displayedElapsed = _dragProgress != null
        ? Duration(
            milliseconds:
                (displayedProgress * widget.duration.inMilliseconds).toInt(),
          )
        : widget.clampedPosition;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: GenericSlider(
            padding: EdgeInsets.zero,
            value: displayedProgress,
            secondaryTrackValue: widget.bufferedProgress,
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(
              enabledThumbRadius: 3,
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 2),
            activeTrackColor: Colors.grey[300],
            secondaryActiveTrackColor: Colors.white.withValues(
              alpha: 0.45,
            ),
            inactiveTrackColor: Colors.grey[400],
            thumbColor: Colors.white,
            overlayColor: widget.primaryColor.withValues(alpha: 0.2),
            onChanged: (value) {
              setState(() => _dragProgress = value);
            },
            onChangeEnd: (value) {
              setState(() => _dragProgress = null);
              widget.onSeekCommit(
                Duration(
                  milliseconds: (value * widget.duration.inMilliseconds).toInt(),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                widget.formatDuration(displayedElapsed),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 11,
                ),
              ),
              ?widget.qualityChild,
              Text(
                widget.formatDuration(widget.duration),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AppleSingleLineLyricsGate extends StatefulWidget {
  final ValueListenable<Duration> positionListenable;
  final LyricsResult lyrics;
  final List<LyricsLine> lines;
  final int delayMs;
  final bool pauseLyricsWhenUnfocused;
  final ({LyricsLine? line, bool showWaiting, int effectivePosition}) Function(
    LyricsResult lyrics,
    List<LyricsLine> lines,
    int effectivePosition,
  ) resolveSingleLine;

  const _AppleSingleLineLyricsGate({
    required this.positionListenable,
    required this.lyrics,
    required this.lines,
    required this.delayMs,
    required this.pauseLyricsWhenUnfocused,
    required this.resolveSingleLine,
  });

  @override
  State<_AppleSingleLineLyricsGate> createState() =>
      _AppleSingleLineLyricsGateState();
}

class _AppleSingleLineLyricsGateState
    extends State<_AppleSingleLineLyricsGate> {
  late ({LyricsLine? line, bool showWaiting, int effectivePosition}) _current;
  String? _currentKey;

  ({LyricsLine? line, bool showWaiting, int effectivePosition}) _evaluate() {
    final rawMs = widget.positionListenable.value.inMilliseconds - widget.delayMs;
    final effectiveMs = rawMs < 0 ? 0 : rawMs;
    return widget.resolveSingleLine(widget.lyrics, widget.lines, effectiveMs);
  }

  String _keyFor(
    ({LyricsLine? line, bool showWaiting, int effectivePosition}) state,
  ) {
    final line = state.line;
    if (line != null && line.content.trim().isNotEmpty) {
      final isActive = state.effectivePosition >= line.startTimeMs;
      return '${line.startTimeMs}_${line.content.trim()}_$isActive';
    }
    return state.showWaiting ? '__waiting__' : '__empty__';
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
  void didUpdateWidget(covariant _AppleSingleLineLyricsGate oldWidget) {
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
    final showWaiting = _current.showWaiting;
    final effectivePosition = _current.effectivePosition;

    if ((line == null || line.content.trim().isEmpty) && !showWaiting) {
      return const SizedBox.shrink();
    }

    return RepaintBoundary(
      child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: const Interval(0.5, 1.0, curve: Curves.easeOut),
      switchOutCurve: const Interval(0.0, 0.5, curve: Curves.easeIn),
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.centerLeft,
          children: [...previousChildren, ?currentChild],
        );
      },
      transitionBuilder: (child, animation) {
        final isRemoving = animation.status == AnimationStatus.reverse;
        final tween = isRemoving
            ? Tween<Offset>(begin: Offset.zero, end: const Offset(0, -0.2))
            : Tween<Offset>(begin: const Offset(0, 0.2), end: Offset.zero);

        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: tween.animate(animation),
            child: child,
          ),
        );
      },
      child: line == null
          ? const SizedBox(
              key: ValueKey<String>('lyrics-waiting-placeholder'),
              width: double.infinity,
              height: 18,
            )
          : SizedBox(
              key: ValueKey<String>(
                '${line.startTimeMs}_${line.content.trim()}',
              ),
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
                  textAlign:
                      line.isRightSpeaker ? TextAlign.right : TextAlign.left,
                  textStyle: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                  activeColor: Colors.white,
                  inactiveColor: Colors.grey[400]!,
                  enableTicker: true,
                  pauseWhenUnfocused: widget.pauseLyricsWhenUnfocused,
                ),
              ),
            ),
      ),
    );
  }
}
