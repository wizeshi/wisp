// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/features/playback/widgets/animated_lyrics_preview.dart';
import 'package:wisp/shared/widgets/lyrics/lyrics_shared_widgets.dart';

void main() {
  testWidgets(
    'AnimatedLyricsPreviewList wraps without ellipsis and renders dual-speaker + background vocals',
    (tester) async {
      final positionNotifier = ValueNotifier<int>(1500);
      addTearDown(positionNotifier.dispose);

      final lines = [
        LyricsLine(
          content: 'First singer very long line that should wrap naturally instead of truncating',
          startTimeMs: 1000,
          endTimeMs: 4000,
          speaker: LyricSpeaker.left,
          background: [
            BackgroundVocalLine(
              content: 'yeah yeah',
              startTimeMs: 1200,
              endTimeMs: 2800,
            ),
          ],
        ),
        LyricsLine(
          content: 'Second speaker',
          startTimeMs: 1400,
          endTimeMs: 4500,
          speaker: LyricSpeaker.right,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 240,
              child: AnimatedLyricsPreviewList(
                lines: lines,
                resetKey: 'track-1',
                activeIndices: const {0, 1},
                positionMsListenable: positionNotifier,
                enableWordFill: false,
                textStyle: const TextStyle(fontSize: 15, color: Colors.white),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(LyricsBackgroundVocals), findsOneWidget);
      expect(find.textContaining('yeah yeah'), findsOneWidget);

      final rightSpeakerText = tester.widget<Text>(
        find.text('Second speaker'),
      );
      expect(rightSpeakerText.textAlign, TextAlign.right);

      final leftSpeakerText = tester.widget<Text>(
        find.text(lines.first.content),
      );
      expect(leftSpeakerText.overflow, isNot(TextOverflow.ellipsis));
      expect(leftSpeakerText.softWrap, isTrue);
      expect(leftSpeakerText.maxLines, isNull);
    },
  );

  testWidgets(
    'AnimatedLyricsPreviewList renders cleanly without external positionMsListenable or Providers',
    (tester) async {
      final lines = [
        LyricsLine(
          content: 'Smooth karaoke preview line',
          startTimeMs: 0,
          endTimeMs: 3000,
          words: [
            LyricsWord(content: 'Smooth', startTimeMs: 0, endTimeMs: 800),
            LyricsWord(content: 'karaoke', startTimeMs: 800, endTimeMs: 1800),
            LyricsWord(content: 'preview', startTimeMs: 1800, endTimeMs: 2500),
            LyricsWord(content: 'line', startTimeMs: 2500, endTimeMs: 3000),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 280,
              child: AnimatedLyricsPreviewList(
                lines: lines,
                resetKey: 'track-internal-ticker',
                activeIndices: const {0},
                enableWordFill: true,
                textStyle: const TextStyle(fontSize: 15, color: Colors.white),
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Smooth karaoke preview line'), findsWidgets);
    },
  );
}
