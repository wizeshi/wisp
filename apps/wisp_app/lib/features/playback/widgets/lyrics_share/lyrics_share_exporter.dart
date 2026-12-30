// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:wisp/core/l10n/app_locale_service.dart';
import 'package:wisp/l10n/app_localizations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';

/// Captures and exports a [LyricsShareCard] rendered inside a [RepaintBoundary].
class LyricsShareExporter {
  LyricsShareExporter._();

  /// Ensures cover art is decoded before rasterization so captured PNGs never
  /// render a blank thumbnail.
  static Future<void> precacheCover(
    BuildContext context,
    String imageUrl,
  ) async {
    final provider = ArtworkSource.fromUrl(imageUrl).toImageProvider();
    if (provider == null) return;
    try {
      await precacheImage(provider, context).timeout(
        const Duration(seconds: 4),
      );
    } catch (_) {
      // Proceed even if artwork precache times out; fallback renders cleanly.
    }
  }

  /// Captures [boundaryKey] into crisp PNG bytes at [pixelRatio].
  static Future<Uint8List> capturePng(
    GlobalKey boundaryKey, {
    double pixelRatio = 3.0,
  }) async {
    // Wait a frame so any recent state/image updates are fully painted.
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) => completer.complete());
    await completer.future;

    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) {
      throw StateError('Share card boundary is not ready for capture.');
    }

    final image = await renderObject.toImage(pixelRatio: pixelRatio);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('Failed to encode lyrics share image as PNG.');
      }
      return byteData.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  static String buildFileName(GenericSong track) {
    final raw = '${track.title}_lyrics'.replaceAll(
      RegExp(r'[<>:"/\\|?*\x00-\x1F]+'),
      '_',
    );
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), '_');
    final safe = trimmed.isEmpty ? 'wisp_lyrics' : trimmed;
    return '$safe.png';
  }

  /// Writes PNG bytes to the system clipboard using `pasteboard`.
  static Future<void> copyImageToClipboard(Uint8List pngBytes) async {
    await Pasteboard.writeImage(pngBytes);
  }

  /// Prompts the user to save the PNG via `file_picker`.
  static Future<bool> savePng({
    required Uint8List pngBytes,
    required GenericSong track,
  }) async {
    final saved = await FilePicker.saveFile(
      dialogTitle: lookupAppLocalizations(
        AppLocaleService.instance.current.uiLocale,
      ).lyricsSaveImageTitle,
      fileName: buildFileName(track),
      bytes: pngBytes,
      mimeType: 'image/png',
      type: FileType.custom,
      allowedExtensions: const ['png'],
    );
    return saved != null;
  }

  /// Opens the native OS share sheet via `share_plus`.
  static Future<void> sharePng({
    required Uint8List pngBytes,
    required GenericSong track,
    Rect? sharePositionOrigin,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final filePath = p.join(tempDir.path, buildFileName(track));
    final file = File(filePath);
    await file.writeAsBytes(pngBytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(filePath, mimeType: 'image/png')],
        text: '${track.title} — ${track.artists.map((a) => a.name).join(', ')}',
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }
}
