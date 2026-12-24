// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';

import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/display/hover_underline.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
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
  final int totalTracks;
  final int totalDurationSecs;
  final bool isLiked;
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
    required this.totalTracks,
    required this.totalDurationSecs,
    required this.isLiked,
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
          WispSmoothScroll(
            controller: widget.scrollController,
            builder: (context, controller, physics) => CustomScrollView(
              key: PageStorageKey('apple_desktop_${widget.type}_${widget.id}'),
              controller: controller,
              physics: physics,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 28, 32, 16),
                    child: _buildHeader(context, isLikedPlaylist),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  sliver: SliverToBoxAdapter(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return Column(
                          children: [
                            _buildTableHeader(context, constraints.maxWidth),
                            const SizedBox(height: 6),
                            Divider(
                              height: 1,
                              color: context.colors.borderSubtle,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final availableWidth = constraints.crossAxisExtent - 64;
                    return SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      sliver: _buildSongList(availableWidth),
                    );
                  },
                ),
                if (widget.showRecommendations)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(32, 24, 32, 24),
                    sliver: SliverToBoxAdapter(
                      child: _buildRecommendations(context),
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: _buildStickyBar(context),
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
                            hintText: 'Filter in list',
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
                        tooltip: 'Clear filter',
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
              tooltip: 'Filter in list',
              icon: Icon(
                CupertinoIcons.search,
                color: primary,
                size: 22,
              ),
              onPressed: () => setState(() => _searchExpanded = true),
            ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isLikedPlaylist) {
    final colors = context.colors;
    final width = MediaQuery.sizeOf(context).width;
    final headerHeight = (width * 0.125).clamp(240.0, 340.0);
    final baseFontSize = (width * 0.00075).clamp(1.0, 1.4);
    final descriptionText = widget.description?.trim();
    final hasDescription =
        descriptionText != null && descriptionText.isNotEmpty;

    return Container(
      width: double.infinity,
      height: headerHeight,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 600;

          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: isLikedPlaylist
                      ? const LikedSongsArt()
                      : ArtworkThumbnail(
                          source: ArtworkSource.fromUrl(widget.imageUrl),
                          size: ArtworkSize.large,
                          sizeOverride: 220,
                          borderRadius: BorderRadius.circular(12),
                          fallbackIcon: widget.type == SharedListType.playlist
                              ? Icons.playlist_play
                              : Icons.album,
                          placeholderColor: colors.artworkPlaceholder,
                        ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    const SizedBox(height: 6),
                    Text(
                      widget.title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 52 * baseFontSize,
                        height: 0.95,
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
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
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
                              formatListTrackCount(widget.totalTracks),
                              style: TextStyle(color: colors.textSecondary),
                            ),
                          if (widget.totalTracks > 0 &&
                              widget.totalDurationSecs > 0)
                            Text(
                              ' • ',
                              style: TextStyle(color: colors.textSecondary),
                            ),
                          if (widget.totalDurationSecs > 0)
                            Text(
                              formatListTotalDuration(widget.totalDurationSecs),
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
                            source: ArtworkSource.network(
                              widget.subtitleImageUrl!,
                            ),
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
                          ...widget.subtitleArtists!.asMap().entries.map((
                            entry,
                          ) {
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
                          }).expand((item) => item)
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
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Selector<WispAudioHandler, bool>(
                              selector: (context, player) =>
                                  player.isPlaying &&
                                  player.currentTrack != null &&
                                  player.playbackContext?.matches(
                                        widget.viewContext,
                                      ) ==
                                      true,
                              builder: (context, isPlayingList, _) {
                                return _buildPlaybackButton(
                                  context,
                                  onPressed: widget.isLoading
                                      ? null
                                      : widget.onPlayAll,
                                  icon: isPlayingList
                                      ? context.tokens.pauseIcon
                                      : context.tokens.playIcon,
                                  label: isPlayingList ? 'Pause' : 'Play',
                                  isCompact: isCompact,
                                );
                              },
                            ),
                            const SizedBox(width: 8),
                            Selector<WispAudioHandler, bool>(
                              selector: (context, player) =>
                                  player.currentTrack != null &&
                                      player.playbackContext?.matches(
                                            widget.viewContext,
                                          ) ==
                                          true
                                  ? player.shuffleEnabled
                                  : widget.pendingShuffle,
                              builder: (context, shuffleActive, _) {
                                return _buildPlaybackButton(
                                  context,
                                  onPressed: widget.isLoading
                                      ? null
                                      : widget.onShuffle,
                                  icon: context.tokens.shuffleIcon,
                                  label: 'Shuffle',
                                  isCompact: isCompact,
                                  isHighlighted: shuffleActive,
                                );
                              },
                            ),
                            const SizedBox(width: 4),
                            Selector<WispAudioHandler, RepeatMode>(
                              selector: (context, player) =>
                                  player.currentTrack != null &&
                                      player.playbackContext?.matches(
                                            widget.viewContext,
                                          ) ==
                                          true
                                  ? player.repeatMode
                                  : widget.pendingRepeatMode,
                              builder: (context, repeatMode, _) {
                                final isActive = repeatMode != RepeatMode.off;
                                final primary = Theme.of(
                                  context,
                                ).colorScheme.primary;
                                return GenericIconButton(
                                  tooltip: 'Repeat',
                                  onPressed: widget.isLoading
                                      ? null
                                      : widget.onToggleLoop,
                                  icon: Icon(
                                    repeatMode == RepeatMode.one
                                        ? CupertinoIcons.repeat_1
                                        : CupertinoIcons.repeat,
                                    color: isActive
                                        ? primary
                                        : colors.textSecondary,
                                    size: 22,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        Flexible(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              _buildInlineSearchControl(
                                context,
                                maxExpandedWidth: isCompact ? 150.0 : 200.0,
                              ),
                              if (widget.type == SharedListType.album)
                                GenericIconButton(
                                  onPressed: widget.onToggleLike,
                                  icon: Icon(
                                    widget.isLiked
                                        ? CupertinoIcons.heart_fill
                                        : CupertinoIcons.heart,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    size: 24,
                                  ),
                                ),
                            GenericIconButton(
                              onPressed: () async {
                                final metadataManager = context
                                    .read<MetadataManager>();
                                final url = await metadataManager.getShareUrl(
                                  source: widget.viewContext.source,
                                  type: widget.type == SharedListType.playlist
                                      ? 'playlist'
                                      : 'album',
                                  id: widget.id,
                                );
                                if (!context.mounted) return;
                                if (url == null || url.isEmpty) {
                                  context.showWarningAlert(
                                    'Share URL is not supported by this cartridge',
                                  );
                                  return;
                                }
                                await Clipboard.setData(
                                  ClipboardData(text: url),
                                );
                                if (!context.mounted) return;
                                context.showSuccessAlert(
                                  'Link copied to clipboard',
                                );
                              },
                              icon: Icon(
                                CupertinoIcons.link,
                                color: Theme.of(context).colorScheme.primary,
                                size: 26,
                              ),
                            ),
                            GenericIconButton(
                              onPressed: widget.onDownloadAll,
                              icon: Icon(
                                CupertinoIcons.arrow_down_circle,
                                color: Theme.of(context).colorScheme.primary,
                                size: 26,
                              ),
                            ),
                            Builder(
                              builder: (buttonContext) {
                                return GenericIconButton(
                                  onPressed: () =>
                                      widget.onContextMenu(buttonContext, null),
                                  icon: Icon(
                                    context.tokens.moreIcon,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    size: 26,
                                  ),
                                );
                              },
                            ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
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

  Widget _buildTableHeader(BuildContext context, double availableWidth) {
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
            child: _buildSortableColumn(context, 'Title', ListSortMethod.title),
          ),
          Expanded(
            flex: 2,
            child: _buildSortableColumn(
              context,
              'Artist',
              ListSortMethod.author,
            ),
          ),
          if (isPlaylist && availableWidth > 600)
            Expanded(
              flex: 2,
              child: _buildSortableColumn(
                context,
                'Album',
                ListSortMethod.album,
              ),
            ),
          const SizedBox(width: 36),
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
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? colors.textPrimary : colors.textSecondary,
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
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

  Widget _buildSongList(double availableWidth) {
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
            showAlbumName: isPlaylist && availableWidth > 600,
            showDuration: true,
            showArtistColumn: true,
            showArtistInline: false,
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
            onTap: () => widget.onPlayTrack(rowIndex),
            onPlayPause: () => widget.onPlayTrack(rowIndex),
            onAlbumTap: () => widget.onOpenAlbum?.call(song.album),
            onArtistTap: (artist) => widget.onOpenArtist?.call(artist),
            onMoreTap: (buttonContext) =>
                widget.onTrackContextMenu(buttonContext, song, null),
            onSecondaryTapDown: (details) =>
                widget.onTrackContextMenu(context, song, details.globalPosition),
          ),
        );
      }, childCount: widget.sortedIndices.length, addAutomaticKeepAlives: false),
    );
  }

  Widget _buildRecommendations(BuildContext context) {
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
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Recommended',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    'Based on what is in this playlist',
                    style: TextStyle(fontSize: 13, color: colors.textMuted),
                  ),
                ],
              ),
              GenericOutlinedButton.icon(
                onPressed: widget.isLoadingRecommendations
                    ? null
                    : widget.onRefreshRecommendations,
                icon: widget.isLoadingRecommendations
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 16),
                label: const Text('Refresh'),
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

          return Padding(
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
              showArtistColumn: true,
              showArtistInline: false,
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
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(isAdded ? 'Added' : 'Add'),
              ),
            ),
          );
        }),
      ],
    );
  }
}
