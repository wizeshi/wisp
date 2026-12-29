// Copyright © 2026 wizeshi

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_scroll_metrics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('formatBackgroundVocalContent', () {
    test('wraps plain text in parentheses once', () {
      expect(formatBackgroundVocalContent('ooh yeah'), '(ooh yeah)');
      expect(formatBackgroundVocalContent('(ooh yeah)'), '(ooh yeah)');
      expect(formatBackgroundVocalContent('  ah  '), '(ah)');
    });
  });

  group('LyricsScrollLayoutEstimator', () {
    test('background vocals increase estimated line height and offset', () {
      final plainLine = LyricsLine(
        content: 'Hello world',
        startTimeMs: 0,
        endTimeMs: 2000,
      );
      final singleBgLine = LyricsLine(
        content: 'Hello world',
        startTimeMs: 2000,
        endTimeMs: 4000,
        background: [
          BackgroundVocalLine(
            content: 'echo hello',
            startTimeMs: 2500,
            endTimeMs: 3800,
          ),
        ],
      );
      final multiBgLine = LyricsLine(
        content: 'Hello world',
        startTimeMs: 4000,
        endTimeMs: 7000,
        background: [
          BackgroundVocalLine(
            content: 'first harmony line that is fairly long',
            startTimeMs: 4200,
            endTimeMs: 5500,
          ),
          BackgroundVocalLine(
            content: 'second harmony line echoing right after',
            startTimeMs: 5600,
            endTimeMs: 6900,
          ),
        ],
      );
      final tailLine = LyricsLine(
        content: 'Final line',
        startTimeMs: 7000,
        endTimeMs: 9000,
      );

      final lines = [plainLine, singleBgLine, multiBgLine, tailLine];
      final estimator = LyricsScrollLayoutEstimator();
      estimator.configure(
        lyricsIdentity: lines,
        lines: lines,
        contentWidth: 260,
        inactiveFontSize: 28,
        activeFontSize: 34,
        verticalPadding: 16,
        backgroundTopSpacing: 3,
      );

      final h0 = estimator.estimateLineHeight(0);
      final h1 = estimator.estimateLineHeight(1);
      final h2 = estimator.estimateLineHeight(2);
      final h3 = estimator.estimateLineHeight(3);

      expect(h1, greaterThan(h0));
      expect(h2, greaterThan(h1));

      final offsetAt3 = estimator.estimateLineTopOffset(3, topPadding: 100);
      expect(offsetAt3, closeTo(100 + h0 + h1 + h2, 0.01));

      // Measured height overrides estimated height in cumulative sum.
      estimator.recordMeasuredHeight(1, 200);
      final refinedOffsetAt3 = estimator.estimateLineTopOffset(
        3,
        topPadding: 100,
      );
      expect(refinedOffsetAt3, closeTo(100 + h0 + 200 + h2, 0.01));
      expect(h3, greaterThan(0));
    });

    test('narrower width wraps text taller than wider width', () {
      final lines = [
        LyricsLine(
          content:
              'This is a very long lyric line that definitely wraps across multiple rows on narrow viewports',
          startTimeMs: 0,
        ),
      ];
      final narrow = LyricsScrollLayoutEstimator()
        ..configure(
          lyricsIdentity: lines,
          lines: lines,
          contentWidth: 200,
          inactiveFontSize: 24,
          activeFontSize: 24,
          verticalPadding: 16,
          textScaler: TextScaler.noScaling,
        );
      final wide = LyricsScrollLayoutEstimator()
        ..configure(
          lyricsIdentity: lines,
          lines: lines,
          contentWidth: 1200,
          inactiveFontSize: 24,
          activeFontSize: 24,
          verticalPadding: 16,
          textScaler: TextScaler.noScaling,
        );

      expect(
        narrow.estimateLineHeight(0),
        greaterThan(wide.estimateLineHeight(0)),
      );
    });
  });

  group('computeLyricsTargetScrollOffset', () {
    test('frames overlapping dual-speaker span when it fits in viewport', () {
      final offset = computeLyricsTargetScrollOffset(
        currentOffset: 100,
        viewportHeight: 600,
        minScrollExtent: 0,
        maxScrollExtent: 2000,
        primaryLineTopInViewport: 360,
        primaryLineHeight: 60,
        activeSpanTopInViewport: 260,
        activeSpanBottomInViewport: 420, // 160px combined span
        anchorMode: LyricsScrollAnchorMode.centered,
        anchorFraction: 0.45,
      );

      // Desired top = 600*0.45 - 160/2 = 270 - 80 = 190
      // Target absolute top = 100 + 260 = 360
      // Offset = 360 - 190 = 170
      expect(offset, closeTo(170, 0.01));
    });

    test('shifts tall background-vocal line up to keep bottom visible', () {
      final offset = computeLyricsTargetScrollOffset(
        currentOffset: 200,
        viewportHeight: 400,
        minScrollExtent: 0,
        maxScrollExtent: 2000,
        primaryLineTopInViewport: 180,
        primaryLineHeight: 320,
        anchorMode: LyricsScrollAnchorMode.topBiased,
        topAnchorPadding: 120,
        topMargin: 16,
        bottomMargin: 24,
      );

      // Desired top starts at 120, projected bottom = 440 > 376 => shift up by 64 => 56 (>= topMargin 16)
      // Raw offset = (200 + 180) - 56 = 324
      expect(offset, closeTo(324, 0.01));
    });

    test('never pushes lead vocal above topMargin even when taller than viewport', () {
      final offset = computeLyricsTargetScrollOffset(
        currentOffset: 50,
        viewportHeight: 300,
        minScrollExtent: 0,
        maxScrollExtent: 2000,
        primaryLineTopInViewport: 100,
        primaryLineHeight: 500,
        anchorMode: LyricsScrollAnchorMode.centered,
        topMargin: 16,
        bottomMargin: 20,
      );

      // Clamped at topMargin=16 => (50+100) - 16 = 134
      expect(offset, closeTo(134, 0.01));
    });
  });
}
