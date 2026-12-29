// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/cache/audio/audio_mapping_store.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

/// Successful resolution bundle linking track canonical key to active audio stream.
class AudioResolvedStream {
  final String cartridgeId;
  final String cartridgeName;
  final String mediaId;
  final AudioStreamResult stream;
  final String canonicalKey;

  AudioResolvedStream({
    required this.cartridgeId,
    required this.cartridgeName,
    required this.mediaId,
    required this.stream,
    required this.canonicalKey,
  });
}

/// Central coordinator for cascading audio track search, resolution, and caching.
class AudioResolver {
  static final AudioResolver instance = AudioResolver._();
  AudioResolver._({
    AudioMappingStore? mappingStore,
    FutureOr<List<AudioSource>> Function(PreferencesProvider?)?
    orderedSourcesResolver,
    this._isrcLookup,
  }) : _mappingStore = mappingStore ?? AudioMappingStore.instance,
       _orderedSourcesResolver =
           orderedSourcesResolver ??
           AudioSourceManager.instance.getOrderedSourcesAsync;

  @visibleForTesting
  factory AudioResolver.forTesting({
    AudioMappingStore? mappingStore,
    FutureOr<List<AudioSource>> Function(PreferencesProvider?)?
    orderedSourcesResolver,
    Future<String?> Function(String trackId)? isrcLookup,
  }) {
    return AudioResolver._(
      mappingStore: mappingStore,
      orderedSourcesResolver: orderedSourcesResolver,
      isrcLookup: isrcLookup,
    );
  }

  final AudioMappingStore _mappingStore;
  final FutureOr<List<AudioSource>> Function(PreferencesProvider?)
  _orderedSourcesResolver;
  final Future<String?> Function(String trackId)? _isrcLookup;

  final Map<String, Future<AudioResolvedStream?>> _inFlightResolutions = {};
  final LinkedHashMap<String, ({AudioResolvedStream result, DateTime expiresAt})>
  _recentResolutions = LinkedHashMap();
  static const int _maxRecentResolutions = 32;
  static const Duration _recentResolutionTtl = Duration(minutes: 2);

  /// Clears the short-lived in-memory resolution cache.
  void clearRecentResolutions() {
    _recentResolutions.clear();
  }

  /// Resolves an audio stream for [track] across registered audio cartridges.
  ///
  /// Cascade priority:
  /// 1. If a manual override mapping exists for any enabled cartridge, attempts that first.
  /// 2. If existing mapped cartridges exist in [AudioMappingStore], attempts them in priority order.
  /// 3. Searches enabled cartridges in user priority order, selecting the highest-confidence candidate.
  Future<AudioResolvedStream?> resolveTrack(
    GenericSong track, {
    PreferencesProvider? preferences,
    AudioQuality? preferredQuality,
    List<AudioSource>? orderedSources,
    bool bypassCache = false,
  }) async {
    final artistNames = track.artists.map((a) => a.name).toList();
    final canonicalKey = track.isEpisode
        ? 'episode:${track.source.trim().toLowerCase()}:${track.id}'
        : AudioMappingStore.canonicalKey(
            title: track.title,
            artists: artistNames,
          );

    final effectiveQuality =
        preferredQuality ?? preferences?.preferredAudioQuality ?? AudioQuality.auto;
    final requestKey = '$canonicalKey|${effectiveQuality.name}';

    if (!bypassCache && orderedSources == null) {
      final cached = _recentResolutions.remove(requestKey);
      if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
        _recentResolutions[requestKey] = cached;
        return cached.result;
      }
    }

    final inFlight = _inFlightResolutions[requestKey];
    if (inFlight != null && !bypassCache) {
      return inFlight;
    }

    final future = _resolveTrackInternal(
      track: track,
      artistNames: artistNames,
      canonicalKey: canonicalKey,
      effectiveQuality: effectiveQuality,
      preferences: preferences,
      providedSources: orderedSources,
    );
    _inFlightResolutions[requestKey] = future;
    try {
      final resolved = await future;
      if (resolved != null) {
        if (_recentResolutions.length >= _maxRecentResolutions) {
          _recentResolutions.remove(_recentResolutions.keys.first);
        }
        _recentResolutions[requestKey] = (
          result: resolved,
          expiresAt: DateTime.now().add(_recentResolutionTtl),
        );
      }
      return resolved;
    } finally {
      if (identical(_inFlightResolutions[requestKey], future)) {
        _inFlightResolutions.remove(requestKey);
      }
    }
  }

  Future<AudioResolvedStream?> _resolveTrackInternal({
    required GenericSong track,
    required List<String> artistNames,
    required String canonicalKey,
    required AudioQuality effectiveQuality,
    PreferencesProvider? preferences,
    List<AudioSource>? providedSources,
  }) async {
    var orderedSources =
        providedSources ?? await _orderedSourcesResolver(preferences);
    if (track.isEpisode) {
      final trackSource = track.source.trim().toLowerCase();
      orderedSources = orderedSources
          .where(
            (s) =>
                s.supportsEpisodes &&
                (trackSource.isEmpty || s.id.toLowerCase() == trackSource),
          )
          .toList();
      if (orderedSources.isEmpty) {
        logger.w(
          '[AudioResolver] No episode-capable audio cartridge matches source "${track.source}" for "${track.title}"',
        );
        return null;
      }
    }
    if (orderedSources.isEmpty) {
      logger.w('[AudioResolver] No audio cartridges currently enabled');
      return null;
    }
    logger.d(
      '[AudioResolver] Cascade order: ${orderedSources.map((s) => s.id).join(" -> ")}',
    );

    final mappings = _mappingStore.getMappings(canonicalKey);

    // 1. Check for manual overrides first
    final manualOverride = mappings.where((m) => m.manualOverride).firstOrNull;
    if (manualOverride != null) {
      final overrideSource = orderedSources
          .where((s) => s.id == manualOverride.cartridgeID)
          .firstOrNull;
      if (overrideSource != null) {
        try {
          logger.d(
            '[AudioResolver] Resolving manual override: ${overrideSource.id} (${manualOverride.mediaID})',
          );
          final stream = await overrideSource.getStreamUrl(
            manualOverride.mediaID,
            preferredQuality: effectiveQuality,
          );
          return AudioResolvedStream(
            cartridgeId: overrideSource.id,
            cartridgeName: overrideSource.name,
            mediaId: manualOverride.mediaID,
            stream: stream,
            canonicalKey: canonicalKey,
          );
        } catch (e) {
          logger.w(
            '[AudioResolver] Manual override stream failed for ${overrideSource.id}: $e',
          );
        }
      }
    }

    // Resolve ISRC lazily only if an enabled ISRC-capable source misses its cache
    String? trackIsrc;
    var isrcLookupAttempted = false;
    Future<String?> resolveIsrcIfNeeded() async {
      if (isrcLookupAttempted) return trackIsrc;
      isrcLookupAttempted = true;
      if (track.id.isEmpty) {
        return null;
      }
      try {
        final overrideLookup = _isrcLookup;
        if (overrideLookup != null) {
          trackIsrc = await overrideLookup(track.id);
        } else {
          final sourceKey = track.source.trim().toLowerCase();
          final sources = MetadataSourceManager.instance.sources;
          final metaSource = sourceKey.isNotEmpty
              ? sources[sourceKey]
              : sources.values.firstOrNull;
          if (metaSource != null) {
            trackIsrc = await metaSource.getTrackIsrc(track.id);
          }
        }
        if (trackIsrc != null && trackIsrc!.isNotEmpty) {
          logger.d('[AudioResolver] Resolved ISRC on-demand for "${track.title}": $trackIsrc');
        }
      } catch (e) {
        logger.d('[AudioResolver] On-demand ISRC lookup skipped: $e');
      }
      return trackIsrc;
    }

    // 2. Cascade through cartridges according to priority order
    for (final source in orderedSources) {
      // Check if we already have a cached mapping for this cartridge
      final existingMapping = mappings
          .where((m) => m.cartridgeID == source.id)
          .firstOrNull;

      if (existingMapping != null && existingMapping.mediaID.isNotEmpty) {
        try {
          logger.d(
            '[AudioResolver] Using cached mapping for ${source.id} (${existingMapping.mediaID})',
          );
          final stream = await source.getStreamUrl(
            existingMapping.mediaID,
            preferredQuality: effectiveQuality,
          );
          return AudioResolvedStream(
            cartridgeId: source.id,
            cartridgeName: source.name,
            mediaId: existingMapping.mediaID,
            stream: stream,
            canonicalKey: canonicalKey,
          );
        } catch (e) {
          logger.w(
            '[AudioResolver] Stream resolution failed for cached ${source.id} item: $e',
          );
          final errStr = e.toString().toLowerCase();
          if (errStr.contains('429') ||
              errStr.contains('rate-limit') ||
              errStr.contains('rate limit')) {
            logger.w(
              '[AudioResolver] Rate-limited on ${source.id}; skipping to next audio source',
            );
            continue;
          }
          if (errStr.contains('403') ||
              errStr.contains('expired') ||
              errStr.contains('unavailable')) {
            await _mappingStore.removeMapping(
              canonicalKey,
              cartridgeID: source.id,
            );
          }
          // Fall through to re-search or try next cartridge
        }
      }

      // Query the cartridge catalog
      try {
        final resolvedIsrc = (!track.isEpisode && source.supportsIsrcSearch)
            ? await resolveIsrcIfNeeded()
            : null;
        final query = AudioSearchQuery(
          title: track.title,
          artists: artistNames,
          album: track.album?.title,
          durationSecs: track.durationSecs,
          isrc: resolvedIsrc,
          trackId: track.id,
          metadataSource: track.source,
          mediaType: track.isEpisode ? 'episode' : null,
        );
        logger.d('[AudioResolver] Searching ${source.id} for "${track.title}"');
        final candidates = await source.searchAudio(query);
        if (candidates.isEmpty) continue;

        // Choose best candidate (highest score, or first)
        final bestMatch = candidates.first;
        logger.i(
          '[AudioResolver] Matched candidate on ${source.id}: ${bestMatch.title} (${bestMatch.mediaId})',
        );

        final stream = await source.getStreamUrl(
          bestMatch.mediaId,
          preferredQuality: effectiveQuality,
        );

        // Store resolution in canonical store
        await _mappingStore.setMapping(
          canonicalKey,
          AudioMappingItem(
            cartridgeID: source.id,
            mediaID: bestMatch.mediaId,
            manualOverride: false,
          ),
        );

        return AudioResolvedStream(
          cartridgeId: source.id,
          cartridgeName: bestMatch.cartridgeName ?? source.name,
          mediaId: bestMatch.mediaId,
          stream: stream,
          canonicalKey: canonicalKey,
        );
      } catch (e) {
        logger.w('[AudioResolver] Cartridge ${source.id} resolution failed: $e');
        continue;
      }
    }

    logger.w('[AudioResolver] All audio cartridges failed for "${track.title}"');
    return null;
  }
}

