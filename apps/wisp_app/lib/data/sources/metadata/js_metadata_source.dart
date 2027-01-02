// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/cartridges/service_session_manager.dart';
import 'package:wisp/data/sources/cartridges/shared_js_runtime.dart';
import 'package:wisp/features/library/state/library_folders.dart';

/// Modular metadata cartridge powered by QuickJS / JSC sandboxed runtime.
/// Intercepts all requests with [MetadataCacheStore] for robust L1 memory & L2 disk caching.
class JsMetadataSource extends MetadataCartridge {
  @override
  final String cartridgeId;
  final String serviceId;
  final Set<String> allowedServices;
  final Set<String> permissions;
  String? customScript;
  final String? scriptPath;
  final String _name;
  final String _displayName;
  final String _description;
  final String _logoURL;
  final String _iconURL;
  final bool? _supportsAuth;
  final Set<MetadataCapability> _capabilities;

  final MetadataCacheStore _cache = MetadataCacheStore.instance;
  final ServiceSessionManager _sessionManager = ServiceSessionManager.instance;

  bool _isInitialized = false;
  bool _disposed = false;
  late final void Function(Map<String, dynamic>?) _sessionListener =
      _updateStateFromSession;

  final Set<String> _likedTrackIds = {};
  bool _likedTracksLoaded = false;
  int? _likedTracksTotalCount;

  bool _auth = false;
  String? _cachedUserId;
  String? _cachedUserDisplayName;

  @override
  String get name => _name;

  @override
  String get displayName => _displayName;

  @override
  String get description => _description;

  @override
  String get logoURL => _logoURL;

  @override
  String get iconURL => _iconURL;

  @override
  bool get supportsAuth => _supportsAuth ?? true;

  @override
  Set<MetadataCapability> get capabilities => _capabilities;

  @override
  bool get isAuthenticated => _auth;

  @override
  String? get userId => _cachedUserId;

  @override
  String? get userDisplayName => _cachedUserDisplayName;

  bool _isLoading = false;
  String? _errorMessage;

  @override
  bool get isLoading => _isLoading;

  void setLoading(bool value) {
    if (_isLoading != value) {
      _isLoading = value;
      notifyListeners();
    }
  }

  @override
  String? get errorMessage => _errorMessage;

  @override
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  int? get likedTracksTotalCount => _likedTracksTotalCount;
  @override
  bool get hasLoadedLikedTracks => _likedTracksLoaded;

  @override
  bool isTrackLiked(String trackId) {
    if (trackId.isEmpty) return false;
    return _likedTrackIds.contains(trackId) ||
        _likedTrackIds.contains(_cleanId(trackId));
  }

  @override
  void setLikedTracksFromItems(
    List<PlaylistItem> items, {
    bool replace = true,
  }) {
    if (replace) {
      _likedTrackIds.clear();
    }
    for (final item in items) {
      if (item.id.isNotEmpty) {
        _likedTrackIds.add(item.id);
        _likedTrackIds.add(_cleanId(item.id));
      }
    }
    if (replace || _likedTracksTotalCount == null || items.length > _likedTracksTotalCount!) {
      _likedTracksTotalCount = items.length;
    }
    _likedTracksLoaded = true;
    notifyListeners();
  }

  JsMetadataSource({
    required this.cartridgeId,
    String? serviceId,
    this.allowedServices = const {},
    this.permissions = const {},
    String? name,
    String? displayName,
    String? description,
    String? logoURL,
    String? iconURL,
    bool? supportsAuth,
    Set<MetadataCapability>? capabilities,
    this.customScript,
    this.scriptPath,
  }) : serviceId = serviceId ?? cartridgeId,
       _name = name ?? cartridgeId,
       _displayName = displayName ?? name ?? cartridgeId,
       _description =
           description ?? 'Modular metadata cartridge powered by QuickJS.',
       _logoURL = logoURL ?? '',
       _iconURL = iconURL ?? '',
       _supportsAuth = supportsAuth ?? true,
       _capabilities = capabilities ?? const {MetadataCapability.search} {
    _sessionManager.addListener(this.serviceId, _sessionListener);
    _initSessionState();
  }

  Future<void> _initSessionState() async {
    final session = await _sessionManager.getSession(serviceId);
    _updateStateFromSession(session);
    if (!_disposed) {
      unawaited(initialize());
    }
  }

  void _updateStateFromSession(Map<String, dynamic>? session) {
    if (_disposed) return;
    final hadAuth = _auth;
    if (session == null || session.isEmpty) {
      _auth = false;
      _cachedUserId = null;
      _cachedUserDisplayName = null;
    } else {
      final isAuthFlag = session['isAuthenticated'] as bool?;
      final hasCookies =
          session['cookies'] is Map && (session['cookies'] as Map).isNotEmpty;
      final hasCookie =
          session['cookie'] is String &&
          (session['cookie'] as String).isNotEmpty;
      final hasToken =
          session['token'] != null || session['accessToken'] != null;
      _auth =
          isAuthFlag ??
          (hasCookies || hasCookie || hasToken || session['userId'] != null);
      if (_auth) {
        _cachedUserId = session['userId'] as String? ?? _cachedUserId;
        _cachedUserDisplayName =
            session['displayName'] as String? ?? _cachedUserDisplayName;
      } else {
        _cachedUserId = null;
        _cachedUserDisplayName = null;
      }
    }

    if (hadAuth != _auth) {
      notifyListeners();
    }
  }

  String _cleanId(String id) {
    if (id.contains(':')) {
      return id.split(':').last;
    }
    return id;
  }

  /// Mark cartridge initialized (actual JS runtime evaluation is lazy via SharedJsRuntime).
  Future<void> initialize() async {
    _isInitialized = true;
  }

  Future<void> _ensureLoaded() async {
    if (SharedJsRuntime.instance.isCartridgeLoaded(cartridgeId, type: 'metadata')) return;
    final script = customScript ?? await _loadCartridgeScript();
    if (script == null || script.isEmpty) {
      throw StateError('[JsMetadataSource/$cartridgeId] Cartridge script not found');
    }
    await SharedJsRuntime.instance.loadCartridge(
      id: cartridgeId,
      name: displayName,
      script: script,
      serviceId: serviceId,
      type: 'metadata',
      allowedServices: allowedServices,
      permissions: permissions,
    );
    customScript = null;
  }


  Future<String?> _loadCartridgeScript() async {
    if (scriptPath != null) {
      final f = File(scriptPath!);
      if (await f.exists()) return await f.readAsString();
    }

    // 1. Check local repository development paths
    final devPaths = [
      p.join(
        Directory.current.path,
        'cartridges',
        'metadata',
        cartridgeId,
        'index.js',
      ),
      p.join(
        Directory.current.path,
        '..',
        '..',
        'cartridges',
        'metadata',
        cartridgeId,
        'index.js',
      ),
      p.join(
        Directory.current.path,
        '..',
        'cartridges',
        'metadata',
        cartridgeId,
        'index.js',
      ),
    ];
    for (final path in devPaths) {
      final f = File(path);
      if (await f.exists()) {
        return await f.readAsString();
      }
    }

    // 2. Check application support directory
    try {
      final supportDir = await getApplicationSupportDirectory();
      final userFile = File(
        p.join(
          supportDir.path,
          'cartridges',
          'metadata',
          cartridgeId,
          'index.js',
        ),
      );
      if (await userFile.exists()) {
        return await userFile.readAsString();
      }
    } catch (_) {}

    return null;
  }

  Future<dynamic> _invoke(
    String method, [
    List<dynamic> args = const [],
    Duration timeout = const Duration(seconds: 25),
  ]) async {
    await _ensureLoaded();
    return await SharedJsRuntime.instance.invokeMetadata(
      cartridgeId,
      method,
      args,
      timeout: timeout,
    );
  }

  // ---------------------------------------------------------------------------
  // Caching Interceptors
  // ---------------------------------------------------------------------------

  Future<T> _getWithCache<T>({
    required String type,
    required String id,
    String? pageKey,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
    Duration? ttl,
    required Future<dynamic> Function() fetcher,
    required Map<String, dynamic> Function(T) toJson,
    required T Function(Map<String, dynamic>) fromJson,
  }) async {
    if (policy != MetadataFetchPolicy.refreshAlways) {
      final cached = await _cache.readEntry(
        cartridge: cartridgeId,
        type: type,
        id: id,
        pageKey: pageKey,
      );
      if (cached != null) {
        if (policy == MetadataFetchPolicy.cacheFirst || !cached.isExpired) {
          return fromJson(cached.payload);
        }
      }
    }

    try {
      final raw = await fetcher();
      if (raw == null) {
        throw Exception('Cartridge returned null for $type $id');
      }
      final map = raw is Map<String, dynamic>
          ? raw
          : (raw as Map).cast<String, dynamic>();
      final item = fromJson(map);

      await _cache.writeEntry(
        cartridge: cartridgeId,
        type: type,
        id: id,
        pageKey: pageKey,
        payload: toJson(item),
        ttl: ttl,
      );
      return item;
    } catch (e) {
      // Fallback on cached entry even if expired when offline
      final cached = await _cache.readEntry(
        cartridge: cartridgeId,
        type: type,
        id: id,
        pageKey: pageKey,
      );
      if (cached != null) {
        logger.w(
          '[JsMetadataSource/$cartridgeId] Fetch failed ($e), serving cached $type $id',
        );
        return fromJson(cached.payload);
      }
      rethrow;
    }
  }

  Future<List<T>> _getListWithCache<T>({
    required String type,
    required String id,
    String? pageKey,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
    Duration? ttl,
    required Future<dynamic> Function() fetcher,
    required Map<String, dynamic> Function(T) toJson,
    required T Function(Map<String, dynamic>) fromJson,
  }) async {
    if (policy != MetadataFetchPolicy.refreshAlways) {
      final cached = await _cache.readEntry(
        cartridge: cartridgeId,
        type: type,
        id: id,
        pageKey: pageKey,
      );
      if (cached != null) {
        if (policy == MetadataFetchPolicy.cacheFirst || !cached.isExpired) {
          final items = cached.payload['items'] as List?;
          if (items != null) {
            final parsed = items
                .whereType<Map<String, dynamic>>()
                .map(fromJson)
                .toList();
            if (type.startsWith('saved_tracks') &&
                parsed.isNotEmpty &&
                parsed.any((it) => it is PlaylistItem && it.id.isEmpty)) {
              // Discard corrupted cache containing empty track IDs
            } else {
              return parsed;
            }
          }
        }
      }
    }

    try {
      final raw = await fetcher();
      final list = (raw as List?) ?? const [];
      final items = list
          .map((m) => fromJson((m as Map).cast<String, dynamic>()))
          .toList();

      await _cache.writeEntry(
        cartridge: cartridgeId,
        type: type,
        id: id,
        pageKey: pageKey,
        payload: {'items': items.map(toJson).toList()},
        ttl: ttl,
      );
      return items;
    } catch (e) {
      final cached = await _cache.readEntry(
        cartridge: cartridgeId,
        type: type,
        id: id,
        pageKey: pageKey,
      );
      if (cached != null) {
        final items = cached.payload['items'] as List?;
        if (items != null) {
          logger.w(
            '[JsMetadataSource/$cartridgeId] List fetch failed ($e), serving cached $type',
          );
          final parsed = items.whereType<Map<String, dynamic>>().map(fromJson).toList();
          if (type.startsWith('saved_tracks') &&
              parsed.isNotEmpty &&
              parsed.any((it) => it is PlaylistItem && it.id.isEmpty)) {
            return const [];
          }
          return parsed;
        }
      }
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // MetadataCartridge Implementation
  // ---------------------------------------------------------------------------

  @override
  Future<void> login(BuildContext context) async {
    try {
      final auth = AuthSourceManager.instance.getAuthSource(serviceId);
      if (auth != null) {
        await auth.login();
      } else {
        await _invoke('login');
      }
      final session = await _sessionManager.getSession(serviceId);
      _updateStateFromSession(session);
      await fetchUserProfile();
    } catch (e) {
      logger.e('[JsMetadataSource/$cartridgeId] Login error: $e');
    }
  }

  @override
  Future<void> logout() async {
    try {
      final auth = AuthSourceManager.instance.getAuthSource(serviceId);
      if (auth != null) {
        await auth.logout();
      } else {
        await _invoke('logout');
        await _sessionManager.clearSession(serviceId);
      }
      _likedTrackIds.clear();
      _likedTracksLoaded = false;
      _updateStateFromSession(null);
    } catch (e) {
      logger.e('[JsMetadataSource/$cartridgeId] Logout error: $e');
    }
  }

  @override
  Future<String?> getShareUrl({
    required String type,
    required String id,
  }) async {
    try {
      final result = await _invoke('getShareUrl', [type, id]);
      if (result is String && result.isNotEmpty) {
        return result;
      }
    } catch (e) {
      logger.w('[JsMetadataSource/$cartridgeId] Failed getShareUrl: $e');
    }
    return null;
  }

  @override
  Future<GenericSong> getTrackInfo(
    String trackId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(trackId);
    return _getWithCache<GenericSong>(
      type: 'track',
      id: cleanId,
      policy: policy,
      fetcher: () => _invoke('getTrack', [cleanId]),
      toJson: (s) => s.toJson(),
      fromJson: GenericSong.fromJson,
    );
  }

  @override
  Future<GenericSong?> getCachedTrackInfo(String trackId) async {
    final cleanId = _cleanId(trackId);
    final cached = await _cache.readEntry(
      cartridge: cartridgeId,
      type: 'track',
      id: cleanId,
    );
    return cached != null ? GenericSong.fromJson(cached.payload) : null;
  }

  @override
  Future<List<GenericSong>> getTracks(
    List<String> trackIds, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    if (trackIds.isEmpty) return const [];
    final resultsById = <String, GenericSong>{};
    final orderedCleanIds = trackIds.map(_cleanId).toList(growable: false);
    final missingIds = <String>[];

    if (policy != MetadataFetchPolicy.refreshAlways) {
      for (final cleanId in orderedCleanIds) {
        final cached = await _cache.readEntry(
          cartridge: cartridgeId,
          type: 'track',
          id: cleanId,
        );
        if (cached != null &&
            (policy == MetadataFetchPolicy.cacheFirst || !cached.isExpired)) {
          try {
            final song = GenericSong.fromJson(cached.payload);
            resultsById[cleanId] = song;
            continue;
          } catch (_) {}
        }
        if (!resultsById.containsKey(cleanId)) {
          missingIds.add(cleanId);
        }
      }
    } else {
      missingIds.addAll(orderedCleanIds);
    }

    const chunkSize = 50;
    const writeBatchSize = 6;

    for (var i = 0; i < missingIds.length; i += chunkSize) {
      final cleanChunk = missingIds.sublist(
        i,
        i + chunkSize > missingIds.length ? missingIds.length : i + chunkSize,
      );

      List<GenericSong>? fetchedBatch;
      try {
        final res = await _invoke('getTracks', [cleanChunk]);
        if (res is List) {
          fetchedBatch = [];
          for (final item in res) {
            if (item is Map) {
              final song = GenericSong.fromJson(item.cast<String, dynamic>());
              fetchedBatch.add(song);
              resultsById[_cleanId(song.id)] = song;
            }
          }
          for (var w = 0; w < fetchedBatch.length; w += writeBatchSize) {
            final wEnd = w + writeBatchSize < fetchedBatch.length
                ? w + writeBatchSize
                : fetchedBatch.length;
            await Future.wait(
              fetchedBatch.sublist(w, wEnd).map(
                (song) => _cache.writeEntry(
                  cartridge: cartridgeId,
                  type: 'track',
                  id: _cleanId(song.id),
                  payload: song.toJson(),
                ),
              ),
            );
          }
        }
      } catch (e) {
        logger.d('[JsMetadataSource/$cartridgeId] getTracks batch invoke failed, falling back: $e');
      }

      if (fetchedBatch == null || fetchedBatch.isEmpty) {
        for (var j = 0; j < cleanChunk.length; j += writeBatchSize) {
          final jEnd = j + writeBatchSize < cleanChunk.length
              ? j + writeBatchSize
              : cleanChunk.length;
          final sub = cleanChunk.sublist(j, jEnd);
          final subResults = await Future.wait(
            sub.map(
              (id) => getTrackInfo(id, policy: policy)
                  .then<GenericSong?>((s) => s)
                  .catchError((_) => null),
            ),
          );
          for (final song in subResults) {
            if (song != null) {
              resultsById[_cleanId(song.id)] = song;
            }
          }
        }
      }
    }

    return [
      for (final cleanId in orderedCleanIds)
        ?resultsById[cleanId],
    ];
  }

  @override
  Future<Map<String, bool>> checkTracksLiked(List<String> trackIds) async {
    if (trackIds.isEmpty) return const {};
    final cleanIds = trackIds.map(_cleanId).toList();
    final result = <String, bool>{};

    try {
      final res = await _invoke('getCuratedStatus', [cleanIds]);
      if (res is Map) {
        for (final entry in res.entries) {
          final id = entry.key.toString();
          final isLiked = entry.value == true;
          result[id] = isLiked;
          if (isLiked) {
            _likedTrackIds.add(id);
          } else {
            _likedTrackIds.remove(id);
          }
        }
        notifyListeners();
        return result;
      } else if (res is List) {
        for (var i = 0; i < cleanIds.length && i < res.length; i++) {
          final id = cleanIds[i];
          final isLiked = res[i] == true;
          result[id] = isLiked;
          if (isLiked) {
            _likedTrackIds.add(id);
          } else {
            _likedTrackIds.remove(id);
          }
        }
        notifyListeners();
        return result;
      }
    } catch (_) {}

    return super.checkTracksLiked(trackIds);
  }

  @override
  Future<GenericAlbum> getAlbumInfo(
    String albumId, {
    int offset = 0,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(albumId);
    final pageKey = 'offset_${offset}_limit_$limit';
    return _getWithCache<GenericAlbum>(
      type: 'album',
      id: cleanId,
      pageKey: pageKey,
      policy: policy,
      fetcher: () => _invoke('getAlbum', [
        cleanId,
        {'offset': offset, 'limit': limit},
      ]),
      toJson: (a) => a.toJson(),
      fromJson: GenericAlbum.fromJson,
    );
  }

  @override
  Future<GenericAlbum?> getCachedAlbumInfo(
    String albumId, {
    int offset = 0,
    int limit = 50,
  }) async {
    final cleanId = _cleanId(albumId);
    final pageKey = 'offset_${offset}_limit_$limit';
    final cached = await _cache.readEntry(
      cartridge: cartridgeId,
      type: 'album',
      id: cleanId,
      pageKey: pageKey,
    );
    return cached != null ? GenericAlbum.fromJson(cached.payload) : null;
  }

  @override
  Future<List<GenericSong>> getMoreAlbumTracks(
    String albumId, {
    required int offset,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(albumId);
    final res = await _invoke('getMoreAlbumTracks', [
      cleanId,
      {'offset': offset, 'limit': limit},
    ]);
    final list = (res as List?) ?? const [];
    return list
        .map((m) => GenericSong.fromJson((m as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<GenericPlaylist> getPlaylistInfo(
    String playlistId, {
    int offset = 0,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(playlistId);
    final pageKey = 'offset_${offset}_limit_$limit';
    return _getWithCache<GenericPlaylist>(
      type: 'playlist',
      id: cleanId,
      pageKey: pageKey,
      policy: policy,
      fetcher: () => _invoke('getPlaylist', [
        cleanId,
        {'offset': offset, 'limit': limit},
      ]),
      toJson: (p) => p.toJson(),
      fromJson: GenericPlaylist.fromJson,
    );
  }

  @override
  Future<GenericPlaylist?> getCachedPlaylistInfo(
    String playlistId, {
    int offset = 0,
    int limit = 50,
  }) async {
    final cleanId = _cleanId(playlistId);
    final pageKey = 'offset_${offset}_limit_$limit';
    final cached = await _cache.readEntry(
      cartridge: cartridgeId,
      type: 'playlist',
      id: cleanId,
      pageKey: pageKey,
    );
    return cached != null ? GenericPlaylist.fromJson(cached.payload) : null;
  }

  @override
  Future<List<PlaylistItem>> getMorePlaylistTracks(
    String playlistId, {
    required int offset,
    int limit = 50,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(playlistId);
    final res = await _invoke('getMorePlaylistTracks', [
      cleanId,
      {'offset': offset, 'limit': limit},
    ]);
    final list = (res as List?) ?? const [];
    return list
        .map((m) => PlaylistItem.fromJson((m as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<GenericArtist> getArtistInfo(
    String artistId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(artistId);
    return _getWithCache<GenericArtist>(
      type: 'artist',
      id: cleanId,
      policy: policy,
      fetcher: () => _invoke('getArtist', [cleanId]),
      toJson: (a) => a.toJson(),
      fromJson: GenericArtist.fromJson,
    );
  }

  @override
  Future<GenericArtist?> getCachedArtistInfo(String artistId) async {
    final cleanId = _cleanId(artistId);
    final cached = await _cache.readEntry(
      cartridge: cartridgeId,
      type: 'artist',
      id: cleanId,
    );
    return cached != null ? GenericArtist.fromJson(cached.payload) : null;
  }

  @override
  Future<SearchResults> search(
    String query, {
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cacheId = 'query_${query}_limit_${limit}_offset_$offset';
    return _getWithCache<SearchResults>(
      type: 'search_all',
      id: cacheId,
      policy: policy,
      ttl: const Duration(hours: 2),
      fetcher: () => _invoke('search', [
        query,
        {'limit': limit, 'offset': offset},
      ]),
      toJson: (s) => s.toJson(),
      fromJson: SearchResults.fromJson,
    );
  }

  final Map<String, String?> _canvasMemoryCache = {};

  void _putCanvasMemoryCache(String cleanId, String? url) {
    _canvasMemoryCache.remove(cleanId);
    _canvasMemoryCache[cleanId] = url;
    while (_canvasMemoryCache.length > 200) {
      _canvasMemoryCache.remove(_canvasMemoryCache.keys.first);
    }
  }

  @override
  Future<String?> getCanvasUrl(String trackId) async {
    final cleanId = _cleanId(trackId);
    if (_canvasMemoryCache.containsKey(cleanId)) {
      final hit = _canvasMemoryCache.remove(cleanId);
      _canvasMemoryCache[cleanId] = hit;
      return hit;
    }

    final cached = await _cache.readEntry(
      cartridge: cartridgeId,
      type: 'canvas',
      id: cleanId,
    );
    if (cached != null && !cached.isExpired) {
      final raw = cached.payload['url'] as String?;
      final url = (raw != null && raw.isNotEmpty) ? raw : null;
      _putCanvasMemoryCache(cleanId, url);
      return url;
    }

    try {
      final res = await _invoke('getCanvasUrl', [cleanId]);
      final url = res as String?;
      final resolved = (url != null && url.isNotEmpty) ? url : null;
      _putCanvasMemoryCache(cleanId, resolved);
      await _cache.writeEntry(
        cartridge: cartridgeId,
        type: 'canvas',
        id: cleanId,
        payload: {'url': resolved ?? ''},
        ttl: const Duration(days: 7),
      );
      return resolved;
    } catch (_) {
      return null;
    }
  }

  Future<String?> getTrackCanvasUrl(String trackId) => getCanvasUrl(trackId);

  @override
  Future<GenericHome> getUserHome({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return _getWithCache<GenericHome>(
      type: 'home',
      id: 'home',
      policy: policy,
      ttl: const Duration(hours: 4),
      fetcher: () => _invoke('getUserHome', [{}]),
      toJson: (h) => h.toJson(),
      fromJson: GenericHome.fromJson,
    );
  }

  @override
  Future<List<GenericPlaylist>> getUserPlaylists({
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final library = await getUserLibrary(policy: policy);
    final items = library.saved_playlists;
    if (offset >= items.length) return [];
    final end = (offset + limit) > items.length ? items.length : offset + limit;
    return items.sublist(offset, end);
  }

  @override
  Future<List<GenericAlbum>> getUserAlbums({
    int limit = 20,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final library = await getUserLibrary(policy: policy);
    final items = library.saved_albums;
    if (offset >= items.length) return [];
    final end = (offset + limit) > items.length ? items.length : offset + limit;
    return items.sublist(offset, end);
  }

  @override
  Future<List<GenericSimpleArtist>> getUserFollowedArtists({
    int limit = 20,
    String? after,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final library = await getUserLibrary(policy: policy);
    final items = library.saved_artists
        .map(
          (a) => GenericSimpleArtist(
            id: a.id,
            source: a.source,
            name: a.name,
            thumbnailUrl: a.thumbnailUrl,
          ),
        )
        .toList();
    if (after == null || after.isEmpty) {
      return items.take(limit).toList();
    }
    final cleanAfter = _cleanId(after);
    final matchIndex = items.indexWhere(
      (a) => a.id == after || _cleanId(a.id) == cleanAfter,
    );
    if (matchIndex < 0 || matchIndex + 1 >= items.length) {
      return [];
    }
    return items.skip(matchIndex + 1).take(limit).toList();
  }

  @override
  Future<List<PlaylistItem>> getUserSavedTracks({
    int limit = 50,
    int offset = 0,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final pageKey = 'offset_${offset}_limit_$limit';
    return _getListWithCache<PlaylistItem>(
      type: 'saved_tracks',
      id: 'saved_tracks',
      pageKey: pageKey,
      policy: policy,
      ttl: const Duration(days: 1),
      fetcher: () => _invoke('getUserSavedTracks', [
        {'offset': offset, 'limit': limit},
      ]),
      toJson: (p) => p.toJson(),
      fromJson: PlaylistItem.fromJson,
    );
  }

  @override
  Future<List<PlaylistItem>> getUserSavedTracksAll({
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    return _getListWithCache<PlaylistItem>(
      type: 'saved_tracks_all',
      id: 'all',
      policy: policy,
      ttl: const Duration(days: 1),
      fetcher: () => _invoke('getUserSavedTracksAll'),
      toJson: (p) => p.toJson(),
      fromJson: PlaylistItem.fromJson,
    );
  }

  @override
  Future<List<PlaylistItem>?> getCachedSavedTracksAll() async {
    final cached = await _cache.readEntry(
      cartridge: cartridgeId,
      type: 'saved_tracks_all',
      id: 'all',
    );
    if (cached != null) {
      final items = cached.payload['items'] as List?;
      if (items != null) {
        final parsed = items
            .whereType<Map<String, dynamic>>()
            .map(PlaylistItem.fromJson)
            .toList();
        if (parsed.isNotEmpty && parsed.any((it) => it.id.isEmpty)) {
          return null;
        }
        return parsed;
      }
    }
    return null;
  }

  @override
  Future<void> refreshSavedTracksAll() async {
    await getUserSavedTracksAll(policy: MetadataFetchPolicy.refreshAlways);
  }

  @override
  Future<GenericLibrary> getUserLibrary({
    LibrarySortMode sortMode = LibrarySortMode.recent,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    String modeStr = 'recent';
    switch (sortMode) {
      case LibrarySortMode.alphabetical:
        modeStr = 'alphabetical';
        break;
      case LibrarySortMode.recentlyAdded:
        modeStr = 'recentlyAdded';
        break;
      case LibrarySortMode.recent:
        modeStr = 'recent';
        break;
    }

    return _getWithCache<GenericLibrary>(
      type: 'library',
      id: 'user_library_$modeStr',
      policy: policy,
      ttl: const Duration(hours: 6),
      fetcher: () => _invoke('getUserLibrary', [
        {'sortMode': modeStr},
      ]),
      toJson: (l) => l.toJson(),
      fromJson: GenericLibrary.fromJson,
    );
  }

  @override
  Future<GenericLibrary?> fetchUserLibrarySorted({
    required LibrarySortMode sortMode,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshAlways,
  }) async {
    return getUserLibrary(sortMode: sortMode, policy: policy);
  }

  @override
  Future<void> fetchUserProfile() async {
    try {
      final res = await _invoke('getUserProfile');
      if (res is Map) {
        _cachedUserId = res['id'] as String?;
        _cachedUserDisplayName = res['displayName'] as String?;
        notifyListeners();
      }
    } catch (e) {
      logger.w('[JsMetadataSource/$cartridgeId] fetchUserProfile error: $e');
    }
  }

  @override
  Future<void> likeTrack(GenericSong track) async {
    final cleanId = _cleanId(track.id);
    await _invoke('likeTrack', [cleanId]);
    _likedTrackIds.add(cleanId);
    notifyListeners();
  }

  @override
  Future<void> unlikeTrack(GenericSong track) async {
    final cleanId = _cleanId(track.id);
    await _invoke('unlikeTrack', [cleanId]);
    _likedTrackIds.remove(cleanId);
    notifyListeners();
  }

  @override
  Future<void> toggleTrackLike(GenericSong track) async {
    final cleanId = _cleanId(track.id);
    if (_likedTrackIds.contains(cleanId)) {
      await unlikeTrack(track);
    } else {
      await likeTrack(track);
    }
  }

  @override
  Future<void> ensureLikedTracksLoaded() async {
    if (_likedTracksLoaded) return;
    try {
      final cached = await getUserSavedTracks(
        limit: 50,
        offset: 0,
        policy: MetadataFetchPolicy.cacheFirst,
      );
      setLikedTracksFromItems(cached);
    } catch (_) {
      _likedTracksLoaded = true;
      notifyListeners();
    }
  }

  @override
  Future<String> createPlaylist({
    required String name,
    String? description,
    bool isPublic = false,
  }) async {
    final id = await _invoke('createPlaylist', [
      {'name': name, 'description': description ?? '', 'isPublic': isPublic},
    ]);
    return id.toString();
  }

  @override
  Future<void> renamePlaylist(String playlistId, String name) async {
    await _invoke('renamePlaylist', [playlistId, name]);
  }

  @override
  Future<void> deletePlaylist(String playlistId) async {
    await _invoke('deletePlaylist', [playlistId]);
  }

  @override
  Future<void> addTracksToPlaylist(
    String playlistId,
    List<String> trackIds,
  ) async {
    await _invoke('addTracksToPlaylist', [playlistId, trackIds]);
  }

  @override
  Future<void> updatePlaylistDetails(
    String playlistId, {
    String? name,
    String? description,
    bool? isPublic,
  }) async {
    await _invoke('updatePlaylistDetails', [
      playlistId,
      {
        'name': ?name,
        'description': ?description,
        'isPublic': ?isPublic,
      },
    ]);
  }

  @override
  Future<void> removeTracksFromPlaylist(
    String playlistId,
    List<String> trackIds,
  ) async {
    await _invoke('removeTracksFromPlaylist', [playlistId, trackIds]);
  }

  @override
  Future<void> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    await _invoke('reorderPlaylistTracks', [playlistId, oldIndex, newIndex]);
  }

  @override
  Future<void> movePlaylistItems(
    String playlistId,
    List<String> uids,
    PlaylistMovePosition position,
  ) async {
    await _invoke('movePlaylistItems', [
      _cleanId(playlistId),
      uids,
      position.toJson(),
    ]);
  }

  @override
  Future<void> savePlaylist(String playlistId) async {
    await _invoke('savePlaylist', [_cleanId(playlistId)]);
  }

  @override
  Future<void> unsavePlaylist(String playlistId) async {
    await _invoke('unsavePlaylist', [_cleanId(playlistId)]);
  }

  @override
  Future<void> setPlaylistPublic(String playlistId, bool isPublic) async {
    try {
      await _invoke('setPlaylistPublic', [_cleanId(playlistId), isPublic]);
    } catch (_) {
      await updatePlaylistDetails(playlistId, isPublic: isPublic);
    }
  }

  // ---------------------------------------------------------------------------
  // Entity Permissions API
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> _invokeEntityPermissions(
    String type,
    String methodName,
    String id,
    Map<String, dynamic> context,
  ) async {
    final cleanId = _cleanId(id);
    try {
      final res = await _invoke('getEntityPermissions', [
        type,
        cleanId,
        context,
      ]);
      if (res is Map) {
        return res.cast<String, dynamic>();
      }
    } catch (_) {}
    try {
      final res = await _invoke(methodName, [cleanId, context]);
      if (res is Map) {
        return res.cast<String, dynamic>();
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<PlaylistPermissions> playlistPermissions(
    String playlistId, {
    GenericPlaylist? context,
    bool inLibrary = false,
    bool isPinned = false,
  }) async {
    final map = await _invokeEntityPermissions(
      'playlist',
      'playlistPermissions',
      playlistId,
      {
        'in_library': inLibrary,
        'is_pinned': context?.isPinned ?? isPinned,
        if (context != null) ...{
          'owner_id': context.author.id,
          'owner_name': context.author.displayName,
          if (context.isPublic != null) 'is_public': context.isPublic,
        },
      },
    );
    if (map != null) {
      return PlaylistPermissions.fromJson(map);
    }
    return super.playlistPermissions(
      playlistId,
      context: context,
      inLibrary: inLibrary,
      isPinned: isPinned,
    );
  }

  @override
  Future<AlbumPermissions> albumPermissions(
    String albumId, {
    GenericAlbum? context,
    bool inLibrary = false,
    bool isPinned = false,
  }) async {
    final map = await _invokeEntityPermissions(
      'album',
      'albumPermissions',
      albumId,
      {
        'in_library': inLibrary,
        'is_pinned': context?.isPinned ?? isPinned,
      },
    );
    if (map != null) {
      return AlbumPermissions.fromJson(map);
    }
    return super.albumPermissions(
      albumId,
      context: context,
      inLibrary: inLibrary,
      isPinned: isPinned,
    );
  }

  @override
  Future<ArtistPermissions> artistPermissions(
    String artistId, {
    GenericSimpleArtist? context,
    bool isFollowing = false,
    bool isPinned = false,
    bool isBlocked = false,
  }) async {
    final map = await _invokeEntityPermissions(
      'artist',
      'artistPermissions',
      artistId,
      {
        'is_following': isFollowing,
        'is_pinned': context?.isPinned ?? isPinned,
        'is_blocked': isBlocked,
      },
    );
    if (map != null) {
      return ArtistPermissions.fromJson(map);
    }
    return super.artistPermissions(
      artistId,
      context: context,
      isFollowing: isFollowing,
      isPinned: isPinned,
      isBlocked: isBlocked,
    );
  }

  @override
  Future<UserPermissions> userPermissions(
    String userId, {
    GenericUser? context,
    bool isFollowing = false,
    bool isBlocked = false,
    bool? isActivityHidden,
  }) async {
    final map = await _invokeEntityPermissions(
      'user',
      'userPermissions',
      userId,
      {
        'is_following': isFollowing,
        'is_blocked': isBlocked,
        'is_activity_hidden': ?isActivityHidden,
        if (context != null) 'display_name': context.displayName,
      },
    );
    if (map != null) {
      return UserPermissions.fromJson(map);
    }
    return super.userPermissions(
      userId,
      context: context,
      isFollowing: isFollowing,
      isBlocked: isBlocked,
      isActivityHidden: isActivityHidden,
    );
  }

  @override
  Future<TrackPermissions> trackPermissions(
    String trackId, {
    GenericSong? context,
    String? playlistId,
    bool? isExcludedFromTaste,
    bool canRemoveFromPlaylist = false,
    bool canReorderInPlaylist = false,
  }) async {
    final map = await _invokeEntityPermissions(
      'track',
      'trackPermissions',
      trackId,
      {
        'is_liked': isTrackLiked(trackId),
        if (playlistId != null) 'playlist_id': _cleanId(playlistId),
        'is_excluded_from_taste': ?isExcludedFromTaste,
        'can_remove_from_playlist': canRemoveFromPlaylist,
        'can_reorder_in_playlist': canReorderInPlaylist,
        'is_narration': context?.isNarration ?? false,
      },
    );
    if (map != null) {
      return TrackPermissions.fromJson(map);
    }
    return super.trackPermissions(
      trackId,
      context: context,
      playlistId: playlistId,
      isExcludedFromTaste: isExcludedFromTaste,
      canRemoveFromPlaylist: canRemoveFromPlaylist,
      canReorderInPlaylist: canReorderInPlaylist,
    );
  }

  @override
  Future<ShowPermissions> showPermissions(
    String showId, {
    GenericShow? context,
    bool inLibrary = false,
    bool isPinned = false,
  }) async {
    final map = await _invokeEntityPermissions(
      'show',
      'showPermissions',
      showId,
      {
        'in_library': inLibrary,
        'is_pinned': context?.isPinned ?? isPinned,
      },
    );
    if (map != null) {
      return ShowPermissions.fromJson(map);
    }
    return super.showPermissions(
      showId,
      context: context,
      inLibrary: inLibrary,
      isPinned: isPinned,
    );
  }

  @override
  Future<EpisodePermissions> episodePermissions(
    String episodeId, {
    GenericEpisode? context,
    bool inLibrary = false,
    bool isFinished = false,
  }) async {
    final map = await _invokeEntityPermissions(
      'episode',
      'episodePermissions',
      episodeId,
      {
        'in_library': inLibrary,
        'is_finished': context?.finished ?? isFinished,
        'is_video_only': context?.isVideoOnly ?? false,
      },
    );
    if (map != null) {
      return EpisodePermissions.fromJson(map);
    }
    return super.episodePermissions(
      episodeId,
      context: context,
      inLibrary: inLibrary,
      isFinished: isFinished,
    );
  }

  @override
  Future<FolderPermissions> folderPermissions(
    String folderId, {
    bool isRemote = false,
    bool isPinned = false,
  }) async {
    final map = await _invokeEntityPermissions(
      'folder',
      'folderPermissions',
      folderId,
      {
        'is_remote': isRemote,
        'is_pinned': isPinned,
      },
    );
    if (map != null) {
      return FolderPermissions.fromJson(map);
    }
    return super.folderPermissions(
      folderId,
      isRemote: isRemote,
      isPinned: isPinned,
    );
  }

  @override
  Future<Set<String>> getEditablePlaylistIds() async {
    try {
      final res = await _invoke('getEditablePlaylistIds');
      if (res is List) {
        return res
            .map((e) => _cleanId(e.toString()))
            .where((id) => id.isNotEmpty)
            .toSet();
      }
    } catch (_) {}
    return const {};
  }

  // ---------------------------------------------------------------------------
  // Remote Folders, Social, Credits, Taste, Radio & Discovery
  // ---------------------------------------------------------------------------

  @override
  Future<void> followUser(String userId) async {
    await _invoke('followUser', [_cleanId(userId)]);
  }

  @override
  Future<void> unfollowUser(String userId) async {
    await _invoke('unfollowUser', [_cleanId(userId)]);
  }

  @override
  Future<void> editUserProfile({String? displayName}) async {
    await _invoke('editUserProfile', [
      {'displayName': ?displayName},
    ]);
    if (displayName != null && displayName.trim().isNotEmpty) {
      _cachedUserDisplayName = displayName.trim();
      notifyListeners();
    }
  }

  @override
  Future<void> blockUser(String userId) async {
    await _invoke('blockUser', [_cleanId(userId)]);
  }

  @override
  Future<void> unblockUser(String userId) async {
    await _invoke('unblockUser', [_cleanId(userId)]);
  }

  @override
  Future<void> setUserActivityHidden(String userId, bool hidden) async {
    await _invoke('setUserActivityHidden', [_cleanId(userId), hidden]);
  }

  @override
  Future<String> createFolder({
    required String name,
    RootlistPosition position = const RootlistPosition.top(),
  }) async {
    final res = await _invoke('createFolder', [
      {'name': name, 'position': position.toJson()},
    ]);
    return res?.toString() ?? '';
  }

  @override
  Future<void> renameFolder(String folderId, String newName) async {
    await _invoke('renameFolder', [folderId, newName]);
  }

  @override
  Future<void> deleteFolder(String folderId) async {
    await _invoke('deleteFolder', [folderId]);
  }

  @override
  Future<void> moveInRootlist(
    List<String> uris,
    RootlistPosition position,
  ) async {
    await _invoke('moveInRootlist', [uris, position.toJson()]);
  }

  @override
  Future<Set<String>> getIgnoredTrackIds() async {
    try {
      final res = await _invoke('getIgnoredTrackIds');
      if (res is List) {
        return res
            .map((e) => _cleanId(e.toString()))
            .where((id) => id.isNotEmpty)
            .toSet();
      }
    } catch (_) {}
    return const {};
  }

  @override
  Future<void> setTrackExcludedFromTaste(String trackId, bool excluded) async {
    await _invoke('setTrackExcludedFromTaste', [_cleanId(trackId), excluded]);
  }

  @override
  Future<TrackCredits?> getTrackCredits(String trackId) async {
    try {
      final res = await _invoke('getTrackCredits', [_cleanId(trackId)]);
      if (res is Map) {
        return TrackCredits.fromJson(res.cast<String, dynamic>());
      }
    } catch (e) {
      logger.w('[JsMetadataSource/$cartridgeId] getTrackCredits failed: $e');
    }
    return null;
  }

  @override
  Future<String?> getRadioPlaylistId({
    required String type,
    required String id,
  }) async {
    try {
      final res = await _invoke('getRadioPlaylistId', [type, _cleanId(id)]);
      if (res is String && res.trim().isNotEmpty) {
        return _cleanId(res.trim());
      }
    } catch (e) {
      logger.w('[JsMetadataSource/$cartridgeId] getRadioPlaylistId failed: $e');
    }
    return null;
  }

  @override
  Future<List<FriendActivityItem>> getFriendsActivity() async {
    try {
      final res = await _invoke('getFriendsActivity');
      if (res is List) {
        return res
            .whereType<Map>()
            .map((m) => FriendActivityItem.fromJson(m.cast<String, dynamic>()))
            .toList();
      }
    } catch (e) {
      logger.w('[JsMetadataSource/$cartridgeId] getFriendsActivity failed: $e');
    }
    return const [];
  }

  @override
  Future<List<WhatsNewItem>> getWhatsNewFeed({int limit = 20}) async {
    try {
      final res = await _invoke('getWhatsNewFeed', [
        {'limit': limit},
      ]);
      if (res is List) {
        return res
            .whereType<Map>()
            .map((m) => WhatsNewItem.fromJson(m.cast<String, dynamic>()))
            .toList();
      }
    } catch (e) {
      logger.w('[JsMetadataSource/$cartridgeId] getWhatsNewFeed failed: $e');
    }
    return const [];
  }

  @override
  Future<void> markWhatsNewSeen({List<String>? itemIds}) async {
    try {
      await _invoke('markWhatsNewSeen', [
        {'itemIds': ?itemIds},
      ]);
    } catch (_) {}
  }

  @override
  Future<List<RecentSearchItem>> getRecentSearches({int limit = 20}) async {
    try {
      final res = await _invoke('getRecentSearches', [
        {'limit': limit},
      ]);
      if (res is List) {
        return res
            .whereType<Map>()
            .map((m) => RecentSearchItem.fromJson(m.cast<String, dynamic>()))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  @override
  Future<void> saveRecentSearch(RecentSearchItem item) async {
    try {
      await _invoke('saveRecentSearch', [item.toJson()]);
    } catch (_) {}
  }

  @override
  Future<void> removeRecentSearch(RecentSearchItem item) async {
    try {
      await _invoke('removeRecentSearch', [item.toJson()]);
    } catch (_) {}
  }

  @override
  Future<List<RecentSearchItem>> getSearchSuggestions(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final res = await _invoke('getSearchSuggestions', [trimmed]);
      if (res is List) {
        return res
            .whereType<Map>()
            .map((m) => RecentSearchItem.fromJson(m.cast<String, dynamic>()))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  @override
  Future<List<PlaylistItem>?> getSimilarTracks(String trackId) async {
    try {
      final res = await _invoke('getSimilarTracks', [trackId]);
      if (res is List) {
        return res
            .whereType<Map>()
            .map((m) => PlaylistItem.fromJson(m.cast<String, dynamic>()))
            .toList();
      }
      return null;
    } catch (e) {
      logger.w(
        '[JsMetadataSource/$cartridgeId] getSimilarTracks failed for $trackId',
        error: e,
      );
      return null;
    }
  }

  @override
  Future<DJCapabilities?> getDJCapabilities() async {
    if (!supports(MetadataCapability.dj)) return null;
    try {
      final res = await _invoke('getDJCapabilities', [const <String, dynamic>{}]);
      if (res is Map) {
        return DJCapabilities.fromJson(
          res.cast<String, dynamic>(),
          fallbackProviderId: cartridgeId,
          fallbackDisplayName: displayName,
        );
      }
      return null;
    } catch (e) {
      logger.w(
        '[JsMetadataSource/$cartridgeId] getDJCapabilities failed',
        error: e,
      );
      return DJCapabilities(
        available: false,
        providerId: cartridgeId,
        displayName: displayName,
        transientError: true,
        unavailableReason: e.toString(),
      );
    }
  }

  @override
  Future<DJSessionPage> startDJSession({
    String? prompt,
    String? language,
    String? market,
  }) async {
    if (!supports(MetadataCapability.dj)) {
      throw UnsupportedError('DJ not supported by $displayName');
    }
    final options = <String, dynamic>{
      if (prompt != null && prompt.trim().isNotEmpty) 'prompt': prompt.trim(),
      if (language != null && language.trim().isNotEmpty)
        'language': language.trim(),
      if (market != null && market.trim().isNotEmpty) 'market': market.trim(),
    };
    final res = await _invoke(
      'startDJSession',
      [options],
      const Duration(seconds: 45),
    );
    if (res is! Map) {
      throw StateError(
        '[$cartridgeId] startDJSession returned unexpected payload',
      );
    }
    return DJSessionPage.fromJson(
      res.cast<String, dynamic>(),
      fallbackProviderId: cartridgeId,
    );
  }

  @override
  Future<DJSessionPage> nextDJSegment({
    required String sessionId,
    required Map<String, dynamic> cursor,
    DJSegmentReason reason = DJSegmentReason.continueSession,
    String? prompt,
    String? language,
    String? market,
  }) async {
    if (!supports(MetadataCapability.dj)) {
      throw UnsupportedError('DJ not supported by $displayName');
    }
    final options = <String, dynamic>{
      'sessionId': sessionId,
      'cursor': cursor,
      'reason': reason.id,
      if (prompt != null && prompt.trim().isNotEmpty) 'prompt': prompt.trim(),
      if (language != null && language.trim().isNotEmpty)
        'language': language.trim(),
      if (market != null && market.trim().isNotEmpty) 'market': market.trim(),
    };
    final res = await _invoke(
      'nextDJSegment',
      [options],
      const Duration(seconds: 45),
    );
    if (res is! Map) {
      throw StateError(
        '[$cartridgeId] nextDJSegment returned unexpected payload',
      );
    }
    return DJSessionPage.fromJson(
      res.cast<String, dynamic>(),
      fallbackProviderId: cartridgeId,
    );
  }

  @override
  Future<void> addPlaylistToFolder({
    required String playlistId,
    required String folderId,
  }) async {
    await _invoke('addPlaylistToFolder', [playlistId, folderId]);
  }

  @override
  Future<void> removePlaylistFromFolder({required String playlistId}) async {
    await _invoke('removePlaylistFromFolder', [playlistId]);
  }

  @override
  Future<void> pinLibraryItem(String uri) async {
    await _invoke('pinLibraryItem', [uri]);
  }

  @override
  Future<void> unpinLibraryItem(String uri) async {
    await _invoke('unpinLibraryItem', [uri]);
  }

  @override
  Future<List<String>> getTrackGenres(String trackId) async {
    try {
      final cleanId = _cleanId(trackId);
      final res = await _invoke('getTrackGenres', [cleanId]);
      if (res is List) {
        return res.whereType<String>().toList();
      }
      return const [];
    } catch (e) {
      logger.w('[JsMetadataSource/$cartridgeId] getTrackGenres failed: $e');
      return const [];
    }
  }

  @override
  Future<void> saveAlbum(String albumId) async {
    final cleanId = _cleanId(albumId);
    await _invoke('saveAlbum', [cleanId]);
  }

  @override
  Future<void> unsaveAlbum(String albumId) async {
    final cleanId = _cleanId(albumId);
    await _invoke('unsaveAlbum', [cleanId]);
  }

  @override
  Future<void> followArtist(String artistId) async {
    final cleanId = _cleanId(artistId);
    await _invoke('followArtist', [cleanId]);
  }

  @override
  Future<void> unfollowArtist(String artistId) async {
    final cleanId = _cleanId(artistId);
    await _invoke('unfollowArtist', [cleanId]);
  }

  Future<GenericArtist> getNpvArtistInfo(
    String artistId,
    String trackId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanArtistId = _cleanId(artistId);
    final cleanTrackId = _cleanId(trackId);
    if (cleanTrackId.isNotEmpty) {
      try {
        // Store under a dedicated cache type so partial NPV payloads never
        // overwrite full Artist View cache entries (top tracks, albums, etc.).
        return await _getWithCache<GenericArtist>(
          type: 'npv_artist',
          id: cleanArtistId,
          policy: policy,
          fetcher: () => _invoke('getNpvArtistInfo', [
            cleanArtistId,
            cleanTrackId,
          ]),
          toJson: (a) => a.toJson(),
          fromJson: GenericArtist.fromJson,
        );
      } catch (_) {}
    }
    return getArtistInfo(artistId, policy: policy);
  }

  /// Reads a cached Now Playing / canvas artist entry if present.
  Future<GenericArtist?> getCachedNpvArtistInfo(String artistId) async {
    final cleanId = _cleanId(artistId);
    final cached = await _cache.readEntry(
      cartridge: cartridgeId,
      type: 'npv_artist',
      id: cleanId,
    );
    return cached != null ? GenericArtist.fromJson(cached.payload) : null;
  }

  Future<void> checkAuthState() async {
    await initialize();
  }

  @override
  Future<GenericUser> getUserProfile(
    String userId, {
    int playlistLimit = 10,
    int artistLimit = 10,
    int episodeLimit = 10,
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(userId);
    return _getWithCache<GenericUser>(
      type: 'user_profile',
      id: cleanId,
      policy: policy,
      ttl: const Duration(hours: 4),
      fetcher: () => _invoke('getUserProfileView', [
        cleanId,
        {
          'playlistLimit': playlistLimit,
          'artistLimit': artistLimit,
          'episodeLimit': episodeLimit,
        },
      ]),
      toJson: (u) => u.toJson(),
      fromJson: GenericUser.fromJson,
    );
  }

  @override
  Future<List<GenericSimpleUser>> getUserFollowers(
    String userId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(userId);
    return _getListWithCache<GenericSimpleUser>(
      type: 'user_followers',
      id: cleanId,
      policy: policy,
      ttl: const Duration(hours: 4),
      fetcher: () => _invoke('getUserFollowers', [cleanId]),
      toJson: (u) => u.toJson(),
      fromJson: GenericSimpleUser.fromJson,
    );
  }

  @override
  Future<List<GenericSimpleUser>> getUserFollowing(
    String userId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(userId);
    return _getListWithCache<GenericSimpleUser>(
      type: 'user_following',
      id: cleanId,
      policy: policy,
      ttl: const Duration(hours: 4),
      fetcher: () => _invoke('getUserFollowing', [cleanId]),
      toJson: (u) => u.toJson(),
      fromJson: GenericSimpleUser.fromJson,
    );
  }

  @override
  Future<List<PlaylistItem>> getRecommended(
    String playlistId,
    List<String> skippedTrackIDs, {
    int numResults = 20,
  }) async {
    final cleanId = _cleanId(playlistId);
    final res = await _invoke('getRecommended', [
      cleanId,
      skippedTrackIDs,
      numResults,
    ]);
    if (res is List) {
      return res
          .whereType<Map>()
          .map((m) => PlaylistItem.fromJson(m.cast<String, dynamic>()))
          .toList();
    }
    return const [];
  }

  @override
  Future<GenericShowPage> getShowInfo(
    String showId, {
    int offset = 0,
    int limit = 20,
    String sort = 'newest',
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(showId);
    final normalizedSort = sort.toLowerCase() == 'oldest' ? 'oldest' : 'newest';
    return _getWithCache<GenericShowPage>(
      type: 'show',
      id: cleanId,
      pageKey: 'offset_${offset}_limit_${limit}_sort_$normalizedSort',
      policy: policy,
      fetcher: () => _invoke('getShow', [
        cleanId,
        {'offset': offset, 'limit': limit, 'sort': normalizedSort},
      ]),
      toJson: (p) => p.toJson(),
      fromJson: GenericShowPage.fromJson,
    );
  }

  @override
  Future<List<GenericEpisode>> getShowEpisodes(
    String showId, {
    int offset = 0,
    int limit = 20,
    String sort = 'newest',
  }) async {
    final cleanId = _cleanId(showId);
    final normalizedSort = sort.toLowerCase() == 'oldest' ? 'oldest' : 'newest';
    final res = await _invoke('getShowEpisodes', [
      cleanId,
      {'offset': offset, 'limit': limit, 'sort': normalizedSort},
    ]);
    if (res is Map && res['episodes'] is List) {
      return (res['episodes'] as List)
          .whereType<Map>()
          .map((e) => GenericEpisode.fromJson(e.cast<String, dynamic>()))
          .toList();
    }
    if (res is List) {
      return res
          .whereType<Map>()
          .map((e) => GenericEpisode.fromJson(e.cast<String, dynamic>()))
          .toList();
    }
    return const [];
  }

  @override
  Future<GenericEpisode> getEpisodeInfo(
    String episodeId, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanId = _cleanId(episodeId);
    return _getWithCache<GenericEpisode>(
      type: 'episode',
      id: cleanId,
      policy: policy,
      fetcher: () => _invoke('getEpisode', [cleanId]),
      toJson: (e) => e.toJson(),
      fromJson: GenericEpisode.fromJson,
    );
  }

  @override
  Future<EpisodeTranscript?> getEpisodeTranscript(
    String transcriptUrl,
  ) async {
    final url = transcriptUrl.trim();
    if (url.isEmpty) return null;
    try {
      final res = await _invoke('getEpisodeTranscript', [url]);
      if (res is Map) {
        return EpisodeTranscript.fromJson(res.cast<String, dynamic>());
      }
    } catch (e) {
      logger.w(
        '[JsMetadataSource/$cartridgeId] getEpisodeTranscript failed: $e',
      );
    }
    return null;
  }

  @override
  Future<void> saveShow(String showId) async {
    await _invoke('saveShow', [_cleanId(showId)]);
  }

  @override
  Future<void> unsaveShow(String showId) async {
    await _invoke('unsaveShow', [_cleanId(showId)]);
  }

  @override
  Future<void> saveEpisode(String episodeId) async {
    await _invoke('saveEpisode', [_cleanId(episodeId)]);
  }

  @override
  Future<void> unsaveEpisode(String episodeId) async {
    await _invoke('unsaveEpisode', [_cleanId(episodeId)]);
  }

  @override
  Future<Map<String, bool>> checkEntitiesSaved(List<String> uris) async {
    if (uris.isEmpty) return const {};
    try {
      final res = await _invoke('checkEntitiesSaved', [uris]);
      if (res is Map) {
        return res.map((k, v) => MapEntry(k.toString(), v == true));
      }
      if (res is List) {
        final map = <String, bool>{};
        for (var i = 0; i < uris.length && i < res.length; i++) {
          map[uris[i]] = res[i] == true;
        }
        return map;
      }
    } catch (e) {
      logger.w(
        '[JsMetadataSource/$cartridgeId] checkEntitiesSaved failed: $e',
      );
    }
    return const {};
  }

  @override
  Future<String?> getTrackIsrc(String trackId) async {
    final cleanId = _cleanId(trackId);
    try {
      final res = await _invoke('getTrackIsrc', [cleanId]);
      if (res is String && res.trim().isNotEmpty) {
        return res.trim();
      }
    } catch (e) {
      logger.w('[JsMetadataSource/$cartridgeId] getTrackIsrc failed: $e');
    }
    return null;
  }

  @override
  Future<GenericSong?> searchByIsrc(
    String isrc, {
    MetadataFetchPolicy policy = MetadataFetchPolicy.refreshIfExpired,
  }) async {
    final cleanIsrc = isrc.trim();
    if (cleanIsrc.isEmpty) return null;
    try {
      final res = await _invoke('searchByIsrc', [cleanIsrc]);
      if (res is Map) {
        return GenericSong.fromJson(res.cast<String, dynamic>());
      }
    } catch (_) {}
    return super.searchByIsrc(cleanIsrc, policy: policy);
  }

  @override
  Map<String, dynamic> dumpJson() {
    return {
      'name': name,
      'cartridgeId': cartridgeId,
      'serviceId': serviceId,
      'isAuthenticated': isAuthenticated,
      'userId': userId,
      'userDisplayName': userDisplayName,
      'isInitialized': _isInitialized,
    };
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _sessionManager.removeListener(serviceId, _sessionListener);
    SharedJsRuntime.instance.unloadCartridge(cartridgeId, type: 'metadata');
    _isInitialized = false;
    super.dispose();
  }
}

