import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/audio/audio_storage_service.dart';
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';
import 'package:wisp/services/audio/streaming_server.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('wisp_streaming_proxy_test_');
    SharedPreferences.setMockInitialValues({});
    final storage = AudioStorageService.instance;
    storage.resetForTesting();
    await storage.initialize(
      supportDirectory: tempDir,
      cacheDirectory: tempDir,
    );
    await AudioStreamingProxy.instance.start();
  });

  tearDownAll(() async {
    await AudioStreamingProxy.instance.stop();
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  test(
    'spooled stream cancels upstream download and deletes .part file on client disconnect',
    () async {
      final upstreamDisconnected = Completer<void>();
      var chunksSent = 0;

      final upstreamServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => upstreamServer.close(force: true));

      upstreamServer.listen((HttpRequest req) async {
        req.response.statusCode = 200;
        req.response.bufferOutput = false;
        req.response.headers.contentType = ContentType('audio', 'mp4');
        var closed = false;

        final timer = Timer.periodic(const Duration(milliseconds: 15), (t) {
          if (closed || chunksSent >= 1000) {
            t.cancel();
            return;
          }
          chunksSent++;
          try {
            req.response.add(List<int>.filled(4096, 0x41));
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

      final proxyUrl = AudioStreamingProxy.instance.buildProxyUrl(
        trackId: 'test_abort_track_1',
        videoId: 'vid_abort_1',
        trackTitle: 'Abort Test',
        artistName: 'Test Artist',
        targetUrl: 'http://127.0.0.1:${upstreamServer.port}/audio.m4a',
        spool: true,
      );

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.getUrl(Uri.parse(proxyUrl));
      final response = await request.close();
      expect(response.statusCode, 200);

      final completer = Completer<void>();
      late StreamSubscription<List<int>> sub;
      var receivedBytes = 0;
      sub = response.listen(
        (chunk) {
          receivedBytes += chunk.length;
          if (receivedBytes >= 4096) {
            unawaited(
              sub.cancel().whenComplete(() {
                client.close(force: true);
                if (!completer.isCompleted) completer.complete();
              }),
            );
          }
        },
        onError: (_) {},
      );

      await completer.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException('Client did not receive 4096 bytes (got $receivedBytes)'),
      );
      await upstreamDisconnected.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException('Upstream did not disconnect (chunksSent=$chunksSent)'),
      );

      expect(chunksSent, lessThan(200));

      // Give async .part cleanup a brief moment to complete.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final cacheDir = AudioStorageService.instance.cacheDirectory!;
      final partFiles = cacheDir
          .listSync()
          .where((e) => e.path.endsWith('.part'))
          .toList();
      expect(partFiles, isEmpty);
    },
  );

  test(
    'Deezer BF_CBC_STRIPE proxy decrypts irregular chunks and trailing partial stripe',
    () async {
      // > 10 KB non-multiple of 2048 bytes: 7 * 2048 + 333 = 14669 bytes
      // Encrypted stripes: 0, 3, 6 (with reset IV on each stripe); trailing 333 bytes plaintext.
      final plaintext = Uint8List.fromList(
        List<int>.generate(14669, (i) => (i * 31 + 7) & 0xff),
      );
      const keyHex = '00112233445566778899aabbccddeeff';
      const ivHex = '0001020304050607';
      final keyBytes = JumoCryptoUtils.hexToBytes(keyHex);
      final ivBytes = JumoCryptoUtils.hexToBytes(ivHex);

      final encrypted = Uint8List.fromList(plaintext);
      final cbc = CBCBlockCipher(BlowfishEngine());
      final params = ParametersWithIV<KeyParameter>(
        KeyParameter(keyBytes),
        ivBytes,
      );
      final fullStripes = plaintext.length ~/ 2048;
      for (var s = 0; s < fullStripes; s++) {
        if (s % 3 == 0) {
          cbc.init(true, params);
          final start = s * 2048;
          for (var off = 0; off < 2048; off += 8) {
            cbc.processBlock(plaintext, start + off, encrypted, start + off);
          }
        }
      }

      // Direct unit check on irregular chunk boundaries
      final decryptor = DeezerBlowfishStripeDecryptor(
        keyBytes: keyBytes,
        ivBytes: ivBytes,
      );
      final unitOut = BytesBuilder();
      var cursor = 0;
      final splitSizes = [777, 3000, 513, 2048, 999];
      var splitIdx = 0;
      while (cursor < encrypted.length) {
        final sz = splitSizes[splitIdx % splitSizes.length];
        splitIdx++;
        final end = (cursor + sz).clamp(0, encrypted.length);
        unitOut.add(
          decryptor.processChunk(Uint8List.sublistView(encrypted, cursor, end)),
        );
        cursor = end;
      }
      unitOut.add(decryptor.flush());
      expect(unitOut.takeBytes(), equals(plaintext));

      // End-to-end HTTP proxy check
      final upstreamServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => upstreamServer.close(force: true));
      upstreamServer.listen((HttpRequest req) async {
        req.response.statusCode = 200;
        req.response.bufferOutput = false;
        var pos = 0;
        var idx = 0;
        while (pos < encrypted.length) {
          final sz = splitSizes[idx % splitSizes.length];
          idx++;
          final end = (pos + sz).clamp(0, encrypted.length);
          req.response.add(Uint8List.sublistView(encrypted, pos, end));
          pos = end;
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
        await req.response.close();
      });

      final proxyUrl = AudioStreamingProxy.instance.buildProxyUrl(
        trackId: 'deezer_bf_test_1',
        videoId: '3135556',
        trackTitle: 'Blowfish Test',
        artistName: 'Test Artist',
        targetUrl: 'http://127.0.0.1:${upstreamServer.port}/track.flac',
        spool: false,
        customData: {
          'cipher': {
            'algorithm': 'deezer-blowfish',
            'keyHex': keyHex,
            'ivHex': ivHex,
            'stripeSize': 2048,
            'stripeInterval': 3,
            'format': 'flac',
          },
        },
      );

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final req = await client.getUrl(Uri.parse(proxyUrl));
      final res = await req.close();
      expect(res.statusCode, 200);
      expect(res.headers.value('content-type'), 'audio/flac');

      final received = BytesBuilder();
      await for (final chunk in res) {
        received.add(chunk);
      }
      expect(received.takeBytes(), equals(plaintext));
    },
  );

  test(
    'HLS proxy assembles #EXT-X-MAP init and segments cleanly and cancels on disconnect',
    () async {
      final initSeg = utf8.encode('INIT_FTYP_MOOV_');
      final seg1 = utf8.encode('SEG_1_MOOF_MDAT_');
      final seg2 = utf8.encode('SEG_2_MOOF_MDAT_');
      final seg3 = utf8.encode('SEG_3_MOOF_MDAT_');
      final expected = Uint8List.fromList([
        ...initSeg,
        ...seg1,
        ...seg2,
        ...seg3,
      ]);

      final upstreamServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => upstreamServer.close(force: true));

      var seg3Requested = false;
      upstreamServer.listen((HttpRequest req) async {
        final path = req.uri.path;
        if (path == '/master.m3u8') {
          req.response.statusCode = 200;
          req.response.write(
            '#EXTM3U\n'
            '#EXT-X-STREAM-INF:BANDWIDTH=160000\n'
            '/media.m3u8\n',
          );
        } else if (path == '/media.m3u8') {
          req.response.statusCode = 200;
          req.response.write(
            '#EXTM3U\n'
            '#EXT-X-MAP:URI="/init.mp4"\n'
            '#EXTINF:5.0,\n'
            '/seg1.m4s\n'
            '#EXTINF:5.0,\n'
            '/seg2.m4s\n'
            '#EXTINF:5.0,\n'
            '/seg3.m4s\n'
            '#EXT-X-ENDLIST\n',
          );
        } else if (path == '/init.mp4') {
          req.response.add(initSeg);
        } else if (path == '/seg1.m4s') {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          req.response.add(seg1);
        } else if (path == '/seg2.m4s') {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          req.response.add(seg2);
        } else if (path == '/seg3.m4s') {
          seg3Requested = true;
          await Future<void>.delayed(const Duration(milliseconds: 50));
          req.response.add(seg3);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final proxyUrl = AudioStreamingProxy.instance.buildProxyUrl(
        trackId: 'sc_hls_test_1',
        videoId: '987654321',
        trackTitle: 'HLS Test',
        artistName: 'Test Artist',
        targetUrl: 'http://127.0.0.1:${upstreamServer.port}/master.m3u8',
        spool: false,
        customData: const {'protocol': 'hls', 'container': 'mp4'},
      );

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final req = await client.getUrl(Uri.parse(proxyUrl));
      final res = await req.close();
      expect(res.statusCode, 200);
      expect(res.headers.value('content-type'), 'audio/mp4');

      final assembled = BytesBuilder();
      await for (final chunk in res) {
        assembled.add(chunk);
      }
      expect(assembled.takeBytes(), equals(expected));
      expect(seg3Requested, isTrue);

      // Verify early disconnect aborts before fetching seg3
      seg3Requested = false;
      final client2 = HttpClient();
      addTearDown(() => client2.close(force: true));
      final req2 = await client2.getUrl(Uri.parse(proxyUrl));
      final res2 = await req2.close();
      expect(res2.statusCode, 200);
      final abortCompleter = Completer<void>();
      late StreamSubscription<List<int>> sub;
      sub = res2.listen((_) {
        unawaited(
          sub.cancel().whenComplete(() {
            client2.close(force: true);
            if (!abortCompleter.isCompleted) abortCompleter.complete();
          }),
        );
      });
      await abortCompleter.future.timeout(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(seg3Requested, isFalse);
    },
  );

  test(
    'HLS proxy handles HEAD probe cleanly without fetching playlist or segments',
    () async {
      var upstreamRequests = 0;
      final upstreamServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => upstreamServer.close(force: true));
      upstreamServer.listen((HttpRequest req) async {
        upstreamRequests++;
        req.response.statusCode = 500;
        await req.response.close();
      });

      final proxyUrl = AudioStreamingProxy.instance.buildProxyUrl(
        trackId: 'sc_hls_head_test_1',
        videoId: '987654322',
        trackTitle: 'HLS HEAD Test',
        artistName: 'Test Artist',
        targetUrl: 'http://127.0.0.1:${upstreamServer.port}/playlist.m3u8',
        spool: false,
        customData: const {'protocol': 'hls', 'container': 'mp4'},
      );

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final req = await client.openUrl('HEAD', Uri.parse(proxyUrl));
      final res = await req.close();
      await res.drain<void>();

      expect(res.statusCode, 200);
      expect(res.headers.value('content-type'), 'audio/mp4');
      expect(res.headers.value('accept-ranges'), 'none');
      expect(upstreamRequests, 0);
    },
  );
}
