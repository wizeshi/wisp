// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/playback/services/playlist_playback_helper.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/core/utils/liked_songs.dart';

import 'package:wisp/data/cache/playlist_cover_store.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart'
    show playlistSubtitle;
import 'package:wisp/shared/widgets/playback/playback_selectors.dart';

class PlaylistRow extends StatelessWidget {
  final GenericPlaylist playlist;
  final double width;
  final double height;
  final EdgeInsetsGeometry padding;
  final GenericRowPlayPosition playPosition;
  final Color? backgroundColor;
  final bool showSubtitle;
  final bool isCollapsed;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool fromSidebar;

  const PlaylistRow({
    super.key,
    required this.playlist,
    this.width = 160,
    this.height = 48,
    this.padding = EdgeInsets.zero,
    this.playPosition = GenericRowPlayPosition.end,
    this.backgroundColor,
    this.showSubtitle = true,
    this.isCollapsed = false,
    this.trailing,
    this.onTap,
    this.fromSidebar = false,
  });

  @override
  Widget build(BuildContext context) {
    final isLiked = isLikedSongsPlaylistId(playlist.id);
    return ListenableBuilder(
      listenable: PlaylistCoverStore.instance,
      builder: (context, _) {
        final customCover =
            PlaylistCoverStore.instance.getCustomCoverPath(playlist.id);
        final effectiveUrl = (customCover != null && customCover.isNotEmpty)
            ? customCover
            : playlist.thumbnailUrl;
        final Widget art = (isLiked && customCover == null)
            ? ClipRRect(
                borderRadius: context.tokens.artworkRadius,
                child: LikedSongsArt(size: height),
              )
            : ArtworkThumbnail(
                source: ArtworkSource.fromUrl(effectiveUrl),
                size: ArtworkSize.small,
                sizeOverride: height,
                fallbackIcon: Icons.playlist_play,
                semanticLabel: context.l10n.commonArtworkFor(playlist.title),
              );
        return GenericRow(
          width: width,
          height: height,
          padding: padding,
          playPosition: playPosition,
          backgroundColor: backgroundColor,
          showSubtitle: showSubtitle,
          isCollapsed: isCollapsed,
          isPinned: playlist.isPinned,
          trailing: trailing,
          title: playlist.title,
          subtitle: playlistSubtitle(playlist),
          artwork: art,
          isPlayingSelector: (context) => context.watchIsPlayingPlaylist(
            playlistId: playlist.id,
            playlistTitle: playlist.title,
          ),
          onTap: onTap ?? () {
            AppNavigation.instance.openSharedList(
              context,
              id: playlist.id,
              type: SharedListType.playlist,
              initialTitle: playlist.title,
              initialThumbnailUrl: effectiveUrl,
              source: playlist.source,
            );
          },
          onPlay: () =>
              PlaylistPlaybackHelper.togglePlaylistPlayback(context, playlist),
          onDoubleTap: () =>
              PlaylistPlaybackHelper.playPlaylist(context, playlist),
          onSecondaryTapDown: (details) {
            EntityContextMenus.showPlaylistMenu(
              context,
              playlist: playlist,
              globalPosition: details.globalPosition,
              fromSidebar: fromSidebar,
            );
          },
          onLongPress: () {
            EntityContextMenus.showPlaylistMenu(
              context,
              playlist: playlist,
              fromSidebar: fromSidebar,
            );
          },
        );
      },
    );
  }
}
