// Copyright © 2026 wizeshi

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/services/system/listening_habits_service.dart';

enum HabitsTimeRange {
  last7Days('7D', 'Last 7 days'),
  last30Days('30D', 'Last 30 days'),
  thisYear('Year', 'This year'),
  allTime('All', 'All time');

  final String shortLabel;
  final String fullLabel;
  const HabitsTimeRange(this.shortLabel, this.fullLabel);
}

class HabitsRankedArtist {
  final String id;
  final String source;
  final String name;
  final int playCount;
  final int totalDurationSecs;
  final String? thumbnailUrl;
  final String? sampleTrackId;

  const HabitsRankedArtist({
    required this.id,
    required this.source,
    required this.name,
    required this.playCount,
    required this.totalDurationSecs,
    this.thumbnailUrl,
    this.sampleTrackId,
  });
}

class HabitsRankedTrack {
  final GenericSong song;
  final int playCount;
  final DateTime lastPlayedAt;

  const HabitsRankedTrack({
    required this.song,
    required this.playCount,
    required this.lastPlayedAt,
  });
}

class HabitsRankedAlbum {
  final String id;
  final String source;
  final String name;
  final String artistName;
  final int playCount;
  final String? thumbnailUrl;

  const HabitsRankedAlbum({
    required this.id,
    required this.source,
    required this.name,
    required this.artistName,
    required this.playCount,
    this.thumbnailUrl,
  });
}

class HabitsRankedGenre {
  final String genre;
  final int count;
  final double fraction;

  const HabitsRankedGenre({
    required this.genre,
    required this.count,
    required this.fraction,
  });
}

/// Immutable snapshot of listening habits analytics for a selected time range.
class HabitsAnalytics {
  static const int djRequiredTracks = 15;

  final HabitsTimeRange range;
  final int totalPlays;
  final int totalDurationSecs;
  final int uniqueTracks;
  final int uniqueArtists;
  final int currentStreakDays;
  final int bestStreakDays;
  final int totalRecordsForDj;
  final int ingestedCount;
  final List<HabitsRankedArtist> topArtists;
  final List<HabitsRankedTrack> topTracks;
  final List<HabitsRankedAlbum> topAlbums;
  final List<HabitsRankedGenre> topGenres;
  /// Index 0 = Monday .. 6 = Sunday.
  final List<int> playsByWeekday;
  /// Index 0..23 = hour of day (local time).
  final List<int> playsByHour;
  final List<TrackListeningRecord> recentPlays;

  const HabitsAnalytics({
    required this.range,
    required this.totalPlays,
    required this.totalDurationSecs,
    required this.uniqueTracks,
    required this.uniqueArtists,
    required this.currentStreakDays,
    required this.bestStreakDays,
    required this.totalRecordsForDj,
    required this.ingestedCount,
    required this.topArtists,
    required this.topTracks,
    required this.topAlbums,
    required this.topGenres,
    required this.playsByWeekday,
    required this.playsByHour,
    required this.recentPlays,
  });

  bool get isEmpty => totalPlays == 0;
  bool get isDjReady => totalRecordsForDj >= djRequiredTracks;

  static GenericSong songFromRecord(TrackListeningRecord record) {
    final artists = <GenericSimpleArtist>[];
    for (var i = 0; i < record.artistNames.length; i++) {
      artists.add(
        GenericSimpleArtist(
          id: i < record.artistIds.length ? record.artistIds[i] : '',
          source: record.source,
          name: record.artistNames[i],
          thumbnailUrl: '',
        ),
      );
    }
    return GenericSong(
      id: record.trackId,
      source: record.source,
      title: record.title,
      artists: artists,
      thumbnailUrl: record.thumbnailUrl ?? '',
      explicit: false,
      durationSecs: record.durationSecs,
      album: (record.albumName != null && record.albumName!.isNotEmpty)
          ? GenericSimpleAlbum(
              id: record.albumId ?? '',
              source: record.source,
              title: record.albumName!,
              thumbnailUrl: record.thumbnailUrl ?? '',
              artists: artists,
              label: '',
              releaseDate: record.releaseDate ?? DateTime(2000),
            )
          : null,
      languages: record.languages.isNotEmpty ? record.languages : null,
    );
  }

  static HabitsAnalytics compute(
    List<TrackListeningRecord> history, {
    HabitsTimeRange range = HabitsTimeRange.allTime,
    DateTime? now,
    int maxTopItems = 8,
    int maxRecentItems = 25,
  }) {
    final refNow = (now ?? DateTime.now()).toLocal();
    final cutoff = switch (range) {
      HabitsTimeRange.last7Days => refNow.subtract(const Duration(days: 7)),
      HabitsTimeRange.last30Days => refNow.subtract(const Duration(days: 30)),
      HabitsTimeRange.thisYear => DateTime(refNow.year, 1, 1),
      HabitsTimeRange.allTime => null,
    };

    final ingestedCount = history.where((r) => r.isIngested).length;
    final filtered = <TrackListeningRecord>[];
    for (final record in history) {
      if (record.isIngested) continue;
      if (cutoff != null && record.completedAt.toLocal().isBefore(cutoff)) {
        continue;
      }
      filtered.add(record);
    }

    var totalDurationSecs = 0;
    final uniqueTrackIds = <String>{};
    final uniqueArtistKeys = <String>{};
    final playsByWeekday = List<int>.filled(7, 0);
    final playsByHour = List<int>.filled(24, 0);
    final activeDays = <DateTime>{};

    final artistCounts = <String, int>{};
    final artistDuration = <String, int>{};
    final artistMeta =
        <
          String,
          ({String id, String source, String name, String? thumb, String? trackId})
        >{};

    final trackCounts = <String, int>{};
    final trackLatest = <String, TrackListeningRecord>{};

    final albumCounts = <String, int>{};
    final albumMeta =
        <String, ({String id, String source, String name, String artist, String? thumb})>{};

    final genreCounts = <String, int>{};

    for (final record in filtered) {
      final localTime = record.completedAt.toLocal();
      totalDurationSecs += record.durationSecs > 0 ? record.durationSecs : 0;
      if (record.trackId.isNotEmpty) {
        uniqueTrackIds.add(record.trackId);
      }
      playsByWeekday[localTime.weekday - 1]++;
      playsByHour[localTime.hour]++;
      activeDays.add(DateTime(localTime.year, localTime.month, localTime.day));

      // Artists
      for (var i = 0; i < record.artistNames.length; i++) {
        final name = record.artistNames[i].trim();
        if (name.isEmpty) continue;
        final id = i < record.artistIds.length ? record.artistIds[i] : '';
        final key = name.toLowerCase();
        uniqueArtistKeys.add(key);
        artistCounts[key] = (artistCounts[key] ?? 0) + 1;
        artistDuration[key] =
            (artistDuration[key] ?? 0) +
            (record.durationSecs > 0 ? record.durationSecs : 0);
        final prev = artistMeta[key];
        final recordTrackId = record.trackId.trim();
        if (prev == null) {
          artistMeta[key] = (
            id: id,
            source: record.source,
            name: name,
            thumb: record.thumbnailUrl,
            trackId: recordTrackId.isNotEmpty ? recordTrackId : null,
          );
        } else if ((prev.id.isEmpty && id.isNotEmpty) ||
            ((prev.thumb == null || prev.thumb!.isEmpty) &&
                record.thumbnailUrl != null &&
                record.thumbnailUrl!.isNotEmpty) ||
            ((prev.trackId == null || prev.trackId!.isEmpty) &&
                recordTrackId.isNotEmpty)) {
          artistMeta[key] = (
            id: prev.id.isNotEmpty ? prev.id : id,
            source: prev.source.isNotEmpty ? prev.source : record.source,
            name: prev.name,
            thumb: (prev.thumb != null && prev.thumb!.isNotEmpty)
                ? prev.thumb
                : record.thumbnailUrl,
            trackId: (prev.trackId != null && prev.trackId!.isNotEmpty)
                ? prev.trackId
                : (recordTrackId.isNotEmpty ? recordTrackId : null),
          );
        }
      }

      // Tracks
      final trackKey = record.trackId.isNotEmpty
          ? record.trackId
          : '${record.title.toLowerCase()}|${record.artistNames.join(',').toLowerCase()}';
      trackCounts[trackKey] = (trackCounts[trackKey] ?? 0) + 1;
      final existingLatest = trackLatest[trackKey];
      if (existingLatest == null ||
          record.completedAt.isAfter(existingLatest.completedAt)) {
        trackLatest[trackKey] = record;
      }

      // Albums
      final albumName = record.albumName?.trim() ?? '';
      if (albumName.isNotEmpty) {
        final albumKey = (record.albumId != null && record.albumId!.isNotEmpty)
            ? record.albumId!
            : albumName.toLowerCase();
        albumCounts[albumKey] = (albumCounts[albumKey] ?? 0) + 1;
        albumMeta.putIfAbsent(
          albumKey,
          () => (
            id: record.albumId ?? '',
            source: record.source,
            name: albumName,
            artist: record.artistNames.isNotEmpty
                ? record.artistNames.first
                : 'Unknown Artist',
            thumb: record.thumbnailUrl,
          ),
        );
      }

      // Genres
      for (final rawGenre in record.genres) {
        final g = rawGenre.trim();
        if (g.isEmpty) continue;
        genreCounts[g] = (genreCounts[g] ?? 0) + 1;
      }
    }

    // Streaks
    final sortedDays = activeDays.toList()..sort();
    var bestStreak = 0;
    var running = 0;
    DateTime? prevDay;
    for (final day in sortedDays) {
      if (prevDay != null && day.difference(prevDay).inDays == 1) {
        running++;
      } else {
        running = 1;
      }
      if (running > bestStreak) bestStreak = running;
      prevDay = day;
    }

    var currentStreak = 0;
    final today = DateTime(refNow.year, refNow.month, refNow.day);
    var cursor = activeDays.contains(today)
        ? today
        : today.subtract(const Duration(days: 1));
    while (activeDays.contains(cursor)) {
      currentStreak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    // Top artists
    final topArtists = artistCounts.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        if (cmp != 0) return cmp;
        return (artistDuration[b.key] ?? 0).compareTo(
          artistDuration[a.key] ?? 0,
        );
      });

    // Top tracks
    final topTracks = trackCounts.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        if (cmp != 0) return cmp;
        return trackLatest[b.key]!.completedAt.compareTo(
          trackLatest[a.key]!.completedAt,
        );
      });

    // Top albums
    final topAlbums = albumCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // Top genres
    final sortedGenres = genreCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final maxGenreCount = sortedGenres.isNotEmpty
        ? sortedGenres.first.value
        : 1;

    final recentPlays = filtered.reversed
        .take(maxRecentItems)
        .toList(growable: false);

    return HabitsAnalytics(
      range: range,
      totalPlays: filtered.length,
      totalDurationSecs: totalDurationSecs,
      uniqueTracks: uniqueTrackIds.length,
      uniqueArtists: uniqueArtistKeys.length,
      currentStreakDays: currentStreak,
      bestStreakDays: bestStreak,
      totalRecordsForDj: history.length,
      ingestedCount: ingestedCount,
      topArtists: topArtists
          .take(maxTopItems)
          .map((e) {
            final meta = artistMeta[e.key]!;
            return HabitsRankedArtist(
              id: meta.id,
              source: meta.source,
              name: meta.name,
              playCount: e.value,
              totalDurationSecs: artistDuration[e.key] ?? 0,
              thumbnailUrl: meta.thumb,
              sampleTrackId: meta.trackId,
            );
          })
          .toList(growable: false),
      topTracks: topTracks
          .take(maxTopItems)
          .map((e) {
            final rec = trackLatest[e.key]!;
            return HabitsRankedTrack(
              song: songFromRecord(rec),
              playCount: e.value,
              lastPlayedAt: rec.completedAt,
            );
          })
          .toList(growable: false),
      topAlbums: topAlbums
          .take(maxTopItems)
          .map((e) {
            final meta = albumMeta[e.key]!;
            return HabitsRankedAlbum(
              id: meta.id,
              source: meta.source,
              name: meta.name,
              artistName: meta.artist,
              playCount: e.value,
              thumbnailUrl: meta.thumb,
            );
          })
          .toList(growable: false),
      topGenres: sortedGenres
          .take(maxTopItems)
          .map(
            (e) => HabitsRankedGenre(
              genre: e.key,
              count: e.value,
              fraction: e.value / maxGenreCount,
            ),
          )
          .toList(growable: false),
      playsByWeekday: List.unmodifiable(playsByWeekday),
      playsByHour: List.unmodifiable(playsByHour),
      recentPlays: recentPlays,
    );
  }
}

String formatListeningDuration(int totalSecs) {
  if (totalSecs <= 0) return '0m';
  final hours = totalSecs ~/ 3600;
  final minutes = (totalSecs % 3600) ~/ 60;
  if (hours >= 24) {
    final days = hours ~/ 24;
    final remHours = hours % 24;
    return '${days}d ${remHours}h';
  }
  if (hours > 0) {
    return '${hours}h ${minutes}m';
  }
  if (minutes > 0) {
    return '${minutes}m';
  }
  return '${totalSecs}s';
}
