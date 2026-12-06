// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/playback/services/playlist_playback_helper.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/playback/playback_selectors.dart';
import 'generic_card.dart';

String playlistSubtitle(GenericPlaylist playlist) {
  final author = playlist.author.displayName.trim();
  final description = playlist.description?.trim() ?? '';
  if (author.toLowerCase() == playlist.source.toLowerCase() && description.isNotEmpty) {
    return description;
  }
  if (author.isEmpty && description.isNotEmpty) {
    return description;
  }
  return author;
}

class PlaylistCard extends StatelessWidget {
  final GenericPlaylist playlist;
  final String? subtitle;
  final double? width;
  final VoidCallback? onTap;

  const PlaylistCard({
    super.key,
    required this.playlist,
    this.subtitle,
    this.width,
    this.onTap,
  });

  factory PlaylistCard.fromSimplePlaylist({
    Key? key,
    required GenericSimplePlaylist playlist,
    String? subtitle,
    double? width,
    VoidCallback? onTap,
  }) {
    return PlaylistCard(
      key: key,
      playlist: playlist.toPlaylist(),
      subtitle: subtitle,
      width: width,
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPlaying = context.watchIsPlayingPlaylist(
      playlistId: playlist.id,
      playlistTitle: playlist.title,
    );
    final isLiked =
        playlist.title == "Liked Songs" || isLikedSongsPlaylistId(playlist.id);
    return GenericCard(
      title: playlist.title,
      subtitle: subtitle ?? playlistSubtitle(playlist),
      artwork: isLiked
          ? ClipRRect(
              borderRadius: context.tokens.artworkRadius,
              child: const LikedSongsArt(),
            )
          : ArtworkThumbnail(
              source: ArtworkSource.fromUrl(playlist.thumbnailUrl),
              size: ArtworkSize.large,
              fallbackIcon: Icons.playlist_play,
              semanticLabel: 'Artwork for ${playlist.title}',
            ),
      isPlaying: isPlaying,
      isPinned: playlist.isPinned,
      onTap: onTap ??
          () {
            if (playlist.source.toLowerCase() == 'spotify' &&
                playlist.title == "DJ" &&
                playlist.author.displayName == "Spotify") {
              AppNavigation.instance.navigateToDJView(context);
            } else {
              AppNavigation.instance.openSharedList(
                context,
                id: playlist.id,
                type: SharedListType.playlist,
                initialTitle: playlist.title,
                initialThumbnailUrl: playlist.thumbnailUrl,
                source: playlist.source,
              );
            }
          },
      onPlay: () => PlaylistPlaybackHelper.togglePlaylistPlayback(context, playlist),
      onDoubleTap: () => PlaylistPlaybackHelper.playPlaylist(context, playlist),
      onSecondaryTapDown: (details) {
        EntityContextMenus.showPlaylistMenu(
          context,
          playlist: playlist,
          globalPosition: details.globalPosition,
        );
      },
      onLongPress: () {
        EntityContextMenus.showPlaylistMenu(context, playlist: playlist);
      },
      width: width,
    );
  }
}
