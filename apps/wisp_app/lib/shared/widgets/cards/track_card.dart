// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/playback/playback_selectors.dart';
import 'generic_card.dart';

class TrackCard extends StatelessWidget {
  final GenericSong track;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;
  final double? width;

  const TrackCard({
    super.key,
    required this.track,
    required this.onTap,
    required this.onPlay,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    return GenericCard(
      title: track.title,
      subtitle: track.artists.map((artist) => artist.name).join(', '),
      artwork: ArtworkThumbnail(
        source: ArtworkSource.fromUrl(track.thumbnailUrl),
        size: ArtworkSize.large,
        fallbackIcon: Icons.music_note,
        semanticLabel: context.l10n.commonArtworkFor(track.title),
      ),
      isPlayingSelector: (context) => context.watchIsPlayingTrack(track.id),
      onTap: onTap,
      onPlay: onPlay,
      onLongPress: onLongPress,
      onSecondaryTapDown: onSecondaryTapDown,
      width: width,
    );
  }
}
