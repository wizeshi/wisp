import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/audio/audio_mapping_store.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('audio_mapping_store_test_');
    AudioMappingStore.instance.resetForTesting();
    await AudioMappingStore.instance.initialize(supportDirectory: tempDir);
  });

  tearDown(() async {
    AudioMappingStore.instance.resetForTesting();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('migrates and retires youtube_mappings.json and SharedPreferences cache', () async {
    final freshDir = Directory.systemTemp.createTempSync('audio_mapping_mig_');
    addTearDown(() {
      if (freshDir.existsSync()) freshDir.deleteSync(recursive: true);
    });

    final legacyFile = File('${freshDir.path}/youtube_mappings.json');
    await legacyFile.writeAsString(jsonEncode({
      'track_1': {
        'videoId': 'yt_vid_1',
        'title': 'Song One',
        'isManualOverride': true,
      },
      'track_2': 'yt_vid_2',
    }));

    SharedPreferences.setMockInitialValues({
      'youtube_video_id_cache': jsonEncode({'track_3': 'yt_vid_3'}),
    });

    AudioMappingStore.instance.resetForTesting();
    await AudioMappingStore.instance.initialize(supportDirectory: freshDir);

    expect(legacyFile.existsSync(), isFalse);
    expect(
      AudioMappingStore.instance.findMediaId(
        cartridgeID: 'youtube',
        trackId: 'track_1',
      ),
      equals('yt_vid_1'),
    );
    expect(
      AudioMappingStore.instance.findMediaId(
        cartridgeID: 'youtube',
        trackId: 'track_2',
      ),
      equals('yt_vid_2'),
    );
    expect(
      AudioMappingStore.instance.findMediaId(
        cartridgeID: 'youtube',
        trackId: 'track_3',
      ),
      equals('yt_vid_3'),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('youtube_video_id_cache'), isFalse);
  });

  test('YouTubeCartridge caches under proper title+artist canonical keys and trackId fallback', () async {
    await YouTubeCartridge.cacheVideoId(
      'sp_track_1',
      'vid_canon',
      title: 'Let It Happen',
      artists: const ['Tame Impala'],
    );

    // Canonical lookup succeeds even under a different trackId
    expect(
      YouTubeCartridge.getCachedVideoId(
        'different_track_id',
        title: 'Let It Happen',
        artists: const ['Tame Impala'],
      ),
      equals('vid_canon'),
    );

    // Must NOT create a mismatched artists: [] canonical key
    final titleOnlyKey = AudioMappingStore.canonicalKey(
      title: 'Let It Happen',
      artists: const [],
    );
    expect(AudioMappingStore.instance.contains(titleOnlyKey), isFalse);

    // TrackId-only caching without artists stores under trackId without title-only canonical pollution
    await YouTubeCartridge.cacheVideoId(
      'sp_track_2',
      'vid_id_only',
      title: 'Borderline',
    );
    expect(YouTubeCartridge.getCachedVideoId('sp_track_2'), equals('vid_id_only'));
    expect(
      AudioMappingStore.instance.contains(
        AudioMappingStore.canonicalKey(title: 'Borderline', artists: const []),
      ),
      isFalse,
    );

    expect(
      YouTubeCartridge.getVideoIdCacheSnapshot(),
      containsPair('sp_track_2', 'vid_id_only'),
    );

    await YouTubeCartridge.removeCachedVideoId(
      'sp_track_1',
      title: 'Let It Happen',
      artists: const ['Tame Impala'],
    );
    expect(
      YouTubeCartridge.getCachedVideoId(
        'sp_track_1',
        title: 'Let It Happen',
        artists: const ['Tame Impala'],
      ),
      isNull,
    );
  });
}
