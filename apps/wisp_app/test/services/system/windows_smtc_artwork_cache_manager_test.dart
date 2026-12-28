// Copyright © 2026 wizeshi

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:wisp/services/system/windows_smtc_artwork_cache_manager.dart';

// Valid 1x1 VP8 WebP image (38 bytes).
final Uint8List _sampleWebPBytes = base64Decode(
  'UklGRh4AAABXRUJQVlA4TBEAAAAvAAAAAAfQ//73v/+BiOh/AAA=',
);

bool _startsWithJpeg(Uint8List bytes) =>
    bytes.length >= 3 &&
    bytes[0] == 0xFF &&
    bytes[1] == 0xD8 &&
    bytes[2] == 0xFF;

bool _startsWithPng(Uint8List bytes) =>
    bytes.length >= 8 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4E &&
    bytes[3] == 0x47;

class _FakeFileServiceResponse implements FileServiceResponse {
  _FakeFileServiceResponse(
    this._bytes, {
    required this.statusCode,
    required this.fileExtension,
    this.eTag,
    DateTime? validTill,
    this.onRead,
  }) : validTill = validTill ?? DateTime.utc(2027, 1, 1);

  final Uint8List _bytes;
  final void Function()? onRead;

  @override
  Stream<List<int>> get content {
    onRead?.call();
    return Stream<List<int>>.value(_bytes);
  }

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

class _FakeFileService extends FileService {
  _FakeFileService(this._response);

  final FileServiceResponse _response;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    return _response;
  }
}

Future<Uint8List> _readAll(Stream<List<int>> stream) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

void main() {
  test('JPEG bytes pass through unchanged with .jpg extension', () {
    final image = img.Image(width: 8, height: 8);
    final jpeg = Uint8List.fromList(img.encodeJpg(image));

    final result = normalizeSmtcArtworkBytes(
      jpeg,
      fallbackExtension: '.webp',
    );

    expect(identical(result.bytes, jpeg), isTrue);
    expect(result.fileExtension, '.jpg');
  });

  test('PNG bytes pass through unchanged with .png extension', () {
    final image = img.Image(width: 8, height: 8);
    final png = Uint8List.fromList(img.encodePng(image));

    final result = normalizeSmtcArtworkBytes(
      png,
      fallbackExtension: '',
    );

    expect(identical(result.bytes, png), isTrue);
    expect(result.fileExtension, '.png');
  });

  test('WebP bytes are converted to JPEG with .jpg extension', () {
    final result = normalizeSmtcArtworkBytes(
      _sampleWebPBytes,
      fallbackExtension: '.webp',
    );

    expect(_startsWithJpeg(result.bytes), isTrue);
    expect(result.fileExtension, '.jpg');
    final decoded = img.decodeJpg(result.bytes);
    expect(decoded, isNotNull);
    expect(decoded!.width, 1);
    expect(decoded.height, 1);
  });

  test('oversized non-JPEG/PNG image is resized to max 600px on longest edge', () {
    final large = img.Image(width: 1200, height: 800);
    final bmp = Uint8List.fromList(img.encodeBmp(large));

    final result = normalizeSmtcArtworkBytes(
      bmp,
      fallbackExtension: '.bmp',
    );

    expect(_startsWithJpeg(result.bytes), isTrue);
    expect(result.fileExtension, '.jpg');
    final decoded = img.decodeJpg(result.bytes);
    expect(decoded, isNotNull);
    expect(decoded!.width, 600);
    expect(decoded.height, 400);
  });

  test('unrecognized bytes fall back to original bytes and extension', () {
    final garbage = Uint8List.fromList([1, 2, 3, 4, 5]);

    final result = normalizeSmtcArtworkBytes(
      garbage,
      fallbackExtension: '.bin',
    );

    expect(identical(result.bytes, garbage), isTrue);
    expect(result.fileExtension, '.bin');
  });

  test('WindowsSmtcArtworkFileService passes through 304 without reading stream', () async {
    var readCalled = false;
    final fakeResponse = _FakeFileServiceResponse(
      Uint8List(0),
      statusCode: HttpStatus.notModified,
      fileExtension: '.webp',
      onRead: () => readCalled = true,
    );
    final service = WindowsSmtcArtworkFileService(
      inner: _FakeFileService(fakeResponse),
    );

    final response = await service.get('https://example.com/cover.webp');
    expect(identical(response, fakeResponse), isTrue);
    expect(readCalled, isFalse);
  });

  test('WindowsSmtcArtworkFileService converts 200 WebP response to JPEG and keeps metadata', () async {
    final validTill = DateTime.utc(2027, 6, 1);
    final fakeResponse = _FakeFileServiceResponse(
      _sampleWebPBytes,
      statusCode: HttpStatus.ok,
      fileExtension: '.webp',
      eTag: '"abc123"',
      validTill: validTill,
    );
    final service = WindowsSmtcArtworkFileService(
      inner: _FakeFileService(fakeResponse),
    );

    final response = await service.get('https://example.com/cover.webp');
    final outBytes = await _readAll(response.content);

    expect(response.statusCode, HttpStatus.ok);
    expect(response.eTag, '"abc123"');
    expect(response.validTill, validTill);
    expect(response.fileExtension, '.jpg');
    expect(response.contentLength, outBytes.length);
    expect(_startsWithJpeg(outBytes), isTrue);
  });

  test('WindowsSmtcArtworkFileService keeps 200 PNG bytes intact', () async {
    final png = Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 4)));
    final fakeResponse = _FakeFileServiceResponse(
      png,
      statusCode: HttpStatus.ok,
      fileExtension: '.webp',
    );
    final service = WindowsSmtcArtworkFileService(
      inner: _FakeFileService(fakeResponse),
    );

    final response = await service.get('https://example.com/cover');
    final outBytes = await _readAll(response.content);

    expect(response.fileExtension, '.png');
    expect(_startsWithPng(outBytes), isTrue);
    expect(outBytes, equals(png));
  });
}
