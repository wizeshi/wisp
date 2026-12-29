// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/features/navigation/views/list/widgets/album_footer_info.dart';

void main() {
  group('formatAlbumReleaseDate', () {
    test('formats day, month, and year precision accurately', () {
      final date = DateTime(2022, 10, 21);
      expect(formatAlbumReleaseDate(date, precision: 'day'), 'October 21, 2022');
      expect(formatAlbumReleaseDate(date, precision: 'month'), 'October 2022');
      expect(formatAlbumReleaseDate(date, precision: 'year'), '2022');
    });

    test('hides epoch fallback and invalid sentinel dates', () {
      expect(formatAlbumReleaseDate(DateTime(1970, 1, 1)), isNull);
      expect(
        formatAlbumReleaseDate(DateTime.fromMillisecondsSinceEpoch(0)),
        isNull,
      );
      expect(formatAlbumReleaseDate(null), isNull);
    });
  });

  testWidgets('AlbumFooterInfo renders date and copyrights', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AlbumFooterInfo(
            releaseDate: DateTime(2024, 5, 17),
            releaseDatePrecision: 'day',
            label: 'Fallback Label',
            copyrights: const [
              '© 2024 Example Records',
              '℗ 2024 Example Records',
            ],
          ),
        ),
      ),
    );

    expect(find.text('May 17, 2024'), findsOneWidget);
    expect(find.text('© 2024 Example Records'), findsOneWidget);
    expect(find.text('℗ 2024 Example Records'), findsOneWidget);
    expect(find.text('Fallback Label'), findsNothing);
  });

  testWidgets('AlbumFooterInfo falls back to label when copyrights empty', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AlbumFooterInfo(
            releaseDate: DateTime(2021, 1, 1),
            releaseDatePrecision: 'year',
            label: 'Indie Label',
            copyrights: const [],
          ),
        ),
      ),
    );

    expect(find.text('2021'), findsOneWidget);
    expect(find.text('Indie Label'), findsOneWidget);
  });
}
