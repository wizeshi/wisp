// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/playback/playback_selectors.dart';

class ArtistRow extends StatelessWidget {
  final GenericSimpleArtist artist;
  final double width;
  final double height;
  final EdgeInsetsGeometry padding;
  final GenericRowPlayPosition playPosition;

  final String? subtitle;
  final Color? backgroundColor;
  final bool showSubtitle;
  final bool isCollapsed;

  const ArtistRow({
    super.key,
    required this.artist,
    this.subtitle,
    this.width = 160,
    this.height = 48,
    this.padding = EdgeInsets.zero,
    this.playPosition = GenericRowPlayPosition.end,
    this.backgroundColor,
    this.showSubtitle = true,
    this.isCollapsed = false,
  });

  Future<void> _startArtistPlayback(BuildContext context) async {
    final coordinator = context.read<PlaybackCoordinator>();
    final metadataManager = context.read<MetadataManager>();

    try {
      final fullArtist = await metadataManager.getArtistInfo(
        artist.id,
        source: artist.source,
      );
      final tracks = fullArtist.topSongs;
      if (tracks.isEmpty) return;
      if (context.mounted) {
        await coordinator.setQueue(
          tracks,
          startIndex: 0,
          play: true,
          playbackContext: PlaybackContext(
            type: PlaybackContextType.artist,
            name: fullArtist.name,
            id: fullArtist.id,
            source: fullArtist.source,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _toggleArtistPlayback(BuildContext context) async {
    final coordinator = context.read<PlaybackCoordinator>();
    final audioHandler = coordinator.audioHandler;
    // Check if artist is currently active, and if so, whether it's playing or paused. If it's active and playing, pause it; otherwise, play it.
    if (audioHandler != null) {
      if (audioHandler.playbackContext?.type == PlaybackContextType.artist &&
          audioHandler.playbackContext?.id == artist.id) {
        if (coordinator.effectiveIsPlaying) {
          return coordinator.pause();
        } else {
          return coordinator.play();
        }
      } else {
        // Artist is not active, so play it.
        return _startArtistPlayback(context);
      }
    }
  }

  Future<void> _playArtist(BuildContext context) async {
    final coordinator = context.read<PlaybackCoordinator>();
    final audioHandler = coordinator.audioHandler;
    if (audioHandler != null &&
        audioHandler.playbackContext?.type == PlaybackContextType.artist &&
        audioHandler.playbackContext?.id == artist.id) {
      if (!coordinator.effectiveIsPlaying) {
        return coordinator.play();
      }
      return _startArtistPlayback(context);
    }
    return _startArtistPlayback(context);
  }

  @override
  Widget build(BuildContext context) {
    return GenericRow(
      width: width,
      height: height,
      padding: padding,
      playPosition: playPosition,
      backgroundColor: backgroundColor,
      showSubtitle: showSubtitle,
      isCollapsed: isCollapsed,
      isPinned: artist.isPinned,
      title: artist.name,
      subtitle: subtitle ?? context.l10n.commonArtist,
      artwork: ArtworkThumbnail(
        source: ArtworkSource.fromUrl(artist.thumbnailUrl),
        size: ArtworkSize.small,
        sizeOverride: height,
        shape: ArtworkShape.circle,
        fallbackIcon: Icons.person,
        semanticLabel: context.l10n.commonPhotoOf(artist.name),
      ),
      isPlayingSelector: (context) => context.watchIsPlayingArtist(
        artistId: artist.id,
        artistName: artist.name,
      ),
      onTap: () => AppNavigation.instance.openArtist(
        context,
        artistId: artist.id,
        source: artist.source,
      ),
      onPlay: () => _toggleArtistPlayback(context),
      onDoubleTap: () => _playArtist(context),
      onSecondaryTapDown: (details) {
        EntityContextMenus.showArtistMenu(
          context,
          artist: artist,
          globalPosition: details.globalPosition,
        );
      },
      onLongPress: () {
        EntityContextMenus.showArtistMenu(context, artist: artist);
      },
    );
  }
}
