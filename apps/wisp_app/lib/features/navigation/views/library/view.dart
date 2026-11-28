// Copyright © 2026 wizeshi

/// Library view with paginated tabs for playlists, albums, and artists
library;

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/shared/widgets/menus/playlist_folder_modals.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/shared/widgets/display/provider_disabled_state.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/shared/widgets/rows/playlist_row.dart';
import 'package:wisp/shared/widgets/rows/folder_row.dart';
import 'package:wisp/shared/widgets/rows/album_row.dart';
import 'package:wisp/shared/widgets/rows/artist_row.dart';

import 'mobile/spotify.dart';
import 'mobile/apple_music.dart';
import 'mobile/original.dart';
import 'desktop/spotify.dart';
import 'desktop/apple_music.dart';
import 'desktop/original.dart';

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
    final library = context.watch<LibraryState>();
    return LibraryTabView(
      initialPlaylists: library.playlists,
      initialAlbums: library.albums,
      initialArtists: library.artists,
      initialFilter: filter,
      initialFolderId: folderId,
    );
  }
}

class LibraryTabView extends StatefulWidget {
  final List<GenericPlaylist> initialPlaylists;
  final List<GenericAlbum> initialAlbums;
  final List<GenericSimpleArtist> initialArtists;
  final String? initialFilter;
  final String? initialFolderId;
  final ValueListenable<int>? refreshSignal;

  const LibraryTabView({
    super.key,
    required this.initialPlaylists,
    required this.initialAlbums,
    required this.initialArtists,
    this.initialFilter,
    this.initialFolderId,
    this.refreshSignal,
  });

  @override
  State<LibraryTabView> createState() => LibraryTabViewState();
}

class LibraryTabViewState extends State<LibraryTabView> {
  LibraryView _selectedTab = LibraryView.playlists;
  LibraryView get selectedTab => _selectedTab;

  final _playlistScrollController = ScrollController();
  final _albumScrollController = ScrollController();
  final _artistScrollController = ScrollController();

  List<GenericPlaylist> _remotePlaylists = [];
  List<GenericPlaylist> _localPlaylists = [];
  Set<String> _hiddenProviderIds = {};
  List<GenericAlbum> _albums = [];
  List<GenericSimpleArtist> _artists = [];

  bool _isLoadingPlaylists = false;
  bool _isLoadingAlbums = false;
  bool _isLoadingArtists = false;

  bool _hasMorePlaylists = true;
  bool _hasMoreAlbums = true;
  bool _hasMoreArtists = true;

  String? _playlistError;
  String? _albumError;
  String? _artistError;

  bool _dragModeEnabled = false;
  LocalPlaylistState? _localPlaylistState;
  VoidCallback? _localPlaylistListener;
  VoidCallback? _refreshListener;
  int _lastRefreshTick = 0;

  List<GenericPlaylist> get _displayPlaylists {
    final localById = {for (final p in _localPlaylists) p.id: p};
    final merged = <GenericPlaylist>[];
    final seen = <String>{};

    for (final playlist in _remotePlaylists) {
      if (_hiddenProviderIds.contains(playlist.id)) {
        continue;
      }
      merged.add(localById[playlist.id] ?? playlist);
      seen.add(playlist.id);
    }

    for (final playlist in _localPlaylists) {
      if (!seen.contains(playlist.id)) {
        merged.add(playlist);
      }
    }

    return merged;
  }

  @override
  void initState() {
    super.initState();
    _applyInitialRouteSelection();
    final localState = context.read<LocalPlaylistState>();
    _localPlaylistState = localState;
    _localPlaylists = List.from(localState.genericPlaylists);
    _hiddenProviderIds = Set.from(localState.hiddenProviderPlaylistIds);
    _remotePlaylists = widget.initialPlaylists
        .where((p) => !localState.isLocalPlaylistId(p.id))
        .toList();

    _localPlaylistListener = () {
      if (!mounted) return;
      setState(() {
        _localPlaylists = List.from(localState.genericPlaylists);
        _hiddenProviderIds = Set.from(localState.hiddenProviderPlaylistIds);
      });
      context.read<LibraryFolderState>().syncPlaylists(
        context.read<LibraryState>().playlists,
      );
    };
    localState.addListener(_localPlaylistListener!);
    _albums = List.from(widget.initialAlbums);
    _artists = List.from(widget.initialArtists);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final folderState = context.read<LibraryFolderState>();
      folderState.syncPlaylists(
        context.read<LibraryState>().playlists,
      );
      _expandRequestedFolder(folderState);

      final metadata = context.read<MetadataManager>();
      if (metadata.hasEnabledProviders && metadata.isAuthenticated) {
        unawaited(_refreshPlaylists(policy: MetadataFetchPolicy.refreshAlways));
      }
    });

    _playlistScrollController.addListener(_onPlaylistScroll);
    _albumScrollController.addListener(_onAlbumScroll);
    _artistScrollController.addListener(_onArtistScroll);

    final refreshSignal = widget.refreshSignal;
    if (refreshSignal != null) {
      _lastRefreshTick = refreshSignal.value;
      _refreshListener = () {
        if (!mounted) return;
        if (refreshSignal.value == _lastRefreshTick) return;
        _lastRefreshTick = refreshSignal.value;
        forceRefresh();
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
      if (_selectedTab != LibraryView.playlists) {
        _dragModeEnabled = false;
      }
      return;
    }

    final folderId = widget.initialFolderId?.trim();
    if (folderId != null && folderId.isNotEmpty) {
      _selectedTab = LibraryView.playlists;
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
    if (_localPlaylistListener != null) {
      _localPlaylistState?.removeListener(_localPlaylistListener!);
    }
    _playlistScrollController.dispose();
    _albumScrollController.dispose();
    _artistScrollController.dispose();
    super.dispose();
  }

  void _onPlaylistScroll() {
    if (_playlistScrollController.position.pixels >=
        _playlistScrollController.position.maxScrollExtent - 200) {
      _loadMorePlaylists();
    }
  }

  void _onAlbumScroll() {
    if (_albumScrollController.position.pixels >=
        _albumScrollController.position.maxScrollExtent - 200) {
      _loadMoreAlbums();
    }
  }

  void _onArtistScroll() {
    if (_artistScrollController.position.pixels >=
        _artistScrollController.position.maxScrollExtent - 200) {
      _loadMoreArtists();
    }
  }

  int get _providerPlaylistCount => _remotePlaylists
      .where((playlist) => !isLikedSongsPlaylistId(playlist.id))
      .length;

  GenericPlaylist _resolveLikedPlaylistTemplate() {
    final existingRemote = _remotePlaylists.where((playlist) {
      return isLikedSongsPlaylistId(playlist.id);
    });
    if (existingRemote.isNotEmpty) {
      return existingRemote.first;
    }

    final existingLocal = _localPlaylists.where((playlist) {
      return isLikedSongsPlaylistId(playlist.id);
    });
    if (existingLocal.isNotEmpty) {
      return existingLocal.first;
    }

    final metadata = context.read<MetadataManager>();
    return buildLikedSongsPlaylist(
      userDisplayName: metadata.userDisplayName,
      source: metadata.activeCatalogProvider?.providerId ?? '',
    );
  }

  void _ensureLikedPlaylistInRemote() {
    final hasLiked = _remotePlaylists.any((playlist) {
      return isLikedSongsPlaylistId(playlist.id);
    });
    if (hasLiked) return;
    _remotePlaylists = [_resolveLikedPlaylistTemplate(), ..._remotePlaylists];
  }

  Future<void> _loadMorePlaylists({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (_isLoadingPlaylists || !_hasMorePlaylists) return;

    setState(() => _isLoadingPlaylists = true);

    final spotify = context.read<MetadataManager>();

    try {
      final morePlaylists = await spotify.getUserPlaylists(
        limit: 50,
        offset: _providerPlaylistCount,
        policy: policy,
      );

      if (mounted) {
        setState(() {
          _remotePlaylists.addAll(morePlaylists);
          _ensureLikedPlaylistInRemote();
          _hasMorePlaylists = morePlaylists.length == 50;
          _isLoadingPlaylists = false;
          _playlistError = null;
        });
        context.read<LibraryState>().setLibrary(
          playlists: List<GenericPlaylist>.from(_remotePlaylists),
          albums: _albums,
          artists: _artists,
        );
        context.read<LibraryFolderState>().syncPlaylists(
          context.read<LibraryState>().playlists,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _playlistError = e.toString();
          _isLoadingPlaylists = false;
        });
      }
    }
  }

  Future<void> _loadMoreAlbums({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (_isLoadingAlbums || !_hasMoreAlbums) return;

    setState(() => _isLoadingAlbums = true);

    final spotify = context.read<MetadataManager>();

    try {
      final moreAlbums = await spotify.getUserAlbums(
        limit: 50,
        offset: _albums.length,
        policy: policy,
      );

      if (mounted) {
        setState(() {
          _albums.addAll(moreAlbums);
          _hasMoreAlbums = moreAlbums.length == 50;
          _isLoadingAlbums = false;
          _albumError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _albumError = e.toString();
          _isLoadingAlbums = false;
        });
      }
    }
  }

  Future<void> _loadMoreArtists({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (_isLoadingArtists || !_hasMoreArtists) return;

    setState(() => _isLoadingArtists = true);

    final spotify = context.read<MetadataManager>();

    try {
      final moreArtists = await spotify.getUserFollowedArtists(
        limit: 50,
        after: _artists.isNotEmpty ? _artists.last.id : null,
        policy: policy,
      );

      if (mounted) {
        setState(() {
          _artists.addAll(moreArtists);
          _hasMoreArtists = moreArtists.length == 50;
          _isLoadingArtists = false;
          _artistError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _artistError = e.toString();
          _isLoadingArtists = false;
        });
      }
    }
  }

  Future<void> _refreshPlaylists({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshAlways,
  }) async {
    final likedTemplate = _resolveLikedPlaylistTemplate();
    setState(() {
      _remotePlaylists = [likedTemplate];
      _hasMorePlaylists = true;
      _playlistError = null;
    });
    await _loadMorePlaylists(policy: policy);
  }

  Future<void> _refreshAlbums({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshAlways,
  }) async {
    setState(() {
      _albums = [];
      _hasMoreAlbums = true;
      _albumError = null;
    });
    await _loadMoreAlbums(policy: policy);
  }

  Future<void> _refreshArtists({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshAlways,
  }) async {
    setState(() {
      _artists = [];
      _hasMoreArtists = true;
      _artistError = null;
    });
    await _loadMoreArtists(policy: policy);
  }

  Future<void> forceRefresh({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshAlways,
  }) async {
    switch (_selectedTab) {
      case LibraryView.playlists:
      case LibraryView.all:
        await _refreshPlaylists(policy: policy);
        break;
      case LibraryView.albums:
        await _refreshAlbums(policy: policy);
        break;
      case LibraryView.artists:
        await _refreshArtists(policy: policy);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasEnabledProviders = context.select<MetadataManager, bool>(
      (m) => m.hasEnabledProviders,
    );
    if (!hasEnabledProviders) {
      return const ProviderDisabledState(message: 'No metadata provider is enabled.');
    }

    final isMobile = isMobilePlatform;
    final padding = 16.0;
    final folderState = context.watch<LibraryFolderState>();

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: EdgeInsets.fromLTRB(padding, padding, padding, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isMobile)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Your Library',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: context.colors.textPrimary,
                          ),
                        ),
                      ),
                      if (_selectedTab == LibraryView.playlists)
                        _buildSortMenuButton(folderState, isMobile: true),
                      if (_selectedTab == LibraryView.playlists && isMobile)
                        _buildDragToggleButton(),
                      _buildCreateMenuButton(),
                    ],
                  ),
                const SizedBox(height: 16),
                _buildTabChips(),
              ],
            ),
          ),
          // Content
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: _buildTabContent(padding),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabChips() {
    return WispSingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildTabChip(
            LibraryView.playlists,
            'Playlists',
            _displayPlaylists.length,
          ),
          const SizedBox(width: 8),
          _buildTabChip(LibraryView.albums, 'Albums', _albums.length),
          const SizedBox(width: 8),
          _buildTabChip(LibraryView.artists, 'Artists', _artists.length),
        ],
      ),
    );
  }

  Widget _buildSortMenuButton(
    LibraryFolderState folderState, {
    required bool isMobile,
  }) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: PopupMenuButton<LibrarySortMode>(
        tooltip: 'Sort',
        icon: Icon(
          Icons.sort,
          color: colors.textSecondary,
          size: isMobile ? 22 : 18,
        ),
        color: colors.surfaceElevated,
        onSelected: (mode) {
          folderState.setSortMode(mode);
          context.read<MetadataManager>().fetchUserLibrarySorted(
            sortMode: mode,
          );
        },
        itemBuilder: (menuContext) {
          final menuText = TextStyle(color: menuContext.colors.textPrimary);
          return [
            PopupMenuItem(
              value: LibrarySortMode.recent,
              child: Text('Recent', style: menuText),
            ),
            PopupMenuItem(
              value: LibrarySortMode.recentlyAdded,
              child: Text('Recently added', style: menuText),
            ),
            PopupMenuItem(
              value: LibrarySortMode.alphabetical,
              child: Text('Alphabetical', style: menuText),
            ),
          ];
        },
      ),
    );
  }

  Widget _buildDragToggleButton() {
    final colors = context.colors;
    return GenericIconButton(
      tooltip: _dragModeEnabled ? 'Disable drag' : 'Enable drag',
      icon: Icon(
        Icons.drag_handle,
        color: _dragModeEnabled ? colors.textPrimary : colors.textMuted,
      ),
      onPressed: () {
        setState(() => _dragModeEnabled = !_dragModeEnabled);
      },
    );
  }

  Widget _buildCreateMenuButton() {
    return GenericIconButton(
      tooltip: 'Create',
      icon: Icon(Icons.add, color: context.colors.textSecondary),
      onPressed: _showCreateMenu,
    );
  }

  Future<void> _showCreateMenu() async {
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
                  'Create folder',
                  style: TextStyle(color: colors.textPrimary),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await PlaylistFolderModals.showCreateFolderDialog(
                    this.context,
                  );
                },
              ),
              ListTile(
                leading: Icon(Icons.playlist_add, color: colors.textPrimary),
                title: Text(
                  'Create playlist',
                  style: TextStyle(color: colors.textPrimary),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await PlaylistFolderModals.showCreatePlaylistDialog(
                    this.context,
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTabChip(LibraryView tab, String label, int count) {
    final isSelected = _selectedTab == tab;
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      child: ChoiceChip(
        label: Text(
          '$label ($count)',
          style: TextStyle(
            color: isSelected ? colorScheme.onPrimary : colors.textPrimary,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        selected: isSelected,
        onSelected: (selected) {
          if (!selected) return;
          setState(() {
            _selectedTab = tab;
            if (tab != LibraryView.playlists) {
              _dragModeEnabled = false;
            }
          });
        },
        backgroundColor: colors.isDark
            ? colors.surfaceElevated
            : colors.surfaceSubtle,
        selectedColor: colorScheme.primary,
        showCheckmark: false,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }

  Widget _buildTabContent(double padding) {
    final style = context.select<PreferencesProvider, AppStyle>(
      (p) => p.style,
    );
    final isDesktop = isDesktopPlatform;

    return switch (style) {
      AppStyle.AppleMusic => isDesktop
          ? buildDesktopAppleMusicLibraryContent(padding)
          : buildMobileAppleMusicLibraryContent(padding),
      AppStyle.Original => isDesktop
          ? buildDesktopOriginalLibraryContent(padding)
          : buildMobileOriginalLibraryContent(padding),
      AppStyle.Spotify => isDesktop
          ? buildDesktopSpotifyLibraryContent(padding)
          : buildMobileSpotifyLibraryContent(padding),
    };
  }

  Widget buildPlaylistsContent(double padding) {
    final folderState = context.watch<LibraryFolderState>();
    final isMobile = isMobilePlatform;
    final allowDrag = !isMobile || _dragModeEnabled;

    if (_playlistError != null && _displayPlaylists.isEmpty) {
      return _buildErrorWidget(_playlistError!, _refreshPlaylists);
    }

    if (_displayPlaylists.isEmpty && !_isLoadingPlaylists) {
      return _buildEmptyState('No playlists in your library');
    }

    GenericPlaylist? likedPlaylist;
    for (final playlist in _displayPlaylists) {
      if (isLikedSongsPlaylistId(playlist.id)) {
        likedPlaylist = playlist;
        break;
      }
    }
    final filteredPlaylists = _displayPlaylists
        .where((playlist) => !isLikedSongsPlaylistId(playlist.id))
        .toList();
    final library = context.watch<LibraryState>();
    final allOrganized = library.allOrganized;

    final entries = <_PlaylistListEntry>[];
    if (likedPlaylist != null) {
      entries.add(_PlaylistListEntry.playlist(likedPlaylist, folderId: null));
    }

    final folderCounts = <String, int>{};

    if (allOrganized != null && allOrganized.isNotEmpty) {
      final folderMap = <String, PlaylistFolder>{
        for (final f in folderState.folders) f.id: f,
      };
      final topLevelItems = <dynamic>[];
      final folderPlaylists = <String, List<GenericPlaylist>>{};
      final seenPlaylistIds = <String>{};
      final seenTopLevelIds = <String>{};

      void processItem(dynamic raw) {
        if (raw == null) return;
        if (raw is PlaylistFolder) {
          folderMap[raw.id] = raw;
          if (seenTopLevelIds.add(raw.id)) {
            topLevelItems.add(raw);
          }
          return;
        }

        if (raw is GenericPlaylist) {
          if (isLikedSongsPlaylistId(raw.id)) return;
          if (!seenPlaylistIds.add(raw.id)) return;
          final folderId = folderState.folderIdForPlaylist(raw.id);
          if (folderId != null && folderMap.containsKey(folderId)) {
            folderPlaylists.putIfAbsent(folderId, () => []).add(raw);
          } else {
            if (seenTopLevelIds.add(raw.id)) {
              topLevelItems.add(raw);
            }
          }
          return;
        }

        if (raw is Map<String, dynamic>) {
          final t = raw['__typename'] as String? ?? raw['type'] as String?;
          final uri = raw['uri'] as String? ?? raw['id'] as String? ?? '';
          final id = uri.isNotEmpty ? uri : (raw['id'] as String? ?? '');

          if (t == 'Folder' || t == 'folder') {
            final folder = folderState.getFolderById(id) ??
                PlaylistFolder(
                  id: id,
                  title: raw['name'] as String? ?? 'Folder',
                  isPinned: raw['is_pinned'] as bool? ?? false,
                  createdAt: DateTime.now(),
                );
            folderMap[folder.id] = folder;
            if (seenTopLevelIds.add(folder.id)) {
              topLevelItems.add(folder);
            }
            return;
          }

          if (t == 'Playlist' || t == 'playlist' || uri.contains('playlist')) {
            final existing = _displayPlaylists.firstWhere(
              (p) => p.id == id,
              orElse: () => GenericPlaylist(
                id: id,
                source: 'spotify',
                title: raw['name'] as String? ?? '',
                thumbnailUrl: raw['image']?['url'] as String? ?? '',
                author: GenericSimpleUser(
                  id: '',
                  source: 'spotify',
                  displayName: '',
                  avatarUrl: null,
                  followerCount: null,
                  profileUrl: null,
                ),
                songs: null,
                durationSecs: 0,
                isPinned: raw['is_pinned'] as bool? ?? false,
              ),
            );
            processItem(existing);
            return;
          }
        }
      }

      for (final item in allOrganized) {
        processItem(item);
      }
      for (final folder in folderState.folders) {
        processItem(folder);
      }
      for (final playlist in filteredPlaylists) {
        processItem(playlist);
      }

      DateTime? itemLastPlayed(dynamic item) {
        if (item is PlaylistFolder) {
          final children = folderPlaylists[item.id];
          if (children == null || children.isEmpty) return null;
          DateTime? latest;
          for (final child in children) {
            final t = folderState.lastPlayedForItem(child.id);
            if (t != null && (latest == null || t.isAfter(latest))) {
              latest = t;
            }
          }
          return latest;
        }
        if (item is GenericPlaylist) {
          return folderState.lastPlayedForItem(item.id);
        }
        return null;
      }

      final topLevelIndex = <dynamic, int>{};
      for (var i = 0; i < topLevelItems.length; i++) {
        topLevelIndex[topLevelItems[i]] = i;
      }

      topLevelItems.sort((a, b) {
        final aPinned = (a is PlaylistFolder)
            ? a.isPinned
            : (a is GenericPlaylist && a.isPinned);
        final bPinned = (b is PlaylistFolder)
            ? b.isPinned
            : (b is GenericPlaylist && b.isPinned);
        if (aPinned != bPinned) return aPinned ? -1 : 1;
        if (aPinned && bPinned) {
          return (topLevelIndex[a] ?? 0).compareTo(topLevelIndex[b] ?? 0);
        }
        switch (folderState.sortMode) {
          case LibrarySortMode.recent:
            final aTime = itemLastPlayed(a);
            final bTime = itemLastPlayed(b);
            if (aTime != null && bTime != null) {
              final cmp = bTime.compareTo(aTime);
              if (cmp != 0) return cmp;
            } else if (aTime != null) {
              return -1;
            } else if (bTime != null) {
              return 1;
            }
            return (topLevelIndex[a] ?? 0).compareTo(topLevelIndex[b] ?? 0);

          case LibrarySortMode.recentlyAdded:
            return (topLevelIndex[a] ?? 0).compareTo(topLevelIndex[b] ?? 0);

          case LibrarySortMode.alphabetical:
            final aTitle = (a is PlaylistFolder)
                ? a.title
                : (a is GenericPlaylist ? a.title : '');
            final bTitle = (b is PlaylistFolder)
                ? b.title
                : (b is GenericPlaylist ? b.title : '');
            final cmp = aTitle.toLowerCase().compareTo(bTitle.toLowerCase());
            if (cmp != 0) return cmp;
            return (topLevelIndex[a] ?? 0).compareTo(topLevelIndex[b] ?? 0);
        }
      });

      for (final entry in folderPlaylists.entries) {
        final childIndex = <String, int>{};
        for (var i = 0; i < entry.value.length; i++) {
          childIndex[entry.value[i].id] = i;
        }
        entry.value.sort((a, b) {
          if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
          if (a.isPinned && b.isPinned) {
            return (childIndex[a.id] ?? 0).compareTo(childIndex[b.id] ?? 0);
          }
          switch (folderState.sortMode) {
            case LibrarySortMode.recent:
              final aTime = folderState.lastPlayedForItem(a.id);
              final bTime = folderState.lastPlayedForItem(b.id);
              if (aTime != null && bTime != null) {
                final cmp = bTime.compareTo(aTime);
                if (cmp != 0) return cmp;
              } else if (aTime != null) {
                return -1;
              } else if (bTime != null) {
                return 1;
              }
              return (childIndex[a.id] ?? 0).compareTo(childIndex[b.id] ?? 0);

            case LibrarySortMode.recentlyAdded:
              return (childIndex[a.id] ?? 0).compareTo(childIndex[b.id] ?? 0);

            case LibrarySortMode.alphabetical:
              final cmp =
                  a.title.toLowerCase().compareTo(b.title.toLowerCase());
              if (cmp != 0) return cmp;
              return (childIndex[a.id] ?? 0).compareTo(childIndex[b.id] ?? 0);
          }
        });
        folderCounts[entry.key] = entry.value.length;
      }

      for (final item in topLevelItems) {
        if (item is PlaylistFolder) {
          entries.add(_PlaylistListEntry.folder(item));
          if (!folderState.isFolderCollapsed(item.id)) {
            final children = folderPlaylists[item.id] ?? const [];
            for (final child in children) {
              entries.add(
                _PlaylistListEntry.playlist(child, folderId: item.id),
              );
            }
          }
        } else if (item is GenericPlaylist) {
          entries.add(_PlaylistListEntry.playlist(item, folderId: null));
        }
      }
    } else {
      final groups = folderState.buildPlaylistGroups(filteredPlaylists);
      for (final group in groups.folders) {
        folderCounts[group.folder.id] = group.playlists.length;
        entries.add(_PlaylistListEntry.folder(group.folder));
        if (!folderState.isFolderCollapsed(group.folder.id)) {
          for (final playlist in group.playlists) {
            entries.add(
              _PlaylistListEntry.playlist(playlist, folderId: group.folder.id),
            );
          }
        }
      }

      for (final playlist in groups.unassigned) {
        entries.add(_PlaylistListEntry.playlist(playlist, folderId: null));
      }
    }

    return RefreshIndicator(
      onRefresh: _refreshPlaylists,
      child: WispListView.builder(
        key: const ValueKey('playlists'),
        controller: _playlistScrollController,
        padding: EdgeInsets.only(
          bottom: mobileBottomBarPadding(context, extra: 16),
        ),
        itemCount:
            entries.length + (_hasMorePlaylists || _isLoadingPlaylists ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= entries.length) {
            return _buildLoadingIndicator(
              _isLoadingPlaylists,
              horizontalPadding: padding,
            );
          }

          final entry = entries[index];
          if (entry.type == _PlaylistListEntryType.folder &&
              entry.folder != null) {
            return _FolderListTile(
              folder: entry.folder!,
              horizontalPadding: padding,
              enableDrag: allowDrag,
              onFolderDrop: (playlistId) {
                folderState.movePlaylistIntoFolder(
                  playlistId,
                  entry.folder!.id,
                );
              },
              onFolderReorder: (folderId) {
                if (folderId == entry.folder!.id) return;
                folderState.moveFolderBefore(folderId, entry.folder!.id);
              },
            );
          }

          final playlist = entry.playlist!;
          final isLiked = isLikedSongsPlaylistId(playlist.id);
          final targetFolderId = entry.folderId;
          if (isLiked) {
            return PlaylistRow(
              playlist: playlist,
              padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
              height: 64,
            );
          }
          return _DraggablePlaylistTile(
            playlist: playlist,
            horizontalPadding: padding,
            folderId: targetFolderId,
            enableDrag: allowDrag,
            onPlaylistDrop: (draggedId) {
              folderState.assignPlaylistToFolder(draggedId, targetFolderId);
              folderState.movePlaylistBefore(draggedId, playlist.id);
            },
          );
        },
      ),
    );
  }

  Widget buildAlbumsContent(double padding) {
    if (_albumError != null && _albums.isEmpty) {
      return _buildErrorWidget(_albumError!, _refreshAlbums);
    }

    if (_albums.isEmpty && !_isLoadingAlbums) {
      return _buildEmptyState('No albums in your library');
    }

    return RefreshIndicator(
      onRefresh: _refreshAlbums,
      child: WispListView.builder(
        key: const ValueKey('albums'),
        controller: _albumScrollController,
        padding: EdgeInsets.only(
          bottom: mobileBottomBarPadding(context, extra: 16),
        ),
        itemCount:
            _albums.length + (_hasMoreAlbums || _isLoadingAlbums ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _albums.length) {
            return _buildLoadingIndicator(
              _isLoadingAlbums,
              horizontalPadding: padding,
            );
          }

          final album = _albums[index];
          return AlbumRow(
            album: album,
            padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
            height: 64,
          );
        },
      ),
    );
  }

  Widget buildArtistsContent(double padding) {
    if (_artistError != null && _artists.isEmpty) {
      return _buildErrorWidget(_artistError!, _refreshArtists);
    }

    if (_artists.isEmpty && !_isLoadingArtists) {
      return _buildEmptyState('No artists in your library');
    }

    return RefreshIndicator(
      onRefresh: _refreshArtists,
      child: WispListView.builder(
        key: const ValueKey('artists'),
        controller: _artistScrollController,
        padding: EdgeInsets.only(
          bottom: mobileBottomBarPadding(context, extra: 16),
        ),
        itemCount:
            _artists.length + (_hasMoreArtists || _isLoadingArtists ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _artists.length) {
            return _buildLoadingIndicator(
              _isLoadingArtists,
              horizontalPadding: padding,
            );
          }

          final artist = _artists[index];
          return ArtistRow(
            artist: artist,
            padding: EdgeInsets.symmetric(horizontal: padding, vertical: 8),
            height: 64,
          );
        },
      ),
    );
  }

  Widget _buildLoadingIndicator(
    bool isLoading, {
    double horizontalPadding = 0,
  }) {
    if (!isLoading) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        16,
        horizontalPadding,
        16,
      ),
      child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
    );
  }

  Widget _buildErrorWidget(String error, VoidCallback onRetry) {
    final colors = context.colors;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 64, color: colors.textMuted),
          const SizedBox(height: 16),
          Text(
            'Something went wrong',
            style: TextStyle(color: colors.textSecondary, fontSize: 18),
          ),
          const SizedBox(height: 8),
          Text(
            error,
            style: TextStyle(color: colors.textMuted, fontSize: 14),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          GenericElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
          ),
        ],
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
            style: TextStyle(color: colors.textMuted, fontSize: 16),
          ),
        ],
      ),
    );
  }
}

enum _PlaylistListEntryType { folder, playlist }

class _PlaylistListEntry {
  final _PlaylistListEntryType type;
  final PlaylistFolder? folder;
  final GenericPlaylist? playlist;
  final String? folderId;

  const _PlaylistListEntry._({
    required this.type,
    this.folder,
    this.playlist,
    this.folderId,
  });

  const _PlaylistListEntry.folder(PlaylistFolder folder)
    : this._(type: _PlaylistListEntryType.folder, folder: folder);

  const _PlaylistListEntry.playlist(
    GenericPlaylist playlist, {
    required String? folderId,
  }) : this._(
         type: _PlaylistListEntryType.playlist,
         playlist: playlist,
         folderId: folderId,
       );
}

class _PlaylistDragData {
  final String playlistId;
  final String? folderId;

  const _PlaylistDragData(this.playlistId, this.folderId);
}

class _FolderDragData {
  final String folderId;

  const _FolderDragData(this.folderId);
}

class _FolderListTile extends StatefulWidget {
  final PlaylistFolder folder;
  final double horizontalPadding;
  final bool enableDrag;
  final ValueChanged<String> onFolderDrop;
  final ValueChanged<String> onFolderReorder;

  const _FolderListTile({
    required this.folder,
    required this.horizontalPadding,
    required this.enableDrag,
    required this.onFolderDrop,
    required this.onFolderReorder,
  });

  @override
  State<_FolderListTile> createState() => _FolderListTileState();
}

class _FolderListTileState extends State<_FolderListTile> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final isDesktop = isDesktopPlatform;
    final folderState = context.watch<LibraryFolderState>();
    final isCollapsed = folderState.isFolderCollapsed(widget.folder.id);
    final tile = FolderRow(
      folder: widget.folder,
      height: 64,
      padding: EdgeInsets.symmetric(
        horizontal: widget.horizontalPadding,
        vertical: 8,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.enableDrag && !isDesktop)
            Icon(Icons.drag_handle, color: context.colors.textMuted),
          Icon(
            isCollapsed ? Icons.chevron_right : Icons.expand_more,
            color: context.colors.textMuted,
          ),
        ],
      ),
    );

    if (!widget.enableDrag) {
      return tile;
    }

    final draggable = LongPressDraggable<_FolderDragData>(
      delay: const Duration(milliseconds: 150),
      data: _FolderDragData(widget.folder.id),
      feedback: Material(
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: _DragFeedback(title: widget.folder.title, icon: Icons.folder),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: tile),
      child: tile,
    );

    final reorderTarget = DragTarget<_FolderDragData>(
      onWillAccept: (data) {
        final accept = data != null && data.folderId != widget.folder.id;
        if (accept != _isHovered) {
          setState(() => _isHovered = accept);
        }
        return accept;
      },
      onLeave: (_) => setState(() => _isHovered = false),
      onAccept: (data) {
        setState(() => _isHovered = false);
        widget.onFolderReorder(data.folderId);
      },
      builder: (context, candidate, rejected) {
        return Container(
          decoration: _isHovered
              ? BoxDecoration(
                  color: context.colors.hoverOverlay,
                  borderRadius: BorderRadius.circular(8),
                )
              : null,
          child: draggable,
        );
      },
    );

    final playlistDropTarget = DragTarget<_PlaylistDragData>(
      onWillAccept: (data) => data != null,
      onAccept: (data) => widget.onFolderDrop(data.playlistId),
      builder: (context, candidate, rejected) {
        return Container(
          decoration: candidate.isNotEmpty
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.colors.border),
                )
              : null,
          child: reorderTarget,
        );
      },
    );

    return playlistDropTarget;
  }
}

class _DraggablePlaylistTile extends StatelessWidget {
  final GenericPlaylist playlist;
  final double horizontalPadding;
  final String? folderId;
  final bool enableDrag;
  final ValueChanged<String> onPlaylistDrop;

  const _DraggablePlaylistTile({
    required this.playlist,
    required this.horizontalPadding,
    required this.folderId,
    required this.enableDrag,
    required this.onPlaylistDrop,
  });

  @override
  Widget build(BuildContext context) {
    final isDesktop = isDesktopPlatform;
    Widget tile = PlaylistRow(
      playlist: playlist,
      height: 64,
      padding: EdgeInsets.only(
        left: horizontalPadding + (folderId != null ? 20 : 0),
        right: horizontalPadding,
        top: 8,
        bottom: 8,
      ),
      trailing: enableDrag && !isDesktop
          ? Icon(Icons.drag_handle, color: context.colors.textMuted)
          : null,
    );

    if (!enableDrag) {
      return tile;
    }

    final draggable = LongPressDraggable<_PlaylistDragData>(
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

    final reorderTarget = DragTarget<_PlaylistDragData>(
      onWillAccept: (data) => data != null && data.playlistId != playlist.id,
      onAccept: (data) => onPlaylistDrop(data.playlistId),
      builder: (context, candidate, rejected) {
        return Container(
          decoration: candidate.isNotEmpty
              ? BoxDecoration(
                  color: context.colors.hoverOverlay,
                  borderRadius: BorderRadius.circular(8),
                )
              : null,
          child: draggable,
        );
      },
    );

    return reorderTarget;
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

