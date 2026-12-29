// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/playback/widgets/player_bar/components/skip_button_preview.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';

GenericSong _song(String id) => GenericSong(
  id: id,
  source: 'spotify',
  title: 'Song $id',
  artists: const [],
  thumbnailUrl: '',
  explicit: false,
  durationSecs: 180,
);

void main() {
  final queue = [_song('1'), _song('2'), _song('3')];

  group('resolveSkipPreviewTarget', () {
    test('next returns adjacent track and null at end when repeat off', () {
      final mid = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.next,
        queue: queue,
        currentIndex: 1,
        repeatMode: RepeatMode.off,
        isDJMode: false,
      );
      expect(mid?.label, 'Up next');
      expect(mid?.track.id, '3');

      final endOff = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.next,
        queue: queue,
        currentIndex: 2,
        repeatMode: RepeatMode.off,
        isDJMode: false,
      );
      expect(endOff, isNull);
    });

    test('manual next advances on RepeatMode.one and wraps on RepeatMode.all', () {
      final repeatOneMid = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.next,
        queue: queue,
        currentIndex: 0,
        repeatMode: RepeatMode.one,
        isDJMode: false,
      );
      expect(repeatOneMid?.track.id, '2');

      final repeatOneEnd = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.next,
        queue: queue,
        currentIndex: 2,
        repeatMode: RepeatMode.one,
        isDJMode: false,
      );
      expect(repeatOneEnd, isNull);

      final repeatAllEnd = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.next,
        queue: queue,
        currentIndex: 2,
        repeatMode: RepeatMode.all,
        isDJMode: false,
      );
      expect(repeatAllEnd?.label, 'Up next');
      expect(repeatAllEnd?.track.id, '1');
    });

    test('next returns null at DJ queue tail', () {
      final djEnd = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.next,
        queue: queue,
        currentIndex: 2,
        repeatMode: RepeatMode.all,
        isDJMode: true,
      );
      expect(djEnd, isNull);
    });

    test('previous is position-aware (>3s restarts current track)', () {
      final restart = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.previous,
        queue: queue,
        currentIndex: 1,
        repeatMode: RepeatMode.off,
        isDJMode: false,
        position: const Duration(seconds: 4),
      );
      expect(restart?.label, 'Restart');
      expect(restart?.track.id, '2');

      final atThreeSecs = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.previous,
        queue: queue,
        currentIndex: 1,
        repeatMode: RepeatMode.off,
        isDJMode: false,
        position: const Duration(seconds: 3),
      );
      expect(atThreeSecs?.label, 'Previous');
      expect(atThreeSecs?.track.id, '1');
    });

    test('previous wraps on RepeatMode.all and restarts index 0 when off', () {
      final wrap = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.previous,
        queue: queue,
        currentIndex: 0,
        repeatMode: RepeatMode.all,
        isDJMode: false,
        position: const Duration(seconds: 1),
      );
      expect(wrap?.label, 'Previous');
      expect(wrap?.track.id, '3');

      final restartFirst = resolveSkipPreviewTarget(
        direction: SkipPreviewDirection.previous,
        queue: queue,
        currentIndex: 0,
        repeatMode: RepeatMode.off,
        isDJMode: false,
        position: const Duration(seconds: 1),
      );
      expect(restartFirst?.label, 'Restart');
      expect(restartFirst?.track.id, '1');
    });

    test('returns null on empty queue', () {
      expect(
        resolveSkipPreviewTarget(
          direction: SkipPreviewDirection.previous,
          queue: const [],
          currentIndex: -1,
          repeatMode: RepeatMode.all,
          isDJMode: false,
        ),
        isNull,
      );
    });
  });
}
