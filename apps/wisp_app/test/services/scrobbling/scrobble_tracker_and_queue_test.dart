// Copyright © 2026 wizeshi

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/models/scrobble_models.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source.dart';
import 'package:wisp/data/sources/scrobbling/scrobble_source_manager.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/scrobbling/scrobble_queue_store.dart';
import 'package:wisp/services/scrobbling/scrobble_tracker_service.dart';

class _FakeScrobbleSource extends ScrobbleSource {
  @override
  final String id;
  @override
  final String name;
  @override
  String? get description => null;
  @override
  String? get serviceId => null;
  @override
  final Set<ScrobbleCapability> capabilities;
  @override
  final Set<String> supportedSources;
  @override
  int get priority => 0;

  bool configured = true;
  ScrobbleResult nextScrobbleResult = const ScrobbleResult(ok: true);
  bool throwOnScrobble = false;
  final List<ScrobblePayload> scrobbles = [];
  final List<NowPlayingPayload> nowPlayings = [];

  _FakeScrobbleSource({
    required this.id,
    this.name = 'Fake',
    this.capabilities = const {
      ScrobbleCapability.scrobble,
      ScrobbleCapability.nowPlaying,
    },
    this.supportedSources = const {},
  });

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> isConfigured() async => configured;

  @override
  Future<ScrobbleResult> scrobble(ScrobblePayload payload) async {
    scrobbles.add(payload);
    if (throwOnScrobble) throw Exception('boom');
    return nextScrobbleResult;
  }

  @override
  Future<ScrobbleResult> updateNowPlaying(NowPlayingPayload payload) async {
    nowPlayings.add(payload);
    return const ScrobbleResult(ok: true);
  }

  @override
  void dispose() {}
}

GenericSong _song(
  String id, {
  String source = 'spotify',
  int durationSecs = 200,
  String title = 'Test Song',
  bool isNarration = false,
  bool isEpisode = false,
}) {
  return GenericSong(
    id: id,
    source: source,
    title: title,
    artists: [
      GenericSimpleArtist(
        id: 'a1',
        name: 'Test Artist',
        source: source,
        thumbnailUrl: '',
      ),
    ],
    album: GenericSimpleAlbum(
      id: 'alb1',
      title: 'Test Album',
      source: source,
      artists: const [],
      thumbnailUrl: '',
      label: '',
      releaseDate: DateTime(2020),
    ),
    thumbnailUrl: '',
    explicit: false,
    durationSecs: durationSecs,
    isNarration: isNarration,
    isEpisode: isEpisode,
  );
}

void main() {
  group('ScrobbleTrackerService eligibility & tracking', () {
    late Directory tempDir;
    late ScrobbleQueueStore queue;
    late ScrobbleSourceManager manager;
    late _FakeScrobbleSource spotifySource;
    late _FakeScrobbleSource allSource;
    late DateTime clock;
    late ScrobbleTrackerService tracker;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('wisp_scrobble_test_');
      queue = ScrobbleQueueStore(directoryOverride: tempDir);
      await queue.initialize();
      manager = ScrobbleSourceManager.instance;
      manager.resetForTesting();
      spotifySource = _FakeScrobbleSource(
        id: 'spotify',
        name: 'Spotify',
        capabilities: const {
          ScrobbleCapability.scrobble,
          ScrobbleCapability.presence,
        },
        supportedSources: const {'spotify'},
      );
      allSource = _FakeScrobbleSource(
        id: 'listenbrainz',
        name: 'ListenBrainz',
        capabilities: const {
          ScrobbleCapability.scrobble,
          ScrobbleCapability.nowPlaying,
        },
        supportedSources: const {},
      );
      manager.registerSourceForTesting(spotifySource);
      manager.registerSourceForTesting(allSource);

      clock = DateTime.utc(2026, 12, 28, 12, 0, 0);
      tracker = ScrobbleTrackerService.forTesting(
        queueStore: queue,
        sourceManager: manager,
        now: () => clock,
      );
    });

    tearDown(() async {
      manager.resetForTesting();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('shouldScrobble respects 30s and 50% thresholds', () {
      expect(ScrobbleTrackerService.shouldScrobble(29999, 200000), isFalse);
      expect(ScrobbleTrackerService.shouldScrobble(30000, 200000), isTrue);
      // Short 20s track: 50% = 10s
      expect(ScrobbleTrackerService.shouldScrobble(9999, 20000), isFalse);
      expect(ScrobbleTrackerService.shouldScrobble(10000, 20000), isTrue);
      // Unknown duration requires >= 30s
      expect(ScrobbleTrackerService.shouldScrobble(15000, 0), isFalse);
      expect(ScrobbleTrackerService.shouldScrobble(30000, 0), isTrue);
    });

    test('pause after >=30s then skip STILL scrobbles (regression vs Rustify)', () async {
      final t1 = _song('track1', durationSecs: 200);
      final t2 = _song('track2', durationSecs: 180);

      tracker.observePlaybackState(
        track: t1,
        trackChangeToken: 1,
        isPlaying: true,
        durationMs: 200000,
        playbackContext: PlaybackContext(
          type: PlaybackContextType.playlist,
          id: 'pl123',
          name: 'My Playlist',
          source: 'spotify',
        ),
        contextIndex: 2,
      );

      // Listen 35 seconds, then pause for 2 minutes, then skip
      clock = clock.add(const Duration(seconds: 35));
      tracker.observePlaybackState(
        track: t1,
        trackChangeToken: 1,
        isPlaying: false,
        durationMs: 200000,
      );
      clock = clock.add(const Duration(minutes: 2));
      tracker.observePlaybackState(
        track: t2,
        trackChangeToken: 2,
        isPlaying: true,
        durationMs: 180000,
      );
      await tracker.waitForInFlight();

      expect(spotifySource.scrobbles, hasLength(1));
      expect(allSource.scrobbles, hasLength(1));
      final sent = spotifySource.scrobbles.single;
      expect(sent.trackId, 'track1');
      expect(sent.uri, isNull);
      expect(sent.contextUri, isNull);
      expect(sent.contextType, 'playlist');
      expect(sent.contextId, 'pl123');
      expect(sent.contextSource, 'spotify');
      expect(sent.contextIndex, 2);
      // Paused time must NOT be counted
      expect(sent.listenedMs, 35000);
      expect(sent.reason, ScrobbleReason.skipped);
    });

    test('short track skipped below 50% does not scrobble, at 50% does', () async {
      final interlude = _song('interlude', durationSecs: 20);
      tracker.observePlaybackState(
        track: interlude,
        trackChangeToken: 1,
        isPlaying: true,
        durationMs: 20000,
      );
      clock = clock.add(const Duration(seconds: 8));
      tracker.observePlaybackState(
        track: null,
        trackChangeToken: 2,
        isPlaying: false,
        durationMs: 0,
      );
      await tracker.waitForInFlight();
      expect(spotifySource.scrobbles, isEmpty);

      tracker.observePlaybackState(
        track: interlude,
        trackChangeToken: 3,
        isPlaying: true,
        durationMs: 20000,
      );
      clock = clock.add(const Duration(seconds: 10));
      tracker.observePlaybackState(
        track: null,
        trackChangeToken: 4,
        isPlaying: false,
        durationMs: 0,
      );
      await tracker.waitForInFlight();
      expect(spotifySource.scrobbles, hasLength(1));
      expect(spotifySource.scrobbles.single.listenedMs, 10000);
    });

    test('back-to-back repeat emits distinct scrobbles', () async {
      final t1 = _song('sameTrack', durationSecs: 180);
      tracker.observePlaybackState(
        track: t1,
        trackChangeToken: 10,
        isPlaying: true,
        durationMs: 180000,
      );
      clock = clock.add(const Duration(seconds: 180));
      tracker.observePlaybackState(
        track: t1,
        trackChangeToken: 11,
        isPlaying: true,
        durationMs: 180000,
      );
      clock = clock.add(const Duration(seconds: 40));
      tracker.observePlaybackState(
        track: null,
        trackChangeToken: 12,
        isPlaying: false,
        durationMs: 0,
      );
      await tracker.waitForInFlight();

      expect(allSource.scrobbles, hasLength(2));
      expect(allSource.scrobbles[0].reason, ScrobbleReason.trackDone);
      expect(allSource.scrobbles[1].reason, ScrobbleReason.stopped);
      expect(
        allSource.scrobbles[0].startedAtMs,
        isNot(equals(allSource.scrobbles[1].startedAtMs)),
      );
    });

    test('lifecycle flush scrobbles once and resume does not double-scrobble', () async {
      final t1 = _song('lifeTrack', durationSecs: 180);
      tracker.observePlaybackState(
        track: t1,
        trackChangeToken: 1,
        isPlaying: true,
        durationMs: 180000,
      );
      clock = clock.add(const Duration(seconds: 45));
      await tracker.flushOnLifecycle();

      expect(spotifySource.scrobbles, hasLength(1));
      expect(spotifySource.scrobbles.single.reason, ScrobbleReason.shutdown);

      // Resume and finish track -> must NOT scrobble again
      clock = clock.add(const Duration(seconds: 60));
      tracker.observePlaybackState(
        track: null,
        trackChangeToken: 2,
        isPlaying: false,
        durationMs: 0,
      );
      await tracker.waitForInFlight();
      expect(spotifySource.scrobbles, hasLength(1));
    });

    test('remote host mode suppresses both nowPlaying and scrobble', () async {
      final t1 = _song('remoteTrack', durationSecs: 180);
      tracker.observePlaybackState(
        track: t1,
        trackChangeToken: 1,
        isPlaying: true,
        durationMs: 180000,
        isRemoteHost: true,
      );
      await tracker.triggerNowPlayingForTesting();
      clock = clock.add(const Duration(seconds: 60));
      tracker.observePlaybackState(
        track: null,
        trackChangeToken: 2,
        isPlaying: false,
        durationMs: 0,
        isRemoteHost: true,
      );
      await tracker.waitForInFlight();

      expect(spotifySource.nowPlayings, isEmpty);
      expect(spotifySource.scrobbles, isEmpty);
      expect(allSource.scrobbles, isEmpty);
    });

    test('narration tracks are never scrobbled', () async {
      final narration = _song('dj_intro', source: 'narration', durationSecs: 15);
      final djId = _song('dj_clip_1', source: 'spotify', durationSecs: 15, isNarration: true);
      for (final t in [narration, djId]) {
        tracker.observePlaybackState(
          track: t,
          trackChangeToken: 1,
          isPlaying: true,
          durationMs: 15000,
        );
        clock = clock.add(const Duration(seconds: 15));
        tracker.observePlaybackState(
          track: null,
          trackChangeToken: 2,
          isPlaying: false,
          durationMs: 0,
        );
      }
      await tracker.waitForInFlight();
      expect(allSource.scrobbles, isEmpty);
      expect(spotifySource.scrobbles, isEmpty);
    });

    test('supportedSources filters out non-Spotify for spotify, fan-out isolates failures', () async {
      spotifySource.throwOnScrobble = true;
      final ytSong = _song('yt123', source: 'youtube', durationSecs: 180);

      tracker.observePlaybackState(
        track: ytSong,
        trackChangeToken: 1,
        isPlaying: true,
        durationMs: 180000,
      );
      clock = clock.add(const Duration(seconds: 35));
      tracker.observePlaybackState(
        track: null,
        trackChangeToken: 2,
        isPlaying: false,
        durationMs: 0,
      );
      await tracker.waitForInFlight();

      expect(spotifySource.scrobbles, isEmpty);
      expect(allSource.scrobbles, hasLength(1));

      // Now Spotify song: spotify throws (queued for retry), listenbrainz still succeeds
      final spSong = _song('sp123', source: 'spotify', durationSecs: 180);
      tracker.observePlaybackState(
        track: spSong,
        trackChangeToken: 3,
        isPlaying: true,
        durationMs: 180000,
      );
      clock = clock.add(const Duration(seconds: 35));
      tracker.observePlaybackState(
        track: null,
        trackChangeToken: 4,
        isPlaying: false,
        durationMs: 0,
      );
      await tracker.waitForInFlight();

      expect(allSource.scrobbles, hasLength(2));
      expect(queue.pendingCountFor('spotify'), 1);
      expect(queue.pendingCountFor('listenbrainz'), 0);

      // Fix spotify and flush retry queue
      spotifySource.throwOnScrobble = false;
      await tracker.flushRetryQueueNow();
      expect(queue.pendingCountFor('spotify'), 0);
      expect(spotifySource.scrobbles, hasLength(2));
    });
  });

  group('ScrobbleQueueStore persistence, dedupe, backoff & expiry', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('wisp_scrobble_queue_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    ScrobblePayload makePayload(String id, int startedAtMs) => ScrobblePayload(
      trackId: id,
      source: 'spotify',
      uri: 'spotify:track:$id',
      title: 'Track $id',
      artists: const [
        {'id': 'a1', 'name': 'Artist'},
      ],
      durationMs: 180000,
      listenedMs: 60000,
      startedAtMs: startedAtMs,
      endedAtMs: startedAtMs + 60000,
      reason: ScrobbleReason.trackDone,
    );

    test('persists across reload, deduplicates, applies backoff, and expires', () async {
      final base = DateTime.utc(2026, 12, 1, 12, 0, 0);
      final store1 = ScrobbleQueueStore(directoryOverride: tempDir);
      await store1.initialize(now: base);

      final p1 = makePayload('t1', base.millisecondsSinceEpoch);
      store1.enqueue('spotify', p1, now: base);
      // Duplicate key increments attempts rather than adding second entry
      store1.enqueue('spotify', p1, now: base);
      expect(store1.pendingCountFor('spotify'), 1);
      expect(store1.pendingForCartridge('spotify', now: base).single.attempts, 2);
      expect(store1.dueForCartridge('spotify', now: base), isEmpty);

      await store1.flushToDisk();

      final store2 = ScrobbleQueueStore(directoryOverride: tempDir);
      await store2.initialize(now: base);
      expect(store2.pendingCountFor('spotify'), 1);

      // After 2nd attempt backoff (60s), item is due
      final later = base.add(const Duration(seconds: 61));
      expect(store2.dueForCartridge('spotify', now: later), hasLength(1));

      // Expired after 14+ days
      final expired = base.add(const Duration(days: 15));
      expect(store2.pruneExpired(now: expired), isTrue);
      expect(store2.totalPendingCount, 0);
    });

    test('isScrobbleableTrack rejects podcast episodes', () {
      expect(
        ScrobbleTrackerService.isScrobbleableTrack(_song('ep1', isEpisode: true)),
        isFalse,
      );
      expect(
        ScrobbleTrackerService.isScrobbleableTrack(_song('tr1')),
        isTrue,
      );
    });
  });
}
