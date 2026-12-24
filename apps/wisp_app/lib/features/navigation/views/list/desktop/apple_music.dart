// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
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

class DesktopAppleMusicListView extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final isLikedPlaylist =
        type == SharedListType.playlist && isLikedSongsPlaylistId(id);

    return SafeArea(
      bottom: false,
      child: WispSmoothScroll(
        controller: scrollController,
        builder: (context, controller, physics) => CustomScrollView(
          key: PageStorageKey('apple_desktop_${type}_$id'),
          controller: controller,
          physics: physics,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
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
                        Divider(height: 1, color: context.colors.borderSubtle),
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
            if (showRecommendations)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(32, 24, 32, 24),
                sliver: SliverToBoxAdapter(
                  child: _buildRecommendations(context),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isLikedPlaylist) {
    final colors = context.colors;
    final width = MediaQuery.of(context).size.width;
    final headerHeight = (width * 0.125).clamp(240.0, 340.0);
    final baseFontSize = (width * 0.00075).clamp(1.0, 1.4);
    final descriptionText = description?.trim();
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
                          source: ArtworkSource.fromUrl(imageUrl),
                          size: ArtworkSize.large,
                          sizeOverride: 220,
                          borderRadius: BorderRadius.circular(12),
                          fallbackIcon: type == SharedListType.playlist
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
                      title,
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
                    if (totalTracks > 0 || totalDurationSecs > 0)
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runSpacing: 4,
                        children: [
                          if (totalTracks > 0)
                            Text(
                              formatListTrackCount(totalTracks),
                              style: TextStyle(color: colors.textSecondary),
                            ),
                          if (totalTracks > 0 && totalDurationSecs > 0)
                            Text(
                              ' • ',
                              style: TextStyle(color: colors.textSecondary),
                            ),
                          if (totalDurationSecs > 0)
                            Text(
                              formatListTotalDuration(totalDurationSecs),
                              style: TextStyle(color: colors.textSecondary),
                            ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 4,
                      children: [
                        if ((subtitleImageUrl ?? '').isNotEmpty) ...[
                          ArtworkThumbnail(
                            source: ArtworkSource.network(subtitleImageUrl!),
                            size: ArtworkSize.tiny,
                            sizeOverride: 20.0,
                            semanticLabel:
                                'Profile Picture of ${subtitleUser?.displayName ?? subtitle ?? ''}',
                            shape: ArtworkShape.circle,
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (subtitleUser != null)
                          HoverUnderline(
                            cursor: SystemMouseCursors.click,
                            onTap: () => onOpenUser?.call(subtitleUser!),
                            builder: (isHovering) => Text(
                              subtitleUser!.displayName,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w500,
                                decoration: isHovering
                                    ? TextDecoration.underline
                                    : TextDecoration.none,
                              ),
                            ),
                          )
                        else if (subtitleArtists != null &&
                            subtitleArtists!.isNotEmpty)
                          ...subtitleArtists!.asMap().entries.map((entry) {
                            final index = entry.key;
                            final artist = entry.value;
                            return [
                              HoverUnderline(
                                cursor: SystemMouseCursors.click,
                                onTap: () => onOpenArtist?.call(artist),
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
                              if (index < subtitleArtists!.length - 1)
                                Text(
                                  ', ',
                                  style: TextStyle(color: colors.textPrimary),
                                ),
                            ];
                          }).expand((item) => item)
                        else if (subtitle != null && subtitle!.isNotEmpty)
                          Text(
                            subtitle!,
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
                                        viewContext,
                                      ) ==
                                      true,
                              builder: (context, isPlayingList, _) {
                                return _buildPlaybackButton(
                                  context,
                                  onPressed: isLoading ? null : onPlayAll,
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
                                  player.shuffleEnabled,
                              builder: (context, shuffleActive, _) {
                                return _buildPlaybackButton(
                                  context,
                                  onPressed: isLoading ? null : onShuffle,
                                  icon: context.tokens.shuffleIcon,
                                  label: 'Shuffle',
                                  isCompact: isCompact,
                                );
                              },
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            if (type == SharedListType.album)
                              GenericIconButton(
                                onPressed: onToggleLike,
                                icon: Icon(
                                  isLiked
                                      ? CupertinoIcons.heart_fill
                                      : CupertinoIcons.heart,
                                  color: Theme.of(context).colorScheme.primary,
                                  size: 24,
                                ),
                              ),
                            GenericIconButton(
                              onPressed: () async {
                                final metadataManager = context.read<MetadataManager>();
                                final url = await metadataManager.getShareUrl(
                                  source: viewContext.source,
                                  type: type == SharedListType.playlist
                                      ? "playlist"
                                      : "album",
                                  id: id,
                                );
                                if (!context.mounted) return;
                                if (url == null || url.isEmpty) {
                                  context.showWarningAlert('Share URL is not supported by this cartridge');
                                  return;
                                }
                                await Clipboard.setData(ClipboardData(text: url));
                                if (!context.mounted) return;
                                context.showSuccessAlert('Link copied to clipboard');
                              },
                              icon: Icon(
                                CupertinoIcons.link,
                                color: Theme.of(context).colorScheme.primary,
                                size: 26,
                              ),
                            ),
                            GenericIconButton(
                              onPressed: onDownloadAll,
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
                                      onContextMenu(buttonContext, null),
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
  }) {
    if (isCompact) {
      return GenericIconButton.filled(
        onPressed: onPressed,
        backgroundColor: Theme.of(context).colorScheme.primary,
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
    final isPlaylist = type == SharedListType.playlist;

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
    final isSelected = sortMethod == method;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => onSort(method),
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
                sortAscending ? Icons.arrow_drop_up : Icons.arrow_drop_down,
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
    final isPlaylist = type == SharedListType.playlist;

    return SliverFixedExtentList(
      itemExtent: 64.0,
      delegate: SliverChildBuilderDelegate((context, rowIndex) {
        if (rowIndex >= sortedIndices.length) return null;
        final originalIndex = sortedIndices[rowIndex];
        if (originalIndex >= songs.length) return null;
        final song = songs[originalIndex];

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: TrackRow(
            track: song,
            style: AppStyle.AppleMusic,
            viewContext: viewContext,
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
            onTap: () => onPlayTrack(rowIndex),
            onPlayPause: () => onPlayTrack(rowIndex),
            onAlbumTap: () => onOpenAlbum?.call(song.album),
            onArtistTap: (artist) => onOpenArtist?.call(artist),
            onMoreTap: (buttonContext) =>
                onTrackContextMenu(buttonContext, song, null),
            onSecondaryTapDown: (details) =>
                onTrackContextMenu(context, song, details.globalPosition),
          ),
        );
      }, childCount: sortedIndices.length, addAutomaticKeepAlives: false),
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
                    "based on what's in this playlist",
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                ],
              ),
              GenericFilledButton.icon(
                onPressed: isLoadingRecommendations
                    ? null
                    : onRefreshRecommendations,
                icon: isLoadingRecommendations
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
        ...recommendedSongs.map((song) {
          final isAdding = addingRecommendationTrackIDs.contains(song.id);
          final isAdded = addedRecommendationTrackIDs.contains(song.id);

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: TrackRow(
              track: song,
              style: AppStyle.AppleMusic,
              viewContext: recommendationsViewContext ?? viewContext,
              index: null,
              playIconLocation: PlayIconLocation.art,
              showAlbumName: false,
              showDuration: false,
              showArtistColumn: true,
              showArtistInline: false,
              onTap: onPlayRecommendedTrack != null
                  ? () => onPlayRecommendedTrack!(song)
                  : null,
              onPlayPause: onPlayRecommendedTrack != null
                  ? () => onPlayRecommendedTrack!(song)
                  : null,
              onAlbumTap: () => onOpenAlbum?.call(song.album),
              onArtistTap: (artist) => onOpenArtist?.call(artist),
              trailing: GenericFilledButton(
                onPressed: (isAdding || isAdded)
                    ? null
                    : () => onAddRecommendedTrack(song),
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
