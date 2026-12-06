// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_models.dart';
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
    return Selector<LibraryState, List<GenericPlaylist>>(
      selector: (context, state) => state.playlists,
      builder: (context, playlists, child) {
        final folderIdForPlaylist = context
            .select<LibraryFolderState, String? Function(String)>(
              (state) => state.folderIdForPlaylist,
            );
        final count = playlists
            .where((p) => folderIdForPlaylist(p.id) == folder.id)
            .length;

        return GenericCard(
          title: folder.title,
          subtitle: '$count playlist${count == 1 ? '' : 's'}',
          artwork: ArtworkThumbnail(
            source: folder.thumbnailPath != null
                ? ArtworkSource.fromUrl(folder.thumbnailPath)
                : const ArtworkSource.none(),
            size: ArtworkSize.large,
            fallbackIcon: Icons.folder,
            semanticLabel: 'Folder ${folder.title}',
          ),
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
