// Copyright © 2026 wizeshi

import 'dart:async';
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
  const refLicenseHex = '0a1014f2da22259bec7c2bd1aa4e3d70c5011204b8c1648f';
  const refOutputHex =
      '4bffef38ce2cb20ea8209b6772a768e51d70bc9bc30c706352488b81ee31d15d'
      '799d0664caecebbeae65bde49554391b5cf7afc8f1b8348f857a7b91e11dd82e';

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

    test('disposes idle WASM worker after timeout and respawns on next stream', () async {
      final proxy = AudioStreamingProxy.instance;
      proxy.setWasmIdleTimeoutForTesting(const Duration(milliseconds: 250));
      addTearDown(proxy.resetWasmIdleTimeoutForTesting);

      String buildUncachedUrl(String trackId) => proxy.buildProxyUrl(
            trackId: trackId,
            videoId: '${trackId}_vid',
            trackTitle: 'Idle Test',
            artistName: 'WASM Artist',
            cartridgeId: 'spotify',
            targetUrl: 'http://127.0.0.1:${mockCdn.port}/good',
            spool: false,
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
        // Stream 1 brings up the worker and completes.
        final res1 = await client.get(Uri.parse(buildUncachedUrl('wasm_idle_1')));
        expect(res1.statusCode, equals(200));
        expect(res1.bodyBytes, equals(plainOgg));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(proxy.activeWasmStreamCount, equals(0));
        expect(proxy.hasActiveWasmWorker, isTrue);

        // Stream 2 starts before timeout expires and cancels teardown.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final res2 = await client.get(Uri.parse(buildUncachedUrl('wasm_idle_2')));
        expect(res2.statusCode, equals(200));
        expect(res2.bodyBytes, equals(plainOgg));
        expect(proxy.hasActiveWasmWorker, isTrue);

        // After timeout elapses with no active streams, worker is disposed.
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(proxy.activeWasmStreamCount, equals(0));
        expect(proxy.hasActiveWasmWorker, isFalse);

        // Stream 3 transparently respawns the worker and decrypts identically.
        final res3 = await client.get(Uri.parse(buildUncachedUrl('wasm_idle_3')));
        expect(res3.statusCode, equals(200));
        expect(res3.bodyBytes, equals(plainOgg));
        expect(proxy.hasActiveWasmWorker, isTrue);
      } finally {
        client.close();
      }
    });

    test('decoupled spool finishes and closes WASM handle while client is paused, then tails disk cleanly', () async {
      final proxy = AudioStreamingProxy.instance;
      proxy.setWasmLiveBufferCapForTesting(512);
      addTearDown(proxy.resetWasmLiveBufferCapForTesting);

      final proxyUrl = proxy.buildProxyUrl(
        trackId: 'wasm_tail_track',
        videoId: 'wasm_tail_vid',
        trackTitle: 'Tail Test',
        artistName: 'WASM Artist',
        cartridgeId: 'spotify',
        targetUrl: 'http://127.0.0.1:${mockCdn.port}/good',
        spool: true,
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

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final req = await client.getUrl(Uri.parse(proxyUrl));
      final resp = await req.close();
      expect(resp.statusCode, equals(200));

      final received = BytesBuilder(copy: false);
      final paused = Completer<void>();
      final done = Completer<void>();
      late StreamSubscription<List<int>> sub;
      sub = resp.listen(
        (chunk) {
          received.add(chunk);
          if (!paused.isCompleted) {
            sub.pause();
            paused.complete();
          }
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
        onError: (e, st) {
          if (!done.isCompleted) done.completeError(e, st);
        },
      );

      await paused.future.timeout(const Duration(seconds: 5));
      // Wait for decoupled producer to finish downloading/decrypting, close
      // the WASM handle, and promote .part into the completed cache while paused.
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (DateTime.now().isBefore(deadline)) {
        if (proxy.activeWasmStreamCount == 0 &&
            AudioStorageService.instance.isTrackCached('wasm_tail_track')) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(proxy.activeWasmStreamCount, equals(0));
      expect(AudioStorageService.instance.isTrackCached('wasm_tail_track'), isTrue);

      // Resume reading and verify exact byte-for-byte parity from disk tail.
      sub.resume();
      await done.future.timeout(const Duration(seconds: 5));
      expect(received.toBytes(), equals(plainOgg));
    });

    test('early client disconnect on spooled WASM stream closes cipher handle and cleans .part', () async {
      final upstreamDisconnected = Completer<void>();
      final slowCdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => slowCdn.close(force: true));

      slowCdn.listen((req) async {
        req.response.statusCode = 200;
        req.response.bufferOutput = false;
        // Send encrypted Ogg header first so magic check passes.
        req.response.add(encryptedOgg.sublist(0, 64));
        var closed = false;
        final timer = Timer.periodic(const Duration(milliseconds: 20), (t) {
          if (closed) {
            t.cancel();
            return;
          }
          try {
            req.response.add(List<int>.filled(1024, 0x55));
          } catch (_) {
            closed = true;
            t.cancel();
            if (!upstreamDisconnected.isCompleted) {
              upstreamDisconnected.complete();
            }
          }
        });
        unawaited(
          req.response.done.catchError((_) {}).whenComplete(() {
            closed = true;
            timer.cancel();
            if (!upstreamDisconnected.isCompleted) {
              upstreamDisconnected.complete();
            }
          }),
        );
      });

      final proxy = AudioStreamingProxy.instance;
      final proxyUrl = proxy.buildProxyUrl(
        trackId: 'wasm_abort_track',
        videoId: 'wasm_abort_vid',
        trackTitle: 'Abort Test',
        artistName: 'WASM Artist',
        cartridgeId: 'spotify',
        targetUrl: 'http://127.0.0.1:${slowCdn.port}/slow',
        spool: true,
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

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final req = await client.getUrl(Uri.parse(proxyUrl));
      final resp = await req.close();
      expect(resp.statusCode, equals(200));

      final gotFirst = Completer<void>();
      late StreamSubscription<List<int>> sub;
      sub = resp.listen(
        (_) {
          if (!gotFirst.isCompleted) {
            unawaited(
              sub.cancel().whenComplete(() {
                client.close(force: true);
                gotFirst.complete();
              }),
            );
          }
        },
        onError: (_) {},
      );

      await gotFirst.future.timeout(const Duration(seconds: 5));
      await upstreamDisconnected.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(proxy.activeWasmStreamCount, equals(0));
      expect(AudioStorageService.instance.isTrackCached('wasm_abort_track'), isFalse);
      final partFiles = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('wasm_abort_track') && f.path.endsWith('.part'))
          .toList();
      expect(partFiles, isEmpty);
    });

    test('repeated open/decrypt/idle-dispose/respawn cycles keep RSS bounded', () async {
      final proxy = AudioStreamingProxy.instance;
      proxy.setWasmIdleTimeoutForTesting(const Duration(milliseconds: 120));
      addTearDown(proxy.resetWasmIdleTimeoutForTesting);

      final client = http.Client();
      try {
        Future<void> runCycle(int i) async {
          final url = proxy.buildProxyUrl(
            trackId: 'wasm_rss_cycle_$i',
            videoId: 'wasm_rss_vid_$i',
            trackTitle: 'RSS Test $i',
            artistName: 'WASM Artist',
            cartridgeId: 'spotify',
            targetUrl: 'http://127.0.0.1:${mockCdn.port}/good',
            spool: false,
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
          final res = await client.get(Uri.parse(url));
          expect(res.statusCode, equals(200));
          expect(res.bodyBytes, equals(plainOgg));
          await Future<void>.delayed(const Duration(milliseconds: 350));
          expect(proxy.hasActiveWasmWorker, isFalse);
        }

        await runCycle(1);
        final rssAfterCycle1 = ProcessInfo.currentRss;
        for (var i = 2; i <= 4; i++) {
          await runCycle(i);
        }
        final rssAfterCycle4 = ProcessInfo.currentRss;
        final deltaBytes = rssAfterCycle4 - rssAfterCycle1;
        // Leaking ~110 MB/cycle would grow by ~330 MB across 3 extra cycles.
        expect(
          deltaBytes,
          lessThan(80 * 1024 * 1024),
          reason:
              'RSS grew by ${(deltaBytes / (1024 * 1024)).toStringAsFixed(1)} MB '
              '(cycle 1: ${(rssAfterCycle1 / (1024 * 1024)).toStringAsFixed(1)} MB, '
              'cycle 4: ${(rssAfterCycle4 / (1024 * 1024)).toStringAsFixed(1)} MB)',
        );
      } finally {
        client.close();
      }
    });

    test('strips 167-byte Spotify Ogg header explicitly, automatically, and preserves unprefixed Ogg', () async {
      final cartridgeDir = _resolveSpotifyCartridgeDir();
      final wasmPath = File(p.join(cartridgeDir.path, 'playplay.wasm')).absolute.path;

      // Build a synthetic standard Vorbis BOS Ogg page body (> 4KB)
      final vorbisBody = Uint8List(4096);
      // OggS capture pattern
      vorbisBody.setRange(0, 4, utf8.encode('OggS'));
      vorbisBody[4] = 0x00; // version 0
      vorbisBody[5] = 0x02; // BOS flag
      vorbisBody[26] = 0x01; // 1 segment
      vorbisBody[27] = 0x1E; // 30 bytes
      vorbisBody.setRange(28, 35, [0x01, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73]); // \x01vorbis
      for (var i = 35; i < vorbisBody.length; i++) {
        vorbisBody[i] = (i * 29 + 11) & 0xff;
      }

      // Build Spotify-style 167-byte non-BOS header + standard Vorbis BOS body
      final spotifyHeader = Uint8List(AudioStreamingProxy.spotifyOggHeaderBytes);
      spotifyHeader.setRange(0, 4, utf8.encode('OggS'));
      spotifyHeader[4] = 0x00; // version 0
      spotifyHeader[5] = 0x00; // non-BOS flag (Spotify custom page)
      spotifyHeader[26] = 0x01;
      spotifyHeader[27] = 139;
      spotifyHeader.setRange(28, 32, utf8.encode('Spot'));
      final prefixedPlain = Uint8List(spotifyHeader.length + vorbisBody.length);
      prefixedPlain.setRange(0, spotifyHeader.length, spotifyHeader);
      prefixedPlain.setRange(spotifyHeader.length, prefixedPlain.length, vorbisBody);

      // Verify static detection helper & file helper
      expect(AudioStreamingProxy.hasLeadingSpotifyOggHeader(prefixedPlain), isTrue);
      expect(AudioStreamingProxy.hasLeadingSpotifyOggHeader(vorbisBody), isFalse);

      final prefixedFile = File(p.join(tempDir.path, 'legacy_spotify.ogg'))
        ..writeAsBytesSync(prefixedPlain);
      final cleanFile = File(p.join(tempDir.path, 'clean_vorbis.ogg'))
        ..writeAsBytesSync(vorbisBody);
      expect(await AudioStreamingProxy.isUnstrippedSpotifyOggFile(prefixedFile), isTrue);
      expect(await AudioStreamingProxy.isUnstrippedSpotifyOggFile(cleanFile), isFalse);

      // Encrypt both payloads with playplay.wasm (XOR stream cipher is its own inverse)
      final encEngine = WasmCipherEngine();
      final Uint8List encryptedPrefixed;
      final Uint8List encryptedClean;
      try {
        final s1 = await encEngine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: JumoCryptoUtils.hexToBytes(refLicenseHex),
        );
        encryptedPrefixed = encEngine.decryptChunk(s1, 0, prefixedPlain);
        encEngine.closeStream(s1);

        final s2 = await encEngine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: JumoCryptoUtils.hexToBytes(refLicenseHex),
        );
        encryptedClean = encEngine.decryptChunk(s2, 0, vorbisBody);
        encEngine.closeStream(s2);
      } finally {
        encEngine.dispose();
      }

      final oggCdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      oggCdn.listen((req) async {
        final data = req.uri.path == '/clean' ? encryptedClean : encryptedPrefixed;
        req.response.statusCode = 200;
        // Stream in unaligned chunks to exercise alignMod/alignRem + priming loop
        for (var i = 0; i < data.length; i += 100) {
          final end = (i + 100).clamp(0, data.length);
          req.response.add(data.sublist(i, end));
        }
        await req.response.close();
      });

      final client = http.Client();
      try {
        final proxy = AudioStreamingProxy.instance;

        // 1. Explicit skipBytes: 167 strips header, caches clean Vorbis, serves 206 Range
        final explicitUrl = proxy.buildProxyUrl(
          trackId: 'wasm_spotify_ogg_explicit',
          videoId: 'wasm_spotify_ogg_explicit_vid',
          trackTitle: 'Spotify Ep Explicit',
          artistName: 'Podcast',
          cartridgeId: 'spotify',
          targetUrl: 'http://127.0.0.1:${oggCdn.port}/prefixed',
          customData: {
            'cipher': {
              'algorithm': 'wasm-cipher',
              'wasmModule': 'playplay.wasm',
              'configHex': refLicenseHex,
              'format': 'ogg',
              'alignMod': 16,
              'alignRem': 8,
              'skipBytes': 167,
              'validateAudioMagic': true,
            },
          },
        );
        final res1 = await client.get(Uri.parse(explicitUrl));
        expect(res1.statusCode, equals(200));
        expect(res1.bodyBytes, equals(vorbisBody));

        await Future<void>.delayed(const Duration(milliseconds: 200));
        final cachedPath = AudioStorageService.instance.getCachedPath('wasm_spotify_ogg_explicit');
        expect(cachedPath, isNotNull);
        expect(File(cachedPath!).readAsBytesSync(), equals(vorbisBody));

        final rangeReq = http.Request('GET', Uri.parse(explicitUrl))
          ..headers['range'] = 'bytes=0-34';
        final rangeRes = await http.Response.fromStream(await client.send(rangeReq));
        expect(rangeRes.statusCode, equals(206));
        expect(rangeRes.bodyBytes, equals(vorbisBody.sublist(0, 35)));

        // 2. Omitted skipBytes (v2.0.7 cartridge compat) auto-detects and strips 167-byte header
        final autoUrl = proxy.buildProxyUrl(
          trackId: 'wasm_spotify_ogg_auto',
          videoId: 'wasm_spotify_ogg_auto_vid',
          trackTitle: 'Spotify Ep Auto',
          artistName: 'Podcast',
          cartridgeId: 'spotify',
          targetUrl: 'http://127.0.0.1:${oggCdn.port}/prefixed',
          spool: false,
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
        final res2 = await client.get(Uri.parse(autoUrl));
        expect(res2.statusCode, equals(200));
        expect(res2.bodyBytes, equals(vorbisBody));

        // 3. Standard unprefixed Ogg safeguard preserves offset 0 even when skipBytes: 167
        final unprefixedUrl = proxy.buildProxyUrl(
          trackId: 'wasm_spotify_ogg_clean',
          videoId: 'wasm_spotify_ogg_clean_vid',
          trackTitle: 'Clean Vorbis',
          artistName: 'Podcast',
          cartridgeId: 'spotify',
          targetUrl: 'http://127.0.0.1:${oggCdn.port}/clean',
          spool: false,
          customData: {
            'cipher': {
              'algorithm': 'wasm-cipher',
              'wasmModule': 'playplay.wasm',
              'configHex': refLicenseHex,
              'format': 'ogg',
              'alignMod': 16,
              'alignRem': 8,
              'skipBytes': 167,
              'validateAudioMagic': true,
            },
          },
        );
        final res3 = await client.get(Uri.parse(unprefixedUrl));
        expect(res3.statusCode, equals(200));
        expect(res3.bodyBytes, equals(vorbisBody));

        // 4. Proxy evicts pre-existing unstripped legacy cached .ogg and re-streams clean audio
        final legacyTrackId = 'wasm_spotify_ogg_legacy_cache';
        final legacyTemp = File(p.join(tempDir.path, 'legacy.part'))
          ..writeAsBytesSync(prefixedPlain);
        final legacyFinal = File(p.join(tempDir.path, 'legacy_cached.ogg'));
        await AudioStorageService.instance.registerCompletedDownload(
          trackId: legacyTrackId,
          videoId: 'wasm_spotify_ogg_legacy_vid',
          tempPartPath: legacyTemp.path,
          finalFilePath: legacyFinal.path,
          trackTitle: 'Legacy Cached Ep',
          artistName: 'Podcast',
          isUserDownload: false,
        );
        final legacyUrl = proxy.buildProxyUrl(
          trackId: legacyTrackId,
          videoId: 'wasm_spotify_ogg_legacy_vid',
          trackTitle: 'Legacy Cached Ep',
          artistName: 'Podcast',
          cartridgeId: 'spotify',
          targetUrl: 'http://127.0.0.1:${oggCdn.port}/prefixed',
          customData: {
            'cipher': {
              'algorithm': 'wasm-cipher',
              'wasmModule': 'playplay.wasm',
              'configHex': refLicenseHex,
              'format': 'ogg',
              'alignMod': 16,
              'alignRem': 8,
              'skipBytes': 167,
              'validateAudioMagic': true,
            },
          },
        );
        final res4 = await client.get(Uri.parse(legacyUrl));
        expect(res4.statusCode, equals(200));
        expect(res4.bodyBytes, equals(vorbisBody));
      } finally {
        client.close();
        await oggCdn.close(force: true);
      }
    });

    test('serves HTTP Range requests (206/416) on live WASM streams including skipBytes=167 and concurrent spool', () async {
      final cartridgeDir = _resolveSpotifyCartridgeDir();
      final wasmPath = File(p.join(cartridgeDir.path, 'playplay.wasm')).absolute.path;

      // Build synthetic 167-byte prefixed Ogg Vorbis payload (> 8KB).
      final vorbisBody = Uint8List(8192);
      vorbisBody.setRange(0, 4, utf8.encode('OggS'));
      vorbisBody[4] = 0x00;
      vorbisBody[5] = 0x02;
      vorbisBody[26] = 0x01;
      vorbisBody[27] = 0x1E;
      vorbisBody.setRange(28, 35, [0x01, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73]);
      for (var i = 35; i < vorbisBody.length; i++) {
        vorbisBody[i] = (i * 43 + 19) & 0xff;
      }

      final spotifyHeader = Uint8List(AudioStreamingProxy.spotifyOggHeaderBytes);
      spotifyHeader.setRange(0, 4, utf8.encode('OggS'));
      spotifyHeader[4] = 0x00;
      spotifyHeader[5] = 0x00;
      spotifyHeader[26] = 0x01;
      spotifyHeader[27] = 139;
      spotifyHeader.setRange(28, 32, utf8.encode('Spot'));
      final prefixedPlain = Uint8List(spotifyHeader.length + vorbisBody.length)
        ..setRange(0, spotifyHeader.length, spotifyHeader)
        ..setRange(spotifyHeader.length, spotifyHeader.length + vorbisBody.length, vorbisBody);

      final encEngine = WasmCipherEngine();
      final Uint8List encryptedPrefixed;
      try {
        final sid = await encEngine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: JumoCryptoUtils.hexToBytes(refLicenseHex),
        );
        encryptedPrefixed = encEngine.decryptChunk(sid, 0, prefixedPlain);
        encEngine.closeStream(sid);
      } finally {
        encEngine.dispose();
      }

      final rangeCdn = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => rangeCdn.close(force: true));
      final gate = Completer<void>();

      rangeCdn.listen((req) async {
        final data = req.uri.path == '/prefixed' ? encryptedPrefixed : encryptedOgg;
        final range = req.headers.value('range');
        if (range != null && range.startsWith('bytes=')) {
          final start = int.tryParse(range.substring(6).split('-').first) ?? 0;
          final slice = data.sublist(start);
          req.response.statusCode = 206;
          req.response.headers.set('accept-ranges', 'bytes');
          req.response.headers.set('content-range', 'bytes $start-${data.length - 1}/${data.length}');
          req.response.headers.set('content-length', slice.length.toString());
          if (req.uri.path == '/slow_spool' && start == 0 && !gate.isCompleted) {
            req.response.bufferOutput = false;
            final headLen = 512.clamp(0, slice.length);
            req.response.add(slice.sublist(0, headLen));
            await req.response.flush();
            await gate.future;
            req.response.add(slice.sublist(headLen));
            await req.response.close();
            return;
          }
          for (var i = 0; i < slice.length; i += 333) {
            final end = (i + 333).clamp(0, slice.length);
            req.response.add(slice.sublist(i, end));
          }
          await req.response.close();
          return;
        }
        req.response.statusCode = 200;
        req.response.headers.set('accept-ranges', 'bytes');
        req.response.headers.set('content-length', data.length.toString());
        req.response.add(data);
        await req.response.close();
      });

      final proxy = AudioStreamingProxy.instance;
      final client = http.Client();
      try {
        // 1. Live unprefixed Ogg: GET advertises Accept-Ranges: bytes + Content-Length
        final uncachedUrl = proxy.buildProxyUrl(
          trackId: 'wasm_range_plain',
          videoId: 'wasm_range_plain_vid',
          trackTitle: 'Range Plain',
          artistName: 'WASM Artist',
          cartridgeId: 'spotify',
          targetUrl: 'http://127.0.0.1:${rangeCdn.port}/plain',
          spool: false,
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
        final fullRes = await client.get(Uri.parse(uncachedUrl));
        expect(fullRes.statusCode, equals(200));
        expect(fullRes.headers['accept-ranges'], equals('bytes'));
        expect(fullRes.headers['content-length'], equals(plainOgg.length.toString()));
        expect(fullRes.bodyBytes, equals(plainOgg));

        // Mid-stream bounded, open-ended, suffix, and 416
        Future<http.Response> getRange(String url, String range) async {
          final r = http.Request('GET', Uri.parse(url))..headers['range'] = range;
          return http.Response.fromStream(await client.send(r));
        }

        final rMid = await getRange(uncachedUrl, 'bytes=1234-3456');
        expect(rMid.statusCode, equals(206));
        expect(rMid.headers['accept-ranges'], equals('bytes'));
        expect(rMid.headers['content-range'], equals('bytes 1234-3456/${plainOgg.length}'));
        expect(rMid.headers['content-length'], equals('${3456 - 1234 + 1}'));
        expect(rMid.bodyBytes, equals(plainOgg.sublist(1234, 3457)));

        final rOpen = await getRange(uncachedUrl, 'bytes=2500-');
        expect(rOpen.statusCode, equals(206));
        expect(rOpen.headers['content-range'], equals('bytes 2500-${plainOgg.length - 1}/${plainOgg.length}'));
        expect(rOpen.bodyBytes, equals(plainOgg.sublist(2500)));

        final rSuffix = await getRange(uncachedUrl, 'bytes=-512');
        expect(rSuffix.statusCode, equals(206));
        expect(
          rSuffix.headers['content-range'],
          equals('bytes ${plainOgg.length - 512}-${plainOgg.length - 1}/${plainOgg.length}'),
        );
        expect(rSuffix.bodyBytes, equals(plainOgg.sublist(plainOgg.length - 512)));

        final rOob = await getRange(uncachedUrl, 'bytes=${plainOgg.length + 10}-');
        expect(rOob.statusCode, equals(416));
        expect(rOob.headers['content-range'], equals('bytes */${plainOgg.length}'));

        // 2. Live skipBytes=167 prefixed Ogg
        final prefUrl = proxy.buildProxyUrl(
          trackId: 'wasm_range_pref',
          videoId: 'wasm_range_pref_vid',
          trackTitle: 'Range Prefixed',
          artistName: 'Podcast',
          cartridgeId: 'spotify',
          targetUrl: 'http://127.0.0.1:${rangeCdn.port}/prefixed',
          spool: false,
          customData: {
            'cipher': {
              'algorithm': 'wasm-cipher',
              'wasmModule': 'playplay.wasm',
              'configHex': refLicenseHex,
              'format': 'ogg',
              'alignMod': 16,
              'alignRem': 8,
              'skipBytes': 167,
              'validateAudioMagic': true,
            },
          },
        );
        final prefFull = await client.get(Uri.parse(prefUrl));
        expect(prefFull.statusCode, equals(200));
        expect(prefFull.headers['accept-ranges'], equals('bytes'));
        expect(prefFull.headers['content-length'], equals(vorbisBody.length.toString()));
        expect(prefFull.bodyBytes, equals(vorbisBody));

        final prefMid = await getRange(prefUrl, 'bytes=1234-3456');
        expect(prefMid.statusCode, equals(206));
        expect(prefMid.headers['content-range'], equals('bytes 1234-3456/${vorbisBody.length}'));
        expect(prefMid.bodyBytes, equals(vorbisBody.sublist(1234, 3457)));

        final prefOpen = await getRange(prefUrl, 'bytes=2500-');
        expect(prefOpen.statusCode, equals(206));
        expect(prefOpen.bodyBytes, equals(vorbisBody.sublist(2500)));

        final prefSuffix = await getRange(prefUrl, 'bytes=-512');
        expect(prefSuffix.statusCode, equals(206));
        expect(prefSuffix.bodyBytes, equals(vorbisBody.sublist(vorbisBody.length - 512)));

        final prefZero = await getRange(prefUrl, 'bytes=0-');
        expect(prefZero.statusCode, equals(206));
        expect(prefZero.headers['content-range'], equals('bytes 0-${vorbisBody.length - 1}/${vorbisBody.length}'));
        expect(prefZero.bodyBytes, equals(vorbisBody));

        final prefOob = await getRange(prefUrl, 'bytes=${vorbisBody.length}-');
        expect(prefOob.statusCode, equals(416));
        expect(prefOob.headers['content-range'], equals('bytes */${vorbisBody.length}'));

        // 3. Range: bytes=0- spools to cache, AND concurrent mid-stream Range does not block on in-flight spool.
        final slowSpoolUrl = proxy.buildProxyUrl(
          trackId: 'wasm_range_concurrent_spool',
          videoId: 'wasm_range_concurrent_spool_vid',
          trackTitle: 'Concurrent Spool',
          artistName: 'WASM Artist',
          cartridgeId: 'spotify',
          targetUrl: 'http://127.0.0.1:${rangeCdn.port}/slow_spool',
          spool: true,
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
        final httpClient = HttpClient();
        addTearDown(() => httpClient.close(force: true));
        final spoolReq = await httpClient.getUrl(Uri.parse(slowSpoolUrl));
        spoolReq.headers.set('range', 'bytes=0-');
        final spoolResp = await spoolReq.close();
        expect(spoolResp.statusCode, equals(206));
        expect(spoolResp.headers.value('content-range'), equals('bytes 0-${plainOgg.length - 1}/${plainOgg.length}'));
        final spoolBytesFuture = spoolResp.fold<List<int>>([], (acc, c) => acc..addAll(c));

        // While initial spool is blocked at 512 bytes, mid-stream Range must complete immediately.
        final concurrentMid = await getRange(slowSpoolUrl, 'bytes=2000-2999').timeout(
          const Duration(seconds: 3),
        );
        expect(concurrentMid.statusCode, equals(206));
        expect(concurrentMid.bodyBytes, equals(plainOgg.sublist(2000, 3000)));

        // Release initial spool and verify it completes & caches cleanly.
        gate.complete();
        expect(await spoolBytesFuture, equals(plainOgg));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(AudioStorageService.instance.isTrackCached('wasm_range_concurrent_spool'), isTrue);
      } finally {
        client.close();
      }
    });
  });
}
