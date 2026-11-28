// Copyright © 2026 wizeshi

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';

void main() {
  group('ArtworkSource.fromUrl', () {
    testWidgets('parses Windows drive, UNC, file://, and POSIX paths as local File images', (
      tester,
    ) async {
      for (final localPath in const [
        r'C:\Users\wizeshi\cover.png',
        'D:/Music/album/art.jpg',
        r'\\fileserver\music\folder\cover.webp',
        'file:///tmp/wisp_cover.png',
        '/var/tmp/wisp_cover.png',
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Spotify),
            home: Scaffold(
              body: ArtworkThumbnail(
                source: ArtworkSource.fromUrl(localPath),
                size: ArtworkSize.small,
              ),
            ),
          ),
        );

        final imageFinder = find.byType(Image);
        expect(imageFinder, findsOneWidget, reason: 'Failed for $localPath');
        final imageWidget = tester.widget<Image>(imageFinder);
        expect(
          imageWidget.image,
          isA<ResizeImage>(),
          reason: 'Expected ResizeImage for $localPath',
        );
        final resized = imageWidget.image as ResizeImage;
        expect(
          resized.imageProvider,
          isA<FileImage>(),
          reason: 'Expected FileImage inside ResizeImage for $localPath',
        );
        expect(find.byType(CachedNetworkImage), findsNothing);
      }
    });

    testWidgets('parses HTTP(S) URLs as CachedNetworkImage', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: ArtworkThumbnail(
              source: ArtworkSource.fromUrl('https://example.com/art.jpg'),
              size: ArtworkSize.small,
            ),
          ),
        ),
      );

      expect(find.byType(CachedNetworkImage), findsOneWidget);
    });

    testWidgets('falls back cleanly for empty or null URLs', (tester) async {
      for (final empty in const [null, '']) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Spotify),
            home: Scaffold(
              body: ArtworkThumbnail(
                source: ArtworkSource.fromUrl(empty),
                size: ArtworkSize.small,
              ),
            ),
          ),
        );

        expect(find.byIcon(Icons.music_note), findsOneWidget);
        expect(find.byType(CachedNetworkImage), findsNothing);
      }
    });
  });

  group('ArtworkThumbnail tokens integration', () {
    testWidgets('uses WispStyleTokens.artworkRadius as default rounded radius', (
      tester,
    ) async {
      for (final style in AppStyle.values) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(style),
            theme: AppTheme.dark(appStyle: style),
            home: Scaffold(
              body: ArtworkThumbnail(
                source: ArtworkSource.fromUrl('https://example.com/art.jpg'),
                size: ArtworkSize.medium,
              ),
            ),
          ),
        );

        final clipRRect = tester.widget<ClipRRect>(find.byType(ClipRRect));
        expect(
          clipRRect.borderRadius,
          equals(WispStyleTokens.fromStyle(style).artworkRadius),
          reason: 'Radius mismatch for $style',
        );
      }
    });

    testWidgets('keeps stable decode cache dimensions when resizing unconstrained full cover', (
      tester,
    ) async {
      Widget buildAtSize(double side) => MaterialApp(
        theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
        home: Scaffold(
          body: SizedBox(
            width: side,
            height: side,
            child: ArtworkThumbnail(
              source: ArtworkSource.fromUrl('https://example.com/album.jpg'),
              size: ArtworkSize.full,
              width: double.infinity,
              height: double.infinity,
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              useOldImageOnUrlChange: true,
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildAtSize(360));
      final largeImage = tester.widget<CachedNetworkImage>(
        find.byType(CachedNetworkImage),
      );

      await tester.pumpWidget(buildAtSize(64));
      final compactImage = tester.widget<CachedNetworkImage>(
        find.byType(CachedNetworkImage),
      );

      expect(compactImage.memCacheWidth, equals(largeImage.memCacheWidth));
      expect(compactImage.memCacheHeight, equals(largeImage.memCacheHeight));
    });
  });
}
