// Copyright © 2026 wizeshi

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/audio/audio_storage_service.dart';
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';
import 'package:wisp/services/audio/streaming_server.dart';

void main() {
  group('Generic AES-CTR Proxy Decryption Tests', () {
    test('AES-128-CTR decrypts audio chunks and removes leading skipBytes header', () {
      const keyHex = '0123456789abcdef0123456789abcdef';
      const ivHex = '72e067fbddcbcf77ebe8bc643f630d93';
      const skipBytes = 167;

      final keyBytes = JumoCryptoUtils.hexToBytes(keyHex);
      final ivBytes = JumoCryptoUtils.hexToBytes(ivHex);

      final oggMagic = utf8.encode('OggS');
      final payload = Uint8List(skipBytes + oggMagic.length + 100);
      for (var i = 0; i < skipBytes; i++) {
        payload[i] = 0xAA;
      }
      payload.setRange(skipBytes, skipBytes + oggMagic.length, oggMagic);

      final encryptCipher = CTRStreamCipher(AESEngine());
      encryptCipher.init(true, ParametersWithIV(KeyParameter(keyBytes), ivBytes));
      final encryptedCdnBytes = encryptCipher.process(payload);

      final decryptCipher = CTRStreamCipher(AESEngine());
      decryptCipher.init(false, ParametersWithIV(KeyParameter(keyBytes), ivBytes));

      final decrypted = decryptCipher.process(encryptedCdnBytes);
      expect(decrypted.length, equals(payload.length));

      final strippedAudio = decrypted.sublist(skipBytes);
      expect(strippedAudio.sublist(0, 4), equals(oggMagic));
    });

    test('AudioStreamingProxy serves cached decrypted files with HTTP 206 Partial Content for Range requests', () async {
      final proxy = AudioStreamingProxy.instance;
      await proxy.start();

      final tempDir = Directory.systemTemp.createTempSync('wisp_proxy_test_');
      final audioDir = Directory('${tempDir.path}/audio_cache')..createSync(recursive: true);
      final testAudioFile = File('${audioDir.path}/cached_track.ogg');
      final dummyAudioBytes = utf8.encode('OggS_test_audio_payload_content_for_range_checking!');
      testAudioFile.writeAsBytesSync(dummyAudioBytes);

      final storage = AudioStorageService.instance;
      storage.resetForTesting();
      SharedPreferences.setMockInitialValues({});
      await storage.initialize(
        supportDirectory: tempDir,
        cacheDirectory: tempDir,
      );

      final cipherData = {
        'cipher': {
          'algorithm': 'aes-128-ctr',
          'format': 'ogg',
          'keyHex': '0123456789abcdef0123456789abcdef',
          'ivHex': '72e067fbddcbcf77ebe8bc643f630d93',
          'skipBytes': 0,
        }
      };

      final proxyUrl = proxy.buildProxyUrl(
        trackId: 'range_test_track',
        videoId: 'spotify_range_vid',
        trackTitle: 'Range Track',
        artistName: 'Range Artist',
        targetUrl: 'https://example.com/audio',
        customData: cipherData,
      );

      final tempPart = File('${tempDir.path}/temp.part')..writeAsBytesSync(dummyAudioBytes);
      await storage.registerCompletedDownload(
        trackId: 'range_test_track',
        videoId: 'spotify_range_vid',
        tempPartPath: tempPart.path,
        finalFilePath: testAudioFile.path,
        trackTitle: 'Range Track',
        artistName: 'Range Artist',
        isUserDownload: false,
      );

      final client = http.Client();
      try {
        final req = http.Request('GET', Uri.parse(proxyUrl))
          ..headers['range'] = 'bytes=0-3';
        final streamed = await client.send(req);
        final res = await http.Response.fromStream(streamed);

        expect(res.statusCode, equals(206));
        expect(res.headers['content-range'], equals('bytes 0-3/${dummyAudioBytes.length}'));
        expect(utf8.decode(res.bodyBytes), equals('OggS'));
      } finally {
        client.close();
      }

      await proxy.stop();
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });
  });

  File resolveCartridgeFile(String relPath) {
    final f1 = File(relPath);
    if (f1.existsSync()) return f1;
    final f2 = File('../../$relPath');
    if (f2.existsSync()) return f2;
    return f1;
  }

  group('Spotify Audio Cartridge Manifest & Spec Tests (PlayPlay v5)', () {
    test('manifest.json conforms to PlayPlay v5 WASM cartridge specification', () {
      final manifestFile = resolveCartridgeFile('cartridges/audio/spotify/manifest.json');
      expect(manifestFile.existsSync(), isTrue, reason: 'manifest.json must exist');

      final json = jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
      expect(json['id'], equals('spotify'));
      expect(json['name'], equals('Spotify'));
      expect(json['version'], equals('2.0.8'));
      expect(json['type'], equals('audio'));
      expect(json['entry'], equals('index.js'));
      expect(json['priority'], equals(75));
      expect(json['supportsEpisodes'], isTrue);
      expect(json['service'], equals('spotify'));
      expect(json['dependencies'], contains('auth/spotify'));
      expect(
        json['supportedQualities'],
        containsAll(['standard', 'high', 'lossless', 'hiRes']),
      );
      expect(
        json['files'],
        containsAll(['icon.svg', 'index.js', 'manifest.json', 'playplay.wasm', 'NOTICE.md']),
      );
    });

    test('cartridge assets exist and index.js uses PlayPlay v5 wasm-cipher', () {
      final iconFile = resolveCartridgeFile('cartridges/audio/spotify/icon.svg');
      final indexFile = resolveCartridgeFile('cartridges/audio/spotify/index.js');
      final wasmFile = resolveCartridgeFile('cartridges/audio/spotify/playplay.wasm');
      final noticeFile = resolveCartridgeFile('cartridges/audio/spotify/NOTICE.md');
      expect(iconFile.existsSync(), isTrue);
      expect(indexFile.existsSync(), isTrue);
      expect(wasmFile.existsSync(), isTrue);
      expect(noticeFile.existsSync(), isTrue);

      final indexContent = indexFile.readAsStringSync();
      expect(indexContent.contains('searchAudio'), isTrue);
      expect(indexContent.contains('getStreamUrl'), isTrue);
      expect(indexContent.contains('wasm-cipher'), isTrue);
      expect(indexContent.contains('playplay.wasm'), isTrue);
      expect(indexContent.contains('/playplay/v1/key/'), isTrue);
      expect(indexContent.contains('/track-playback/v1/media/'), isTrue);
      expect(indexContent.contains('131202781'), isTrue);
      expect(indexContent.contains('X-Client-Id'), isTrue);
      expect(indexContent.contains('Time-Zone'), isTrue);
      expect(indexContent.contains('Accept-Language'), isTrue);
      expect(indexContent.contains('Sec-Fetch-Site'), isTrue);
      expect(indexContent.contains('skipBytes: isFlac ? 0 : 167'), isTrue);
      expect(indexContent.contains('wisp.audio.resolveKey'), isFalse);
      expect(indexContent.contains('72e067fbddcbcf77ebe8bc643f630d93'), isFalse);
    });
  });
}
