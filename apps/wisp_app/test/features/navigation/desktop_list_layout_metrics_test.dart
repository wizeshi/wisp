// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/features/navigation/views/list/desktop/desktop_list_layout_metrics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopListLayoutMetrics', () {
    test('scales artwork and padding smoothly with pane width', () {
      final narrow = DesktopListLayoutMetrics.fromPane(
        paneWidth: 460,
        title: 'Favorites',
        isPlaylist: true,
        hasDatesAdded: true,
      );
      final wide = DesktopListLayoutMetrics.fromPane(
        paneWidth: 1200,
        title: 'Favorites',
        isPlaylist: true,
        hasDatesAdded: true,
      );

      expect(narrow.artworkSize, lessThan(wide.artworkSize));
      expect(narrow.isCompactHeader, isTrue);
      expect(narrow.stackOriginalActions, isTrue);
      expect(narrow.wrapActions, isTrue);
      expect(narrow.showAlbumColumn, isFalse);
      expect(narrow.showDateAddedColumn, isFalse);
      expect(narrow.showArtistColumn, isFalse);

      expect(wide.isCompactHeader, isFalse);
      expect(wide.stackOriginalActions, isFalse);
      expect(wide.wrapActions, isFalse);
      expect(wide.showAlbumColumn, isTrue);
      expect(wide.showDateAddedColumn, isTrue);
      expect(wide.showArtistColumn, isTrue);
    });

    test('scales title font size down for longer titles at same pane width', () {
      final shortTitle = DesktopListLayoutMetrics.fromPane(
        paneWidth: 900,
        title: 'Chill',
        isPlaylist: true,
        hasDatesAdded: false,
      );
      final longTitle = DesktopListLayoutMetrics.fromPane(
        paneWidth: 900,
        title: 'An Extraordinarily Long Playlist Name For Late Night Deep Focus Sessions',
        isPlaylist: true,
        hasDatesAdded: false,
      );

      expect(longTitle.titleFontSize, lessThan(shortTitle.titleFontSize));
      expect(longTitle.titleFontSize, greaterThanOrEqualTo(22.0));
    });

    test('hides Date added column when hasDatesAdded is false', () {
      final metrics = DesktopListLayoutMetrics.fromPane(
        paneWidth: 1400,
        title: 'Mix',
        isPlaylist: true,
        hasDatesAdded: false,
      );
      expect(metrics.showDateAddedColumn, isFalse);
      expect(metrics.showAlbumColumn, isTrue);
    });
  });
}
