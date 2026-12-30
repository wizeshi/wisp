// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/playback/services/playlist_playback_helper.dart';
import 'package:wisp/features/navigation/views/list/view.dart' show SharedListType;
import 'package:wisp/shared/widgets/artwork/liked_songs_art.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';

import 'package:wisp/data/cache/playlist_cover_store.dart';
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
  final bool fromSidebar;

  const PlaylistCard({
    super.key,
    required this.playlist,
    this.subtitle,
    this.width,
    this.onTap,
    this.fromSidebar = false,
  });

  factory PlaylistCard.fromSimplePlaylist({
    Key? key,
    required GenericSimplePlaylist playlist,
    String? subtitle,
    double? width,
    VoidCallback? onTap,
    bool fromSidebar = false,
  }) {
    return PlaylistCard(
      key: key,
      playlist: playlist.toPlaylist(),
      subtitle: subtitle,
      width: width,
      onTap: onTap,
      fromSidebar: fromSidebar,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLiked =
        playlist.title == "Liked Songs" || isLikedSongsPlaylistId(playlist.id);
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
                child: const LikedSongsArt(),
              )
            : ArtworkThumbnail(
                source: ArtworkSource.fromUrl(effectiveUrl),
                size: ArtworkSize.large,
                fallbackIcon: Icons.playlist_play,
                semanticLabel: context.l10n.commonArtworkFor(playlist.title),
              );
        return GenericCard(
          title: playlist.title,
          subtitle: subtitle ?? playlistSubtitle(playlist),
          artwork: art,
          isPlayingSelector: (context) => context.watchIsPlayingPlaylist(
            playlistId: playlist.id,
            playlistTitle: playlist.title,
          ),
          isPinned: playlist.isPinned,
          onTap: onTap ??
              () {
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
          width: width,
        );
      },
    );
  }
}
