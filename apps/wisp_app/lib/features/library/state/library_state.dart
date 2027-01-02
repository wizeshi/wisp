// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart' show ChangeNotifier, VoidCallback, listEquals, setEquals;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wisp/core/utils/liked_songs.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/library_folder.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/services/system/connectivity_service.dart';

/// Lightweight, flattened representation of a playlist's track membership:
/// `{ id: "playlistId", source: "source", tracks: trackIDsList }`.
/// Avoids retaining thousands of full [PlaylistItem] / [GenericSong] objects in RAM.
class LightweightPlaylistTracks {
  final String id;
  final String source;
  final List<String> tracks;
  final Map<String, String> trackUids;

  const LightweightPlaylistTracks({
    required this.id,
    required this.source,
    required this.tracks,
    this.trackUids = const {},
  });

  factory LightweightPlaylistTracks.fromItems({
    required String id,
    required String source,
    required Iterable<PlaylistItem> items,
  }) {
    final trackIds = <String>[];
    final uids = <String, String>{};
    for (final item in items) {
      if (item.id.isEmpty) continue;
      final clean = cleanTrackId(item.id);
      trackIds.add(clean);
      final uid = item.uid;
      if (uid != null && uid.isNotEmpty) {
        uids[clean] = uid;
      }
    }
    return LightweightPlaylistTracks(
      id: id,
      source: source,
      tracks: List.unmodifiable(trackIds),
      trackUids: Map.unmodifiable(uids),
    );
  }

  bool containsTrack(String trackId) {
    if (trackId.isEmpty) return false;
    final clean = cleanTrackId(trackId);
    return tracks.length > 16
        ? _cachedTrackSet.contains(clean) || _cachedTrackSet.contains(trackId)
        : tracks.contains(clean) || tracks.contains(trackId);
  }

  static final Expando<Set<String>> _trackSetCache = Expando<Set<String>>();
  Set<String> get _cachedTrackSet =>
      _trackSetCache[tracks] ??= Set<String>.unmodifiable(tracks);

  String? uidForTrack(String trackId) {
    final clean = cleanTrackId(trackId);
    return trackUids[clean] ?? trackUids[trackId];
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'source': source,
    'tracks': tracks,
  };

  static String cleanTrackId(String id) =>
      id.contains(':') ? id.split(':').last : id;
}

class LibraryState extends ChangeNotifier {
  List<GenericPlaylist> _remotePlaylists = [];
  List<GenericPlaylist> _localPlaylists = [];
  Set<String> _hiddenRemotePlaylistIds = {};
  List<GenericAlbum> _albums = [];
  List<GenericSimpleArtist> _artists = [];
  List<GenericShow> _shows = [];
  List<dynamic>? _allOrganized;
  final Set<String> _editablePlaylistIds = {};
  final Map<String, LightweightPlaylistTracks> _playlistTrackIndex = {};
  List<GenericPlaylist>? _cachedMergedPlaylists;
  Set<String>? _cachedFollowedArtistIds;
  Set<String>? _cachedSavedAlbumIds;
  Set<String>? _cachedSavedShowIds;

  static const String _prefsKeySelectedCartridge = 'selected_cartridge_library';

  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _wasAuthenticated = false;
  bool _hasInitialLoaded = false;
  String? _selectedCartridgeId;
  bool _loadedSelectedCartridgePref = false;
  int _loadSequence = 0;

  MetadataManager? _metadataManager;
  LibraryFolderState? _folderState;
  VoidCallback? _authListener;

  List<GenericPlaylist> get playlists =>
      _cachedMergedPlaylists ??= _mergePlaylists();
  List<GenericAlbum> get albums => _albums;
  List<GenericSimpleArtist> get artists => _artists;
  List<GenericShow> get shows => _shows;
  List<dynamic>? get allOrganized => _allOrganized;
  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;

  List<MetadataCartridge> get availableLibraryCartridges =>
      _metadataManager?.getCartridgesWithCapability(MetadataCapability.library) ??
      const <MetadataCartridge>[];

  String get selectedCartridgeId {
    final cartridges = availableLibraryCartridges;
    final saved = _selectedCartridgeId;
    if (saved != null &&
        cartridges.any((c) => c.cartridgeId.toLowerCase() == saved)) {
      return saved;
    }
    if (cartridges.isNotEmpty) {
      return cartridges.first.cartridgeId.toLowerCase();
    }
    return _metadataManager?.activeCatalogCartridge?.cartridgeId.toLowerCase() ??
        '';
  }

  Future<void> _ensureSelectedCartridgeLoaded() async {
    if (_loadedSelectedCartridgePref) return;
    _loadedSelectedCartridgePref = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKeySelectedCartridge);
      if (saved != null && saved.trim().isNotEmpty) {
        _selectedCartridgeId = saved.trim().toLowerCase();
      }
    } catch (_) {}
  }

  Future<void> setSelectedCartridge(String cartridgeId) async {
    final clean = cartridgeId.trim().toLowerCase();
    if (clean.isEmpty) return;
    final previousEffective = selectedCartridgeId;
    _selectedCartridgeId = clean;
    _loadedSelectedCartridgePref = true;
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_prefsKeySelectedCartridge, clean))
        .catchError((_) => false);
    if (clean == previousEffective) {
      notifyListeners();
      return;
    }
    _clearRemoteItems();
    _wasAuthenticated =
        _metadataManager?.isAuthenticatedFor(cartridgeId: clean) ?? false;
    notifyListeners();
    await loadLibrary(policy: MetadataFetchPolicy.refreshIfExpired);
  }

  void _clearRemoteItems() {
    _remotePlaylists = [];
    _albums = [];
    _artists = [];
    _shows = [];
    _allOrganized = null;
    _editablePlaylistIds.clear();
    _playlistTrackIndex.clear();
    _cachedMergedPlaylists = null;
    _cachedFollowedArtistIds = null;
    _cachedSavedAlbumIds = null;
    _cachedSavedShowIds = null;
  }

  void _invalidateMergedPlaylists() {
    _cachedMergedPlaylists = null;
  }

  void bind({
    required MetadataManager metadataManager,
    required LocalPlaylistState localPlaylistState,
    required LibraryFolderState folderState,
  }) {
    _folderState = folderState;
    final nextLocal = localPlaylistState.genericPlaylists;
    final nextHidden = localPlaylistState.hiddenCartridgePlaylistIds;
    var changed = false;

    if (!identical(_localPlaylists, nextLocal) &&
        !listEquals(_localPlaylists, nextLocal)) {
      _localPlaylists = nextLocal;
      changed = true;
    }
    if (!setEquals(_hiddenRemotePlaylistIds, nextHidden)) {
      _hiddenRemotePlaylistIds = Set<String>.from(nextHidden);
      changed = true;
    }
    if (changed) {
      _invalidateMergedPlaylists();
      notifyListeners();
    }

    if (_metadataManager != metadataManager) {
      if (_authListener != null) {
        _metadataManager?.removeListener(_authListener!);
      }
      _metadataManager = metadataManager;
      _authListener = _handleAuthChange;
      metadataManager.addListener(_authListener!);
      unawaited(_ensureSelectedCartridgeLoaded().then((_) {
        final targetId = selectedCartridgeId;
        final isAuthed = targetId.isNotEmpty
            ? metadataManager.isAuthenticatedFor(cartridgeId: targetId)
            : metadataManager.isAuthenticated;
        _wasAuthenticated = isAuthed;
        if (isAuthed && !_hasInitialLoaded) {
          _hasInitialLoaded = true;
          unawaited(loadLibrary());
        } else {
          notifyListeners();
        }
      }));
    } else if (!_hasInitialLoaded) {
      final targetId = selectedCartridgeId;
      final isAuthed = targetId.isNotEmpty
          ? metadataManager.isAuthenticatedFor(cartridgeId: targetId)
          : metadataManager.isAuthenticated;
      if (isAuthed) {
        _hasInitialLoaded = true;
        Future.microtask(() => loadLibrary());
      }
    }
  }

  void _handleAuthChange() {
    final manager = _metadataManager;
    if (manager == null) return;
    final targetId = selectedCartridgeId;
    final isAuthenticated = targetId.isNotEmpty
        ? manager.isAuthenticatedFor(cartridgeId: targetId)
        : manager.isAuthenticated;
    if (isAuthenticated && !_wasAuthenticated) {
      _wasAuthenticated = true;
      _hasInitialLoaded = true;
      loadLibrary();
    } else if (!isAuthenticated && _wasAuthenticated) {
      _wasAuthenticated = false;
      _hasInitialLoaded = false;
      _clearRemoteItems();
      notifyListeners();
    }
  }

  Future<void> refresh() {
    return loadLibrary(policy: MetadataFetchPolicy.refreshAlways);
  }

  Future<void> loadLibrary({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final manager = _metadataManager;
    if (manager == null) return;

    await _ensureSelectedCartridgeLoaded();

    if (!manager.hasEnabledCartridges ||
        !manager.hasAnyCapability(MetadataCapability.library)) {
      _isLoading = false;
      _isRefreshing = false;
      notifyListeners();
      return;
    }

    final targetCartridgeId = selectedCartridgeId;
    if (targetCartridgeId.isEmpty) {
      _isLoading = false;
      _isRefreshing = false;
      notifyListeners();
      return;
    }

    final requestSeq = ++_loadSequence;
    final hasData = _remotePlaylists.isNotEmpty ||
        _albums.isNotEmpty ||
        _artists.isNotEmpty;

    if (!hasData) {
      _isLoading = true;
    } else {
      _isRefreshing = true;
    }
    notifyListeners();

    try {
      if (!manager.isAuthenticatedFor(cartridgeId: targetCartridgeId)) {
        await manager.checkAuthState(cartridgeId: targetCartridgeId);
      }
      if (requestSeq != _loadSequence) return;

      if (!manager.isAuthenticatedFor(cartridgeId: targetCartridgeId)) {
        _clearRemoteItems();
        _isLoading = false;
        _isRefreshing = false;
        notifyListeners();
        return;
      }

      final sortMode = _folderState?.sortMode ?? LibrarySortMode.recent;

      // Quick offline/cache-first check if state is currently empty
      if (!hasData) {
        try {
          final cachedLib = await manager.getUserLibrary(
            cartridgeId: targetCartridgeId,
            sortMode: sortMode,
            policy: MetadataFetchPolicy.cacheFirst,
          );
          if (requestSeq != _loadSequence) return;
          if (cachedLib != null) {
            final initialLikedPlaylist = buildLikedSongsPlaylist(
              userDisplayName: manager.userDisplayNameFor(targetCartridgeId),
              total: manager.likedTracksTotalCountFor(targetCartridgeId),
              source: targetCartridgeId,
            );
            final intPlaylists = cachedLib.saved_playlists;
            final plWithLiked = [
              initialLikedPlaylist,
              ...intPlaylists
                  .where((p) => p.id != likedSongsPlaylistId)
                  .map(_indexAndStripSongs),
            ];
            _remotePlaylists = plWithLiked;
            _albums = cachedLib.saved_albums;
            _shows = cachedLib.saved_shows;
            _artists = cachedLib.saved_artists
                .map(
                  (a) => GenericSimpleArtist(
                    id: a.id,
                    source: a.source,
                    name: a.name,
                    thumbnailUrl: a.thumbnailUrl,
                    isPinned: a.isPinned,
                  ),
                )
                .toList();
            _allOrganized = [
              initialLikedPlaylist,
              ...cachedLib.all_organized?.map(
                    (item) => item is GenericPlaylist
                        ? _indexAndStripSongs(item)
                        : item,
                  ) ??
                  [],
            ];
            _isLoading = false;
            _isRefreshing = true;
            notifyListeners();
          }
        } catch (_) {}
      }

      final isOnline = await ConnectivityService.instance.checkOnline();
      if (requestSeq != _loadSequence) return;
      if (!isOnline) {
        _isLoading = false;
        _isRefreshing = false;
        notifyListeners();
        return;
      }

      await manager.fetchUserProfile(cartridgeId: targetCartridgeId);
      if (requestSeq != _loadSequence) return;

      List<PlaylistItem> cachedLiked = const [];
      if (policy == MetadataFetchPolicy.refreshAlways) {
        cachedLiked = await manager.getUserSavedTracks(
          cartridgeId: targetCartridgeId,
          limit: 50,
          offset: 0,
          policy: policy,
        );
        if (requestSeq != _loadSequence) return;
        manager.setLikedTracksFromItems(
          cachedLiked,
          cartridgeId: targetCartridgeId,
          replace: false,
        );
      } else {
        cachedLiked = await manager.getUserSavedTracks(
          cartridgeId: targetCartridgeId,
          limit: 50,
          offset: 0,
          policy: MetadataFetchPolicy.refreshIfExpired,
        );
        if (requestSeq != _loadSequence) return;
        if (cachedLiked.isNotEmpty) {
          manager.setLikedTracksFromItems(
            cachedLiked,
            cartridgeId: targetCartridgeId,
            replace: false,
          );
        }
      }

      final likedPlaylist = buildLikedSongsPlaylist(
        userDisplayName: manager.userDisplayNameFor(targetCartridgeId),
        total: manager.likedTracksTotalCountFor(targetCartridgeId) ??
            cachedLiked.length,
        source: targetCartridgeId,
      );

      final userLibrary = await manager.getUserLibrary(
            cartridgeId: targetCartridgeId,
            sortMode: sortMode,
            policy: MetadataFetchPolicy.refreshAlways,
          ) ??
          const GenericLibrary(
            saved_albums: [],
            saved_playlists: [],
            saved_artists: [],
          );
      if (requestSeq != _loadSequence) return;

      final folderState = _folderState;
      if (folderState != null) {
        try {
          await folderState.migrateUnscopedFolders(targetCartridgeId);
          final all = userLibrary.all_organized;
          if (all != null && all.isNotEmpty) {
            final remoteFolders = <PlaylistFolder>[];
            for (final e in all) {
              if (e is Map<String, dynamic>) {
                final t = e['__typename'] as String? ?? e['type'] as String?;
                if (t == 'Folder' || t == 'folder') {
                  final uri = e['uri'] as String? ?? e['id'] as String? ?? '';
                  final id = uri.isNotEmpty ? uri : (e['id'] as String? ?? '');
                  final name = e['name'] as String? ?? '';
                  final isPinned = e['is_pinned'] as bool? ?? false;
                  remoteFolders.add(
                    PlaylistFolder(
                      id: id,
                      title: name,
                      isPinned: isPinned,
                      createdAt: DateTime.now(),
                      cartridgeId: targetCartridgeId,
                    ),
                  );
                }
              }
            }
            if (remoteFolders.isNotEmpty) {
              await folderState.importRemoteFolders(
                remoteFolders,
                cartridgeId: targetCartridgeId,
              );
            }
          }

          if (userLibrary.folderAssignments != null) {
            final remotePlaylistIds =
                userLibrary.saved_playlists.map((p) => p.id).toSet();
            await folderState.syncRemoteAssignments(
              remoteAssignments: userLibrary.folderAssignments!,
              remotePlaylistIds: remotePlaylistIds,
            );
          }
        } catch (e) {
          logger.w('[LibraryState] Failed to process remote folders: $e');
        }
      }

      final editableFuture = manager
          .getEditablePlaylistIds(cartridgeId: targetCartridgeId)
          .catchError((_) => const <String>{});

      final internalPlaylists = userLibrary.saved_playlists;
      final editableIds = await editableFuture;
      if (requestSeq != _loadSequence) return;
      _editablePlaylistIds
        ..clear()
        ..addAll(editableIds);
      final playlistsWithLiked = [
        likedPlaylist,
        ...internalPlaylists
            .where((p) => p.id != likedSongsPlaylistId)
            .map(_indexAndStripSongs),
      ];

      final allWithLiked = [
        likedPlaylist,
        ...userLibrary.all_organized?.map(
              (item) =>
                  item is GenericPlaylist ? _indexAndStripSongs(item) : item,
            ) ??
            [],
      ];

      _remotePlaylists = playlistsWithLiked;
      _albums = userLibrary.saved_albums;
      _shows = userLibrary.saved_shows;
      _artists = userLibrary.saved_artists
          .map(
            (a) => GenericSimpleArtist(
              id: a.id,
              source: a.source,
              name: a.name,
              thumbnailUrl: a.thumbnailUrl,
              isPinned: a.isPinned,
            ),
          )
          .toList();
      _allOrganized = allWithLiked;
      manager.permissionsCache.clear();

      folderState?.syncPlaylists(playlists);
    } catch (e) {
      logger.e('[LibraryState] Failed to load library data', error: e);
    } finally {
      if (requestSeq == _loadSequence) {
        _isLoading = false;
        _isRefreshing = false;
        notifyListeners();
        unawaited(_hydrateEditablePlaylistTracks());
      }
    }
  }

  String _normalizeEntityId(String id) =>
      LightweightPlaylistTracks.cleanTrackId(id);

  bool isArtistFollowed(String artistId) {
    final ids = _cachedFollowedArtistIds ??=
        _artists.map((artist) => _normalizeEntityId(artist.id)).toSet();
    return ids.contains(_normalizeEntityId(artistId));
  }

  bool isAlbumSaved(String albumId) {
    final ids = _cachedSavedAlbumIds ??=
        _albums.map((album) => _normalizeEntityId(album.id)).toSet();
    return ids.contains(_normalizeEntityId(albumId));
  }

  bool isShowSaved(String showId) {
    final ids = _cachedSavedShowIds ??=
        _shows.map((show) => _normalizeEntityId(show.id)).toSet();
    return ids.contains(_normalizeEntityId(showId));
  }

  bool isPlaylistInLibrary(String playlistId) {
    final clean = _normalizeEntityId(playlistId);
    return _remotePlaylists.any(
          (p) => p.id == playlistId || _normalizeEntityId(p.id) == clean,
        ) ||
        _localPlaylists.any(
          (p) => p.id == playlistId || _normalizeEntityId(p.id) == clean,
        );
  }

  bool isPlaylistEditable(String playlistId) {
    final clean = _normalizeEntityId(playlistId);
    if (_localPlaylists.any(
      (p) => p.id == playlistId || _normalizeEntityId(p.id) == clean,
    )) {
      return true;
    }
    return _editablePlaylistIds.contains(clean) ||
        _editablePlaylistIds.contains(playlistId);
  }

  void markPlaylistEditable(String playlistId) {
    final clean = _normalizeEntityId(playlistId);
    if (_editablePlaylistIds.add(clean)) {
      notifyListeners();
    }
  }

  void addPlaylist(GenericPlaylist playlist) {
    final clean = _normalizeEntityId(playlist.id);
    if (_remotePlaylists.any(
      (p) => p.id == playlist.id || _normalizeEntityId(p.id) == clean,
    )) {
      return;
    }
    _remotePlaylists = [..._remotePlaylists, _indexAndStripSongs(playlist)];
    _invalidateMergedPlaylists();
    notifyListeners();
  }

  void updatePlaylistMetadata(
    String playlistId, {
    String? title,
    String? description,
    bool? isPublic,
  }) {
    bool changed = false;
    final rIdx = _remotePlaylists.indexWhere((p) => p.id == playlistId);
    if (rIdx != -1) {
      _remotePlaylists[rIdx] = _remotePlaylists[rIdx].copyWith(
        title: title,
        description: description,
        isPublic: isPublic,
      );
      changed = true;
    }
    final all = _allOrganized;
    if (all != null) {
      for (var i = 0; i < all.length; i++) {
        final item = all[i];
        if (item is GenericPlaylist && item.id == playlistId) {
          all[i] = item.copyWith(
            title: title,
            description: description,
            isPublic: isPublic,
          );
          changed = true;
        }
      }
    }
    if (changed) {
      _invalidateMergedPlaylists();
      notifyListeners();
    }
  }

  void setLibrary({
    required List<GenericPlaylist> playlists,
    required List<GenericAlbum> albums,
    required List<GenericSimpleArtist> artists,
    List<GenericShow>? shows,
    List<dynamic>? allOrganized,
  }) {
    _remotePlaylists = playlists.map(_indexAndStripSongs).toList();
    _albums = albums;
    _artists = artists;
    if (shows != null) _shows = shows;
    _cachedFollowedArtistIds = null;
    _cachedSavedAlbumIds = null;
    _cachedSavedShowIds = null;
    _invalidateMergedPlaylists();
    if (allOrganized != null) {
      _allOrganized = allOrganized
          .map((item) => item is GenericPlaylist ? _indexAndStripSongs(item) : item)
          .toList();
    }
    notifyListeners();
  }

  /// Updates sort mode and refreshes library items from cartridge while keeping
  /// existing items visible during background revalidation.
  Future<void> setSortModeAndReload(LibrarySortMode mode) async {
    final folderState = _folderState;
    if (folderState != null) {
      await folderState.setSortMode(mode);
    }
    await loadLibrary(policy: MetadataFetchPolicy.refreshAlways);
  }

  void setLocalPlaylists(List<GenericPlaylist> playlists) {
    if (identical(_localPlaylists, playlists) ||
        listEquals(_localPlaylists, playlists)) {
      return;
    }
    _localPlaylists = playlists;
    _invalidateMergedPlaylists();
    notifyListeners();
  }

  void setHiddenRemotePlaylistIds(Set<String> ids) {
    if (setEquals(_hiddenRemotePlaylistIds, ids)) return;
    _hiddenRemotePlaylistIds = Set<String>.from(ids);
    _invalidateMergedPlaylists();
    notifyListeners();
  }

  void addArtist(GenericSimpleArtist artist) {
    if (isArtistFollowed(artist.id)) return;
    _artists = [..._artists, artist];
    _cachedFollowedArtistIds?.add(_normalizeEntityId(artist.id));
    notifyListeners();
  }

  void removeArtist(String artistId) {
    final clean = _normalizeEntityId(artistId);
    final next = _artists
        .where((artist) => _normalizeEntityId(artist.id) != clean)
        .toList();
    if (next.length == _artists.length) return;
    _artists = next;
    _cachedFollowedArtistIds?.remove(clean);
    notifyListeners();
  }

  void addAlbum(GenericAlbum album) {
    if (isAlbumSaved(album.id)) return;
    _albums = [..._albums, album];
    _cachedSavedAlbumIds?.add(_normalizeEntityId(album.id));
    notifyListeners();
  }

  void removeAlbum(String albumId) {
    final clean = _normalizeEntityId(albumId);
    final next = _albums
        .where((album) => _normalizeEntityId(album.id) != clean)
        .toList();
    if (next.length == _albums.length) return;
    _albums = next;
    _cachedSavedAlbumIds?.remove(clean);
    notifyListeners();
  }

  void addShow(GenericShow show) {
    if (isShowSaved(show.id)) return;
    _shows = [..._shows, show];
    _cachedSavedShowIds?.add(_normalizeEntityId(show.id));
    notifyListeners();
  }

  void removeShow(String showId) {
    final clean = _normalizeEntityId(showId);
    final next = _shows
        .where((show) => _normalizeEntityId(show.id) != clean)
        .toList();
    if (next.length == _shows.length) return;
    _shows = next;
    _cachedSavedShowIds?.remove(clean);
    notifyListeners();
  }

  void removePlaylist(String playlistId) {
    final clean = _normalizeEntityId(playlistId);
    _playlistTrackIndex.remove(playlistId);
    _playlistTrackIndex.remove(clean);
    _remotePlaylists = _remotePlaylists
        .where(
          (p) => p.id != playlistId && _normalizeEntityId(p.id) != clean,
        )
        .toList();
    _invalidateMergedPlaylists();
    if (_allOrganized != null) {
      _allOrganized = _allOrganized!.where((item) {
        if (item is GenericPlaylist &&
            (item.id == playlistId || _normalizeEntityId(item.id) == clean)) {
          return false;
        }
        if (item is Map<String, dynamic> &&
            (item['id'] == playlistId ||
                item['uri']?.toString().contains(clean) == true)) {
          return false;
        }
        return true;
      }).toList();
    }
    notifyListeners();
  }

  /// Returns the flattened track ID index for [playlistId], if hydrated.
  LightweightPlaylistTracks? getPlaylistTrackIndex(String playlistId) {
    return _playlistTrackIndex[playlistId];
  }

  /// Strips heavy [PlaylistItem] lists from [playlist] while indexing its track IDs.
  GenericPlaylist _indexAndStripSongs(GenericPlaylist playlist) {
    final songs = playlist.songs;
    if (songs != null && songs.isNotEmpty) {
      _playlistTrackIndex[playlist.id] = LightweightPlaylistTracks.fromItems(
        id: playlist.id,
        source: playlist.source,
        items: songs,
      );
    }
    if (songs == null) return playlist;
    return GenericPlaylist(
      id: playlist.id,
      source: playlist.source,
      title: playlist.title,
      description: playlist.description,
      thumbnailUrl: playlist.thumbnailUrl,
      author: playlist.author,
      songs: null,
      durationSecs: playlist.durationSecs,
      total: playlist.total ?? songs.length,
      hasMore: playlist.hasMore,
      isPinned: playlist.isPinned,
    );
  }

  void updatePlaylistSongs(String playlistId, List<PlaylistItem> songs) {
    bool changed = false;
    final previousCount = _playlistTrackIndex[playlistId]?.tracks.length;
    final rIdx = _remotePlaylists.indexWhere((p) => p.id == playlistId);
    final source = rIdx != -1
        ? _remotePlaylists[rIdx].source
        : (_metadataManager?.activeCartridgeId ?? '');
    _playlistTrackIndex[playlistId] = LightweightPlaylistTracks.fromItems(
      id: playlistId,
      source: source,
      items: songs,
    );

    if (rIdx != -1) {
      final old = _remotePlaylists[rIdx];
      final oldCount = previousCount ?? old.songs?.length ?? songs.length;
      final diff = songs.length - oldCount;
      final newTotal = max(0, (old.total ?? songs.length) + diff);
      _remotePlaylists[rIdx] = _indexAndStripSongs(
        old.copyWith(total: newTotal),
      );
      changed = true;
    }
    final all = _allOrganized;
    if (all != null) {
      for (var i = 0; i < all.length; i++) {
        final item = all[i];
        if (item is GenericPlaylist && item.id == playlistId) {
          final oldCount = previousCount ?? item.songs?.length ?? songs.length;
          final diff = songs.length - oldCount;
          final newTotal = max(0, (item.total ?? songs.length) + diff);
          all[i] = _indexAndStripSongs(item.copyWith(total: newTotal));
          changed = true;
        }
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  void addTrackIdToPlaylist(
    String playlistId,
    String trackId, {
    String? source,
    String? uid,
  }) {
    final clean = LightweightPlaylistTracks.cleanTrackId(trackId);
    final existing = _playlistTrackIndex[playlistId];
    if (existing != null && existing.containsTrack(clean)) return;

    final nextTracks = <String>[...?existing?.tracks, clean];
    final nextUids = <String, String>{...?existing?.trackUids};
    if (uid != null && uid.isNotEmpty) {
      nextUids[clean] = uid;
    }
    _playlistTrackIndex[playlistId] = LightweightPlaylistTracks(
      id: playlistId,
      source: source ?? existing?.source ?? _metadataManager?.activeCartridgeId ?? '',
      tracks: List.unmodifiable(nextTracks),
      trackUids: Map.unmodifiable(nextUids),
    );
    _adjustPlaylistTotal(playlistId, 1);
  }

  void removeTrackIdFromPlaylist(String playlistId, String trackId) {
    final clean = LightweightPlaylistTracks.cleanTrackId(trackId);
    final existing = _playlistTrackIndex[playlistId];
    if (existing == null || !existing.containsTrack(clean)) return;

    final nextTracks = existing.tracks
        .where((id) => id != clean && id != trackId)
        .toList(growable: false);
    final nextUids = Map<String, String>.from(existing.trackUids)
      ..remove(clean)
      ..remove(trackId);
    _playlistTrackIndex[playlistId] = LightweightPlaylistTracks(
      id: playlistId,
      source: existing.source,
      tracks: nextTracks,
      trackUids: Map.unmodifiable(nextUids),
    );
    _adjustPlaylistTotal(playlistId, -1);
  }

  void _adjustPlaylistTotal(String playlistId, int delta) {
    bool changed = false;
    final rIdx = _remotePlaylists.indexWhere((p) => p.id == playlistId);
    if (rIdx != -1) {
      final old = _remotePlaylists[rIdx];
      final currentCount = _playlistTrackIndex[playlistId]?.tracks.length ?? 0;
      final newTotal = max(0, (old.total ?? currentCount) + delta);
      _remotePlaylists[rIdx] = old.copyWith(total: newTotal);
      changed = true;
    }
    final all = _allOrganized;
    if (all != null) {
      for (var i = 0; i < all.length; i++) {
        final item = all[i];
        if (item is GenericPlaylist && item.id == playlistId) {
          final currentCount =
              _playlistTrackIndex[playlistId]?.tracks.length ?? 0;
          final newTotal = max(0, (item.total ?? currentCount) + delta);
          all[i] = item.copyWith(total: newTotal);
          changed = true;
        }
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  void _updatePlaylistInState(
    GenericPlaylist updated, {
    bool preservePinned = false,
  }) {
    var target = updated;
    if (preservePinned) {
      final rExisting = _remotePlaylists.indexWhere((p) => p.id == updated.id);
      var wasPinned = rExisting != -1 && _remotePlaylists[rExisting].isPinned;
      if (!wasPinned && _allOrganized != null) {
        for (final item in _allOrganized!) {
          if (item is GenericPlaylist && item.id == updated.id && item.isPinned) {
            wasPinned = true;
            break;
          }
        }
      }
      if (wasPinned && !target.isPinned) {
        target = target.copyWith(isPinned: true);
      }
    }
    final stripped = _indexAndStripSongs(target);
    bool changed = false;
    final rIdx = _remotePlaylists.indexWhere((p) => p.id == stripped.id);
    if (rIdx != -1) {
      _remotePlaylists[rIdx] = stripped;
      changed = true;
    }
    final all = _allOrganized;
    if (all != null) {
      for (var i = 0; i < all.length; i++) {
        final item = all[i];
        if (item is GenericPlaylist && item.id == stripped.id) {
          all[i] = stripped;
          changed = true;
        }
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  Future<void> _hydrateEditablePlaylistTracks() async {
    final manager = _metadataManager;
    final targetCartridgeId = selectedCartridgeId;
    if (manager == null ||
        targetCartridgeId.isEmpty ||
        !manager.isAuthenticatedFor(cartridgeId: targetCartridgeId)) {
      return;
    }
    final userDisplayName =
        manager.userDisplayNameFor(targetCartridgeId)?.trim().toLowerCase() ??
        '';
    final userId =
        manager.userIdFor(targetCartridgeId)?.trim().toLowerCase() ?? '';

    final editable = _remotePlaylists.where((p) {
      if (isLikedSongsPlaylistId(p.id)) return false;
      final clean = LightweightPlaylistTracks.cleanTrackId(p.id);
      if (_editablePlaylistIds.contains(clean) ||
          _editablePlaylistIds.contains(p.id)) {
        return true;
      }
      final authorId = p.author.id.trim().toLowerCase();
      if (userId.isNotEmpty && authorId.isNotEmpty) {
        return authorId == userId;
      }
      final authorName = p.author.displayName.trim().toLowerCase();
      return userDisplayName.isNotEmpty && authorName == userDisplayName;
    }).toList();

    for (final pl in editable) {
      final existingIndex = _playlistTrackIndex[pl.id];
      if (existingIndex != null && existingIndex.tracks.isNotEmpty) continue;
      if (pl.songs != null && pl.songs!.isNotEmpty) {
        _updatePlaylistInState(pl, preservePinned: true);
        continue;
      }
      try {
        final cached =
            await manager.getCachedFullPlaylist(pl.id, source: pl.source);
        if (cached != null &&
            cached.songs != null &&
            cached.songs!.isNotEmpty) {
          _updatePlaylistInState(cached, preservePinned: true);
          MetadataCacheStore.instance.evictL1Entity(
            cartridge: pl.source,
            type: 'full_playlist',
            id: pl.id,
          );
          continue;
        }

        final fetched = await manager.getPlaylistInfo(
          pl.id,
          source: pl.source,
          limit: 100,
          policy: MetadataFetchPolicy.refreshIfExpired,
        );
        if (fetched.songs != null && fetched.songs!.isNotEmpty) {
          _updatePlaylistInState(fetched, preservePinned: true);
          MetadataCacheStore.instance.evictL1Entity(
            cartridge: pl.source,
            type: 'playlist',
            id: pl.id,
          );
        }
      } catch (e) {
        logger.d(
          '[LibraryState] Background hydration skipped for ${pl.title}: $e',
        );
      }
    }

    pruneUnusedPlaylists();
  }

  /// Prunes unreferenced playlist track index entries and inactive download notifiers.
  void pruneUnusedPlaylists({Set<String> activeIds = const {}}) {
    final libraryPlaylistIds = _remotePlaylists.map((p) => p.id).toSet();
    _playlistTrackIndex.removeWhere(
      (id, _) => !libraryPlaylistIds.contains(id) && !activeIds.contains(id),
    );
    AudioCacheManager.instance.pruneInactiveDownloadNotifiers();
  }

  void _setPlaylistPinnedLocally(String playlistId, bool targetPinned) {
    final plIndex = _remotePlaylists.indexWhere((p) => p.id == playlistId);
    if (plIndex >= 0) {
      _remotePlaylists[plIndex] =
          _remotePlaylists[plIndex].copyWith(isPinned: targetPinned);
    }
    final localIndex = _localPlaylists.indexWhere((p) => p.id == playlistId);
    if (localIndex >= 0) {
      _localPlaylists[localIndex] =
          _localPlaylists[localIndex].copyWith(isPinned: targetPinned);
    }

    if (_allOrganized != null) {
      for (var i = 0; i < _allOrganized!.length; i++) {
        final item = _allOrganized![i];
        if (item is GenericPlaylist && item.id == playlistId) {
          _allOrganized![i] = item.copyWith(isPinned: targetPinned);
        } else if (item is Map<String, dynamic> &&
            (item['id'] == playlistId ||
                item['uri']?.toString().contains(playlistId) == true)) {
          final updated = Map<String, dynamic>.from(item);
          updated['is_pinned'] = targetPinned;
          _allOrganized![i] = updated;
        }
      }
    }
  }

  /// Toggle or set playlist pinned state. Optimistically updates locally and
  /// calls cartridge API, reverting on failure.
  Future<bool> togglePlaylistPin(
    GenericPlaylist playlist, {
    bool? pinned,
  }) async {
    final manager = _metadataManager;
    final previousPinned = playlist.isPinned;
    final targetPinned = pinned ?? !previousPinned;
    if (targetPinned == previousPinned) return true;

    _setPlaylistPinnedLocally(playlist.id, targetPinned);
    notifyListeners();

    if (manager != null &&
        manager.canWriteTo(
          source: playlist.source,
          requiredCapability: MetadataCapability.libraryWrite,
        )) {
      try {
        final uri = manager.buildLibraryItemUri(
          type: 'playlist',
          id: playlist.id,
          source: playlist.source,
        );
        if (targetPinned) {
          await manager.pinLibraryItem(uri: uri, source: playlist.source);
        } else {
          await manager.unpinLibraryItem(uri: uri, source: playlist.source);
        }
        await manager.evictLibraryCache(source: playlist.source);
      } catch (_) {
        _setPlaylistPinnedLocally(playlist.id, previousPinned);
        notifyListeners();
        return false;
      }
    }

    return true;
  }

  void _setAlbumPinnedLocally(String albumId, bool targetPinned) {
    final albumIndex = _albums.indexWhere((a) => a.id == albumId);
    if (albumIndex >= 0) {
      _albums[albumIndex] =
          _albums[albumIndex].copyWith(isPinned: targetPinned);
    }
    if (_allOrganized != null) {
      for (var i = 0; i < _allOrganized!.length; i++) {
        final item = _allOrganized![i];
        if (item is GenericAlbum && item.id == albumId) {
          _allOrganized![i] = item.copyWith(isPinned: targetPinned);
        } else if (item is GenericSimpleAlbum && item.id == albumId) {
          _allOrganized![i] = item.copyWith(isPinned: targetPinned);
        } else if (item is Map<String, dynamic> &&
            (item['id'] == albumId ||
                item['uri']?.toString().contains(albumId) == true)) {
          final updated = Map<String, dynamic>.from(item);
          updated['is_pinned'] = targetPinned;
          _allOrganized![i] = updated;
        }
      }
    }
  }

  /// Toggle or set album pinned state. Optimistically updates locally and
  /// calls cartridge API, reverting on failure.
  Future<bool> toggleAlbumPin(
    GenericAlbum album, {
    bool? pinned,
  }) async {
    final manager = _metadataManager;
    final previousPinned = album.isPinned;
    final targetPinned = pinned ?? !previousPinned;
    if (targetPinned == previousPinned) return true;

    _setAlbumPinnedLocally(album.id, targetPinned);
    notifyListeners();

    if (manager != null &&
        manager.canWriteTo(
          source: album.source,
          requiredCapability: MetadataCapability.libraryWrite,
        )) {
      try {
        final uri = manager.buildLibraryItemUri(
          type: 'album',
          id: album.id,
          source: album.source,
        );
        if (targetPinned) {
          await manager.pinLibraryItem(uri: uri, source: album.source);
        } else {
          await manager.unpinLibraryItem(uri: uri, source: album.source);
        }
        await manager.evictLibraryCache(source: album.source);
      } catch (_) {
        _setAlbumPinnedLocally(album.id, previousPinned);
        notifyListeners();
        return false;
      }
    }

    return true;
  }

  void _setArtistPinnedLocally(String artistId, bool targetPinned) {
    final artistIndex = _artists.indexWhere((a) => a.id == artistId);
    if (artistIndex >= 0) {
      _artists[artistIndex] =
          _artists[artistIndex].copyWith(isPinned: targetPinned);
    }
    if (_allOrganized != null) {
      for (var i = 0; i < _allOrganized!.length; i++) {
        final item = _allOrganized![i];
        if (item is GenericSimpleArtist && item.id == artistId) {
          _allOrganized![i] = item.copyWith(isPinned: targetPinned);
        } else if (item is GenericArtist && item.id == artistId) {
          _allOrganized![i] = item.copyWith(isPinned: targetPinned);
        } else if (item is Map<String, dynamic> &&
            (item['id'] == artistId ||
                item['uri']?.toString().contains(artistId) == true)) {
          final updated = Map<String, dynamic>.from(item);
          updated['is_pinned'] = targetPinned;
          _allOrganized![i] = updated;
        }
      }
    }
  }

  /// Toggle or set artist pinned state. Optimistically updates locally and
  /// calls cartridge API, reverting on failure.
  Future<bool> toggleArtistPin(
    GenericSimpleArtist artist, {
    bool? pinned,
  }) async {
    final manager = _metadataManager;
    final previousPinned = artist.isPinned;
    final targetPinned = pinned ?? !previousPinned;
    if (targetPinned == previousPinned) return true;

    _setArtistPinnedLocally(artist.id, targetPinned);
    notifyListeners();

    if (manager != null &&
        manager.canWriteTo(
          source: artist.source,
          requiredCapability: MetadataCapability.libraryWrite,
        )) {
      try {
        final uri = manager.buildLibraryItemUri(
          type: 'artist',
          id: artist.id,
          source: artist.source,
        );
        if (targetPinned) {
          await manager.pinLibraryItem(uri: uri, source: artist.source);
        } else {
          await manager.unpinLibraryItem(uri: uri, source: artist.source);
        }
        await manager.evictLibraryCache(source: artist.source);
      } catch (_) {
        _setArtistPinnedLocally(artist.id, previousPinned);
        notifyListeners();
        return false;
      }
    }

    return true;
  }

  void clear() {
    _remotePlaylists = [];
    _localPlaylists = [];
    _albums = [];
    _artists = [];
    _shows = [];
    _allOrganized = null;
    _editablePlaylistIds.clear();
    _playlistTrackIndex.clear();
    _cachedMergedPlaylists = null;
    _cachedFollowedArtistIds = null;
    _cachedSavedAlbumIds = null;
    _cachedSavedShowIds = null;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    _cachedMergedPlaylists = null;
    _cachedFollowedArtistIds = null;
    _cachedSavedAlbumIds = null;
    _cachedSavedShowIds = null;
    super.notifyListeners();
  }

  @override
  void dispose() {
    if (_authListener != null) {
      _metadataManager?.removeListener(_authListener!);
      _authListener = null;
    }
    super.dispose();
  }

  List<GenericPlaylist> _mergePlaylists() {
    if (_localPlaylists.isEmpty) {
      if (_hiddenRemotePlaylistIds.isEmpty) return _remotePlaylists;
      return _remotePlaylists
          .where((p) => !_hiddenRemotePlaylistIds.contains(p.id))
          .toList();
    }
    final localById = {
      for (final playlist in _localPlaylists) playlist.id: playlist,
    };
    final merged = <GenericPlaylist>[];
    final seen = <String>{};

    for (final playlist in _remotePlaylists) {
      if (_hiddenRemotePlaylistIds.contains(playlist.id)) {
        continue;
      }
      final local = localById[playlist.id];
      merged.add(local ?? playlist);
      seen.add(playlist.id);
    }

    for (final playlist in _localPlaylists) {
      if (!seen.contains(playlist.id)) {
        merged.add(playlist);
      }
    }

    return merged;
  }
}
