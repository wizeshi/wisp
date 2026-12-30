// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';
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
    final l10n = context.l10n;
    final kindLabel = show.isAudiobook ? l10n.commonAudiobook : l10n.commonPodcast;
    final pub = show.publisher.trim();
    final subtitle = pub.isNotEmpty
        ? l10n.commonKindPublisher(kindLabel, pub)
        : kindLabel;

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
      artwork: ArtworkThumbnail(
        source: ArtworkSource.fromUrl(show.thumbnailUrl),
        size: ArtworkSize.small,
        sizeOverride: height,
        fallbackIcon: Icons.podcasts_rounded,
        semanticLabel: l10n.commonArtworkFor(show.title),
      ),
      onTap: () => AppNavigation.instance.openShow(
        context,
        showId: show.id,
        source: show.source,
      ),
      onSecondaryTapDown: (details) => EntityContextMenus.showShowMenu(
        context,
        show: show,
        globalPosition: details.globalPosition,
      ),
      onLongPress: () => EntityContextMenus.showShowMenu(
        context,
        show: show,
      ),
    );
  }
}
