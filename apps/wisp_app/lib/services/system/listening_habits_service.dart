// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/core/utils/json.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/services/notifications/desktop_notification_center.dart';

/// Represents a single recorded track playback completion event.
class TrackListeningRecord {
  final String trackId;
  final String source;
  final String title;
  final List<String> artistNames;
  final List<String> artistIds;
  final String? thumbnailUrl;
  final String? albumName;
  final String? albumId;
  final DateTime? releaseDate;
  final int? releaseYear;
  final List<String> genres;
  final List<String> languages;
  final int durationSecs;
  final DateTime completedAt;
  final bool isIngested;

  TrackListeningRecord({
    required this.trackId,
    this.source = '',
    required this.title,
    required this.artistNames,
    required this.artistIds,
    this.thumbnailUrl,
    this.albumName,
    this.albumId,
    this.releaseDate,
    this.releaseYear,
    this.genres = const [],
    this.languages = const [],
    this.durationSecs = 0,
    required this.completedAt,
    this.isIngested = false,
  });

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'source': source,
        'title': title,
        'artistNames': artistNames,
        'artistIds': artistIds,
        'thumbnailUrl': thumbnailUrl,
        'albumName': albumName,
        'albumId': albumId,
        'releaseDate': releaseDate?.toIso8601String(),
        'releaseYear': releaseYear,
        'genres': genres,
        'languages': languages,
        'durationSecs': durationSecs,
        'completedAt': completedAt.toIso8601String(),
        if (isIngested) 'isIngested': true,
      };

  factory TrackListeningRecord.fromJson(Map<String, dynamic> json) {
    return TrackListeningRecord(
      trackId: json['trackId'] as String? ?? '',
      source: normalizeSource(json['source']),
      title: json['title'] as String? ?? '',
      artistNames: (json['artistNames'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      artistIds: (json['artistIds'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      thumbnailUrl: json['thumbnailUrl'] as String?,
      albumName: json['albumName'] as String?,
      albumId: json['albumId'] as String?,
      releaseDate: json['releaseDate'] != null
          ? DateTime.tryParse(json['releaseDate'] as String)
          : null,
      releaseYear: json['releaseYear'] as int?,
      genres: (json['genres'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
      languages:
          (json['languages'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      durationSecs: json['durationSecs'] as int? ??
          json['duration_secs'] as int? ??
          0,
      completedAt: json['completedAt'] != null
          ? DateTime.tryParse(json['completedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      isIngested: json['isIngested'] as bool? ?? false,
    );
  }
}

/// Service that persistently tracks listening habits when a user finishes a track.
class ListeningHabitsService extends ChangeNotifier {
  static final ListeningHabitsService instance = ListeningHabitsService._();
  ListeningHabitsService._()
      : _testingStorageDir = null,
        _trackInfoFetcher = null;

  @visibleForTesting
  ListeningHabitsService.forTesting({
    Directory? storageDirectory,
    this._trackInfoFetcher,
  })  : _testingStorageDir = storageDirectory;

  static const int maxHistoryRecords = 5000;
  static const int maxBackfillPerRun = 25;
  static const int maxTrackedBackfillIds = 2000;

  final Directory? _testingStorageDir;
  final Future<GenericSong> Function(String trackId)? _trackInfoFetcher;
  MetadataManager? _metadataManager;
  final List<TrackListeningRecord> _history = [];
  final Set<String> _backfillAttemptedIds = <String>{};
  final Set<String> _excludedTrackIds = <String>{};
  final List<_TasteIngestionBatch> _ingestionQueue = [];
  bool _isProcessingQueue = false;
  bool _isBackfilling = false;
  static int _nextNotificationId = 70000;
  bool _initialized = false;
  File? _storeFile;
  File? _backfillAttemptedFile;
  File? _excludedTracksFile;
  Future<void>? _activeSave;
  bool _pendingSave = false;
  Timer? _saveDebounceTimer;
  Timer? _backfillTimer;
  Set<String>? _cachedUniqueGenres;
  Set<String>? _cachedUniqueArtists;
  Map<String, int>? _cachedGenreFrequency;
  Map<String, Set<String>>? _artistGenresCache;

  void _invalidateAggregates() {
    _cachedUniqueGenres = null;
    _cachedUniqueArtists = null;
    _cachedGenreFrequency = null;
    _artistGenresCache = null;
  }

  List<TrackListeningRecord> get history => List.unmodifiable(_history);

  /// Clears all recorded listening history, resets cached aggregates, and
  /// immediately persists the empty history to disk.
  Future<void> clearHistory() async {
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = null;
    _history.clear();
    _invalidateAggregates();
    notifyListeners();
    await _saveHistory();
  }

  Set<String> get allUniqueGenres {
    final cached = _cachedUniqueGenres;
    if (cached != null) return cached;
    final set = <String>{};
    for (final record in _history) {
      set.addAll(record.genres);
    }
    final result = Set<String>.unmodifiable(set);
    _cachedUniqueGenres = result;
    return result;
  }

  Set<String> get allUniqueArtists {
    final cached = _cachedUniqueArtists;
    if (cached != null) return cached;
    final set = <String>{};
    for (final record in _history) {
      for (final artist in record.artistNames) {
        final trimmed = artist.trim();
        if (trimmed.isNotEmpty) {
          set.add(trimmed);
        }
      }
    }
    final result = Set<String>.unmodifiable(set);
    _cachedUniqueArtists = result;
    return result;
  }

  Set<String> getGenresForArtist(String artistName) {
    var cache = _artistGenresCache;
    if (cache == null) {
      final built = <String, Set<String>>{};
      for (final record in _history) {
        if (record.genres.isEmpty) continue;
        for (final artist in record.artistNames) {
          final key = artist.trim().toLowerCase();
          if (key.isEmpty) continue;
          final genres = built.putIfAbsent(key, () => <String>{});
          for (final genre in record.genres) {
            final trimmed = genre.trim().toLowerCase();
            if (trimmed.isNotEmpty) {
              genres.add(trimmed);
            }
          }
        }
      }
      cache = built;
      _artistGenresCache = cache;
    }
    final artistLower = artistName.trim().toLowerCase();
    return cache[artistLower] ?? const <String>{};
  }

  Map<String, int> get genreFrequency {
    final cached = _cachedGenreFrequency;
    if (cached != null) return cached;
    final map = <String, int>{};
    for (final record in _history) {
      for (final genre in record.genres) {
        map[genre] = (map[genre] ?? 0) + 1;
      }
    }
    final result = Map<String, int>.unmodifiable(map);
    _cachedGenreFrequency = result;
    return result;
  }

  /// Minimum number of completed tracks required to unlock the DJ feature.
  static const int minRequiredTracksForDJ = 15;

  /// Returns whether there is enough listening history data to provide DJ recommendations.
  bool get hasEnoughData => _history.length >= minRequiredTracksForDJ;

  /// Returns distinct [GenericSong] objects from history that match criteria.
  ///
  /// Supports:
  /// - [keywords]: genre or tag keywords (e.g. `['rap', 'hip hop']`).
  /// - [requiredLanguages]: ISO language codes or names (e.g. `['pt', 'por']`).
  /// - [minYear] / [maxYear]: decade or release period filtering (e.g. 1980..1989 for 80s).
  /// - [artistName]: optional artist name filter.
  List<GenericSong> getTracksMatchingTag({
    List<String> keywords = const [],
    List<String> requiredLanguages = const [],
    int? minYear,
    int? maxYear,
    String? artistName,
  }) {
    if (_history.isEmpty) return const [];

    final seen = <String>{};
    final result = <GenericSong>[];

    final lowerKeywords = keywords
        .map((k) => k.toLowerCase().trim())
        .where((k) => k.isNotEmpty)
        .toList();

    for (final record in _history.reversed) {
      if (seen.contains(record.trackId)) continue;

      // 0. Artist constraint (if specified)
      if (artistName != null && artistName.trim().isNotEmpty) {
        final target = artistName.trim().toLowerCase();
        final matchesArtist = record.artistNames.any(
          (a) => a.trim().toLowerCase() == target,
        );
        if (!matchesArtist) continue;
      }

      // 1. Language constraint (if specified)
      if (requiredLanguages.isNotEmpty) {
        final matchesLang = record.languages.any((l) {
          final lLower = l.toLowerCase();
          return requiredLanguages.any(
            (req) => lLower.contains(req) || req.contains(lLower),
          );
        });

        // Also check if title or genre contains explicit Portuguese marker like 'tuga'
        final matchesTextMarker = requiredLanguages.any((req) {
          if (req == 'pt' || req == 'por') {
            return record.title.toLowerCase().contains('tuga') ||
                record.genres.any((g) => g.toLowerCase().contains('tuga'));
          }
          return false;
        });

        if (!matchesLang && !matchesTextMarker) continue;
      }

      // 2. Year constraint (if specified)
      if (minYear != null && record.releaseYear != null && record.releaseYear! < minYear) {
        continue;
      }
      if (maxYear != null && record.releaseYear != null && record.releaseYear! > maxYear) {
        continue;
      }

      // 3. Keyword / genre constraint
      bool matchesKeywords = false;
      if (lowerKeywords.isEmpty) {
        matchesKeywords = true;
      } else {
        matchesKeywords = record.genres.any((g) {
          final gLower = g.toLowerCase();
          return lowerKeywords.any(
            (kw) => gLower.contains(kw) || kw.contains(gLower),
          );
        }) || lowerKeywords.any((kw) => record.title.toLowerCase().contains(kw));
      }

      // For decade or language-only filters where genres may not be tagged yet:
      if (!matchesKeywords && (minYear != null || requiredLanguages.isNotEmpty)) {
        if (record.genres.isEmpty) {
          matchesKeywords = true;
        }
      }

      if (!matchesKeywords) continue;

      seen.add(record.trackId);
      final effectiveSource = record.source.isNotEmpty
          ? record.source
          : (_metadataManager?.activeCatalogCartridge?.cartridgeId ?? '');
      result.add(
        GenericSong(
          id: record.trackId,
          source: effectiveSource,
          title: record.title,
          artists: record.artistNames
              .asMap()
              .entries
              .map(
                (e) => GenericSimpleArtist(
                  id: record.artistIds.length > e.key
                      ? record.artistIds[e.key]
                      : '',
                  source: effectiveSource,
                  name: e.value,
                  thumbnailUrl: '',
                ),
              )
              .toList(),
          thumbnailUrl: record.thumbnailUrl ?? '',
          album: record.albumName != null
              ? GenericSimpleAlbum(
                  id: record.albumId ?? '',
                  source: effectiveSource,
                  title: record.albumName!,
                  thumbnailUrl: record.thumbnailUrl ?? '',
                  artists: const [],
                  label: '',
                  releaseDate: record.releaseDate ?? DateTime(record.releaseYear ?? 2000),
                )
              : null,
          explicit: false,
          durationSecs: record.durationSecs,
        ),
      );
    }

    return List.unmodifiable(result);
  }

  void updateRecordThumbnail({
    required String trackId,
    required String thumbnailUrl,
    String? albumThumbnailUrl,
    int? durationSecs,
  }) {
    if (thumbnailUrl.isEmpty && (durationSecs == null || durationSecs <= 0)) {
      return;
    }
    bool changed = false;
    final cleanId = _cleanTrackId(trackId);

    for (int i = 0; i < _history.length; i++) {
      final r = _history[i];
      final rCleanId = _cleanTrackId(r.trackId);

      if (rCleanId == cleanId) {
        final needsThumb =
            thumbnailUrl.isNotEmpty &&
            (r.thumbnailUrl == null || r.thumbnailUrl!.isEmpty);
        final needsDuration =
            r.durationSecs == 0 && durationSecs != null && durationSecs > 0;
        if (needsThumb || needsDuration) {
          _history[i] = TrackListeningRecord(
            trackId: r.trackId,
            source: r.source,
            title: r.title,
            artistNames: r.artistNames,
            artistIds: r.artistIds,
            thumbnailUrl: needsThumb ? thumbnailUrl : r.thumbnailUrl,
            albumName: r.albumName,
            albumId: r.albumId,
            releaseDate: r.releaseDate,
            releaseYear: r.releaseYear,
            genres: r.genres,
            languages: r.languages,
            durationSecs: needsDuration ? durationSecs : r.durationSecs,
            completedAt: r.completedAt,
          );
          changed = true;
        }
      }
    }
    if (changed) {
      _invalidateAggregates();
      _scheduleSaveHistory();
    }
  }

  static bool _isNarrationTrackId(String trackId) =>
      trackId.trim().toLowerCase().startsWith('wisp:dj:');

  String _cleanTrackId(String trackId) {
    final parts = trackId.split(':');
    if (parts.length >= 3 && parts[1].toLowerCase() == 'track') {
      return parts.sublist(2).join(':');
    }
    return trackId;
  }

  void _trimHistoryIfNeeded() {
    if (_history.length > maxHistoryRecords) {
      _history.removeRange(0, _history.length - maxHistoryRecords);
    }
  }

  void _trimBackfillAttemptedIfNeeded() {
    while (_backfillAttemptedIds.length > maxTrackedBackfillIds) {
      _backfillAttemptedIds.remove(_backfillAttemptedIds.first);
    }
  }

  Future<void> _saveBackfillAttempted() async {
    final file = _backfillAttemptedFile;
    if (file == null) return;
    try {
      _trimBackfillAttemptedIfNeeded();
      await file.writeAsString(
        jsonEncode(_backfillAttemptedIds.toList(growable: false)),
        flush: true,
      );
    } catch (e) {
      logger.w('[ListeningHabits] Failed to save backfill state: $e');
    }
  }

  /// Automatically backfills missing thumbnails and duration for previously listened tracks in the background.
  Future<void> backfillMissingThumbnails() async {
    if (_isBackfilling) return;
    final metadataManager = _metadataManager;
    final fetcher = _trackInfoFetcher;
    if (metadataManager == null && fetcher == null) return;

    _isBackfilling = true;
    try {
      // Build cleanTrackId -> history indices map once (O(N)) to avoid repeated scans.
      final indexByCleanId = <String, List<int>>{};
      final candidateIds = <String>{};
      for (int i = _history.length - 1; i >= 0; i--) {
        final r = _history[i];
        if (_isNarrationTrackId(r.trackId)) continue;
        final cleanId = _cleanTrackId(r.trackId);
        if (cleanId.isEmpty) continue;
        indexByCleanId.putIfAbsent(cleanId, () => <int>[]).add(i);

        if (candidateIds.length >= maxBackfillPerRun) continue;
        final needsThumb = r.thumbnailUrl == null || r.thumbnailUrl!.isEmpty;
        final needsDuration = r.durationSecs == 0;
        if (!needsThumb && !needsDuration) continue;
        if (_backfillAttemptedIds.contains(cleanId)) continue;
        candidateIds.add(cleanId);
      }

      if (candidateIds.isEmpty) return;

      bool changed = false;
      bool attemptedChanged = false;

      for (final cleanId in candidateIds) {
        _backfillAttemptedIds.add(cleanId);
        attemptedChanged = true;
        final indices = indexByCleanId[cleanId] ?? const <int>[];
        if (indices.isEmpty) continue;
        try {
          String? recordSource;
          for (final idx in indices) {
            final src = _history[idx].source;
            if (src.isNotEmpty) {
              recordSource = src;
              break;
            }
          }
          final info = fetcher != null
              ? await fetcher(cleanId)
              : await metadataManager!.getTrackInfo(
                  cleanId,
                  source: recordSource,
                );

          for (final i in indices) {
            final r = _history[i];
            final needsThumb =
                r.thumbnailUrl == null || r.thumbnailUrl!.isEmpty;
            final needsDuration = r.durationSecs == 0;
            if (!needsThumb && !needsDuration) continue;

            final updatedThumb =
                info.thumbnailUrl.isNotEmpty ? info.thumbnailUrl : r.thumbnailUrl;
            final updatedDuration =
                info.durationSecs > 0 ? info.durationSecs : r.durationSecs;
            _history[i] = TrackListeningRecord(
              trackId: r.trackId,
              source: r.source.isNotEmpty ? r.source : info.source,
              title: r.title,
              artistNames: r.artistNames,
              artistIds: r.artistIds,
              thumbnailUrl: updatedThumb,
              albumName: r.albumName ?? info.album?.title,
              albumId: r.albumId ?? info.album?.id,
              releaseDate: r.releaseDate ?? info.album?.releaseDate,
              releaseYear: r.releaseYear ??
                  (info.album?.releaseDate != null
                      ? info.album!.releaseDate.year
                      : null),
              genres: r.genres,
              languages: r.languages.isNotEmpty
                  ? r.languages
                  : (info.languages ?? const []),
              durationSecs: updatedDuration,
              completedAt: r.completedAt,
            );
            changed = true;
          }
        } catch (e) {
          // Ignore individual fetch errors during backfill; cleanId stays marked attempted.
        }
      }

      if (attemptedChanged) {
        await _saveBackfillAttempted();
      }
      if (changed) {
        _invalidateAggregates();
        _scheduleSaveHistory();
        notifyListeners();
      }
    } finally {
      _isBackfilling = false;
    }
  }

  bool _backfillStarted = false;

  void bindMetadataManager(MetadataManager manager) {
    if (identical(_metadataManager, manager)) return;
    _metadataManager = manager;
    if (!_backfillStarted) {
      _backfillStarted = true;
      _backfillTimer?.cancel();
      _backfillTimer = Timer(const Duration(seconds: 20), () {
        unawaited(backfillMissingThumbnails());
      });
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final dir = _testingStorageDir ?? await getApplicationSupportDirectory();
      _storeFile = File('${dir.path}/listening_habits.json');
      _backfillAttemptedFile = File(
        '${dir.path}/listening_habits_backfill_attempted.json',
      );
      _excludedTracksFile = File(
        '${dir.path}/listening_habits_excluded_tracks.json',
      );

      if (await _excludedTracksFile!.exists()) {
        try {
          final excludedContent = await _excludedTracksFile!.readAsString();
          if (excludedContent.trim().isNotEmpty) {
            final excludedData = await JsonUtils.decode(excludedContent);
            if (excludedData is List) {
              _excludedTrackIds
                ..clear()
                ..addAll(
                  excludedData
                      .map((e) => _cleanTrackId(e.toString()))
                      .where((e) => e.isNotEmpty),
                );
            }
          }
        } catch (_) {}
      }

      if (await _backfillAttemptedFile!.exists()) {
        try {
          final attemptedContent = await _backfillAttemptedFile!.readAsString();
          if (attemptedContent.trim().isNotEmpty) {
            final attemptedData = await JsonUtils.decode(attemptedContent);
            if (attemptedData is List) {
              _backfillAttemptedIds
                ..clear()
                ..addAll(
                  attemptedData
                      .map((e) => e.toString())
                      .where((e) => e.isNotEmpty && !_isNarrationTrackId(e)),
                );
              _trimBackfillAttemptedIfNeeded();
            }
          }
        } catch (_) {}
      }

      if (await _storeFile!.exists()) {
        final content = await _storeFile!.readAsString();
        if (content.trim().isNotEmpty) {
          final data = await JsonUtils.decode(content);
          if (data is List) {
            _history.clear();
            var purgedNarration = 0;
            for (final item in data) {
              if (item is Map<String, dynamic>) {
                final record = TrackListeningRecord.fromJson(item);
                if (_isNarrationTrackId(record.trackId)) {
                  purgedNarration++;
                  continue;
                }
                _history.add(record);
              }
            }
            _trimHistoryIfNeeded();
            _invalidateAggregates();
            if (purgedNarration > 0) {
              logger.i(
                '[ListeningHabits] Purged $purgedNarration stale DJ narration record(s)',
              );
              await _saveHistory();
            }
          }
        }
      }
      _initialized = true;
      logger.i('[ListeningHabits] Initialized with ${_history.length} records');
    } catch (e) {
      logger.w('[ListeningHabits] Failed to load history: $e');
    }
  }

  Set<String> get excludedTrackIds => Set.unmodifiable(_excludedTrackIds);

  bool isTrackExcluded(String trackId) {
    final clean = _cleanTrackId(trackId);
    return clean.isNotEmpty && _excludedTrackIds.contains(clean);
  }

  Future<void> setTrackExcluded(String trackId, bool excluded) async {
    await initialize();
    final clean = _cleanTrackId(trackId);
    if (clean.isEmpty) return;
    final changed = excluded
        ? _excludedTrackIds.add(clean)
        : _excludedTrackIds.remove(clean);
    if (!changed) return;
    await _saveExcludedTracks();
    notifyListeners();
  }

  Future<void> syncExcludedTrackIds(Iterable<String> ids) async {
    await initialize();
    final cleaned = ids
        .map(_cleanTrackId)
        .where((id) => id.isNotEmpty)
        .toSet();
    _excludedTrackIds
      ..clear()
      ..addAll(cleaned);
    await _saveExcludedTracks();
    notifyListeners();
  }

  Future<void> _saveExcludedTracks() async {
    final file = _excludedTracksFile;
    if (file == null) return;
    try {
      await file.writeAsString(
        jsonEncode(_excludedTrackIds.toList(growable: false)),
        flush: true,
      );
    } catch (e) {
      logger.w('[ListeningHabits] Failed to save excluded tracks: $e');
    }
  }

  /// Records a completed track playback, fetching genres, languages, and release info.
  Future<void> recordTrackFinished(GenericSong track) async {
    if (track.isNarration || _isNarrationTrackId(track.id)) return;
    try {
      await initialize();

      final trackId = _cleanTrackId(track.id);
      if (_excludedTrackIds.contains(trackId)) return;
      final trackSource = track.source.isNotEmpty ? track.source : null;

      List<String> genres = const [];
      List<String> languages = track.languages ?? const [];
      DateTime? releaseDate = track.album?.releaseDate;

      final metadataManager = _metadataManager;
      if (metadataManager != null) {
        final needsInfo =
            languages.isEmpty || releaseDate == null || releaseDate.year == 0;
        final genresFuture = metadataManager
            .getTrackGenres(trackId, source: trackSource)
            .catchError((Object e) {
              logger.w(
                '[ListeningHabits] Failed to get genres for $trackId: $e',
              );
              return const <String>[];
            });
        final infoFuture = needsInfo
            ? metadataManager
                  .getTrackInfo(trackId, source: trackSource)
                  .then<GenericSong?>((v) => v)
                  .catchError((Object e) {
                    logger.w(
                      '[ListeningHabits] Failed to fetch track info for $trackId: $e',
                    );
                    return null;
                  })
            : Future<GenericSong?>.value(null);

        final results = await Future.wait<Object?>([genresFuture, infoFuture]);
        genres = (results[0] as List<String>?) ?? const [];
        final info = results[1] as GenericSong?;
        if (info != null) {
          if (info.languages != null && info.languages!.isNotEmpty) {
            languages = info.languages!;
          }
          if (info.album?.releaseDate != null &&
              info.album!.releaseDate.year != 0) {
            releaseDate = info.album!.releaseDate;
          }
        }
      }

      final releaseYear = (releaseDate != null && releaseDate.year > 0)
          ? releaseDate.year
          : null;

      final record = TrackListeningRecord(
        trackId: track.id,
        source: track.source,
        title: track.title,
        artistNames: track.artists.map((a) => a.name).toList(),
        artistIds: track.artists.map((a) => a.id).toList(),
        thumbnailUrl: track.thumbnailUrl,
        albumName: track.album?.title,
        albumId: track.album?.id,
        releaseDate: releaseDate,
        releaseYear: releaseYear,
        genres: genres,
        languages: languages,
        durationSecs: track.durationSecs,
        completedAt: DateTime.now(),
      );

      _history.add(record);
      _trimHistoryIfNeeded();
      _invalidateAggregates();
      logger.i(
        '[ListeningHabits] Track finished: "${record.title}" | '
        'Genres: ${record.genres} | '
        'Languages: ${record.languages} | '
        'Year: ${record.releaseYear}',
      );

      _scheduleSaveHistory();
      notifyListeners();
    } catch (e, st) {
      logger.e(
        '[ListeningHabits] Failed to record track finish: $e',
        error: e,
        stackTrace: st,
      );
    }
  }

  void _scheduleSaveHistory() {
    if (_storeFile == null) return;
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = Timer(const Duration(seconds: 5), () {
      _saveDebounceTimer = null;
      unawaited(_saveHistory());
    });
  }

  /// Flushes any pending debounced history write to disk immediately.
  Future<void> flush() async {
    final hadTimer = _saveDebounceTimer?.isActive ?? false;
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = null;
    if (hadTimer || _pendingSave || _activeSave != null) {
      await _saveHistory();
    }
  }

  Future<void> _saveHistory() async {
    final file = _storeFile;
    if (file == null) return;
    if (_activeSave != null) {
      _pendingSave = true;
      await _activeSave;
      return;
    }

    Future<void> runSaves() async {
      do {
        _pendingSave = false;
        try {
          final snapshot = _history
              .map((r) => r.toJson())
              .toList(growable: false);
          final jsonStr = await JsonUtils.encode(
            snapshot,
            itemCountHint: snapshot.length,
          );
          await file.writeAsString(jsonStr, flush: true);
        } catch (e) {
          logger.w('[ListeningHabits] Failed to save history: $e');
        }
      } while (_pendingSave);
    }

    final saveFuture = runSaves();
    _activeSave = saveFuture;
    try {
      await saveFuture;
    } finally {
      if (identical(_activeSave, saveFuture)) {
        _activeSave = null;
      }
    }
  }

  /// Queues a collection of tracks (from a playlist or album) to be ingested into listening habits.
  ///
  /// Requests for track metadata and genres are rate-limited (~2.8 to 3.3 per second) to prevent
  /// 429 rate limit responses, and a persistent progress item is displayed in the notification center.
  Future<void> enqueueTasteIngestion(
    List<GenericSong> tracks, {
    String? sourceTitle,
  }) async {
    if (tracks.isEmpty) return;
    await initialize();

    final seen = <String>{};
    final uniqueTracks = <GenericSong>[];
    for (final t in tracks) {
      if (t.isNarration || _isNarrationTrackId(t.id)) continue;
      final clean = _cleanTrackId(t.id);
      if (_excludedTrackIds.contains(clean)) continue;
      if (clean.isNotEmpty && seen.add(clean)) {
        uniqueTracks.add(t);
      }
    }

    if (uniqueTracks.isEmpty) return;

    final notifId = _nextNotificationId++;
    final title = (sourceTitle != null && sourceTitle.isNotEmpty)
        ? sourceTitle
        : 'playlist';

    if (!isMobilePlatform) {
      DesktopNotificationCenter.instance.showProgress(
        id: notifId,
        title: 'Adding ${uniqueTracks.length} songs to your tastes...',
        body: '0 of ${uniqueTracks.length} processed',
        progress: 0,
        maxProgress: uniqueTracks.length,
      );
    }

    _ingestionQueue.add(
      _TasteIngestionBatch(
        notificationId: notifId,
        sourceTitle: title,
        tracks: uniqueTracks,
      ),
    );

    unawaited(_processQueue());
  }

  Future<void> _processQueue() async {
    if (_isProcessingQueue) return;
    _isProcessingQueue = true;

    try {
      while (_ingestionQueue.isNotEmpty) {
        final batch = _ingestionQueue.removeAt(0);
        await _processBatch(batch);
      }
    } finally {
      _isProcessingQueue = false;
    }
  }

  Future<void> _processBatch(_TasteIngestionBatch batch) async {
    final total = batch.tracks.length;
    var processed = 0;
    var unsavedChanges = 0;
    final metadataManager = _metadataManager;

    for (final track in batch.tracks) {
      final cleanTrackId = _cleanTrackId(track.id);
      final trackSource = track.source.isNotEmpty ? track.source : null;

      // Check if already in history with genres
      final existingIndex = _history.indexWhere((r) {
        return _cleanTrackId(r.trackId) == cleanTrackId;
      });

      if (existingIndex >= 0 && _history[existingIndex].genres.isNotEmpty) {
        processed++;
        if (!isMobilePlatform && (processed % 10 == 0 || processed == total)) {
          DesktopNotificationCenter.instance.showProgress(
            id: batch.notificationId,
            title: 'Adding $total songs to your tastes...',
            body: '$processed of $total processed • ${_history[existingIndex].title}',
            progress: processed,
            maxProgress: total,
          );
        }
        continue;
      }

      GenericSong? info;
      List<String> genres = const [];

      if (metadataManager != null) {
        final infoFuture = metadataManager
            .getTrackInfo(cleanTrackId, source: trackSource)
            .then<GenericSong?>((v) => v)
            .catchError((Object e) {
              logger.w(
                '[ListeningHabits] Ingestion getTrackInfo failed for $cleanTrackId: $e',
              );
              return null;
            });
        final genresFuture = metadataManager
            .getTrackGenres(cleanTrackId, source: trackSource)
            .catchError((Object e) {
              logger.w(
                '[ListeningHabits] Ingestion getTrackGenres failed for $cleanTrackId: $e',
              );
              return const <String>[];
            });
        final results = await Future.wait<Object?>([infoFuture, genresFuture]);
        info = results[0] as GenericSong?;
        genres = (results[1] as List<String>?) ?? const [];
      }

      final resolvedTitle = (info != null && info.title.isNotEmpty) ? info.title : track.title;
      final resolvedArtists = (info != null && info.artists.isNotEmpty) ? info.artists : track.artists;
      final resolvedThumbnail = (info != null && info.thumbnailUrl.isNotEmpty)
          ? info.thumbnailUrl
          : track.thumbnailUrl;
      final resolvedAlbum = info?.album ?? track.album;
      final resolvedLanguages = (info?.languages != null && info!.languages!.isNotEmpty)
          ? info.languages!
          : (track.languages ?? const []);
      final releaseDate = resolvedAlbum?.releaseDate;
      final releaseYear = (releaseDate != null && releaseDate.year > 0)
          ? releaseDate.year
          : null;

      final record = TrackListeningRecord(
        trackId: track.id,
        source: track.source.isNotEmpty ? track.source : (info?.source ?? ''),
        title: resolvedTitle,
        artistNames: resolvedArtists.map((a) => a.name).toList(),
        artistIds: resolvedArtists.map((a) => a.id).toList(),
        thumbnailUrl: resolvedThumbnail,
        albumName: resolvedAlbum?.title,
        albumId: resolvedAlbum?.id,
        releaseDate: releaseDate,
        releaseYear: releaseYear,
        genres: genres.isNotEmpty
            ? genres
            : (existingIndex >= 0 ? _history[existingIndex].genres : const []),
        languages: resolvedLanguages,
        completedAt: DateTime.now(),
        isIngested: existingIndex >= 0 ? _history[existingIndex].isIngested : true,
      );

      if (existingIndex >= 0) {
        _history[existingIndex] = record;
      } else {
        _history.add(record);
        _trimHistoryIfNeeded();
      }
      _invalidateAggregates();
      unsavedChanges++;
      processed++;

      // Periodically schedule persist every 5 tracks
      if (unsavedChanges >= 5) {
        _scheduleSaveHistory();
        notifyListeners();
        unsavedChanges = 0;
      }

      if (!isMobilePlatform) {
        DesktopNotificationCenter.instance.showProgress(
          id: batch.notificationId,
          title: 'Adding $total songs to your tastes...',
          body: '$processed of $total processed • $resolvedTitle',
          progress: processed,
          maxProgress: total,
        );
      }

      // Rate limit delay: ~350ms (~2.8 requests/sec) to avoid 429
      await Future.delayed(const Duration(milliseconds: 350));
    }

    if (unsavedChanges > 0) {
      await _saveHistory();
      notifyListeners();
    }

    if (!isMobilePlatform) {
      DesktopNotificationCenter.instance.showComplete(
        id: batch.notificationId,
        title: 'Added $total songs to your tastes',
        body: 'Finished updating your listening habits from ${batch.sourceTitle}',
      );
    }
  }
}

class _TasteIngestionBatch {
  final int notificationId;
  final String sourceTitle;
  final List<GenericSong> tracks;

  _TasteIngestionBatch({
    required this.notificationId,
    required this.sourceTitle,
    required this.tracks,
  });
}

