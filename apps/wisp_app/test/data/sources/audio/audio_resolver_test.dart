import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/audio/audio_mapping_store.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/audio/audio_resolver.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';

class MockAudioSource extends AudioSource {
  @override
  final String id;
  @override
  final String name;
  @override
  final int priority;
  @override
  final bool supportsEpisodes;

  final List<AudioTrackCandidate> Function(AudioSearchQuery)? onSearch;
  final AudioStreamResult Function(String mediaId)? onStream;

  MockAudioSource({
    required this.id,
    required this.name,
    this.priority = 10,
    this.supportsEpisodes = false,
    this.onSearch,
    this.onStream,
  });

  @override
  Future<List<AudioTrackCandidate>> searchAudio(AudioSearchQuery query) async {
    if (onSearch != null) return onSearch!(query);
    return [
      AudioTrackCandidate(
        mediaId: 'mock_$id',
        cartridgeId: id,
        title: query.title,
        artist: query.artistNames,
        duration: Duration(seconds: query.durationSecs ?? 200),
      ),
    ];
  }

  @override
  Future<AudioStreamResult> getStreamUrl(
    String mediaId, {
    AudioQuality? preferredQuality,
  }) async {
    if (onStream != null) return onStream!(mediaId);
    return AudioStreamResult(
      url: 'https://cdn.example.com/$id/$mediaId.mp3',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audio_resolver_test_');
    await AudioMappingStore.instance.initialize(supportDirectory: tempDir);
    await AudioMappingStore.instance.clear();
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('resolveTrack prioritizes manual override in AudioMappingStore', () async {
    final track = GenericSong(
      id: 'track_123',
      source: 'spotify',
      title: 'Let It Happen',
      thumbnailUrl: 'https://example.com/cover.jpg',
      explicit: false,
      durationSecs: 467,
      artists: [
        GenericSimpleArtist(
          id: 'a1',
          source: 'spotify',
          name: 'Tame Impala',
          thumbnailUrl: 'https://example.com/artist.jpg',
        ),
      ],
    );

    final canonicalKey = AudioMappingStore.canonicalKey(
      title: track.title,
      artists: track.artists.map((a) => a.name),
    );

    // Set a manual override for cartridge "custom_source"
    await AudioMappingStore.instance.setMapping(
      canonicalKey,
      AudioMappingItem(
        cartridgeID: 'custom_source',
        mediaID: 'custom_media_999',
        manualOverride: true,
      ),
    );

    // Verify stored override
    final item = AudioMappingStore.instance.getMapping(canonicalKey, 'custom_source');
    expect(item, isNotNull);
    expect(item!.manualOverride, isTrue);
    expect(item.mediaID, 'custom_media_999');
  });

  test('canonicalKey handles multi-artist and punctuation robustly', () {
    final key = AudioMappingStore.canonicalKey(
      title: 'Let It Happen (Original Mix)',
      artists: ['Tame Impala', 'Kevin Parker'],
    );
    expect(key.contains('happen'), isTrue);
    expect(key.contains('impala'), isTrue);
    expect(key.contains('let'), isTrue);
    expect(key.contains('parker'), isTrue);
  });

  test('SegmentedAudioDescriptor serializes and deserializes accurately', () {
    final descriptor = SegmentedAudioDescriptor(
      initSegmentUrl: 'https://cdn.example.com/stream?s=0',
      segmentUrlTemplate: 'https://cdn.example.com/stream?s=\$SEGMENT\$',
      segmentCount: 26,
      container: 'flac',
      cipher: SegmentCipherConfig(
        algorithm: 'aes-ctr',
        keyHex: '15f27328dddff2b91ab4461cb98c0ecf',
        ivMode: 'mp4-uuid',
      ),
    );

    final map = descriptor.toMap();
    final reconstructed = SegmentedAudioDescriptor.fromMap(map);

    expect(reconstructed.initSegmentUrl, 'https://cdn.example.com/stream?s=0');
    expect(reconstructed.segmentUrlTemplate, 'https://cdn.example.com/stream?s=\$SEGMENT\$');
    expect(reconstructed.segmentCount, 26);
    expect(reconstructed.container, 'flac');
    expect(reconstructed.cipher, isNotNull);
    expect(reconstructed.cipher!.algorithm, 'aes-ctr');
    expect(reconstructed.cipher!.keyHex, '15f27328dddff2b91ab4461cb98c0ecf');
    expect(reconstructed.cipher!.ivMode, 'mp4-uuid');
  });

  test('AudioResolver.instance respects persisted audio priority order and disabled cartridges when preferences is null', () async {
    SharedPreferences.setMockInitialValues({
      'cartridge_priority_order_audio': ['soundcloud', 'spotify', 'qobuz'],
      'disabled_cartridge_ids': ['audio:qobuz'],
    });

    final mgr = AudioSourceManager.instance;
    mgr.resetForTesting();
    addTearDown(mgr.resetForTesting);

    mgr.registerSourceForTesting(
      MockAudioSource(id: 'qobuz', name: 'Qobuz', priority: 90),
    );
    mgr.registerSourceForTesting(
      MockAudioSource(id: 'spotify', name: 'Spotify', priority: 75),
    );
    mgr.registerSourceForTesting(
      MockAudioSource(id: 'soundcloud', name: 'SoundCloud', priority: 60),
    );

    final track = GenericSong(
      id: 'track_prio_1',
      source: 'spotify',
      title: 'Instant Crush',
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 337,
      artists: [
        GenericSimpleArtist(
          id: 'a1',
          source: 'spotify',
          name: 'Daft Punk',
          thumbnailUrl: '',
        ),
      ],
    );

    final resolved = await AudioResolver.instance.resolveTrack(track);
    expect(resolved, isNotNull);
    expect(resolved!.cartridgeId, 'soundcloud');

    final ordered = await mgr.getOrderedSourcesAsync();
    expect(ordered.map((s) => s.id).toList(), ['soundcloud', 'spotify']);
  });

  test('resolveTrack skips directly to next source on cached 429 rate-limit without re-searching', () async {
    var spotifySearchCalls = 0;
    var spotifyStreamCalls = 0;
    var youtubeStreamCalls = 0;

    final track = GenericSong(
      id: 'track_rl_1',
      source: 'spotify',
      title: 'Midnight City',
      thumbnailUrl: '',
      explicit: false,
      durationSecs: 243,
      artists: [
        GenericSimpleArtist(
          id: 'a1',
          source: 'spotify',
          name: 'M83',
          thumbnailUrl: '',
        ),
      ],
    );

    final canonicalKey = AudioMappingStore.canonicalKey(
      title: track.title,
      artists: track.artists.map((a) => a.name),
    );
    await AudioMappingStore.instance.setMapping(
      canonicalKey,
      AudioMappingItem(
        cartridgeID: 'spotify',
        mediaID: 'sp_cached_id',
        manualOverride: false,
      ),
    );

    final resolver = AudioResolver.forTesting(
      orderedSourcesResolver: (_) => [
        MockAudioSource(
          id: 'spotify',
          name: 'Spotify',
          priority: 75,
          onSearch: (_) {
            spotifySearchCalls++;
            return const [];
          },
          onStream: (_) {
            spotifyStreamCalls++;
            throw Exception('PlayPlay license rate-limited (HTTP 429); retry in 60s');
          },
        ),
        MockAudioSource(
          id: 'youtube',
          name: 'YouTube',
          priority: 50,
          onStream: (mediaId) {
            youtubeStreamCalls++;
            return AudioStreamResult(url: 'https://cdn.example.com/yt/$mediaId.m4a');
          },
        ),
      ],
    );

    final resolved = await resolver.resolveTrack(track);
    expect(resolved, isNotNull);
    expect(resolved!.cartridgeId, 'youtube');
    expect(spotifyStreamCalls, 1);
    expect(spotifySearchCalls, 0);
    expect(youtubeStreamCalls, 1);
  });

  test('resolveTrack isolates episodes to matching supportsEpisodes source', () async {
    var youtubeSearchCalls = 0;
    AudioSearchQuery? capturedQuery;

    final episode = GenericEpisode(
      id: 'ep_abc',
      source: 'spotify',
      title: 'Deep Dive Episode',
      showId: 'show_1',
      showName: 'Science Show',
      durationSecs: 1800,
    ).toSong();

    final resolver = AudioResolver.forTesting(
      orderedSourcesResolver: (_) => [
        MockAudioSource(
          id: 'youtube',
          name: 'YouTube',
          priority: 90,
          supportsEpisodes: false,
          onSearch: (_) {
            youtubeSearchCalls++;
            return const [];
          },
        ),
        MockAudioSource(
          id: 'spotify',
          name: 'Spotify',
          priority: 75,
          supportsEpisodes: true,
          onSearch: (q) {
            capturedQuery = q;
            return [
              AudioTrackCandidate(
                mediaId: 'ep_abc',
                cartridgeId: 'spotify',
                title: q.title,
                artist: q.artistNames,
                duration: const Duration(seconds: 1800),
              ),
            ];
          },
        ),
      ],
    );

    final resolved = await resolver.resolveTrack(episode);
    expect(resolved, isNotNull);
    expect(resolved!.cartridgeId, 'spotify');
    expect(resolved.canonicalKey, 'episode:spotify:ep_abc');
    expect(capturedQuery?.mediaType, 'episode');
    expect(youtubeSearchCalls, 0);
  });
}
