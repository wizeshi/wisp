// Copyright © 2026 wizeshi

/// Unified builder for library display items shared by Library view and Sidebar.
library;

import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';

class LibraryDisplayEntry {
  final dynamic item;
  final String? folderId;

  const LibraryDisplayEntry({required this.item, this.folderId});
}

bool isLibraryItemPinned(dynamic item) {
  if (item is PlaylistFolder) return item.isPinned;
  if (item is GenericPlaylist) return item.isPinned;
  if (item is GenericAlbum) return item.isPinned;
  if (item is GenericSimpleAlbum) return item.isPinned;
  if (item is GenericSimpleArtist) return item.isPinned;
  if (item is GenericArtist) return item.isPinned;
  if (item is GenericShow) return item.isPinned;
  if (item is Map<String, dynamic>) {
    return item['is_pinned'] == true;
  }
  return false;
}

String libraryItemTitle(dynamic item) {
  if (item is PlaylistFolder) return item.title;
  if (item is GenericPlaylist) return item.title;
  if (item is GenericAlbum) return item.title;
  if (item is GenericSimpleAlbum) return item.title;
  if (item is GenericSimpleArtist) return item.name;
  if (item is GenericArtist) return item.name;
  if (item is GenericShow) return item.title;
  if (item is GenericSimpleShow) return item.title;
  if (item is GenericSong) return item.title;
  if (item is Map<String, dynamic>) {
    return (item['title'] ?? item['name'] ?? '') as String;
  }
  return '';
}

bool _matchesLibrarySearchQuery(dynamic item, String normalizedQuery) {
  if (normalizedQuery.isEmpty) return true;
  if (libraryItemTitle(item).toLowerCase().contains(normalizedQuery)) {
    return true;
  }
  if (item is GenericPlaylist) {
    return item.author.displayName.toLowerCase().contains(normalizedQuery);
  }
  if (item is GenericAlbum) {
    return item.artists.any(
      (artist) => artist.name.toLowerCase().contains(normalizedQuery),
    );
  }
  if (item is GenericSimpleAlbum) {
    return item.artists.any(
      (artist) => artist.name.toLowerCase().contains(normalizedQuery),
    );
  }
  if (item is GenericSong) {
    return item.artists.any(
      (artist) => artist.name.toLowerCase().contains(normalizedQuery),
    );
  }
  if (item is GenericShow) {
    return item.publisher.toLowerCase().contains(normalizedQuery);
  }
  if (item is GenericSimpleShow) {
    return item.publisher.toLowerCase().contains(normalizedQuery);
  }
  return false;
}

String? _libraryItemKey(dynamic item) {
  if (item is PlaylistFolder) return 'folder:${item.id}';
  if (item is GenericPlaylist) return 'playlist:${item.id}';
  if (item is GenericAlbum || item is GenericSimpleAlbum) {
    final id = item is GenericAlbum
        ? item.id
        : (item as GenericSimpleAlbum).id;
    return 'album:$id';
  }
  if (item is GenericSimpleArtist || item is GenericArtist) {
    final id = item is GenericSimpleArtist
        ? item.id
        : (item as GenericArtist).id;
    return 'artist:$id';
  }
  if (item is GenericShow || item is GenericSimpleShow) {
    final id = item is GenericShow ? item.id : (item as GenericSimpleShow).id;
    return 'show:$id';
  }
  if (item is GenericSong) return 'song:${item.id}';
  if (item is Map<String, dynamic>) {
    final typename = item['__typename'] ?? item['type'];
    final id = item['uri'] as String? ?? item['id'] as String?;
    if ((typename == 'Folder' || typename == 'folder') && id != null) {
      return 'folder:$id';
    }
    if (id != null) return 'map:$id';
  }
  return null;
}

List<GenericPlaylist> _mergePlaylists(
  LibraryState library,
  LocalPlaylistState? localPlaylistState,
) {
  if (localPlaylistState == null) return library.playlists;

  final localPlaylists = localPlaylistState.genericPlaylists;
  final hiddenIds = localPlaylistState.hiddenCartridgePlaylistIds;
  final localById = {for (final p in localPlaylists) p.id: p};

  final merged = <GenericPlaylist>[];
  final seen = <String>{};

  for (final playlist in library.playlists) {
    if (hiddenIds.contains(playlist.id)) continue;
    final resolved = localById[playlist.id] ?? playlist;
    if (seen.add(resolved.id)) {
      merged.add(resolved);
    }
  }

  for (final playlist in localPlaylists) {
    if (seen.add(playlist.id)) {
      merged.add(playlist);
    }
  }

  return merged;
}

List<LibraryDisplayEntry> buildLibraryDisplayEntries({
  required LibraryState library,
  required LibraryFolderState folderState,
  LocalPlaylistState? localPlaylistState,
  required LibraryView view,
}) {
  final sortMode = folderState.sortMode;
  final allOrganized = library.allOrganized;

  // Track original cartridge order across any allOrganized entries so albums,
  // artists, playlists, and folders retain cartridge recency/added order.
  final originalOrder = <String, int>{};
  var nextOrderIndex = 0;
  if (allOrganized != null) {
    for (final raw in allOrganized) {
      final key = _libraryItemKey(raw);
      if (key != null && !originalOrder.containsKey(key)) {
        originalOrder[key] = nextOrderIndex++;
      }
    }
  }

  if (view == LibraryView.albums) {
    final albums = List<GenericAlbum>.from(library.albums);
    final albumListIndex = <String, int>{
      for (var i = 0; i < albums.length; i++) albums[i].id: i,
    };
    albums.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      final aOrig = originalOrder['album:${a.id}'] ??
          (1000000 + (albumListIndex[a.id] ?? 0));
      final bOrig = originalOrder['album:${b.id}'] ??
          (1000000 + (albumListIndex[b.id] ?? 0));
      if (a.isPinned && b.isPinned) {
        return aOrig.compareTo(bOrig);
      }
      if (sortMode == LibrarySortMode.alphabetical) {
        final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (cmp != 0) return cmp;
      }
      return aOrig.compareTo(bOrig);
    });
    return [for (final album in albums) LibraryDisplayEntry(item: album)];
  }

  if (view == LibraryView.artists) {
    final artists = List<GenericSimpleArtist>.from(library.artists);
    final artistListIndex = <String, int>{
      for (var i = 0; i < artists.length; i++) artists[i].id: i,
    };
    artists.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      final aOrig = originalOrder['artist:${a.id}'] ??
          (1000000 + (artistListIndex[a.id] ?? 0));
      final bOrig = originalOrder['artist:${b.id}'] ??
          (1000000 + (artistListIndex[b.id] ?? 0));
      if (a.isPinned && b.isPinned) {
        return aOrig.compareTo(bOrig);
      }
      if (sortMode == LibrarySortMode.alphabetical) {
        final cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        if (cmp != 0) return cmp;
      }
      return aOrig.compareTo(bOrig);
    });
    return [for (final artist in artists) LibraryDisplayEntry(item: artist)];
  }

  if (view == LibraryView.podcasts) {
    final shows = List<GenericShow>.from(library.shows);
    final showListIndex = <String, int>{
      for (var i = 0; i < shows.length; i++) shows[i].id: i,
    };
    shows.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      final aOrig = originalOrder['show:${a.id}'] ??
          (1000000 + (showListIndex[a.id] ?? 0));
      final bOrig = originalOrder['show:${b.id}'] ??
          (1000000 + (showListIndex[b.id] ?? 0));
      if (a.isPinned && b.isPinned) {
        return aOrig.compareTo(bOrig);
      }
      if (sortMode == LibrarySortMode.alphabetical) {
        final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (cmp != 0) return cmp;
      }
      return aOrig.compareTo(bOrig);
    });
    return [for (final show in shows) LibraryDisplayEntry(item: show)];
  }

  // LibraryView.all or LibraryView.playlists
  final includeAlbumsAndArtists = view == LibraryView.all;
  final mergedPlaylists = _mergePlaylists(library, localPlaylistState);
  final hiddenIds =
      localPlaylistState?.hiddenCartridgePlaylistIds ?? const <String>{};

  final playlistById = <String, GenericPlaylist>{
    for (final p in mergedPlaylists) p.id: p,
  };
  final albumById = <String, GenericAlbum>{
    for (final a in library.albums) a.id: a,
  };
  final artistById = <String, GenericSimpleArtist>{
    for (final a in library.artists) a.id: a,
  };
  final activeCartridgeId =
      library.selectedCartridgeId.isNotEmpty ? library.selectedCartridgeId : null;
  final scopedFolders = folderState.foldersForCartridge(activeCartridgeId);
  final folderMap = <String, PlaylistFolder>{
    for (final f in scopedFolders) f.id: f,
  };

  GenericPlaylist? likedPlaylist;
  for (final p in mergedPlaylists) {
    if (isLikedSongsPlaylistId(p.id)) {
      likedPlaylist = p;
      break;
    }
  }

  final topLevelItems = <dynamic>[];
  final folderPlaylists = <String, List<GenericPlaylist>>{};
  final seenPlaylistIds = <String>{};
  final seenTopLevelKeys = <String>{};

  void addPlaylistItem(GenericPlaylist raw) {
    if (isLikedSongsPlaylistId(raw.id)) {
      likedPlaylist ??= raw;
      return;
    }
    if (hiddenIds.contains(raw.id)) return;
    if (!seenPlaylistIds.add(raw.id)) return;

    final resolved = playlistById[raw.id] ?? raw;
    final assignedFolderId = folderState.folderIdForPlaylist(resolved.id);
    if (assignedFolderId != null && folderMap.containsKey(assignedFolderId)) {
      folderPlaylists.putIfAbsent(assignedFolderId, () => []).add(resolved);
    } else {
      final key = 'playlist:${resolved.id}';
      if (seenTopLevelKeys.add(key)) {
        topLevelItems.add(resolved);
      }
    }
  }

  void processOrganizedItem(dynamic raw) {
    if (raw == null) return;

    if (raw is PlaylistFolder) {
      final resolved = folderMap[raw.id] ?? raw;
      folderMap[resolved.id] = resolved;
      if (seenTopLevelKeys.add('folder:${resolved.id}')) {
        topLevelItems.add(resolved);
      }
      return;
    }

    if (raw is Map<String, dynamic>) {
      final typename = raw['__typename'] as String? ?? raw['type'] as String?;
      if (typename == 'Folder' || typename == 'folder') {
        final uri = raw['uri'] as String? ?? raw['id'] as String? ?? '';
        final folderId = uri.isNotEmpty ? uri : (raw['id'] as String? ?? '');
        if (folderId.isEmpty) return;
        final resolved =
            folderMap[folderId] ??
            PlaylistFolder(
              id: folderId,
              title: raw['name'] as String? ?? '',
              isPinned: raw['is_pinned'] == true,
              createdAt: DateTime.now(),
            );
        folderMap[folderId] = resolved;
        if (seenTopLevelKeys.add('folder:$folderId')) {
          topLevelItems.add(resolved);
        }
      }
      return;
    }

    if (raw is GenericPlaylist) {
      addPlaylistItem(raw);
      return;
    }

    if (!includeAlbumsAndArtists) return;

    if (raw is GenericAlbum || raw is GenericSimpleAlbum) {
      final id = raw is GenericAlbum
          ? raw.id
          : (raw as GenericSimpleAlbum).id;
      final resolved =
          albumById[id] ??
          (raw is GenericSimpleAlbum ? raw.toAlbum() : raw as GenericAlbum);
      if (seenTopLevelKeys.add('album:$id')) {
        topLevelItems.add(resolved);
      }
      return;
    }

    if (raw is GenericSimpleArtist || raw is GenericArtist) {
      final id = raw is GenericSimpleArtist
          ? raw.id
          : (raw as GenericArtist).id;
      final resolved =
          artistById[id] ??
          (raw is GenericSimpleArtist
              ? raw
              : GenericSimpleArtist(
                  id: (raw as GenericArtist).id,
                  source: raw.source,
                  name: raw.name,
                  thumbnailUrl: raw.thumbnailUrl,
                  isPinned: raw.isPinned,
                ));
      if (seenTopLevelKeys.add('artist:$id')) {
        topLevelItems.add(resolved);
      }
      return;
    }

    if (raw is GenericShow) {
      if (seenTopLevelKeys.add('show:${raw.id}')) {
        topLevelItems.add(raw);
      }
      return;
    }

    if (raw is GenericSong) {
      if (seenTopLevelKeys.add('song:${raw.id}')) {
        topLevelItems.add(raw);
      }
    }
  }

  if (allOrganized != null && allOrganized.isNotEmpty) {
    for (final raw in allOrganized) {
      processOrganizedItem(raw);
    }
  }

  // Ensure any folders, playlists, albums, or artists not represented in
  // allOrganized (e.g. locally created items or offline fallback) are included.
  for (final folder in scopedFolders) {
    if (seenTopLevelKeys.add('folder:${folder.id}')) {
      topLevelItems.add(folder);
    }
  }
  for (final playlist in mergedPlaylists) {
    addPlaylistItem(playlist);
  }
  if (includeAlbumsAndArtists) {
    for (final album in library.albums) {
      if (seenTopLevelKeys.add('album:${album.id}')) {
        topLevelItems.add(album);
      }
    }
    for (final artist in library.artists) {
      if (seenTopLevelKeys.add('artist:${artist.id}')) {
        topLevelItems.add(artist);
      }
    }
    for (final show in library.shows) {
      if (seenTopLevelKeys.add('show:${show.id}')) {
        topLevelItems.add(show);
      }
    }
  }

  // Assign deterministic fallback indices for items not present in allOrganized.
  final fallbackOrder = <String, int>{};
  var fallbackCursor = nextOrderIndex + 1000;
  for (final item in topLevelItems) {
    final key = _libraryItemKey(item);
    if (key != null &&
        !originalOrder.containsKey(key) &&
        !fallbackOrder.containsKey(key)) {
      fallbackOrder[key] = fallbackCursor++;
    }
  }

  int orderOf(dynamic item) {
    final key = _libraryItemKey(item);
    if (key == null) return fallbackCursor + 999999;
    return originalOrder[key] ?? fallbackOrder[key] ?? (fallbackCursor + 999999);
  }

  String? itemId(dynamic item) {
    if (item is GenericPlaylist) return item.id;
    if (item is GenericAlbum) return item.id;
    if (item is GenericSimpleAlbum) return item.id;
    if (item is GenericSimpleArtist) return item.id;
    if (item is GenericArtist) return item.id;
    if (item is GenericShow) return item.id;
    if (item is GenericSimpleShow) return item.id;
    if (item is GenericSong) return item.id;
    return null;
  }

  DateTime? lastPlayedOf(dynamic item) {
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
    final id = itemId(item);
    return id != null ? folderState.lastPlayedForItem(id) : null;
  }

  topLevelItems.sort((a, b) {
    final aPinned = isLibraryItemPinned(a);
    final bPinned = isLibraryItemPinned(b);
    if (aPinned != bPinned) {
      return aPinned ? -1 : 1;
    }
    if (aPinned && bPinned) {
      final cmp = orderOf(a).compareTo(orderOf(b));
      if (cmp != 0) return cmp;
      return libraryItemTitle(a).toLowerCase().compareTo(
        libraryItemTitle(b).toLowerCase(),
      );
    }

    switch (sortMode) {
      case LibrarySortMode.alphabetical:
        final cmp = libraryItemTitle(a).toLowerCase().compareTo(
          libraryItemTitle(b).toLowerCase(),
        );
        if (cmp != 0) return cmp;
        return orderOf(a).compareTo(orderOf(b));
      case LibrarySortMode.recentlyAdded:
        return orderOf(a).compareTo(orderOf(b));
      case LibrarySortMode.recent:
        final aTime = lastPlayedOf(a);
        final bTime = lastPlayedOf(b);
        if (aTime != null && bTime != null) {
          final cmp = bTime.compareTo(aTime);
          if (cmp != 0) return cmp;
        } else if (aTime != null) {
          return -1;
        } else if (bTime != null) {
          return 1;
        }
        return orderOf(a).compareTo(orderOf(b));
    }
  });

  List<GenericPlaylist> sortFolderChildren(List<GenericPlaylist> children) {
    final sorted = List<GenericPlaylist>.from(children);
    sorted.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      if (a.isPinned && b.isPinned) {
        return orderOf(a).compareTo(orderOf(b));
      }
      switch (sortMode) {
        case LibrarySortMode.alphabetical:
          final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
          if (cmp != 0) return cmp;
          return orderOf(a).compareTo(orderOf(b));
        case LibrarySortMode.recentlyAdded:
          return orderOf(a).compareTo(orderOf(b));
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
          return orderOf(a).compareTo(orderOf(b));
      }
    });
    return sorted;
  }

  final result = <LibraryDisplayEntry>[];
  if (likedPlaylist != null) {
    result.add(LibraryDisplayEntry(item: likedPlaylist));
  }

  for (final item in topLevelItems) {
    if (item is PlaylistFolder) {
      result.add(LibraryDisplayEntry(item: item));
      if (!folderState.isFolderCollapsed(item.id)) {
        final children = folderPlaylists[item.id];
        if (children != null && children.isNotEmpty) {
          for (final child in sortFolderChildren(children)) {
            result.add(LibraryDisplayEntry(item: child, folderId: item.id));
          }
        }
      }
    } else if (item is GenericPlaylist) {
      result.add(LibraryDisplayEntry(item: item, folderId: null));
    } else {
      result.add(LibraryDisplayEntry(item: item));
    }
  }

  return result;
}

/// Computes grid entries for the expanded desktop library view, supporting
/// folder drill-in ([activeFolderId]) and live filtering ([searchQuery])
/// across titles, owners/artists, and playlists inside folders.
List<LibraryDisplayEntry> buildExpandedLibraryEntries({
  required LibraryState library,
  required LibraryFolderState folderState,
  LocalPlaylistState? localPlaylistState,
  required LibraryView view,
  String? activeFolderId,
  String searchQuery = '',
}) {
  final normalizedQuery = searchQuery.trim().toLowerCase();
  final sortMode = folderState.sortMode;
  final allOrganized = library.allOrganized;

  final originalOrder = <String, int>{};
  var nextOrderIndex = 0;
  if (allOrganized != null) {
    for (final raw in allOrganized) {
      final key = _libraryItemKey(raw);
      if (key != null && !originalOrder.containsKey(key)) {
        originalOrder[key] = nextOrderIndex++;
      }
    }
  }

  if (activeFolderId == null &&
      (view == LibraryView.albums ||
          view == LibraryView.artists ||
          view == LibraryView.podcasts)) {
    final baseEntries = buildLibraryDisplayEntries(
      library: library,
      folderState: folderState,
      localPlaylistState: localPlaylistState,
      view: view,
    );
    if (normalizedQuery.isEmpty) return baseEntries;
    return baseEntries
        .where(
          (entry) => _matchesLibrarySearchQuery(entry.item, normalizedQuery),
        )
        .toList();
  }

  final mergedPlaylists = _mergePlaylists(library, localPlaylistState);
  final playlistById = <String, GenericPlaylist>{
    for (final p in mergedPlaylists) p.id: p,
  };
  final hiddenIds =
      localPlaylistState?.hiddenCartridgePlaylistIds ?? const <String>{};
  final activeCartridgeId =
      library.selectedCartridgeId.isNotEmpty ? library.selectedCartridgeId : null;
  final folderMap = <String, PlaylistFolder>{
    for (final f in folderState.foldersForCartridge(activeCartridgeId)) f.id: f,
  };

  if (activeFolderId != null) {
    final children = <GenericPlaylist>[];
    final seenIds = <String>{};

    if (allOrganized != null) {
      for (final raw in allOrganized) {
        if (raw is GenericPlaylist &&
            !isLikedSongsPlaylistId(raw.id) &&
            !hiddenIds.contains(raw.id) &&
            folderState.folderIdForPlaylist(raw.id) == activeFolderId &&
            seenIds.add(raw.id)) {
          final live = playlistById[raw.id];
          children.add(live ?? raw);
        }
      }
    }
    for (final playlist in mergedPlaylists) {
      if (!isLikedSongsPlaylistId(playlist.id) &&
          !hiddenIds.contains(playlist.id) &&
          folderState.folderIdForPlaylist(playlist.id) == activeFolderId &&
          seenIds.add(playlist.id)) {
        children.add(playlist);
      }
    }

    final fallback = <String, int>{};
    var cursor = nextOrderIndex + 1000;
    for (final child in children) {
      final key = 'playlist:${child.id}';
      if (!originalOrder.containsKey(key)) {
        fallback[key] = cursor++;
      }
    }
    int orderOfPlaylist(GenericPlaylist p) {
      final key = 'playlist:${p.id}';
      return originalOrder[key] ?? fallback[key] ?? cursor;
    }

    children.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      if (a.isPinned && b.isPinned) {
        return orderOfPlaylist(a).compareTo(orderOfPlaylist(b));
      }
      switch (sortMode) {
        case LibrarySortMode.alphabetical:
          final cmp = a.title.toLowerCase().compareTo(b.title.toLowerCase());
          if (cmp != 0) return cmp;
          return orderOfPlaylist(a).compareTo(orderOfPlaylist(b));
        case LibrarySortMode.recentlyAdded:
          return orderOfPlaylist(a).compareTo(orderOfPlaylist(b));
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
          return orderOfPlaylist(a).compareTo(orderOfPlaylist(b));
      }
    });

    return [
      for (final playlist in children)
        if (_matchesLibrarySearchQuery(playlist, normalizedQuery))
          LibraryDisplayEntry(item: playlist, folderId: activeFolderId),
    ];
  }

  // Top-level expanded grid (LibraryView.all or LibraryView.playlists)
  if (normalizedQuery.isEmpty) {
    final flatEntries = buildLibraryDisplayEntries(
      library: library,
      folderState: folderState,
      localPlaylistState: localPlaylistState,
      view: view,
    );
    // Do not expand folder children inline in top-level grid view.
    return flatEntries.where((e) => e.folderId == null).toList();
  }

  // Searching from top-level matches top-level items AND playlists inside folders.
  final candidates = <dynamic>[];
  final seenKeys = <String>{};
  GenericPlaylist? likedPlaylist;

  for (final playlist in mergedPlaylists) {
    if (isLikedSongsPlaylistId(playlist.id)) {
      likedPlaylist = playlist;
      break;
    }
  }

  final topLevelAndCollapsed = buildLibraryDisplayEntries(
    library: library,
    folderState: folderState,
    localPlaylistState: localPlaylistState,
    view: view,
  );
  for (final entry in topLevelAndCollapsed) {
    final item = entry.item;
    if (item is GenericPlaylist && isLikedSongsPlaylistId(item.id)) {
      continue;
    }
    final key = _libraryItemKey(item);
    if (key != null && seenKeys.add(key)) {
      candidates.add(item);
    }
  }
  // Ensure playlists inside collapsed folders are also searchable from top level.
  for (final playlist in mergedPlaylists) {
    if (isLikedSongsPlaylistId(playlist.id)) continue;
    final key = 'playlist:${playlist.id}';
    if (seenKeys.add(key)) {
      candidates.add(playlist);
    }
  }

  final fallback = <String, int>{};
  var cursor = nextOrderIndex + 1000;
  for (final item in candidates) {
    final key = _libraryItemKey(item);
    if (key != null && !originalOrder.containsKey(key)) {
      fallback[key] = cursor++;
    }
  }
  int orderOf(dynamic item) {
    final key = _libraryItemKey(item);
    if (key == null) return cursor + 999999;
    return originalOrder[key] ?? fallback[key] ?? (cursor + 999999);
  }

  final matches = candidates
      .where((item) => _matchesLibrarySearchQuery(item, normalizedQuery))
      .toList();

  matches.sort((a, b) {
    final aPinned = isLibraryItemPinned(a);
    final bPinned = isLibraryItemPinned(b);
    if (aPinned != bPinned) return aPinned ? -1 : 1;
    if (aPinned && bPinned) {
      return orderOf(a).compareTo(orderOf(b));
    }
    if (sortMode == LibrarySortMode.alphabetical) {
      final cmp = libraryItemTitle(a).toLowerCase().compareTo(
        libraryItemTitle(b).toLowerCase(),
      );
      if (cmp != 0) return cmp;
    }
    return orderOf(a).compareTo(orderOf(b));
  });

  final results = <LibraryDisplayEntry>[];
  if (likedPlaylist != null &&
      _matchesLibrarySearchQuery(likedPlaylist, normalizedQuery)) {
    results.add(LibraryDisplayEntry(item: likedPlaylist));
  }
  for (final item in matches) {
    String? assignedFolder;
    if (item is GenericPlaylist) {
      final fid = folderState.folderIdForPlaylist(item.id);
      if (fid != null && folderMap.containsKey(fid)) {
        assignedFolder = fid;
      }
    }
    results.add(LibraryDisplayEntry(item: item, folderId: assignedFolder));
  }
  return results;
}
