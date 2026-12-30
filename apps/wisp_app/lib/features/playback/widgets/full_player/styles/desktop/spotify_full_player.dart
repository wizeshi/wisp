// Copyright © 2026 wizeshi

import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:wisp/core/l10n/l10n.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart' as global_audio_player;
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/playback/views/lyrics_view.dart';
import 'package:wisp/features/playback/views/queue_view.dart';
import 'package:wisp/shared/widgets/display/sliding_track_background.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/features/playback/widgets/player_bar.dart';
import 'package:wisp/shared/widgets/playback/track_cache_indicator.dart';
import '../../components/canvas_video.dart';
import '../../components/clickable_artist_names.dart';
import '../../components/cover_gradient_container.dart';
import '../../components/desktop_lyrics_preview.dart';
import '../../components/inline_delay_editor.dart';
import 'package:wisp/features/playback/widgets/lyrics_share/lyrics_share_dialog.dart';
import '../../components/mobile_artist_info_card.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';

enum _SpotifyDisplayMode { artwork, canvas, lyrics, queue }

extension _SpotifyDisplayModeMapping on _SpotifyDisplayMode {
  FullPlayerDesktopMode get appMode {
    switch (this) {
      case _SpotifyDisplayMode.artwork:
        return FullPlayerDesktopMode.artwork;
      case _SpotifyDisplayMode.canvas:
        return FullPlayerDesktopMode.canvas;
      case _SpotifyDisplayMode.lyrics:
        return FullPlayerDesktopMode.lyrics;
      case _SpotifyDisplayMode.queue:
        return FullPlayerDesktopMode.queue;
    }
  }
}

/// Desktop state holder for Spotify fullscreen player
class _SpotifyDesktopFullScreenState extends ChangeNotifier {
  _SpotifyDisplayMode _preferredMode = _SpotifyDisplayMode.artwork;
  bool _canvasAvailable = false;
  bool _topControlsVisible = true;
  int _lastSkipDirection = 0; // -1 for backward, 1 for forward, 0 for none
  String? _lastTrackId;

  _SpotifyDisplayMode get preferredMode => _preferredMode;
  bool get canvasAvailable => _canvasAvailable;
  bool get topControlsVisible => _topControlsVisible;
  int get lastSkipDirection => _lastSkipDirection;

  void setPreferredMode(_SpotifyDisplayMode mode) {
    if (_preferredMode != mode) {
      final previousMode = _preferredMode;
      _preferredMode = mode;
      AppNavigation.instance.setFullPlayerDesktopMode(
        mode.appMode,
        rememberPrevious: previousMode != mode,
      );
      AppNavigation.instance.fullPlayerLyricsMode.value =
          mode == _SpotifyDisplayMode.lyrics;
      if (mode == _SpotifyDisplayMode.queue && !_topControlsVisible) {
        _topControlsVisible = true;
      } else if (mode != _SpotifyDisplayMode.lyrics && !_topControlsVisible) {
        _topControlsVisible = true;
      }
      notifyListeners();
    } else {
      AppNavigation.instance.setFullPlayerDesktopMode(
        mode.appMode,
        rememberPrevious: false,
      );
      AppNavigation.instance.fullPlayerLyricsMode.value =
          mode == _SpotifyDisplayMode.lyrics;
    }
  }

  void updateCanvasAvailability(bool available) {
    if (_canvasAvailable != available) {
      _canvasAvailable = available;
      notifyListeners();
    }
  }

  void setTopControlsVisible(bool visible) {
    if (_topControlsVisible != visible) {
      _topControlsVisible = visible;
      notifyListeners();
    }
  }

  void recordSkipDirection(String trackId, bool isForward) {
    _lastTrackId = trackId;
    _lastSkipDirection = isForward ? 1 : -1;
  }

  void clearSkipDirection() {
    _lastSkipDirection = 0;
  }

  bool hasTrackChanged(String trackId) {
    return _lastTrackId != trackId;
  }
}

/// Spotify-style desktop fullscreen player with animated transitions
class SpotifyDesktopFullScreenPlayer extends StatefulWidget {
  const SpotifyDesktopFullScreenPlayer({super.key});

  @override
  State<SpotifyDesktopFullScreenPlayer> createState() =>
      _SpotifyDesktopFullScreenPlayerState();
}

class _SpotifyDesktopFullScreenPlayerState
    extends State<SpotifyDesktopFullScreenPlayer> {
  late final _SpotifyDesktopFullScreenState _desktopState;
  final ValueNotifier<bool> _controlsVisibleNotifier = ValueNotifier<bool>(true);
  Timer? _inactivityTimer;
  DateTime? _lastHoverResetAt;
  late final ScrollController _scrollController;
  final Map<String, Future<String?>> _canvasUrlFutureCache = {};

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

  @override
  void initState() {
    super.initState();
    _desktopState = _SpotifyDesktopFullScreenState();
    _scrollController = ScrollController();
    AppNavigation.instance.fullPlayerDesktopMode.addListener(
      _handleExternalDesktopModeChange,
    );
    _startInactivityTimer();
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    AppNavigation.instance.fullPlayerDesktopMode.removeListener(
      _handleExternalDesktopModeChange,
    );
    _scrollController.dispose();
    _controlsVisibleNotifier.dispose();
    _desktopState.dispose();
    super.dispose();
  }

  void _handleExternalDesktopModeChange() {
    final appMode = AppNavigation.instance.fullPlayerDesktopMode.value;
    final desiredMode = switch (appMode) {
      FullPlayerDesktopMode.artwork => _SpotifyDisplayMode.artwork,
      FullPlayerDesktopMode.canvas => _SpotifyDisplayMode.canvas,
      FullPlayerDesktopMode.lyrics => _SpotifyDisplayMode.lyrics,
      FullPlayerDesktopMode.queue => _SpotifyDisplayMode.queue,
    };
    if (_desktopState.preferredMode != desiredMode) {
      _desktopState.setPreferredMode(desiredMode);
    }
  }

  void _startInactivityTimer() {
    _inactivityTimer?.cancel();
    _inactivityTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        if (_desktopState.preferredMode == _SpotifyDisplayMode.queue) {
          return;
        }
        // Auto-hide controls unless the user is viewing the cards area.
        // Determine if we're in the cards area by checking the scroll offset
        // relative to the viewport. If the offset is beyond ~55% of the
        // viewport height we assume the user is viewing cards and won't
        // auto-hide.
        var inCardsArea = false;
        if (_scrollController.hasClients &&
            _scrollController.position.viewportDimension > 0) {
          final thresh = _scrollController.position.viewportDimension * 0.55;
          inCardsArea = _scrollController.offset > thresh;
        }

        if (!inCardsArea) {
          _controlsVisibleNotifier.value = false;
          _desktopState.setTopControlsVisible(false);
        }
      }
    });
  }

  void _resetInactivityTimer({bool fromHover = false}) {
    final now = DateTime.now();
    if (!_controlsVisibleNotifier.value) {
      _controlsVisibleNotifier.value = true;
      _desktopState.setTopControlsVisible(true);
      _lastHoverResetAt = now;
      _startInactivityTimer();
      return;
    }
    if (fromHover &&
        _lastHoverResetAt != null &&
        now.difference(_lastHoverResetAt!) < const Duration(milliseconds: 250)) {
      return;
    }
    _lastHoverResetAt = now;
    _startInactivityTimer();
  }

  @override
  Widget build(BuildContext context) {
    return Selector<
      global_audio_player.WispAudioHandler,
      ({
        GenericSong? currentTrack,
        int trackChangeToken,
      })
    >(
      selector: (context, p) => (
        currentTrack: p.currentTrack,
        trackChangeToken: p.trackChangeToken,
      ),
      builder: (context, slice, child) {
        final player = context.read<global_audio_player.WispAudioHandler>();
        final currentTrack = slice.currentTrack;
        if (currentTrack == null) {
          return Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: Text(
                context.l10n.playerNoTrackPlaying,
                style: const TextStyle(color: Colors.grey, fontSize: 16),
              ),
            ),
          );
        }

        // Update canvas availability
        final useCanvas = context.select<PreferencesProvider, bool>(
          (prefs) => prefs.animatedCanvasEnabled,
        );
        final metadataManager = context.read<MetadataManager>();
        final canUseCanvas =
            useCanvas &&
            metadataManager.hasCapability(
              MetadataCapability.canvas,
              source: currentTrack.source,
            );
        final canvasUrlFuture = _getCanvasUrlFuture(
          metadataManager,
          currentTrack,
          canUseCanvas,
        );

        return ChangeNotifierProvider<_SpotifyDesktopFullScreenState>.value(
          value: _desktopState,
          child: MouseRegion(
            onEnter: (_) => _resetInactivityTimer(fromHover: true),
            onHover: (_) => _resetInactivityTimer(fromHover: true),
            child: _SpotifyDesktopFullScreenBody(
              player: player,
              lyricsCartridge: context.read<LyricsCartridge>(),
              currentTrack: currentTrack,
              canUseCanvas: canUseCanvas,
              canvasUrlFuture: canvasUrlFuture,
              metadataManager: metadataManager,
              scrollController: _scrollController,
              controlsVisibleNotifier: _controlsVisibleNotifier,
              onUserActivity: () => _resetInactivityTimer(fromHover: true),
            ),
          ),
        );
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AppNavigation.instance.setFullPlayerDesktopMode(
      _desktopState.preferredMode.appMode,
      rememberPrevious: false,
    );
    AppNavigation.instance.fullPlayerLyricsMode.value =
        _desktopState.preferredMode == _SpotifyDisplayMode.lyrics;
  }
}

class _SpotifyDesktopFullScreenBody extends StatelessWidget {
  final global_audio_player.WispAudioHandler player;
  final LyricsCartridge lyricsCartridge;
  final GenericSong? currentTrack;
  final bool canUseCanvas;
  final Future<String?>? canvasUrlFuture;
  final MetadataManager metadataManager;
  final ScrollController scrollController;
  final ValueNotifier<bool> controlsVisibleNotifier;
  final VoidCallback onUserActivity;

  const _SpotifyDesktopFullScreenBody({
    required this.player,
    required this.lyricsCartridge,
    required this.currentTrack,
    required this.canUseCanvas,
    required this.canvasUrlFuture,
    required this.metadataManager,
    required this.scrollController,
    required this.controlsVisibleNotifier,
    required this.onUserActivity,
  });

  Widget _buildSlidingBackground({
    required String? trackId,
    required int queueIndex,
    required Widget child,
  }) {
    return SlidingTrackBackground(
      transitionToken: player.trackChangeToken,
      trackId: trackId,
      queueIndex: queueIndex,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = currentTrack?.thumbnailUrl ?? '';
    final dominantColor = tintedDominantColor(
      Theme.of(context).colorScheme.primary,
    );
    final song = currentTrack;
    return Consumer<_SpotifyDesktopFullScreenState>(
      builder: (context, desktopState, _) {
        return FutureBuilder<String?>(
          future: canvasUrlFuture,
          builder: (context, snapshot) {
            final resolvedCanvasUrl =
                (snapshot.data != null && snapshot.data!.isNotEmpty)
                ? snapshot.data
                : null;
            final hasCanvas = canUseCanvas && resolvedCanvasUrl != null;

            if (!hasCanvas &&
                desktopState.preferredMode == _SpotifyDisplayMode.canvas) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!context.mounted) return;
                desktopState.setPreferredMode(_SpotifyDisplayMode.artwork);
              });
            }

            const topBarHeight = 66.0;
            const bottomBarHeight = 90.0;
            final showCards =
                desktopState.preferredMode != _SpotifyDisplayMode.lyrics;

            final background = Stack(
              fit: StackFit.expand,
              children: [
                Container(color: dominantColor),
                if (showCards)
                  ValueListenableBuilder<bool>(
                    valueListenable: controlsVisibleNotifier,
                    builder: (context, controlsVisible, child) =>
                        AnimatedOpacity(
                          opacity: controlsVisible ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                          child: child,
                        ),
                    child: _buildBackgroundGradient(
                      dominantColor,
                      desktopState.preferredMode,
                    ),
                  ),
              ],
            );

            return Scaffold(
              backgroundColor: Colors.black,
              body: Stack(
                fit: StackFit.expand,
                children: [
                  _buildSlidingBackground(
                    trackId: currentTrack?.id,
                    queueIndex: player.currentIndex,
                    child: background,
                  ),

                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: showCards ? topBarHeight : 0,
                        bottom: 0,
                      ),
                      child: showCards
                          ? _buildScrollableVisualAndCards(
                              context,
                              imageUrl,
                              desktopState,
                              resolvedCanvasUrl,
                              player.trackChangeToken,
                              player.currentIndex,
                              const Color(0xFF0F0F0F),
                            )
                          : _buildLyricsMode(context),
                    ),
                  ),

                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: controlsVisibleNotifier,
                      builder: (context, _, _) => _buildTopBar(
                        context,
                        player,
                        desktopState,
                        hasCanvas,
                      ),
                    ),
                  ),

                  if (song != null &&
                      desktopState.preferredMode != _SpotifyDisplayMode.lyrics)
                    Positioned(
                      left: 32,
                      right: 32,
                      bottom: 32,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: controlsVisibleNotifier,
                        builder: (context, controlsVisible, child) =>
                            IgnorePointer(
                              ignoring: controlsVisible,
                              child: AnimatedOpacity(
                                opacity: controlsVisible ? 0 : 1,
                                duration: !controlsVisible
                                    ? const Duration(milliseconds: 750)
                                    : const Duration(milliseconds: 200),
                                curve: Easing.emphasizedAccelerate,
                                child: child,
                              ),
                            ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            Row(
                              children: [
                                TrackBadges(track: song),
                                Flexible(
                                  child: ClickableArtistNames(
                                    artists: song.artists,
                                    enabled: !song.isNarration,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w400,
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _AutoHideSpotifyPlayerBar(
                      visibleListenable: controlsVisibleNotifier,
                    ),
                  ),

                  // Small lyrics delay control (inline TextField) shown in lyrics mode.
                  if (desktopState.preferredMode == _SpotifyDisplayMode.lyrics &&
                      song != null &&
                      !song.isNarration)
                    Positioned(
                      right: 24,
                      bottom: bottomBarHeight + 12,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: controlsVisibleNotifier,
                        builder: (context, controlsVisible, _) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            LyricsShareButton(
                              track: song,
                              glassPill: true,
                              visible: controlsVisible,
                            ),
                            const SizedBox(width: 6),
                            InlineDelayEditor(
                              lyricsCartridge: lyricsCartridge,
                              trackId: song.id,
                              visible: controlsVisible,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildBackgroundGradient(
    Color dominantColor,
    _SpotifyDisplayMode mode,
  ) {
    if (mode == _SpotifyDisplayMode.lyrics) {
      return Container(color: Colors.black);
    }
    if (mode == _SpotifyDisplayMode.queue) {
      return Container(color: const Color(0xFF0F0F0F));
    }

    // Match the brighter, more alive tint from LyricsView and blend it gently
    // into the cards' dark gray background.
    final start = tintedDominantColor(dominantColor, blend: 0.26);
    final mid = const Color(0xFF0F0F0F);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [start, start, mid],
          stops: const [0.0, 0.86, 1.0],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    global_audio_player.WispAudioHandler player,
    _SpotifyDesktopFullScreenState desktopState,
    bool hasCanvas,
  ) {
    final visible = desktopState.topControlsVisible;
    final mode = desktopState.preferredMode;
    final pageLabel = switch (mode) {
      _SpotifyDisplayMode.lyrics => 'Singing along to',
      _SpotifyDisplayMode.queue => 'Next up from',
      _SpotifyDisplayMode.artwork ||
      _SpotifyDisplayMode.canvas => 'Listening to',
    };
    final contextName =
        player.playbackContext?.name ?? context.l10n.sidebarNowPlaying;

    return AnimatedSlide(
      offset: visible ? Offset.zero : const Offset(0, -1),
      duration: const Duration(milliseconds: 240),
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 240),
        alwaysIncludeSemantics: true,
        child: Container(
          height: 66,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          decoration: BoxDecoration(
            color: mode == _SpotifyDisplayMode.queue
                ? const Color(0xFF0F0F0F)
                : null,
            gradient: mode == _SpotifyDisplayMode.queue
                ? null
                : LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.65),
                      Colors.black.withValues(alpha: 0.45),
                    ],
                  ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      pageLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.grey[400],
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      contextName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),

              // Right: Mode selectors and menu
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildModeToggleButton(
                    context,
                    'Artwork',
                    Icons.album,
                    _SpotifyDisplayMode.artwork,
                    desktopState,
                    enabled: true,
                  ),
                  const SizedBox(width: 8),
                  _buildModeToggleButton(
                    context,
                    'Canvas',
                    Icons.image,
                    _SpotifyDisplayMode.canvas,
                    desktopState,
                    enabled: hasCanvas,
                  ),
                  const SizedBox(width: 8),
                  _buildModeToggleButton(
                    context,
                    'Lyrics',
                    Icons.music_note,
                    _SpotifyDisplayMode.lyrics,
                    desktopState,
                    enabled: true,
                  ),
                  const SizedBox(width: 8),
                  _buildModeToggleButton(
                    context,
                    'Queue',
                    Icons.queue_music,
                    _SpotifyDisplayMode.queue,
                    desktopState,
                    enabled: true,
                  ),
                  const SizedBox(width: 16),
                  Builder(
                    builder: (buttonContext) {
                      return GenericIconButton(
                        icon: const Icon(Icons.more_vert),
                        color: Colors.white70,
                        onPressed: () => _openTrackMenu(buttonContext),
                        tooltip: context.l10n.playerMoreOptions,
                      );
                    },
                  ),
                  const SizedBox(width: 12),
                  GenericIconButton(
                    icon: const Icon(Icons.fullscreen_exit),
                    color: Colors.white70,
                    onPressed: () =>
                        unawaited(AppNavigation.instance.closeFullPlayer()),
                    tooltip: context.l10n.playerExitFullscreen,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeToggleButton(
    BuildContext context,
    String label,
    IconData icon,
    _SpotifyDisplayMode mode,
    _SpotifyDesktopFullScreenState desktopState, {
    required bool enabled,
  }) {
    final isSelected = desktopState.preferredMode == mode;
    final color = isSelected ? Colors.white : Colors.white54;

    return GenericIconButton(
      tooltip: !enabled && mode == _SpotifyDisplayMode.canvas
          ? context.l10n.playerNotAvailableForTrack
          : label,
      icon: Icon(icon),
      color: enabled ? color : Colors.grey[700],
      onPressed: enabled
          ? () {
              desktopState.setPreferredMode(mode);
            }
          : null,
    );
  }

  Widget _buildCenterContent(
    BuildContext context,
    String imageUrl,
    _SpotifyDesktopFullScreenState desktopState,
    String? canvasUrl,
    int transitionToken,
    int queueIndex,
    Color queueBackgroundColor,
  ) {
    switch (desktopState.preferredMode) {
      case _SpotifyDisplayMode.artwork:
        return SlidingTrackBackground(
          transitionToken: transitionToken,
          trackId: imageUrl,
          queueIndex: queueIndex,
          child: _buildArtworkMode(imageUrl),
        );

      case _SpotifyDisplayMode.canvas:
        final visualChild = canvasUrl != null
            ? _buildCanvasMode(canvasUrl, imageUrl)
            : _buildArtworkMode(imageUrl);
        return SlidingTrackBackground(
          transitionToken: transitionToken,
          trackId: canvasUrl ?? imageUrl,
          queueIndex: queueIndex,
          child: visualChild,
        );

      case _SpotifyDisplayMode.lyrics:
        return _buildLyricsMode(context);

      case _SpotifyDisplayMode.queue:
        return QueueView(
          contentOnly: true,
          hideHeader: true,
          backgroundColor: queueBackgroundColor,
        );
    }
  }

  Widget _buildScrollableVisualAndCards(
    BuildContext context,
    String imageUrl,
    _SpotifyDesktopFullScreenState desktopState,
    String? canvasUrl,
    int transitionToken,
    int queueIndex,
    Color queueBackgroundColor,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification is ScrollUpdateNotification) {
              onUserActivity();
            }
            return false;
          },
          child: CustomScrollView(
            controller: scrollController,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            physics: const ClampingScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: SizedBox(
                  height: constraints.maxHeight,
                  child: _buildCenterContent(
                    context,
                    imageUrl,
                    desktopState,
                    canvasUrl,
                    transitionToken,
                    queueIndex,
                    queueBackgroundColor,
                  ),
                ),
              ),

              // subtle transition gradient between the main visual and the cards
              SliverToBoxAdapter(
                child: Container(
                  height: 72,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, const Color(0xFF0F0F0F)],
                      stops: const [0.0, 0.95],
                    ),
                  ),
                ),
              ),

              SliverToBoxAdapter(
                child: Container(
                  color: const Color(0xFF0F0F0F),
                  child: _buildCardsSection(context, desktopState),
                ),
              ),
              // extra padding below cards to give breathing room; keep same
              // background color so the visual remains seamless.
              SliverToBoxAdapter(
                child: Container(height: 20, color: const Color(0xFF0F0F0F)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildArtworkMode(String imageUrl) {
    return _buildMainVisualViewport(
      aspectRatio: 1.0,
      child: currentTrack?.isNarration == true
          ? Padding(
              padding: const EdgeInsets.all(24),
              child: Selector<global_audio_player.WispAudioHandler, bool>(
                selector: (_, p) => p.isPlaying,
                builder: (_, isPlaying, _) =>
                    DJArtworkAvatar(isSpeaking: isPlaying),
              ),
            )
          : ArtworkThumbnail(
              source: ArtworkSource.fromUrl(imageUrl),
              size: ArtworkSize.full,
              width: double.infinity,
              height: double.infinity,
              borderRadius: BorderRadius.circular(16),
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
                  size: 120,
                  color: Colors.grey,
                ),
              ),
            ),
    );
  }

  Widget _buildCanvasMode(String canvasUrl, String fallbackUrl) {
    // Canvas is a portrait video — preserve a portrait aspect ratio so width scales
    return _buildMainVisualViewport(
      aspectRatio: 9.0 / 16.0,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 10),
        child: RepaintBoundary(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: CanvasVideo(url: canvasUrl, fallbackUrl: fallbackUrl),
          ),
        ),
      ),
    );
  }

  Widget _buildMainVisualViewport({
    required Widget child,
    double aspectRatio = 1.0,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = (constraints.maxHeight * 0.56).clamp(
          260.0,
          constraints.maxWidth * 0.68,
        );
        final width = (height * aspectRatio).clamp(
          160.0,
          constraints.maxWidth * 0.9,
        );
        return Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.5),
                  blurRadius: 36,
                  spreadRadius: -10,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: SizedBox(width: width, height: height, child: child),
          ),
        );
      },
    );
  }

  Widget _buildLyricsMode(BuildContext context) {
    return const LyricsView(hideHeader: true);
  }

  Widget _buildCardsSection(
    BuildContext context,
    _SpotifyDesktopFullScreenState desktopState,
  ) {
    final song = currentTrack;
    final artist = song?.artists.isNotEmpty == true
        ? song!.artists.first
        : null;
    final lyricsCartridge = context.read<LyricsCartridge>();

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              children: [
                _buildDesktopSpotifyCard(
                  title: context.l10n.playerLyricsPreview,
                  trailing: Icons.lyrics_outlined,
                  onTrailingPressed: () =>
                      desktopState.setPreferredMode(_SpotifyDisplayMode.lyrics),
                  background: tintedDominantColor(
                    Theme.of(context).colorScheme.primary,
                  ),
                  child: DesktopLyricsPreviewWidget(
                    player: player,
                    lyricsCartridge: lyricsCartridge,
                    bgColor: tintedDominantColor(
                      Theme.of(context).colorScheme.primary,
                    ),
                    btnColor: Colors.white,
                    inCard: true,
                  ),
                ),
                const SizedBox(height: 12),
                _buildDesktopSpotifyCard(
                  title: context.l10n.playerNextInQueue,
                  trailing: Icons.queue_music,
                  onTrailingPressed: () =>
                      desktopState.setPreferredMode(_SpotifyDisplayMode.queue),
                  background: const Color(0xFF1A1A1A).withValues(alpha: 0.85),
                  child: Selector<
                    global_audio_player.WispAudioHandler,
                    ({int nextIndex, GenericSong? nextTrack})
                  >(
                    selector: (_, p) {
                      final q = p.queueTracks;
                      final idx = p.currentIndex + 1;
                      return (
                        nextIndex: idx,
                        nextTrack: (idx >= 0 && idx < q.length) ? q[idx] : null,
                      );
                    },
                    builder: (context, nextData, _) {
                      final nt = nextData.nextTrack;
                      if (nt == null) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            context.l10n.sidebarQueueEmpty,
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 13,
                            ),
                          ),
                        );
                      }
                      return TrackRow(
                        track: nt,
                        height: 46,
                        padding: EdgeInsets.zero,
                        playIconLocation: PlayIconLocation.art,
                        onTap: () {
                          context.read<PlaybackCoordinator>().playQueueIndex(
                            nextData.nextIndex,
                          );
                        },
                        onPlayPause: () {
                          context.read<PlaybackCoordinator>().playQueueIndex(
                            nextData.nextIndex,
                          );
                        },
                        onSecondaryTapDown: (details) {
                          EntityContextMenus.showTrackMenu(
                            context,
                            track: nt,
                            globalPosition: details.globalPosition,
                          );
                        },
                        onLongPress: () {
                          EntityContextMenus.showTrackMenu(
                            context,
                            track: nt,
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              children: [
                if (artist != null)
                  MobileArtistInfoCard(artist: artist, trackId: song?.id)
                else
                  _buildDesktopSpotifyCard(
                    title: context.l10n.playerAboutArtist,
                    trailing: Icons.person_outline,
                    child: Text(
                      context.l10n.playerNoArtistInfo,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopSpotifyCard({
    required String title,
    required IconData trailing,
    required Widget child,
    VoidCallback? onTrailingPressed,
    Color? background,
  }) {
    final bg = background ?? const Color(0xFF0F0F0F).withValues(alpha: 0.85);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              onTrailingPressed != null
                  ? GenericIconButton(
                      icon: Icon(trailing, color: Colors.white70, size: 20),
                      onPressed: onTrailingPressed,
                      splashRadius: 20,
                    )
                  : Icon(trailing, color: Colors.white70, size: 20),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  void _openTrackMenu(BuildContext context) {
    final currentTrack_ = currentTrack;
    if (currentTrack_ == null) return;

    Rect? anchorRect;
    final overlayState = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlayState.context.findRenderObject() as RenderBox?;
    final buttonBox = context.findRenderObject() as RenderBox?;
    if (overlayBox != null && buttonBox != null) {
      anchorRect = Rect.fromPoints(
        buttonBox.localToGlobal(Offset.zero, ancestor: overlayBox),
        buttonBox.localToGlobal(
          buttonBox.size.bottomRight(Offset.zero),
          ancestor: overlayBox,
        ),
      );
    }

    unawaited(
      EntityContextMenus.showTrackMenuWithCanvasToggle(
        context,
        track: currentTrack_,
        anchorRect: anchorRect,
      ),
    );
  }
}

class _AutoHideSpotifyPlayerBar extends StatefulWidget {
  final ValueListenable<bool> visibleListenable;

  const _AutoHideSpotifyPlayerBar({required this.visibleListenable});

  @override
  State<_AutoHideSpotifyPlayerBar> createState() =>
      _AutoHideSpotifyPlayerBarState();
}

class _AutoHideSpotifyPlayerBarState extends State<_AutoHideSpotifyPlayerBar> {
  late bool _visible = widget.visibleListenable.value;
  bool _isSettledHidden = false;

  @override
  void initState() {
    super.initState();
    widget.visibleListenable.addListener(_handleVisibilityChanged);
    _isSettledHidden = !_visible;
  }

  @override
  void didUpdateWidget(covariant _AutoHideSpotifyPlayerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visibleListenable != widget.visibleListenable) {
      oldWidget.visibleListenable.removeListener(_handleVisibilityChanged);
      widget.visibleListenable.addListener(_handleVisibilityChanged);
      _visible = widget.visibleListenable.value;
      _isSettledHidden = !_visible;
    }
  }

  @override
  void dispose() {
    widget.visibleListenable.removeListener(_handleVisibilityChanged);
    super.dispose();
  }

  void _handleVisibilityChanged() {
    final next = widget.visibleListenable.value;
    if (next == _visible) return;
    setState(() {
      _visible = next;
      if (next) _isSettledHidden = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isSettledHidden && !_visible) {
      return const SizedBox(height: 90);
    }

    return IgnorePointer(
      ignoring: !_visible,
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : const Offset(0, 1),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        onEnd: () {
          if (!_visible && mounted && !_isSettledHidden) {
            setState(() => _isSettledHidden = true);
          }
        },
        child: AnimatedOpacity(
          opacity: _visible ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          alwaysIncludeSemantics: true,
          child: TickerMode(
            enabled: _visible,
            child: const RepaintBoundary(child: WispPlayerBar()),
          ),
        ),
      ),
    );
  }
}
