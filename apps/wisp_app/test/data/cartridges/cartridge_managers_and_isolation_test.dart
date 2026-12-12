// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/data/cache/audio/audio_mapping_store.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/audio/audio_resolver.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/listening_habits_service.dart';

class _FakeLyricsSource extends LyricsSource {
  @override
  final String id;
  @override
  final String name;
  @override
  final int priority;
  @override
  final Set<LyricsSyncMode> supportedSyncModes;

  _FakeLyricsSource({
    required this.id,
    required this.name,
    required this.priority,
    required this.supportedSyncModes,
  });

  @override
  Future<LyricsResult?> getLyrics(GenericSong song, LyricsSyncMode mode) async {
    return null;
  }
}

class _FakeAudioSource extends AudioSource {
  @override
  final String id;
  @override
  final String name;
  @override
  bool get supportsIsrcSearch => true;

  final List<AudioSearchQuery> queries = [];

  _FakeAudioSource({required this.id, required this.name});

  @override
  Future<List<AudioTrackCandidate>> searchAudio(AudioSearchQuery query) async {
    queries.add(query);
    return [
      AudioTrackCandidate(
        mediaId: 'm_${query.trackId}',
        cartridgeId: id,
        title: query.title,
        artist: query.artistNames,
        duration: Duration(seconds: query.durationSecs ?? 180),
      ),
    ];
  }

  @override
  Future<AudioStreamResult> getStreamUrl(
    String mediaId, {
    AudioQuality? preferredQuality,
  }) async {
    return AudioStreamResult(url: 'https://cdn.example.com/$mediaId.flac');
  }
}

Future<void> _waitPrefsLoaded(PreferencesProvider prefs) async {
  if (prefs.isLoaded) return;
  final completer = Completer<void>();
  void listener() {
    if (prefs.isLoaded && !completer.isCompleted) {
      completer.complete();
    }
  }

  prefs.addListener(listener);
  try {
    await completer.future.timeout(const Duration(seconds: 5));
  } finally {
    prefs.removeListener(listener);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LyricsSourceManager unification', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      LyricsSourceManager.instance.resetForTesting();
    });

    tearDown(() {
      LyricsSourceManager.instance.resetForTesting();
    });

    test('extends ChangeNotifier, notifies on changes, filters by mode, and respects custom order', () async {
      final manager = LyricsSourceManager.instance;
      expect(manager, isA<ChangeNotifier>());

      var notifications = 0;
      void listener() => notifications++;
      manager.addListener(listener);
      addTearDown(() => manager.removeListener(listener));

      final lineOnly = _FakeLyricsSource(
        id: 'lrclib',
        name: 'LRCLIB',
        priority: 50,
        supportedSyncModes: {LyricsSyncMode.line, LyricsSyncMode.unsynced},
      );
      final wordCapableA = _FakeLyricsSource(
        id: 'betterlyrics',
        name: 'BetterLyrics',
        priority: 70,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
      );
      final wordCapableB = _FakeLyricsSource(
        id: 'apple_music',
        name: 'Apple Music',
        priority: 100,
        supportedSyncModes: {
          LyricsSyncMode.word,
          LyricsSyncMode.line,
          LyricsSyncMode.unsynced,
        },
      );

      manager.registerSourceForTesting(lineOnly);
      manager.registerSourceForTesting(wordCapableA);
      manager.registerSourceForTesting(wordCapableB);
      expect(notifications, equals(3));

      final wordSources = manager.getOrderedSourcesForMode(LyricsSyncMode.word);
      expect(wordSources.map((s) => s.id).toList(), ['apple_music', 'betterlyrics']);

      final prefs = PreferencesProvider();
      await _waitPrefsLoaded(prefs);
      await prefs.setCartridgeOrder('lyrics', ['betterlyrics', 'lrclib', 'apple_music']);
      await prefs.setCartridgeEnabled('apple_music', false, type: 'lyrics');

      final orderedLine = manager.getOrderedSourcesForMode(LyricsSyncMode.line, prefs);
      expect(orderedLine.map((s) => s.id).toList(), ['betterlyrics', 'lrclib']);

      manager.unregisterSource('lrclib');
      expect(notifications, equals(4));
      expect(manager.sources.containsKey('lrclib'), isFalse);
    });
  });

  group('AuthSourceManager consistency', () {
    late Directory tempRoot;

    setUp(() {
      tempRoot = Directory.systemTemp.createTempSync('auth_mgr_test_');
      AuthSourceManager.instance.resetForTesting();
    });

    tearDown(() {
      AuthSourceManager.instance.resetForTesting();
      if (tempRoot.existsSync()) {
        tempRoot.deleteSync(recursive: true);
      }
    });

    test('reads manifest entry, preserves higher-priority directory, and unregisters case-insensitively', () async {
      final userDir = Directory('${tempRoot.path}/user')..createSync();
      final devDir = Directory('${tempRoot.path}/dev')..createSync();

      final userAuthDir = Directory('${userDir.path}/MyAuth')..createSync();
      File('${userAuthDir.path}/manifest.json').writeAsStringSync(jsonEncode({
        'id': 'MyAuth',
        'name': 'User Auth',
        'service': 'customsvc',
        'entry': 'custom_entry.js',
      }));
      File('${userAuthDir.path}/custom_entry.js')
          .writeAsStringSync('module.exports = { getTokens: () => null };');

      final devAuthDir = Directory('${devDir.path}/MyAuth')..createSync();
      File('${devAuthDir.path}/manifest.json').writeAsStringSync(jsonEncode({
        'id': 'MyAuth',
        'name': 'Dev Override Attempt',
        'service': 'customsvc',
        'entry': 'index.js',
      }));
      File('${devAuthDir.path}/index.js')
          .writeAsStringSync('module.exports = { getTokens: () => null };');

      final manager = AuthSourceManager.instance;
      await manager.loadDirectoryForTesting(userDir);
      await manager.loadDirectoryForTesting(devDir);

      final loaded = manager.getAuthSource('MyAuth');
      expect(loaded, isNotNull);
      expect(loaded!.name, equals('User Auth'));
      expect(manager.getAuthSource('CUSTOMSVC'), equals(loaded));

      manager.unregisterSource('MYAUTH');
      expect(manager.getAuthSource('myauth'), isNull);
      expect(manager.sources, isEmpty);
    });
  });

  group('AudioResolver cartridge-agnostic ISRC resolution', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('audio_resolver_generic_');
      await AudioMappingStore.instance.initialize(supportDirectory: tempDir);
      await AudioMappingStore.instance.clear();
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('triggers ISRC lookup for non-Spotify track sources', () async {
      final track = GenericSong(
        id: 'qobuz_track_42',
        source: 'qobuz',
        title: 'Digital Love',
        artists: [
          GenericSimpleArtist(
            id: 'daft',
            source: 'qobuz',
            name: 'Daft Punk',
            thumbnailUrl: '',
          ),
        ],
        thumbnailUrl: '',
        explicit: false,
        durationSecs: 300,
      );

      final audioSource = _FakeAudioSource(id: 'tidal', name: 'Tidal');
      var lookedUpId = '';
      final resolver = AudioResolver.forTesting(
        orderedSourcesResolver: (_) => [audioSource],
        isrcLookup: (id) async {
          lookedUpId = id;
          return 'GBDUW0000059';
        },
      );

      final resolved = await resolver.resolveTrack(track);
      expect(resolved, isNotNull);
      expect(lookedUpId, equals('qobuz_track_42'));
      expect(audioSource.queries.single.isrc, equals('GBDUW0000059'));
    });
  });

  group('SegmentCipherConfig UUID fields & ListeningHabitsService source', () {
    test('SegmentCipherConfig preserves initUuidHex and segmentUuidHex', () {
      final config = SegmentCipherConfig.fromMap({
        'algorithm': 'aes-ctr',
        'keyHex': '001122',
        'ivMode': 'mp4-uuid',
        'initUuidHex': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        'segmentUuidHex': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      });
      expect(config.initUuidHex, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
      expect(config.segmentUuidHex, 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb');
      expect(config.toMap()['initUuidHex'], 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
      expect(config.toMap()['segmentUuidHex'], 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb');
    });

    test('TrackListeningRecord preserves non-Spotify source across JSON & backfill', () async {
      final tempDir = Directory.systemTemp.createTempSync('habits_source_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final storeFile = File('${tempDir.path}/listening_habits.json');
      await storeFile.writeAsString(jsonEncode([
        TrackListeningRecord(
          trackId: 'qobuz:track:999',
          source: 'qobuz',
          title: 'Ambient One',
          artistNames: const ['Artist X'],
          artistIds: const ['ax'],
          genres: const ['ambient'],
          durationSecs: 0,
          completedAt: DateTime(2026, 5, 1),
        ).toJson(),
      ]));

      String? capturedCleanId;
      final service = ListeningHabitsService.forTesting(
        storageDirectory: tempDir,
        trackInfoFetcher: (cleanId) async {
          capturedCleanId = cleanId;
          return GenericSong(
            id: cleanId,
            source: 'qobuz',
            title: 'Ambient One',
            artists: const [],
            thumbnailUrl: 'https://img.example/cover.jpg',
            explicit: false,
            durationSecs: 245,
          );
        },
      );

      await service.initialize();
      await service.backfillMissingThumbnails();

      expect(capturedCleanId, equals('999'));
      final tracks = service.getTracksMatchingTag(keywords: ['ambient']);
      expect(tracks.length, equals(1));
      expect(tracks.single.source, equals('qobuz'));
      expect(tracks.single.durationSecs, equals(245));
    });
  });

  group('TextParser generic cartridge links', () {
    testWidgets('parses both spotify and non-spotify cartridge URIs and ignores https', (tester) async {
      late List<InlineSpan> spans;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              spans = TextParser.parse(
                context,
                '<a href="qobuz:album:777">Album</a> <a href="spotify:artist:111">Artist</a> <a href="https://example.com">Web</a>',
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final widgetSpans = spans.whereType<WidgetSpan>().toList();
      expect(widgetSpans.length, equals(2));
      expect(spans.whereType<TextSpan>().any((s) => s.text == 'Web'), isTrue);
    });
  });

  group('Cartridge minAppVersion bypass incremental sync', () {
    tearDown(() {
      AppVersionUtils.bypassMinAppVersion = false;
      AudioSourceManager.instance.resetForTesting();
      AuthSourceManager.instance.resetForTesting();
    });

    test('syncMinVersionBypass loads and unloads only version-gated cartridges without reloading compatible ones', () async {
      SharedPreferences.setMockInitialValues({});
      AppVersionUtils.bypassMinAppVersion = false;

      final tempDir = await Directory.systemTemp.createTemp('wisp_bypass_sync_');
      addTearDown(() async {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      });

      final compatDir = Directory('${tempDir.path}${Platform.pathSeparator}compat_audio')
        ..createSync();
      File('${compatDir.path}${Platform.pathSeparator}manifest.json').writeAsStringSync(
        jsonEncode({
          'id': 'compat_audio',
          'name': 'Compat Audio',
          'type': 'audio',
          'version': '1.0.0',
          'minAppVersion': '26.1.0',
        }),
      );
      File('${compatDir.path}${Platform.pathSeparator}index.js').writeAsStringSync(
        'module.exports = { searchAudio: async () => [], getStreamUrl: async () => ({ url: "" }) };',
      );

      final futureDir = Directory('${tempDir.path}${Platform.pathSeparator}future_audio')
        ..createSync();
      File('${futureDir.path}${Platform.pathSeparator}manifest.json').writeAsStringSync(
        jsonEncode({
          'id': 'future_audio',
          'name': 'Future Audio',
          'type': 'audio',
          'version': '1.0.0',
          'minAppVersion': '99.0.0',
        }),
      );
      File('${futureDir.path}${Platform.pathSeparator}index.js').writeAsStringSync(
        'module.exports = { searchAudio: async () => [], getStreamUrl: async () => ({ url: "" }) };',
      );

      final mgr = AudioSourceManager.instance;
      mgr.resetForTesting();

      // 1. Bypass disabled: only compat_audio loads
      await mgr.loadDiskCartridgesForTesting([tempDir]);

      expect(mgr.sources.keys, contains('compat_audio'));
      expect(mgr.sources.keys, isNot(contains('future_audio')));
      final compatInstanceBefore = mgr.getSource('compat_audio');
      expect(compatInstanceBefore, isNotNull);

      var notifications = 0;
      void listener() => notifications++;
      mgr.addListener(listener);
      addTearDown(() => mgr.removeListener(listener));

      // 2. Enable bypass: only future_audio is added; compat_audio keeps exact same instance!
      AppVersionUtils.bypassMinAppVersion = true;
      await mgr.syncMinVersionBypass(directoriesOverride: [tempDir]);
      expect(mgr.sources.keys, containsAll(['compat_audio', 'future_audio']));
      expect(identical(mgr.getSource('compat_audio'), compatInstanceBefore), isTrue);
      expect(notifications, 1);

      // Calling again with no new cartridges does not notify or reload
      await mgr.syncMinVersionBypass(directoriesOverride: [tempDir]);
      expect(identical(mgr.getSource('compat_audio'), compatInstanceBefore), isTrue);
      expect(notifications, 1);

      // 3. Disable bypass: only future_audio is unloaded; compat_audio stays untouched!
      AppVersionUtils.bypassMinAppVersion = false;
      await mgr.syncMinVersionBypass(directoriesOverride: [tempDir]);
      expect(mgr.sources.keys, contains('compat_audio'));
      expect(mgr.sources.keys, isNot(contains('future_audio')));
      expect(identical(mgr.getSource('compat_audio'), compatInstanceBefore), isTrue);
      expect(notifications, 2);
    });
  });
}
