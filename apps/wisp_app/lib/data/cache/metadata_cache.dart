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
  final String provider;
  final String type;
  final String id;
  final String? pageKey;
  final DateTime fetchedAt;
  final DateTime expiresAt;
  final Map<String, dynamic> payload;

  MetadataCacheEntry({
    required this.key,
    required this.provider,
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
    'provider': provider,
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
      provider: json['provider'] as String,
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
    'artist',
    'home',
    'user_home',
    'library',
    'user_library',
  };

  final Map<String, MetadataCacheEntry> _l1MemoryCache = {};
  Directory? _baseDir;
  bool _initializing = false;

  Future<void> _ensureInitialized() async {
    if (_baseDir != null || _initializing) return;
    _initializing = true;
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
    } finally {
      _initializing = false;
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
    required String provider,
    required String type,
    required String id,
    String? pageKey,
  }) {
    final suffix = pageKey == null ? '' : ':$pageKey';
    return '$provider:$type:$id$suffix';
  }

  Future<File?> _fileForKey({
    required String provider,
    required String type,
    required String key,
  }) async {
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null) return null;

    final dir = Directory('${baseDir.path}/$provider/$type');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final hashed = sha1.convert(utf8.encode(key)).toString();
    return File('${dir.path}/$hashed.json');
  }

  /// Synchronous in-memory L1 cache lookup.
  MetadataCacheEntry? readL1Entry({
    required String provider,
    required String type,
    required String id,
    String? pageKey,
  }) {
    final key = buildKey(
      provider: provider,
      type: type,
      id: id,
      pageKey: pageKey,
    );
    return _l1MemoryCache[key];
  }

  Future<MetadataCacheEntry?> readEntry({
    required String provider,
    required String type,
    required String id,
    String? pageKey,
  }) async {
    final key = buildKey(
      provider: provider,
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
      final file = await _fileForKey(provider: provider, type: type, key: key);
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
    required String provider,
    required String type,
    required String id,
    String? pageKey,
    Duration? ttl,
  }) async {
    final key = buildKey(
      provider: provider,
      type: type,
      id: id,
      pageKey: pageKey,
    );
    final existing = _l1MemoryCache[key] ??
        await readEntry(
          provider: provider,
          type: type,
          id: id,
          pageKey: pageKey,
        );
    if (existing == null) return;

    final now = DateTime.now();
    final updated = MetadataCacheEntry(
      key: existing.key,
      provider: existing.provider,
      type: existing.type,
      id: existing.id,
      pageKey: existing.pageKey,
      fetchedAt: now,
      expiresAt: now.add(ttl ?? _defaultTtl),
      payload: existing.payload,
    );

    _putInL1Cache(key, updated);
    final file = await _fileForKey(provider: provider, type: type, key: key);
    if (file != null && await file.exists()) {
      try {
        await file.writeAsString(jsonEncode(updated.toJson()));
      } catch (e) {
        logger.w('[Services/MetadataCache] Failed to touch entry', error: e);
      }
    }
  }

  /// Remove a specific cache entry from memory and disk.
  Future<void> invalidateEntry({
    required String provider,
    required String type,
    required String id,
    String? pageKey,
  }) async {
    final key = buildKey(
      provider: provider,
      type: type,
      id: id,
      pageKey: pageKey,
    );
    _l1MemoryCache.remove(key);
    try {
      final file = await _fileForKey(provider: provider, type: type, key: key);
      if (file != null && await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      logger.w('[Services/MetadataCache] Failed to invalidate entry', error: e);
    }
  }

  /// Invalidate all cache entries matching [provider], [type], and [id] across all pageKeys.
  Future<void> invalidateEntity({
    required String provider,
    required String type,
    required String id,
  }) async {
    final prefix = '$provider:$type:$id';
    _l1MemoryCache.removeWhere((k, _) => k == prefix || k.startsWith('$prefix:'));

    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null) return;
    final dir = Directory('${baseDir.path}/$provider/$type');
    if (!await dir.exists()) return;

    try {
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.json')) {
          try {
            final content = await entity.readAsString();
            final json = jsonDecode(content) as Map<String, dynamic>;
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
    required String provider,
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
        provider: provider,
        type: type,
        id: id,
        pageKey: pageKey,
      );
      final entry = MetadataCacheEntry(
        key: key,
        provider: provider,
        type: type,
        id: id,
        pageKey: pageKey,
        fetchedAt: fetchedAt,
        expiresAt: expiresAt,
        payload: payload,
      );

      _putInL1Cache(key, entry);

      final file = await _fileForKey(provider: provider, type: type, key: key);
      if (file == null) return;

      await file.writeAsString(jsonEncode(entry.toJson()));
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
    String? provider,
    required String type,
    required String id,
  }) {
    if (provider != null && provider.isNotEmpty) {
      final prefix = '$provider:$type:$id';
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
    String? provider,
    required String type,
    required String id,
    String? pageKey,
  }) async {
    evictL1Entity(provider: provider, type: type, id: id);
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return;

    Future<void> deleteForProvider(String providerName) async {
      final key = buildKey(
        provider: providerName,
        type: type,
        id: id,
        pageKey: pageKey,
      );
      final hashed = sha1.convert(utf8.encode(key)).toString();
      final file = File('${baseDir.path}/$providerName/$type/$hashed.json');
      if (await file.exists()) {
        await file.delete();
      }
    }

    try {
      if (provider != null && provider.isNotEmpty) {
        await deleteForProvider(provider);
      } else {
        await for (final entity in baseDir.list(followLinks: false)) {
          if (entity is Directory) {
            final segments = entity.uri.pathSegments.where((s) => s.isNotEmpty);
            if (segments.isEmpty) continue;
            await deleteForProvider(segments.last);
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

  /// Prune expired entries from disk.
  Future<void> pruneExpired() async {
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return;

    final now = DateTime.now();
    try {
      await for (final entity in baseDir.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.json')) {
          try {
            final content = await entity.readAsString();
            final json = jsonDecode(content) as Map<String, dynamic>;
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
  }

  Future<void> clearProvider(String provider) async {
    _l1MemoryCache.removeWhere((key, _) => key.startsWith('$provider:'));
    await _ensureInitialized();
    final baseDir = _baseDir;
    if (baseDir == null || !await baseDir.exists()) return;
    final providerDir = Directory('${baseDir.path}/$provider');
    if (await providerDir.exists()) {
      await providerDir.delete(recursive: true);
    }
  }
}
