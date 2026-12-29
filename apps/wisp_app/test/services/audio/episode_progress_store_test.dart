// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/services/audio/episode_progress_store.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('resumeOffsetMs enforces 5s begun threshold and resets when done', () async {
    final store = EpisodeProgressStore.forTesting();
    await store.initialize();

    store.recordProgress('ep1', 4999, 600000);
    expect(store.resumeOffsetMs('ep1'), 0);

    store.recordProgress('ep1', 5000, 600000);
    expect(store.resumeOffsetMs('ep1'), 5000);

    store.recordProgress('ep1', 585000, 600000);
    expect(store.getEntry('ep1')?.done, isTrue);
    expect(store.resumeOffsetMs('ep1'), 0);
  });

  test('markDone persists and toggles completion cleanly', () async {
    final store = EpisodeProgressStore.forTesting();
    await store.initialize();

    await store.markDone('ep2', true, durationMs: 300000);
    expect(store.getEntry('ep2')?.done, isTrue);
    expect(store.progressFraction('ep2', durationMs: 300000), 1.0);
    expect(store.resumeOffsetMs('ep2'), 0);

    await store.markDone('ep2', false, durationMs: 300000);
    expect(store.getEntry('ep2')?.done, isFalse);
    expect(store.getEntry('ep2')?.ms, 0);
  });

  test('learnFromServer adopts server state without clobbering unsynced local edits', () async {
    final store = EpisodeProgressStore.forTesting();
    await store.initialize();

    expect(store.learnFromServer('ep3', ms: 42000, done: false), isTrue);
    expect(store.resumeOffsetMs('ep3'), 42000);

    // Server advances while local has no unsynced edits -> adopt
    expect(store.learnFromServer('ep3', ms: 90000, done: false), isTrue);
    expect(store.resumeOffsetMs('ep3'), 90000);

    // Local user scrubs/plays -> unsynced local change
    store.recordProgress('ep3', 120000, 600000);
    expect(store.learnFromServer('ep3', ms: 10000, done: false), isFalse);
    expect(store.resumeOffsetMs('ep3'), 120000);

    // Once acknowledged, server updates apply again
    store.markServerSynced('ep3', ms: 120000, done: false);
    expect(store.learnFromServer('ep3', ms: 150000, done: false), isTrue);
    expect(store.resumeOffsetMs('ep3'), 150000);
  });

  test('LRU eviction caps entries at maxEntries (500)', () async {
    final store = EpisodeProgressStore.forTesting();
    await store.initialize();

    for (var i = 0; i < EpisodeProgressStore.maxEntries + 25; i++) {
      store.recordProgress('ep_$i', 10000, 600000);
    }

    expect(store.length, EpisodeProgressStore.maxEntries);
    expect(store.getEntry('ep_0'), isNull);
    expect(store.getEntry('ep_${EpisodeProgressStore.maxEntries + 24}'), isNotNull);
  });

  test('flush persists entries across store instances', () async {
    final store1 = EpisodeProgressStore.forTesting();
    await store1.initialize();
    store1.recordProgress('spotify:episode:abc123', 65000, 600000);
    await store1.flush();

    final store2 = EpisodeProgressStore.forTesting();
    await store2.initialize();
    expect(store2.resumeOffsetMs('abc123'), 65000);
    expect(store2.resumeOffsetMs('spotify:episode:abc123'), 65000);
  });
}
