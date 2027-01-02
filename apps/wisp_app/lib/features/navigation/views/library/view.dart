// Copyright © 2026 wizeshi

/// Unified Library view with optional toggleable filter pills and pinned items
library;

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/core/utils/platform_utils.dart';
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
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/cartridges/cartridge_selector.dart';
import 'package:wisp/shared/widgets/cards/album_card.dart';
import 'package:wisp/shared/widgets/cards/artist_card.dart';
import 'package:wisp/shared/widgets/cards/folder_card.dart';
import 'package:wisp/shared/widgets/cards/playlist_card.dart';
import 'package:wisp/shared/widgets/cards/show_card.dart';
import 'package:wisp/shared/widgets/display/cartridge_disabled_state.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import 'package:wisp/shared/widgets/menus/playlist_folder_modals.dart';
import 'package:wisp/shared/widgets/rows/album_row.dart';
import 'package:wisp/shared/widgets/rows/artist_row.dart';
import 'package:wisp/shared/widgets/rows/show_row.dart';
import 'package:wisp/shared/widgets/rows/folder_row.dart';
import 'package:wisp/shared/widgets/rows/playlist_row.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

import 'desktop/apple_music.dart';
import 'desktop/original.dart';
import 'desktop/spotify.dart';
import 'mobile/apple_music.dart';
import 'mobile/original.dart';
import 'mobile/spotify.dart';

class LibraryPageView extends StatelessWidget {
  final String? filter;
  final String? folderId;

  const LibraryPageView({
    super.key,
    this.filter,
    this.folderId,
  });

  @override
  Widget build(BuildContext context) {
    return LibraryTabView(
      initialFilter: filter,
      initialFolderId: folderId,
    );
  }
}

class LibraryTabView extends StatefulWidget {
  final String? initialFilter;
  final String? initialFolderId;
  final ValueListenable<int>? refreshSignal;

  const LibraryTabView({
    super.key,
    this.initialFilter,
    this.initialFolderId,
    this.refreshSignal,
  });

  @override
  State<LibraryTabView> createState() => LibraryTabViewState();
}

class LibraryTabViewState extends State<LibraryTabView> {
  LibraryView _selectedTab = LibraryView.all;
  LibraryView get selectedTab => _selectedTab;

  final _scrollController = ScrollController();

  String? _error;
  VoidCallback? _refreshListener;
  int _lastRefreshTick = 0;

  @override
  void initState() {
    super.initState();
    _applyInitialRouteSelection();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final folderState = context.read<LibraryFolderState>();
      final library = context.read<LibraryState>();
      final scopedCartridgeId = library.selectedCartridgeId.isNotEmpty
          ? library.selectedCartridgeId
          : null;
      folderState.syncPlaylists(
        library.playlists,
        cartridgeId: scopedCartridgeId,
      );
      _expandRequestedFolder(folderState);

      final metadata = context.read<MetadataManager>();
      final targetCartridgeId = library.selectedCartridgeId;
      final isAuthed = targetCartridgeId.isNotEmpty
          ? metadata.isAuthenticatedFor(cartridgeId: targetCartridgeId)
          : metadata.isAuthenticated;
      if (metadata.hasEnabledCartridges &&
          isAuthed &&
          !library.isLoading &&
          !library.isRefreshing) {
        unawaited(
          forceRefresh(policy: MetadataFetchPolicy.refreshAlways),
        );
      }
    });

    final refreshSignal = widget.refreshSignal;
    if (refreshSignal != null) {
      _lastRefreshTick = refreshSignal.value;
      _refreshListener = () {
        if (!mounted) return;
        if (refreshSignal.value == _lastRefreshTick) return;
        _lastRefreshTick = refreshSignal.value;
        unawaited(forceRefresh());
      };
      refreshSignal.addListener(_refreshListener!);
    }
  }

  @override
  void didUpdateWidget(covariant LibraryTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != oldWidget.initialFilter ||
        widget.initialFolderId != oldWidget.initialFolderId) {
      setState(_applyInitialRouteSelection);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _expandRequestedFolder(context.read<LibraryFolderState>());
      });
    }
  }

  void _applyInitialRouteSelection() {
    final parsed = _parseFilter(widget.initialFilter);
    if (parsed != null) {
      _selectedTab = parsed;
      return;
    }

    final folderId = widget.initialFolderId?.trim();
    if (folderId != null && folderId.isNotEmpty) {
      _selectedTab = LibraryView.all;
    }
  }

  LibraryView? _parseFilter(String? rawFilter) {
    switch (rawFilter?.trim().toLowerCase()) {
      case 'all':
        return LibraryView.all;
      case 'playlists':
        return LibraryView.playlists;
      case 'albums':
        return LibraryView.albums;
      case 'artists':
        return LibraryView.artists;
      case 'podcasts':
      case 'shows':
        return LibraryView.podcasts;
      default:
        return null;
    }
  }

  void _expandRequestedFolder(LibraryFolderState folderState) {
    final folderId = widget.initialFolderId?.trim();
    if (folderId == null || folderId.isEmpty) return;
    if (folderState.isFolderCollapsed(folderId)) {
      unawaited(folderState.setFolderCollapsed(folderId, false));
    }
  }

  @override
  void dispose() {
    if (_refreshListener != null) {
      widget.refreshSignal?.removeListener(_refreshListener!);
    }
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> forceRefresh({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshAlways,
  }) async {
    final library = context.read<LibraryState>();
    try {
      if (mounted && _error != null) {
        setState(() => _error = null);
      }
      await library.loadLibrary(policy: policy);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    }
  }

  LocalPlaylistState? _maybeWatchLocalPlaylists(BuildContext context) {
    try {
      return context.watch<LocalPlaylistState>();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasEnabledCartridges = context.select<MetadataManager, bool>(
      (m) => m.hasEnabledCartridges,
    );
    if (!hasEnabledCartridges) {
      return CartridgeDisabledState(
        message: context.l10n.homeNoMetadataCartridge,
      );
    }

    final isMobile = isMobilePlatform;
    final padding = isMobile ? 20.0 : 16.0;
    final folderState = context.read<LibraryFolderState>();
    final library = context.read<LibraryState>();
    final style = context.select<PreferencesProvider, AppStyle>(
      (p) => p.style,
    );

    return switch (style) {
      AppStyle.AppleMusic => isMobile
          ? buildMobileAppleMusicLibraryView(context, folderState, library, padding)
          : buildDesktopAppleMusicLibraryView(context, folderState, library, padding),
      AppStyle.Original => isMobile
          ? buildMobileOriginalLibraryView(context, folderState, library, padding)
          : buildDesktopOriginalLibraryView(context, folderState, library, padding),
      AppStyle.Spotify => isMobile
          ? buildMobileSpotifyLibraryView(context, folderState, library, padding)
          : buildDesktopSpotifyLibraryView(context, folderState, library, padding),
    };
  }

  ScrollController get scrollController => _scrollController;
  String? get errorMessage => _error;

  void selectTab(LibraryView tab) {
    setState(() {
      _selectedTab = tab;
    });
  }

  void toggleTab(LibraryView tab) {
    setState(() {
      _selectedTab = _selectedTab == tab ? LibraryView.all : tab;
    });
  }

  List<LibraryDisplayEntry> buildLibraryEntries(BuildContext context) {
    final library = context.read<LibraryState>();
    final folderState = context.read<LibraryFolderState>();
    final localState = _maybeWatchLocalPlaylists(context);
    return buildLibraryDisplayEntries(
      library: library,
      folderState: folderState,
      localPlaylistState: localState,
      view: _selectedTab,
    );
  }

  Widget buildGridCardForEntry(
    BuildContext context,
    LibraryDisplayEntry entry,
  ) {
    final item = entry.item;
    if (item is PlaylistFolder) {
      return FolderCard(
        folder: item,
        onTap: () => context.read<LibraryFolderState>().toggleFolderCollapsed(
          item.id,
        ),
      );
    }
    if (item is GenericPlaylist) {
      return PlaylistCard(playlist: item);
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
    return buildEntryTile(
      context,
      entry,
      padding: 8,
      folderState: context.read<LibraryFolderState>(),
      enableDesktopDrag: false,
    );
  }

  Widget buildLibraryCartridgeSelector(
    BuildContext context, {
    bool compact = true,
  }) {
    final cartridges = context.select<MetadataManager, List<MetadataCartridge>>(
      (m) => m.getCartridgesWithCapability(MetadataCapability.library),
    );
    if (cartridges.length <= 1) {
      return const SizedBox.shrink();
    }
    final selectedId = context.select<LibraryState, String>(
      (s) => s.selectedCartridgeId,
    );
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: CartridgeSelector(
        cartridges: cartridges,
        selectedId: selectedId,
        compact: compact,
        onChanged: (id) =>
            unawaited(context.read<LibraryState>().setSelectedCartridge(id)),
      ),
    );
  }

  Widget buildDefaultLibraryScaffold(
    BuildContext context,
    LibraryFolderState folderState,
    LibraryState library,
    double padding, {
    required bool isMobile,
  }) {
    final colors = context.colors;
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(padding, 16.0, padding, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isMobile)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.libraryYourLibrary,
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      buildLibraryCartridgeSelector(context),
                      buildHabitsButton(context, isMobile: true),
                      buildSortMenuButton(folderState, library, isMobile: true),
                      buildCreateMenuButton(isMobile: true),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.libraryYourLibrary,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      buildLibraryCartridgeSelector(context),
                      buildReactiveSortMenuButton(isMobile: false),
                      buildReactiveRefreshButton(),
                      buildCreateMenuButton(isMobile: false),
                    ],
                  ),
                const SizedBox(height: 12),
                buildTabChips(),
                const SizedBox(height: 8),
              ],
            ),
          ),
          buildRefreshingIndicator(),
          Expanded(
            child: buildReactiveEntriesBody(
              (ctx, lib, folders, entries) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: buildLibraryContent(
                  padding,
                  libraryOverride: lib,
                  folderStateOverride: folders,
                  entriesOverride: entries,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildRefreshingIndicator() => Selector<LibraryState, bool>(
    selector: (_, library) => library.isRefreshing,
    builder: (_, isRefreshing, _) => isRefreshing
        ? const RepaintBoundary(
            child: SizedBox(
              height: 2,
              child: LinearProgressIndicator(minHeight: 2),
            ),
          )
        : const SizedBox.shrink(),
  );

  Widget buildReactiveRefreshButton() => Builder(
    builder: (ctx) {
      ctx.select<LibraryState, bool>((l) => l.isLoading || l.isRefreshing);
      return _buildRefreshButton(ctx.read<LibraryState>());
    },
  );

  Widget buildReactiveSortMenuButton({required bool isMobile}) => Builder(
    builder: (ctx) => _buildSortMenuButton(
      ctx.watch<LibraryFolderState>(),
      ctx.read<LibraryState>(),
      isMobile: isMobile,
    ),
  );

  Widget buildReactiveEntriesBody(
    Widget Function(
      BuildContext context,
      LibraryState library,
      LibraryFolderState folderState,
      List<LibraryDisplayEntry> entries,
    )
    builder,
  ) => Builder(
    builder: (ctx) {
      final library = ctx.watch<LibraryState>();
      final folderState = ctx.watch<LibraryFolderState>();
      final localState = _maybeWatchLocalPlaylists(ctx);
      final entries = buildLibraryDisplayEntries(
        library: library,
        folderState: folderState,
        localPlaylistState: localState,
        view: _selectedTab,
      );
      return builder(ctx, library, folderState, entries);
    },
  );

  Widget buildTabChips() => _buildTabChips();
  Widget buildRefreshButton(LibraryState library) => _buildRefreshButton(library);
  Widget buildSortMenuButton(
    LibraryFolderState folderState,
    LibraryState library, {
    required bool isMobile,
  }) => _buildSortMenuButton(folderState, library, isMobile: isMobile);
  Widget buildCreateMenuButton({required bool isMobile}) =>
      _buildCreateMenuButton(isMobile: isMobile);
  Widget buildHabitsButton(BuildContext context, {required bool isMobile}) =>
      GenericIconButton(
        tooltip: context.l10n.libraryHabitsTooltip,
        icon: Icon(
          Icons.insights_rounded,
          color: context.colors.textSecondary,
          size: isMobile ? 22 : 20,
        ),
        onPressed: () => AppNavigation.instance.openHabits(context),
      );
  Widget buildErrorWidget(String message, VoidCallback onRetry) =>
      _buildErrorWidget(message, onRetry);
  Widget buildEmptyState(String message) => _buildEmptyState(message);
  String emptyMessageFor(LibraryView view) => _emptyMessageFor(view);
  Widget buildEntryTile(
    BuildContext context,
    LibraryDisplayEntry entry, {
    required double padding,
    required LibraryFolderState folderState,
    required bool enableDesktopDrag,
  }) => _buildEntryTile(
    context,
    entry,
    padding: padding,
    folderState: folderState,
    enableDesktopDrag: enableDesktopDrag,
  );

  Widget _buildTabChips() {
    return WispSingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildTabChip(LibraryView.playlists, context.l10n.libraryPlaylists),
          const SizedBox(width: 8),
          _buildTabChip(LibraryView.albums, context.l10n.libraryAlbums),
          const SizedBox(width: 8),
          _buildTabChip(LibraryView.artists, context.l10n.libraryArtists),
          const SizedBox(width: 8),
          _buildTabChip(LibraryView.podcasts, context.l10n.libraryPodcasts),
        ],
      ),
    );
  }

  Widget _buildRefreshButton(LibraryState library) {
    final colors = context.colors;
    return GenericIconButton(
      tooltip: context.l10n.libraryRefreshTooltip,
      icon: Icon(
        Icons.refresh,
        color: library.isRefreshing ? colors.textMuted : colors.textSecondary,
        size: 20,
      ),
      onPressed: library.isRefreshing
          ? null
          : () => unawaited(
              forceRefresh(policy: MetadataFetchPolicy.refreshAlways),
            ),
    );
  }

  Widget _buildSortMenuButton(
    LibraryFolderState folderState,
    LibraryState library, {
    required bool isMobile,
  }) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: PopupMenuButton<LibrarySortMode>(
        tooltip: context.l10n.librarySortTooltip,
        icon: Icon(
          Icons.sort,
          color: colors.textSecondary,
          size: isMobile ? 22 : 20,
        ),
        color: colors.surfaceElevated,
        onSelected: (mode) {
          unawaited(library.setSortModeAndReload(mode));
        },
        itemBuilder: (menuContext) {
          final menuColors = menuContext.colors;
          final primary = Theme.of(menuContext).colorScheme.primary;
          PopupMenuItem<LibrarySortMode> buildSortItem(
            LibrarySortMode mode,
            String label,
          ) {
            final selected = folderState.sortMode == mode;
            return PopupMenuItem(
              value: mode,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? primary : menuColors.textPrimary,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 12),
                    Icon(Icons.check, size: 16, color: primary),
                  ],
                ],
              ),
            );
          }

          return [
            buildSortItem(
              LibrarySortMode.recent,
              menuContext.l10n.librarySortRecent,
            ),
            buildSortItem(
              LibrarySortMode.recentlyAdded,
              menuContext.l10n.librarySortRecentlyAdded,
            ),
            buildSortItem(
              LibrarySortMode.alphabetical,
              menuContext.l10n.librarySortAlphabetical,
            ),
          ];
        },
      ),
    );
  }

  Widget _buildCreateMenuButton({required bool isMobile}) {
    return Builder(
      builder: (buttonContext) => GenericIconButton(
        tooltip: context.l10n.libraryCreateTooltip,
        icon: Icon(
          Icons.add,
          color: context.colors.textSecondary,
          size: isMobile ? 22 : 20,
        ),
        onPressed: () => _showCreateMenu(buttonContext),
      ),
    );
  }

  Future<void> _showCreateMenu(BuildContext buttonContext) async {
    if (isDesktopPlatform) {
      final overlay =
          Overlay.of(context, rootOverlay: true).context.findRenderObject()
              as RenderBox;
      final button = buttonContext.findRenderObject() as RenderBox;
      final position = RelativeRect.fromRect(
        Rect.fromPoints(
          button.localToGlobal(Offset.zero, ancestor: overlay),
          button.localToGlobal(
            button.size.bottomRight(Offset.zero),
            ancestor: overlay,
          ),
        ),
        Offset.zero & overlay.size,
      );
      final colors = context.colors;
      final choice = await showMenu<String>(
        context: context,
        position: position,
        color: colors.surfaceElevated,
        items: [
          PopupMenuItem(
            value: 'folder',
            child: Row(
              children: [
                Icon(
                  Icons.create_new_folder_outlined,
                  size: 18,
                  color: colors.textPrimary,
                ),
                const SizedBox(width: 10),
                Text(
                  context.l10n.modalCreateFolder,
                  style: TextStyle(color: colors.textPrimary),
                ),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'playlist',
            child: Row(
              children: [
                Icon(Icons.playlist_add, size: 18, color: colors.textPrimary),
                const SizedBox(width: 10),
                Text(
                  context.l10n.modalCreatePlaylist,
                  style: TextStyle(color: colors.textPrimary),
                ),
              ],
            ),
          ),
        ],
      );
      if (!mounted || choice == null) return;
      if (choice == 'folder') {
        await PlaylistFolderModals.showCreateFolderDialog(context);
      } else if (choice == 'playlist') {
        await PlaylistFolderModals.showCreatePlaylistDialog(context);
      }
      return;
    }

    await showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        final colors = sheetContext.colors;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  Icons.create_new_folder_outlined,
                  color: colors.textPrimary,
                ),
                title: Text(
                  sheetContext.l10n.modalCreateFolder,
                  style: TextStyle(color: colors.textPrimary),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await PlaylistFolderModals.showCreateFolderDialog(context);
                },
              ),
              ListTile(
                leading: Icon(Icons.playlist_add, color: colors.textPrimary),
                title: Text(
                  sheetContext.l10n.modalCreatePlaylist,
                  style: TextStyle(color: colors.textPrimary),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await PlaylistFolderModals.showCreatePlaylistDialog(context);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTabChip(LibraryView tab, String label) {
    final isSelected = _selectedTab == tab;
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
        setState(() {
          _selectedTab = isSelected ? LibraryView.all : tab;
        });
      },
      backgroundColor: colors.isDark
          ? colors.surfaceElevated
          : colors.surfaceSubtle,
      selectedColor: colorScheme.primary,
      showCheckmark: false,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );
  }

  Widget buildLibraryContent(
    double padding, {
    LibraryState? libraryOverride,
    LibraryFolderState? folderStateOverride,
    List<LibraryDisplayEntry>? entriesOverride,
  }) {
    final library = libraryOverride ?? context.read<LibraryState>();
    final folderState = folderStateOverride ?? context.read<LibraryFolderState>();
    final entries =
        entriesOverride ??
        buildLibraryDisplayEntries(
          library: library,
          folderState: folderState,
          localPlaylistState: _maybeWatchLocalPlaylists(context),
          view: _selectedTab,
        );

    if (_error != null && entries.isEmpty) {
      return _buildErrorWidget(_error!, () => forceRefresh());
    }

    if (library.isLoading && entries.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (entries.isEmpty) {
      return _buildEmptyState(_emptyMessageFor(_selectedTab));
    }

    final isDesktop = isDesktopPlatform;
    final listView = WispListView.builder(
      key: ValueKey('library-${_selectedTab.name}'),
      controller: _scrollController,
      physics: isDesktop ? null : const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(
        bottom: mobileBottomBarPadding(context, extra: 16),
      ),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        return _buildEntryTile(
          context,
          entries[index],
          padding: padding,
          folderState: folderState,
          enableDesktopDrag: isDesktop,
        );
      },
    );

    if (isDesktop) {
      return listView;
    }

    return RefreshIndicator(
      onRefresh: () => forceRefresh(policy: MetadataFetchPolicy.refreshAlways),
      child: listView,
    );
  }

  String _emptyMessageFor(LibraryView view) {
    final l10n = context.l10n;
    return switch (view) {
      LibraryView.all => l10n.libraryEmptyAll,
      LibraryView.playlists => l10n.libraryEmptyPlaylists,
      LibraryView.albums => l10n.libraryEmptyAlbums,
      LibraryView.artists => l10n.libraryEmptyArtists,
      LibraryView.podcasts => l10n.libraryEmptyPodcasts,
    };
  }

  Widget _buildEntryTile(
    BuildContext context,
    LibraryDisplayEntry entry, {
    required double padding,
    required LibraryFolderState folderState,
    required bool enableDesktopDrag,
  }) {
    final item = entry.item;

    if (item is PlaylistFolder) {
      final tile = FolderRow(
        folder: item,
        height: 64,
        padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
      );
      if (!enableDesktopDrag) {
        return tile;
      }
      return DragTarget<_PlaylistDragData>(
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
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: context.colors.border),
                  )
                : null,
            child: tile,
          );
        },
      );
    }

    if (item is GenericPlaylist) {
      final isLiked = isLikedSongsPlaylistId(item.id);
      if (isLiked || !enableDesktopDrag) {
        return PlaylistRow(
          playlist: item,
          height: 64,
          padding: EdgeInsets.only(
            left: padding + (entry.folderId != null ? 20 : 0),
            right: padding,
            top: 8,
            bottom: 8,
          ),
        );
      }

      return _DesktopDraggablePlaylistTile(
        playlist: item,
        horizontalPadding: padding,
        folderId: entry.folderId,
      );
    }

    if (item is GenericAlbum || item is GenericSimpleAlbum) {
      return AlbumRow(
        album: item,
        height: 64,
        padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
      );
    }

    if (item is GenericSimpleArtist || item is GenericArtist) {
      return ArtistRow(
        artist: item,
        height: 64,
        padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
      );
    }

    if (item is GenericShow) {
      return ShowRow(
        show: item,
        height: 64,
        padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
      );
    }

    if (item is GenericSimpleShow) {
      return ShowRow.fromSimpleShow(
        show: item,
        height: 64,
        padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
      );
    }

    if (item is GenericSong) {
      return TrackRow(
        track: item,
        padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
        onTap: () async {
          final coordinator = context.read<PlaybackCoordinator>();
          await coordinator.setQueue([item], startIndex: 0, play: true);
        },
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildErrorWidget(String error, VoidCallback onRetry) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 48, color: colors.textMuted),
            const SizedBox(height: 16),
            Text(
              context.l10n.libraryFailedToLoad,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              error,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textMuted),
            ),
            const SizedBox(height: 16),
            GenericFilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(context.l10n.commonRetry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(String message) {
    final colors = context.colors;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.library_music_outlined, size: 64, color: colors.textMuted),
          const SizedBox(height: 16),
          Text(
            message,
            style: TextStyle(fontSize: 16, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _PlaylistDragData {
  final String playlistId;
  final String? folderId;

  const _PlaylistDragData(this.playlistId, this.folderId);
}

class _DesktopDraggablePlaylistTile extends StatelessWidget {
  final GenericPlaylist playlist;
  final double horizontalPadding;
  final String? folderId;

  const _DesktopDraggablePlaylistTile({
    required this.playlist,
    required this.horizontalPadding,
    required this.folderId,
  });

  @override
  Widget build(BuildContext context) {
    final tile = PlaylistRow(
      playlist: playlist,
      height: 64,
      padding: EdgeInsets.only(
        left: horizontalPadding + (folderId != null ? 20 : 0),
        right: horizontalPadding,
        top: 8,
        bottom: 8,
      ),
    );

    return LongPressDraggable<_PlaylistDragData>(
      delay: const Duration(milliseconds: 150),
      data: _PlaylistDragData(playlist.id, folderId),
      feedback: Material(
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: _DragFeedback(
            title: playlist.title,
            icon: Icons.playlist_play,
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: tile),
      child: tile,
    );
  }
}

class _DragFeedback extends StatelessWidget {
  final String title;
  final IconData icon;

  const _DragFeedback({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: colors.textPrimary, size: 18),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              title,
              style: TextStyle(color: colors.textPrimary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
