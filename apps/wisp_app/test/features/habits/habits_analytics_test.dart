// Copyright © 2026 wizeshi

import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/habits/models/habits_analytics.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/navigation/views/habits/habits_top_lists.dart';
import 'package:wisp/services/system/listening_habits_service.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';

void main() {
  TrackListeningRecord makeRecord({
    required String id,
    required DateTime at,
    String title = 'Song',
    String artist = 'Artist',
    String? album,
    List<String> genres = const [],
    int durationSecs = 180,
    bool isIngested = false,
  }) {
    return TrackListeningRecord(
      trackId: id,
      source: 'spotify',
      title: title,
      artistNames: [artist],
      artistIds: ['a_$artist'],
      albumName: album,
      albumId: album != null ? 'alb_$album' : null,
      genres: genres,
      durationSecs: durationSecs,
      completedAt: at,
      isIngested: isIngested,
    );
  }

  group('TrackListeningRecord isIngested backwards compatibility', () {
    test('defaults isIngested to false when omitted in JSON', () {
      final json = {
        'trackId': 't1',
        'source': 'spotify',
        'title': 'Legacy Track',
        'artistNames': ['Artist'],
        'artistIds': ['a1'],
        'durationSecs': 200,
        'completedAt': DateTime(2026, 12, 20).toIso8601String(),
      };
      final decoded = TrackListeningRecord.fromJson(json);
      expect(decoded.isIngested, isFalse);
      expect(decoded.toJson().containsKey('isIngested'), isFalse);
    });

    test('round-trips isIngested: true', () {
      final record = makeRecord(
        id: 't2',
        at: DateTime(2026, 12, 20),
        isIngested: true,
      );
      final encoded = record.toJson();
      expect(encoded['isIngested'], isTrue);
      expect(TrackListeningRecord.fromJson(encoded).isIngested, isTrue);
    });
  });

  group('HabitsAnalytics.compute', () {
    final now = DateTime(2026, 12, 27, 15, 30);

    test('filters out isIngested records from stats while counting DJ readiness', () {
      final history = [
        makeRecord(id: 't1', at: now.subtract(const Duration(hours: 2)), durationSecs: 200, genres: ['Rock']),
        makeRecord(id: 't1', at: now.subtract(const Duration(hours: 1)), durationSecs: 200, genres: ['Rock']),
        makeRecord(id: 't_ingested', at: now, durationSecs: 0, genres: ['Pop'], isIngested: true),
      ];

      final analytics = HabitsAnalytics.compute(
        history,
        range: HabitsTimeRange.allTime,
        now: now,
      );

      expect(analytics.totalPlays, 2);
      expect(analytics.totalDurationSecs, 400);
      expect(analytics.uniqueTracks, 1);
      expect(analytics.ingestedCount, 1);
      expect(analytics.totalRecordsForDj, 3);
      expect(analytics.topGenres.map((g) => g.genre), ['Rock']);
    });

    test('computes time-range filtering correctly', () {
      final history = [
        makeRecord(id: 'recent', at: now.subtract(const Duration(days: 2))),
        makeRecord(id: 'month', at: now.subtract(const Duration(days: 15))),
        makeRecord(id: 'year', at: DateTime(2026, 3, 10)),
        makeRecord(id: 'old', at: DateTime(2025, 5, 10)),
      ];

      expect(
        HabitsAnalytics.compute(history, range: HabitsTimeRange.last7Days, now: now).totalPlays,
        1,
      );
      expect(
        HabitsAnalytics.compute(history, range: HabitsTimeRange.last30Days, now: now).totalPlays,
        2,
      );
      expect(
        HabitsAnalytics.compute(history, range: HabitsTimeRange.thisYear, now: now).totalPlays,
        3,
      );
      expect(
        HabitsAnalytics.compute(history, range: HabitsTimeRange.allTime, now: now).totalPlays,
        4,
      );
    });

    test('computes current and best day streaks accurately', () {
      final history = [
        // Older 4-day streak
        makeRecord(id: 'a', at: DateTime(2026, 12, 1, 10)),
        makeRecord(id: 'b', at: DateTime(2026, 12, 2, 10)),
        makeRecord(id: 'c', at: DateTime(2026, 12, 3, 10)),
        makeRecord(id: 'd', at: DateTime(2026, 12, 4, 10)),
        // Current 3-day streak ending today
        makeRecord(id: 'e', at: DateTime(2026, 12, 25, 10)),
        makeRecord(id: 'f', at: DateTime(2026, 12, 26, 10)),
        makeRecord(id: 'g', at: DateTime(2026, 12, 27, 10)),
      ];

      final analytics = HabitsAnalytics.compute(history, now: now);
      expect(analytics.currentStreakDays, 3);
      expect(analytics.bestStreakDays, 4);
    });

    test('ranks top artists, tracks, albums, and genres', () {
      final history = [
        makeRecord(id: 't1', title: 'Hit', artist: 'Alpha', album: 'AlbA', at: now, genres: ['Indie', 'Rock']),
        makeRecord(id: 't1', title: 'Hit', artist: 'Alpha', album: 'AlbA', at: now, genres: ['Indie', 'Rock']),
        makeRecord(id: 't2', title: 'B-Side', artist: 'Alpha', album: 'AlbA', at: now, genres: ['Indie']),
        makeRecord(id: 't3', title: 'Other', artist: 'Beta', album: 'AlbB', at: now, genres: ['Jazz']),
      ];

      final analytics = HabitsAnalytics.compute(history, now: now);
      expect(analytics.topArtists.first.name, 'Alpha');
      expect(analytics.topArtists.first.playCount, 3);
      expect(analytics.topArtists.first.sampleTrackId, 't1');
      expect(analytics.topTracks.first.song.title, 'Hit');
      expect(analytics.topTracks.first.playCount, 2);
      expect(analytics.topAlbums.first.name, 'AlbA');
      expect(analytics.topGenres.first.genre, 'Indie');
      expect(analytics.topGenres.first.count, 3);
      expect(analytics.topGenres.first.fraction, 1.0);
    });
  });

  group('RankedArtistAvatar', () {
    setUp(() => RankedArtistAvatar.clearResolvedCacheForTesting());
    tearDown(() => RankedArtistAvatar.clearResolvedCacheForTesting());

    testWidgets('uses followed artist thumbnail over album fallback', (
      tester,
    ) async {
      final library = LibraryState();
      library.setLibrary(
        playlists: const [],
        albums: const [],
        artists: [
          GenericSimpleArtist(
            id: 'spotify:artist:a1',
            source: 'spotify',
            name: 'Alpha',
            thumbnailUrl: 'https://cdn.example.com/artist_alpha.jpg',
          ),
        ],
      );

      const ranked = HabitsRankedArtist(
        id: 'a1',
        source: 'spotify',
        name: 'Alpha',
        playCount: 5,
        totalDurationSecs: 900,
        thumbnailUrl: 'https://cdn.example.com/album_cover.jpg',
        sampleTrackId: 't1',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<LibraryState>.value(
            value: library,
            child: const Scaffold(body: RankedArtistAvatar(artist: ranked)),
          ),
        ),
      );

      final thumb = tester.widget<ArtworkThumbnail>(
        find.byType(ArtworkThumbnail),
      );
      final provider = thumb.source.toImageProvider();
      expect(provider, isA<CachedNetworkImageProvider>());
      expect(
        (provider as CachedNetworkImageProvider).url,
        'https://cdn.example.com/artist_alpha.jpg',
      );
    });

    testWidgets('falls back to album thumbnail when no providers exist', (
      tester,
    ) async {
      const ranked = HabitsRankedArtist(
        id: 'a2',
        source: 'spotify',
        name: 'Beta',
        playCount: 2,
        totalDurationSecs: 300,
        thumbnailUrl: 'https://cdn.example.com/album_beta.jpg',
        sampleTrackId: 't2',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: RankedArtistAvatar(artist: ranked)),
        ),
      );

      final thumb = tester.widget<ArtworkThumbnail>(
        find.byType(ArtworkThumbnail),
      );
      final provider = thumb.source.toImageProvider();
      expect(provider, isA<CachedNetworkImageProvider>());
      expect(
        (provider as CachedNetworkImageProvider).url,
        'https://cdn.example.com/album_beta.jpg',
      );
    });
  });

  group('ListeningHabitsService.clearHistory', () {
    test('clears history, caches, and persists empty list immediately', () async {
      final tempDir = await Directory.systemTemp.createTemp('wisp_habits_clear_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final service = ListeningHabitsService.forTesting(storageDirectory: tempDir);
      await service.initialize();

      // Seed file and re-initialize so history is non-empty.
      final storeFile = File('${tempDir.path}/listening_habits.json');
      await storeFile.writeAsString(
        '[{"trackId":"t1","source":"spotify","title":"Song","artistNames":["A"],"artistIds":["a1"],"genres":["Pop"],"durationSecs":180,"completedAt":"2026-12-27T10:00:00.000Z"}]',
      );
      final seeded = ListeningHabitsService.forTesting(storageDirectory: tempDir);
      await seeded.initialize();
      expect(seeded.history.length, 1);
      expect(seeded.allUniqueGenres, {'Pop'});

      await seeded.clearHistory();
      expect(seeded.history, isEmpty);
      expect(seeded.allUniqueGenres, isEmpty);
      expect(seeded.allUniqueArtists, isEmpty);

      final reloaded = ListeningHabitsService.forTesting(storageDirectory: tempDir);
      await reloaded.initialize();
      expect(reloaded.history, isEmpty);
    });
  });
}
