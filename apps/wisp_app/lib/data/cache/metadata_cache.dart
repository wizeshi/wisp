// Copyright © 2026 wizeshi

/// Generic metadata cache store with in-memory L1 cache and disk-backed JSON entries
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wisp/core/utils/json.dart';
import 'package:wisp/core/utils/logger.dart';

enum MetadataFetchPolicy { cacheFirst, refreshIfExpired, refreshAlways }

class MetadataCacheEntry {
  final String key;
  final String cartridge;
  final String type;
  final String id;
  final String? pageKey;
  final DateTime fetchedAt;
  final DateTime expiresAt;
  final Map<String, dynamic> payload;

  MetadataCacheEntry({
    required this.key,
    required this.cartridge,
    required this.type,
    required this.id,
    required this.fetchedAt,
    required this.expiresAt,
    required this.payload,
    this.pageKey,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  Map<String, dynamic> toJson() => {
    'schemaVersion': 1,
    'key': key,
    'cartridge': cartridge,
    'type': type,
    'id': id,
    'pageKey': pageKey,
    'fetchedAt': fetchedAt.toIso8601String(),
    'expiresAt': expiresAt.toIso8601String(),
    'payload': payload,
  };

  factory MetadataCacheEntry.fromJson(Map<String, dynamic> json) {
    return MetadataCacheEntry(
      key: json['key'] as String,
      cartridge: json['cartridge'] as String,
      type: json['type'] as String,
      id: json['id'] as String,
      pageKey: json['pageKey'] as String?,
      fetchedAt: DateTime.parse(json['fetchedAt'] as String),
      expiresAt: DateTime.parse(json['expiresAt'] as String),
      payload: (json['payload'] as Map).cast<String, dynamic>(),
    );
  }
}

class _MetadataIndexEntry {
  final String key;
  final String cartridge;
  final String type;
  final String id;
  final String hash;
  int fetchedAtMs;
  int expiresAtMs;

  _MetadataIndexEntry({
    required this.key,
    required this.cartridge,
    required this.type,
    required this.id,
    required this.hash,
    required this.fetchedAtMs,
    required this.expiresAtMs,
  });

  Map<String, dynamic> toJson() => {
    'k': key,
    'c': cartridge,
    't': type,
    'i': id,
    'h': hash,
    'f': fetchedAtMs,
    'e': expiresAtMs,
  };

  factory _MetadataIndexEntry.fromJson(Map<String, dynamic> json) {
    return _MetadataIndexEntry(
      key: json['k'] as String,
      cartridge: json['c'] as String,
      type: json['t'] as String,
      id: json['i'] as String,
      hash: json['h'] as String,
      fetchedAtMs: (json['f'] as num).toInt(),
      expiresAtMs: (json['e'] as num).toInt(),
    );
  }
}

class MetadataCacheStore {
  MetadataCacheStore._();

  static final MetadataCacheStore instance = MetadataCacheStore._();

  static const Duration _defaultTtl = Duration(days: 7);
  static const int _maxL1Entries = 40;
  static const String _indexFileName = '_index.json';

  /// Entry types whose raw JSON payloads are too large or redundant with
  /// in-memory state models to keep duplicated in L1 RAM.
  static const Set<String> _l1BypassTypes = {
    'saved_tracks_all',
    'playlist',
    'full_playlist',
    'album',
    'full_album',
    'artist',
    'home',
    'user_home',
    'library',
    'user_library',
  };

  final Map<String, MetadataCacheEntry> _l1MemoryCache = {};
  final Map<String, _MetadataIndexEntry> _index = {};
  final Set<String> _knownDirs = {};
  Timer? _indexSaveTimer;
  bool _indexDirty = false;
  Directory? _baseDir;
  Future<void>? _initFuture;

  Future<void> _ensureInitialized() async {
    if (_baseDir != null) return;
    if (_initFuture != null) return _initFuture;
    final future = _initializeImpl();
    _initFuture = future;
    try {
      await future;
    } finally {
      if (identical(_initFuture, future) && _baseDir == null) {
        _initFuture = null;
      }
    }
  }

  Future<void> _initializeImpl() async {
    try {
      // Use cache directory so files are not backed up to user cloud storage
      final cacheDir = await getApplicationCacheDirectory();
      final metadataDir = Directory('${cacheDir.path}/metadata_cache');
      if (!await metadataDir.exists()) {
        await metadataDir.create(recursive: true);
      }
      _baseDir = metadataDir;

      // Migrate legacy support directory files if they exist
      await _migrateLegacySupportDirectory(metadataDir);
      await _loadOrBootstrapIndex(metadataDir);

      logger.d('[Services/MetadataCache] Initialized at ${metadataDir.path}');
    } catch (e) {
      logger.e('[Services/MetadataCache] Initialization error', error: e);
    }
  }

  Future<void> _loadOrBootstrapIndex(Directory metadataDir) async {
    final indexFile = File('${metadataDir.path}/$_indexFileName');
    if (await indexFile.exists()) {
      try {
        final content = await indexFile.readAsString();
        if (content.trim().isNotEmpty) {
          final decoded = await JsonUtils.decode(content);
          if (decoded is List) {
            _index.clear();
            for (final item in decoded) {
              if (item is Map) {
                try {
                  final entry = _MetadataIndexEntry.fromJson(
                    item.cast<String, dynamic>(),
                  );
                  _index[entry.key] = entry;
                } catch (_) {}
              }
            }
            return;
          }
        }
      } catch (e) {
        logger.w('[Services/MetadataCache] Index read failed, rebuilding', error: e);
      }
    }

    // One-time bootstrap scan for pre-index caches
    _index.clear();
    try {
      await for (final entity in metadataDir.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.json')) {
          if (entity.path.endsWith('/$_indexFileName') ||
              entity.path.endsWith('\\$_indexFileName')) {
            continue;
          }
          try {
            final content = await entity.readAsString();
            final json = (await JsonUtils.decode(content)) as Map<String, dynamic>;
            final key = json['key'] as String?;
            final cartridge = json['cartridge'] as String?;
            final type = json['type'] as String?;
            final id = json['id'] as String?;
            final fetchedAtStr = json['fetchedAt'] as String?;
            final expiresAtStr = json['expiresAt'] as String?;
            if (key == null ||
                cartridge == null ||
                type == null ||
                id == null ||
                fetchedAtStr == null ||
                expiresAtStr == null) {
              continue;
            }
            final hash = _hashKey(key);
            _index[key] = _MetadataIndexEntry(
              key: key,
              cartridge: cartridge,
              type: type,
              id: id,
              hash: hash,
              fetchedAtMs: DateTime.parse(fetchedAtStr).millisecondsSinceEpoch,
              expiresAtMs: DateTime.parse(expiresAtStr).millisecondsSinceEpoch,
            );
          } catch (_) {}
        }
      }
    } catch (_) {}
    await _flushIndexNow();
  }

  /// Flushes any pending debounced index changes to disk.
  Future<void> flushIndex() async {
    _indexSaveTimer?.cancel();
    _indexSaveTimer = null;
    if (_indexDirty) {
      await _flushIndexNow();
    }
  }

  void _scheduleIndexSave() {
    _indexDirty = true;
    _indexSaveTimer?.cancel();
    _indexSaveTimer = Timer(const Duration(milliseconds: 500), () {
      _indexSaveTimer = null;
      unawaited(_flushIndexNow());
    });
  }

  Future<void> _flushIndexNow() async {
    final baseDir = _baseDir;
    if (baseDir == null) return;
    _indexDirty = false;
    try {
      final list = _index.values.map((e) => e.toJson()).toList();
      final encoded = await JsonUtils.encode(
        list,
        itemCountHint: list.length,
      );
      final indexFile = File('${baseDir.path}/$_indexFileName');
      await indexFile.writeAsString(encoded);
    } catch (e) {
      logger.w('[Services/MetadataCache] Failed to save index', error: e);
    }
  }

  String _hashKey(String key) => sha1.convert(utf8.encode(key)).toString();

  Future<void> _migrateLegacySupportDirectory(Directory targetDir) async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final legacyDir = Directory('${supportDir.path}/metadata_cache');
      if (await legacyDir.exists()) {
        // Clean up legacy files to free up backed-up cloud storage
        await legacyDir.delete(recursive: true);
        logger.d('[Services/MetadataCache] Cleaned up legacy support directory');
      }
    } catch (_) {}
  }

  String buildKey({
    required String cartridge,
    required String type,
    required String id,
    String? pageKey,
  }) {
    final suffix = pageKey == null ? '' : ':$pageKey';
    return '$cartridge:$type:$id$suffix';
  }

  Future<File?> _fileForKey({
    required String cartridge,
    required String type,
    required String key,
    bool createDir = true,
  }) async {
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null) return null;

    final dirPath = '${baseDir.path}/$cartridge/$type';
    if (createDir && !_knownDirs.contains(dirPath)) {
      final dir = Directory(dirPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _knownDirs.add(dirPath);
    }
    final hashed = _hashKey(key);
    return File('$dirPath/$hashed.json');
  }

  /// Synchronous in-memory L1 cache lookup.
  MetadataCacheEntry? readL1Entry({
    required String cartridge,
    required String type,
    required String id,
    String? pageKey,
  }) {
    final key = buildKey(
      cartridge: cartridge,
      type: type,
      id: id,
      pageKey: pageKey,
    );
    return _l1MemoryCache[key];
  }

  Future<MetadataCacheEntry?> readEntry({
    required String cartridge,
    required String type,
    required String id,
    String? pageKey,
  }) async {
    final key = buildKey(
      cartridge: cartridge,
      type: type,
      id: id,
      pageKey: pageKey,
    );

    // 1. Check in-memory L1 cache first
    final memoryEntry = _l1MemoryCache.remove(key);
    if (memoryEntry != null) {
      _l1MemoryCache[key] = memoryEntry;
      return memoryEntry;
    }

    // 2. Fall back to L2 disk cache
    try {
      final file = await _fileForKey(
        cartridge: cartridge,
        type: type,
        key: key,
        createDir: false,
      );
      if (file == null || !await file.exists()) {
        if (_index.remove(key) != null) _scheduleIndexSave();
        return null;
      }
      final content = await file.readAsString();
      if (content.trim().isEmpty) return null;
      final jsonData =
          (await JsonUtils.decode(content)) as Map<String, dynamic>;
      var entry = MetadataCacheEntry.fromJson(jsonData);

      final idx = _index[key];
      if (idx != null) {
        if (idx.expiresAtMs > entry.expiresAt.millisecondsSinceEpoch ||
            idx.fetchedAtMs > entry.fetchedAt.millisecondsSinceEpoch) {
          entry = MetadataCacheEntry(
            key: entry.key,
            cartridge: entry.cartridge,
            type: entry.type,
            id: entry.id,
            pageKey: entry.pageKey,
            fetchedAt: DateTime.fromMillisecondsSinceEpoch(idx.fetchedAtMs),
            expiresAt: DateTime.fromMillisecondsSinceEpoch(idx.expiresAtMs),
            payload: entry.payload,
          );
        }
      } else {
        _index[key] = _MetadataIndexEntry(
          key: key,
          cartridge: entry.cartridge,
          type: entry.type,
          id: entry.id,
          hash: _hashKey(key),
          fetchedAtMs: entry.fetchedAt.millisecondsSinceEpoch,
          expiresAtMs: entry.expiresAt.millisecondsSinceEpoch,
        );
        _scheduleIndexSave();
      }

      // Populate L1 cache
      _putInL1Cache(key, entry);
      return entry;
    } catch (e) {
      logger.w('[Services/MetadataCache] Failed to read entry', error: e);
      return null;
    }
  }

  /// Refreshes expiration date for an existing cache entry when revalidated
  /// and confirmed unchanged without reading or rewriting the payload file.
  Future<void> touchEntry({
    required String cartridge,
    required String type,
    required String id,
    String? pageKey,
    Duration? ttl,
  }) async {
    final key = buildKey(
      cartridge: cartridge,
      type: type,
      id: id,
      pageKey: pageKey,
    );
    await _ensureInitialized();
    final now = DateTime.now();
    final nextExpires = now.add(ttl ?? _defaultTtl);

    final existingL1 = _l1MemoryCache[key];
    if (existingL1 != null) {
      final updated = MetadataCacheEntry(
        key: existingL1.key,
        cartridge: existingL1.cartridge,
        type: existingL1.type,
        id: existingL1.id,
        pageKey: existingL1.pageKey,
        fetchedAt: now,
        expiresAt: nextExpires,
        payload: existingL1.payload,
      );
      _putInL1Cache(key, updated);
    }

    final idx = _index[key];
    if (idx != null) {
      idx.fetchedAtMs = now.millisecondsSinceEpoch;
      idx.expiresAtMs = nextExpires.millisecondsSinceEpoch;
      _scheduleIndexSave();
      return;
    }

    final file = await _fileForKey(
      cartridge: cartridge,
      type: type,
      key: key,
      createDir: false,
    );
    if (file != null && await file.exists()) {
      _index[key] = _MetadataIndexEntry(
        key: key,
        cartridge: cartridge,
        type: type,
        id: id,
        hash: _hashKey(key),
        fetchedAtMs: now.millisecondsSinceEpoch,
        expiresAtMs: nextExpires.millisecondsSinceEpoch,
      );
      _scheduleIndexSave();
    }
  }

  /// Remove a specific cache entry from memory and disk.
  Future<void> invalidateEntry({
    required String cartridge,
    required String type,
    required String id,
    String? pageKey,
  }) async {
    final key = buildKey(
      cartridge: cartridge,
      type: type,
      id: id,
      pageKey: pageKey,
    );
    _l1MemoryCache.remove(key);
    if (_index.remove(key) != null) {
      _scheduleIndexSave();
    }
    try {
      final file = await _fileForKey(
        cartridge: cartridge,
        type: type,
        key: key,
        createDir: false,
      );
      if (file != null && await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      logger.w('[Services/MetadataCache] Failed to invalidate entry', error: e);
    }
  }

  /// Invalidate all cache entries matching [cartridge], [type], and [id] across all pageKeys.
  Future<void> invalidateEntity({
    required String cartridge,
    required String type,
    required String id,
  }) async {
    final prefix = '$cartridge:$type:$id';
    _l1MemoryCache.removeWhere((k, _) => k == prefix || k.startsWith('$prefix:'));

    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null) return;

    final matches = _index.values
        .where(
          (entry) =>
              entry.cartridge == cartridge &&
              entry.type == type &&
              entry.id == id,
        )
        .toList();

    for (final entry in matches) {
      _index.remove(entry.key);
      try {
        final file = File(
          '${baseDir.path}/$cartridge/$type/${entry.hash}.json',
        );
        if (await file.exists()) {
          await file.delete();
        }
      } catch (e) {
        logger.w('[Services/MetadataCache] Failed to invalidate entity $id', error: e);
      }
    }
    if (matches.isNotEmpty) {
      _scheduleIndexSave();
    }
  }

  Future<void> writeEntry({
    required String cartridge,
    required String type,
    required String id,
    required Map<String, dynamic> payload,
    String? pageKey,
    Duration? ttl,
  }) async {
    try {
      final fetchedAt = DateTime.now();
      final expiresAt = fetchedAt.add(ttl ?? _defaultTtl);
      final key = buildKey(
        cartridge: cartridge,
        type: type,
        id: id,
        pageKey: pageKey,
      );
      final entry = MetadataCacheEntry(
        key: key,
        cartridge: cartridge,
        type: type,
        id: id,
        pageKey: pageKey,
        fetchedAt: fetchedAt,
        expiresAt: expiresAt,
        payload: payload,
      );

      _putInL1Cache(key, entry);

      final file = await _fileForKey(cartridge: cartridge, type: type, key: key);
      if (file == null) return;

      final encoded = await JsonUtils.encode(
        entry.toJson(),
        itemCountHint: _l1BypassTypes.contains(type) ? 250 : 0,
      );
      await file.writeAsString(encoded);
      _index[key] = _MetadataIndexEntry(
        key: key,
        cartridge: cartridge,
        type: type,
        id: id,
        hash: _hashKey(key),
        fetchedAtMs: fetchedAt.millisecondsSinceEpoch,
        expiresAtMs: expiresAt.millisecondsSinceEpoch,
      );
      _scheduleIndexSave();
    } catch (e) {
      logger.w('[Services/MetadataCache] Failed to write entry', error: e);
    }
  }

  void _putInL1Cache(String key, MetadataCacheEntry entry) {
    if (_l1BypassTypes.contains(entry.type)) {
      _l1MemoryCache.remove(key);
      return;
    }
    _l1MemoryCache.remove(key);
    while (_l1MemoryCache.length >= _maxL1Entries) {
      _l1MemoryCache.remove(_l1MemoryCache.keys.first);
    }
    _l1MemoryCache[key] = entry;
  }

  /// Evicts an entity from the in-memory L1 cache while preserving L2 disk cache.
  void evictL1Entity({
    String? cartridge,
    required String type,
    required String id,
  }) {
    if (cartridge != null && cartridge.isNotEmpty) {
      final prefix = '$cartridge:$type:$id';
      _l1MemoryCache.removeWhere(
        (k, _) => k == prefix || k.startsWith('$prefix:'),
      );
      return;
    }
    _l1MemoryCache.removeWhere(
      (_, entry) => entry.type == type && entry.id == id,
    );
  }

  /// Evicts an entity from both L1 memory cache and L2 disk cache.
  Future<void> evictEntity({
    String? cartridge,
    required String type,
    required String id,
    String? pageKey,
  }) async {
    evictL1Entity(cartridge: cartridge, type: type, id: id);
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return;

    Future<void> deleteForCartridge(String cartridgeName) async {
      final key = buildKey(
        cartridge: cartridgeName,
        type: type,
        id: id,
        pageKey: pageKey,
      );
      if (_index.remove(key) != null) {
        _scheduleIndexSave();
      }
      final hashed = _hashKey(key);
      final file = File('${baseDir.path}/$cartridgeName/$type/$hashed.json');
      if (await file.exists()) {
        await file.delete();
      }
    }

    try {
      if (cartridge != null && cartridge.isNotEmpty) {
        await deleteForCartridge(cartridge);
      } else {
        await for (final entity in baseDir.list(followLinks: false)) {
          if (entity is Directory) {
            final segments = entity.uri.pathSegments.where((s) => s.isNotEmpty);
            if (segments.isEmpty) continue;
            await deleteForCartridge(segments.last);
          }
        }
      }
    } catch (e) {
      logger.w('[Services/MetadataCache] Failed to evict entity', error: e);
    }
  }

  /// Calculates total size of metadata files on disk in bytes.
  Future<int> getDiskSizeBytes() async {
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return 0;

    int totalBytes = 0;
    try {
      await for (final entity in baseDir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          totalBytes += await entity.length();
        }
      }
    } catch (_) {}
    return totalBytes;
  }

  /// Prune expired entries from memory and disk using the compact index.
  Future<void> pruneExpired() async {
    _l1MemoryCache.removeWhere((_, entry) => entry.isExpired);
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final expired = _index.values
        .where((entry) => nowMs > entry.expiresAtMs)
        .toList();
    if (expired.isEmpty) return;

    for (final entry in expired) {
      _index.remove(entry.key);
      try {
        final file = File(
          '${baseDir.path}/${entry.cartridge}/${entry.type}/${entry.hash}.json',
        );
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
    _scheduleIndexSave();
  }

  /// Entry types whose cached content contains localized labels, bios, or
  /// language/market-sensitive recommendations and should be purged when the
  /// user changes app language or content region.
  static const Set<String> localizedCacheTypes = {
    'home',
    'user_home',
    'search_all',
    'artist',
    'album',
    'full_album',
    'show',
    'episode',
    'playlist',
    'full_playlist',
  };

  /// Invalidates locale-sensitive metadata cache entries from both L1 memory
  /// and L2 disk storage while preserving non-localized caches and user data.
  Future<int> invalidateLocalizedEntries() async {
    _l1MemoryCache.removeWhere(
      (_, entry) => localizedCacheTypes.contains(entry.type),
    );
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return 0;

    final toRemove = _index.values
        .where((entry) => localizedCacheTypes.contains(entry.type))
        .toList(growable: false);
    if (toRemove.isEmpty) return 0;

    var removedCount = 0;
    for (final entry in toRemove) {
      _index.remove(entry.key);
      removedCount++;
      try {
        final file = File(
          '${baseDir.path}/${entry.cartridge}/${entry.type}/${entry.hash}.json',
        );
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
    _scheduleIndexSave();
    logger.i(
      '[Services/MetadataCache] Invalidated $removedCount localized cache entries',
    );
    return removedCount;
  }

  Future<void> clearAll() async {
    _indexSaveTimer?.cancel();
    _indexSaveTimer = null;
    _indexDirty = false;
    _l1MemoryCache.clear();
    _index.clear();
    _knownDirs.clear();
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return;
    await baseDir.delete(recursive: true);
    _baseDir = null;
    _initFuture = null;
  }

  Future<void> clearCartridge(String cartridge) async {
    _l1MemoryCache.removeWhere((key, _) => key.startsWith('$cartridge:'));
    final before = _index.length;
    _index.removeWhere((_, entry) => entry.cartridge == cartridge);
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null) return;
    final prefix = '${baseDir.path}/$cartridge';
    _knownDirs.removeWhere((dir) => dir == prefix || dir.startsWith('$prefix/'));
    final cartridgeDir = Directory(prefix);
    if (await cartridgeDir.exists()) {
      await cartridgeDir.delete(recursive: true);
    }
    if (_index.length != before) {
      _scheduleIndexSave();
    } else if (_indexDirty) {
      _scheduleIndexSave();
    }
  }
}
