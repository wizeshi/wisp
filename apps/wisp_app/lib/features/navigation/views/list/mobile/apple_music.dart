// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart';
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

class MobileAppleMusicListView extends StatefulWidget {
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
  final List<DateTime?>? datesAdded;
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

  const MobileAppleMusicListView({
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
  State<MobileAppleMusicListView> createState() =>
      _MobileAppleMusicListViewState();
}

class _MobileAppleMusicListViewState extends State<MobileAppleMusicListView> {
  final ValueNotifier<bool> _showTitleNotifier = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant MobileAppleMusicListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onScroll);
      widget.scrollController.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    _showTitleNotifier.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!widget.scrollController.hasClients) return;
    final shouldShow = widget.scrollController.offset > 200;
    if (shouldShow != _showTitleNotifier.value) {
      _showTitleNotifier.value = shouldShow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLikedPlaylist =
        widget.type == SharedListType.playlist &&
        isLikedSongsPlaylistId(widget.id);

    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        leading: GenericIconButton(
          icon: Icon(CupertinoIcons.back, color: colors.textPrimary),
          onPressed: () => NavigationHistory.instance.goBack(),
        ),
        title: ValueListenableBuilder<bool>(
          valueListenable: _showTitleNotifier,
          builder: (context, showTitle, child) => AnimatedOpacity(
            opacity: showTitle ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: child,
          ),
          child: Text(
            widget.title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        centerTitle: true,
        backgroundColor: colors.canvas,
        elevation: 0,
      ),
      body: CustomScrollView(
        key: PageStorageKey('apple_mobile_${widget.type}_${widget.id}'),
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: _buildHeader(context, isLikedPlaylist),
            ),
          ),
          if (widget.songs.isNotEmpty)
            SliverToBoxAdapter(
              child: MobileListSortHeader(
                type: widget.type,
                sortMethod: widget.sortMethod,
                sortAscending: widget.sortAscending,
                onSort: widget.onSort,
                style: AppStyle.AppleMusic,
              ),
            ),
          SliverFixedExtentList(
            itemExtent: 64.0,
            delegate: SliverChildBuilderDelegate((context, rowIndex) {
              if (rowIndex >= widget.sortedIndices.length) return null;
              final originalIndex = widget.sortedIndices[rowIndex];
              if (originalIndex >= widget.songs.length) return null;
              final song = widget.songs[originalIndex];

              return Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 4,
                  horizontal: 8,
                ),
                child: TrackRow(
                  track: song,
                  style: AppStyle.AppleMusic,
                  viewContext: widget.viewContext,
                  index: null,
                  playIconLocation: PlayIconLocation.art,
                  showAlbumName: false,
                  showDuration: false,
                  showArtistInline: true,
                  trailing: SizedBox(
                    width: 36,
                    child: Center(
                      child: LikeButton(
                        track: song,
                        hoverOnlyWhenUnliked: false,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                  onTap: () => widget.onPlayTrack(rowIndex),
                  onPlayPause: () => widget.onPlayTrack(rowIndex),
                  onAlbumTap: () => widget.onOpenAlbum?.call(song.album),
                  onArtistTap: (artist) =>
                      widget.onOpenArtist?.call(artist),
                  onMoreTap: (buttonContext) =>
                      widget.onTrackContextMenu(buttonContext, song, null),
                  onLongPress: () =>
                      widget.onTrackContextMenu(context, song, null),
                ),
              );
            }, childCount: widget.sortedIndices.length, addAutomaticKeepAlives: false),
          ),
          if (widget.showRecommendations)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 16, 8, 16),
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
    );
  }

  Widget _buildHeader(BuildContext context, bool isLikedPlaylist) {
    final width = MediaQuery.of(context).size.width;
    final artWidth = (width * 0.85).clamp(160.0, 300.0);
    final descriptionText = widget.description?.trim();
    final hasDescription =
        descriptionText != null && descriptionText.isNotEmpty;
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;
    final primaryColor = colorScheme.primary;

    return Column(
      children: [
        Center(
          child: SizedBox(
            width: artWidth,
            height: artWidth,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: isLikedPlaylist
                  ? const LikedSongsArt()
                  : ArtworkThumbnail(
                      source: ArtworkSource.fromUrl(widget.imageUrl),
                      size: ArtworkSize.full,
                      sizeOverride: artWidth,
                      borderRadius: BorderRadius.circular(12),
                      fallbackIcon: widget.type == SharedListType.playlist
                          ? Icons.playlist_play
                          : Icons.album,
                      placeholderColor: colors.artworkPlaceholder,
                    ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          widget.title,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 4,
          children: [
            if (widget.subtitleUser != null)
              GestureDetector(
                onTap: () => widget.onOpenUser?.call(widget.subtitleUser!),
                child: Text(
                  widget.subtitleUser!.displayName,
                  style: TextStyle(
                    color: primaryColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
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
                      color: primaryColor,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (i < widget.subtitleArtists!.length - 1)
                  Text(
                    ', ',
                    style: TextStyle(color: primaryColor, fontSize: 14),
                  ),
              ],
            ] else if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
              Text(
                widget.subtitle!,
                style: TextStyle(
                  color: primaryColor,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            if (widget.totalTracks > 0) ...[
              Text(' • ', style: TextStyle(color: colors.textSecondary)),
              Text(
                formatListTrackCount(widget.totalTracks, context.l10n),
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            ],
            if (widget.totalDurationSecs > 0) ...[
              Text(', ', style: TextStyle(color: colors.textSecondary)),
              Text(
                formatListTotalDuration(widget.totalDurationSecs, context.l10n),
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
            ],
          ],
        ),
        if (hasDescription) const SizedBox(height: 8),
        if (hasDescription)
          buildParsedText(
            context,
            descriptionText,
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Selector<WispAudioHandler, bool>(
              selector: (context, player) {
                final isActive =
                    player.currentTrack != null &&
                    player.playbackContext?.matches(widget.viewContext) == true;
                return isActive ? player.shuffleEnabled : widget.pendingShuffle;
              },
              builder: (context, shuffleActive, _) {
                return GenericIconButton.filled(
                  onPressed: widget.onShuffle,
                  icon: Icon(
                    CupertinoIcons.shuffle,
                    size: 18,
                    color: shuffleActive ? colorScheme.onPrimary : primaryColor,
                  ),
                  backgroundColor: shuffleActive
                      ? primaryColor
                      : (colors.isDark ? colors.surface : colors.surfaceElevated),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                );
              },
            ),
            const SizedBox(width: 6),
            Selector<WispAudioHandler, bool>(
              selector: (context, player) =>
                  player.isPlaying &&
                  player.currentTrack != null &&
                  player.playbackContext?.matches(widget.viewContext) == true,
              builder: (context, isPlayingList, _) {
                return GenericFilledButton.icon(
                  onPressed: widget.isLoading ? null : widget.onPlayAll,
                  icon: Icon(
                    isPlayingList
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                    size: 18,
                  ),
                  label: Text(
  isPlayingList ? context.l10n.episodePause : context.l10n.episodePlay,
),
                  backgroundColor: primaryColor,
                  foregroundColor: colorScheme.onPrimary,
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 24,
                  ),
                  borderRadius: BorderRadius.circular(100),
                );
              },
            ),
            const SizedBox(width: 6),
            if (widget.showLikeButton ?? (widget.type == SharedListType.album)) ...[
              GenericIconButton.filled(
                onPressed: widget.onToggleLike,
                icon: Icon(
                  widget.isLiked
                      ? CupertinoIcons.heart_fill
                      : CupertinoIcons.heart,
                  color: widget.isLiked ? colorScheme.onPrimary : primaryColor,
                  size: 20,
                ),
                backgroundColor: widget.isLiked
                    ? primaryColor
                    : (colors.isDark ? colors.surface : colors.surfaceElevated),
              ),
              const SizedBox(width: 6),
            ],
            Builder(
              builder: (buttonContext) {
                return GenericIconButton.filled(
                  onPressed: () => widget.onContextMenu(buttonContext, null),
                  icon: Icon(
                    CupertinoIcons.ellipsis,
                    color: colors.textSecondary,
                    size: 22,
                  ),
                  backgroundColor:
                      colors.isDark ? colors.surface : colors.surfaceElevated,
                );
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRecommendations(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: colors.borderSubtle),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.listRecommended,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.l10n.listRecommendedSubtitle,
                    style: TextStyle(color: colors.textMuted, fontSize: 12),
                  ),
                ],
              ),
              GenericIconButton.filled(
                onPressed: widget.isLoadingRecommendations
                    ? null
                    : widget.onRefreshRecommendations,
                icon: widget.isLoadingRecommendations
                    ? const WispSpinner(size: 14, strokeWidth: 2)
                    : const Icon(CupertinoIcons.refresh, size: 16),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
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
                style: AppStyle.AppleMusic,
                viewContext: widget.recommendationsViewContext ?? widget.viewContext,
                index: null,
                playIconLocation: PlayIconLocation.art,
                showAlbumName: false,
                showDuration: false,
                showSource: false,
                showArtistInline: true,
                trailing: SizedBox(
                  width: 36,
                  child: Center(
                    child: GenericIconButton(
                      padding: EdgeInsets.zero,
                      onPressed: (isAdding || isAdded)
                          ? null
                          : () => widget.onAddRecommendedTrack(song),
                      icon: isAdding
                          ? const WispSpinner(size: 16, strokeWidth: 2)
                          : Icon(
                              isAdded
                                  ? CupertinoIcons.check_mark_circled
                                  : CupertinoIcons.add_circled,
                              color: Theme.of(context).colorScheme.primary,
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
                onLongPress: () => widget.onTrackContextMenu(context, song, null),
              ),
            ),
          );
        }),
      ],
    );
  }
}
