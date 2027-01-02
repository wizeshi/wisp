// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
import 'package:wisp/shared/widgets/rows/episode_row.dart';
import 'generic_card.dart';

class EpisodeCard extends StatelessWidget {
  final GenericEpisode episode;
  final String? subtitle;
  final double? width;

  const EpisodeCard({
    super.key,
    required this.episode,
    this.subtitle,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedSubtitle = subtitle ?? _buildSubtitle(context.l10n);
    return GenericCard(
      width: width,
      title: episode.title,
      subtitle: resolvedSubtitle,
      artwork: _EpisodeCardArtwork(thumbnailUrl: episode.thumbnailUrl),
      onTap: () => AppNavigation.instance.openEpisode(
        context,
        episodeId: episode.id,
        source: episode.source,
      ),
      onPlay: episode.isVideoOnly
          ? null
          : () => unawaited(
              context.read<PlaybackCoordinator>().setQueue(
                [episode.toSong()],
                startIndex: 0,
                play: true,
                playbackContext: PlaybackContext(
                  type: PlaybackContextType.show,
                  id: episode.showId,
                  name: episode.showName,
                  source: episode.source,
                ),
              ),
            ),
      onLongPress: () => EntityContextMenus.showEpisodeMenu(
        context,
        episode: episode,
      ),
      onSecondaryTapDown: (details) => EntityContextMenus.showEpisodeMenu(
        context,
        episode: episode,
        globalPosition: details.globalPosition,
      ),
    );
  }

  String _buildSubtitle(AppLocalizations l10n) {
    final parts = <String>[];
    final showName = episode.showName.trim();
    if (showName.isNotEmpty) {
      parts.add(showName);
    } else if (episode.publisher.trim().isNotEmpty) {
      parts.add(episode.publisher.trim());
    } else {
      parts.add(l10n.commonPodcast);
    }
    if (episode.durationSecs > 0) {
      parts.add(formatEpisodeDuration(episode.durationSecs, l10n: l10n));
    }
    return parts.join(' • ');
  }
}

class _EpisodeCardArtwork extends StatelessWidget {
  final String thumbnailUrl;

  const _EpisodeCardArtwork({required this.thumbnailUrl});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ArtworkThumbnail(
      source: ArtworkSource.fromUrl(thumbnailUrl),
      size: ArtworkSize.large,
      borderRadius: context.tokens.artworkRadius,
      fit: BoxFit.cover,
      placeholder: ColoredBox(
        color: colors.surfaceSubtle,
        child: Center(
          child: Icon(
            Icons.podcasts_rounded,
            color: colors.textMuted,
            size: 32,
          ),
        ),
      ),
    );
  }
}
