// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/navigation/views/list/view.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/audio_quality_badge.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/playback_speed_popup.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/features/connect/widgets/connect_menu.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/shared/widgets/connect/connect_device_indicator.dart';
import 'package:wisp/shared/widgets/display/focus_freeze_builder.dart';
import 'package:wisp/shared/widgets/display/marquee_text.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart'
    as global_audio_player;
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/connect/state/connect_session_provider.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/views/lyrics_view.dart';
import 'package:wisp/features/playback/views/queue_view.dart';
import 'package:wisp/features/playback/widgets/animated_lyrics_preview.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/playback/track_cache_indicator.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp/shared/widgets/lyrics/word_fill_lyrics_line.dart';
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import '../../components/canvas_video.dart';
import '../../components/clickable_artist_names.dart';
import '../../components/cover_gradient_container.dart';
import '../../components/mobile_artist_info_card.dart';
import '../../components/player_hero.dart';

class SpotifyMobileFullScreenPlayer extends StatefulWidget {
  final ScrollController scrollController;
  final ValueChanged<bool>? onCanvasActiveChanged;

  const SpotifyMobileFullScreenPlayer({
    required this.scrollController,
    this.onCanvasActiveChanged,
    super.key,
  });

  @override
  State<SpotifyMobileFullScreenPlayer> createState() =>
      _SpotifyMobileFullScreenPlayerState();
}

class _SpotifyMobileFullScreenPlayerState
    extends State<SpotifyMobileFullScreenPlayer> {
  final Map<String, Future<String?>> _canvasUrlFutureCache = {};
  final ValueNotifier<double> _canvasBlurNotifier = ValueNotifier<double>(0.0);
  ScrollController? _attachedScrollController;
  LyricsResult? _cachedLyricsForNonEmpty;
  List<LyricsLine> _cachedNonEmptyLines = const [];
  bool _lastReportedCanvasActive = false;

  void _syncCanvasBlur() {
    final ctrl = _attachedScrollController;
    final offset = (ctrl != null && ctrl.hasClients) ? ctrl.offset : 0.0;
    final raw = (offset * 0.2).clamp(0.0, 25.0);
    final quantized = (raw * 2.0).round() / 2.0;
    if (_canvasBlurNotifier.value != quantized) {
      _canvasBlurNotifier.value = quantized;
    }
  }

  void _attachScrollController(ScrollController ctrl) {
    if (identical(_attachedScrollController, ctrl)) return;
    _attachedScrollController?.removeListener(_syncCanvasBlur);
    _attachedScrollController = ctrl;
    ctrl.addListener(_syncCanvasBlur);
    _syncCanvasBlur();
  }

  @override
  void initState() {
    super.initState();
    _attachScrollController(widget.scrollController);
  }

  @override
  void didUpdateWidget(covariant SpotifyMobileFullScreenPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scrollController, widget.scrollController)) {
      _attachScrollController(widget.scrollController);
    }
  }

  void _reportCanvasActive(bool active) {
    if (_lastReportedCanvasActive == active) return;
    _lastReportedCanvasActive = active;
    final callback = widget.onCanvasActiveChanged;
    if (callback == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      callback(_lastReportedCanvasActive);
    });
  }

  @override
  void dispose() {
    _attachedScrollController?.removeListener(_syncCanvasBlur);
    _canvasBlurNotifier.dispose();
    if (_lastReportedCanvasActive) {
      final callback = widget.onCanvasActiveChanged;
      _lastReportedCanvasActive = false;
      if (callback != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          callback(false);
        });
      }
    }
    super.dispose();
  }

  List<LyricsLine> _nonEmptyLines(LyricsResult lyrics) {
    if (!identical(_cachedLyricsForNonEmpty, lyrics)) {
      _cachedLyricsForNonEmpty = lyrics;
      _cachedNonEmptyLines = nonEmptyLyricsLines(lyrics.lines);
    }
    return _cachedNonEmptyLines;
  }

  ScrollController get scrollController => widget.scrollController;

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
    if (trackId.isEmpty) return null;
    final cached = _canvasUrlFutureCache[trackId];
    if (cached != null) return cached;
    if (_canvasUrlFutureCache.length >= 24) {
      _canvasUrlFutureCache.remove(_canvasUrlFutureCache.keys.first);
    }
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

  // This method ensures that before navigating to other screens (e.g. albums),
  // the full player is closed first.
  void _openScreen(Function openScreenCallback) async {
    await AppNavigation.instance.closeFullPlayer();

    openScreenCallback();
  }

  Widget _buildArtistInfoSection(GenericSong? currentTrack) {
    if (currentTrack?.isNarration == true) {
      return const SizedBox.shrink();
    }
    final artist = currentTrack != null && currentTrack.artists.isNotEmpty
        ? currentTrack.artists.first
        : null;
    if (artist == null) {
      return const SizedBox.shrink();
    }
    return MobileArtistInfoCard(
      artist: artist,
      trackId: currentTrack?.id,
    );
  }

  Widget _buildHeader(BuildContext context) {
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
          if (connect.isHost) {
            firstLine = 'Handoff | Listening on';
            secondLine = _resolveHandoffPeerName(connect) ??
          context.l10n.playerLinkedDevice;
          } else if (connect.isTarget) {
            firstLine = 'Handoff | Controlling from';
            secondLine = _resolveHandoffPeerName(connect) ??
          context.l10n.playerHostDevice;
          }
        }

        return (firstLine, secondLine);
      },
      builder: (context, header, child) {
        final firstLine = header.$1;
        final secondLine = header.$2;

        return Stack(
          alignment: Alignment.center,
          children: [
            if (secondLine.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 88),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                    Text(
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
                  ],
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 40,
                  child: GenericIconButton(
                    style: AppStyle.Spotify,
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
                        style: AppStyle.Spotify,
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

  Widget _buildAlbumArt(
    BuildContext context,
    String imageUrl, {
    bool isNarration = false,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.hasBoundedHeight
            ? math.min(constraints.maxWidth, constraints.maxHeight)
            : constraints.maxWidth;
        if (isNarration) {
          return Center(
            child: SizedBox(
              width: size,
              height: size,
              child: PlayerArtworkHero(
                borderRadius: BorderRadius.circular(size / 2),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Selector<global_audio_player.WispAudioHandler, bool>(
                    selector: (_, p) => p.isPlaying,
                    builder: (_, isPlaying, _) =>
                        DJArtworkAvatar(isSpeaking: isPlaying),
                  ),
                ),
              ),
            ),
          );
        }
        return Center(
          child: SizedBox(
            width: size,
            height: size,
            child: PlayerArtworkHero(
              borderRadius: BorderRadius.circular(8),
              child: ArtworkThumbnail(
                source: ArtworkSource.fromUrl(imageUrl),
                size: ArtworkSize.full,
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
                    size: 80,
                    color: Colors.grey,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCanvasVideo(String url, String fallbackUrl) {
    return CanvasVideo(url: url, fallbackUrl: fallbackUrl);
  }

  Widget _buildHiddenArtworkPlaceholder(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.hasBoundedHeight
            ? math.min(constraints.maxWidth, constraints.maxHeight)
            : constraints.maxWidth;
        return Center(
          child: SizedBox(
            width: size,
            height: size,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: const ColoredBox(color: Colors.transparent),
            ),
          ),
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
    if (currentTrack == null ||
        currentTrack.isNarration ||
        currentTrack.isEpisode) {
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

    final pauseLyricsWhenUnfocused = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.pausedBackgroundWidgetsEnabled.contains(
        PausedBackgroundWidget.lyricsFullscreen,
      ),
    );

    final lines = _nonEmptyLines(lyrics);
    if (lines.isEmpty) {
      return const SizedBox.shrink();
    }
    final delayMs =
        (lyricsCartridge.getDelaySecondsCached(currentTrack.id) * 1000).round();

    return _SpotifySingleLineLyricsGate(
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
    bool useCoverArt,
  ) {
    final title = currentTrack?.title ?? context.l10n.playerNoTrackPlaying;
    final List<GenericSimpleArtist> artists =
        currentTrack?.artists ?? const <GenericSimpleArtist>[];
    final GenericSimpleAlbum? album = currentTrack?.album;
    final hasAlbum = album != null && album.id.isNotEmpty;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (useCoverArt && currentTrack != null) ...[
          currentTrack.isNarration
              ? PlayerArtworkHero(
                  borderRadius: BorderRadius.circular(28),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: Selector<global_audio_player.WispAudioHandler, bool>(
                      selector: (_, p) => p.isPlaying,
                      builder: (_, isPlaying, _) =>
                          DJArtworkAvatar(size: 56, isSpeaking: isPlaying),
                    ),
                  ),
                )
              : PlayerArtworkHero(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: ArtworkThumbnail(
                      source: ArtworkSource.fromUrl(currentTrack.thumbnailUrl),
                      size: ArtworkSize.small,
                      width: double.infinity,
                      height: double.infinity,
                      borderRadius: BorderRadius.circular(6),
                      fadeInDuration: Duration.zero,
                      fadeOutDuration: Duration.zero,
                      useOldImageOnUrlChange: true,
                    ),
                  ),
                ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: hasAlbum
                    ? () {
                        _openScreen(
                          () => AppNavigation.instance.openSharedList(
                            context,
                            id: album.id,
                            type: SharedListType.album,
                            initialTitle: album.title,
                            initialThumbnailUrl: album.thumbnailUrl,
                            source: album.source,
                          ),
                        );
                      }
                    : null,
                child: SizedBox(
                  width: double.infinity,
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
              const SizedBox(height: 2),
              Row(
                children: [
                  if (currentTrack != null) TrackBadges(track: currentTrack),
                  Expanded(
                    child: ClickableArtistNames(
                      artists: artists,
                      album: album,
                      enabled: !(currentTrack?.isNarration ?? false),
                      emptyText: context.l10n.playerNoArtist,
                      style: TextStyle(color: Colors.grey[400], fontSize: 16),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        LikeButton(
          track: currentTrack,
          iconSize: 22,
          color: likeColor,
          padding: const EdgeInsets.all(2),
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
      ],
    );
  }

  Widget _buildLyricsPreview(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    LyricsCartridge lyricsCartridge,
    Color bgColor,
    Color? btnColor,
  ) {
    final currentTrack = player.currentTrack;
    if (currentTrack == null ||
        currentTrack.isNarration ||
        currentTrack.isEpisode) {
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

    final isLoading =
        wordState.isLoading ||
        (wordState.lyrics == null && lineState.isLoading);

    final nonEmpty = lyrics == null ? const <LyricsLine>[] : _nonEmptyLines(lyrics);
    if (!isLoading && (lyrics == null || nonEmpty.isEmpty)) {
      return const SizedBox.shrink();
    }

    final delayMs =
        (lyricsCartridge.getDelaySecondsCached(currentTrack.id) * 1000).round();

    final pauseLyricsWhenUnfocused = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.pausedBackgroundWidgetsEnabled.contains(
        PausedBackgroundWidget.lyricsPreview,
      ),
    );
    return _SpotifyPreviewPositionGate(
      positionListenable:
          context.read<PlaybackCoordinator>().effectivePositionListenable,
      lyrics: lyrics,
      nonEmptyLines: nonEmpty,
      delayMs: delayMs,
      trackId: currentTrack.id,
      isLoading: isLoading,
      bgColor: bgColor,
      pauseWhenUnfocused: pauseLyricsWhenUnfocused,
      openLyrics: () => _openLyrics(context),
    );
  }

  void _openLyrics(BuildContext context) {
    final currentRoute = ModalRoute.of(context);
    if (currentRoute?.settings.name == '/lyrics') {
      return;
    }
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        settings: const RouteSettings(name: '/lyrics'),
        pageBuilder: (context, animation, secondaryAnimation) =>
            const LyricsView(),
      ),
    );
  }

  ({LyricsLine? line, bool showWaiting, int effectivePosition}) _resolveSingleLineState(
    LyricsResult lyrics,
    List<LyricsLine> lines,
    int effectivePosition,
  ) {
    if (lines.isEmpty || !lyrics.isSynced) {
      return (
        line: null,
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
    Color bgColor,
  ) {
    return Column(
      children: [
        const SizedBox(height: 4),
        _buildProgressBar(context, player, bgColor),
        const SizedBox(height: 16),
        _buildPlaybackControls(context, player, bgColor),
        const SizedBox(height: 16),
        _buildSecondaryControls(context, player),
      ],
    );
  }

  Widget _buildSecondaryControls(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
  ) {
    final currentTrack = player.currentTrack;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: ConnectDeviceIndicator(
            detailedBuilder:
                (
                  context,
                  showConnectStatus,
                  connectStatusWidget,
                  deviceName,
                  deviceIcon,
                ) {
                  final connectMenuIcon = showConnectStatus
                      ? deviceIcon
                      : Icons.cast_connected;

                  return Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      GenericIconButton(
                        style: AppStyle.Spotify,
                        icon: Icon(connectMenuIcon),
                        iconSize: 24,
                        color: showConnectStatus
                            ? Colors.white
                            : Colors.grey[400],
                        onPressed: () {
                          unawaited(_openHandoffSheet(context));
                        },
                      ),
                      Flexible(
                        child: AudioQualityBadge(
                          preferredColor: Colors.white,
                          child: AudioQualityPill(
                            foregroundColor: Colors.white,
                            fontSize: 12,
                            labelPrefix: showConnectStatus ? deviceName : null,
                            showContainer: false,
                          ),
                        ),
                      ),
                    ],
                  );
                },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            GenericIconButton(
              style: AppStyle.Spotify,
              icon: const Icon(Icons.share),
              iconSize: 24,
              color: Colors.grey[400],
              onPressed: currentTrack == null
                  ? null
                  : () => unawaited(
                      EntityContextMenus.copyShareUrl(
                        context,
                        source: currentTrack.source,
                        type: 'track',
                        id: currentTrack.id,
                      ),
                    ),
            ),
            GenericIconButton(
              style: AppStyle.Spotify,
              icon: const Icon(Icons.queue_music),
              iconSize: 24,
              color: Colors.grey[400],
              onPressed: () {
                showMobileQueueSheet(context);
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildProgressBar(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    Color bgColor,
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
    final colorScheme = Theme.of(context).colorScheme;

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
        builder: (context, playbackState, _) {
          final duration = playbackState.duration;
          return _SpotifyMobileProgressScrubber(
            player: player,
            coordinator: coordinator,
            useHandoffState: useHandoffState,
            duration: duration,
            bgColor: bgColor,
            overlayColor: colorScheme.primary.withValues(alpha: 0.2),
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
    Color bgColor,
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
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Shuffle
            GenericIconButton(
              style: AppStyle.Spotify,
              icon: const Icon(Icons.shuffle),
              iconSize: 28,
              color: state.isDJMode
                  ? Colors.grey[600]
                  : (state.shuffleEnabled ? bgColor : Colors.grey[300]),
              padding: const EdgeInsets.all(8),
              tooltip: state.isDJMode
                  ? context.l10n.artistUnavailableInDj
                  : null,
              onPressed: state.isDJMode
                  ? null
                  : () {
                      context.read<PlaybackCoordinator>().toggleShuffle();
                    },
            ),
            // Previous
            GenericIconButton(
              style: AppStyle.Spotify,
              icon: const Icon(Icons.skip_previous),
              iconSize: 36,
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              onPressed: !state.hasQueue
                  ? null
                  : () {
                      context.read<PlaybackCoordinator>().skipPrevious();
                    },
            ),
            // Play/Pause - Large circular button
            _buildPlayPauseButton(context, player, bgColor),
            // Next
            GenericIconButton(
              style: AppStyle.Spotify,
              tooltip: state.isNarration
                  ? context.l10n.playerSkipSpeech
                  : null,
              icon: const Icon(Icons.skip_next),
              iconSize: 36,
              color: Colors.white,
              padding: const EdgeInsets.all(12),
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
              style: AppStyle.Spotify,
              icon: Icon(
                state.repeatMode == global_audio_player.RepeatMode.one
                    ? Icons.repeat_one
                    : Icons.repeat,
              ),
              iconSize: 28,
              color: state.isDJMode
                  ? Colors.grey[600]
                  : (state.repeatMode != global_audio_player.RepeatMode.off
                        ? bgColor
                        : Colors.grey[300]),
              padding: const EdgeInsets.all(8),
              tooltip: state.isDJMode
                  ? context.l10n.artistUnavailableInDj
                  : null,
              onPressed: state.isDJMode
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

  Widget _buildPlayPauseButton(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    Color bgColor,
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
        bool isTrackTransitioning,
        bool hasTrack,
        bool isPlaying,
        Duration duration,
      })
    >(
      selector: (context, p) => (
        isLoading: p.isLoading,
        isBuffering: p.isBuffering,
        isTrackTransitioning: p.isTrackTransitioning,
        hasTrack: p.currentTrack != null,
        isPlaying: p.isPlaying,
        duration: p.duration,
      ),
      builder: (context, state, _) {
        final isLoading = _isUiLoading(player, useHandoffState);

        if (isLoading) {
          return SizedBox(
            width: 64,
            height: 64,
            child: Container(
              decoration: BoxDecoration(
                color: bgColor,
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
            ),
          );
        }

        return SizedBox(
          width: 64,
          height: 64,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: _CutoutCircleIconPainter(
                    color: bgColor,
                    icon: isPlaying ? Icons.pause : Icons.play_arrow,
                    iconSize: 36,
                  ),
                ),
              ),
              // Interactive ripple overlay for taps
              Material(
                color: Colors.transparent,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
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
                ),
              ),
            ],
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

    if (player.isLoading || player.isBuffering || player.isTrackTransitioning) {
      return true;
    }

    if (player.currentTrack == null) {
      return false;
    }

    return !player.isPlaying &&
        player.duration.inMilliseconds == 0 &&
        (position ?? player.position).inMilliseconds <= 0;
  }

  Widget _buildSpotifyTopCanvasBackground(
    BuildContext context,
    String canvasUrl,
    String fallbackUrl,
  ) {
    final canvas = _buildCanvasVideo(canvasUrl, fallbackUrl);

    return RepaintBoundary(
      child: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ValueListenableBuilder<double>(
              valueListenable: _canvasBlurNotifier,
              child: canvas,
              builder: (context, blurAmount, child) {
                // Always wrap in ImageFiltered to prevent widget tree changes that cause flicker
                return ImageFiltered(
                  enabled: blurAmount > 0.01,
                  imageFilter: ImageFilter.blur(
                    sigmaX: blurAmount,
                    sigmaY: blurAmount,
                  ),
                  child: child,
                );
              },
            ),
            Container(color: Colors.black.withValues(alpha: 0.08)),
          ],
        ),
      ),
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

            final maxHeight = MediaQuery.sizeOf(context).height;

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

            final mainAreaHeight =
                (maxHeight - (topInset + bottomInset)) * 0.95;

            final bgColor = tintedDominantColor(
              Theme.of(context).colorScheme.primary,
            );
            final btnColor = bgColor;

            Widget buildPlayerScaffold(BuildContext ctx, {String? canvasUrl}) {
              final hasCanvas = canvasUrl != null && canvasUrl.isNotEmpty;
              final content = Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                ),
                child: Padding(
                  padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
                  child: Column(
                    children: [
                      Expanded(
                        child: WispCustomScrollView(
                          controller: scrollController,
                          cacheExtent: 0,
                          slivers: [
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24.0,
                              ),
                              sliver: SliverList.builder(
                                itemCount: 3,
                                addAutomaticKeepAlives: false,
                                itemBuilder: (ctx, index) {
                                  if (index == 0) {
                                    return SizedBox(
                                      height: mainAreaHeight,
                                      child: Column(
                                        children: [
                                          _buildHeader(ctx),
                                          Expanded(
                                            child: LayoutBuilder(
                                              builder: (ctx, constraints) {
                                                final availableForCover =
                                                    math.max(
                                                      160.0,
                                                      constraints.maxHeight -
                                                          124.0,
                                                    );
                                                final coverSize = math.min(
                                                  constraints.maxWidth,
                                                  availableForCover,
                                                );
                                                final topSpacerHeight =
                                                    math.max(
                                                      0.0,
                                                      (availableForCover -
                                                              coverSize) /
                                                          2.0,
                                                    );

                                                return Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    SizedBox(
                                                      height: topSpacerHeight,
                                                    ),
                                                    SizedBox(
                                                      width:
                                                          constraints.maxWidth,
                                                      height: coverSize,
                                                      child: Center(
                                                        child: hasCanvas
                                                            ? _buildHiddenArtworkPlaceholder(
                                                                ctx,
                                                              )
                                                            : _buildAlbumArt(
                                                                ctx,
                                                                imageUrl,
                                                                isNarration:
                                                                    currentTrack
                                                                        ?.isNarration ??
                                                                    false,
                                                              ),
                                                      ),
                                                    ),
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
                                                                LyricsSyncMode
                                                                    .word,
                                                              ),
                                                              c.getState(
                                                                currentTrack,
                                                                LyricsSyncMode
                                                                    .line,
                                                              ),
                                                              c.getDelaySecondsCached(
                                                                currentTrack.id,
                                                              ),
                                                            ),
                                                      builder: (ctx, _, _) =>
                                                          _buildSingleLyricsLine(
                                                            ctx,
                                                            player,
                                                            ctx.read<
                                                              LyricsCartridge
                                                            >(),
                                                          ),
                                                    ),
                                                    const Spacer(),
                                                    _buildTrackInfo(
                                                      ctx,
                                                      currentTrack,
                                                      btnColor,
                                                      (currentTrack
                                                                  ?.thumbnailUrl
                                                                  .isNotEmpty ==
                                                              true &&
                                                          hasCanvas &&
                                                          useCanvas),
                                                    ),
                                                    const SizedBox(height: 10),
                                                  ],
                                                );
                                              },
                                            ),
                                          ),
                                          Builder(
                                            builder: (controlsCtx) =>
                                                _buildPlayerControls(
                                                  controlsCtx,
                                                  player,
                                                  btnColor,
                                                ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                  if (index == 1) {
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 16),
                                      child: Selector<
                                        LyricsCartridge,
                                        (
                                          LyricsFetchState,
                                          LyricsFetchState,
                                          double,
                                        )
                                      >(
                                        selector: (_, c) => currentTrack == null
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
                                            _buildLyricsPreview(
                                              ctx,
                                              player,
                                              ctx.read<LyricsCartridge>(),
                                              bgColor,
                                              btnColor,
                                            ),
                                      ),
                                    );
                                  }
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 16),
                                    child: _buildArtistInfoSection(
                                      currentTrack,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );

              _reportCanvasActive(hasCanvas);

              final foreground = hasCanvas
                  ? CoverGradientContainer(
                      background: _buildSpotifyTopCanvasBackground(
                        context,
                        canvasUrl,
                        imageUrl,
                      ),
                      child: content,
                    )
                  : CoverGradientContainer(child: content);

              // When CanvasVideo opaquely covers the viewport, AppShell is
              // hidden (Offstage) by CPU-01, so skip the occluded behind-canvas
              // BackdropFilter (CanvasVideo's own scroll blur stays intact).
              if (hasCanvas) {
                return foreground;
              }

              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.16),
                        ),
                      ),
                    ),
                  ),
                  foreground,
                ],
              );
            }

            if (!canUseCanvas || canvasFuture == null) {
              return buildPlayerScaffold(context);
            }

            return FutureBuilder<String?>(
              future: canvasFuture,
              builder: (context, snapshot) {
                final canvasUrl =
                    snapshot.connectionState == ConnectionState.done
                    ? (snapshot.data ?? '')
                    : '';
                return buildPlayerScaffold(context, canvasUrl: canvasUrl);
              },
            );
          },
        );
  }
}

class _CutoutCircleIconPainter extends CustomPainter {
  final Color color;
  final IconData icon;
  final double iconSize;

  const _CutoutCircleIconPainter({
    required this.color,
    required this.icon,
    required this.iconSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;

    // 1. Isolate drawing in a layer so dstOut punches through the circle
    // without cutting into widgets rendered behind this button.
    canvas.saveLayer(rect, Paint());

    // 2. Draw the circular background (guaranteed circle, not a square)
    canvas.drawCircle(center, radius, Paint()..color = color);

    // 3. Render the icon text span
    final textPainter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          inherit: false,
          color: Colors.white,
          fontSize: iconSize,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
        ),
      ),
      textDirection: TextDirection.ltr,
    );

    try {
      textPainter.layout();
      final textOffset = Offset(
        center.dx - textPainter.width / 2,
        center.dy - textPainter.height / 2,
      );

      // 4. Punch out the icon from the circle using dstOut
      canvas.saveLayer(rect, Paint()..blendMode = BlendMode.dstOut);
      try {
        textPainter.paint(canvas, textOffset);
      } finally {
        canvas.restore();
      }
    } finally {
      textPainter.dispose();
    }

    // 5. Restore the circle-with-cutout layer onto the canvas
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CutoutCircleIconPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.icon != icon ||
        oldDelegate.iconSize != iconSize;
  }
}

class _SpotifySingleLineLyricsGate extends StatefulWidget {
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

  const _SpotifySingleLineLyricsGate({
    required this.positionListenable,
    required this.lyrics,
    required this.lines,
    required this.delayMs,
    required this.pauseLyricsWhenUnfocused,
    required this.resolveSingleLine,
  });

  @override
  State<_SpotifySingleLineLyricsGate> createState() =>
      _SpotifySingleLineLyricsGateState();
}

class _SpotifySingleLineLyricsGateState
    extends State<_SpotifySingleLineLyricsGate> {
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
  void didUpdateWidget(covariant _SpotifySingleLineLyricsGate oldWidget) {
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
            ? Tween<Offset>(
                begin: Offset.zero,
                end: const Offset(0, -0.2),
              )
            : Tween<Offset>(
                begin: const Offset(0, 0.2),
                end: Offset.zero,
              );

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
              height: 19,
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
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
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

class _SpotifyMobileProgressScrubber extends StatefulWidget {
  final global_audio_player.WispAudioHandler player;
  final PlaybackCoordinator coordinator;
  final bool useHandoffState;
  final Duration duration;
  final Color bgColor;
  final Color overlayColor;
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

  const _SpotifyMobileProgressScrubber({
    required this.player,
    required this.coordinator,
    required this.useHandoffState,
    required this.duration,
    required this.bgColor,
    required this.overlayColor,
    required this.freezeProgress,
    required this.behavior,
    required this.throttleFocused,
    required this.fps,
    required this.isUiLoading,
    required this.formatDuration,
  });

  @override
  State<_SpotifyMobileProgressScrubber> createState() =>
      _SpotifyMobileProgressScrubberState();
}

class _SpotifyMobileProgressScrubberState
    extends State<_SpotifyMobileProgressScrubber> {
  double? _dragProgress;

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
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: RepaintBoundary(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: SizedBox(
                  height: 4,
                  child: LinearProgressIndicator(
                    backgroundColor: Colors.grey[800],
                    valueColor: AlwaysStoppedAnimation<Color>(widget.bgColor),
                  ),
                ),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                widget.formatDuration(clampedPosition),
                style: TextStyle(color: Colors.grey[400], fontSize: 11),
              ),
              Text(
                widget.formatDuration(duration),
                style: TextStyle(color: Colors.grey[400], fontSize: 11),
              ),
            ],
          ),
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
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: GenericSlider(
            padding: EdgeInsets.zero,
            value: displayedProgress,
            secondaryTrackValue: bufferedProgress,
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 6),
            activeTrackColor: widget.bgColor,
            secondaryActiveTrackColor: Colors.white.withValues(alpha: 0.28),
            inactiveTrackColor: Colors.grey[800],
            thumbColor: Colors.white,
            overlayColor: widget.overlayColor,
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
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              widget.formatDuration(displayedElapsed),
              style: TextStyle(color: Colors.grey[400], fontSize: 11),
            ),
            Text(
              widget.formatDuration(duration),
              style: TextStyle(color: Colors.grey[400], fontSize: 11),
            ),
          ],
        ),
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

class _SpotifyPreviewPositionGate extends StatefulWidget {
  final ValueListenable<Duration> positionListenable;
  final LyricsResult? lyrics;
  final List<LyricsLine> nonEmptyLines;
  final int delayMs;
  final String trackId;
  final bool isLoading;
  final Color bgColor;
  final bool pauseWhenUnfocused;
  final VoidCallback openLyrics;

  const _SpotifyPreviewPositionGate({
    required this.positionListenable,
    required this.lyrics,
    required this.nonEmptyLines,
    required this.delayMs,
    required this.trackId,
    required this.isLoading,
    required this.bgColor,
    required this.pauseWhenUnfocused,
    required this.openLyrics,
  });

  @override
  State<_SpotifyPreviewPositionGate> createState() =>
      _SpotifyPreviewPositionGateState();
}

class _SpotifyPreviewPositionGateState
    extends State<_SpotifyPreviewPositionGate> {
  late ({int startIndex, Set<int> relativeActiveIndices}) _window;

  int _computeEffectiveMs() {
    final rawMs = widget.positionListenable.value.inMilliseconds - widget.delayMs;
    return rawMs < 0 ? 0 : rawMs;
  }

  ({int startIndex, Set<int> relativeActiveIndices}) _computeWindow() {
    final lyrics = widget.lyrics;
    final lines = widget.nonEmptyLines;
    if (lyrics == null || lines.isEmpty || !lyrics.isSynced) {
      return (startIndex: 0, relativeActiveIndices: const <int>{});
    }
    final effectiveMs = _computeEffectiveMs();
    final timing = resolveSyncedLyricsTiming(lines, effectiveMs);
    final startIndex = timing.activeIndices.isNotEmpty
        ? timing.activeIndices.first
        : (timing.activeIndex >= 0
              ? timing.activeIndex
              : (timing.nextIndex ?? timing.previousIndex ?? 0));
    final relativeActive = <int>{};
    for (final idx in timing.activeIndices) {
      final rel = idx - startIndex;
      if (rel >= 0 && rel < 5) {
        relativeActive.add(rel);
      }
    }
    if (relativeActive.isEmpty && timing.activeIndex >= startIndex) {
      final rel = timing.activeIndex - startIndex;
      if (rel >= 0 && rel < 5) {
        relativeActive.add(rel);
      }
    }
    return (startIndex: startIndex, relativeActiveIndices: relativeActive);
  }

  bool _sameWindow(
    ({int startIndex, Set<int> relativeActiveIndices}) a,
    ({int startIndex, Set<int> relativeActiveIndices}) b,
  ) {
    if (a.startIndex != b.startIndex) return false;
    if (a.relativeActiveIndices.length != b.relativeActiveIndices.length) {
      return false;
    }
    return a.relativeActiveIndices.containsAll(b.relativeActiveIndices);
  }

  @override
  void initState() {
    super.initState();
    _window = _computeWindow();
    widget.positionListenable.addListener(_onPositionChanged);
    AppFocusService.instance.isFocused.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _SpotifyPreviewPositionGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionListenable != widget.positionListenable) {
      oldWidget.positionListenable.removeListener(_onPositionChanged);
      widget.positionListenable.addListener(_onPositionChanged);
    }
    _window = _computeWindow();
  }

  @override
  void dispose() {
    AppFocusService.instance.isFocused.removeListener(_onFocusChanged);
    widget.positionListenable.removeListener(_onPositionChanged);
    super.dispose();
  }

  void _onFocusChanged() {
    if (!widget.pauseWhenUnfocused) return;
    if (!AppFocusService.instance.isFocused.value) return;
    final next = _computeWindow();
    if (!_sameWindow(next, _window) && mounted) {
      setState(() => _window = next);
    }
  }

  void _onPositionChanged() {
    if (widget.pauseWhenUnfocused &&
        !AppFocusService.instance.isFocused.value) {
      return;
    }
    final next = _computeWindow();
    if (!_sameWindow(next, _window) && mounted) {
      setState(() => _window = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    final isSynced = lyrics?.isSynced ?? false;
    final previewLines = lyrics == null || widget.nonEmptyLines.isEmpty
        ? const <LyricsLine>[]
        : !isSynced
        ? widget.nonEmptyLines.take(5).toList()
        : widget.nonEmptyLines.skip(_window.startIndex).take(5).toList();

    if (!widget.isLoading && (lyrics == null || previewLines.isEmpty)) {
      return const SizedBox.shrink();
    }

    return RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          color: widget.bgColor,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.playerLyricsPreview,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  GenericIconButton(
                    style: AppStyle.Spotify,
                    tooltip: context.l10n.playerOpenLyrics,
                    onPressed: lyrics == null ||
                            context
                                    .read<global_audio_player.WispAudioHandler>()
                                    .currentTrack
                                    ?.isNarration ==
                                true
                        ? null
                        : widget.openLyrics,
                    icon: const Icon(Icons.lyrics_outlined),
                    iconSize: 20,
                    color: Colors.white,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    visualDensity: VisualDensity.compact,
                    splashRadius: 18,
                  ),
                ],
              ),
            ),
            if (widget.isLoading && lyrics == null)
              const Text(
                'Loading lyrics…',
                style: TextStyle(color: Colors.white, fontSize: 13),
              )
            else
              AnimatedLyricsPreviewList(
                lines: previewLines,
                resetKey: widget.trackId,
                activeIndices: isSynced ? _window.relativeActiveIndices : null,
                isSynced: isSynced,
                pauseWhenUnfocused: widget.pauseWhenUnfocused,
                textStyle: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            Text(
              lyrics == null
                  ? ''
                  : 'Lyrics provided by ${lyrics.cartridgeLabel}',
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
