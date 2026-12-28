// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:image/image.dart' as img;
import 'package:wisp/core/network/app_http_client.dart';

const int _maxSmtcArtworkDimension = 600;
const int _smtcJpegQuality = 92;

bool _isJpegBytes(Uint8List bytes) {
  return bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;
}

bool _isPngBytes(Uint8List bytes) {
  return bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A;
}

/// Normalizes artwork bytes for Windows SMTC display.
///
/// JPEG and PNG payloads are returned unchanged with canonical extensions.
/// Other formats (such as WebP, GIF, or BMP) are decoded and re-encoded to
/// JPEG (clamped to [_maxSmtcArtworkDimension] on the longest edge). If
/// decoding fails, the original bytes and [fallbackExtension] are returned.
({Uint8List bytes, String fileExtension}) normalizeSmtcArtworkBytes(
  Uint8List bytes, {
  required String fallbackExtension,
}) {
  if (_isJpegBytes(bytes)) {
    return (bytes: bytes, fileExtension: '.jpg');
  }
  if (_isPngBytes(bytes)) {
    return (bytes: bytes, fileExtension: '.png');
  }

  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    return (bytes: bytes, fileExtension: fallbackExtension);
  }

  final resized = (decoded.width > _maxSmtcArtworkDimension ||
          decoded.height > _maxSmtcArtworkDimension)
      ? (decoded.width >= decoded.height
          ? img.copyResize(
              decoded,
              width: _maxSmtcArtworkDimension,
              interpolation: img.Interpolation.linear,
            )
          : img.copyResize(
              decoded,
              height: _maxSmtcArtworkDimension,
              interpolation: img.Interpolation.linear,
            ))
      : decoded;

  final encoded = img.encodeJpg(resized, quality: _smtcJpegQuality);
  return (bytes: Uint8List.fromList(encoded), fileExtension: '.jpg');
}

class _NormalizedFileServiceResponse implements FileServiceResponse {
  _NormalizedFileServiceResponse(
    this._bytes, {
    required this.statusCode,
    required this.validTill,
    required this.eTag,
    required this.fileExtension,
  });

  final Uint8List _bytes;

  @override
  Stream<List<int>> get content => Stream<List<int>>.value(_bytes);

  @override
  int get contentLength => _bytes.length;

  @override
  final int statusCode;

  @override
  final DateTime validTill;

  @override
  final String? eTag;

  @override
  final String fileExtension;
}

/// [FileService] that converts non-JPEG/PNG artwork (such as WebP) to JPEG
/// off the UI isolate before caching it for Windows SMTC.
class WindowsSmtcArtworkFileService extends FileService {
  WindowsSmtcArtworkFileService({FileService? inner})
    : _inner = inner ?? HttpFileService(httpClient: AppHttpClient.instance.client);

  final FileService _inner;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final response = await _inner.get(url, headers: headers);
    if (response.statusCode != HttpStatus.ok &&
        response.statusCode != HttpStatus.accepted) {
      return response;
    }

    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.content) {
      builder.add(chunk);
    }
    final rawBytes = builder.takeBytes();

    final ({Uint8List bytes, String fileExtension}) normalized;
    if (_isJpegBytes(rawBytes)) {
      normalized = (bytes: rawBytes, fileExtension: '.jpg');
    } else if (_isPngBytes(rawBytes)) {
      normalized = (bytes: rawBytes, fileExtension: '.png');
    } else {
      final fallbackExtension = response.fileExtension;
      normalized = await Isolate.run(
        () => normalizeSmtcArtworkBytes(
          rawBytes,
          fallbackExtension: fallbackExtension,
        ),
      );
    }

    return _NormalizedFileServiceResponse(
      normalized.bytes,
      statusCode: response.statusCode,
      validTill: response.validTill,
      eTag: response.eTag,
      fileExtension: normalized.fileExtension,
    );
  }
}

/// Dedicated cache manager for `audio_service` on Windows that ensures cached
/// SMTC artwork is stored in a Windows-supported format (JPEG or PNG).
class WindowsSmtcArtworkCacheManager extends CacheManager {
  WindowsSmtcArtworkCacheManager._()
    : super(
        Config(
          cacheKey,
          stalePeriod: const Duration(days: 14),
          maxNrOfCacheObjects: 150,
          fileService: WindowsSmtcArtworkFileService(),
        ),
      );

  static const String cacheKey = 'wisp_smtc_artwork_v1';

  static final WindowsSmtcArtworkCacheManager instance =
      WindowsSmtcArtworkCacheManager._();
}
