// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';

import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/shared/widgets/buttons/like_button.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'mobile_sort_header.dart';
import '../widgets/album_footer_info.dart';
import '../view.dart'
    show
        SharedListType,
        ListSortMethod,
        formatListTrackCount,
        formatListTotalDuration;

class MobileOriginalListView extends StatefulWidget {
  final String id;
  final SharedListType type;
  final String title;
  final String? subtitle;
  final GenericSimpleUser? subtitleUser;
  final List<GenericSimpleArtist>? subtitleArtists;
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
  final List<int> sortedIndices;

  final ListSortMethod sortMethod;
  final bool sortAscending;
  final bool pendingShuffle;

  final bool showRecommendations;
  final List<GenericSong> recommendedSongs;
  final bool isLoadingRecommendations;
  final Set<String> addingRecommendationTrackIDs;
  final Set<String> addedRecommendationTrackIDs;

  final VoidCallback onPlayAll;
  final VoidCallback onShuffle;
  final VoidCallback onToggleLike;
  final void Function(BuildContext context, Offset? position) onContextMenu;
  final void Function(int sortedIndex) onPlayTrack;
  final void Function(GenericSong song) onTrackToggleLike;
  final void Function(BuildContext context, GenericSong song, Offset? position)
  onTrackContextMenu;
  final void Function(ListSortMethod method) onSort;
  final void Function(GenericSong song) onAddRecommendedTrack;
  final void Function(GenericSong song)? onPlayRecommendedTrack;
  final VoidCallback onRefreshRecommendations;
  final void Function(GenericSimpleAlbum? album)? onOpenAlbum;
  final void Function(GenericSimpleArtist artist)? onOpenArtist;
  final void Function(GenericSimpleUser user)? onOpenUser;
  final ScrollController scrollController;

  const MobileOriginalListView({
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
    required this.sortedIndices,
    required this.sortMethod,
    required this.sortAscending,
    this.pendingShuffle = false,
    required this.showRecommendations,
    required this.recommendedSongs,
    required this.isLoadingRecommendations,
    required this.addingRecommendationTrackIDs,
    required this.addedRecommendationTrackIDs,
    required this.onPlayAll,
    required this.onShuffle,
    required this.onToggleLike,
    required this.onContextMenu,
    required this.onPlayTrack,
    required this.onTrackToggleLike,
    required this.onTrackContextMenu,
    required this.onSort,
    required this.onAddRecommendedTrack,
    this.onPlayRecommendedTrack,
    required this.onRefreshRecommendations,
    this.onOpenAlbum,
    this.onOpenArtist,
    this.onOpenUser,
    required this.scrollController,
  });

  @override
  State<MobileOriginalListView> createState() => _MobileOriginalListViewState();
}

class _MobileOriginalListViewState extends State<MobileOriginalListView> {
  final ValueNotifier<bool> _showStickyBarNotifier = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant MobileOriginalListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onScroll);
      widget.scrollController.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    _showStickyBarNotifier.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!widget.scrollController.hasClients) return;
    final shouldShow = widget.scrollController.offset > 260;
    if (shouldShow != _showStickyBarNotifier.value) {
      _showStickyBarNotifier.value = shouldShow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLikedPlaylist =
        widget.type == SharedListType.playlist &&
        isLikedSongsPlaylistId(widget.id);
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;

    return Stack(
      children: [
        Scaffold(
          backgroundColor: colors.canvas,
          extendBodyBehindAppBar: true,
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(kToolbarHeight),
            child: ValueListenableBuilder<bool>(
              valueListenable: _showStickyBarNotifier,
              builder: (context, showStickyBar, _) {
                return AppBar(
                  backgroundColor: showStickyBar
                      ? colors.chrome
                      : Colors.transparent,
                  elevation: showStickyBar ? 2 : 0,
                  leading: GenericIconButton(
                    icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                    onPressed: () => NavigationHistory.instance.goBack(),
                  ),
                  title: AnimatedOpacity(
                    opacity: showStickyBar ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                );
              },
            ),
          ),
          body: CustomScrollView(
            key: PageStorageKey('orig_mobile_${widget.type}_${widget.id}'),
            controller: widget.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    MediaQuery.paddingOf(context).top + 48,
                    16,
                    0,
                  ),
                  child: _buildHeader(context, isLikedPlaylist),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: _buildActionsRow(context),
                ),
              ),
              if (widget.songs.isNotEmpty)
                SliverToBoxAdapter(
                  child: MobileListSortHeader(
                    type: widget.type,
                    sortMethod: widget.sortMethod,
                    sortAscending: widget.sortAscending,
                    onSort: widget.onSort,
                    style: AppStyle.Original,
                  ),
                ),
              SliverFixedExtentList(
                itemExtent: 56.0,
                delegate: SliverChildBuilderDelegate((context, rowIndex) {
                  if (rowIndex >= widget.sortedIndices.length) return null;
                  final originalIndex = widget.sortedIndices[rowIndex];
                  if (originalIndex >= widget.songs.length) return null;
                  final song = widget.songs[originalIndex];

                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: TrackRow(
                      track: song,
                      style: AppStyle.Original,
                      viewContext: widget.viewContext,
                      index: null,
                      showAlbumName: false,
                      showDuration: false,
                      trailing: SizedBox(
                        width: 36,
                        child: Center(
                          child: LikeButton(
                            track: song,
                            hoverOnlyWhenUnliked: false,
                          ),
                        ),
                      ),
                      onTap: () => widget.onPlayTrack(rowIndex),
                      onPlayPause: () => widget.onPlayTrack(rowIndex),
                      onAlbumTap: () => widget.onOpenAlbum?.call(song.album),
                      onArtistTap: (artist) =>
                          widget.onOpenArtist?.call(artist),
                      onMoreTap: (buttonContext) => widget.onTrackContextMenu(
                        buttonContext,
                        song,
                        null,
                      ),
                      onLongPress: () =>
                          widget.onTrackContextMenu(
                            context,
                            song,
                            null,
                          ),
                    ),
                  );
                }, childCount: widget.sortedIndices.length, addAutomaticKeepAlives: false),
              ),
              if (widget.showRecommendations)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
                    child: _buildRecommendations(context),
                  ),
                ),
              if (widget.type == SharedListType.album)
                SliverToBoxAdapter(
                  child: AlbumFooterInfo(
                    releaseDate: widget.releaseDate,
                    releaseDatePrecision: widget.releaseDatePrecision,
                    label: widget.label,
                    copyrights: widget.copyrights,
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                  ),
                ),
              const MobileBottomPaddingSliver(extra: 0),
            ],
          ),
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + kToolbarHeight - 25,
          right: 16,
          child: RepaintBoundary(
            child: ValueListenableBuilder<bool>(
              valueListenable: _showStickyBarNotifier,
              builder: (context, showStickyBar, child) {
                return IgnorePointer(
                  ignoring: !showStickyBar,
                  child: AnimatedScale(
                    scale: showStickyBar ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    child: AnimatedOpacity(
                      opacity: showStickyBar ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: child,
                    ),
                  ),
                );
              },
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: colors.shadow.withValues(
                        alpha: colors.isDark ? 0.45 : 0.18,
                      ),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: SizedBox(
                  width: 50,
                  height: 50,
                  child: Selector<WispAudioHandler, bool>(
                    selector: (context, player) =>
                        player.isPlaying &&
                        player.currentTrack != null &&
                        player.playbackContext?.matches(widget.viewContext) ==
                            true,
                    builder: (context, isPlayingList, _) {
                      return GenericFilledButton(
                        onPressed: widget.isLoading ? null : widget.onPlayAll,
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                        shape: const CircleBorder(),
                        padding: EdgeInsets.zero,
                        child: Icon(
                          isPlayingList ? Icons.pause : Icons.play_arrow,
                          size: 28,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, bool isLikedPlaylist) {
    final colors = context.colors;
    final width = MediaQuery.of(context).size.width;
    final artWidth = (width * 0.68).clamp(150.0, 260.0);
    final descriptionText = widget.description?.trim();
    final hasDescription =
        descriptionText != null && descriptionText.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: SizedBox(
            width: artWidth,
            height: artWidth,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: isLikedPlaylist
                  ? const LikedSongsArt()
                  : ArtworkThumbnail(
                      source: ArtworkSource.fromUrl(widget.imageUrl),
                      size: ArtworkSize.full,
                      sizeOverride: artWidth,
                      borderRadius: BorderRadius.circular(10),
                      fallbackIcon: widget.type == SharedListType.playlist
                          ? Icons.playlist_play
                          : Icons.album,
                      placeholderColor: colors.artworkPlaceholder,
                    ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          widget.title,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.bold,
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
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        const SizedBox(height: 8),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 4,
          children: [
            if (widget.subtitleUser != null)
              GestureDetector(
                onTap: () => widget.onOpenUser?.call(widget.subtitleUser!),
                child: Text(
                  widget.subtitleUser!.displayName,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              )
            else if (widget.subtitleArtists != null &&
                widget.subtitleArtists!.isNotEmpty) ...[
              for (int i = 0; i < widget.subtitleArtists!.length; i++) ...[
                GestureDetector(
                  onTap: () =>
                      widget.onOpenArtist?.call(widget.subtitleArtists![i]),
                  child: Text(
                    widget.subtitleArtists![i].name,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (i < widget.subtitleArtists!.length - 1)
                  Text(
                    ', ',
                    style: TextStyle(color: colors.textPrimary, fontSize: 13),
                  ),
              ],
            ] else if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
              Text(
                widget.subtitle!,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            if (widget.totalTracks > 0) ...[
              Text(' • ', style: TextStyle(color: colors.textMuted)),
              Text(
                formatListTrackCount(widget.totalTracks, context.l10n),
                style: TextStyle(color: colors.textMuted, fontSize: 13),
              ),
            ],
            if (widget.totalDurationSecs > 0) ...[
              Text(', ', style: TextStyle(color: colors.textMuted)),
              Text(
                formatListTotalDuration(widget.totalDurationSecs, context.l10n),
                style: TextStyle(color: colors.textMuted, fontSize: 13),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildActionsRow(BuildContext context) {
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        Selector<WispAudioHandler, bool>(
          selector: (context, player) {
            final isActive =
                player.currentTrack != null &&
                player.playbackContext?.matches(widget.viewContext) == true;
            return isActive ? player.shuffleEnabled : widget.pendingShuffle;
          },
          builder: (context, shuffleActive, _) {
            return GenericIconButton(
              onPressed: widget.onShuffle,
              icon: Icon(
                Icons.shuffle,
                color: shuffleActive
                    ? colorScheme.primary
                    : colors.textSecondary,
                size: 24,
              ),
            );
          },
        ),
        const SizedBox(width: 8),
        if (widget.showLikeButton ?? (widget.type == SharedListType.album)) ...[
          GenericIconButton(
            onPressed: widget.onToggleLike,
            icon: Icon(
              widget.isLiked ? Icons.favorite : Icons.favorite_border,
              color: widget.isLiked
                  ? colorScheme.primary
                  : colors.textSecondary,
              size: 24,
            ),
          ),
          const SizedBox(width: 8),
        ],
        Builder(
          builder: (buttonContext) {
            return GenericIconButton(
              onPressed: () => widget.onContextMenu(buttonContext, null),
              icon: Icon(
                Icons.more_horiz,
                color: colors.textSecondary,
                size: 24,
              ),
            );
          },
        ),
        const Spacer(),
        Selector<WispAudioHandler, bool>(
          selector: (context, player) =>
              player.isPlaying &&
              player.currentTrack != null &&
              player.playbackContext?.matches(widget.viewContext) == true,
          builder: (context, isPlayingList, _) {
            return SizedBox(
              width: 50,
              height: 50,
              child: GenericFilledButton(
                onPressed: widget.isLoading ? null : widget.onPlayAll,
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                padding: EdgeInsets.zero,
                shape: const CircleBorder(),
                child: Icon(
                  isPlayingList ? Icons.pause : Icons.play_arrow,
                  size: 28,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildRecommendations(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.listRecommended,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: context.colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.l10n.listRecommendedSubtitle,
                    style: TextStyle(
                      color: context.colors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              GenericIconButton.filled(
                onPressed: widget.isLoadingRecommendations
                    ? null
                    : widget.onRefreshRecommendations,
                icon: widget.isLoadingRecommendations
                    ? const WispSpinner(size: 14, strokeWidth: 2)
                    : const Icon(Icons.refresh, size: 16),
                backgroundColor: context.colors.surfaceElevated,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ...widget.recommendedSongs.map((song) {
          final isAdding = widget.addingRecommendationTrackIDs.contains(
            song.id,
          );
          final isAdded = widget.addedRecommendationTrackIDs.contains(song.id);

          return RepaintBoundary(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
              child: TrackRow(
                track: song,
                style: AppStyle.Original,
                viewContext: widget.recommendationsViewContext ?? widget.viewContext,
                index: null,
                playIconLocation: PlayIconLocation.art,
                showAlbumName: false,
                showDuration: false,
                trailing: SizedBox(
                  width: 36,
                  child: Center(
                    child: GenericIconButton(
                      padding: EdgeInsets.zero,
                      onPressed: (isAdding || isAdded)
                          ? null
                          : () => widget.onAddRecommendedTrack(song),
                      icon: isAdding
                          ? const WispSpinner(size: 14, strokeWidth: 2)
                          : Icon(
                              isAdded
                                  ? Icons.check_circle
                                  : Icons.add_circle_outline,
                              color: isAdded
                                  ? colorScheme.primary
                                  : context.colors.textSecondary,
                              size: 22,
                            ),
                    ),
                  ),
                ),
                onTap: widget.onPlayRecommendedTrack != null
                    ? () => widget.onPlayRecommendedTrack!(song)
                    : null,
                onPlayPause: widget.onPlayRecommendedTrack != null
                    ? () => widget.onPlayRecommendedTrack!(song)
                    : null,
                onAlbumTap: () => widget.onOpenAlbum?.call(song.album),
                onArtistTap: (artist) => widget.onOpenArtist?.call(artist),
                onLongPress: () => widget.onTrackContextMenu(
                  context,
                  song,
                  null,
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}
