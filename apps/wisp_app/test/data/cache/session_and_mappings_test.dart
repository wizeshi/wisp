// Copyright © 2026 wizeshi

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/audio/audio_mapping_store.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/playback_session_store.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';

class FakePathProviderPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final Directory tempDir;
  FakePathProviderPlatform(this.tempDir);

  @override
  Future<String?> getApplicationCachePath() async => tempDir.path;

  @override
  Future<String?> getApplicationSupportPath() async => tempDir.path;

  @override
  Future<String?> getApplicationDocumentsPath() async => tempDir.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('wisp_session_test_');
    PathProviderPlatform.instance = FakePathProviderPlatform(tempDir);
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('PreferencesProvider keepPositionBetweenRestarts', () {
    test('defaults to false and toggles state correctly', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = PreferencesProvider();
      expect(provider.keepPositionBetweenRestarts, isFalse);

      await provider.setKeepPositionBetweenRestarts(true);
      expect(provider.keepPositionBetweenRestarts, isTrue);

      final isEnabledStatic =
          await PreferencesProvider.isKeepPositionBetweenRestartsEnabled();
      expect(isEnabledStatic, isTrue);
    });
  });

  group('AudioMappingStore (YouTube mappings)', () {
    test('stores, retrieves, flushes, and migrates from legacy SharedPreferences', () async {
      final legacyData = {
        'track_1': 'yt_vid_1',
        'track_2': 'yt_vid_2',
      };
      SharedPreferences.setMockInitialValues({
        'youtube_video_id_cache': json.encode(legacyData),
      });

      final store = AudioMappingStore.instance;
      store.resetForTesting();
      await store.initialize(supportDirectory: tempDir);

      // Verify migration
      expect(YouTubeCartridge.getCachedVideoId('track_1'), 'yt_vid_1');
      expect(YouTubeCartridge.getCachedVideoId('track_2'), 'yt_vid_2');

      // Verify legacy SharedPreferences key was removed to free space
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('youtube_video_id_cache'), isFalse);

      // Add a new track with rich metadata
      await YouTubeCartridge.cacheVideoId(
        'track_3',
        'yt_vid_3',
        title: 'Song Title',
        artists: const ['Artist Name'],
        durationSecs: 210,
        isManualOverride: true,
      );
      await store.flush();

      final canonicalKey = AudioMappingStore.canonicalKey(
        title: 'Song Title',
        artists: const ['Artist Name'],
      );
      final entry = store.getMapping(canonicalKey, 'youtube');
      expect(entry, isNotNull);
      expect(entry!.mediaID, 'yt_vid_3');
      expect(entry.manualOverride, isTrue);

      // Verify snapshot
      final snapshot = YouTubeCartridge.getVideoIdCacheSnapshot();
      expect(snapshot['track_1'], 'yt_vid_1');
      expect(snapshot[canonicalKey], 'yt_vid_3');
      expect(snapshot.length, 3);

      // Verify clear
      await YouTubeCartridge.clearVideoIdCache();
      expect(YouTubeCartridge.getVideoIdCacheSnapshot(), isEmpty);
      expect(YouTubeCartridge.getCachedVideoId('track_1'), isNull);
    });
  });

  group('PlaybackSessionStore', () {
    test('migrates legacy SharedPreferences queue, saves and loads session with positionMs', () async {
      final legacySong = GenericSong(
        id: 'spotify:track:abc',
        source: 'spotify',
        title: 'Song A',
        artists: [
          GenericSimpleArtist(
            id: 'art1',
            source: 'spotify',
            name: 'Artist A',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: 'https://example.com/art.jpg',
        explicit: false,
        durationSecs: 180,
      );

      SharedPreferences.setMockInitialValues({
        'audio_queue': json.encode([legacySong.toJson()]),
        'current_index': 0,
        'shuffle_enabled': true,
        'repeat_mode': RepeatMode.all.toString(),
      });

      final store = PlaybackSessionStore.instance;
      final session = await store.loadSession(supportDirectory: tempDir);

      expect(session, isNotNull);
      expect(session!.queue.length, 1);
      expect(session.queue.first.title, 'Song A');
      expect(session.currentIndex, 0);
      expect(session.shuffleEnabled, isTrue);
      expect(session.repeatMode, RepeatMode.all);

      // Verify legacy keys were removed from SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('audio_queue'), isFalse);
      expect(prefs.containsKey('current_index'), isFalse);

      // Update session with positionMs
      final updatedSession = PlaybackSession(
        queue: session.queue,
        originalQueue: session.originalQueue,
        currentIndex: 0,
        positionMs: 45000, // 45 seconds into song
        shuffleEnabled: false,
        repeatMode: RepeatMode.off,
      );

      store.saveSession(updatedSession, immediate: true);

      // Reload session
      final reloaded = await store.loadSession(supportDirectory: tempDir);
      expect(reloaded, isNotNull);
      expect(reloaded!.positionMs, 45000);
      expect(reloaded.shuffleEnabled, isFalse);

      // Repeated flushes with no intervening saveSession should be clean no-ops.
      await store.flush();
      await store.flush();
    });

    GenericSong makeSong(int index) => GenericSong(
      id: 'spotify:track:song_$index',
      source: 'spotify',
      title: 'Song $index',
      artists: [
        GenericSimpleArtist(
          id: 'art_$index',
          source: 'spotify',
          name: 'Artist $index',
          thumbnailUrl: '',
        ),
      ],
      thumbnailUrl: 'https://example.com/art_$index.jpg',
      explicit: false,
      durationSecs: 180 + index,
    );

    Directory freshSubDir(String name) {
      final dir = Directory('${tempDir.path}/$name');
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
      dir.createSync(recursive: true);
      return dir;
    }

    test(
      'legacy playback_session.json writes playback_queue.json on subsequent queueChanged: false save',
      () async {
        final dir = freshSubDir('legacy_then_state_save');
        final songs = [makeSong(1), makeSong(2)];
        final legacyFile = File('${dir.path}/playback_session.json');
        await legacyFile.writeAsString(
          json.encode(
            PlaybackSession(
              queue: songs,
              originalQueue: songs,
              currentIndex: 0,
              positionMs: 1000,
            ).toJson(),
          ),
        );

        final store = PlaybackSessionStore.instance;
        final loaded = await store.loadSession(supportDirectory: dir);
        expect(loaded, isNotNull);
        expect(loaded!.queue.map((s) => s.id).toList(), [
          'spotify:track:song_1',
          'spotify:track:song_2',
        ]);

        store.saveSession(
          PlaybackSession(
            queue: loaded.queue,
            originalQueue: loaded.originalQueue,
            currentIndex: 1,
            positionMs: 12000,
          ),
          immediate: true,
          queueChanged: false,
        );
        await store.flush();

        expect(File('${dir.path}/playback_queue.json').existsSync(), isTrue);

        final reloaded = await store.loadSession(supportDirectory: dir);
        expect(reloaded, isNotNull);
        expect(reloaded!.queue.map((s) => s.id).toList(), [
          'spotify:track:song_1',
          'spotify:track:song_2',
        ]);
        expect(reloaded.currentIndex, 1);
        expect(reloaded.positionMs, 12000);
      },
    );

    test(
      'recovers queue from legacy playback_session.json when playback_state.json exists without playback_queue.json',
      () async {
        final dir = freshSubDir('half_migrated_recovery');
        final songs = [makeSong(10), makeSong(20)];
        await File('${dir.path}/playback_state.json').writeAsString(
          json.encode({
            'queueVersion': 2,
            'currentIndex': 1,
            'positionMs': 5000,
            'shuffleEnabled': false,
            'repeatMode': RepeatMode.off.toString(),
            'savedAt': DateTime(2026, 12, 26).toIso8601String(),
          }),
        );
        await File('${dir.path}/playback_session.json').writeAsString(
          json.encode(
            PlaybackSession(
              queue: songs,
              originalQueue: songs,
              currentIndex: 0,
              positionMs: 0,
            ).toJson(),
          ),
        );

        final store = PlaybackSessionStore.instance;
        final loaded = await store.loadSession(supportDirectory: dir);
        expect(loaded, isNotNull);
        expect(loaded!.queue.map((s) => s.id).toList(), [
          'spotify:track:song_10',
          'spotify:track:song_20',
        ]);
        expect(loaded.currentIndex, 1);
        expect(File('${dir.path}/playback_queue.json').existsSync(), isFalse);

        store.saveSession(
          PlaybackSession(
            queue: loaded.queue,
            originalQueue: loaded.originalQueue,
            currentIndex: 1,
            positionMs: 9000,
          ),
          queueChanged: false,
        );
        await store.flush();

        expect(File('${dir.path}/playback_queue.json').existsSync(), isTrue);
        final reloaded = await store.loadSession(supportDirectory: dir);
        expect(reloaded, isNotNull);
        expect(reloaded!.queue.map((s) => s.id).toList(), [
          'spotify:track:song_10',
          'spotify:track:song_20',
        ]);
        expect(reloaded.currentIndex, 1);
        expect(reloaded.positionMs, 9000);
      },
    );

    test(
      'persists updated queue even when caller passes queueChanged: false',
      () async {
        final dir = freshSubDir('guard_queue_changed_false');
        final store = PlaybackSessionStore.instance;
        await store.loadSession(supportDirectory: dir);

        final initial = [makeSong(1)];
        store.saveSession(
          PlaybackSession(
            queue: initial,
            originalQueue: initial,
            currentIndex: 0,
          ),
          immediate: true,
          queueChanged: true,
        );
        await store.flush();

        final updated = [makeSong(1), makeSong(2), makeSong(3)];
        store.saveSession(
          PlaybackSession(
            queue: updated,
            originalQueue: updated,
            currentIndex: 2,
          ),
          immediate: true,
          queueChanged: false,
        );
        await store.flush();

        final reloaded = await store.loadSession(supportDirectory: dir);
        expect(reloaded, isNotNull);
        expect(reloaded!.queue.map((s) => s.id).toList(), [
          'spotify:track:song_1',
          'spotify:track:song_2',
          'spotify:track:song_3',
        ]);
        expect(reloaded.currentIndex, 2);
      },
    );

    test(
      'serializes large shuffled queue off the main isolate with active debounce timer',
      () async {
        final dir = freshSubDir('large_shuffled_queue');
        final store = PlaybackSessionStore.instance;
        await store.loadSession(supportDirectory: dir);

        final originalQueue = List.generate(220, makeSong);
        final shuffledQueue = originalQueue.reversed.toList();

        store.saveSession(
          PlaybackSession(
            queue: shuffledQueue,
            originalQueue: originalQueue,
            currentIndex: 42,
            positionMs: 33000,
            shuffleEnabled: true,
            repeatMode: RepeatMode.all,
          ),
          immediate: false,
          queueChanged: true,
        );
        await store.flush(syncToDisk: true);

        final reloaded = await store.loadSession(supportDirectory: dir);
        expect(reloaded, isNotNull);
        expect(reloaded!.queue.length, 220);
        expect(reloaded.originalQueue.length, 220);
        expect(
          reloaded.queue.map((s) => s.id).toList(),
          shuffledQueue.map((s) => s.id).toList(),
        );
        expect(
          reloaded.originalQueue.map((s) => s.id).toList(),
          originalQueue.map((s) => s.id).toList(),
        );
        expect(reloaded.currentIndex, 42);
        expect(reloaded.positionMs, 33000);
        expect(reloaded.shuffleEnabled, isTrue);
        expect(reloaded.repeatMode, RepeatMode.all);
      },
    );
  });
}
