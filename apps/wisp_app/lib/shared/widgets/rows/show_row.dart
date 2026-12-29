// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';

class ShowRow extends StatelessWidget {
  final GenericShow show;
  final double width;
  final double height;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final bool showSubtitle;
  final bool isCollapsed;

  const ShowRow({
    super.key,
    required this.show,
    this.width = 160,
    this.height = 48,
    this.padding = EdgeInsets.zero,
    this.backgroundColor,
    this.showSubtitle = true,
    this.isCollapsed = false,
  });

  factory ShowRow.fromSimpleShow({
    Key? key,
    required GenericSimpleShow show,
    double width = 160,
    double height = 48,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
    Color? backgroundColor,
    bool showSubtitle = true,
    bool isCollapsed = false,
  }) {
    return ShowRow(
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
      width: width,
      height: height,
      padding: padding,
      backgroundColor: backgroundColor,
      showSubtitle: showSubtitle,
      isCollapsed: isCollapsed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final kindLabel = show.isAudiobook ? 'Audiobook' : 'Podcast';
    final pub = show.publisher.trim();
    final subtitle = pub.isNotEmpty ? '$kindLabel • $pub' : kindLabel;

    return GenericRow(
      title: show.title,
      subtitle: subtitle,
      width: width,
      height: height,
      padding: padding,
      backgroundColor: backgroundColor,
      showSubtitle: showSubtitle,
      isCollapsed: isCollapsed,
      isPinned: show.isPinned,
      playPosition: GenericRowPlayPosition.none,
      artwork: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: height - 8,
          height: height - 8,
          child: ArtworkThumbnail(
            source: ArtworkSource.fromUrl(show.thumbnailUrl),
            size: ArtworkSize.small,
            fit: BoxFit.cover,
            placeholder: ColoredBox(
              color: colors.surfaceSubtle,
              child: Icon(
                Icons.podcasts_rounded,
                color: colors.textMuted,
                size: 18,
              ),
            ),
          ),
        ),
      ),
      onTap: () => AppNavigation.instance.openShow(
        context,
        showId: show.id,
        source: show.source,
      ),
    );
  }
}
