// Copyright © 2026 wizeshi

/// Generic metadata cache store with in-memory L1 cache and disk-backed JSON entries
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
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

class MetadataCacheStore {
  MetadataCacheStore._();

  static final MetadataCacheStore instance = MetadataCacheStore._();

  static const Duration _defaultTtl = Duration(days: 7);
  static const int _maxL1Entries = 40;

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

      logger.d('[Services/MetadataCache] Initialized at ${metadataDir.path}');
    } catch (e) {
      logger.e('[Services/MetadataCache] Initialization error', error: e);
    }
  }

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
  }) async {
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null) return null;

    final dir = Directory('${baseDir.path}/$cartridge/$type');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final hashed = sha1.convert(utf8.encode(key)).toString();
    return File('${dir.path}/$hashed.json');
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
      final file = await _fileForKey(cartridge: cartridge, type: type, key: key);
      if (file == null || !await file.exists()) return null;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return null;
      final jsonData =
          (await JsonUtils.decode(content)) as Map<String, dynamic>;
      final entry = MetadataCacheEntry.fromJson(jsonData);

      // Populate L1 cache
      _putInL1Cache(key, entry);
      return entry;
    } catch (e) {
      logger.w('[Services/MetadataCache] Failed to read entry', error: e);
      return null;
    }
  }

  /// Refreshes expiration date for an existing cache entry when revalidated
  /// and confirmed unchanged.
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
    final existing = _l1MemoryCache[key] ??
        await readEntry(
          cartridge: cartridge,
          type: type,
          id: id,
          pageKey: pageKey,
        );
    if (existing == null) return;

    final now = DateTime.now();
    final updated = MetadataCacheEntry(
      key: existing.key,
      cartridge: existing.cartridge,
      type: existing.type,
      id: existing.id,
      pageKey: existing.pageKey,
      fetchedAt: now,
      expiresAt: now.add(ttl ?? _defaultTtl),
      payload: existing.payload,
    );

    _putInL1Cache(key, updated);
    final file = await _fileForKey(cartridge: cartridge, type: type, key: key);
    if (file != null && await file.exists()) {
      try {
        final encoded = await JsonUtils.encode(
          updated.toJson(),
          itemCountHint: _l1BypassTypes.contains(type) ? 250 : 0,
        );
        await file.writeAsString(encoded);
      } catch (e) {
        logger.w('[Services/MetadataCache] Failed to touch entry', error: e);
      }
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
    try {
      final file = await _fileForKey(cartridge: cartridge, type: type, key: key);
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
    final dir = Directory('${baseDir.path}/$cartridge/$type');
    if (!await dir.exists()) return;

    try {
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.json')) {
          try {
            final content = await entity.readAsString();
            final json = (await JsonUtils.decode(content)) as Map<String, dynamic>;
            if (json['id'] == id) {
              await entity.delete();
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      logger.w('[Services/MetadataCache] Failed to invalidate entity $id', error: e);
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
      final hashed = sha1.convert(utf8.encode(key)).toString();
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

  /// Prune expired entries from memory and disk.
  Future<void> pruneExpired() async {
    _l1MemoryCache.removeWhere((_, entry) => entry.isExpired);
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return;

    final now = DateTime.now();
    try {
      await for (final entity in baseDir.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.json')) {
          try {
            final content = await entity.readAsString();
            final json = (await JsonUtils.decode(content)) as Map<String, dynamic>;
            final expiresAt = DateTime.parse(json['expiresAt'] as String);
            if (now.isAfter(expiresAt)) {
              await entity.delete();
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  @visibleForTesting
  Future<void> clearAll() async {
    _l1MemoryCache.clear();
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return;
    await baseDir.delete(recursive: true);
    _baseDir = null;
    _initFuture = null;
  }

  Future<void> clearCartridge(String cartridge) async {
    _l1MemoryCache.removeWhere((key, _) => key.startsWith('$cartridge:'));
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return;
    final cartridgeDir = Directory('${baseDir.path}/$cartridge');
    if (await cartridgeDir.exists()) {
      await cartridgeDir.delete(recursive: true);
    }
  }
}
