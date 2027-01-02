// Copyright © 2026 wizeshi

/// Lyrics cartridge facade with caching and fallback
library;

import 'dart:async' show unawaited;
import 'package:flutter/foundation.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'lyrics_source.dart';
import 'lyrics_source_manager.dart';
import 'custom_lyrics_storage.dart';

class LyricsFetchState {
  final bool isLoading;
  final LyricsResult? lyrics;
  final String? error;
  final bool hasFetched;

  const LyricsFetchState({
    required this.isLoading,
    this.lyrics,
    this.error,
    this.hasFetched = false,
  });

  const LyricsFetchState.idle() : this(isLoading: false);

  LyricsFetchState copyWith({
    bool? isLoading,
    LyricsResult? lyrics,
    String? error,
    bool? hasFetched,
  }) {
    return LyricsFetchState(
      isLoading: isLoading ?? this.isLoading,
      lyrics: lyrics ?? this.lyrics,
      error: error ?? this.error,
      hasFetched: hasFetched ?? this.hasFetched,
    );
  }
}

class LyricsCartridge extends ChangeNotifier {
  final LyricsSourceManager _sourceManager = LyricsSourceManager.instance;
  final MetadataCacheStore _cacheStore = MetadataCacheStore.instance;
  final CustomLyricsStorage _customLyricsStorage = CustomLyricsStorage.instance;
  static const String _cacheCartridge = 'lyrics_v2';
  static const String _delayCacheType = 'delay';
  static const Duration _errorRetryCooldown = Duration(seconds: 30);

  LyricsCartridge() {
    _sourceManager.initialize();
    _sourceManager.addListener(_onSourcesChanged);
    _customLyricsStorage.initialize();
  }

  void _onSourcesChanged() {
    // When cartridges reload or change, clear cached empty results so tracks can be re-queried
    final emptyKeys = _cache.entries
        .where((e) => e.value.lyrics == null)
        .map((e) => e.key)
        .toList();
    for (final k in emptyKeys) {
      _cache.remove(k);
      _cacheMetadataKey.remove(k);
    }
    _lastErrorAt.clear();
    notifyListeners();
  }

  static const int _maxCacheEntries = 75; // ~25 tracks across 3 sync modes
  static const int _maxDelayCacheEntries = 100;

  final Map<String, LyricsFetchState> _cache = {};
  final Map<String, String> _cacheMetadataKey = {};
  final Map<String, DateTime> _lastErrorAt = {};
  final Set<String> _lyricsInFlight = {};
  final Map<String, String> _inFlightMetadataKey = {};
  final Map<String, GenericSong> _pendingRefetchAfterInFlight = {};
  final Map<String, double> _delayCache = {};
  final Set<String> _delayLoading = {};

  /// Returns true when [track] looks like an unhydrated placeholder whose
  /// title/artist metadata is not ready for remote lyrics lookup yet.
  static bool isMetadataPlaceholder(GenericSong track) {
    final title = track.title.trim();
    if (title.isEmpty) return true;
    final id = track.id.trim();
    if (id.isNotEmpty && title == id) return true;
    final lowerTitle = title.toLowerCase();
    if (lowerTitle == 'unknown track' || lowerTitle == 'unknown title') {
      final hasRealArtist = track.artists.any((a) {
        final name = a.name.trim().toLowerCase();
        return name.isNotEmpty && name != 'unknown artist';
      });
      if (!hasRealArtist) return true;
    }
    return false;
  }

  static String _metadataFingerprint(GenericSong track) {
    final title = track.title.trim().toLowerCase();
    final artists = track.artists
        .map((a) => a.name.trim().toLowerCase())
        .where((n) => n.isNotEmpty)
        .join(',');
    final album = track.album?.title.trim().toLowerCase() ?? '';
    return '$title|$artists|$album|${track.durationSecs}';
  }

  LyricsFetchState? _getFromCache(String key) {
    final value = _cache.remove(key);
    if (value != null) {
      _cache[key] = value;
    }
    return value;
  }

  void _putInCache(String key, LyricsFetchState state, {String? metadataKey}) {
    _cache.remove(key);
    _cache[key] = state;
    if (metadataKey != null) {
      _cacheMetadataKey[key] = metadataKey;
    } else {
      _cacheMetadataKey.remove(key);
    }
    while (_cache.length > _maxCacheEntries) {
      final evicted = _cache.keys.first;
      _cache.remove(evicted);
      _cacheMetadataKey.remove(evicted);
    }
  }

  void _putDelayInCache(String trackId, double delay) {
    _delayCache.remove(trackId);
    _delayCache[trackId] = delay;
    while (_delayCache.length > _maxDelayCacheEntries) {
      _delayCache.remove(_delayCache.keys.first);
    }
  }

  bool get hasSources => _sourceManager.allSources.isNotEmpty;
  bool get isInitialized => _sourceManager.isInitialized;

  LyricsFetchState getState(GenericSong track, LyricsSyncMode mode) {
    if (track.isNarration || track.isEpisode) {
      return const LyricsFetchState(isLoading: false, hasFetched: true);
    }
    final key = _key(track.id, mode);
    final direct = _getFromCache(key);
    if (direct != null && direct.lyrics != null) return direct;
    if (mode == LyricsSyncMode.line) {
      final word = _getFromCache(_key(track.id, LyricsSyncMode.word));
      if (word != null && word.lyrics != null) return word;
    }
    if (isMetadataPlaceholder(track)) {
      if (_sourceManager.isInitialized && _sourceManager.allSources.isEmpty) {
        return const LyricsFetchState(isLoading: false, hasFetched: true);
      }
      return const LyricsFetchState(isLoading: true, hasFetched: false);
    }
    if (direct != null &&
        direct.lyrics == null &&
        !direct.isLoading &&
        _cacheMetadataKey[key] != _metadataFingerprint(track)) {
      return const LyricsFetchState.idle();
    }
    return direct ?? const LyricsFetchState.idle();
  }

  LyricsResult? getLyrics(GenericSong track, LyricsSyncMode mode) {
    return getState(track, mode).lyrics;
  }

  Future<void> ensureLyrics(GenericSong track, LyricsSyncMode mode) async {
    if (track.isNarration || track.isEpisode) return;
    final key = _key(track.id, mode);
    final metadataKey = _metadataFingerprint(track);
    final isPlaceholder = isMetadataPlaceholder(track);
    if (_lyricsInFlight.contains(key)) {
      if (!isPlaceholder && _inFlightMetadataKey[key] != metadataKey) {
        _pendingRefetchAfterInFlight[key] = track;
      }
      logger.d('[LyricsCartridge] Lyrics request in-flight for $key');
      return;
    }

    final current = _getFromCache(key);
    if (current?.isLoading == true) {
      logger.d('[LyricsCartridge] Lyrics request in-flight for $key');
      return;
    }

    final isStaleMiss =
        current != null &&
        current.lyrics == null &&
        !isPlaceholder &&
        _cacheMetadataKey[key] != metadataKey;
    if (isStaleMiss) {
      _cache.remove(key);
      _cacheMetadataKey.remove(key);
      _lastErrorAt.remove(key);
    } else if (current != null && current.hasFetched && current.error == null) {
      return;
    }
    final effectiveCurrent = isStaleMiss ? null : current;

    // Ensure lyrics sources are fully loaded before processing request
    if (!_sourceManager.isInitialized) {
      logger.i(
        '[LyricsCartridge] Waiting for LyricsSourceManager initialization before ensureLyrics...',
      );
      await _sourceManager.initialize();
    }

    if (_sourceManager.allSources.isEmpty) {
      _putInCache(
        key,
        const LyricsFetchState(isLoading: false, hasFetched: true),
        metadataKey: metadataKey,
      );
      notifyListeners();
      return;
    }

    logger.i(
      '[LyricsCartridge] ensureLyrics for "${track.title}" (id: ${track.id}, source: ${track.source}, mode: ${mode.name})',
    );

    _lyricsInFlight.add(key);
    _inFlightMetadataKey[key] = metadataKey;

    try {
      // 0. Check custom locally imported lyrics (highest priority)
      final customLyrics = await _customLyricsStorage.getCustomLyrics(track);
      if (customLyrics != null) {
        logger.i(
          '[LyricsCartridge] Using custom imported lyrics for "${track.title}" (${customLyrics.lines.length} lines, sync: ${customLyrics.syncMode.name})',
        );
        final state = LyricsFetchState(
          isLoading: false,
          lyrics: _normalizeResult(customLyrics, mode),
          hasFetched: true,
        );
        _putInCache(key, state, metadataKey: metadataKey);
        _putInCache(
          _key(track.id, LyricsSyncMode.word),
          LyricsFetchState(
            isLoading: false,
            lyrics: _normalizeResult(customLyrics, LyricsSyncMode.word),
            hasFetched: true,
          ),
          metadataKey: metadataKey,
        );
        _putInCache(
          _key(track.id, LyricsSyncMode.line),
          LyricsFetchState(
            isLoading: false,
            lyrics: _normalizeResult(customLyrics, LyricsSyncMode.line),
            hasFetched: true,
          ),
          metadataKey: metadataKey,
        );
        _putInCache(
          _key(track.id, LyricsSyncMode.unsynced),
          LyricsFetchState(
            isLoading: false,
            lyrics: _normalizeResult(customLyrics, LyricsSyncMode.unsynced),
            hasFetched: true,
          ),
          metadataKey: metadataKey,
        );
        notifyListeners();
        return;
      }

      final lastErrorAt = _lastErrorAt[key];
      if (lastErrorAt != null) {
        final sinceError = DateTime.now().difference(lastErrorAt);
        if (sinceError < _errorRetryCooldown) {
          logger.w(
            '[LyricsCartridge] Skipping fetch for $key: retry cooldown (${sinceError.inSeconds}s < ${_errorRetryCooldown.inSeconds}s)',
          );
          return;
        }
      }

      final cached = await _readCachedLyrics(track.id, mode);
      if (cached != null) {
        logger.i(
          '[LyricsCartridge] Cache hit for "${track.title}" (${cached.lyrics.lines.length} lines, sync: ${cached.lyrics.syncMode.name})',
        );
        _putInCache(
          key,
          LyricsFetchState(
            isLoading: false,
            lyrics: cached.lyrics,
            hasFetched: true,
          ),
          metadataKey: metadataKey,
        );
        notifyListeners();
        if (!cached.isExpired) return;
      }

      if (effectiveCurrent?.lyrics != null && cached == null) return;

      if (isPlaceholder) {
        logger.d(
          '[LyricsCartridge] Deferring remote lyrics fetch for unhydrated placeholder track ${track.id}',
        );
        return;
      }

      _putInCache(
        key,
        LyricsFetchState(
          isLoading: true,
          lyrics: effectiveCurrent?.lyrics,
          hasFetched: effectiveCurrent?.hasFetched ?? false,
        ),
        metadataKey: metadataKey,
      );
      notifyListeners();

      try {
        final result = await _fetchLyrics(track, mode);
        _putInCache(
          key,
          LyricsFetchState(
            isLoading: false,
            lyrics: result,
            hasFetched: true,
          ),
          metadataKey: metadataKey,
        );
        _lastErrorAt.remove(key);
        if (result != null) {
          logger.i(
            '[LyricsCartridge] Successfully resolved lyrics for "${track.title}" via ${result.cartridgeLabel} (${result.lines.length} lines, sync: ${result.syncMode.name})',
          );
          // Persist once under the canonical syncMode; _readCachedLyrics already checks higher modes.
          await _writeCachedLyrics(track.id, result.syncMode, result);
          if (result.isWordSynced) {
            final wordState = LyricsFetchState(
              isLoading: false,
              lyrics: result,
              hasFetched: true,
            );
            _putInCache(
              _key(track.id, LyricsSyncMode.word),
              wordState,
              metadataKey: metadataKey,
            );
            _putInCache(
              _key(track.id, LyricsSyncMode.line),
              wordState,
              metadataKey: metadataKey,
            );
          } else if (result.isLineSynced) {
            final lineState = LyricsFetchState(
              isLoading: false,
              lyrics: result,
              hasFetched: true,
            );
            _putInCache(
              _key(track.id, LyricsSyncMode.line),
              lineState,
              metadataKey: metadataKey,
            );
          }
        } else {
          logger.w(
            '[LyricsCartridge] No lyrics found across any cartridge for "${track.title}"',
          );
        }
      } catch (e, stack) {
        logger.e(
          '[LyricsCartridge] Error during _fetchLyrics for "${track.title}": $e',
          error: e,
          stackTrace: stack,
        );
        _putInCache(
          key,
          LyricsFetchState(
            isLoading: false,
            error: e.toString(),
            hasFetched: true,
          ),
          metadataKey: metadataKey,
        );
        _lastErrorAt.remove(key);
        _lastErrorAt[key] = DateTime.now();
        while (_lastErrorAt.length > 100) {
          _lastErrorAt.remove(_lastErrorAt.keys.first);
        }
      }

      notifyListeners();
    } finally {
      _lyricsInFlight.remove(key);
      _inFlightMetadataKey.remove(key);
      final pendingTrack = _pendingRefetchAfterInFlight.remove(key);
      if (pendingTrack != null && _cache[key]?.lyrics == null) {
        unawaited(ensureLyrics(pendingTrack, mode));
      }
    }
  }

  double getDelaySecondsCached(String trackId) {
    return _delayCache[trackId] ?? 0;
  }

  Future<double> getDelaySeconds(String trackId) async {
    if (_delayCache.containsKey(trackId)) {
      return _delayCache[trackId] ?? 0;
    }
    final delay = await _readCachedDelay(trackId);
    _putDelayInCache(trackId, delay);
    return delay;
  }

  Future<void> ensureDelayLoaded(String trackId) async {
    if (_delayCache.containsKey(trackId) || _delayLoading.contains(trackId)) {
      return;
    }
    _delayLoading.add(trackId);
    final delay = await _readCachedDelay(trackId);
    _putDelayInCache(trackId, delay);
    _delayLoading.remove(trackId);
    notifyListeners();
  }

  Future<void> setDelaySeconds(String trackId, double seconds) async {
    _putDelayInCache(trackId, seconds);
    notifyListeners();
    await _writeCachedDelay(trackId, seconds);
  }

  /// Whether [track] has custom imported lyrics saved locally.
  bool hasCustomLyrics(GenericSong track) {
    return _customLyricsStorage.hasCustomLyricsSync(track);
  }

  /// Imports and persists a custom TTML file for [track], immediately updating state.
  Future<LyricsResult> importCustomLyrics(
    GenericSong track,
    String ttmlContent,
  ) async {
    final result = await _customLyricsStorage.saveCustomLyrics(
      song: track,
      ttmlContent: ttmlContent,
    );

    for (final m in LyricsSyncMode.values) {
      _putInCache(
        _key(track.id, m),
        LyricsFetchState(
          isLoading: false,
          lyrics: _normalizeResult(result, m),
          hasFetched: true,
        ),
      );
    }
    _lastErrorAt.remove(_key(track.id, LyricsSyncMode.word));
    _lastErrorAt.remove(_key(track.id, LyricsSyncMode.line));
    _lastErrorAt.remove(_key(track.id, LyricsSyncMode.unsynced));

    notifyListeners();
    return result;
  }

  /// Removes custom imported lyrics for [track] and re-fetches from online cascade.
  Future<void> removeCustomLyrics(GenericSong track) async {
    await _customLyricsStorage.removeCustomLyrics(track);
    for (final m in LyricsSyncMode.values) {
      final k = _key(track.id, m);
      _cache.remove(k);
      _cacheMetadataKey.remove(k);
      _lastErrorAt.remove(k);
    }
    notifyListeners();
    await ensureLyrics(track, LyricsSyncMode.word);
  }

  Future<LyricsResult?> _fetchLyrics(
    GenericSong track,
    LyricsSyncMode mode,
  ) async {
    if (!_sourceManager.isInitialized) {
      await _sourceManager.initialize();
    }
    logger.i(
      '[LyricsCartridge] Cascade started for "${track.title}" (mode: ${mode.name}). Registered sources (${_sourceManager.allSources.length}): ${_sourceManager.allSources.map((s) => "${s.name}[${s.id},prio=${s.priority}]").join(", ")}',
    );

    final customOrder = await PreferencesProvider.getCartridgeOrderStatic('lyrics');


    // Map to stash results returned by cartridges across tiers to avoid redundant network calls.
    // E.g., if a cartridge asked for word mode returns line-synced lyrics, we stash it here.
    final Map<String, LyricsResult> sessionResults = {};
    final Set<String> failedSources = {};

    Future<LyricsResult?> fetchFromSource(
      LyricsSource source,
      LyricsSyncMode targetMode,
    ) async {
      if (failedSources.contains(source.id)) {
        logger.d('[LyricsCartridge] Skipping previously failed source: ${source.id}');
        return null;
      }

      // Check if cartridge is enabled in preferences
      final isEnabled = await PreferencesProvider.isCartridgeEnabledStatic(
        source.id,
        type: 'lyrics',
      );
      if (!isEnabled) {
        logger.i('[LyricsCartridge] Source ${source.name} (${source.id}) is DISABLED in preferences');
        return null;
      }

      logger.i(
        '[LyricsCartridge] -> Fetching from ${source.name} (${source.id}) for mode: ${targetMode.name}...',
      );

      try {
        final result = await _sourceManager.fetchWithSource(
          sourceId: source.id,
          song: track,
          mode: targetMode,
        );
        if (result != null && result.lines.isNotEmpty) {
          logger.i(
            '[LyricsCartridge] <- ${source.name} (${source.id}) SUCCESS: ${result.lines.length} lines (sync: ${result.syncMode.name})',
          );
          sessionResults[source.id] = result;
          return result;
        } else {
          logger.w(
            '[LyricsCartridge] <- ${source.name} (${source.id}) returned no lyrics',
          );
          failedSources.add(source.id);
          return null;
        }
      } catch (e, stack) {
        logger.e(
          '[LyricsCartridge] <- ${source.name} (${source.id}) threw error: $e',
          error: e,
          stackTrace: stack,
        );
        failedSources.add(source.id);
        return null;
      }
    }

    // ------------------------------------------------------------------------
    // TIER 1: Word-synced cascade (all sources supporting word sync by priority)
    // ------------------------------------------------------------------------
    final wordSources = _sourceManager.getOrderedSourcesForMode(
      LyricsSyncMode.word,
      null,
      customOrder,
    );
    logger.i(
      '[LyricsCartridge] Tier 1 (Word sync) sources: ${wordSources.map((s) => "${s.name}(${s.priority})").join(", ")}',
    );
    for (final source in wordSources) {
      final result = await fetchFromSource(source, LyricsSyncMode.word);
      if (result != null && result.isWordSynced) {
        logger.i(
          '[LyricsCartridge] Tier 1 hit: Word-synced from ${result.cartridgeLabel} (priority: ${source.priority})',
        );
        return _normalizeResult(result, mode);
      }
      // If result was line-synced or unsynced, it is stashed in sessionResults
      // so Tier 2 or 3 will pick it up without an extra HTTP call!
    }

    // ------------------------------------------------------------------------
    // TIER 2: Line-synced cascade (all sources supporting line sync by priority)
    // ------------------------------------------------------------------------
    final lineSources = _sourceManager.getOrderedSourcesForMode(
      LyricsSyncMode.line,
      null,
      customOrder,
    );
    logger.i(
      '[LyricsCartridge] Tier 2 (Line sync) sources: ${lineSources.map((s) => "${s.name}(${s.priority})").join(", ")}',
    );
    for (final source in lineSources) {
      LyricsResult? result = sessionResults[source.id];
      if (result == null && !failedSources.contains(source.id)) {
        result = await fetchFromSource(source, LyricsSyncMode.line);
      }

      if (result != null && result.isLineSynced) {
        logger.i(
          '[LyricsCartridge] Tier 2 hit: Line-synced from ${result.cartridgeLabel} (priority: ${source.priority})',
        );
        return _normalizeResult(result, mode);
      }
    }

    // ------------------------------------------------------------------------
    // TIER 3: Unsynced cascade (all sources supporting unsynced by priority)
    // ------------------------------------------------------------------------
    final unsyncedSources = _sourceManager.getOrderedSourcesForMode(
      LyricsSyncMode.unsynced,
      null,
      customOrder,
    );
    logger.i(
      '[LyricsCartridge] Tier 3 (Unsynced) sources: ${unsyncedSources.map((s) => "${s.name}(${s.priority})").join(", ")}',
    );
    for (final source in unsyncedSources) {
      LyricsResult? result = sessionResults[source.id];
      if (result == null && !failedSources.contains(source.id)) {
        result = await fetchFromSource(source, LyricsSyncMode.unsynced);
      }

      if (result != null && result.lines.isNotEmpty) {
        logger.i(
          '[LyricsCartridge] Tier 3 hit: Unsynced from ${result.cartridgeLabel} (priority: ${source.priority})',
        );
        return _normalizeResult(result, mode);
      }
    }

    return null;
  }

  LyricsResult _normalizeResult(LyricsResult result, LyricsSyncMode mode) {
    if (result.hasWordTiming &&
        result.syncMode != LyricsSyncMode.word &&
        mode != LyricsSyncMode.unsynced) {
      return LyricsResult(
        cartridge: result.cartridge,
        customCartridgeName: result.customCartridgeName,
        syncMode: LyricsSyncMode.word,
        attribution: result.attribution,
        lines: result.lines,
      );
    }

    if (mode == LyricsSyncMode.unsynced &&
        result.syncMode != LyricsSyncMode.unsynced) {
      return LyricsResult(
        cartridge: result.cartridge,
        customCartridgeName: result.customCartridgeName,
        syncMode: LyricsSyncMode.unsynced,
        attribution: result.attribution,
        lines: result.lines
            .map((line) => LyricsLine(content: line.content, startTimeMs: 0))
            .toList(),
      );
    }

    return result;
  }

  String _key(String trackId, LyricsSyncMode mode) => '${trackId}_${mode.name}';

  Future<_LyricsCacheResult?> _readCachedLyrics(
    String trackId,
    LyricsSyncMode mode,
  ) async {
    // 1. Direct match in cache
    final entry = await _cacheStore.readEntry(
      cartridge: _cacheCartridge,
      type: mode.name,
      id: trackId,
    );
    if (entry != null) {
      try {
        final payload = entry.payload;
        final lyrics = _lyricsFromJson(payload);
        if (lyrics != null) {
          return _LyricsCacheResult(lyrics: lyrics, isExpired: entry.isExpired);
        }
      } catch (_) {}
    }

    // 2. If requesting line or unsynced, check if higher-fidelity word cache exists
    if (mode == LyricsSyncMode.line || mode == LyricsSyncMode.unsynced) {
      final wordEntry = await _cacheStore.readEntry(
        cartridge: _cacheCartridge,
        type: LyricsSyncMode.word.name,
        id: trackId,
      );
      if (wordEntry != null) {
        try {
          final lyrics = _lyricsFromJson(wordEntry.payload);
          if (lyrics != null) {
            return _LyricsCacheResult(
              lyrics: _normalizeResult(lyrics, mode),
              isExpired: wordEntry.isExpired,
            );
          }
        } catch (_) {}
      }
    }

    // 3. If requesting unsynced, check if line cache exists
    if (mode == LyricsSyncMode.unsynced) {
      final lineEntry = await _cacheStore.readEntry(
        cartridge: _cacheCartridge,
        type: LyricsSyncMode.line.name,
        id: trackId,
      );
      if (lineEntry != null) {
        try {
          final lyrics = _lyricsFromJson(lineEntry.payload);
          if (lyrics != null) {
            return _LyricsCacheResult(
              lyrics: _normalizeResult(lyrics, mode),
              isExpired: lineEntry.isExpired,
            );
          }
        } catch (_) {}
      }
    }

    return null;
  }

  Future<void> _writeCachedLyrics(
    String trackId,
    LyricsSyncMode mode,
    LyricsResult result,
  ) async {
    await _cacheStore.writeEntry(
      cartridge: _cacheCartridge,
      type: mode.name,
      id: trackId,
      payload: _lyricsToJson(result),
    );
  }

  Map<String, dynamic> _lyricsToJson(LyricsResult result) => result.toWlfJson();

  LyricsResult? _lyricsFromJson(Map<String, dynamic> json) {
    try {
      return LyricsResult.fromWlfJson(json);
    } catch (_) {
      return null;
    }
  }

  Future<double> _readCachedDelay(String trackId) async {
    final entry = await _cacheStore.readEntry(
      cartridge: _cacheCartridge,
      type: _delayCacheType,
      id: trackId,
    );
    if (entry == null) return 0;
    final payload = entry.payload;
    final value = payload['delaySeconds'];
    if (value is num) return value.toDouble();
    return 0;
  }

  Future<void> _writeCachedDelay(String trackId, double seconds) async {
    await _cacheStore.writeEntry(
      cartridge: _cacheCartridge,
      type: _delayCacheType,
      id: trackId,
      payload: {'delaySeconds': seconds},
    );
  }

  Future<void> clearCache() async {
    _cache.clear();
    _cacheMetadataKey.clear();
    _lastErrorAt.clear();
    _lyricsInFlight.clear();
    _inFlightMetadataKey.clear();
    _pendingRefetchAfterInFlight.clear();
    _delayCache.clear();
    _delayLoading.clear();
    notifyListeners();
    await _cacheStore.clearCartridge(_cacheCartridge);
  }

  @override
  void dispose() {
    _sourceManager.removeListener(_onSourcesChanged);
    super.dispose();
  }
}

class _LyricsCacheResult {
  final LyricsResult lyrics;
  final bool isExpired;

  const _LyricsCacheResult({required this.lyrics, required this.isExpired});
}
