// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/cache/playlist_cover_store.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/library_write_coordinator.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/menus/playlist_folder_modals.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// Searchable "Add to Playlist" picker with folder drill-down, multi-track
/// batch support, editable-playlist filtering, and create->auto-add chaining.
class PlaylistPickerDialog extends StatefulWidget {
  final List<GenericSong> tracks;
  final String? title;

  const PlaylistPickerDialog({
    super.key,
    required this.tracks,
    this.title,
  });

  static Future<void> show(
    BuildContext context, {
    required List<GenericSong> tracks,
    String? title,
  }) async {
    if (tracks.isEmpty) {
      context.showWarningAlert(context.l10n.menuNoTracksSelected);
      return;
    }
    if (isMobilePlatform) {
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: context.colors.surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (_) => FractionallySizedBox(
          heightFactor: 0.72,
          child: PlaylistPickerDialog(tracks: tracks, title: title),
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => Dialog(
        backgroundColor: context.colors.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SizedBox(
          width: 400,
          height: 500,
          child: PlaylistPickerDialog(tracks: tracks, title: title),
        ),
      ),
    );
  }

  @override
  State<PlaylistPickerDialog> createState() => _PlaylistPickerDialogState();
}

class _PlaylistPickerDialogState extends State<PlaylistPickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  PlaylistFolder? _activeFolder;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<GenericPlaylist> _editablePlaylists(
    LibraryState library,
    LocalPlaylistState local,
    MetadataManager metadata,
  ) {
    final userId = metadata.userId?.trim().toLowerCase() ?? '';
    final userName = metadata.userDisplayName?.trim().toLowerCase() ?? '';
    final allowRemote = metadata.allowWriting;

    return library.playlists.where((p) {
      if (isLikedSongsPlaylistId(p.id)) return false;
      final isLocal = local.isLocalPlaylistId(p.id);
      if (isLocal) return true;
      if (!allowRemote) return false;
      if (library.isPlaylistEditable(p.id)) return true;
      if (userId.isNotEmpty && p.author.id.trim().toLowerCase() == userId) {
        return true;
      }
      if (userName.isNotEmpty &&
          p.author.displayName.trim().toLowerCase() == userName) {
        return true;
      }
      return false;
    }).toList();
  }

  Future<void> _onSelectPlaylist(GenericPlaylist playlist) async {
    final local = context.read<LocalPlaylistState>();
    final isLocal = local.isLocalPlaylistId(playlist.id);
    final coordinator = context.read<LibraryWriteCoordinator>();

    final result = await coordinator.execute(
      AddTracksToPlaylistMutation(
        playlistId: playlist.id,
        source: playlist.source,
        tracks: widget.tracks,
        isLocal: isLocal,
      ),
    );
    if (!mounted) return;
    if (result.success) {
      context.showSuccessAlert(
        widget.tracks.length == 1
            ? 'Added to ${playlist.title}'
            : 'Added ${widget.tracks.length} songs to ${playlist.title}',
      );
      Navigator.of(context).pop();
    } else if (result.blocked) {
      context.showWarningAlert(result.message);
    } else {
      context.showErrorAlert(result.message);
    }
  }

  Future<void> _onNewPlaylist() async {
    final created = await PlaylistFolderModals.showCreatePlaylistDialog(
      context,
      initialTracks: widget.tracks,
    );
    if (created != null && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final library = context.watch<LibraryState>();
    final local = context.watch<LocalPlaylistState>();
    final folderState = context.watch<LibraryFolderState>();
    final metadata = context.watch<MetadataManager>();
    final coverStore = context.watch<PlaylistCoverStore>();

    final editable = _editablePlaylists(library, local, metadata);
    final q = _query.trim().toLowerCase();

    final activeCartridgeId =
        library.selectedCartridgeId.isNotEmpty ? library.selectedCartridgeId : null;
    final scopedFolders = folderState.foldersForCartridge(activeCartridgeId);
    final folders = _activeFolder == null && q.isEmpty
        ? scopedFolders.where((f) {
            return editable.any(
              (p) => folderState.folderIdForPlaylist(p.id) == f.id,
            );
          }).toList()
        : const <PlaylistFolder>[];

    final visiblePlaylists = editable.where((p) {
      if (q.isNotEmpty) return p.title.toLowerCase().contains(q);
      final assignedFolder = folderState.folderIdForPlaylist(p.id);
      if (_activeFolder != null) {
        return assignedFolder == _activeFolder!.id;
      }
      return assignedFolder == null ||
          !scopedFolders.any((f) => f.id == assignedFolder);
    }).toList();

    final headerLabel = widget.title ??
        (widget.tracks.length == 1
            ? context.l10n.menuAddToPlaylistTitle
            : 'Add ${widget.tracks.length} songs to playlist');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (_activeFolder != null)
                GenericIconButton(
                  icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                  onPressed: () => setState(() => _activeFolder = null),
                ),
              Expanded(
                child: Text(
                  _activeFolder?.title ?? headerLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              GenericIconButton(
                icon: Icon(Icons.close, color: colors.textSecondary),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchController,
            onChanged: (v) => setState(() => _query = v),
            style: TextStyle(color: colors.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Find a playlist',
              hintStyle: TextStyle(color: colors.textMuted),
              prefixIcon: Icon(Icons.search, color: colors.textMuted, size: 20),
              filled: true,
              fillColor: colors.inputFill,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            dense: true,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            leading: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: colors.surfaceSubtle,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(Icons.add, color: colors.textPrimary, size: 20),
            ),
            title: Text(
              'New playlist',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            onTap: _onNewPlaylist,
          ),
          const Divider(height: 12),
          Expanded(
            child: (folders.isEmpty && visiblePlaylists.isEmpty)
                ? Center(
                    child: Text(
                      q.isNotEmpty
                          ? 'No matching editable playlists'
                          : 'No editable playlists found',
                      style: TextStyle(color: colors.textMuted, fontSize: 13),
                    ),
                  )
                : WispListView(
                    children: [
                      for (final folder in folders)
                        ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          leading: Icon(
                            Icons.folder_outlined,
                            color: colors.textSecondary,
                          ),
                          title: Text(
                            folder.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colors.textPrimary),
                          ),
                          trailing: Icon(
                            Icons.chevron_right,
                            color: colors.textMuted,
                            size: 18,
                          ),
                          onTap: () => setState(() => _activeFolder = folder),
                        ),
                      for (final playlist in visiblePlaylists)
                        ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          leading: ArtworkThumbnail(
                            source: ArtworkSource.fromUrl(
                              coverStore.resolveCover(
                                playlist.id,
                                playlist.thumbnailUrl,
                              ),
                            ),
                            size: ArtworkSize.tiny,
                            sizeOverride: 34,
                            borderRadius: BorderRadius.circular(6),
                            fallbackIcon: Icons.playlist_play,
                          ),
                          title: Text(
                            playlist.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colors.textPrimary),
                          ),
                          subtitle: playlist.total != null
                              ? Text(
                                  '${playlist.total} songs',
                                  style: TextStyle(
                                    color: colors.textMuted,
                                    fontSize: 11,
                                  ),
                                )
                              : null,
                          onTap: () => _onSelectPlaylist(playlist),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
