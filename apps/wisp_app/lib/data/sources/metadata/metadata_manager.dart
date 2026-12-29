// Copyright © 2026 wizeshi

library;

import 'package:flutter/widgets.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/sources/metadata/js_metadata_source.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/core/utils/liked_songs.dart';

/// Central manager orchestrating catalog, search, and detail metadata operations
/// across multiple built-in and dynamic metadata cartridges.
class MetadataManager extends ChangeNotifier {
  final Map<String, MetadataCartridge> _cartridges = {};
  List<MetadataCartridge>? _cachedAllCartridges;
  List<MetadataCartridge>? _cachedAvailableCartridges;
  PreferencesProvider? _preferences;
  String _lastMetadataPrefsSignature = '';

  MetadataManager({
    List<MetadataCartridge>? initialCartridges,
    MetadataCartridge? youtubeCartridge,
    PreferencesProvider? preferences,
  }) {
    if (initialCartridges != null) {
      for (final cartridge in initialCartridges) {
        registerCartridge(cartridge);
      }
    }
    if (youtubeCartridge != null) {
      registerCartridge(youtubeCartridge);
    }
    if (preferences != null) {
      bindPreferences(preferences);
    }

    _syncFromSourceManager();
    MetadataSourceManager.instance.addListener(_onSourceManagerChanged);
  }

  String _computeMetadataPrefsSignature(PreferencesProvider? prefs) {
    if (prefs == null) return '';
    final disabled = prefs.disabledCartridgeIds.join(',');
    final order = prefs.getCartridgeOrder('metadata').join(',');
    return '$disabled|$order';
  }

  void bindPreferences(PreferencesProvider preferences) {
    if (_preferences == preferences) return;
    _preferences?.removeListener(_onPreferencesChanged);
    _preferences = preferences;
    _lastMetadataPrefsSignature = _computeMetadataPrefsSignature(preferences);
    _preferences?.addListener(_onPreferencesChanged);
    _cachedAvailableCartridges = null;
    notifyListeners();
  }

  void _onPreferencesChanged() {
    final nextSig = _computeMetadataPrefsSignature(_preferences);
    if (nextSig == _lastMetadataPrefsSignature) return;
    _lastMetadataPrefsSignature = nextSig;
    _cachedAvailableCartridges = null;
    notifyListeners();
  }

  void _onSourceManagerChanged() {
    _syncFromSourceManager();
    notifyListeners();
  }

  void _syncFromSourceManager() {
    final activeSources = MetadataSourceManager.instance.sources;
    for (final entry in activeSources.entries) {
      final key = entry.key.toLowerCase();
      if (!_cartridges.containsKey(key) || _cartridges[key] is JsMetadataSource) {
        _cartridges[key] = entry.value;
      }
    }
    _cartridges.removeWhere((key, cartridge) {
      if (cartridge is JsMetadataSource && !activeSources.containsKey(key)) {
        logger.i('[MetadataManager] Pruned uninstalled cartridge: $key');
        return true;
      }
      return false;
    });
    _cachedAllCartridges = null;
    _cachedAvailableCartridges = null;
  }

  /// Register or update a metadata cartridge.
  void registerCartridge(MetadataCartridge cartridge, {bool override = true}) {
    final key = cartridge.cartridgeId.toLowerCase();
    if (!override && _cartridges.containsKey(key)) {
      return;
    }
    _cartridges[key] = cartridge;
    _cachedAllCartridges = null;
    _cachedAvailableCartridges = null;
    logger.i('[MetadataManager] Registered cartridge: $key (${cartridge.displayName})');
    notifyListeners();
  }

  /// Unregister a metadata cartridge by ID.
  void unregisterCartridge(String cartridgeId) {
    final key = cartridgeId.toLowerCase();
    if (_cartridges.remove(key) != null) {
      _cachedAllCartridges = null;
      _cachedAvailableCartridges = null;
      logger.i('[MetadataManager] Unregistered cartridge: $key');
      notifyListeners();
    }
  }

  /// All registered cartridges regardless of preferences.
  List<MetadataCartridge> get allCartridges =>
      _cachedAllCartridges ??= List.unmodifiable(_cartridges.values);

  /// Cartridges currently enabled according to user preferences,
  /// ordered by custom user priority (or default priority).
  List<MetadataCartridge> get availableCartridges {
    final cached = _cachedAvailableCartridges;
    if (cached != null) return cached;

    final prefs = _preferences;
    final enabled = _cartridges.values.where((p) {
      if (prefs == null) return true;
      return prefs.isCartridgeEnabled(p.cartridgeId, type: 'metadata');
    }).toList();

    final customOrder = prefs?.getCartridgeOrder('metadata') ?? const [];
    enabled.sort((a, b) {
      final aId = a.cartridgeId.toLowerCase();
      final bId = b.cartridgeId.toLowerCase();
      final aIdx = customOrder.indexOf(aId);
      final bIdx = customOrder.indexOf(bId);
      if (aIdx != -1 && bIdx != -1) {
        return aIdx.compareTo(bIdx);
      }
      if (aIdx != -1) return -1;
      if (bIdx != -1) return 1;

      final aPrio = a is JsMetadataSource ? 100 : 50;
      final bPrio = b is JsMetadataSource ? 100 : 50;
      return bPrio.compareTo(aPrio);
    });

    return _cachedAvailableCartridges = List.unmodifiable(enabled);
  }

  /// Whether any metadata cartridge is currently enabled.
  bool get hasEnabledCartridges => availableCartridges.isNotEmpty;

  /// Checks if a cartridge is enabled.
  bool isCartridgeEnabled(String cartridgeId) {
    return availableCartridges.any(
      (p) => p.cartridgeId.toLowerCase() == cartridgeId.toLowerCase(),
    );
  }

  /// Resolve cartridge by ID, name, or display name (case-insensitive).
  MetadataCartridge? getCartridge(String idOrName) {
    final key = idOrName.trim().toLowerCase();
    final normalizedKey = key == 'spotifyinternal' ? 'spotify' : key;
    if (_cartridges.containsKey(normalizedKey)) {
      return _cartridges[normalizedKey];
    }
    for (final p in _cartridges.values) {
      if (p.cartridgeId.toLowerCase() == normalizedKey ||
          p.name.toLowerCase() == normalizedKey ||
          p.displayName.toLowerCase() == normalizedKey) {
        return p;
      }
    }
    return null;
  }

  /// Resolve cartridge for a specific source string.
  MetadataCartridge? getCartridgeForSource(String source) {
    return getCartridge(source);
  }

  /// Active default catalog cartridge (top of priority order).
  MetadataCartridge? get activeCatalogCartridge {
    final available = availableCartridges;
    return available.isNotEmpty ? available.first : null;
  }

  /// Active default catalog cartridge ID, or empty string when none available.
  String get activeCartridgeId => activeCatalogCartridge?.cartridgeId ?? '';

  /// Resolves [source] when non-empty, otherwise falls back to [activeCartridgeId].
  String resolveSource([String? source]) {
    if (source != null && source.trim().isNotEmpty) return source;
    return activeCartridgeId;
  }

  /// Builds a namespaced library item URI (`<source>:<type>:<id>`) unless [id]
  /// already contains a URI prefix.
  String buildLibraryItemUri({
    required String type,
    required String id,
    String? source,
  }) {
    if (id.contains(':')) return id;
    final effectiveSource = resolveSource(source);
    return effectiveSource.isNotEmpty ? '$effectiveSource:$type:$id' : id;
  }

  /// Whether the specified or active catalog cartridge supports a capability.
  bool hasCapability(
    MetadataCapability capability, {
    String? cartridgeId,
    String? source,
  }) {
    MetadataCartridge? cartridge;
    if (cartridgeId != null || source != null) {
      if (cartridgeId != null) {
        cartridge = getCartridge(cartridgeId);
      }
      if (cartridge == null && source != null) {
        cartridge = getCartridgeForSource(source);
      }
    } else {
      cartridge = activeCatalogCartridge;
    }
    return cartridge?.supports(capability) ?? false;
  }

  /// All enabled cartridges that support a specific capability.
  List<MetadataCartridge> getCartridgesWithCapability(MetadataCapability capability) {
    return availableCartridges.where((p) => p.supports(capability)).toList();
  }

  /// Authentication & state proxies for the active cartridge
  bool get isAuthenticated => activeCatalogCartridge?.isAuthenticated ?? false;
  bool get isLoading => activeCatalogCartridge?.isLoading ?? false;
  String? get userDisplayName => activeCatalogCartridge?.userDisplayName;
  String? get userId => activeCatalogCartridge?.userId;
  int? get likedTracksTotalCount => activeCatalogCartridge?.likedTracksTotalCount;
  bool get hasLoadedLikedTracks => activeCatalogCartridge?.hasLoadedLikedTracks ?? false;

  /// Non-throwing synchronous check for whether liked tracks are already loaded
  /// for the target cartridge/source.
  bool hasLoadedLikedTracksFor({String? cartridgeId, String? source}) {
    MetadataCartridge? cartridge;
    if (cartridgeId != null && cartridgeId.trim().isNotEmpty) {
      cartridge = getCartridge(cartridgeId);
    }
    if (cartridge == null && source != null && source.trim().isNotEmpty) {
      cartridge = getCartridgeForSource(source);
    }
    cartridge ??=
        activeCatalogCartridge ??
        (availableCartridges.isNotEmpty ? availableCartridges.first : null) ??
        (_cartridges.isNotEmpty ? _cartridges.values.first : null);
    return cartridge?.hasLoadedLikedTracks ?? true;
  }

  void setLikedTracksFromItems(List<PlaylistItem> items) {
    activeCatalogCartridge?.setLikedTracksFromItems(items);
  }

  Future<void> ensureLikedTracksLoaded({String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await cartridge.ensureLikedTracksLoaded();
  }

  Future<void> checkAuthState() async {
    await activeCatalogCartridge?.fetchUserProfile();
  }

  Future<void> login(BuildContext context) async {
    await activeCatalogCartridge?.login(context);
    notifyListeners();
  }

  Future<void> logout() async {
    await activeCatalogCartridge?.logout();
    notifyListeners();
  }

  /// Internal helper to resolve the targeted or default cartridge.
  MetadataCartridge _resolveCartridge({String? cartridgeId, String? source}) {
    if (cartridgeId != null && cartridgeId.trim().isNotEmpty) {
      final p = getCartridge(cartridgeId);
      if (p != null) return p;
    }
    if (source != null && source.trim().isNotEmpty) {
      final p = getCartridgeForSource(source);
      if (p != null) return p;
    }
    final active = activeCatalogCartridge;
    if (active != null) return active;
    if (availableCartridges.isNotEmpty) return availableCartridges.first;
    if (_cartridges.isNotEmpty) return _cartridges.values.first;
    throw StateError('No metadata cartridge registered or available.');
  }

  // ---------------------------------------------------------------------------
  // Search & Catalog Operations
  // ---------------------------------------------------------------------------

  /// Search across a specified cartridge or the active default cartridge.
  Future<SearchResults> search(
    String query, {
    String? cartridgeId,
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId);
    return cartridge.search(query, limit: limit, offset: offset, policy: policy);
  }

  /// Search across all available cartridges concurrently and aggregate by cartridge ID.
  Future<Map<String, SearchResults>> searchAll(
    String query, {
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridges = availableCartridges;
    final futures = cartridges.map((p) async {
      try {
        final res = await p.search(query, limit: limit, offset: offset, policy: policy);
        return MapEntry(p.cartridgeId, res);
      } catch (e) {
        logger.w('[MetadataManager] Search failed for ${p.cartridgeId}: $e');
        return MapEntry(
          p.cartridgeId,
          SearchResults(
            tracks: const [],
            artists: const [],
            albums: const [],
            playlists: const [],
          ),
        );
      }
    });

    final entries = await Future.wait(futures);
    return Map.fromEntries(entries);
  }

  /// Get track info by ID from the specified or resolved cartridge.
  Future<GenericSong> getTrackInfo(
    String trackId, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getTrackInfo(trackId, policy: policy);
  }

  /// Get cached track info if present.
  Future<GenericSong?> getCachedTrackInfo(
    String trackId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getCachedTrackInfo(trackId);
  }

  /// Batch get track info for a list of track IDs from a single cartridge.
  Future<List<GenericSong>> getTracks(
    List<String> trackIds, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getTracks(trackIds, policy: policy);
  }

  /// Batch get track info for a heterogeneous list of playlist items from multiple cartridges.
  /// Automatically groups by item source, queries respective cartridges concurrently,
  /// and reconstructs the list preserving original order.
  Future<List<GenericSong>> getTracksForItems(
    List<PlaylistItem> items, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (items.isEmpty) return const [];

    final defaultSource = activeCatalogCartridge?.cartridgeId ?? '';
    final groupedIndices = <String, List<int>>{};
    for (var i = 0; i < items.length; i++) {
      final src = items[i].source.isNotEmpty ? items[i].source : defaultSource;
      groupedIndices.putIfAbsent(src, () => []).add(i);
    }

    final resultMap = <int, GenericSong>{};

    await Future.wait(
      groupedIndices.entries.map((entry) async {
        final src = entry.key;
        final indices = entry.value;
        final trackIds = indices.map((idx) => items[idx].id).toList();

        try {
          final cartridge = _resolveCartridge(source: src);
          final tracks = await cartridge.getTracks(trackIds, policy: policy);
          final trackMap = {for (final t in tracks) t.id: t};
          for (final idx in indices) {
            final id = items[idx].id;
            final cleanId = id.contains(':') ? id.split(':').last : id;
            final found = trackMap[id] ?? trackMap[cleanId];
            if (found != null) {
              resultMap[idx] = found;
            }
          }
        } catch (e) {
          logger.w('[MetadataManager] Batch getTracksForItems failed for source "$src": $e');
        }
      }),
    );

    final ordered = <GenericSong>[];
    for (var i = 0; i < items.length; i++) {
      final song = resultMap[i];
      if (song != null) {
        ordered.add(song);
      }
    }
    return ordered;
  }

  /// Get album info by ID.
  Future<GenericAlbum> getAlbumInfo(
    String albumId, {
    String? cartridgeId,
    String? source,
    int offset = 0,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getAlbumInfo(albumId, offset: offset, limit: limit, policy: policy);
  }

  /// Get playlist info by ID.
  Future<GenericPlaylist> getPlaylistInfo(
    String playlistId, {
    String? cartridgeId,
    String? source,
    int offset = 0,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (isLikedSongsPlaylistId(playlistId)) {
      final effectiveSource = (source != null && source.isNotEmpty)
          ? source
          : (cartridgeId ?? activeCatalogCartridge?.cartridgeId ?? '');
      final cached = await getCachedLikedSongs(cartridgeId: cartridgeId, source: source);
      if (cached != null && cached.isNotEmpty && offset == 0 && policy != MetadataFetchPolicy.refreshAlways) {
        return GenericPlaylist(
          id: playlistId,
          source: effectiveSource,
          title: 'Liked Songs',
          thumbnailUrl: '',
          author: GenericSimpleUser(
            id: 'liked_songs_user',
            source: effectiveSource,
            displayName: userDisplayName ?? 'You',
          ),
          songs: cached.take(limit).toList(),
          durationSecs: 0,
          total: likedTracksTotalCount ?? cached.length,
          hasMore: cached.length > limit,
        );
      }
      final savedSongs = await getUserSavedTracks(
        limit: limit,
        offset: offset,
        cartridgeId: cartridgeId,
        source: source,
        policy: policy,
      );
      return GenericPlaylist(
        id: playlistId,
        source: effectiveSource,
        title: 'Liked Songs',
        thumbnailUrl: '',
        author: GenericSimpleUser(
          id: 'liked_songs_user',
          source: effectiveSource,
          displayName: userDisplayName ?? 'You',
        ),
        songs: savedSongs,
        durationSecs: 0,
        total: likedTracksTotalCount,
        hasMore: (likedTracksTotalCount != null && (offset + limit) < likedTracksTotalCount!),
      );
    }
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getPlaylistInfo(playlistId, offset: offset, limit: limit, policy: policy);
  }

  /// Get cached full playlist (all tracks) if present in store.
  Future<GenericPlaylist?> getCachedFullPlaylist(
    String playlistId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    final entry = await MetadataCacheStore.instance.readEntry(
      cartridge: cartridge.cartridgeId,
      type: 'full_playlist',
      id: playlistId,
    );
    if (entry != null) {
      try {
        return GenericPlaylist.fromJson(entry.payload);
      } catch (e) {
        logger.w('[MetadataManager] Failed to decode cached full playlist: $e');
      }
    }
    return cartridge.getCachedPlaylistInfo(playlistId);
  }

  /// Write full playlist to cache store.
  Future<void> cacheFullPlaylist(
    GenericPlaylist playlist, {
    String? cartridgeId,
  }) async {
    final pid = cartridgeId ?? playlist.source;
    await MetadataCacheStore.instance.writeEntry(
      cartridge: pid,
      type: 'full_playlist',
      id: playlist.id,
      payload: playlist.toJson(),
      ttl: const Duration(days: 7),
    );
  }

  /// Fetch full playlist across all track pages and cache the assembled result.
  Future<GenericPlaylist> fetchFullPlaylistWithTracks(
    String playlistId, {
    String? cartridgeId,
    String? source,
  }) async {
    if (isLikedSongsPlaylistId(playlistId)) {
      final effectiveSource = (source != null && source.isNotEmpty)
          ? source
          : (cartridgeId ?? activeCatalogCartridge?.cartridgeId ?? '');
      final savedSongs = await fetchLikedSongs(cartridgeId: cartridgeId, source: source);
      return GenericPlaylist(
        id: playlistId,
        source: effectiveSource,
        title: 'Liked Songs',
        thumbnailUrl: '',
        author: GenericSimpleUser(
          id: 'liked_songs_user',
          source: effectiveSource,
          displayName: userDisplayName ?? 'You',
        ),
        songs: savedSongs,
        durationSecs: savedSongs.fold(0, (acc, s) => acc + s.durationSecs),
        total: savedSongs.length,
        hasMore: false,
      );
    }

    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    const fetchLimit = 50;
    final playlist = await cartridge.getPlaylistInfo(
      playlistId,
      offset: 0,
      limit: fetchLimit,
      policy: MetadataFetchPolicy.refreshAlways,
    );
    final items = <PlaylistItem>[...?(playlist.songs)];

    final total = playlist.total ?? items.length;
    if (items.length < total && items.isNotEmpty) {
      final offsets = <int>[];
      for (var off = items.length; off < total; off += fetchLimit) {
        offsets.add(off);
      }
      const batchConcurrency = 3;
      var stopFetching = false;
      for (var i = 0; i < offsets.length && !stopFetching; i += batchConcurrency) {
        final end = (i + batchConcurrency) < offsets.length
            ? (i + batchConcurrency)
            : offsets.length;
        final batch = offsets.sublist(i, end);
        final pages = await Future.wait(
          batch.map(
            (off) => cartridge.getPlaylistInfo(
              playlistId,
              offset: off,
              limit: fetchLimit,
              policy: MetadataFetchPolicy.refreshAlways,
            ),
          ),
        );
        for (final morePlaylist in pages) {
          final more = morePlaylist.songs ?? const <PlaylistItem>[];
          if (more.isEmpty) {
            stopFetching = true;
            break;
          }
          items.addAll(more);
          if (more.length < fetchLimit || morePlaylist.hasMore == false) {
            stopFetching = true;
            break;
          }
        }
      }
    }

    final full = GenericPlaylist(
      id: playlist.id,
      source: playlist.source,
      title: playlist.title,
      description: playlist.description,
      thumbnailUrl: playlist.thumbnailUrl,
      author: playlist.author,
      songs: items,
      durationSecs: playlist.durationSecs,
      total: playlist.total ?? items.length,
      hasMore: false,
    );

    await cacheFullPlaylist(full, cartridgeId: cartridge.cartridgeId);
    return full;
  }

  /// Get cached full album (all tracks) if present in store.
  Future<GenericAlbum?> getCachedFullAlbum(
    String albumId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    final entry = await MetadataCacheStore.instance.readEntry(
      cartridge: cartridge.cartridgeId,
      type: 'full_album',
      id: albumId,
    );
    if (entry != null) {
      try {
        return GenericAlbum.fromJson(entry.payload);
      } catch (e) {
        logger.w('[MetadataManager] Failed to decode cached full album: $e');
      }
    }
    return cartridge.getCachedAlbumInfo(albumId);
  }

  /// Write full album to cache store.
  Future<void> cacheFullAlbum(
    GenericAlbum album, {
    String? cartridgeId,
  }) async {
    final pid = cartridgeId ?? album.source;
    await MetadataCacheStore.instance.writeEntry(
      cartridge: pid,
      type: 'full_album',
      id: album.id,
      payload: album.toJson(),
      ttl: const Duration(days: 7),
    );
  }

  /// Fetch full album across all track pages and cache the assembled result.
  Future<GenericAlbum> fetchFullAlbumWithTracks(
    String albumId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    final album = await cartridge.getAlbumInfo(
      albumId,
      offset: 0,
      limit: 50,
      policy: MetadataFetchPolicy.refreshAlways,
    );
    final items = <GenericSong>[...?(album.songs)];

    final albumTotal = album.total ?? items.length;
    if (album.hasMore == true && items.length < albumTotal && items.isNotEmpty) {
      final offsets = <int>[];
      for (var off = items.length; off < albumTotal; off += 50) {
        offsets.add(off);
      }
      const batchConcurrency = 3;
      var stopFetching = false;
      for (var i = 0; i < offsets.length && !stopFetching; i += batchConcurrency) {
        final end = (i + batchConcurrency) < offsets.length
            ? (i + batchConcurrency)
            : offsets.length;
        final batch = offsets.sublist(i, end);
        final pages = await Future.wait(
          batch.map(
            (off) => cartridge.getAlbumInfo(
              albumId,
              offset: off,
              limit: 50,
              policy: MetadataFetchPolicy.refreshIfExpired,
            ),
          ),
        );
        for (final moreAlbum in pages) {
          final more = moreAlbum.songs ?? const <GenericSong>[];
          if (more.isEmpty) {
            stopFetching = true;
            break;
          }
          items.addAll(more);
          if (more.length < 50) {
            stopFetching = true;
            break;
          }
        }
      }
    }

    final full = album.copyWith(
      songs: items,
      total: album.total ?? items.length,
      hasMore: false,
    );

    await cacheFullAlbum(full, cartridgeId: cartridge.cartridgeId);
    return full;
  }

  /// Get cached liked songs if present in store.
  Future<List<PlaylistItem>?> getCachedLikedSongs({
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    final entry = await MetadataCacheStore.instance.readEntry(
      cartridge: cartridge.cartridgeId,
      type: 'saved_tracks_all',
      id: 'all',
    );
    if (entry != null) {
      final items = entry.payload['items'] as List?;
      if (items != null) {
        final parsed = items
            .whereType<Map<String, dynamic>>()
            .map(PlaylistItem.fromJson)
            .toList();
        if (parsed.isNotEmpty && parsed.any((s) => s.id.isEmpty)) {
          return null;
        }
        return parsed;
      }
    }
    return cartridge.getCachedSavedTracksAll();
  }

  /// Write liked songs to cache store.
  Future<void> cacheLikedSongs(
    List<PlaylistItem> songs, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await MetadataCacheStore.instance.writeEntry(
      cartridge: cartridge.cartridgeId,
      type: 'saved_tracks_all',
      id: 'all',
      payload: {'items': songs.map((s) => s.toJson()).toList()},
      ttl: const Duration(days: 7),
    );
  }

  /// Fetch all user saved tracks and update local liked songs cache.
  Future<List<PlaylistItem>> fetchLikedSongs({
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    const limit = 50;
    final items = <PlaylistItem>[];

    final freshFirst = await cartridge.getUserSavedTracks(
      limit: limit,
      offset: 0,
      policy: MetadataFetchPolicy.refreshAlways,
    );
    items.addAll(freshFirst);

    final totalLiked = cartridge.likedTracksTotalCount;
    if (freshFirst.length >= limit) {
      if (totalLiked != null && totalLiked > items.length) {
        final offsets = <int>[];
        for (var off = items.length; off < totalLiked; off += limit) {
          offsets.add(off);
        }
        const batchConcurrency = 3;
        var stopFetching = false;
        for (var i = 0; i < offsets.length && !stopFetching; i += batchConcurrency) {
          final end = (i + batchConcurrency) < offsets.length
              ? (i + batchConcurrency)
              : offsets.length;
          final batch = offsets.sublist(i, end);
          final pages = await Future.wait(
            batch.map(
              (off) => cartridge.getUserSavedTracks(
                limit: limit,
                offset: off,
                policy: MetadataFetchPolicy.refreshIfExpired,
              ),
            ),
          );
          for (final page in pages) {
            if (page.isEmpty) {
              stopFetching = true;
              break;
            }
            items.addAll(page);
            if (page.length < limit) {
              stopFetching = true;
              break;
            }
          }
        }
      } else {
        var offset = items.length;
        while (true) {
          final page = await cartridge.getUserSavedTracks(
            limit: limit,
            offset: offset,
            policy: MetadataFetchPolicy.refreshIfExpired,
          );
          if (page.isEmpty) break;
          items.addAll(page);
          offset = items.length;
          if (page.length < limit) break;
        }
      }
    }

    setLikedTracksFromItems(items);
    await cacheLikedSongs(items, cartridgeId: cartridge.cartridgeId);
    return items;
  }

  /// Get cached artist details if present.
  Future<GenericArtist?> getCachedArtist(
    String artistId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    final entry = await MetadataCacheStore.instance.readEntry(
      cartridge: cartridge.cartridgeId,
      type: 'artist',
      id: artistId,
    );
    if (entry != null) {
      try {
        return GenericArtist.fromJson(entry.payload);
      } catch (e) {
        logger.w('[MetadataManager] Failed to decode cached artist: $e');
      }
    }
    return cartridge.getCachedArtistInfo(artistId);
  }

  /// Returns a cached artist thumbnail URL if present in either the full
  /// Artist View cache (`type: 'artist'`) or the Now Playing artist cache
  /// (`type: 'npv_artist'`), without decoding the full discography payload.
  Future<String?> getCachedArtistThumbnail(
    String artistId, {
    String? cartridgeId,
    String? source,
  }) async {
    final trimmedId = artistId.trim();
    if (trimmedId.isEmpty) return null;

    MetadataCartridge cartridge;
    try {
      cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    } catch (_) {
      return null;
    }

    final cleanId = trimmedId.contains(':')
        ? trimmedId.split(':').last
        : trimmedId;
    final candidateIds = <String>[
      cleanId,
      if (cleanId != trimmedId) trimmedId,
    ];

    for (final type in const ['artist', 'npv_artist']) {
      for (final id in candidateIds) {
        final entry = await MetadataCacheStore.instance.readEntry(
          cartridge: cartridge.cartridgeId,
          type: type,
          id: id,
        );
        if (entry == null) continue;
        final rawThumb =
            entry.payload['thumbnail_url'] ?? entry.payload['thumbnailUrl'];
        final thumb = rawThumb?.toString().trim() ?? '';
        if (thumb.isNotEmpty) return thumb;
      }
    }

    try {
      final fallback = await cartridge.getCachedArtistInfo(trimmedId);
      final thumb = fallback?.thumbnailUrl.trim() ?? '';
      if (thumb.isNotEmpty) return thumb;
    } catch (_) {}

    return null;
  }

  /// Write artist to cache store.
  Future<void> cacheArtist(
    GenericArtist artist, {
    String? cartridgeId,
  }) async {
    final pid = cartridgeId ?? artist.source;
    await MetadataCacheStore.instance.writeEntry(
      cartridge: pid,
      type: 'artist',
      id: artist.id,
      payload: artist.toJson(),
      ttl: const Duration(days: 7),
    );
  }

  /// Fetch artist and cache result.
  Future<GenericArtist> fetchArtist(
    String artistId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    final artist = await cartridge.getArtistInfo(
      artistId,
      policy: MetadataFetchPolicy.refreshAlways,
    );
    await cacheArtist(artist, cartridgeId: cartridge.cartridgeId);
    return artist;
  }

  /// Get cached user profile if present.
  Future<GenericUser?> getCachedUserProfile(
    String userId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    final entry = await MetadataCacheStore.instance.readEntry(
      cartridge: cartridge.cartridgeId,
      type: 'user_profile',
      id: userId,
    );
    if (entry != null) {
      try {
        return GenericUser.fromJson(entry.payload);
      } catch (e) {
        logger.w('[MetadataManager] Failed to decode cached user profile: $e');
      }
    }
    return null;
  }

  /// Write user profile to cache store.
  Future<void> cacheUserProfile(
    GenericUser user, {
    String? cartridgeId,
  }) async {
    final pid = cartridgeId ?? user.source;
    await MetadataCacheStore.instance.writeEntry(
      cartridge: pid,
      type: 'user_profile',
      id: user.id,
      payload: user.toJson(),
      ttl: const Duration(days: 7),
    );
  }

  /// Fetch full user profile and cache result.
  Future<GenericUser> fetchUserProfileDetails(
    String userId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    final user = await cartridge.getUserProfile(
      userId,
      policy: MetadataFetchPolicy.refreshAlways,
    );
    if (user != null) {
      await cacheUserProfile(user, cartridgeId: cartridge.cartridgeId);
      return user;
    }
    throw Exception('Failed to fetch user profile for $userId');
  }

  /// Get artist info by ID.
  Future<GenericArtist> getArtistInfo(
    String artistId, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getArtistInfo(artistId, policy: policy);
  }

  Future<GenericShowPage> getShowInfo(
    String showId, {
    int offset = 0,
    int limit = 20,
    String sort = 'newest',
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getShowInfo(
      showId,
      offset: offset,
      limit: limit,
      sort: sort,
      policy: policy,
    );
  }

  Future<List<GenericEpisode>> getShowEpisodes(
    String showId, {
    int offset = 0,
    int limit = 20,
    String sort = 'newest',
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getShowEpisodes(
      showId,
      offset: offset,
      limit: limit,
      sort: sort,
    );
  }

  Future<GenericEpisode> getEpisodeInfo(
    String episodeId, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getEpisodeInfo(episodeId, policy: policy);
  }

  Future<EpisodeTranscript?> getEpisodeTranscript(
    String transcriptUrl, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getEpisodeTranscript(transcriptUrl);
  }

  Future<void> saveShow(
    String showId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.saveShow(showId);
  }

  Future<void> unsaveShow(
    String showId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.unsaveShow(showId);
  }

  Future<void> saveEpisode(
    String episodeId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.saveEpisode(episodeId);
  }

  Future<void> unsaveEpisode(
    String episodeId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.unsaveEpisode(episodeId);
  }

  Future<Map<String, bool>> checkEntitiesSaved(
    List<String> uris, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.checkEntitiesSaved(uris);
  }

  final Map<String, Future<String?>> _canvasFutureCache = {};

  /// Get canvas background video URL for track (deduplicates concurrent in-flight lookups).
  Future<String?> getCanvasUrl(String trackId, {String? cartridgeId, String? source}) {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    final cacheKey = '${cartridge.cartridgeId}:$trackId';
    final existing = _canvasFutureCache[cacheKey];
    if (existing != null) {
      return existing;
    }
    final future = cartridge.getCanvasUrl(trackId);
    _canvasFutureCache[cacheKey] = future;
    future.whenComplete(() {
      if (identical(_canvasFutureCache[cacheKey], future)) {
        _canvasFutureCache.remove(cacheKey);
      }
    });
    return future;
  }

  /// Get shareable URL for an entity (track, album, artist, playlist)
  /// from the specified cartridge or active default cartridge.
  Future<String?> getShareUrl({
    String? source,
    String? cartridgeId,
    required String type,
    required String id,
  }) async {
    try {
      final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
      return await cartridge.getShareUrl(type: type, id: id);
    } catch (e) {
      logger.w('[MetadataManager] Failed getShareUrl for $source/$type/$id: $e');
      return null;
    }
  }

  /// Get similar tracks (track radio / autoplay).
  Future<List<PlaylistItem>?> getSimilarTracks(
    String trackId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getSimilarTracks(trackId);
  }

  /// Get user home feed sections.
  Future<GenericHome?> getUserHome({
    String? cartridgeId,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId);
    return cartridge.getUserHome(policy: policy);
  }

  /// Get recommended tracks for playlist.
  Future<List<PlaylistItem>> getRecommended(
    String playlistId,
    List<String> skippedTrackIDs, {
    int numResults = 20,
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getRecommended(playlistId, skippedTrackIDs, numResults: numResults);
  }

  /// Save / unsave album in user library.
  Future<void> saveAlbum(String albumId, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.saveAlbum(albumId);
  }

  Future<void> unsaveAlbum(String albumId, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.unsaveAlbum(albumId);
  }

  /// Follow / unfollow artist in user library.
  Future<void> followArtist(String artistId, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.followArtist(artistId);
  }

  Future<void> unfollowArtist(String artistId, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.unfollowArtist(artistId);
  }

  /// Like status and mutations.
  bool isTrackLiked(String trackId, {String? cartridgeId, String? source}) {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.isTrackLiked(trackId);
  }

  Future<void> toggleTrackLike(GenericSong track, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source ?? track.source);
    await cartridge.toggleTrackLike(track);
    notifyListeners();
  }

  Future<void> likeTrack(GenericSong track, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source ?? track.source);
    await cartridge.likeTrack(track);
    notifyListeners();
  }

  Future<void> unlikeTrack(GenericSong track, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source ?? track.source);
    await cartridge.unlikeTrack(track);
    notifyListeners();
  }

  /// User saved tracks (Liked Songs)
  Future<List<PlaylistItem>> getUserSavedTracks({
    int limit = 50,
    int offset = 0,
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getUserSavedTracks(limit: limit, offset: offset, policy: policy);
  }

  Future<List<PlaylistItem>> getUserSavedTracksAll({
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getUserSavedTracksAll(policy: policy);
  }

  Future<void> refreshSavedTracksAll({String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.refreshSavedTracksAll();
  }

  /// User Library & Playlists
  Future<List<GenericPlaylist>> getUserPlaylists({
    int limit = 20,
    int offset = 0,
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getUserPlaylists(limit: limit, offset: offset, policy: policy);
  }

  Future<GenericLibrary?> getUserLibrary({
    String? cartridgeId,
    String? source,
    LibrarySortMode sortMode = LibrarySortMode.recent,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    if (cartridge is JsMetadataSource) {
      return cartridge.getUserLibrary(sortMode: sortMode, policy: policy);
    }
    final playlists = await cartridge.getUserPlaylists(policy: policy);
    final albums = await cartridge.getUserAlbums(policy: policy);
    final artists = await cartridge.getUserFollowedArtists(policy: policy);
    return GenericLibrary(
      saved_albums: albums,
      saved_playlists: playlists,
      saved_artists: artists
          .map((a) => GenericArtist(
                id: a.id,
                name: a.name,
                source: a.source,
                thumbnailUrl: a.thumbnailUrl,
                followers: 0,
                topSongs: const [],
                albums: const [],
              ))
          .toList(),
    );
  }

  /// Evicts cached library entries across sort modes so subsequent reads
  /// reflect pin/folder mutations immediately.
  Future<void> evictLibraryCache({String? cartridgeId, String? source}) async {
    final cartridge = cartridgeId ?? source ?? activeCatalogCartridge?.cartridgeId;
    for (final sortId in const [
      'user_library_recent',
      'user_library_recentlyAdded',
      'user_library_alphabetical',
    ]) {
      await MetadataCacheStore.instance.evictEntity(
        cartridge: cartridge,
        type: 'library',
        id: sortId,
      );
    }
  }

  Future<List<GenericAlbum>> getUserAlbums({
    int limit = 20,
    int offset = 0,
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getUserAlbums(limit: limit, offset: offset, policy: policy);
  }

  Future<List<GenericSimpleArtist>> getUserFollowedArtists({
    int limit = 20,
    String? after,
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getUserFollowedArtists(limit: limit, after: after, policy: policy);
  }

  Future<void> fetchUserProfile({String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.fetchUserProfile();
  }

  Future<GenericUser?> getUserProfile(
    String userId, {
    int playlistLimit = 10,
    int artistLimit = 10,
    int episodeLimit = 10,
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getUserProfile(
      userId,
      playlistLimit: playlistLimit,
      artistLimit: artistLimit,
      episodeLimit: episodeLimit,
      policy: policy,
    );
  }

  Future<List<GenericSimpleUser>> getUserFollowers(
    String userId, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getUserFollowers(userId, policy: policy);
  }

  Future<List<GenericSimpleUser>> getUserFollowing(
    String userId, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getUserFollowing(userId, policy: policy);
  }

  bool supportsUserFollow({String? cartridgeId, String? source}) {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.supportsUserFollow;
  }

  Future<void> followUser(
    String userId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await cartridge.followUser(userId);
  }

  Future<void> unfollowUser(
    String userId, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await cartridge.unfollowUser(userId);
  }

  Future<String> createPlaylist({
    required String name,
    String? description,
    bool isPublic = false,
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.createPlaylist(name: name, description: description, isPublic: isPublic);
  }

  Future<void> _invalidatePlaylistCache(String playlistId, String cartridgeId) async {
    final cleanId = playlistId.contains(':') ? playlistId.split(':').last : playlistId;
    await MetadataCacheStore.instance.invalidateEntity(
      cartridge: cartridgeId,
      type: 'playlist',
      id: cleanId,
    );
    await MetadataCacheStore.instance.invalidateEntity(
      cartridge: cartridgeId,
      type: 'full_playlist',
      id: cleanId,
    );
    if (cleanId != playlistId) {
      await MetadataCacheStore.instance.invalidateEntity(
        cartridge: cartridgeId,
        type: 'playlist',
        id: playlistId,
      );
      await MetadataCacheStore.instance.invalidateEntity(
        cartridge: cartridgeId,
        type: 'full_playlist',
        id: playlistId,
      );
    }
  }

  Future<void> addTracksToPlaylist(
    String playlistId,
    List<String> trackIds, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await cartridge.addTracksToPlaylist(playlistId, trackIds);
    await _invalidatePlaylistCache(playlistId, cartridge.cartridgeId);
  }

  Future<void> addPlaylistToFolder({
    required String playlistId,
    required String folderId,
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.addPlaylistToFolder(playlistId: playlistId, folderId: folderId);
  }

  Future<void> removePlaylistFromFolder({
    required String playlistId,
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.removePlaylistFromFolder(playlistId: playlistId);
  }

  Future<void> pinLibraryItem({
    required String uri,
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.pinLibraryItem(uri);
  }

  Future<void> unpinLibraryItem({
    required String uri,
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.unpinLibraryItem(uri);
  }

  Future<List<String>> getTrackGenres(String trackId, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getTrackGenres(trackId);
  }

  Future<String?> getTrackIsrc(String trackId, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.getTrackIsrc(trackId);
  }

  /// Enabled metadata cartridges declaring [MetadataCapability.dj], in priority order.
  List<MetadataCartridge> get djCapableCartridges => availableCartridges
      .where((c) => c.supports(MetadataCapability.dj))
      .toList(growable: false);

  /// Resolves the DJ-capable cartridge for [preferredId], or the highest-priority enabled one.
  MetadataCartridge? getDJCartridge([String? preferredId]) {
    final capable = djCapableCartridges;
    if (capable.isEmpty) return null;
    final clean = preferredId?.trim().toLowerCase() ?? '';
    if (clean.isNotEmpty && clean != 'auto' && clean != 'builtin') {
      for (final c in capable) {
        if (c.cartridgeId.toLowerCase() == clean ||
            c.name.toLowerCase() == clean) {
          return c;
        }
      }
      return null;
    }
    return capable.first;
  }

  Future<DJCapabilities?> getDJCapabilities({String? source}) async {
    final cartridge = getDJCartridge(source);
    if (cartridge == null) return null;
    return cartridge.getDJCapabilities();
  }

  Future<DJSessionPage> startDJSession({
    String? source,
    String? prompt,
    String? language,
    String? market,
  }) async {
    final cartridge = getDJCartridge(source);
    if (cartridge == null) {
      throw UnsupportedError('No DJ-capable metadata cartridge available');
    }
    return cartridge.startDJSession(
      prompt: prompt,
      language: language,
      market: market,
    );
  }

  Future<DJSessionPage> nextDJSegment({
    String? source,
    required String sessionId,
    required Map<String, dynamic> cursor,
    DJSegmentReason reason = DJSegmentReason.continueSession,
    String? prompt,
    String? language,
    String? market,
  }) async {
    final cartridge = getDJCartridge(source);
    if (cartridge == null) {
      throw UnsupportedError('No DJ-capable metadata cartridge available');
    }
    return cartridge.nextDJSegment(
      sessionId: sessionId,
      cursor: cursor,
      reason: reason,
      prompt: prompt,
      language: language,
      market: market,
    );
  }

  Future<dynamic> getNpvArtistInfo(
    String artistId,
    String trackId, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    if (cartridge is JsMetadataSource) {
      return cartridge.getNpvArtistInfo(artistId, trackId, policy: policy);
    }
    return cartridge.getArtistInfo(artistId, policy: policy);
  }

  Future<void> renamePlaylist(String playlistId, String name, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await cartridge.renamePlaylist(playlistId, name);
    await _invalidatePlaylistCache(playlistId, cartridge.cartridgeId);
  }

  Future<void> updatePlaylistDetails(
    String playlistId, {
    String? name,
    String? description,
    bool? isPublic,
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await cartridge.updatePlaylistDetails(
      playlistId,
      name: name,
      description: description,
      isPublic: isPublic,
    );
    await _invalidatePlaylistCache(playlistId, cartridge.cartridgeId);
  }

  Future<void> deletePlaylist(String playlistId, {String? cartridgeId, String? source}) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await cartridge.deletePlaylist(playlistId);
    await _invalidatePlaylistCache(playlistId, cartridge.cartridgeId);
  }

  Future<void> removeTracksFromPlaylist(
    String playlistId,
    List<String> trackIds, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await cartridge.removeTracksFromPlaylist(playlistId, trackIds);
    await _invalidatePlaylistCache(playlistId, cartridge.cartridgeId);
  }

  Future<void> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    await cartridge.reorderPlaylistTracks(playlistId, oldIndex, newIndex);
    await _invalidatePlaylistCache(playlistId, cartridge.cartridgeId);
  }

  Future<GenericLibrary?> fetchUserLibrarySorted({
    required LibrarySortMode sortMode,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshAlways,
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.fetchUserLibrarySorted(sortMode: sortMode, policy: policy);
  }

  Future<GenericSong?> searchByIsrc(
    String isrc, {
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.searchByIsrc(isrc, policy: policy);
  }

  Future<GenericSong?> matchTrack({
    required String title,
    required String artist,
    String? album,
    Duration? duration,
    String? isrc,
    String? cartridgeId,
    String? source,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.matchTrack(
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      isrc: isrc,
      policy: policy,
    );
  }

  Future<Map<String, bool>> checkTracksLiked(
    List<String> trackIds, {
    String? cartridgeId,
    String? source,
  }) async {
    final cartridge = _resolveCartridge(cartridgeId: cartridgeId, source: source);
    return cartridge.checkTracksLiked(trackIds);
  }

  @override
  void dispose() {
    _preferences?.removeListener(_onPreferencesChanged);
    MetadataSourceManager.instance.removeListener(_onSourceManagerChanged);
    super.dispose();
  }
}
