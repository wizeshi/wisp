// Copyright © 2026 wizeshi

/// Expanded desktop grid-based library view replacing sidebar + main content.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_item_builder.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/shared/widgets/cards/album_card.dart';
import 'package:wisp/shared/widgets/cards/artist_card.dart';
import 'package:wisp/shared/widgets/cards/folder_card.dart';
import 'package:wisp/shared/widgets/cartridges/cartridge_selector.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart';
import 'package:wisp/shared/widgets/cards/show_card.dart';
import 'package:wisp/shared/widgets/cards/track_card.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/menus/playlist_folder_modals.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class ExpandedLibraryView extends StatefulWidget {
  final LibraryView selectedView;
  final ValueChanged<LibraryView> onViewChanged;
  final VoidCallback onCollapse;

  const ExpandedLibraryView({
    super.key,
    required this.selectedView,
    required this.onViewChanged,
    required this.onCollapse,
  });

  @override
  State<ExpandedLibraryView> createState() => _ExpandedLibraryViewState();
}

class _ExpandedLibraryViewState extends State<ExpandedLibraryView> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _gridController = ScrollController();

  String? _activeFolderId;
  String _searchQuery = '';

  List<LibraryDisplayEntry>? _cachedEntries;
  LibraryView? _lastSelectedView;
  String? _lastEffectiveFolderId;
  String? _lastSearchQuery;

  LibraryState? _libraryStateRef;
  LibraryFolderState? _folderStateRef;
  LocalPlaylistState? _localPlaylistStateRef;

  void _invalidateEntriesCache() {
    _cachedEntries = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lib = context.read<LibraryState>();
    if (!identical(_libraryStateRef, lib)) {
      _libraryStateRef?.removeListener(_invalidateEntriesCache);
      _libraryStateRef = lib;
      lib.addListener(_invalidateEntriesCache);
      _cachedEntries = null;
    }
    final folders = context.read<LibraryFolderState>();
    if (!identical(_folderStateRef, folders)) {
      _folderStateRef?.removeListener(_invalidateEntriesCache);
      _folderStateRef = folders;
      folders.addListener(_invalidateEntriesCache);
      _cachedEntries = null;
    }
    LocalPlaylistState? local;
    try {
      local = context.read<LocalPlaylistState>();
    } catch (_) {
      local = null;
    }
    if (!identical(_localPlaylistStateRef, local)) {
      _localPlaylistStateRef?.removeListener(_invalidateEntriesCache);
      _localPlaylistStateRef = local;
      local?.addListener(_invalidateEntriesCache);
      _cachedEntries = null;
    }
  }

  @override
  void dispose() {
    _libraryStateRef?.removeListener(_invalidateEntriesCache);
    _folderStateRef?.removeListener(_invalidateEntriesCache);
    _localPlaylistStateRef?.removeListener(_invalidateEntriesCache);
    _searchController.dispose();
    _gridController.dispose();
    super.dispose();
  }

  LocalPlaylistState? _maybeWatchLocalPlaylists(BuildContext context) {
    try {
      return context.watch<LocalPlaylistState>();
    } catch (_) {
      return null;
    }
  }

  String _sortModeLabel(LibrarySortMode mode) {
    switch (mode) {
      case LibrarySortMode.recent:
        return AppLocaleService.instance.l10n.navSortRecent;
      case LibrarySortMode.recentlyAdded:
        return AppLocaleService.instance.l10n.navSortRecentlyAdded;
      case LibrarySortMode.alphabetical:
        return AppLocaleService.instance.l10n.navSortAlphabetical;
    }
  }

  void _openFolder(PlaylistFolder folder) {
    setState(() {
      _activeFolderId = folder.id;
      if (_searchController.text.isNotEmpty) {
        _searchController.clear();
        _searchQuery = '';
      }
    });
    if (_gridController.hasClients) {
      _gridController.jumpTo(0);
    }
  }

  void _exitFolder() {
    setState(() {
      _activeFolderId = null;
      if (_searchController.text.isNotEmpty) {
        _searchController.clear();
        _searchQuery = '';
      }
    });
    if (_gridController.hasClients) {
      _gridController.jumpTo(0);
    }
  }

  void _showCreateMenu(BuildContext buttonContext) {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final box = buttonContext.findRenderObject() as RenderBox;
    final position = overlay.globalToLocal(box.localToGlobal(Offset.zero));

    showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      useRootNavigator: true,
      builder: (dialogContext) {
        final colors = dialogContext.colors;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(dialogContext).pop(),
          child: Stack(
            children: [
              Positioned(
                left: (position.dx - 110).clamp(16.0, overlay.size.width - 236),
                top: position.dy + box.size.height + 4,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () {},
                  child: Material(
                    color: colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                    elevation: 6,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 220,
                        maxWidth: 280,
                      ),
                      child: IntrinsicWidth(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildCreateMenuItem(
                                dialogContext,
                                icon: Icons.create_new_folder_outlined,
                                label: context.l10n.modalCreateFolder,
                                onTap: () =>
                                    PlaylistFolderModals.showCreateFolderDialog(
                                      context,
                                    ),
                              ),
                              _buildCreateMenuItem(
                                dialogContext,
                                icon: Icons.playlist_add,
                                label: context.l10n.modalCreatePlaylist,
                                onTap: () => PlaylistFolderModals
                                    .showCreatePlaylistDialog(context),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCreateMenuItem(
    BuildContext dialogContext, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final colors = dialogContext.colors;
    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: () {
        Navigator.of(dialogContext).pop();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: colors.textSecondary, size: 20),
            const SizedBox(width: 12),
            Text(label, style: TextStyle(color: colors.textPrimary)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final libraryState = context.watch<LibraryState>();
    final folderState = context.watch<LibraryFolderState>();
    final localPlaylistState = _maybeWatchLocalPlaylists(context);

    final activeFolder = _activeFolderId != null
        ? folderState.getFolderById(_activeFolderId!)
        : null;
    final effectiveFolderId = activeFolder?.id;

    final List<LibraryDisplayEntry> entries;
    if (_cachedEntries != null &&
        _lastSelectedView == widget.selectedView &&
        _lastEffectiveFolderId == effectiveFolderId &&
        _lastSearchQuery == _searchQuery) {
      entries = _cachedEntries!;
    } else {
      entries = buildExpandedLibraryEntries(
        library: libraryState,
        folderState: folderState,
        localPlaylistState: localPlaylistState,
        view: widget.selectedView,
        activeFolderId: effectiveFolderId,
        searchQuery: _searchQuery,
      );
      _cachedEntries = entries;
      _lastSelectedView = widget.selectedView;
      _lastEffectiveFolderId = effectiveFolderId;
      _lastSearchQuery = _searchQuery;
    }

    final l10n = context.l10n;
    final searchScope = activeFolder?.title ?? l10n.navYourLibrary;

    return Container(
      color: colors.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopHeaderRow(
                  context,
                  libraryState: libraryState,
                  folderState: folderState,
                  activeFolder: activeFolder,
                ),
                const SizedBox(height: 12),
                _buildControlsRow(
                  context,
                  libraryState: libraryState,
                  folderState: folderState,
                  activeFolder: activeFolder,
                  searchScope: searchScope,
                  itemCount: entries.length,
                ),
              ],
            ),
          ),
          if (libraryState.isRefreshing && entries.isNotEmpty)
            const RepaintBoundary(
              child: SizedBox(
                height: 2,
                child: LinearProgressIndicator(minHeight: 2),
              ),
            ),
          Expanded(
            child: _buildGridContent(
              context,
              entries: entries,
              libraryState: libraryState,
              folderState: folderState,
              activeFolder: activeFolder,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopHeaderRow(
    BuildContext context, {
    required LibraryState libraryState,
    required LibraryFolderState folderState,
    required PlaylistFolder? activeFolder,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;

    Widget leftTitle;
    if (activeFolder == null) {
      leftTitle = Text(
        l10n.navYourLibrary,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: colors.textPrimary,
        ),
      );
    } else {
      final headerRow = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GenericIconButton(
            tooltip: l10n.navBackToYourLibrary,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            icon: Icon(Icons.arrow_back, color: colors.textPrimary, size: 20),
            onPressed: _exitFolder,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              activeFolder.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      );

      // Dragging a playlist back onto the folder header moves it out to root.
      leftTitle = DragTarget<_ExpandedPlaylistDragData>(
        onWillAcceptWithDetails: (details) => details.data.folderId != null,
        onAcceptWithDetails: (details) {
          final playlistId = details.data.playlistId;
          folderState.assignPlaylistToFolder(playlistId, null);
          unawaited(
            context.read<MetadataManager>().removePlaylistFromFolder(
              playlistId: playlistId,
            ),
          );
        },
        builder: (context, candidate, rejected) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: candidate.isNotEmpty
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.border),
                  )
                : null,
            child: headerRow,
          );
        },
      );
    }

    final libraryCartridges = context
        .select<MetadataManager, List<MetadataCartridge>>(
          (m) => m.getCartridgesWithCapability(MetadataCapability.library),
        );
    return Row(
      children: [
        Expanded(child: leftTitle),
        if (libraryCartridges.length > 1) ...[
          CartridgeSelector(
            cartridges: libraryCartridges,
            selectedId: libraryState.selectedCartridgeId,
            compact: true,
            onChanged: (id) => unawaited(libraryState.setSelectedCartridge(id)),
          ),
          const SizedBox(width: 6),
        ],
        GenericIconButton(
          tooltip: l10n.navRefreshLibrary,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          icon: Icon(
            Icons.refresh,
            color: libraryState.isRefreshing
                ? colors.textMuted
                : colors.textSecondary,
            size: 18,
          ),
          onPressed: libraryState.isRefreshing
              ? null
              : () => unawaited(
                  libraryState.loadLibrary(
                    policy: MetadataFetchPolicy.refreshAlways,
                  ),
                ),
        ),
        const SizedBox(width: 6),
        Builder(
          builder: (buttonContext) {
            return GenericFilledButton.icon(
              label: Text(
                l10n.commonCreate,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              backgroundColor: colors.inputFill,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              icon: Icon(Icons.add, color: colors.textPrimary, size: 18),
              onPressed: () => _showCreateMenu(buttonContext),
            );
          },
        ),
        const SizedBox(width: 6),
        GenericIconButton(
          tooltip: l10n.navCollapseYourLibrary,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          icon: Icon(
            Icons.close_fullscreen,
            color: colors.textSecondary,
            size: 18,
          ),
          onPressed: widget.onCollapse,
        ),
      ],
    );
  }

  Widget _buildControlsRow(
    BuildContext context, {
    required LibraryState libraryState,
    required LibraryFolderState folderState,
    required PlaylistFolder? activeFolder,
    required String searchScope,
    required int itemCount,
  }) {
    final colors = context.colors;

    final l10n = context.l10n;
    final Widget leftControls = activeFolder == null
        ? WispSingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterPill(context, LibraryView.playlists, l10n.commonPlaylists),
                const SizedBox(width: 8),
                _buildFilterPill(context, LibraryView.albums, l10n.commonAlbums),
                const SizedBox(width: 8),
                _buildFilterPill(context, LibraryView.artists, l10n.commonArtists),
                const SizedBox(width: 8),
                _buildFilterPill(context, LibraryView.podcasts, l10n.commonPodcasts),
              ],
            ),
          )
        : Text(
            l10n.commonPlaylistCount(itemCount),
            style: TextStyle(fontSize: 13, color: colors.textSecondary),
          );

    final searchField = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 240),
      child: SizedBox(
        height: 36,
        child: TextField(
          controller: _searchController,
          onChanged: (value) => setState(() => _searchQuery = value),
          style: TextStyle(fontSize: 13, color: colors.textPrimary),
          decoration: InputDecoration(
            hintText: l10n.navSearchInScope(searchScope),
            hintStyle: TextStyle(fontSize: 13, color: colors.textMuted),
            prefixIcon: Icon(Icons.search, size: 16, color: colors.textMuted),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 34,
              minHeight: 34,
            ),
            suffixIcon: _searchQuery.isEmpty
                ? null
                : GenericIconButton(
                    tooltip: l10n.navClearSearch,
                    padding: EdgeInsets.zero,
                    iconSize: 16,
                    icon: Icon(Icons.close, size: 16, color: colors.textMuted),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                  ),
            isDense: true,
            filled: true,
            fillColor: colors.inputFill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    );

    final sortButton = MouseRegion(
      cursor: SystemMouseCursors.click,
      child: PopupMenuButton<LibrarySortMode>(
        tooltip: l10n.navSortLibrary,
        color: colors.surfaceElevated,
        onSelected: (mode) => unawaited(libraryState.setSortModeAndReload(mode)),
        itemBuilder: (menuContext) {
          final textStyle = TextStyle(color: menuContext.colors.textPrimary);
          return [
            PopupMenuItem(
              value: LibrarySortMode.recent,
              child: Text(menuContext.l10n.navSortRecent, style: textStyle),
            ),
            PopupMenuItem(
              value: LibrarySortMode.recentlyAdded,
              child: Text(menuContext.l10n.navSortRecentlyAdded, style: textStyle),
            ),
            PopupMenuItem(
              value: LibrarySortMode.alphabetical,
              child: Text(menuContext.l10n.navSortAlphabetical, style: textStyle),
            ),
          ];
        },
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: colors.inputFill,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.sort, size: 16, color: colors.textSecondary),
              const SizedBox(width: 6),
              Text(
                _sortModeLabel(folderState.sortMode),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.arrow_drop_down, size: 18, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 520) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              leftControls,
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: searchField),
                  const SizedBox(width: 10),
                  sortButton,
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: leftControls),
            const SizedBox(width: 12),
            SizedBox(
              width: (constraints.maxWidth * 0.35).clamp(160.0, 240.0),
              child: searchField,
            ),
            const SizedBox(width: 10),
            sortButton,
          ],
        );
      },
    );
  }

  Widget _buildFilterPill(
    BuildContext context,
    LibraryView view,
    String label,
  ) {
    final isSelected = widget.selectedView == view;
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;

    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: isSelected ? colorScheme.onPrimary : colors.textPrimary,
          fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      selected: isSelected,
      onSelected: (_) {
        widget.onViewChanged(isSelected ? LibraryView.all : view);
      },
      backgroundColor: colors.isDark
          ? colors.surfaceElevated
          : colors.surfaceSubtle,
      selectedColor: colorScheme.primary,
      showCheckmark: false,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );
  }

  Widget _buildGridContent(
    BuildContext context, {
    required List<LibraryDisplayEntry> entries,
    required LibraryState libraryState,
    required LibraryFolderState folderState,
    required PlaylistFolder? activeFolder,
  }) {
    final colors = context.colors;

    if (libraryState.isLoading && entries.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (entries.isEmpty) {
      final l10n = context.l10n;
      final String emptyMessage;
      if (_searchQuery.trim().isNotEmpty) {
        emptyMessage = l10n.navNoMatchingItems;
      } else if (activeFolder != null) {
        emptyMessage = l10n.navFolderEmpty;
      } else {
        emptyMessage = switch (widget.selectedView) {
          LibraryView.all => l10n.navLibraryEmpty,
          LibraryView.playlists => l10n.navNoPlaylists,
          LibraryView.albums => l10n.navNoAlbums,
          LibraryView.artists => l10n.navNoArtists,
          LibraryView.podcasts => l10n.navNoPodcasts,
        };
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _searchQuery.trim().isNotEmpty
                  ? Icons.search_off
                  : Icons.library_music_outlined,
              size: 48,
              color: colors.textMuted,
            ),
            const SizedBox(height: 12),
            Text(
              emptyMessage,
              style: TextStyle(fontSize: 15, color: colors.textMuted),
            ),
          ],
        ),
      );
    }

    return WispGridView.builder(
      controller: _gridController,
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.76,
      ),
      itemCount: entries.length,
      itemBuilder: (context, index) => _buildGridCard(
        context,
        entries[index],
        folderState: folderState,
      ),
    );
  }

  Widget _buildGridCard(
    BuildContext context,
    LibraryDisplayEntry entry, {
    required LibraryFolderState folderState,
  }) {
    final item = entry.item;

    if (item is PlaylistFolder) {
      final card = FolderCard(
        folder: item,
        onTap: () => _openFolder(item),
      );
      return DragTarget<_ExpandedPlaylistDragData>(
        onWillAcceptWithDetails: (_) => true,
        onAcceptWithDetails: (details) {
          final playlistId = details.data.playlistId;
          folderState.movePlaylistIntoFolder(playlistId, item.id);
          unawaited(
            context.read<MetadataManager>().addPlaylistToFolder(
              playlistId: playlistId,
              folderId: item.id,
            ),
          );
        },
        builder: (context, candidate, rejected) {
          return Container(
            decoration: candidate.isNotEmpty
                ? BoxDecoration(
                    borderRadius: context.tokens.cardRadius,
                    border: Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    ),
                  )
                : null,
            child: card,
          );
        },
      );
    }

    if (item is GenericPlaylist) {
      final card = PlaylistCard(playlist: item);
      if (isLikedSongsPlaylistId(item.id)) {
        return card;
      }

      return Draggable<_ExpandedPlaylistDragData>(
        data: _ExpandedPlaylistDragData(item.id, entry.folderId),
        feedback: _ExpandedPlaylistDragFeedback(title: item.title),
        childWhenDragging: Opacity(opacity: 0.4, child: card),
        child: card,
      );
    }

    if (item is GenericAlbum) {
      return AlbumCard(album: item);
    }

    if (item is GenericSimpleAlbum) {
      return AlbumCard.fromSimpleAlbum(album: item);
    }

    if (item is GenericSimpleArtist) {
      return ArtistCard(artist: item);
    }

    if (item is GenericArtist) {
      return ArtistCard(
        artist: GenericSimpleArtist(
          id: item.id,
          source: item.source,
          name: item.name,
          thumbnailUrl: item.thumbnailUrl,
          isPinned: item.isPinned,
        ),
      );
    }

    if (item is GenericShow) {
      return ShowCard(show: item);
    }

    if (item is GenericSimpleShow) {
      return ShowCard.fromSimpleShow(show: item);
    }

    if (item is GenericSong) {
      return TrackCard(
        track: item,
        onTap: () async {
          final coordinator = context.read<PlaybackCoordinator>();
          await coordinator.setQueue([item], startIndex: 0, play: true);
        },
        onPlay: () async {
          final coordinator = context.read<PlaybackCoordinator>();
          await coordinator.setQueue([item], startIndex: 0, play: true);
        },
      );
    }

    return const SizedBox.shrink();
  }
}

class _ExpandedPlaylistDragData {
  final String playlistId;
  final String? folderId;

  const _ExpandedPlaylistDragData(this.playlistId, this.folderId);
}

class _ExpandedPlaylistDragFeedback extends StatelessWidget {
  final String title;

  const _ExpandedPlaylistDragFeedback({required this.title});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.surfaceElevated,
      elevation: 6,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.playlist_play, color: colors.textPrimary, size: 18),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                title,
                style: TextStyle(color: colors.textPrimary, fontSize: 13),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
