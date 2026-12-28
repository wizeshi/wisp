// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/services/audio/playback_position_interpolator.dart';

void main() {
  group('PlaybackPositionInterpolator', () {
    test('ignores duplicate stale samples during continuous playback', () {
      var nowUs = 0;
      final interp = PlaybackPositionInterpolator(nowMicroseconds: () => nowUs);

      interp.forcePosition(
        const Duration(milliseconds: 10000),
        isPlaying: true,
        isBuffering: false,
      );

      // Advance 90ms; non-position event re-emits stale 10000ms.
      nowUs = 90000;
      final accepted = interp.onEnginePosition(
        const Duration(milliseconds: 10000),
        isPlaying: true,
        isBuffering: false,
      );
      expect(accepted, isFalse);
      expect(
        interp.current(isPlaying: true, isBuffering: false),
        equals(const Duration(milliseconds: 10090)),
      );
    });

    test('never jumps backward on small jitter and gently rate-trims', () {
      var nowUs = 0;
      final interp = PlaybackPositionInterpolator(nowMicroseconds: () => nowUs);

      interp.forcePosition(
        const Duration(milliseconds: 10000),
        isPlaying: true,
        isBuffering: false,
      );

      // Predicted = 10100ms, engine reports jittered 10050ms (-50ms).
      nowUs = 100000;
      final accepted = interp.onEnginePosition(
        const Duration(milliseconds: 10050),
        isPlaying: true,
        isBuffering: false,
      );
      expect(accepted, isTrue);
      final afterJitter = interp.current(isPlaying: true, isBuffering: false);
      expect(afterJitter, equals(const Duration(milliseconds: 10100)));
      expect(interp.rateScale, closeTo(0.95, 0.001));

      // Next 100ms advances at 0.95x (95ms instead of 100ms), never backward.
      nowUs = 200000;
      final next = interp.current(isPlaying: true, isBuffering: false);
      expect(next, greaterThan(afterJitter));
      expect(next.inMilliseconds, equals(10195));

      // Engine catches up at 10200ms -> rateScale recovers to 1.0.
      interp.onEnginePosition(
        const Duration(milliseconds: 10200),
        isPlaying: true,
        isBuffering: false,
      );
      expect(interp.rateScale, equals(1.0));
      expect(
        interp.current(isPlaying: true, isBuffering: false),
        equals(const Duration(milliseconds: 10200)),
      );
    });

    test('snaps immediately on large seeks forward or backward', () {
      var nowUs = 0;
      final interp = PlaybackPositionInterpolator(nowMicroseconds: () => nowUs);

      interp.forcePosition(
        const Duration(milliseconds: 10000),
        isPlaying: true,
        isBuffering: false,
      );

      nowUs = 50000;
      interp.onEnginePosition(
        const Duration(milliseconds: 2500),
        isPlaying: true,
        isBuffering: false,
      );
      expect(
        interp.current(isPlaying: true, isBuffering: false),
        equals(const Duration(milliseconds: 2500)),
      );
      expect(interp.rateScale, equals(1.0));
    });

    test('holds interpolated position without jumping backward on pause', () {
      var nowUs = 0;
      final interp = PlaybackPositionInterpolator(nowMicroseconds: () => nowUs);

      interp.forcePosition(
        const Duration(milliseconds: 5000),
        isPlaying: true,
        isBuffering: false,
      );

      nowUs = 85000;
      interp.setPlayingState(isPlaying: false, isBuffering: false);
      expect(
        interp.current(isPlaying: false, isBuffering: false),
        equals(const Duration(milliseconds: 5085)),
      );

      // Time passes while paused -> position does not drift.
      nowUs = 500000;
      expect(
        interp.current(isPlaying: false, isBuffering: false),
        equals(const Duration(milliseconds: 5085)),
      );
    });

    test('does not retroactively rescale elapsed time on setPlaybackSpeed', () {
      var nowUs = 0;
      final interp = PlaybackPositionInterpolator(nowMicroseconds: () => nowUs);

      interp.forcePosition(
        const Duration(milliseconds: 1000),
        isPlaying: true,
        isBuffering: false,
      );

      // 100ms elapsed at 1.0x -> 1100ms.
      nowUs = 100000;
      interp.setPlaybackSpeed(2.0, isPlaying: true, isBuffering: false);
      expect(
        interp.current(isPlaying: true, isBuffering: false),
        equals(const Duration(milliseconds: 1100)),
      );

      // Next 100ms at 2.0x -> 1300ms.
      nowUs = 200000;
      expect(
        interp.current(isPlaying: true, isBuffering: false),
        equals(const Duration(milliseconds: 1300)),
      );
    });
  });
}
