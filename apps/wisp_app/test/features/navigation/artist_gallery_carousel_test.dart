// Copyright © 2026 wizeshi

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/features/navigation/views/artist/view.dart';

Future<File> _writeTestPng(Directory dir, String name, int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFF3366CC),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(byteData!.buffer.asUint8List());
  image.dispose();
  return file;
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('wisp_gallery_carousel_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'ArtistGalleryCarousel adapts height to each image natural aspect ratio',
    (tester) async {
      late File landscapeFile;
      late File portraitFile;
      await tester.runAsync(() async {
        landscapeFile = await _writeTestPng(tempDir, 'landscape.png', 200, 100);
        portraitFile = await _writeTestPng(tempDir, 'portrait.png', 100, 200);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                child: ArtistGalleryCarousel(
                  images: [landscapeFile.path, portraitFile.path],
                  isMobile: false,
                ),
              ),
            ),
          ),
        ),
      );

      // Wait for real async file decoding + animated height settling.
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();

      final carouselFinder = find.byType(ArtistGalleryCarousel);
      final landscapeSize = tester.getSize(carouselFinder);
      expect(landscapeSize.width, closeTo(300, 0.5));
      expect(landscapeSize.height, closeTo(150, 1.0));

      // Navigate to the portrait image via PageView swipe.
      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();

      final portraitSize = tester.getSize(carouselFinder);
      expect(portraitSize.width, closeTo(300, 0.5));
      expect(portraitSize.height, closeTo(600, 1.0));
    },
  );
}
