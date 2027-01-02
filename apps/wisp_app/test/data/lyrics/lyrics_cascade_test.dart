// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source_manager.dart';

class _FakePathProviderPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final Directory tempDir;
  _FakePathProviderPlatform(this.tempDir);

  @override
  Future<String?> getApplicationCachePath() async => tempDir.path;

  @override
  Future<String?> getApplicationSupportPath() async => tempDir.path;

  @override
  Future<String?> getApplicationDocumentsPath() async => tempDir.path;
}

class MockLyricsSource extends LyricsSource {
  @override
  final String id;
  @override
  final String name;
  @override
  final int priority;
  @override
  final Set<LyricsSyncMode> supportedSyncModes;

  final Future<LyricsResult?> Function(GenericSong song, LyricsSyncMode mode)?
      onGetLyrics;

  MockLyricsSource({
    required this.id,
    required this.name,
    required this.priority,
    required this.supportedSyncModes,
    this.onGetLyrics,
  });

  @override
  Future<LyricsResult?> getLyrics(GenericSong song, LyricsSyncMode mode) async {
    if (onGetLyrics != null) {
      return await onGetLyrics!(song, mode);
    }
    return null;
  }
}

void main() {
  group('Lyrics Priority & Sync Cascade Tests', () {
    final testSong = GenericSong(
      id: 'test_song_1',
      title: 'Never Gonna Give You Up',
      artists: [
        GenericSimpleArtist(
          id: '1',
          name: 'Rick Astley',
          source: 'spotify',
          thumbnailUrl: '',
        ),
      ],
      source: 'spotify',
      thumbnailUrl: '',
      durationSecs: 213,
      explicit: false,
    );

    test('Sources sort strictly by priority for each sync mode', () {
      final appleMusic = MockLyricsSource(
        id: 'apple_music',
        name: 'Apple Music',
        priority: 100,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
      );
      final spotify = MockLyricsSource(
        id: 'spotify',
        name: 'Spotify',
        priority: 60,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
      );
      final betterLyrics = MockLyricsSource(
        id: 'betterlyrics',
        name: 'BetterLyrics',
        priority: 70,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
      );
      final lrclib = MockLyricsSource(
        id: 'lrclib',
        name: 'LRCLIB',
        priority: 50,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
      );

      final allSources = [betterLyrics, lrclib, appleMusic, spotify];

      List<MockLyricsSource> forMode(LyricsSyncMode mode) {
        final list = allSources
            .where((s) => s.supportedSyncModes.contains(mode))
            .toList();
        list.sort((a, b) => b.priority.compareTo(a.priority));
        return list;
      }

      // Word mode: only Apple Music (100) and BetterLyrics (70)
      final wordSources = forMode(LyricsSyncMode.word);
      expect(wordSources.map((s) => s.id).toList(), ['apple_music', 'betterlyrics']);

      // Line mode: Apple Music (100) -> BetterLyrics (70) -> Spotify (60) -> LRCLIB (50)
      final lineSources = forMode(LyricsSyncMode.line);
      expect(lineSources.map((s) => s.id).toList(), [
        'apple_music',
        'betterlyrics',
        'spotify',
        'lrclib',
      ]);

      // Unsynced mode: Apple Music (100) -> BetterLyrics (70) -> Spotify (60) -> LRCLIB (50)
      final unsyncedSources = forMode(LyricsSyncMode.unsynced);
      expect(unsyncedSources.map((s) => s.id).toList(), [
        'apple_music',
        'betterlyrics',
        'spotify',
        'lrclib',
      ]);
    });

    test(
        'Cascade Waterfall: Apple Music returns line-synced, but BetterLyrics returns word-synced -> BetterLyrics Word wins',
        () async {
      final appleMusic = MockLyricsSource(
        id: 'apple_music',
        name: 'Apple Music',
        priority: 100,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
        onGetLyrics: (song, mode) async {
          // Apple Music only has line-synced for this song
          return const LyricsResult(
            cartridge: 'custom',
            customCartridgeName: 'Apple Music',
            syncMode: LyricsSyncMode.line,
            lines: [LyricsLine(content: 'Never gonna give you up', startTimeMs: 1000)],
          );
        },
      );

      final betterLyrics = MockLyricsSource(
        id: 'betterlyrics',
        name: 'BetterLyrics',
        priority: 70,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
        onGetLyrics: (song, mode) async {
          // BetterLyrics has full word-synced!
          return const LyricsResult(
            cartridge: 'betterlyrics',
            syncMode: LyricsSyncMode.word,
            lines: [
              LyricsLine(
                content: 'Never gonna give you up',
                startTimeMs: 1000,
                words: [
                  LyricsWord(content: 'Never', startTimeMs: 1000, endTimeMs: 1200),
                  LyricsWord(content: 'gonna', startTimeMs: 1200, endTimeMs: 1400),
                  LyricsWord(content: 'give', startTimeMs: 1400, endTimeMs: 1600),
                  LyricsWord(content: 'you', startTimeMs: 1600, endTimeMs: 1700),
                  LyricsWord(content: 'up', startTimeMs: 1700, endTimeMs: 1900),
                ],
              ),
            ],
          );
        },
      );

      final spotify = MockLyricsSource(
        id: 'spotify',
        name: 'Spotify',
        priority: 60,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'spotify',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'Never gonna give you up', startTimeMs: 1000)],
        ),
      );

      final lrclib = MockLyricsSource(
        id: 'lrclib',
        name: 'LRCLIB',
        priority: 50,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'lrclib',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'Never gonna give you up', startTimeMs: 1000)],
        ),
      );

      final allSources = [appleMusic, betterLyrics, spotify, lrclib];

      // Execute cascade simulation
      final Map<String, LyricsResult> sessionResults = {};
      LyricsResult? winner;

      // Tier 1: Word-synced
      final wordSources = allSources
          .where((s) => s.supportedSyncModes.contains(LyricsSyncMode.word))
          .toList()
        ..sort((a, b) => b.priority.compareTo(a.priority));

      for (final s in wordSources) {
        final res = await s.getLyrics(testSong, LyricsSyncMode.word);
        if (res != null) {
          sessionResults[s.id] = res;
          if (res.isWordSynced) {
            winner = res;
            break;
          }
        }
      }

      expect(winner, isNotNull);
      expect(winner!.cartridge, 'betterlyrics');
      expect(winner.isWordSynced, isTrue);
      // Apple Music line-synced was stashed in sessionResults
      expect(sessionResults['apple_music']?.isLineSynced, isTrue);
    });

    test(
        'Cascade Waterfall: No word lyrics anywhere -> Apple Music line-synced wins over Spotify, BetterLyrics, and LRCLIB',
        () async {
      final appleMusic = MockLyricsSource(
        id: 'apple_music',
        name: 'Apple Music',
        priority: 100,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'custom',
          customCartridgeName: 'Apple Music',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'Apple line', startTimeMs: 1000)],
        ),
      );

      final spotify = MockLyricsSource(
        id: 'spotify',
        name: 'Spotify',
        priority: 60,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'spotify',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'Spotify line', startTimeMs: 1000)],
        ),
      );

      final betterLyrics = MockLyricsSource(
        id: 'betterlyrics',
        name: 'BetterLyrics',
        priority: 70,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'betterlyrics',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'BetterLyrics line', startTimeMs: 1000)],
        ),
      );

      final lrclib = MockLyricsSource(
        id: 'lrclib',
        name: 'LRCLIB',
        priority: 50,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'lrclib',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'LRCLIB line', startTimeMs: 1000)],
        ),
      );

      final allSources = [appleMusic, spotify, betterLyrics, lrclib];
      final Map<String, LyricsResult> sessionResults = {};
      LyricsResult? winner;

      // Tier 1: Word-synced
      final wordSources = allSources
          .where((s) => s.supportedSyncModes.contains(LyricsSyncMode.word))
          .toList()
        ..sort((a, b) => b.priority.compareTo(a.priority));

      for (final s in wordSources) {
        final res = await s.getLyrics(testSong, LyricsSyncMode.word);
        if (res != null) {
          sessionResults[s.id] = res;
          if (res.isWordSynced) {
            winner = res;
            break;
          }
        }
      }

      expect(winner, isNull); // Neither had word-synced lyrics

      // Tier 2: Line-synced
      final lineSources = allSources
          .where((s) => s.supportedSyncModes.contains(LyricsSyncMode.line))
          .toList()
        ..sort((a, b) => b.priority.compareTo(a.priority));

      for (final s in lineSources) {
        LyricsResult? res = sessionResults[s.id];
        res ??= await s.getLyrics(testSong, LyricsSyncMode.line);
        if (res != null && res.isLineSynced) {
          winner = res;
          break;
        }
      }

      expect(winner, isNotNull);
      expect(winner!.cartridgeLabel, 'Apple Music');
      expect(winner.isLineSynced, isTrue);
    });

    test(
        'Cascade Waterfall: Apple Music fails, BetterLyrics line-synced (priority 70) wins over Spotify (60) and LRCLIB (50)',
        () async {
      final appleMusic = MockLyricsSource(
        id: 'apple_music',
        name: 'Apple Music',
        priority: 100,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
        onGetLyrics: (song, mode) async => null, // fails / not found
      );

      final spotify = MockLyricsSource(
        id: 'spotify',
        name: 'Spotify',
        priority: 60,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'spotify',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'Spotify line', startTimeMs: 1000)],
        ),
      );

      final betterLyrics = MockLyricsSource(
        id: 'betterlyrics',
        name: 'BetterLyrics',
        priority: 70,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'betterlyrics',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'BetterLyrics line', startTimeMs: 1000)],
        ),
      );

      final lrclib = MockLyricsSource(
        id: 'lrclib',
        name: 'LRCLIB',
        priority: 50,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'lrclib',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'LRCLIB line', startTimeMs: 1000)],
        ),
      );

      final allSources = [appleMusic, spotify, betterLyrics, lrclib];
      final Map<String, LyricsResult> sessionResults = {};
      LyricsResult? winner;

      // Tier 1: Word-synced
      final wordSources = allSources
          .where((s) => s.supportedSyncModes.contains(LyricsSyncMode.word))
          .toList()
        ..sort((a, b) => b.priority.compareTo(a.priority));

      for (final s in wordSources) {
        final res = await s.getLyrics(testSong, LyricsSyncMode.word);
        if (res != null) {
          sessionResults[s.id] = res;
          if (res.isWordSynced) {
            winner = res;
            break;
          }
        }
      }

      // Tier 2: Line-synced
      final lineSources = allSources
          .where((s) => s.supportedSyncModes.contains(LyricsSyncMode.line))
          .toList()
        ..sort((a, b) => b.priority.compareTo(a.priority));

      for (final s in lineSources) {
        LyricsResult? res = sessionResults[s.id];
        res ??= await s.getLyrics(testSong, LyricsSyncMode.line);
        if (res != null && res.isLineSynced) {
          winner = res;
          break;
        }
      }

      expect(winner, isNotNull);
      expect(winner!.cartridge, 'betterlyrics');
      expect(winner.isLineSynced, isTrue);
    });

    test(
        'Cascade Waterfall: Apple Music and BetterLyrics fail, Spotify line-synced (priority 60) wins over LRCLIB (50)',
        () async {
      final appleMusic = MockLyricsSource(
        id: 'apple_music',
        name: 'Apple Music',
        priority: 100,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
        onGetLyrics: (song, mode) async => null,
      );

      final betterLyrics = MockLyricsSource(
        id: 'betterlyrics',
        name: 'BetterLyrics',
        priority: 70,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
        onGetLyrics: (song, mode) async => null, // fails / not found
      );

      final spotify = MockLyricsSource(
        id: 'spotify',
        name: 'Spotify',
        priority: 60,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'spotify',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'Spotify line', startTimeMs: 1000)],
        ),
      );

      final lrclib = MockLyricsSource(
        id: 'lrclib',
        name: 'LRCLIB',
        priority: 50,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
        onGetLyrics: (song, mode) async => const LyricsResult(
          cartridge: 'lrclib',
          syncMode: LyricsSyncMode.line,
          lines: [LyricsLine(content: 'LRCLIB line', startTimeMs: 1000)],
        ),
      );

      final allSources = [appleMusic, spotify, betterLyrics, lrclib];
      final Map<String, LyricsResult> sessionResults = {};
      LyricsResult? winner;

      // Tier 1: Word-synced
      final wordSources = allSources
          .where((s) => s.supportedSyncModes.contains(LyricsSyncMode.word))
          .toList()
        ..sort((a, b) => b.priority.compareTo(a.priority));

      for (final s in wordSources) {
        final res = await s.getLyrics(testSong, LyricsSyncMode.word);
        if (res != null) {
          sessionResults[s.id] = res;
          if (res.isWordSynced) {
            winner = res;
            break;
          }
        }
      }

      // Tier 2: Line-synced
      final lineSources = allSources
          .where((s) => s.supportedSyncModes.contains(LyricsSyncMode.line))
          .toList()
        ..sort((a, b) => b.priority.compareTo(a.priority));

      for (final s in lineSources) {
        LyricsResult? res = sessionResults[s.id];
        res ??= await s.getLyrics(testSong, LyricsSyncMode.line);
        if (res != null && res.isLineSynced) {
          winner = res;
          break;
        }
      }

      expect(winner, isNotNull);
      expect(winner!.cartridge, 'spotify');
      expect(winner.isLineSynced, isTrue);
    });

    test('LyricsResult.isSynced accurately distinguishes unsynced vs line/word synced lyrics', () {
      const unsyncedResult = LyricsResult(
        cartridge: 'lrclib',
        syncMode: LyricsSyncMode.unsynced,
        lines: [
          LyricsLine(content: 'Plain lyric line 1', startTimeMs: 0),
          LyricsLine(content: 'Plain lyric line 2', startTimeMs: 0),
        ],
      );
      expect(unsyncedResult.isSynced, isFalse);
      expect(unsyncedResult.isLineSynced, isFalse);
      expect(unsyncedResult.isWordSynced, isFalse);

      const lineSyncedResult = LyricsResult(
        cartridge: 'lrclib',
        syncMode: LyricsSyncMode.line,
        lines: [
          LyricsLine(content: 'Line 1', startTimeMs: 1000),
          LyricsLine(content: 'Line 2', startTimeMs: 5000),
        ],
      );
      expect(lineSyncedResult.isSynced, isTrue);
      expect(lineSyncedResult.isLineSynced, isTrue);
      expect(lineSyncedResult.isWordSynced, isFalse);

      const wordSyncedResult = LyricsResult(
        cartridge: 'spotify',
        syncMode: LyricsSyncMode.word,
        lines: [
          LyricsLine(
            content: 'Hello world',
            startTimeMs: 1000,
            words: [
              LyricsWord(content: 'Hello', startTimeMs: 1000, endTimeMs: 1500),
              LyricsWord(content: 'world', startTimeMs: 1500, endTimeMs: 2000),
            ],
          ),
        ],
      );
      expect(wordSyncedResult.isSynced, isTrue);
      expect(wordSyncedResult.isWordSynced, isTrue);
    });
  });

  group('LyricsCartridge metadata hydration handling', () {
    late Directory tempDir;

    setUpAll(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('wisp_lyrics_hydration_');
      PathProviderPlatform.instance = _FakePathProviderPlatform(tempDir);
    });

    tearDown(() {
      LyricsSourceManager.instance.resetForTesting();
    });

    tearDownAll(() {
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    });

    GenericSong makeTrack({
      required String id,
      required String title,
      String artistName = 'Unknown Artist',
      String artistId = '',
      int durationSecs = 0,
    }) {
      return GenericSong(
        id: id,
        title: title,
        artists: [
          GenericSimpleArtist(
            id: artistId,
            name: artistName,
            source: 'spotify',
            thumbnailUrl: '',
          ),
        ],
        source: 'spotify',
        thumbnailUrl: '',
        durationSecs: durationSecs,
        explicit: false,
      );
    }

    test('isMetadataPlaceholder flags raw-ID/empty titles and preserves real titles', () {
      expect(
        LyricsCartridge.isMetadataPlaceholder(makeTrack(id: 'trk_1', title: 'trk_1')),
        isTrue,
      );
      expect(
        LyricsCartridge.isMetadataPlaceholder(makeTrack(id: 'trk_1', title: '   ')),
        isTrue,
      );
      expect(
        LyricsCartridge.isMetadataPlaceholder(makeTrack(id: 'trk_1', title: 'Unknown Track')),
        isTrue,
      );
      expect(
        LyricsCartridge.isMetadataPlaceholder(makeTrack(id: 'trk_1', title: 'Unknown Title')),
        isTrue,
      );
      expect(
        LyricsCartridge.isMetadataPlaceholder(
          makeTrack(id: 'trk_1', title: 'Real Title', artistName: 'Unknown Artist'),
        ),
        isFalse,
      );
      expect(
        LyricsCartridge.isMetadataPlaceholder(
          makeTrack(
            id: 'trk_1',
            title: 'Real Title',
            artistName: 'Real Artist',
            artistId: 'a1',
            durationSecs: 213,
          ),
        ),
        isFalse,
      );
    });

    test('defers remote fetch for placeholder tracks until hydrated metadata arrives', () async {
      final fetchedTitles = <String>[];
      LyricsSourceManager.instance.registerSourceForTesting(
        MockLyricsSource(
          id: 'mock_word',
          name: 'Mock Word',
          priority: 100,
          supportedSyncModes: {LyricsSyncMode.word, LyricsSyncMode.line},
          onGetLyrics: (song, mode) async {
            fetchedTitles.add(song.title);
            if (song.title == song.id) return null;
            return const LyricsResult(
              cartridge: 'custom',
              customCartridgeName: 'Mock Word',
              syncMode: LyricsSyncMode.word,
              lines: [
                LyricsLine(
                  content: 'Hello world',
                  startTimeMs: 1000,
                  words: [
                    LyricsWord(content: 'Hello', startTimeMs: 1000, endTimeMs: 1500),
                    LyricsWord(content: 'world', startTimeMs: 1500, endTimeMs: 2000),
                  ],
                ),
              ],
            );
          },
        ),
      );

      final cartridge = LyricsCartridge();
      final placeholder = makeTrack(id: 'trk_defer', title: 'trk_defer');

      final initialState = cartridge.getState(placeholder, LyricsSyncMode.word);
      expect(initialState.isLoading, isTrue);
      expect(initialState.hasFetched, isFalse);

      await cartridge.ensureLyrics(placeholder, LyricsSyncMode.word);
      expect(fetchedTitles, isEmpty);

      final hydrated = makeTrack(
        id: 'trk_defer',
        title: 'Hydrated Song',
        artistName: 'Real Artist',
        artistId: 'art_1',
        durationSecs: 213,
      );
      expect(cartridge.getState(hydrated, LyricsSyncMode.word).isLoading, isFalse);
      await cartridge.ensureLyrics(hydrated, LyricsSyncMode.word);

      expect(fetchedTitles, contains('Hydrated Song'));
      final resolved = cartridge.getState(hydrated, LyricsSyncMode.word);
      expect(resolved.lyrics, isNotNull);
      expect(resolved.lyrics!.lines.single.content, equals('Hello world'));

      cartridge.dispose();
    });

    test('invalidates cached partial-metadata error/miss when richer metadata arrives', () async {
      var attempts = 0;
      LyricsSourceManager.instance.registerSourceForTesting(
        MockLyricsSource(
          id: 'mock_partial',
          name: 'Mock Partial',
          priority: 100,
          supportedSyncModes: {LyricsSyncMode.line},
          onGetLyrics: (song, mode) async {
            attempts++;
            if (song.artists.first.name == 'Unknown Artist') {
              throw Exception('Artist missing');
            }
            return const LyricsResult(
              cartridge: 'custom',
              customCartridgeName: 'Mock Partial',
              syncMode: LyricsSyncMode.line,
              lines: [LyricsLine(content: 'Found line', startTimeMs: 1000)],
            );
          },
        ),
      );

      final cartridge = LyricsCartridge();
      final partial = makeTrack(
        id: 'trk_partial',
        title: 'Partial Title',
        artistName: 'Unknown Artist',
        durationSecs: 0,
      );

      await cartridge.ensureLyrics(partial, LyricsSyncMode.line);
      expect(attempts, equals(1));
      expect(cartridge.getState(partial, LyricsSyncMode.line).lyrics, isNull);

      final enriched = makeTrack(
        id: 'trk_partial',
        title: 'Partial Title',
        artistName: 'Rick Astley',
        artistId: 'art_1',
        durationSecs: 213,
      );
      // Stale miss/error is hidden as idle so callers re-fetch immediately.
      final preFetchState = cartridge.getState(enriched, LyricsSyncMode.line);
      expect(preFetchState.hasFetched, isFalse);
      expect(preFetchState.error, isNull);

      await cartridge.ensureLyrics(enriched, LyricsSyncMode.line);
      expect(attempts, equals(2));
      expect(
        cartridge.getState(enriched, LyricsSyncMode.line).lyrics?.lines.single.content,
        equals('Found line'),
      );

      cartridge.dispose();
    });

    test('queues refetch when hydrated metadata arrives during an in-flight partial fetch', () async {
      final firstFetchCompleter = Completer<LyricsResult?>();
      var callCount = 0;
      LyricsSourceManager.instance.registerSourceForTesting(
        MockLyricsSource(
          id: 'mock_race',
          name: 'Mock Race',
          priority: 100,
          supportedSyncModes: {LyricsSyncMode.line},
          onGetLyrics: (song, mode) async {
            callCount++;
            if (callCount == 1) {
              return firstFetchCompleter.future;
            }
            return const LyricsResult(
              cartridge: 'custom',
              customCartridgeName: 'Mock Race',
              syncMode: LyricsSyncMode.line,
              lines: [LyricsLine(content: 'Race resolved', startTimeMs: 1200)],
            );
          },
        ),
      );

      final cartridge = LyricsCartridge();
      final partial = makeTrack(
        id: 'trk_race',
        title: 'Race Title',
        artistName: 'Unknown Artist',
        durationSecs: 0,
      );
      final enriched = makeTrack(
        id: 'trk_race',
        title: 'Race Title',
        artistName: 'Real Artist',
        artistId: 'art_1',
        durationSecs: 200,
      );

      final firstFuture = cartridge.ensureLyrics(partial, LyricsSyncMode.line);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // Arrives while partial fetch is still in flight
      await cartridge.ensureLyrics(enriched, LyricsSyncMode.line);

      firstFetchCompleter.complete(null);
      await firstFuture;
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(callCount, equals(2));
      expect(
        cartridge.getState(enriched, LyricsSyncMode.line).lyrics?.lines.single.content,
        equals('Race resolved'),
      );

      cartridge.dispose();
    });
  });
}

