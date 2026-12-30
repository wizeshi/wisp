// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart' hide RepeatMode;
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';

import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/display/hover_underline.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'desktop_list_layout_metrics.dart';
import '../widgets/album_footer_info.dart';
import '../view.dart'
    show
        SharedListType,
        ListSortMethod,
        formatListTrackCount,
        formatListTotalDuration;

class DesktopAppleMusicListView extends StatefulWidget {
  final String id;
  final SharedListType type;
  final String title;
  final String? subtitle;
  final List<GenericSimpleArtist>? subtitleArtists;
  final GenericSimpleUser? subtitleUser;
  final String imageUrl;
  final String? subtitleImageUrl;
  final String? description;
  final DateTime? releaseDate;
  final String? releaseDatePrecision;
  final String? label;
  final List<String> copyrights;
  final int totalTracks;
  final int totalDurationSecs;
  final bool isLiked;
  final bool? showLikeButton;
  final bool isLoading;
  final PlaybackContext viewContext;
  final PlaybackContext? recommendationsViewContext;

  final List<GenericSong> songs;
  final List<DateTime?>? datesAdded;
  final List<int> sortedIndices;

  final ListSortMethod sortMethod;
  final bool sortAscending;
  final bool pendingShuffle;
  final RepeatMode pendingRepeatMode;

  final bool showRecommendations;
  final List<GenericSong> recommendedSongs;
  final bool isLoadingRecommendations;
  final Set<String> addingRecommendationTrackIDs;
  final Set<String> addedRecommendationTrackIDs;
  final Set<int> selectedTrackIndices;
  final ValueChanged<int>? onTrackTap;
  final void Function(BuildContext context, GenericSong song, int sortedIndex, Offset? position)? onTrackRowContextMenu;

  final VoidCallback onPlayAll;
  final VoidCallback onShuffle;
  final VoidCallback onToggleLoop;
  final VoidCallback onDownloadAll;
  final VoidCallback onToggleLike;
  final void Function(BuildContext context, Offset? position) onContextMenu;
  final void Function(int sortedIndex) onPlayTrack;
  final void Function(GenericSong song) onTrackToggleLike;
  final void Function(BuildContext context, GenericSong song, Offset? position)
  onTrackContextMenu;
  final void Function(ListSortMethod method) onSort;
  final ValueChanged<String> onSearchQueryChanged;
  final void Function(GenericSimpleAlbum? album)? onOpenAlbum;
  final void Function(GenericSimpleArtist artist)? onOpenArtist;
  final void Function(GenericSong song) onAddRecommendedTrack;
  final void Function(GenericSong song)? onPlayRecommendedTrack;
  final VoidCallback onRefreshRecommendations;
  final void Function(GenericSimpleUser user)? onOpenUser;
  final ScrollController scrollController;

  const DesktopAppleMusicListView({
    super.key,
    required this.id,
    required this.type,
    required this.title,
    this.subtitle,
    this.subtitleUser,
    this.subtitleArtists,
    required this.imageUrl,
    this.subtitleImageUrl,
    this.description,
    this.releaseDate,
    this.releaseDatePrecision,
    this.label,
    this.copyrights = const [],
    required this.totalTracks,
    required this.totalDurationSecs,
    required this.isLiked,
    this.showLikeButton,
    required this.isLoading,
    required this.viewContext,
    this.recommendationsViewContext,
    required this.songs,
    this.datesAdded,
    required this.sortedIndices,
    required this.sortMethod,
    required this.sortAscending,
    this.pendingShuffle = false,
    this.pendingRepeatMode = RepeatMode.off,
    required this.showRecommendations,
    required this.recommendedSongs,
    required this.isLoadingRecommendations,
    required this.addingRecommendationTrackIDs,
    required this.addedRecommendationTrackIDs,
    required this.onPlayAll,
    required this.onShuffle,
    required this.onToggleLoop,
    required this.onDownloadAll,
    required this.onToggleLike,
    required this.onContextMenu,
    required this.onPlayTrack,
    required this.onTrackToggleLike,
    required this.onTrackContextMenu,
    this.selectedTrackIndices = const {},
    this.onTrackTap,
    this.onTrackRowContextMenu,
    required this.onSort,
    required this.onSearchQueryChanged,
    this.onOpenAlbum,
    this.onOpenArtist,
    required this.onAddRecommendedTrack,
    this.onPlayRecommendedTrack,
    required this.onRefreshRecommendations,
    this.onOpenUser,
    required this.scrollController,
  });

  @override
  State<DesktopAppleMusicListView> createState() =>
      _DesktopAppleMusicListViewState();
}

class _DesktopAppleMusicListViewState extends State<DesktopAppleMusicListView> {
  static const double _stickyThreshold = 240.0;

  bool _searchExpanded = false;
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<bool> _showStickyBarNotifier = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant DesktopAppleMusicListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onScroll);
      widget.scrollController.addListener(_onScroll);
      _onScroll();
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    _searchController.dispose();
    _showStickyBarNotifier.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!widget.scrollController.hasClients) return;
    final shouldShow = widget.scrollController.offset > _stickyThreshold;
    if (shouldShow != _showStickyBarNotifier.value) {
      _showStickyBarNotifier.value = shouldShow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLikedPlaylist =
        widget.type == SharedListType.playlist &&
        isLikedSongsPlaylistId(widget.id);

    return SafeArea(
      bottom: false,
      child: Stack(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final metrics = DesktopListLayoutMetrics.fromPane(
                paneWidth: constraints.maxWidth,
                title: widget.title,
                isPlaylist: widget.type == SharedListType.playlist,
                hasDatesAdded: widget.datesAdded != null,
                minArtworkSize: 128,
                maxArtworkSize: 224,
                minPadding: 16,
                maxPadding: 32,
                baseMaxTitleSize: 52,
                minTitleSize: 24,
                titleWeight: FontWeight.w700,
                titleLineHeight: 0.98,
              );
              final hPad = metrics.horizontalPadding;
              final availableWidth = metrics.availableWidth;

              return WispSmoothScroll(
                controller: widget.scrollController,
                builder: (context, controller, physics) => CustomScrollView(
                  key: PageStorageKey(
                    'apple_desktop_${widget.type}_${widget.id}',
                  ),
                  controller: controller,
                  physics: physics,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 16),
                        child: _buildHeader(context, isLikedPlaylist, metrics),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          children: [
                            _buildTableHeader(context, availableWidth, metrics),
                            const SizedBox(height: 6),
                            Divider(
                              height: 1,
                              color: context.colors.borderSubtle,
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      sliver: _buildSongList(availableWidth, metrics),
                    ),
                    if (widget.type == SharedListType.album)
                      SliverToBoxAdapter(
                        child: AlbumFooterInfo(
                          releaseDate: widget.releaseDate,
                          releaseDatePrecision: widget.releaseDatePrecision,
                          label: widget.label,
                          copyrights: widget.copyrights,
                          padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 32),
                        ),
                      ),
                    if (widget.showRecommendations)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(hPad, 24, hPad, 24),
                        sliver: SliverToBoxAdapter(
                          child: _buildRecommendations(context, metrics),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: RepaintBoundary(child: _buildStickyBar(context)),
          ),
        ],
      ),
    );
  }

  Widget _buildStickyBar(BuildContext context) {
    final colors = context.colors;
    return ValueListenableBuilder<bool>(
      valueListenable: _showStickyBarNotifier,
      builder: (context, showStickyBar, _) {
        return IgnorePointer(
          ignoring: !showStickyBar,
          child: AnimatedSlide(
            offset: showStickyBar ? Offset.zero : const Offset(0, -1),
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: showStickyBar ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 140),
              child: Container(
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 32),
                decoration: BoxDecoration(
                  color: colors.chrome.withValues(alpha: 0.94),
                  border: Border(
                    bottom: BorderSide(color: colors.borderSubtle),
                  ),
                ),
                child: Row(
                  children: [
                    Selector<WispAudioHandler, bool>(
                      selector: (context, player) =>
                          player.isPlaying &&
                          player.currentTrack != null &&
                          player.playbackContext?.matches(widget.viewContext) ==
                              true,
                      builder: (context, isPlayingList, _) {
                        return GenericIconButton.filled(
                          onPressed: widget.isLoading ? null : widget.onPlayAll,
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .primary,
                          minimumSize: const Size(36, 36),
                          padding: EdgeInsets.zero,
                          borderRadius: BorderRadius.circular(18),
                          icon: Icon(
                            isPlayingList
                                ? context.tokens.pauseIcon
                                : context.tokens.playIcon,
                            size: 18,
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildInlineSearchControl(
    BuildContext context, {
    required double maxExpandedWidth,
  }) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      width: _searchExpanded ? maxExpandedWidth : 40,
      height: 36,
      child: _searchExpanded
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: colors.inputFill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.centerRight,
                  minWidth: maxExpandedWidth,
                  maxWidth: maxExpandedWidth,
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      Icon(
                        CupertinoIcons.search,
                        size: 16,
                        color: colors.textMuted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          autofocus: true,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13,
                          ),
                          decoration: InputDecoration(
                            hintText: context.l10n.listFilterInList,
                            hintStyle: TextStyle(
                              color: colors.textMuted,
                              fontSize: 13,
                            ),
                            isDense: true,
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 8,
                            ),
                          ),
                          onChanged: widget.onSearchQueryChanged,
                        ),
                      ),
                      GenericIconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        tooltip: context.l10n.listClearFilter,
                        icon: Icon(
                          CupertinoIcons.xmark_circle_fill,
                          size: 16,
                          color: colors.textMuted,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          widget.onSearchQueryChanged('');
                          setState(() => _searchExpanded = false);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            )
          : GenericIconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(
                minWidth: 40,
                minHeight: 36,
              ),
              tooltip: context.l10n.listFilterInList,
              icon: Icon(
                CupertinoIcons.search,
                color: primary,
                size: 22,
              ),
              onPressed: () => setState(() => _searchExpanded = true),
            ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    bool isLikedPlaylist,
    DesktopListLayoutMetrics metrics,
  ) {
    final colors = context.colors;
    final descriptionText = widget.description?.trim();
    final hasDescription =
        descriptionText != null && descriptionText.isNotEmpty;
    final isCompact = metrics.isCompactHeader;
    final artSize = metrics.artworkSize;
    final expandedSearchWidth = (metrics.availableWidth * 0.4)
        .clamp(120.0, 200.0)
        .toDouble();

    final playbackButtons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Selector<WispAudioHandler, bool>(
          selector: (context, player) =>
              player.isPlaying &&
              player.currentTrack != null &&
              player.playbackContext?.matches(widget.viewContext) == true,
          builder: (context, isPlayingList, _) {
            return _buildPlaybackButton(
              context,
              onPressed: widget.isLoading ? null : widget.onPlayAll,
              icon: isPlayingList
                  ? context.tokens.pauseIcon
                  : context.tokens.playIcon,
              label: isPlayingList ? context.l10n.episodePause : context.l10n.episodePlay,
              isCompact: isCompact,
            );
          },
        ),
        const SizedBox(width: 8),
        Selector<WispAudioHandler, bool>(
          selector: (context, player) =>
              player.currentTrack != null &&
                  player.playbackContext?.matches(widget.viewContext) == true
              ? player.shuffleEnabled
              : widget.pendingShuffle,
          builder: (context, shuffleActive, _) {
            return _buildPlaybackButton(
              context,
              onPressed: widget.isLoading ? null : widget.onShuffle,
              icon: context.tokens.shuffleIcon,
              label: context.l10n.listShuffle,
              isCompact: isCompact,
              isHighlighted: shuffleActive,
            );
          },
        ),
        const SizedBox(width: 4),
        Selector<WispAudioHandler, RepeatMode>(
          selector: (context, player) =>
              player.currentTrack != null &&
                  player.playbackContext?.matches(widget.viewContext) == true
              ? player.repeatMode
              : widget.pendingRepeatMode,
          builder: (context, repeatMode, _) {
            final isActive = repeatMode != RepeatMode.off;
            final primary = Theme.of(context).colorScheme.primary;
            return GenericIconButton(
              tooltip: context.l10n.listRepeat,
              onPressed: widget.isLoading ? null : widget.onToggleLoop,
              icon: Icon(
                repeatMode == RepeatMode.one
                    ? CupertinoIcons.repeat_1
                    : CupertinoIcons.repeat,
                color: isActive ? primary : colors.textSecondary,
                size: 22,
              ),
            );
          },
        ),
      ],
    );

    final utilityButtons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildInlineSearchControl(
          context,
          maxExpandedWidth: expandedSearchWidth,
        ),
        if (widget.showLikeButton ?? (widget.type == SharedListType.album))
          GenericIconButton(
            onPressed: widget.onToggleLike,
            icon: Icon(
              widget.isLiked ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
              color: Theme.of(context).colorScheme.primary,
              size: 24,
            ),
          ),
        GenericIconButton(
          onPressed: () => EntityContextMenus.copyShareUrl(
            context,
            source: widget.viewContext.source,
            type: widget.type == SharedListType.playlist ? 'playlist' : 'album',
            id: widget.id,
          ),
          icon: Icon(
            CupertinoIcons.link,
            color: Theme.of(context).colorScheme.primary,
            size: 24,
          ),
        ),
        GenericIconButton(
          onPressed: widget.onDownloadAll,
          icon: Icon(
            CupertinoIcons.arrow_down_circle,
            color: Theme.of(context).colorScheme.primary,
            size: 24,
          ),
        ),
        Builder(
          builder: (buttonContext) {
            return GenericIconButton(
              onPressed: () => widget.onContextMenu(buttonContext, null),
              icon: Icon(
                context.tokens.moreIcon,
                color: Theme.of(context).colorScheme.primary,
                size: 24,
              ),
            );
          },
        ),
      ],
    );

    final actionsRow = metrics.wrapActions
        ? Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [playbackButtons, utilityButtons],
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [playbackButtons, utilityButtons],
          );

    final mainRow = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: artSize,
            height: artSize,
            child: isLikedPlaylist
                ? const LikedSongsArt()
                : ArtworkThumbnail(
                    source: ArtworkSource.fromUrl(widget.imageUrl),
                    size: ArtworkSize.large,
                    sizeOverride: artSize,
                    borderRadius: BorderRadius.circular(12),
                    fallbackIcon: widget.type == SharedListType.playlist
                        ? Icons.playlist_play
                        : Icons.album,
                    placeholderColor: colors.artworkPlaceholder,
                  ),
          ),
        ),
        SizedBox(width: isCompact ? 16 : 22),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.title,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: metrics.titleFontSize,
                  height: 0.98,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (hasDescription) const SizedBox(height: 6),
              if (hasDescription)
                buildParsedText(
                  context,
                  descriptionText,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              const SizedBox(height: 8),
              if (widget.totalTracks > 0 || widget.totalDurationSecs > 0)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 4,
                  children: [
                    if (widget.totalTracks > 0)
                      Text(
                        formatListTrackCount(widget.totalTracks, context.l10n),
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    if (widget.totalTracks > 0 && widget.totalDurationSecs > 0)
                      Text(' • ', style: TextStyle(color: colors.textSecondary)),
                    if (widget.totalDurationSecs > 0)
                      Text(
                        formatListTotalDuration(widget.totalDurationSecs, context.l10n),
                        style: TextStyle(color: colors.textSecondary),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 4,
                children: [
                  if ((widget.subtitleImageUrl ?? '').isNotEmpty) ...[
                    ArtworkThumbnail(
                      source: ArtworkSource.network(widget.subtitleImageUrl!),
                      size: ArtworkSize.tiny,
                      sizeOverride: 20.0,
                      semanticLabel:
                          'Profile Picture of ${widget.subtitleUser?.displayName ?? widget.subtitle ?? ''}',
                      shape: ArtworkShape.circle,
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (widget.subtitleUser != null)
                    HoverUnderline(
                      cursor: SystemMouseCursors.click,
                      onTap: () =>
                          widget.onOpenUser?.call(widget.subtitleUser!),
                      builder: (isHovering) => Text(
                        widget.subtitleUser!.displayName,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w500,
                          decoration: isHovering
                              ? TextDecoration.underline
                              : TextDecoration.none,
                        ),
                      ),
                    )
                  else if (widget.subtitleArtists != null &&
                      widget.subtitleArtists!.isNotEmpty)
                    ...widget.subtitleArtists!
                        .asMap()
                        .entries
                        .map((entry) {
                          final index = entry.key;
                          final artist = entry.value;
                          return [
                            HoverUnderline(
                              cursor: SystemMouseCursors.click,
                              onTap: () => widget.onOpenArtist?.call(artist),
                              builder: (isHovering) => Text(
                                artist.name,
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w500,
                                  decoration: isHovering
                                      ? TextDecoration.underline
                                      : TextDecoration.none,
                                ),
                              ),
                            ),
                            if (index < widget.subtitleArtists!.length - 1)
                              Text(
                                ', ',
                                style: TextStyle(color: colors.textPrimary),
                              ),
                          ];
                        })
                        .expand((item) => item)
                  else if (widget.subtitle != null &&
                      widget.subtitle!.isNotEmpty)
                    Text(
                      widget.subtitle!,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
              if (!isCompact) ...[
                const SizedBox(height: 12),
                actionsRow,
              ],
            ],
          ),
        ),
      ],
    );

    if (!isCompact) {
      return mainRow;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        mainRow,
        const SizedBox(height: 14),
        actionsRow,
      ],
    );
  }

  Widget _buildPlaybackButton(
    BuildContext context, {
    void Function()? onPressed,
    required IconData icon,
    required String label,
    required bool isCompact,
    bool isHighlighted = false,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    if (isCompact) {
      return GenericIconButton.filled(
        onPressed: onPressed,
        backgroundColor: isHighlighted
            ? primary.withValues(alpha: 0.85)
            : primary,
        minimumSize: const Size(40, 36),
        padding: EdgeInsets.zero,
        borderRadius: BorderRadius.circular(6),
        icon: Icon(icon, size: 20),
      );
    }

    return GenericFilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
      minimumSize: isCompact ? const Size(80, 32) : const Size(112, 36),
      textStyle: TextStyle(
        fontSize: isCompact ? 12 : 14,
        fontWeight: FontWeight.w600,
      ),
      borderRadius: BorderRadius.circular(6),
    );
  }

  Widget _buildTableHeader(
    BuildContext context,
    double availableWidth,
    DesktopListLayoutMetrics metrics,
  ) {
    final colors = context.colors;
    final isPlaylist = widget.type == SharedListType.playlist;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Center(
              child: Icon(
                CupertinoIcons.music_note,
                size: 16,
                color: colors.textMuted,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: _buildSortableColumn(
              context,
              context.l10n.listSortTitle,
              ListSortMethod.title,
            ),
          ),
          if (metrics.showArtistColumn)
            Expanded(
              flex: 2,
              child: _buildSortableColumn(
                context,
                context.l10n.listSortArtist,
                ListSortMethod.author,
              ),
            ),
          if (isPlaylist && metrics.showAlbumColumn)
            Expanded(
              flex: 2,
              child: _buildSortableColumn(
                context,
                context.l10n.listSortAlbum,
                ListSortMethod.album,
              ),
            ),
          const SizedBox(width: 36),
          const SizedBox(width: 8),
          SizedBox(
            width: 70,
            child: Align(
              alignment: Alignment.centerRight,
              child: _buildSortableColumn(
                context,
                '',
                ListSortMethod.duration,
                icon: Icon(
                  CupertinoIcons.time,
                  size: 16,
                  color: colors.textMuted,
                ),
              ),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _buildSortableColumn(
    BuildContext context,
    String label,
    ListSortMethod method, {
    Widget? icon,
  }) {
    final colors = context.colors;
    final isSelected = widget.sortMethod == method;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => widget.onSort(method),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?icon,
            if (label.isNotEmpty)
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSelected
                        ? colors.textPrimary
                        : colors.textSecondary,
                    fontSize: 13,
                    fontWeight: isSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
                  ),
                ),
              ),
            if (isSelected) ...[
              const SizedBox(width: 4),
              Icon(
                widget.sortAscending
                    ? Icons.arrow_drop_up
                    : Icons.arrow_drop_down,
                color: colors.textPrimary,
                size: 16,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSongList(
    double availableWidth,
    DesktopListLayoutMetrics metrics,
  ) {
    final isPlaylist = widget.type == SharedListType.playlist;

    return SliverFixedExtentList(
      itemExtent: 64.0,
      delegate: SliverChildBuilderDelegate((context, rowIndex) {
        if (rowIndex >= widget.sortedIndices.length) return null;
        final originalIndex = widget.sortedIndices[rowIndex];
        if (originalIndex >= widget.songs.length) return null;
        final song = widget.songs[originalIndex];

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: TrackRow(
            track: song,
            style: AppStyle.AppleMusic,
            viewContext: widget.viewContext,
            index: null,
            playIconLocation: PlayIconLocation.art,
            isSelected: widget.selectedTrackIndices.contains(originalIndex),
            showAlbumName: isPlaylist && metrics.showAlbumColumn,
            showDuration: true,
            showArtistColumn: metrics.showArtistColumn,
            showArtistInline: !metrics.showArtistColumn,
            trailing: SizedBox(
              width: 36,
              child: Center(
                child: LikeButton(
                  track: song,
                  hoverOnlyWhenUnliked: true,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            onTap: () => (widget.onTrackTap ?? widget.onPlayTrack)(rowIndex),
            onPlayPause: () => widget.onPlayTrack(rowIndex),
            onAlbumTap: () => widget.onOpenAlbum?.call(song.album),
            onArtistTap: (artist) => widget.onOpenArtist?.call(artist),
            onMoreTap: (buttonContext) {
              if (widget.onTrackRowContextMenu != null) {
                widget.onTrackRowContextMenu!(buttonContext, song, rowIndex, null);
              } else {
                widget.onTrackContextMenu(buttonContext, song, null);
              }
            },
            onSecondaryTapDown: (details) {
              if (widget.onTrackRowContextMenu != null) {
                widget.onTrackRowContextMenu!(
                  context,
                  song,
                  rowIndex,
                  details.globalPosition,
                );
              } else {
                widget.onTrackContextMenu(
                  context,
                  song,
                  details.globalPosition,
                );
              }
            },
          ),
        );
      }, childCount: widget.sortedIndices.length, addAutomaticKeepAlives: false),
    );
  }

  Widget _buildRecommendations(
    BuildContext context,
    DesktopListLayoutMetrics metrics,
  ) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: colors.borderSubtle),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.listRecommended,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      context.l10n.listRecommendedSubtitle,
                      style: TextStyle(fontSize: 13, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              GenericOutlinedButton.icon(
                onPressed: widget.isLoadingRecommendations
                    ? null
                    : widget.onRefreshRecommendations,
                icon: widget.isLoadingRecommendations
                    ? const WispSpinner(size: 14, strokeWidth: 2)
                    : const Icon(Icons.refresh, size: 16),
                label: Text(context.l10n.listRefresh),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...widget.recommendedSongs.map((song) {
          final isAdding = widget.addingRecommendationTrackIDs.contains(
            song.id,
          );
          final isAdded = widget.addedRecommendationTrackIDs.contains(song.id);

          return RepaintBoundary(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: TrackRow(
                track: song,
                style: AppStyle.AppleMusic,
                viewContext:
                    widget.recommendationsViewContext ?? widget.viewContext,
                index: null,
                playIconLocation: PlayIconLocation.art,
                showAlbumName: false,
                showDuration: false,
                showArtistColumn: metrics.showArtistColumn,
                showArtistInline: !metrics.showArtistColumn,
                onTap: widget.onPlayRecommendedTrack != null
                    ? () => widget.onPlayRecommendedTrack!(song)
                    : null,
                onPlayPause: widget.onPlayRecommendedTrack != null
                    ? () => widget.onPlayRecommendedTrack!(song)
                    : null,
                onAlbumTap: () => widget.onOpenAlbum?.call(song.album),
                onArtistTap: (artist) => widget.onOpenArtist?.call(artist),
                trailing: GenericFilledButton(
                  onPressed: (isAdding || isAdded)
                      ? null
                      : () => widget.onAddRecommendedTrack(song),
                  child: isAdding
                      ? const WispSpinner(size: 14, strokeWidth: 2)
                      : Text(isAdded ? context.l10n.listAdded : context.l10n.listAdd),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}
