// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/utils/json.dart';
import 'package:wisp/core/utils/logger.dart';

/// Single cartridge resolution entry within a track's audio mapping list.
class AudioMappingItem {
  final String cartridgeID;
  final String mediaID;
  final bool manualOverride;
  final DateTime resolvedAt;

  AudioMappingItem({
    required this.cartridgeID,
    required this.mediaID,
    this.manualOverride = false,
    DateTime? resolvedAt,
  }) : resolvedAt = resolvedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'cartridgeID': cartridgeID,
        'mediaID': mediaID,
        'manualOverride': manualOverride,
        'resolvedAt': resolvedAt.toUtc().toIso8601String(),
      };

  factory AudioMappingItem.fromJson(Map<String, dynamic> json) {
    return AudioMappingItem(
      cartridgeID: json['cartridgeID'] as String? ?? 'youtube',
      mediaID: json['mediaID'] as String? ?? '',
      manualOverride: json['manualOverride'] as bool? ?? false,
      resolvedAt: json['resolvedAt'] != null
          ? DateTime.tryParse(json['resolvedAt'] as String)?.toUtc() ??
              DateTime.now().toUtc()
          : DateTime.now().toUtc(),
    );
  }
}

/// Standalone persistent store for canonical track metadata -> cartridge audio media IDs.
///
/// Keys are canonical, alphabetically-sorted lowercase word tokens extracted from track
/// title and artist list (e.g. "Let It Happen - Tame Impala" -> "happen_impala_it_let_tame").
/// This ensures that even if two different metadata cartridges (Spotify, local files, etc.)
/// query the same track, the audio resolution is preserved without re-querying.
class AudioMappingStore {
  static final AudioMappingStore instance = AudioMappingStore._();
  AudioMappingStore._();

  static const Duration _debounceDuration = Duration(milliseconds: 1000);
  static const int _maxNonManualEntries = 2000;

  final Map<String, List<AudioMappingItem>> _mappings = {};
  File? _file;
  bool _initialized = false;
  bool _isDirty = false;
  Timer? _debounceTimer;

  bool get isInitialized => _initialized;
  bool get isDirty => _isDirty;
  int get count => _mappings.length;

  @visibleForTesting
  void resetForTesting() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _mappings.clear();
    _file = null;
    _initialized = false;
    _isDirty = false;
  }

  /// Generates a normalized, canonical track key from title and artist names.
  ///
  /// Extracts alphanumeric words, lowercases them, removes duplicates, sorts them
  /// alphabetically, and joins with an underscore (`_`).
  /// Example: "Let It Happen", ["Tame Impala"] -> "happen_impala_it_let_tame".
  static final RegExp _nonAlnumRegex = RegExp(r'[^a-z0-9]+');

  static String canonicalKey({
    required String title,
    required Iterable<String> artists,
  }) {
    final tokens = <String>{};

    void addTokens(String text) {
      final words = text
          .toLowerCase()
          .split(_nonAlnumRegex)
          .where((w) => w.isNotEmpty);
      tokens.addAll(words);
    }

    addTokens(title);
    for (final artist in artists) {
      addTokens(artist);
    }

    if (tokens.isEmpty) return 'unknown';

    final sorted = tokens.toList()..sort();
    return sorted.join('_');
  }

  /// Initialize store and perform migration from legacy `youtube_mappings.json`.
  Future<void> initialize({Directory? supportDirectory}) async {
    if (_initialized) return;

    try {
      final dir = supportDirectory ?? await getApplicationSupportDirectory();
      _file = File('${dir.path}/audio_mappings.json');

      if (await _file!.exists()) {
        try {
          final content = await _file!.readAsString();
          if (content.trim().isNotEmpty) {
            final Map<String, dynamic> decoded =
                (await JsonUtils.decode(content)) as Map<String, dynamic>;
            for (final entry in decoded.entries) {
              if (entry.value is List) {
                final list = (entry.value as List)
                    .map((item) => AudioMappingItem.fromJson(
                          item as Map<String, dynamic>,
                        ))
                    .where((item) => item.mediaID.isNotEmpty)
                    .toList();
                if (list.isNotEmpty) {
                  _mappings[entry.key] = list;
                }
              }
            }
            logger.i(
              '[AudioMappingStore] Loaded ${_mappings.length} canonical mappings from disk',
            );
          }
        } catch (e) {
          logger.e('[AudioMappingStore] Failed to read audio_mappings.json', error: e);
        }
      }

      // One-time migration from legacy youtube_mappings.json & SharedPreferences
      await _migrateFromLegacyFile(dir);
      await _migrateFromLegacyPrefs();

      _initialized = true;
    } catch (e) {
      logger.e('[AudioMappingStore] Initialization error', error: e);
      _initialized = true;
    }
  }

  Future<void> _migrateFromLegacyFile(Directory dir) async {
    try {
      final legacyFile = File('${dir.path}/youtube_mappings.json');
      if (!await legacyFile.exists()) return;

      final content = await legacyFile.readAsString();
      if (content.trim().isEmpty) {
        await legacyFile.delete();
        return;
      }

      final Map<String, dynamic> decoded =
          (await JsonUtils.decode(content)) as Map<String, dynamic>;
      var migrated = 0;

      for (final entry in decoded.entries) {
        String videoId = '';
        String? title;
        bool isManual = false;
        DateTime? resolvedAt;

        if (entry.value is String) {
          videoId = entry.value as String;
        } else if (entry.value is Map) {
          final map = entry.value as Map<String, dynamic>;
          videoId = map['videoId'] as String? ?? '';
          title = map['title'] as String?;
          isManual = map['isManualOverride'] as bool? ?? false;
          if (map['resolvedAt'] != null) {
            resolvedAt = DateTime.tryParse(map['resolvedAt'] as String);
          }
        }

        if (videoId.isEmpty) continue;

        final item = AudioMappingItem(
          cartridgeID: 'youtube',
          mediaID: videoId,
          manualOverride: isManual,
          resolvedAt: resolvedAt,
        );

        // Preserve track ID key AND title-based canonical key (when available)
        // so both direct trackId lookups and canonical lookups continue hitting.
        final candidateKeys = <String>{entry.key};
        if (title != null && title.isNotEmpty) {
          candidateKeys.add(canonicalKey(title: title, artists: const []));
        }

        for (final key in candidateKeys) {
          final existing = List<AudioMappingItem>.from(_mappings[key] ?? const []);
          final hasYt = existing.any((m) => m.cartridgeID == 'youtube');
          if (!hasYt) {
            existing.add(item);
            _mappings[key] = existing;
            migrated++;
          }
        }
      }

      if (migrated > 0) {
        _isDirty = true;
        await flush();
        logger.i(
          '[AudioMappingStore] Migrated $migrated legacy mappings from youtube_mappings.json',
        );
      }

      // Retire legacy file after migration completes so startup never repeats it.
      await legacyFile.delete();
    } catch (e) {
      logger.w('[AudioMappingStore] Legacy migration skipped or failed', error: e);
    }
  }

  Future<void> _migrateFromLegacyPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyJson = prefs.getString('youtube_video_id_cache');
      if (legacyJson == null || legacyJson.trim().isEmpty) return;

      final Map<String, dynamic> legacyMap =
          (await JsonUtils.decode(legacyJson)) as Map<String, dynamic>;
      var migrated = 0;
      for (final entry in legacyMap.entries) {
        final mediaId = entry.value.toString();
        if (mediaId.isEmpty) continue;
        final existing = List<AudioMappingItem>.from(_mappings[entry.key] ?? const []);
        if (!existing.any((m) => m.cartridgeID == 'youtube')) {
          existing.add(AudioMappingItem(cartridgeID: 'youtube', mediaID: mediaId));
          _mappings[entry.key] = existing;
          migrated++;
        }
      }

      await prefs.remove('youtube_video_id_cache');
      if (migrated > 0) {
        _isDirty = true;
        await flush();
        logger.i(
          '[AudioMappingStore] Migrated $migrated legacy mappings from SharedPreferences and removed key',
        );
      }
    } catch (e) {
      logger.w('[AudioMappingStore] Legacy prefs migration skipped or failed', error: e);
    }
  }

  /// Resolves the first cached media ID for [cartridgeID], checking [canonicalKey]
  /// first and falling back to [trackId] if provided.
  String? findMediaId({
    required String cartridgeID,
    String? canonicalKey,
    String? trackId,
  }) {
    if (canonicalKey != null && canonicalKey.isNotEmpty) {
      final byCanonical = getMapping(canonicalKey, cartridgeID);
      if (byCanonical != null && byCanonical.mediaID.isNotEmpty) {
        return byCanonical.mediaID;
      }
    }
    if (trackId != null && trackId.isNotEmpty) {
      final byTrackId = getMapping(trackId, cartridgeID);
      if (byTrackId != null && byTrackId.mediaID.isNotEmpty) {
        return byTrackId.mediaID;
      }
    }
    return null;
  }

  /// Gets the resolution entry for a specific cartridge under [canonicalKey].
  AudioMappingItem? getMapping(String canonicalKey, String cartridgeID) {
    final list = _mappings[canonicalKey];
    if (list == null) return null;
    return list.where((item) => item.cartridgeID == cartridgeID).firstOrNull;
  }

  /// Gets all cartridge resolution entries for [canonicalKey].
  List<AudioMappingItem> getMappings(String canonicalKey) {
    return List.unmodifiable(_mappings[canonicalKey] ?? const <AudioMappingItem>[]);
  }

  /// Checks if any mappings exist for [canonicalKey].
  bool contains(String canonicalKey) => _mappings.containsKey(canonicalKey);

  /// Caches or updates a cartridge mapping entry under [canonicalKey].
  Future<void> setMapping(String canonicalKey, AudioMappingItem item) async {
    final list = List<AudioMappingItem>.from(_mappings[canonicalKey] ?? const []);
    final index = list.indexWhere((existing) => existing.cartridgeID == item.cartridgeID);

    if (index >= 0) {
      list[index] = item;
    } else {
      list.add(item);
    }

    _mappings.remove(canonicalKey);
    _mappings[canonicalKey] = list;
    _trimIfNeeded();
    _scheduleDebouncedFlush();
  }

  void _trimIfNeeded() {
    if (_mappings.length <= _maxNonManualEntries) return;
    final keysToRemove = <String>[];
    var nonManualCount = 0;
    for (final entry in _mappings.entries) {
      if (entry.value.any((item) => item.manualOverride)) continue;
      nonManualCount++;
    }
    if (nonManualCount <= _maxNonManualEntries) return;
    var excess = nonManualCount - _maxNonManualEntries;
    for (final entry in _mappings.entries) {
      if (excess <= 0) break;
      if (entry.value.any((item) => item.manualOverride)) continue;
      keysToRemove.add(entry.key);
      excess--;
    }
    for (final key in keysToRemove) {
      _mappings.remove(key);
    }
  }

  /// Removes a mapping for a specific cartridge, or all mappings under [canonicalKey].
  Future<void> removeMapping(String canonicalKey, {String? cartridgeID}) async {
    if (cartridgeID == null) {
      if (_mappings.remove(canonicalKey) != null) {
        _scheduleDebouncedFlush();
      }
      return;
    }

    final list = _mappings[canonicalKey];
    if (list == null) return;

    final updated = list.where((item) => item.cartridgeID != cartridgeID).toList();
    if (updated.isEmpty) {
      _mappings.remove(canonicalKey);
    } else {
      _mappings[canonicalKey] = updated;
    }
    _scheduleDebouncedFlush();
  }

  /// Clears the entire mapping store and deletes the disk cache.
  Future<void> clear() async {
    _debounceTimer?.cancel();
    _mappings.clear();
    _isDirty = false;
    try {
      if (_file != null && await _file!.exists()) {
        await _file!.delete();
      }
      logger.i('[AudioMappingStore] Cache cleared');
    } catch (e) {
      logger.e('[AudioMappingStore] Error deleting audio_mappings.json', error: e);
    }
  }

  /// Returns a snapshot of `canonicalKey -> List<AudioMappingItem>`.
  Map<String, List<AudioMappingItem>> getSnapshot() {
    return _mappings.map(
      (k, v) => MapEntry(k, List<AudioMappingItem>.unmodifiable(v)),
    );
  }

  /// Merges mappings into the cache.
  Future<void> merge(Map<String, List<AudioMappingItem>> map) async {
    if (map.isEmpty) return;
    for (final entry in map.entries) {
      final existing = List<AudioMappingItem>.from(_mappings[entry.key] ?? const []);
      for (final newItem in entry.value) {
        final idx = existing.indexWhere((e) => e.cartridgeID == newItem.cartridgeID);
        if (idx >= 0) {
          existing[idx] = newItem;
        } else {
          existing.add(newItem);
        }
      }
      _mappings[entry.key] = existing;
    }
    _scheduleDebouncedFlush();
  }

  void _scheduleDebouncedFlush() {
    _isDirty = true;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounceDuration, () {
      unawaited(flush());
    });
  }

  /// Returns a key -> mediaId snapshot for a single [cartridgeID].
  Map<String, String> getCartridgeSnapshot(String cartridgeID) {
    final snapshot = <String, String>{};
    for (final entry in _mappings.entries) {
      for (final item in entry.value) {
        if (item.cartridgeID == cartridgeID && item.mediaID.isNotEmpty) {
          snapshot[entry.key] = item.mediaID;
          break;
        }
      }
    }
    return snapshot;
  }

  /// Merges `key -> mediaId` mappings for [cartridgeID] into the cache.
  Future<void> mergeCartridgeMappings(
    String cartridgeID,
    Map<String, String> map,
  ) async {
    if (map.isEmpty) return;
    for (final entry in map.entries) {
      if (entry.value.isEmpty) continue;
      final existing = List<AudioMappingItem>.from(_mappings[entry.key] ?? const []);
      final newItem = AudioMappingItem(
        cartridgeID: cartridgeID,
        mediaID: entry.value,
      );
      final idx = existing.indexWhere((e) => e.cartridgeID == cartridgeID);
      if (idx >= 0) {
        existing[idx] = newItem;
      } else {
        existing.add(newItem);
      }
      _mappings[entry.key] = existing;
    }
    _scheduleDebouncedFlush();
  }

  /// Removes all mapping entries for [cartridgeID] and flushes to disk.
  Future<void> clearCartridge(String cartridgeID) async {
    final emptyKeys = <String>[];
    for (final entry in _mappings.entries) {
      entry.value.removeWhere((item) => item.cartridgeID == cartridgeID);
      if (entry.value.isEmpty) {
        emptyKeys.add(entry.key);
      }
    }
    for (final key in emptyKeys) {
      _mappings.remove(key);
    }
    _isDirty = true;
    await flush();
  }

  /// Flushes dirty in-memory mappings to disk atomically.
  Future<void> flush() async {
    _debounceTimer?.cancel();
    if (_file == null) return;

    try {
      final jsonMap = _mappings.map(
        (key, list) => MapEntry(key, list.map((item) => item.toJson()).toList()),
      );
      final jsonString = await JsonUtils.encode(
        jsonMap,
        itemCountHint: _mappings.length,
      );
      await _file!.writeAsString(jsonString, flush: true);
      _isDirty = false;
    } catch (e) {
      logger.e('[AudioMappingStore] Failed to write mappings to disk', error: e);
    }
  }
}
