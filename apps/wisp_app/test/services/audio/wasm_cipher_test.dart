// Copyright © 2026 wizeshi

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/audio/audio_storage_service.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';
import 'package:wisp/services/audio/streaming_server.dart';
import 'package:wisp/services/audio/wasm_cipher_runtime.dart';

Directory _resolveSpotifyCartridgeDir() {
  final d1 = Directory(p.join(Directory.current.path, 'cartridges', 'audio', 'spotify'));
  if (d1.existsSync()) return d1;
  final d2 = Directory(p.join(Directory.current.path, '..', '..', 'cartridges', 'audio', 'spotify'));
  if (d2.existsSync()) return d2;
  return d1;
}

void main() {
  const refLicenseHex = '0a10000102030405060708090a0b0c0d0e0f120401000000';
  const refOutputHex =
      '3bd34baac741ef271af190dd480e4a2463c9ebbd1c641c0df536e78130f4ab5d'
      '9a536252a40c7bb4e18bdc605752e613402d3244d96af6f13d896b1b87cb2556';

  group('resolveCartridgeWasmPath security checks', () {
    late Directory tempRoot;
    late Directory cartridgeDir;

    setUp(() {
      tempRoot = Directory.systemTemp.createTempSync('wisp_wasm_path_test_');
      cartridgeDir = Directory(p.join(tempRoot.path, 'spotify'))..createSync(recursive: true);
      File(p.join(cartridgeDir.path, 'playplay.wasm')).writeAsBytesSync([0, 97, 115, 109]);
      final otherDir = Directory(p.join(tempRoot.path, 'other'))..createSync(recursive: true);
      File(p.join(otherDir.path, 'evil.wasm')).writeAsBytesSync([0, 97, 115, 109]);
      File(p.join(cartridgeDir.path, 'notwasm.dll')).writeAsBytesSync([1, 2, 3]);
    });

    tearDown(() {
      try {
        tempRoot.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('accepts valid module inside cartridge directory', () async {
      final resolved = await resolveCartridgeWasmPath(
        cartridgeDir: cartridgeDir.path,
        wasmModule: 'playplay.wasm',
      );
      expect(p.basename(resolved), equals('playplay.wasm'));
    });

    test('rejects parent traversal, absolute paths, and non-wasm extensions', () async {
      await expectLater(
        resolveCartridgeWasmPath(
          cartridgeDir: cartridgeDir.path,
          wasmModule: '../other/evil.wasm',
        ),
        throwsArgumentError,
      );
      await expectLater(
        resolveCartridgeWasmPath(
          cartridgeDir: cartridgeDir.path,
          wasmModule: p.join(tempRoot.path, 'other', 'evil.wasm'),
        ),
        throwsArgumentError,
      );
      await expectLater(
        resolveCartridgeWasmPath(
          cartridgeDir: cartridgeDir.path,
          wasmModule: 'notwasm.dll',
        ),
        throwsArgumentError,
      );
      await expectLater(
        resolveCartridgeWasmPath(
          cartridgeDir: cartridgeDir.path,
          wasmModule: '',
        ),
        throwsArgumentError,
      );
    });
  });

  group('WasmCipherEngine with playplay.wasm', () {
    late String wasmPath;
    late WasmCipherEngine engine;

    setUpAll(() {
      final dir = _resolveSpotifyCartridgeDir();
      final file = File(p.join(dir.path, 'playplay.wasm'));
      expect(file.existsSync(), isTrue, reason: 'playplay.wasm must be built first');
      wasmPath = file.absolute.path;
      engine = WasmCipherEngine();
    });

    tearDownAll(() {
      engine.dispose();
    });

    test('matches exact PlayPlay reference vector', () async {
      final license = JumoCryptoUtils.hexToBytes(refLicenseHex);
      final streamId = await engine.openStream(
        canonicalWasmPath: wasmPath,
        configBytes: license,
      );
      try {
        final input = Uint8List.fromList(List.generate(64, (i) => (i * 3) & 0xff));
        final out = engine.decryptChunk(streamId, 0, input);
        expect(out, equals(JumoCryptoUtils.hexToBytes(refOutputHex)));
      } finally {
        engine.closeStream(streamId);
      }
    });

    test('piecewise alignMod=16 alignRem=8 matches whole-buffer decrypt', () async {
      final license = JumoCryptoUtils.hexToBytes(refLicenseHex);
      final total = 65536;
      final original = Uint8List.fromList(
        List.generate(total, (i) => (i * 31 + 7) & 0xff),
      );

      final s1 = await engine.openStream(canonicalWasmPath: wasmPath, configBytes: license);
      final whole = engine.decryptChunk(s1, 0, original);
      engine.closeStream(s1);

      final s2 = await engine.openStream(canonicalWasmPath: wasmPath, configBytes: license);
      try {
        final rebuilt = BytesBuilder(copy: false);
        var offset = 0;
        while (offset < total) {
          final end = offset + 4096 >= total
              ? total
              : ((offset + 4096 - 8) ~/ 16) * 16 + 8;
          final part = Uint8List.sublistView(original, offset, end);
          rebuilt.add(engine.decryptChunk(s2, offset, Uint8List.fromList(part)));
          offset = end;
        }
        expect(rebuilt.toBytes(), equals(whole));
      } finally {
        engine.closeStream(s2);
      }
    });

    test('rejects invalid PlayPlay license length with descriptive error', () async {
      await expectLater(
        engine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: Uint8List(10),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('24 bytes'),
        )),
      );
    });
  });

  group('AudioStreamingProxy wasm-cipher end-to-end', () {
    late HttpServer mockCdn;
    late Directory tempDir;
    late Uint8List plainOgg;
    late Uint8List encryptedOgg;
    late Uint8List garbagePayload;

    setUpAll(() async {
      final cartridgeDir = _resolveSpotifyCartridgeDir();
      final wasmPath = File(p.join(cartridgeDir.path, 'playplay.wasm')).absolute.path;

      // Build a synthetic Ogg payload (> 4KB) and encrypt it using playplay.wasm
      // (XOR stream cipher is its own inverse).
      final oggHeader = utf8.encode('OggS');
      plainOgg = Uint8List(8192);
      plainOgg.setRange(0, oggHeader.length, oggHeader);
      for (var i = oggHeader.length; i < plainOgg.length; i++) {
        plainOgg[i] = (i * 17 + 3) & 0xff;
      }

      final encEngine = WasmCipherEngine();
      try {
        final sid = await encEngine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: JumoCryptoUtils.hexToBytes(refLicenseHex),
        );
        encryptedOgg = encEngine.decryptChunk(sid, 0, plainOgg);
        encEngine.closeStream(sid);
      } finally {
        encEngine.dispose();
      }
      garbagePayload = Uint8List.fromList(List.filled(2048, 0x42));

      mockCdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      mockCdn.listen((req) async {
        final data = req.uri.path == '/bad' ? garbagePayload : encryptedOgg;
        final range = req.headers.value('range');
        if (range != null && range.startsWith('bytes=')) {
          final start = int.tryParse(range.substring(6).split('-').first) ?? 0;
          final slice = data.sublist(start);
          req.response.statusCode = 206;
          req.response.headers.set('content-range', 'bytes $start-${data.length - 1}/${data.length}');
          req.response.headers.set('content-length', slice.length.toString());
          // Send in small unaligned chunks to exercise alignMod/alignRem buffering.
          for (var i = 0; i < slice.length; i += 500) {
            final end = (i + 500).clamp(0, slice.length);
            req.response.add(slice.sublist(i, end));
          }
          await req.response.close();
          return;
        }
        req.response.statusCode = 200;
        req.response.add(data);
        await req.response.close();
      });

      tempDir = Directory.systemTemp.createTempSync('wisp_wasm_proxy_test_');
      final storage = AudioStorageService.instance;
      storage.resetForTesting();
      SharedPreferences.setMockInitialValues({});
      await storage.initialize(
        supportDirectory: tempDir,
        cacheDirectory: tempDir,
      );

      AudioSourceManager.instance.registerCartridgeDirectoryForTesting(
        'spotify',
        cartridgeDir.absolute.path,
      );
      await AudioStreamingProxy.instance.start();
    });

    tearDownAll(() async {
      await AudioStreamingProxy.instance.stop();
      await mockCdn.close(force: true);
      AudioSourceManager.instance.resetForTesting();
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('decrypts Ogg stream, caches it, and serves 206 Range on replay', () async {
      final proxy = AudioStreamingProxy.instance;
      final proxyUrl = proxy.buildProxyUrl(
        trackId: 'wasm_test_track',
        videoId: 'wasm_test_vid',
        trackTitle: 'WASM Track',
        artistName: 'WASM Artist',
        cartridgeId: 'spotify',
        targetUrl: 'http://127.0.0.1:${mockCdn.port}/good',
        customData: {
          'cipher': {
            'algorithm': 'wasm-cipher',
            'wasmModule': 'playplay.wasm',
            'configHex': refLicenseHex,
            'format': 'ogg',
            'alignMod': 16,
            'alignRem': 8,
            'validateAudioMagic': true,
          },
        },
      );

      final client = http.Client();
      try {
        // First request: live WASM decrypt stream
        final res1 = await client.get(Uri.parse(proxyUrl));
        expect(res1.statusCode, equals(200));
        expect(res1.headers['content-type'], equals('audio/ogg'));
        expect(res1.bodyBytes, equals(plainOgg));

        // Wait briefly for .part -> final cache registration
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Second request: served from cache with 206 Partial Content
        final req2 = http.Request('GET', Uri.parse(proxyUrl))
          ..headers['range'] = 'bytes=0-3';
        final streamed2 = await client.send(req2);
        final res2 = await http.Response.fromStream(streamed2);
        expect(res2.statusCode, equals(206));
        expect(res2.headers['content-range'], equals('bytes 0-3/${plainOgg.length}'));
        expect(utf8.decode(res2.bodyBytes), equals('OggS'));
      } finally {
        client.close();
      }
    });

    test('rejects invalid audio magic without poisoning cache', () async {
      final proxy = AudioStreamingProxy.instance;
      final proxyUrl = proxy.buildProxyUrl(
        trackId: 'wasm_bad_track',
        videoId: 'wasm_bad_vid',
        trackTitle: 'Bad Track',
        artistName: 'Bad Artist',
        cartridgeId: 'spotify',
        targetUrl: 'http://127.0.0.1:${mockCdn.port}/bad',
        customData: {
          'cipher': {
            'algorithm': 'wasm-cipher',
            'wasmModule': 'playplay.wasm',
            'configHex': refLicenseHex,
            'format': 'ogg',
            'alignMod': 16,
            'alignRem': 8,
            'validateAudioMagic': true,
          },
        },
      );

      final client = http.Client();
      try {
        final res = await client.get(Uri.parse(proxyUrl));
        expect(res.statusCode, greaterThanOrEqualTo(500));
        expect(AudioStorageService.instance.isTrackCached('wasm_bad_track'), isFalse);
      } finally {
        client.close();
      }
    });
  });
}
