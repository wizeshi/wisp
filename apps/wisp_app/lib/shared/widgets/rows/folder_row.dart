// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';

class FolderRow extends StatelessWidget {
  final PlaylistFolder folder;
  final double width;
  final double height;
  final EdgeInsetsGeometry padding;
  final GenericRowPlayPosition playPosition;
  final bool isCollapsed;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool fromSidebar;

  const FolderRow({
    super.key,
    required this.folder,
    this.width = 160,
    this.height = 48,
    this.padding = EdgeInsets.zero,
    this.playPosition = GenericRowPlayPosition.none,
    this.isCollapsed = false,
    this.trailing,
    this.onTap,
    this.fromSidebar = false,
  });

  Future<void> _toggleFolderState(BuildContext context) async {
    await context.read<LibraryFolderState>().toggleFolderCollapsed(folder.id);
  }

  @override
  Widget build(BuildContext context) {
    final customArtwork = folder.thumbnailPath != null
        ? ArtworkThumbnail(
            source: ArtworkSource.fromUrl(folder.thumbnailPath),
            size: ArtworkSize.small,
            fallbackIcon: Icons.folder,
          )
        : null;

    return Selector2<
      LibraryState,
      LibraryFolderState,
      ({int count, bool collapsed})
    >(
      selector: (context, libraryState, folderState) {
        var count = 0;
        for (final p in libraryState.playlists) {
          if (folderState.folderIdForPlaylist(p.id) == folder.id) count++;
        }
        return (
          count: count,
          collapsed: folderState.isFolderCollapsed(folder.id),
        );
      },
      child: customArtwork,
      builder: (context, data, child) {
        final count = data.count;
        final collapsed = data.collapsed;

        return GenericRow(
          width: width,
          height: height,
          padding: padding,
          playPosition: playPosition,
          isCollapsed: isCollapsed,
          isPinned: folder.isPinned,
          trailing: trailing ??
              Icon(
                collapsed ? Icons.chevron_right : Icons.expand_more,
                color: context.colors.textMuted,
              ),
          title: folder.title,
          subtitle: context.l10n.commonPlaylistCount(count),
          artwork: child ??
              ArtworkThumbnail(
                source: const ArtworkSource.none(),
                size: ArtworkSize.small,
                fallbackIcon: collapsed ? Icons.folder : Icons.folder_open,
              ),
          // If isPlaying is false, we hide the play button overlay, which is what we want for folders.
          isPlaying: false,
          onTap: onTap ?? () => _toggleFolderState(context),
          onPlay: null,
          onSecondaryTapDown: (details) {
            EntityContextMenus.showFolderMenu(
              context,
              folder: folder,
              globalPosition: details.globalPosition,
              fromSidebar: fromSidebar,
            );
          },
          onLongPress: () {
            EntityContextMenus.showFolderMenu(
              context,
              folder: folder,
              fromSidebar: fromSidebar,
            );
          },
        );
      },
    );
  }
}
