// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/features/dj/widgets/dj_artwork_avatar.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/marquee_text.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/features/navigation/views/list/view.dart'
    show SharedListType;
import 'package:wisp/features/playback/widgets/animated_lyrics_preview.dart';
import 'package:wisp/shared/widgets/layout/pane_resize_handle.dart';
import 'package:wisp/shared/widgets/display/focus_freeze_builder.dart';
import 'package:wisp/features/connect/widgets/connect_menu.dart';
import 'package:wisp/features/social/widgets/friends_activity_panel.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/display/hover_underline.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/playback/track_cache_indicator.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';

class RightSidebar extends StatefulWidget {
  final double width;
  final ValueChanged<double> onResize;

  const RightSidebar({super.key, required this.width, required this.onResize});

  @override
  State<RightSidebar> createState() => _RightSidebarState();
}

class _RightSidebarState extends State<RightSidebar> {
  bool _isHoveringSidebar = false;

  bool get _isDesktop => isDesktopPlatform;

  @override
  Widget build(BuildContext context) {
    if (!_isDesktop) {
      return const SizedBox.shrink();
    }

    final rightSidebarContent = context
        .select<NavigationState, RightSidebarContent>(
          (s) => s.rightSidebarContent,
        );
    final colors = context.colors;

    return SizedBox(
      width: widget.width,
      height: double.infinity,
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHoveringSidebar = true),
        onExit: (_) => setState(() => _isHoveringSidebar = false),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PaneResizeHandle(onResize: widget.onResize),
            Expanded(
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(color: colors.borderSubtle, width: 1),
                  ),
                ),
                child: Material(
                  color: colors.sidebar,
                  child: SafeArea(
                    left: false,
                    right: true,
                    top: false,
                    bottom: false,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (currentChild, previousChildren) {
                        return Stack(
                          fit: StackFit.expand,
                          alignment: Alignment.topCenter,
                          children: [...previousChildren, ?currentChild],
                        );
                      },
                      transitionBuilder: (child, animation) {
                        final offset = Tween<Offset>(
                          begin: const Offset(0, 0.08),
                          end: Offset.zero,
                        ).animate(animation);
                        return ClipRect(
                          child: SlideTransition(
                            position: offset,
                            child: child,
                          ),
                        );
                      },
                      child: switch (rightSidebarContent) {
                        RightSidebarContent.connect => ConnectMenu(
                          key: const ValueKey('connect-sidebar-content'),
                          compact: false,
                          onClose: () {
                            context
                                .read<NavigationState>()
                                .showLibrarySidebar();
                          },
                        ),
                        RightSidebarContent.friendsActivity =>
                          FriendsActivityPanel(
                            key: const ValueKey(
                              'friends-activity-sidebar-content',
                            ),
                            onClose: () {
                              context
                                  .read<NavigationState>()
                                  .showLibrarySidebar();
                            },
                          ),
                        RightSidebarContent.library => _LibrarySidebarBody(
                          key: const ValueKey('library-sidebar-content'),
                          showHoverControls: _isHoveringSidebar,
                        ),
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibrarySidebarBody extends StatelessWidget {
  final bool showHoverControls;

  const _LibrarySidebarBody({
    super.key,
    required this.showHoverControls,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.select<
      WispAudioHandler,
      ({bool hasTrack, bool hasQueue})
    >(
      (player) => (
        hasTrack: player.currentTrack != null,
        hasQueue: player.queueTracks.isNotEmpty,
      ),
    );

    if (!state.hasTrack && !state.hasQueue) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final minHeight = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : 0.0;
          return WispSingleChildScrollView(
            child: SizedBox(
              height: minHeight > 260 ? minHeight : 260,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _IdleNowPlayingHeader(showHoverControls: showHoverControls),
                  const Expanded(child: _RightSidebarEmptyState()),
                ],
              ),
            ),
          );
        },
      );
    }

    return WispSingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RepaintBoundary(
            child: _NowPlayingCard(showHoverControls: showHoverControls),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (state.hasTrack) ...const [
                  RepaintBoundary(child: _LyricsPreviewCard()),
                  RepaintBoundary(child: _ArtistInfoCard()),
                ],
                const RepaintBoundary(child: _QueuePreviewCard()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IdleNowPlayingHeader extends StatelessWidget {
  final bool showHoverControls;

  const _IdleNowPlayingHeader({required this.showHoverControls});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            width: showHoverControls ? 28 : 0,
            child: ClipRect(
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                offset: showHoverControls
                    ? Offset.zero
                    : const Offset(-0.25, 0),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: showHoverControls ? 1 : 0,
                  alwaysIncludeSemantics: true,
                  child: IgnorePointer(
                    ignoring: !showHoverControls,
                    child: GenericIconButton(
                      tooltip: context.l10n.sidebarHide,
                      icon: Icon(
                        Symbols.right_panel_close,
                        color: colors.textPrimary,
                      ),
                      iconSize: 20,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 20,
                        maxWidth: 20,
                        minHeight: 20,
                        maxHeight: 20,
                      ),
                      onPressed: () {
                        context.read<NavigationState>().toggleRightSidebar();
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              context.l10n.sidebarNowPlaying,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RightSidebarEmptyState extends StatelessWidget {
  const _RightSidebarEmptyState();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Icon(
                  Icons.music_note_rounded,
                  size: 24,
                  color: colors.textMuted,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                context.l10n.sidebarNothingPlaying,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                context.l10n.sidebarNothingPlayingBody,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textMuted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final Widget child;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final BoxBorder? border;

  const _SectionCard({
    required this.child,
    this.backgroundColor,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 14,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final baseColor = backgroundColor ?? colors.surface;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        border: border ?? Border.all(color: colors.borderSubtle),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Container(
          color: baseColor,
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

class _NowPlayingCard extends StatefulWidget {
  final bool showHoverControls;

  const _NowPlayingCard({required this.showHoverControls});

  @override
  State<_NowPlayingCard> createState() => _NowPlayingCardState();
}

class _NowPlayingCardState extends State<_NowPlayingCard> {
  bool get showHoverControls => widget.showHoverControls;

  String? _cachedTrackId;
  String? _cachedSource;
  bool? _cachedCanUseCanvas;
  Future<String?>? _canvasFuture;
  String? _activeCanvasUrl;
  double? _canvasAspectRatio;
  bool _canvasInitFailed = false;

  void _syncCanvasUrlState(String? canvasUrl) {
    final normalized = (canvasUrl != null && canvasUrl.isNotEmpty)
        ? canvasUrl
        : null;
    if (_activeCanvasUrl != normalized) {
      _activeCanvasUrl = normalized;
      _canvasAspectRatio = null;
      _canvasInitFailed = false;
    }
  }

  void _handleCanvasAspectRatio(String url, double aspectRatio) {
    if (!mounted || _activeCanvasUrl != url) return;
    final clamped = aspectRatio.isFinite
        ? aspectRatio.clamp(0.4, 2.0)
        : (9 / 16);
    if (_canvasAspectRatio == null ||
        (_canvasAspectRatio! - clamped).abs() > 0.01) {
      setState(() {
        _canvasAspectRatio = clamped;
        _canvasInitFailed = false;
      });
    }
  }

  void _handleCanvasError(String url) {
    if (!mounted || _activeCanvasUrl != url || _canvasInitFailed) return;
    setState(() {
      _canvasInitFailed = true;
    });
  }

  Widget _buildHeaderRow(
    BuildContext context, {
    required _NowPlayingData data,
    required LibraryState libraryState,
    required GenericSong? track,
    required String headerText,
    required String? resolvedContextName,
    required bool canOpenContext,
    required Color primaryText,
  }) {
    return Row(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          width: showHoverControls ? 28 : 0,
          child: ClipRect(
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              offset: showHoverControls
                  ? Offset.zero
                  : const Offset(-0.25, 0),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: showHoverControls ? 1 : 0,
                alwaysIncludeSemantics: true,
                child: IgnorePointer(
                  ignoring: !showHoverControls,
                  child: GenericIconButton(
                    tooltip: context.l10n.sidebarHide,
                    icon: Icon(
                      Symbols.right_panel_close,
                      color: primaryText,
                    ),
                    iconSize: 20,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 20,
                      maxWidth: 20,
                      minHeight: 20,
                      maxHeight: 20,
                    ),
                    onPressed: () {
                      context.read<NavigationState>().toggleRightSidebar();
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: HoverUnderline(
            cursor: canOpenContext
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onTap: canOpenContext
                ? () => _openPlaybackContext(
                    context,
                    data.playbackContextType!,
                    data.playbackContextID!,
                    resolvedContextName,
                    source:
                        data.playbackContextSource ?? data.track?.source,
                  )
                : null,
            onSecondaryTapDown: canOpenContext
                ? (details) {
                    _showPlaybackContextMenu(
                      context,
                      data,
                      libraryState,
                      details.globalPosition,
                    );
                  }
                : null,
            builder: (isHovering) => Text(
              headerText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: primaryText,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                decoration: isHovering
                    ? TextDecoration.underline
                    : TextDecoration.none,
              ),
            ),
          ),
        ),
        AnimatedScale(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          scale: showHoverControls ? 1 : 0.85,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: showHoverControls ? 1 : 0,
            alwaysIncludeSemantics: true,
            child: IgnorePointer(
              ignoring: !showHoverControls,
              child: Builder(
                builder: (buttonContext) {
                  return GenericIconButton(
                    tooltip: context.l10n.commonMore,
                    icon: Icon(
                      context.tokens.moreIcon,
                      color: primaryText,
                    ),
                    iconSize: 18,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: track == null
                        ? null
                        : () async {
                            final overlay =
                                Overlay.of(context).context.findRenderObject()
                                    as RenderBox;
                            final box =
                                buttonContext.findRenderObject() as RenderBox?;
                            if (box == null) return;
                            final rect = Rect.fromPoints(
                              box.localToGlobal(
                                Offset.zero,
                                ancestor: overlay,
                              ),
                              box.localToGlobal(
                                box.size.bottomRight(Offset.zero),
                                ancestor: overlay,
                              ),
                            );
                            await EntityContextMenus.showTrackMenuWithCanvasToggle(
                              context,
                              track: track,
                              anchorRect: rect,
                            );
                          },
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTrackInfoRow(
    BuildContext context, {
    required GenericSong track,
    required Color primaryText,
    required Color secondaryText,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTrackTitle(
                context,
                track,
                textColor: primaryText,
              ),
              const SizedBox(height: 2),
              _buildTrackArtists(
                context,
                track,
                textColor: secondaryText,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!track.isNarration) ...[
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: showHoverControls ? 28 : 0,
                child: ClipRect(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: showHoverControls ? 1 : 0,
                    alwaysIncludeSemantics: true,
                    child: IgnorePointer(
                      ignoring: !showHoverControls,
                      child: GenericIconButton(
                        tooltip: context.l10n.commonShare,
                        icon: Icon(
                          Icons.share,
                          color: primaryText,
                        ),
                        iconSize: 18,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        onPressed: () async {
                          await EntityContextMenus.copyShareUrl(
                            context,
                            source: track.source,
                            type: 'track',
                            id: track.id,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            LikeButton(
              track: track,
              iconSize: 20,
              color: secondaryText,
              padding: const EdgeInsets.all(2),
              constraints: const BoxConstraints(
                minWidth: 28,
                minHeight: 28,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<WispAudioHandler, _NowPlayingData>(
      selector: (context, player) => _NowPlayingData(
        track: player.currentTrack,
        playbackContextName: player.playbackContext?.name,
        playbackContextType: player.playbackContext?.type,
        playbackContextID: player.playbackContext?.id,
        playbackContextSource: player.playbackContext?.source,
      ),
      builder: (context, data, child) {
        final useCanvas = context.select<PreferencesProvider, bool>(
          (prefs) => prefs.animatedCanvasEnabled,
        );
        final libraryState = context.read<LibraryState>();
        final metadataManager = context.read<MetadataManager>();
        final track = data.track;
        final resolvedContextName = _resolvePlaybackContextName(
          data,
          libraryState,
        );
        final headerText = resolvedContextName ?? context.l10n.sidebarNowPlaying;
        final canOpenContext =
            data.playbackContextID != null &&
            data.playbackContextID!.isNotEmpty &&
            (data.playbackContextType == PlaybackContextType.playlist ||
                data.playbackContextType == PlaybackContextType.album ||
                data.playbackContextType == PlaybackContextType.artist);
        final trackSource = track?.source ?? '';
        final cartridge = metadataManager.getCartridgeForSource(trackSource);
        final canUseCanvas =
            useCanvas &&
            track != null &&
            !track.isNarration &&
            !track.isEpisode &&
            cartridge != null &&
            cartridge.supports(MetadataCapability.canvas);

        if (track?.id != _cachedTrackId ||
            trackSource != _cachedSource ||
            canUseCanvas != _cachedCanUseCanvas) {
          _cachedTrackId = track?.id;
          _cachedSource = trackSource;
          _cachedCanUseCanvas = canUseCanvas;
          _activeCanvasUrl = null;
          _canvasAspectRatio = null;
          _canvasInitFailed = false;
          if (track != null && canUseCanvas) {
            _canvasFuture = metadataManager.getCanvasUrl(
              track.id,
              source: trackSource,
            );
          } else {
            _canvasFuture = null;
          }
        }

        Widget buildCard({String? canvasUrl}) {
          _syncCanvasUrlState(canvasUrl);
          final hasCanvas =
              canvasUrl != null && canvasUrl.isNotEmpty && !_canvasInitFailed;
          final colors = context.colors;
          final bottomBorder = Border(
            bottom: BorderSide(color: colors.borderSubtle),
          );

          if (hasCanvas && track != null) {
            final targetAspectRatio =
                (_canvasAspectRatio ?? (9 / 16)).clamp(0.4, 2.0);
            return Container(
              decoration: BoxDecoration(
                color: Colors.black,
                border: bottomBorder,
              ),
              child: ClipRect(
                child: TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  tween: Tween<double>(end: targetAspectRatio),
                  builder: (context, aspectRatio, _) {
                    return AspectRatio(
                      aspectRatio: aspectRatio,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _CanvasBackground(
                            url: canvasUrl,
                            onAspectRatioResolved: (ratio) =>
                                _handleCanvasAspectRatio(canvasUrl, ratio),
                            onError: () => _handleCanvasError(canvasUrl),
                          ),
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: const Alignment(0, -0.35),
                                  colors: [
                                    Colors.black.withValues(alpha: 0.58),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: const Alignment(0, 0.25),
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.65),
                                    colors.sidebar.withValues(alpha: 0.92),
                                  ],
                                  stops: const [0.0, 0.62, 1.0],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 14,
                            left: 14,
                            right: 14,
                            child: _buildHeaderRow(
                              context,
                              data: data,
                              libraryState: libraryState,
                              track: track,
                              headerText: headerText,
                              resolvedContextName: resolvedContextName,
                              canOpenContext: canOpenContext,
                              primaryText: Colors.white,
                            ),
                          ),
                          Positioned(
                            left: 14,
                            right: 14,
                            bottom: 14,
                            child: _buildTrackInfoRow(
                              context,
                              track: track,
                              primaryText: Colors.white,
                              secondaryText: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          }

          final primaryText = colors.textPrimary;
          final secondaryText = colors.textSecondary;
          return _SectionCard(
            backgroundColor: colors.sidebar,
            borderRadius: 0,
            border: bottomBorder,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeaderRow(
                  context,
                  data: data,
                  libraryState: libraryState,
                  track: track,
                  headerText: headerText,
                  resolvedContextName: resolvedContextName,
                  canOpenContext: canOpenContext,
                  primaryText: primaryText,
                ),
                const SizedBox(height: 12),
                if (track == null)
                  Text(
                    context.l10n.sidebarNothingPlaying,
                    style: TextStyle(color: secondaryText, fontSize: 13),
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(
                        aspectRatio: 1,
                        child: track.isNarration
                            ? Padding(
                                padding: const EdgeInsets.all(16),
                                child: Selector<WispAudioHandler, bool>(
                                  selector: (_, p) => p.isPlaying,
                                  builder: (_, isPlaying, _) =>
                                      DJArtworkAvatar(isSpeaking: isPlaying),
                                ),
                              )
                            : _TrackArtwork(url: track.thumbnailUrl),
                      ),
                      const SizedBox(height: 12),
                      _buildTrackInfoRow(
                        context,
                        track: track,
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      ),
                    ],
                  ),
              ],
            ),
          );
        }

        if (_canvasFuture == null) {
          return buildCard();
        }

        return FutureBuilder<String?>(
          future: _canvasFuture,
          builder: (context, snapshot) {
            final canvasUrl = snapshot.data ?? '';
            return buildCard(canvasUrl: canvasUrl);
          },
        );
      },
    );
  }

  String? _resolvePlaybackContextName(
    _NowPlayingData data,
    LibraryState libraryState,
  ) {
    final contextName = data.playbackContextName?.trim();
    if (_isUsableContextName(contextName)) {
      return contextName;
    }

    final contextType = data.playbackContextType;
    final contextId = data.playbackContextID;
    if (contextType == null || contextId == null || contextId.isEmpty) {
      return null;
    }

    switch (contextType) {
      case PlaybackContextType.playlist:
        final playlist = libraryState.playlists
            .cast<GenericPlaylist?>()
            .firstWhere((item) => item?.id == contextId, orElse: () => null);
        final title = playlist?.title.trim();
        return _isUsableContextName(title) ? title : null;
      case PlaybackContextType.album:
        final album = libraryState.albums.cast<GenericAlbum?>().firstWhere(
          (item) => item?.id == contextId,
          orElse: () => null,
        );
        final title = album?.title.trim();
        return _isUsableContextName(title) ? title : null;
      case PlaybackContextType.artist:
        final artist = libraryState.artists
            .cast<GenericSimpleArtist?>()
            .firstWhere((item) => item?.id == contextId, orElse: () => null);
        final name = artist?.name.trim();
        return _isUsableContextName(name) ? name : null;
      case PlaybackContextType.show:
        final show = libraryState.shows
            .cast<GenericShow?>()
            .firstWhere((item) => item?.id == contextId, orElse: () => null);
        final title = show?.title.trim();
        return _isUsableContextName(title) ? title : null;
      default:
        return null;
    }
  }

  bool _isUsableContextName(String? value) {
    if (value == null || value.isEmpty) {
      return false;
    }

    final normalized = value.toLowerCase();
    return normalized != 'unknown' &&
        normalized != 'unknown playlist' &&
        normalized != 'unknown album' &&
        normalized != 'unknown artist';
  }

  Widget _buildTrackTitle(
    BuildContext context,
    GenericSong track, {
    required Color textColor,
  }) {
    final album = track.album;
    final hasAlbum =
        !track.isNarration &&
        !track.isEpisode &&
        album != null &&
        album.id.isNotEmpty;
    final isClickable = hasAlbum || track.isEpisode;
    final titleText = track.displayTitle;
    final style = TextStyle(
      color: textColor,
      fontSize: 18,
      fontWeight: FontWeight.w700,
    );

    return MarqueeText(
      text: titleText,
      style: style,
      builder: (context, textStyle) => HoverUnderline(
        cursor: isClickable ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onTap: track.isEpisode
            ? () => AppNavigation.instance.openEpisode(
                  context,
                  episodeId: track.id,
                  source: track.source,
                )
            : (hasAlbum ? () => _openAlbum(context, album) : null),
        onSecondaryTapDown: (details) {
          EntityContextMenus.showTrackMenu(
            context,
            track: track,
            globalPosition: details.globalPosition,
          );
        },
        builder: (isHovering) => Text(
          titleText,
          style: textStyle.copyWith(
            decoration: isHovering && isClickable
                ? TextDecoration.underline
                : TextDecoration.none,
          ),
        ),
      ),
    );
  }

  Widget _buildTrackArtists(
    BuildContext context,
    GenericSong track, {
    required Color textColor,
  }) {
    final artists = track.artists;
    if (artists.isEmpty) return const SizedBox.shrink();

    final joinedText = artists.map((a) => a.name).join(', ');
    final style = TextStyle(
      color: textColor,
      fontSize: 13,
      fontWeight: FontWeight.w500,
    );

    if (track.isEpisode) {
      final showLabel = (track.showName?.trim().isNotEmpty ?? false)
          ? track.showName!.trim()
          : joinedText;
      final canOpenShow = track.showId != null && track.showId!.isNotEmpty;
      return HoverUnderline(
        cursor: canOpenShow ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onTap: canOpenShow
            ? () => AppNavigation.instance.openShow(
                  context,
                  showId: track.showId!,
                  source: track.source,
                )
            : null,
        builder: (isHovering) => Text(
          showLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(
            decoration: isHovering && canOpenShow
                ? TextDecoration.underline
                : TextDecoration.none,
          ),
        ),
      );
    }

    if (track.isNarration) {
      return Text(
        joinedText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    return Row(
      children: [
        TrackBadges(track: track),
        Expanded(
          child: LayoutBuilder(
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
                return MarqueeText(
                  text: joinedText,
                  style: style,
                  builder: artists.length == 1
                      ? (context, textStyle) => HoverUnderline(
                          cursor: SystemMouseCursors.click,
                          onTap: () => _openArtist(context, artists.first),
                          onSecondaryTapDown: (details) {
                            EntityContextMenus.showArtistMenu(
                              context,
                              artist: artists.first,
                              globalPosition: details.globalPosition,
                            );
                          },
                          builder: (isHovering) => Text(
                            joinedText,
                            style: textStyle.copyWith(
                              decoration: isHovering
                                  ? TextDecoration.underline
                                  : TextDecoration.none,
                            ),
                          ),
                        )
                      : null,
                );
              }

              return Wrap(
                children: [
                  for (int i = 0; i < artists.length; i++) ...[
                    HoverUnderline(
                      cursor: SystemMouseCursors.click,
                      onTap: () => _openArtist(context, artists[i]),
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
          ),
        ),
      ],
    );
  }

  void _openAlbum(BuildContext context, GenericSimpleAlbum album) {
    AppNavigation.instance.openSharedList(
      context,
      id: album.id,
      type: SharedListType.album,
      initialTitle: album.title,
      initialThumbnailUrl: album.thumbnailUrl,
      source: album.source,
    );
  }

  void _openArtist(BuildContext context, GenericSimpleArtist artist) {
    AppNavigation.instance.openArtist(
      context,
      artistId: artist.id,
      initialArtist: artist,
      source: artist.source,
    );
  }

  void _openPlaybackContext(
    BuildContext context,
    PlaybackContextType contextType,
    String contextId,
    String? contextName, {
    String? source,
  }) {
    AppNavigation.instance.openPlaybackContext(
      context,
      contextType: contextType,
      contextId: contextId,
      contextName: contextName,
      source: source,
    );
  }

  void _showPlaybackContextMenu(
    BuildContext context,
    _NowPlayingData data,
    LibraryState libraryState,
    Offset globalPosition,
  ) {
    final contextType = data.playbackContextType;
    final contextId = data.playbackContextID;
    if (contextType == null || contextId == null || contextId.isEmpty) {
      return;
    }

    if (contextType == PlaybackContextType.playlist) {
      final playlist = libraryState.playlists
          .cast<GenericPlaylist?>()
          .firstWhere((item) => item?.id == contextId, orElse: () => null);
      if (playlist != null) {
        EntityContextMenus.showPlaylistMenu(
          context,
          playlist: playlist,
          globalPosition: globalPosition,
        );
      }
      return;
    }

    if (contextType == PlaybackContextType.album) {
      final album = libraryState.albums.cast<GenericAlbum?>().firstWhere(
        (item) => item?.id == contextId,
        orElse: () => null,
      );
      if (album != null) {
        EntityContextMenus.showAlbumMenu(
          context,
          album: album,
          globalPosition: globalPosition,
        );
      }
      return;
    }

    if (contextType == PlaybackContextType.artist) {
      final artist = libraryState.artists
          .cast<GenericSimpleArtist?>()
          .firstWhere((item) => item?.id == contextId, orElse: () => null);
      if (artist != null) {
        EntityContextMenus.showArtistMenu(
          context,
          artist: artist,
          globalPosition: globalPosition,
        );
      }
    }
  }
}

class _TrackArtwork extends StatelessWidget {
  final String url;

  const _TrackArtwork({required this.url});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.expand(child: _buildImage()),
    );
  }

  Widget _buildImage() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : ArtworkSize.large.logicalSize;
        return ArtworkThumbnail(
          source: ArtworkSource.fromUrl(url),
          size: ArtworkSize.large,
          sizeOverride: size,
          borderRadius: BorderRadius.zero,
          fallbackIcon: Icons.music_note,
        );
      },
    );
  }
}

class _CanvasBackground extends StatefulWidget {
  final String url;
  final ValueChanged<double>? onAspectRatioResolved;
  final VoidCallback? onError;

  const _CanvasBackground({
    required this.url,
    this.onAspectRatioResolved,
    this.onError,
  });

  @override
  State<_CanvasBackground> createState() => _CanvasBackgroundState();
}

class _CanvasBackgroundState extends State<_CanvasBackground> {
  VideoPlayerController? _controller;
  bool _initFailed = false;
  bool? _lastShouldPlay;

  // Whether the "freeze while unfocused" behavior is turned on for this
  // widget, per the user's preference. Kept in sync from build().
  bool _freezeWhenUnfocused = false;
  int _initGeneration = 0;

  @override
  void initState() {
    super.initState();
    _initialize();
    AppFocusService.instance.isFocused.addListener(_handleFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _CanvasBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _disposeController();
      _initialize();
    }
  }

  @override
  void dispose() {
    AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
    _disposeController();
    super.dispose();
  }

  void _handleFocusChanged() {
    // Re-evaluate play/pause immediately: no need to wait for a rebuild
    // driven by the playback provider to freeze/resume this animated canvas.
    final controller = _controller;
    if (!mounted || controller == null || !controller.value.isInitialized) {
      return;
    }
    final shouldPlay =
        context.read<PlaybackCoordinator>().effectiveIsPlaying &&
        (!_freezeWhenUnfocused || AppFocusService.instance.isFocused.value);
    _syncPlayback(controller, shouldPlay);
  }

  Future<void> _initialize() async {
    final generation = ++_initGeneration;
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: !Platform.isIOS),
    );
    try {
      _initFailed = false;
      await controller.initialize();
      if (!mounted || generation != _initGeneration) {
        unawaited(controller.dispose());
        return;
      }
      await controller.setLooping(true);
      await controller.setVolume(0);
      if (!mounted || generation != _initGeneration) {
        unawaited(controller.dispose());
        return;
      }
      _controller = controller;
      final size = controller.value.size;
      if (size.width > 0 && size.height > 0) {
        widget.onAspectRatioResolved?.call(size.width / size.height);
      } else if (controller.value.aspectRatio > 0) {
        widget.onAspectRatioResolved?.call(controller.value.aspectRatio);
      }
      final shouldPlay =
          context.read<PlaybackCoordinator>().effectiveIsPlaying &&
          (!_freezeWhenUnfocused || AppFocusService.instance.isFocused.value);
      _lastShouldPlay = shouldPlay;
      if (shouldPlay) {
        await controller.play();
        if (!mounted || generation != _initGeneration) {
          return;
        }
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (identical(_controller, controller)) {
        _controller = null;
        _lastShouldPlay = null;
      }
      unawaited(controller.dispose());
      if (mounted && generation == _initGeneration) {
        _initFailed = true;
        widget.onError?.call();
        setState(() {});
      }
    }
  }

  void _disposeController() {
    _initGeneration++;
    final controller = _controller;
    _controller = null;
    _lastShouldPlay = null;
    if (controller != null) {
      unawaited(controller.dispose());
    }
  }

  void _syncPlayback(VideoPlayerController controller, bool shouldPlay) {
    if (_lastShouldPlay == shouldPlay) return;
    _lastShouldPlay = shouldPlay;
    unawaited(_setPlayback(controller, shouldPlay));
  }

  Future<void> _setPlayback(
    VideoPlayerController controller,
    bool shouldPlay,
  ) async {
    try {
      if (shouldPlay) {
        if (!controller.value.isPlaying) {
          await controller.play();
        }
      } else {
        await controller.pause();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final effectiveIsPlaying = context.select<PlaybackCoordinator, bool>(
      (coordinator) => coordinator.effectiveIsPlaying,
    );
    final freezeWhenUnfocused = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.pausedBackgroundWidgetsEnabled.contains(
        PausedBackgroundWidget.animatedCanvasSidebar,
      ),
    );
    _freezeWhenUnfocused = freezeWhenUnfocused;
    // Freeze this animated canvas (stop decoding/painting video frames)
    // whenever the app/window is unfocused and the user has enabled that
    // behavior for it, regardless of playback state.
    final shouldPlay =
        effectiveIsPlaying &&
        (!freezeWhenUnfocused || AppFocusService.instance.isFocused.value);
    final controller = _controller;
    if (_initFailed || controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }

    _syncPlayback(controller, shouldPlay);

    return RepaintBoundary(
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }
}

class _ShowInfoCard extends StatelessWidget {
  final GenericSong track;

  const _ShowInfoCard({required this.track});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final showTitle = (track.showName?.trim().isNotEmpty ?? false)
        ? track.showName!.trim()
        : (track.artists.isNotEmpty
            ? track.artists.first.name
            : context.l10n.commonPodcast);
    final canOpenShow = track.showId != null && track.showId!.isNotEmpty;

    return _SectionCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.sidebarAboutShow,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: ArtworkThumbnail(
                    source: ArtworkSource.fromUrl(track.thumbnailUrl),
                    size: ArtworkSize.small,
                    fit: BoxFit.cover,
                    placeholder: ColoredBox(
                      color: colors.surfaceSubtle,
                      child: Icon(
                        Icons.podcasts_rounded,
                        color: colors.textMuted,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      showTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.l10n.commonPodcast,
                      style: TextStyle(
                        color: colors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (track.description != null &&
              track.description!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              TextParser.decodeHtmlEntities(
                track.description!,
              ).replaceAll('\n', ' ').trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (canOpenShow)
                OutlinedButton(
                  onPressed: () => AppNavigation.instance.openShow(
                    context,
                    showId: track.showId!,
                    source: track.source,
                  ),
                  child: Text(context.l10n.sidebarOpenShow),
                ),
              TextButton(
                onPressed: () => AppNavigation.instance.openEpisode(
                  context,
                  episodeId: track.id,
                  source: track.source,
                ),
                child: Text(context.l10n.sidebarEpisodeTranscript),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArtistInfoCard extends StatefulWidget {
  const _ArtistInfoCard();

  @override
  State<_ArtistInfoCard> createState() => _ArtistInfoCardState();
}

class _ArtistInfoCardState extends State<_ArtistInfoCard> {
  Future<GenericArtist?>? _artistFuture;
  String? _artistId;
  String? _trackId;
  bool _wasAuthenticated = false;

  @override
  Widget build(BuildContext context) {
    return Selector2<WispAudioHandler, MetadataManager, (GenericSong?, bool)>(
      selector: (context, player, metadata) =>
          (player.currentTrack, metadata.isAuthenticated),
      builder: (context, data, child) {
        final (track, isAuthenticated) = data;
        if (track?.isNarration == true) {
          return const SizedBox.shrink();
        }
        if (track?.isEpisode == true) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _ShowInfoCard(track: track!),
          );
        }
        final metadata = context.read<MetadataManager>();
        final artist = track?.artists.isNotEmpty == true
            ? track!.artists.first
            : null;
        final hasResolvableArtist = artist != null && artist.id.trim().isNotEmpty;

        if (!hasResolvableArtist) {
          _artistId = null;
          _trackId = track?.id;
          _artistFuture = null;
        }

        final shouldRefetch =
            hasResolvableArtist &&
            (artist.id != _artistId ||
                track?.id != _trackId ||
                (isAuthenticated && !_wasAuthenticated));

        if (shouldRefetch) {
          _artistId = artist.id;
          _trackId = track?.id;
          _artistFuture = _loadArtist(metadata, artist, track?.id ?? '');
        }

        _wasAuthenticated = isAuthenticated;

        if (!hasResolvableArtist) {
          return const SizedBox.shrink();
        }

        return FutureBuilder<GenericArtist?>(
          future: _artistFuture,
          builder: (context, snapshot) {
            final data = snapshot.data;
            final colors = context.colors;
            final isLoading =
                snapshot.connectionState == ConnectionState.waiting ||
                snapshot.connectionState == ConnectionState.active;
            final imageUrl = data?.thumbnailUrl.isNotEmpty == true
                ? data!.thumbnailUrl
                : artist.thumbnailUrl;

            return Column(
              children: [
                _SectionCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(14),
                            ),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: ArtworkThumbnail(
                                source: ArtworkSource.fromUrl(imageUrl),
                                size: ArtworkSize.large,
                                width: double.infinity,
                                height: double.infinity,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(14),
                                ),
                                errorWidget: Container(
                                  color: colors.artworkPlaceholder,
                                ),
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(14),
                                ),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.center,
                                  colors: [
                                    Colors.black.withValues(
                                      alpha: imageUrl.isEmpty ? 0.62 : 0.45,
                                    ),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 12,
                            top: 12,
                            child: Text(
                              context.l10n.sidebarAboutArtist,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            HoverUnderline(
                              onTap: () => _openArtist(data, artist),
                              onSecondaryTapDown: (details) {
                                final menuArtist = data != null
                                    ? GenericSimpleArtist(
                                        id: data.id,
                                        source: data.source,
                                        name: data.name,
                                        thumbnailUrl: data.thumbnailUrl,
                                      )
                                    : artist;
                                EntityContextMenus.showArtistMenu(
                                  context,
                                  artist: menuArtist,
                                  globalPosition: details.globalPosition,
                                );
                              },
                              builder: (isHovering) => Text(
                                data?.name ?? artist.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  decoration: isHovering
                                      ? TextDecoration.underline
                                      : TextDecoration.none,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isLoading
                                  ? context.l10n.sidebarLoadingArtist
                                  : data == null
                                  ? context.l10n.sidebarArtistUnavailable
                                  : data.monthlyListeners != null
                                  ? context.l10n.commonMonthlyListeners(
                                      formatLocalizedNumber(
                                        data.monthlyListeners!,
                                        localeTag: Localizations.maybeLocaleOf(
                                          context,
                                        )?.toLanguageTag(),
                                      ),
                                    )
                                  : context.l10n.commonFollowerCount(
                                      data.followers,
                                      formatLocalizedNumber(
                                        data.followers,
                                        localeTag: Localizations.maybeLocaleOf(
                                          context,
                                        )?.toLanguageTag(),
                                      ),
                                    ),
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                            if (data != null) ...[
                              if (data.description != null) ...[
                                const SizedBox(height: 6),
                                buildParsedText(
                                  context,
                                  data.description!,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colors.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            );
          },
        );
      },
    );
  }

  Future<GenericArtist?> _loadArtist(
    MetadataManager metadata,
    GenericSimpleArtist artist,
    String trackId,
  ) async {
    try {
      if (!metadata.isAuthenticated) {
        await metadata.checkAuthState();
      }
      if (!metadata.isAuthenticated) {
        return null;
      }
      if (trackId.isEmpty) {
        return await metadata.getArtistInfo(artist.id, source: artist.source);
      }
      return await metadata.getNpvArtistInfo(
        artist.id,
        trackId,
        source: artist.source,
      );
    } catch (_) {
      throw Exception('Failed to load artist info');
    }
  }

  void _openArtist(GenericArtist? data, GenericSimpleArtist fallback) {
    final artist = data == null
        ? fallback
        : GenericSimpleArtist(
            id: data.id,
            source: data.source,
            name: data.name,
            thumbnailUrl: data.thumbnailUrl,
          );

    AppNavigation.instance.openArtist(
      context,
      artistId: artist.id,
      initialArtist: artist,
      source: artist.source,
    );
  }
}

Color _tintedDominantColor(Color color, {double blend = 0.4}) {
  final hsl = HSLColor.fromColor(color);
  final overlay = hsl
      .withLightness(0.22)
      .withSaturation((hsl.saturation * 0.85).clamp(0.0, 1.0))
      .toColor();
  return Color.lerp(color, overlay, blend) ?? color;
}

class _LyricsPreviewCard extends StatefulWidget {
  const _LyricsPreviewCard();

  @override
  State<_LyricsPreviewCard> createState() => _LyricsPreviewCardState();
}

class _LyricsPreviewCardState extends State<_LyricsPreviewCard> {
  final ValueNotifier<bool> _hoveringNotifier = ValueNotifier<bool>(false);
  LyricsResult? _cachedLyricsRef;
  List<LyricsLine> _cachedNonEmptyLines = const [];
  String? _lastDelayTrackId;

  @override
  void dispose() {
    _hoveringNotifier.dispose();
    super.dispose();
  }

  List<LyricsLine> _getNonEmptyLines(LyricsResult lyrics) {
    if (!identical(_cachedLyricsRef, lyrics)) {
      _cachedLyricsRef = lyrics;
      _cachedNonEmptyLines = nonEmptyLyricsLines(lyrics.lines);
    }
    return _cachedNonEmptyLines;
  }

  ({int startIndex, Set<int> relativeActiveIndices}) _resolveWindow(
    LyricsResult lyrics,
    List<LyricsLine> lines,
    Duration pos,
    double delaySeconds,
  ) {
    if (lines.isEmpty || lyrics.syncMode == LyricsSyncMode.unsynced) {
      return (startIndex: 0, relativeActiveIndices: const <int>{});
    }
    final delayMs = (delaySeconds * 1000).round();
    final effectivePosition = pos.inMilliseconds - delayMs < 0
        ? 0
        : pos.inMilliseconds - delayMs;
    final timing = resolveSyncedLyricsTiming(lines, effectivePosition);
    final startIndex = timing.activeIndices.isNotEmpty
        ? timing.activeIndices.first
        : (timing.activeIndex >= 0
              ? timing.activeIndex
              : (timing.nextIndex ?? timing.previousIndex ?? 0));
    final relativeActive = <int>{};
    for (final idx in timing.activeIndices) {
      final rel = idx - startIndex;
      if (rel >= 0 && rel < 3) {
        relativeActive.add(rel);
      }
    }
    if (relativeActive.isEmpty && timing.activeIndex >= startIndex) {
      final rel = timing.activeIndex - startIndex;
      if (rel >= 0 && rel < 3) {
        relativeActive.add(rel);
      }
    }
    return (startIndex: startIndex, relativeActiveIndices: relativeActive);
  }

  @override
  Widget build(BuildContext context) {
    final track = context.select<WispAudioHandler, GenericSong?>(
      (p) => p.currentTrack,
    );
    final colors = context.colors;

    if (track == null || track.isNarration || track.isEpisode) {
      return const SizedBox.shrink();
    }

    final primary = Theme.of(context).colorScheme.primary;
    final bgColor = colors.isDark
        ? _tintedDominantColor(primary)
        : (Color.lerp(colors.surface, primary, 0.18) ?? colors.surface);
    final fgPrimary = colors.onColor(bgColor);
    final fgSecondary = fgPrimary.withValues(alpha: 0.72);
    final btnColor = primary;

    return Selector<
      LyricsCartridge,
      (LyricsFetchState, LyricsFetchState, double)
    >(
      selector: (_, c) => (
        c.getState(track, LyricsSyncMode.word),
        c.getState(track, LyricsSyncMode.line),
        c.getDelaySecondsCached(track.id),
      ),
      builder: (context, _, child) {
        final lyricsCartridge = context.read<LyricsCartridge>();
        final wordState = lyricsCartridge.getState(track, LyricsSyncMode.word);
        final lineState = lyricsCartridge.getState(track, LyricsSyncMode.line);
        if (!wordState.isLoading &&
            wordState.lyrics == null &&
            wordState.error == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            lyricsCartridge.ensureLyrics(track, LyricsSyncMode.word);
          });
        }

        if (_lastDelayTrackId != track.id) {
          _lastDelayTrackId = track.id;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            lyricsCartridge.ensureDelayLoaded(track.id);
          });
        }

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
            lyricsCartridge.ensureLyrics(track, LyricsSyncMode.line);
          });
        }

        final isLoading =
            wordState.isLoading ||
            (wordState.lyrics == null && lineState.isLoading);
        final nonEmptyLines = lyrics == null
            ? const <LyricsLine>[]
            : _getNonEmptyLines(lyrics);
        if (!isLoading && (lyrics == null || nonEmptyLines.isEmpty)) {
          return const SizedBox.shrink();
        }

        final freezeWhenUnfocused = context.select<PreferencesProvider, bool>(
          (prefs) => prefs.pausedBackgroundWidgetsEnabled.contains(
            PausedBackgroundWidget.lyricsPreview,
          ),
        );
        final coordinator = context.read<PlaybackCoordinator>();

        return Column(
          children: [
            MouseRegion(
              onEnter: (_) => _hoveringNotifier.value = true,
              onExit: (_) => _hoveringNotifier.value = false,
              child: _SectionCard(
                backgroundColor: bgColor,
                child: SizedBox(
                  width: double.infinity,
                  child: Stack(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.l10n.sidebarLyricsPreview,
                            style: TextStyle(
                              color: fgPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (isLoading && lyrics == null)
                            Text(
                              context.l10n.sidebarLoadingLyrics,
                              style: TextStyle(
                                color: fgSecondary,
                                fontSize: 13,
                              ),
                            )
                          else
                            RepaintBoundary(
                              child: Selector<LyricsCartridge, double>(
                                selector: (context, p) =>
                                    p.getDelaySecondsCached(track.id),
                                builder: (context, delaySeconds, _) {
                                  return _SidebarLyricsPreviewBody(
                                    positionListenable:
                                        coordinator.effectivePositionListenable,
                                    lyrics: lyrics!,
                                    nonEmptyLines: nonEmptyLines,
                                    delaySeconds: delaySeconds,
                                    trackId: track.id,
                                    fgPrimary: fgPrimary,
                                    freezeWhenUnfocused: freezeWhenUnfocused,
                                    resolveWindow: _resolveWindow,
                                  );
                                },
                              ),
                            ),
                          const SizedBox(height: 10),
                          Text(
                            lyrics == null
                                ? ''
                                : context.l10n.sidebarLyricsProvidedBy(
                                    lyrics.cartridgeLabel,
                                  ),
                            style: TextStyle(color: fgSecondary, fontSize: 11),
                          ),
                        ],
                      ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _hoveringNotifier,
                          builder: (context, hovering, child) =>
                              AnimatedOpacity(
                                duration: const Duration(milliseconds: 160),
                                opacity: (hovering && lyrics != null)
                                    ? 1.0
                                    : 0.0,
                                child: IgnorePointer(
                                  ignoring: !hovering || lyrics == null,
                                  child: child,
                                ),
                              ),
                          child: SizedBox(
                            width: 38,
                            height: 38,
                            child: GenericIconButton.filled(
                                mouseCursor: SystemMouseCursors.click,
                                backgroundColor: btnColor,
                                color: Theme.of(context).colorScheme.onPrimary,
                                minimumSize: const Size(38, 38),
                                borderRadius: BorderRadius.circular(19),
                                padding: EdgeInsets.zero,
                                onPressed: lyrics == null
                                    ? null
                                    : () {
                                        _openLyrics(context);
                                      },
                                icon: const Icon(
                                  Icons.lyrics_outlined,
                                  size: 18,
                                ),
                              ),
                            ),
                          ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }

  void _openLyrics(BuildContext context) {
    AppNavigation.instance.openLyrics();
  }
}

class _SidebarLyricsPreviewBody extends StatefulWidget {
  final ValueListenable<Duration> positionListenable;
  final LyricsResult lyrics;
  final List<LyricsLine> nonEmptyLines;
  final double delaySeconds;
  final String trackId;
  final Color fgPrimary;
  final bool freezeWhenUnfocused;
  final ({int startIndex, Set<int> relativeActiveIndices}) Function(
    LyricsResult lyrics,
    List<LyricsLine> lines,
    Duration pos,
    double delaySeconds,
  ) resolveWindow;

  const _SidebarLyricsPreviewBody({
    required this.positionListenable,
    required this.lyrics,
    required this.nonEmptyLines,
    required this.delaySeconds,
    required this.trackId,
    required this.fgPrimary,
    required this.freezeWhenUnfocused,
    required this.resolveWindow,
  });

  @override
  State<_SidebarLyricsPreviewBody> createState() =>
      _SidebarLyricsPreviewBodyState();
}

class _SidebarLyricsPreviewBodyState extends State<_SidebarLyricsPreviewBody> {
  late ({int startIndex, Set<int> relativeActiveIndices}) _window;

  ({int startIndex, Set<int> relativeActiveIndices}) _computeWindow() {
    return widget.resolveWindow(
      widget.lyrics,
      widget.nonEmptyLines,
      widget.positionListenable.value,
      widget.delaySeconds,
    );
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
    widget.positionListenable.addListener(_onPositionTick);
  }

  @override
  void didUpdateWidget(covariant _SidebarLyricsPreviewBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionListenable != widget.positionListenable) {
      oldWidget.positionListenable.removeListener(_onPositionTick);
      widget.positionListenable.addListener(_onPositionTick);
    }
    _window = _computeWindow();
  }

  @override
  void dispose() {
    widget.positionListenable.removeListener(_onPositionTick);
    super.dispose();
  }

  void _onPositionTick() {
    if (widget.freezeWhenUnfocused && !AppFocusService.instance.isFocused.value) {
      return;
    }
    final next = _computeWindow();
    if (!_sameWindow(next, _window) && mounted) {
      setState(() => _window = next);
    }
  }

  Widget _buildPreview(({int startIndex, Set<int> relativeActiveIndices}) win) {
    final isSynced = widget.lyrics.syncMode != LyricsSyncMode.unsynced;
    final previewLines = !isSynced
        ? widget.nonEmptyLines.take(3).toList()
        : widget.nonEmptyLines.skip(win.startIndex).take(3).toList();
    return AnimatedLyricsPreviewList(
      lines: previewLines,
      resetKey: widget.trackId,
      activeIndices: isSynced ? win.relativeActiveIndices : null,
      isSynced: isSynced,
      activeWordColor: widget.fgPrimary,
      inactiveWordColor: widget.fgPrimary.withValues(alpha: 0.45),
      textStyle: TextStyle(
        color: widget.fgPrimary,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      pauseWhenUnfocused: widget.freezeWhenUnfocused,
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefState = context.select<
      PreferencesProvider,
      ({BackgroundWidgetBehavior behavior, bool throttleFocused, int fps})
    >(
      (prefs) => (
        behavior: prefs.backgroundWidgetBehavior,
        throttleFocused: prefs.throttleFocusedPlaybackAnimations,
        fps: prefs.throttledAnimationFps,
      ),
    );
    if (widget.freezeWhenUnfocused || prefState.throttleFocused) {
      return FocusFreezeBuilder<
        ({int startIndex, Set<int> relativeActiveIndices})
      >(
        value: _window,
        freezeWhenUnfocused: widget.freezeWhenUnfocused,
        throttledFps: prefState.behavior == BackgroundWidgetBehavior.throttle
            ? prefState.fps
            : null,
        throttleWhenFocused: prefState.throttleFocused,
        focusedThrottledFps: prefState.throttleFocused ? prefState.fps : null,
        builder: (context, frozenWin) => _buildPreview(frozenWin),
      );
    }
    return _buildPreview(_window);
  }
}

class _QueuePreviewCard extends StatefulWidget {
  const _QueuePreviewCard();

  @override
  State<_QueuePreviewCard> createState() => _QueuePreviewCardState();
}

class _QueuePreviewCardState extends State<_QueuePreviewCard> {
  final ValueNotifier<bool> _hoveringNotifier = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _hoveringNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Selector<WispAudioHandler, _QueuePreviewData>(
      selector: (context, player) {
        final queue = player.queueTracks;
        final currentIndex = player.currentIndex;
        final upcoming = <(int, GenericSong)>[];
        if (currentIndex + 1 < queue.length) {
          final end = (currentIndex + 5 < queue.length)
              ? currentIndex + 5
              : queue.length;
          for (var i = currentIndex + 1; i < end; i++) {
            upcoming.add((i, queue[i]));
          }
        }
        return _QueuePreviewData(
          queueLength: queue.length,
          currentIndex: currentIndex,
          currentTrackId: player.currentTrack?.id,
          upcoming: upcoming,
        );
      },
      builder: (context, data, child) {
        final upcoming = data.upcoming;

        final btnColor = Theme.of(context).colorScheme.primary;

        return MouseRegion(
          onEnter: (_) => _hoveringNotifier.value = true,
          onExit: (_) => _hoveringNotifier.value = false,
          child: _SectionCard(
            child: SizedBox(
              width: double.infinity,
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.sidebarUpNext,
                        style: TextStyle(
                          color: context.colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (upcoming.isEmpty)
                        Text(
                          context.l10n.sidebarQueueEmpty,
                          style: TextStyle(
                            color: context.colors.textMuted,
                            fontSize: 13,
                          ),
                        )
                      else
                        Column(
                          children: upcoming.expand((entry) {
                            final (index, track) = entry;
                            return [
                              if (index > data.currentIndex + 1)
                                const SizedBox(height: 4),
                              RepaintBoundary(
                                child: TrackRow(
                                  track: track,
                                  height: 40,
                                  padding: EdgeInsets.zero,
                                  playIconLocation: PlayIconLocation.art,
                                  onTap: () {
                                    context
                                        .read<PlaybackCoordinator>()
                                        .playQueueIndex(index);
                                  },
                                  onPlayPause: null,
                                  onSecondaryTapDown: (details) {
                                    EntityContextMenus.showTrackMenu(
                                      context,
                                      track: track,
                                      globalPosition: details.globalPosition,
                                    );
                                  },
                                  onLongPress: () {
                                    EntityContextMenus.showTrackMenu(
                                      context,
                                      track: track,
                                    );
                                  },
                                ),
                              ),
                            ];
                          }).toList(),
                        ),
                    ],
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _hoveringNotifier,
                      builder: (context, hovering, child) => AnimatedOpacity(
                        duration: const Duration(milliseconds: 160),
                        opacity: (hovering && upcoming.isNotEmpty) ? 1.0 : 0.0,
                        child: IgnorePointer(
                          ignoring: !hovering || upcoming.isEmpty,
                          child: child,
                        ),
                      ),
                      child: SizedBox(
                        width: 38,
                        height: 38,
                        child: GenericIconButton.filled(
                            mouseCursor: SystemMouseCursors.click,
                            backgroundColor: btnColor,
                            color: Theme.of(context).colorScheme.onPrimary,
                            minimumSize: const Size(38, 38),
                            borderRadius: BorderRadius.circular(19),
                            padding: EdgeInsets.zero,
                            onPressed: upcoming.isEmpty
                                ? null
                                : () => _openQueue(),
                            icon: const Icon(Icons.queue_music, size: 18),
                          ),
                        ),
                      ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openQueue() {
    AppNavigation.instance.openQueue();
  }
}

class _NowPlayingData {
  final GenericSong? track;
  final String? playbackContextName;
  final PlaybackContextType? playbackContextType;
  final String? playbackContextID;
  final String? playbackContextSource;

  const _NowPlayingData({
    required this.track,
    required this.playbackContextName,
    required this.playbackContextType,
    required this.playbackContextID,
    this.playbackContextSource,
  });

  @override
  bool operator ==(Object other) =>
      other is _NowPlayingData &&
      WispAudioHandler.isSameSongDisplay(other.track, track) &&
      other.playbackContextName == playbackContextName &&
      other.playbackContextType == playbackContextType &&
      other.playbackContextID == playbackContextID &&
      other.playbackContextSource == playbackContextSource;

  @override
  int get hashCode => Object.hash(
    track?.id,
    track?.title,
    track?.thumbnailUrl,
    track?.artists.length,
    playbackContextName,
    playbackContextType,
    playbackContextID,
    playbackContextSource,
  );
}

class _QueuePreviewData {
  final int queueLength;
  final int currentIndex;
  final String? currentTrackId;
  final List<(int, GenericSong)> upcoming;

  const _QueuePreviewData({
    required this.queueLength,
    required this.currentIndex,
    required this.currentTrackId,
    required this.upcoming,
  });

  static bool _sameUpcoming(
    List<(int, GenericSong)> a,
    List<(int, GenericSong)> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].$1 != b[i].$1 ||
          !WispAudioHandler.isSameSongDisplay(a[i].$2, b[i].$2)) {
        return false;
      }
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is _QueuePreviewData &&
      other.queueLength == queueLength &&
      other.currentIndex == currentIndex &&
      other.currentTrackId == currentTrackId &&
      _sameUpcoming(other.upcoming, upcoming);

  @override
  int get hashCode => Object.hash(
    queueLength,
    currentIndex,
    currentTrackId,
    Object.hashAll(
      upcoming.map(
        (e) => Object.hash(
          e.$1,
          e.$2.id,
          e.$2.title,
          e.$2.thumbnailUrl,
          e.$2.artists.length,
          e.$2.artists.map((a) => a.name).join(','),
        ),
      ),
    ),
  );
}
