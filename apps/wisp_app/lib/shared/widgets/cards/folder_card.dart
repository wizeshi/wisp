// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/cards/generic_card.dart';
import 'package:wisp/shared/widgets/menus/entity_context_menus.dart';

class FolderCard extends StatelessWidget {
  final PlaylistFolder folder;
  final VoidCallback onTap;
  final double? width;

  const FolderCard({
    super.key,
    required this.folder,
    required this.onTap,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final artwork = ArtworkThumbnail(
      source: folder.thumbnailPath != null
          ? ArtworkSource.fromUrl(folder.thumbnailPath)
          : const ArtworkSource.none(),
      size: ArtworkSize.large,
      fallbackIcon: Icons.folder,
      semanticLabel: context.l10n.commonFolderSemantics(folder.title),
    );

    return Selector2<LibraryState, LibraryFolderState, int>(
      selector: (context, libraryState, folderState) {
        var count = 0;
        for (final p in libraryState.playlists) {
          if (folderState.folderIdForPlaylist(p.id) == folder.id) count++;
        }
        return count;
      },
      child: artwork,
      builder: (context, count, child) {
        return GenericCard(
          title: folder.title,
          subtitle: context.l10n.commonPlaylistCount(count),
          artwork: child!,
          isPlaying: false,
          isPinned: folder.isPinned,
          onTap: onTap,
          onPlay: null,
          onSecondaryTapDown: (details) {
            EntityContextMenus.showFolderMenu(
              context,
              folder: folder,
              globalPosition: details.globalPosition,
            );
          },
          onLongPress: () {
            EntityContextMenus.showFolderMenu(context, folder: folder);
          },
          width: width,
        );
      },
    );
  }
}
