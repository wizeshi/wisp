// Copyright © 2026 wizeshi

library;

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/dj/data/dj_constants.dart';
import 'package:wisp/services/system/listening_habits_service.dart';

/// wisp's built-in local DJ engine (tag/artist matching + similar-track queue).
class BuiltinDJEngine {
  BuiltinDJEngine._();

  static const String providerId = 'builtin';
  static const String displayName = 'wisp DJ';

  static bool isAsciiAlnum(int codeUnit) {
    return (codeUnit >= 48 && codeUnit <= 57) ||
        (codeUnit >= 65 && codeUnit <= 90) ||
        (codeUnit >= 97 && codeUnit <= 122);
  }

  static bool containsWordBounded(String haystackLower, String needleLower) {
    if (needleLower.isEmpty) return false;
    var start = 0;
    final nLen = needleLower.length;
    final hLen = haystackLower.length;
    while (true) {
      final idx = haystackLower.indexOf(needleLower, start);
      if (idx < 0) return false;
      final beforeOk = idx == 0 || !isAsciiAlnum(haystackLower.codeUnitAt(idx - 1));
      final afterIdx = idx + nLen;
      final afterOk =
          afterIdx >= hLen || !isAsciiAlnum(haystackLower.codeUnitAt(afterIdx));
      if (beforeOk && afterOk) return true;
      start = idx + 1;
    }
  }

  /// Builds up to 9 dynamic suggestion prompts from the user's listening history.
  static Map<String, String> buildDynamicSuggestions({
    ListeningHabitsService? habits,
  }) {
    final service = habits ?? ListeningHabitsService.instance;
    final freq = service.genreFrequency;

    final sortedUserGenres = freq.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final selectedGenres = <String>[];
    final seen = <String>{};

    for (final entry in sortedUserGenres) {
      final g = entry.key.trim();
      if (g.isNotEmpty && seen.add(g.toLowerCase())) {
        selectedGenres.add(g);
      }
      if (selectedGenres.length >= 9) break;
    }

    if (selectedGenres.length < 9) {
      final fallbackPool = List<String>.from(defaultFallbackGenres)..shuffle();
      for (final g in fallbackPool) {
        if (seen.add(g.toLowerCase())) {
          selectedGenres.add(g);
        }
        if (selectedGenres.length >= 9) break;
      }
    }

    final templates = List<String>.from(djSuggestionTemplates)..shuffle();
    final suggestions = <MapEntry<String, String>>[];
    for (var i = 0; i < selectedGenres.length; i++) {
      final genre = selectedGenres[i];
      final template = templates[i % templates.length];
      suggestions.add(
        MapEntry(genre.toLowerCase(), template.replaceAll('{genre}', genre)),
      );
    }

    suggestions.shuffle();
    return Map<String, String>.fromEntries(suggestions);
  }

  static String? _detectArtist(String query, ListeningHabitsService habits) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return null;

    final artists = habits.allUniqueArtists
        .map((a) => (raw: a, lower: a.toLowerCase(), words: a.split(' ').length))
        .toList();
    artists.sort((a, b) {
      if (a.words != b.words) return b.words.compareTo(a.words);
      return b.raw.length.compareTo(a.raw.length);
    });

    for (final artist in artists) {
      if (containsWordBounded(clean, artist.lower)) {
        return artist.raw;
      }
    }
    return null;
  }

  static String? _detectGenreTag(
    String query,
    Map<String, String> dynamicSuggestions,
    ListeningHabitsService habits,
  ) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return null;

    for (final entry in dynamicSuggestions.entries) {
      final suggestionLower = entry.value.toLowerCase();
      if (clean == suggestionLower || clean.contains(suggestionLower)) {
        return entry.key;
      }
    }

    if (dynamicSuggestions.containsKey(clean)) return clean;
    if (djTagKeywords.containsKey(clean)) return clean;

    final candidates = <({String keyword, String tag, int words})>[];
    for (final entry in djTagKeywords.entries) {
      for (final kw in entry.value) {
        final k = kw.trim().toLowerCase();
        if (k.isNotEmpty) {
          candidates.add((keyword: k, tag: entry.key, words: k.split(' ').length));
        }
      }
    }

    final allKnownGenres = <String>{
      ...defaultFallbackGenres,
      ...habits.allUniqueGenres,
    };
    for (final g in allKnownGenres) {
      final gLower = g.trim().toLowerCase();
      if (gLower.isNotEmpty) {
        candidates.add((
          keyword: gLower,
          tag: gLower,
          words: gLower.split(' ').length,
        ));
      }
    }

    candidates.sort((a, b) {
      if (a.words != b.words) return b.words.compareTo(a.words);
      return b.keyword.length.compareTo(a.keyword.length);
    });

    for (final candidate in candidates) {
      if (containsWordBounded(clean, candidate.keyword)) {
        return candidate.tag;
      }
    }
    return null;
  }

  static ({String? artist, String? tag}) detectIntent(
    String query, {
    required Map<String, String> dynamicSuggestions,
    ListeningHabitsService? habits,
  }) {
    final service = habits ?? ListeningHabitsService.instance;
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return (artist: null, tag: null);

    for (final entry in dynamicSuggestions.entries) {
      final suggestionLower = entry.value.toLowerCase();
      if (clean == suggestionLower || clean.contains(suggestionLower)) {
        return (artist: null, tag: entry.key);
      }
    }

    final detectedArtist = _detectArtist(query, service);
    final detectedTag = _detectGenreTag(query, dynamicSuggestions, service);

    if (detectedArtist != null) {
      if (detectedTag != null) {
        final artistGenres = service.getGenresForArtist(detectedArtist);
        final (keywords, _, _, _) = filterForTag(detectedTag);

        final artistHasGenre = artistGenres.any((ag) {
          final agClean = ag.toLowerCase().trim();
          final tagClean = detectedTag.toLowerCase().trim();
          if (agClean == tagClean ||
              agClean.contains(tagClean) ||
              tagClean.contains(agClean)) {
            return true;
          }
          return keywords.any((kw) {
            final k = kw.toLowerCase().trim();
            return agClean == k || agClean.contains(k) || k.contains(agClean);
          });
        });

        if (artistHasGenre) {
          return (artist: detectedArtist, tag: detectedTag);
        }
      }
      return (artist: detectedArtist, tag: null);
    }

    return (artist: null, tag: detectedTag);
  }

  static (
    List<String> keywords,
    List<String> requiredLanguages,
    int? minYear,
    int? maxYear,
  ) filterForTag(String tag) {
    switch (tag) {
      case 'pt_pt_rap':
        return (
          ['rap', 'hip hop', 'hip-hop', 'trap', 'tuga'],
          ['pt', 'por'],
          null,
          null,
        );
      case 'pt_pt_pop':
        return (['pop'], ['pt', 'por'], null, null);
      case 'pt_pt_fado':
        return (['fado'], ['pt', 'por'], null, null);
      case 'pt_br_samba':
        return (['samba', 'pagode'], ['pt', 'por'], null, null);
      case 'pt_br_mpb':
        return (['mpb', 'bossa nova', 'tropicalia'], ['pt', 'por'], null, null);
      case 'en_pop':
        return (['pop'], ['en', 'eng'], null, null);
      case 'en_underground':
        return (
          ['indie', 'alternative', 'underground'],
          ['en', 'eng'],
          null,
          null,
        );
      case '60s':
        return ([], [], 1960, 1969);
      case '70s':
        return ([], [], 1970, 1979);
      case '80s':
        return ([], [], 1980, 1989);
      case '90s':
        return ([], [], 1990, 1999);
      case '2000s':
        return ([], [], 2000, 2009);
      default:
        final explicit = djTagKeywords[tag];
        final keywords = <String>[tag];
        if (explicit != null) {
          keywords.addAll(explicit.map((k) => k.toLowerCase()));
        }
        return (keywords, <String>[], null, null);
    }
  }

  static String generateResponse({
    String? detectedArtist,
    String? detectedTag,
  }) {
    if (detectedArtist != null && detectedTag != null) {
      final genreTitle = detectedTag
          .split(' ')
          .map((w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : '')
          .join(' ');
      final comboResponses = [
        'Dialing into some $genreTitle from $detectedArtist! Pure vibes coming right up.',
        'Coming right up! Queueing up $genreTitle tracks by $detectedArtist.',
        'Locked in on $detectedArtist with that $genreTitle sound. Enjoy the set!',
        'Spinning some top-tier $genreTitle cuts from $detectedArtist right now.',
      ];
      return (List<String>.from(comboResponses)..shuffle()).first;
    }

    if (detectedArtist != null) {
      final artistResponses = [
        'Cueing up the best of $detectedArtist! Let\'s dive into their sound.',
        'Locked in on $detectedArtist. Dropping into their catalog and similar tracks right now.',
        'Great choice! Setting up a curated $detectedArtist session for you.',
        'Spinning $detectedArtist! Let the music take over.',
      ];
      return (List<String>.from(artistResponses)..shuffle()).first;
    }

    if (detectedTag != null) {
      if (djTagResponses.containsKey(detectedTag)) {
        final list = List<String>.from(djTagResponses[detectedTag]!)..shuffle();
        return list.first;
      }
      final genreTitle = detectedTag
          .split(' ')
          .map((w) => w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : '')
          .join(' ');
      final dynamicResponses = [
        'Setting the mood with some $genreTitle! Dialing into the best tracks for your vibe.',
        'Coming right up! Queueing up a fresh wave of $genreTitle for your session.',
        'Locked in on $genreTitle. Turning up the sound and bringing you pure tunes.',
        'You got it! Spinning some top-tier $genreTitle tracks right now.',
        'Good choice. Dropping into that $genreTitle frequency—enjoy the ride!',
      ];
      return (List<String>.from(dynamicResponses)..shuffle()).first;
    }

    return (List<String>.from(djUntaggedResponses)..shuffle()).first;
  }

  static Future<GenericSong> _ensureTrackThumbnails(
    GenericSong track,
    MetadataManager metadata,
    ListeningHabitsService habits,
  ) async {
    if (track.durationSecs > 0 &&
        track.thumbnailUrl.isNotEmpty &&
        track.album?.thumbnailUrl != null &&
        track.album!.thumbnailUrl.isNotEmpty) {
      return track;
    }
    try {
      final cleanId = track.id.contains(':')
          ? track.id.split(':').last
          : track.id;
      final info = await metadata.getTrackInfo(
        cleanId,
        source: track.source.isNotEmpty ? track.source : null,
      );
      habits.updateRecordThumbnail(
        trackId: track.id,
        thumbnailUrl: info.thumbnailUrl,
        albumThumbnailUrl: info.album?.thumbnailUrl,
        durationSecs: info.durationSecs,
      );
      return info;
    } catch (_) {
      return track;
    }
  }

  static Future<List<GenericSong>?> buildQueue({
    String? detectedTag,
    String? detectedArtist,
    required MetadataManager metadata,
    ListeningHabitsService? habits,
  }) async {
    final service = habits ?? ListeningHabitsService.instance;
    final (keywords, requiredLanguages, minYear, maxYear) = detectedTag != null
        ? filterForTag(detectedTag)
        : (<String>[], <String>[], null, null);

    final historyTracks = service.getTracksMatchingTag(
      keywords: keywords,
      requiredLanguages: requiredLanguages,
      minYear: minYear,
      maxYear: maxYear,
      artistName: detectedArtist,
    );

    GenericSong? rawSafeTrack;
    if (historyTracks.isNotEmpty) {
      final trackCounts = <String, int>{};
      for (final r in service.history) {
        trackCounts[r.trackId] = (trackCounts[r.trackId] ?? 0) + 1;
      }
      final sorted = List<GenericSong>.from(historyTracks)
        ..sort(
          (a, b) => (trackCounts[b.id] ?? 0).compareTo(trackCounts[a.id] ?? 0),
        );
      rawSafeTrack = sorted.first;
    } else {
      try {
        final queryTerm = detectedArtist != null
            ? (detectedTag != null
                  ? '$detectedArtist $detectedTag'
                  : detectedArtist)
            : (keywords.isNotEmpty ? keywords.first : (detectedTag ?? ''));
        if (queryTerm.isNotEmpty) {
          final searchResults = await metadata.search(queryTerm);
          if (searchResults.tracks.isNotEmpty) {
            rawSafeTrack = searchResults.tracks.first;
          }
        }
      } catch (_) {}
    }

    if (rawSafeTrack == null) return null;

    final safeTrack = await _ensureTrackThumbnails(rawSafeTrack, metadata, service);

    final similarTracks = <GenericSong>[];
    if (metadata.hasCapability(
      MetadataCapability.recommendations,
      source: safeTrack.source,
    )) {
      try {
        final cleanId = safeTrack.id.contains(':')
            ? safeTrack.id.split(':').last
            : safeTrack.id;
        final similar = await metadata.getSimilarTracks(
          cleanId,
          source: safeTrack.source,
        );
        if (similar != null) {
          for (final item in similar) {
            if (item.id != safeTrack.id) {
              similarTracks.add(
                GenericSong(
                  id: item.id,
                  source: item.source,
                  title: item.title,
                  artists: item.artists,
                  thumbnailUrl: item.thumbnailUrl,
                  explicit: item.explicit,
                  durationSecs: item.durationSecs,
                  album: item.album,
                ),
              );
            }
          }
        }
      } catch (_) {}
    }

    final otherHistoryRaw = historyTracks
        .where((t) => t.id != safeTrack.id)
        .toList();
    final otherHistoryTracks = await Future.wait(
      otherHistoryRaw
          .take(20)
          .map((t) => _ensureTrackThumbnails(t, metadata, service)),
    );

    final seenIds = <String>{safeTrack.id};
    final restList = <GenericSong>[];
    for (final t in [...similarTracks, ...otherHistoryTracks]) {
      if (seenIds.add(t.id)) {
        restList.add(t);
      }
    }
    restList.shuffle();

    return [safeTrack, ...restList.take(59)];
  }
}
