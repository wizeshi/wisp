// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'generic_card.dart';

class ShowCard extends StatelessWidget {
  final GenericShow show;
  final String? subtitle;
  final double? width;

  const ShowCard({
    super.key,
    required this.show,
    this.subtitle,
    this.width,
  });

  factory ShowCard.fromSimpleShow({
    Key? key,
    required GenericSimpleShow show,
    String? subtitle,
    double? width,
  }) {
    return ShowCard(
      key: key,
      show: GenericShow(
        id: show.id,
        source: show.source,
        title: show.title,
        publisher: show.publisher,
        thumbnailUrl: show.thumbnailUrl,
        isAudiobook: show.isAudiobook,
        isPodcast: !show.isAudiobook,
      ),
      subtitle: subtitle,
      width: width,
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolvedSubtitle = subtitle ?? _buildSubtitle(context.l10n);
    return GenericCard(
      width: width,
      title: show.title,
      subtitle: resolvedSubtitle,
      isPinned: show.isPinned,
      artwork: _ShowCardArtwork(thumbnailUrl: show.thumbnailUrl),
      onTap: () => AppNavigation.instance.openShow(
        context,
        showId: show.id,
        source: show.source,
      ),
    );
  }

  String _buildSubtitle(AppLocalizations l10n) {
    final pub = show.publisher.trim();
    if (show.isAudiobook) {
      return pub.isNotEmpty
          ? l10n.commonAudiobookPublisher(pub)
          : l10n.commonAudiobook;
    }
    return pub.isNotEmpty ? pub : l10n.commonPodcast;
  }
}

class _ShowCardArtwork extends StatelessWidget {
  final String thumbnailUrl;

  const _ShowCardArtwork({required this.thumbnailUrl});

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
