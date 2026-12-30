import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/cache/audio/audio_storage_service.dart';
import 'package:wisp/data/sources/audio/audio_source.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';
import 'package:wisp/services/audio/streaming_server.dart';

Directory _resolveAudioCartridgeDir(String id) {
  final d1 = Directory(p.join(Directory.current.path, 'cartridges', 'audio', id));
  if (d1.existsSync()) return d1;
  final d2 = Directory(
    p.join(Directory.current.path, '..', '..', 'cartridges', 'audio', id),
  );
  if (d2.existsSync()) return d2;
  return d1;
}

Uint8List _encryptDeezerStripes(
  Uint8List plaintext,
  Uint8List keyBytes,
  Uint8List ivBytes, {
  int stripeSize = 2048,
  int stripeInterval = 3,
}) {
  final encrypted = Uint8List.fromList(plaintext);
  final cbc = CBCBlockCipher(BlowfishEngine());
  final params = ParametersWithIV<KeyParameter>(KeyParameter(keyBytes), ivBytes);
  final fullStripes = plaintext.length ~/ stripeSize;
  for (var s = 0; s < fullStripes; s++) {
    if (s % stripeInterval == 0) {
      cbc.init(true, params);
      final start = s * stripeSize;
      for (var off = 0; off < stripeSize; off += 8) {
        cbc.processBlock(plaintext, start + off, encrypted, start + off);
      }
    }
  }
  return encrypted;
}

Uint8List _buildQobuzInitSegment(
  Uint8List initUuid,
  Uint8List flacHeader,
  List<(int byteLen, int samples)> table,
) {
  final payload = BytesBuilder();
  payload.add(Uint8List(26));
  final hdrLenBytes = ByteData(2)..setUint16(0, flacHeader.length, Endian.big);
  payload.add(hdrLenBytes.buffer.asUint8List());
  payload.add(flacHeader);
  payload.addByte(0); // extra = 0
  final countBytes = ByteData(2)..setUint16(0, table.length, Endian.big);
  payload.add(countBytes.buffer.asUint8List());
  for (final (byteLen, samples) in table) {
    final entry = ByteData(8)
      ..setUint32(0, byteLen, Endian.big)
      ..setUint32(4, samples, Endian.big);
    payload.add(entry.buffer.asUint8List());
  }
  final payloadBytes = payload.takeBytes();
  final atomSize = 8 + 16 + payloadBytes.length;
  final atom = BytesBuilder();
  atom.add((ByteData(4)..setUint32(0, atomSize, Endian.big)).buffer.asUint8List());
  atom.add(ascii.encode('uuid'));
  atom.add(initUuid);
  atom.add(payloadBytes);
  return atom.takeBytes();
}

Uint8List _buildQobuzMediaSegment(
  Uint8List segUuid,
  Uint8List contentKey,
  List<(Uint8List plain, bool encrypted, Uint8List iv8)> frames,
) {
  const ivLen = 8;
  const entrySize = 8 + ivLen;
  final dataOffset = 24 + 12 + frames.length * entrySize;
  final entries = BytesBuilder();
  final rawData = BytesBuilder();
  final ctr = CTRStreamCipher(AESEngine());

  for (final (plain, encrypted, iv8) in frames) {
    entries.add(
      (ByteData(4)..setUint32(0, plain.length, Endian.big)).buffer.asUint8List(),
    );
    entries.add([0, 0]); // reserved
    entries.add([0, encrypted ? 1 : 0]);
    entries.add(iv8);
    if (encrypted) {
      final counter = Uint8List(16)..setRange(0, iv8.length, iv8);
      ctr.init(false, ParametersWithIV<KeyParameter>(KeyParameter(contentKey), counter));
      rawData.add(ctr.process(plain));
    } else {
      rawData.add(plain);
    }
  }

  final entriesBytes = entries.takeBytes();
  final dataBytes = rawData.takeBytes();
  final atomSize = dataOffset + dataBytes.length;
  final seg = BytesBuilder();
  seg.add((ByteData(4)..setUint32(0, atomSize, Endian.big)).buffer.asUint8List());
  seg.add(ascii.encode('uuid'));
  seg.add(segUuid);
  seg.add(Uint8List(4)); // base+0..4
  seg.add((ByteData(4)..setUint32(0, dataOffset, Endian.big)).buffer.asUint8List());
  seg.addByte(ivLen);
  final count = frames.length;
  seg.add([(count >> 16) & 0xff, (count >> 8) & 0xff, count & 0xff]);
  seg.add(entriesBytes);
  seg.add(dataBytes);
  return seg.takeBytes();
}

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
    AudioSourceManager.instance.registerCartridgeDirectoryForTesting(
      'deezer',
      _resolveAudioCartridgeDir('deezer').absolute.path,
    );
    AudioSourceManager.instance.registerCartridgeDirectoryForTesting(
      'qobuz',
      _resolveAudioCartridgeDir('qobuz').absolute.path,
    );
    await AudioStreamingProxy.instance.start();
  });

  tearDownAll(() async {
    await AudioStreamingProxy.instance.stop();
    AudioSourceManager.instance.resetForTesting();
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
        onTimeout: () => throw TimeoutException(
          'Client did not receive 4096 bytes (got $receivedBytes)',
        ),
      );
      await upstreamDisconnected.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException(
          'Upstream did not disconnect (chunksSent=$chunksSent)',
        ),
      );

      expect(chunksSent, lessThan(200));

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
    'rejects removed native cipher algorithm with 400 Bad Request',
    () async {
      final proxyUrl = AudioStreamingProxy.instance.buildProxyUrl(
        trackId: 'legacy_cipher_reject',
        videoId: 'legacy_vid',
        trackTitle: 'Legacy',
        artistName: 'Artist',
        targetUrl: 'http://127.0.0.1:1/unused.mp3',
        spool: false,
        customData: const {
          'cipher': {'algorithm': 'aes-128-ctr', 'keyHex': '00', 'ivHex': '00'},
        },
      );
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final req = await client.getUrl(Uri.parse(proxyUrl));
      final res = await req.close();
      await res.drain<void>();
      expect(res.statusCode, equals(400));
    },
  );

  test(
    'deezer.wasm via wasm-cipher decrypts irregular chunks and serves 206/416 Range requests',
    () async {
      // 7 full stripes of 2048 + 333 trailing plaintext bytes = 14669 bytes
      final plaintext = Uint8List.fromList(
        List<int>.generate(14669, (i) => (i * 23 + 5) & 0xff),
      );
      const keyHex = '00112233445566778899aabbccddeeff';
      const ivHex = '0001020304050607';
      final keyBytes = JumoCryptoUtils.hexToBytes(keyHex);
      final ivBytes = JumoCryptoUtils.hexToBytes(ivHex);
      final encrypted = _encryptDeezerStripes(plaintext, keyBytes, ivBytes);
      const splitSizes = [777, 3000, 513, 2048, 999];

      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((HttpRequest req) async {
        if (req.uri.path == '/chunked') {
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
          return;
        }
        final range = req.headers.value('range');
        if (range != null && range.startsWith('bytes=')) {
          final spec = range.substring(6).split('-');
          final start = int.parse(spec[0]);
          final end = spec.length > 1 && spec[1].isNotEmpty
              ? int.parse(spec[1])
              : encrypted.length - 1;
          final clampedEnd = end.clamp(start, encrypted.length - 1);
          final slice = encrypted.sublist(start, clampedEnd + 1);
          req.response.statusCode = 206;
          req.response.headers.set('accept-ranges', 'bytes');
          req.response.headers.set(
            'content-range',
            'bytes $start-$clampedEnd/${encrypted.length}',
          );
          req.response.headers.set('content-length', slice.length.toString());
          for (var i = 0; i < slice.length; i += 777) {
            final chunkEnd = (i + 777).clamp(0, slice.length);
            req.response.add(slice.sublist(i, chunkEnd));
          }
          await req.response.close();
          return;
        }
        req.response.statusCode = 200;
        req.response.headers.set('accept-ranges', 'bytes');
        req.response.headers.set('content-length', encrypted.length.toString());
        req.response.add(encrypted);
        await req.response.close();
      });

      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final cipherCfg = {
        'cipher': {
          'algorithm': 'wasm-cipher',
          'wasmModule': 'deezer.wasm',
          'configHex': '$keyHex${ivHex}0000080000000003',
          'format': 'flac',
          'alignMod': 2048,
          'alignRem': 0,
          'validateAudioMagic': false,
        },
      };

      // 1. Irregular chunked stream without Content-Length
      final chunkedUrl = AudioStreamingProxy.instance.buildProxyUrl(
        trackId: 'deezer_wasm_chunked_1',
        videoId: '3135556',
        trackTitle: 'Deezer WASM Chunked',
        artistName: 'Test Artist',
        cartridgeId: 'deezer',
        targetUrl: 'http://127.0.0.1:${upstream.port}/chunked',
        spool: false,
        customData: cipherCfg,
      );
      final cReq = await client.getUrl(Uri.parse(chunkedUrl));
      final cRes = await cReq.close();
      expect(cRes.statusCode, 200);
      expect(cRes.headers.value('content-type'), 'audio/flac');
      expect(cRes.headers.value('accept-ranges'), 'none');
      final cBytes = await cRes.fold<List<int>>([], (acc, c) => acc..addAll(c));
      expect(Uint8List.fromList(cBytes), equals(plaintext));

      // 2. Seekable stream with Accept-Ranges: bytes + Content-Length
      final rangeUrl = AudioStreamingProxy.instance.buildProxyUrl(
        trackId: 'deezer_wasm_range_1',
        videoId: '3135557',
        trackTitle: 'Deezer WASM Range',
        artistName: 'Test Artist',
        cartridgeId: 'deezer',
        targetUrl: 'http://127.0.0.1:${upstream.port}/track.flac',
        spool: false,
        customData: cipherCfg,
      );

      Future<(int, HttpHeaders, Uint8List)> fetch(String? range) async {
        final req = await client.getUrl(Uri.parse(rangeUrl));
        if (range != null) req.headers.set('range', range);
        final res = await req.close();
        final bytes = await res.fold<List<int>>([], (acc, c) => acc..addAll(c));
        return (res.statusCode, res.headers, Uint8List.fromList(bytes));
      }

      final (sFull, hFull, bFull) = await fetch(null);
      expect(sFull, equals(200));
      expect(hFull.value('accept-ranges'), equals('bytes'));
      expect(hFull.value('content-length'), equals(plaintext.length.toString()));
      expect(bFull, equals(plaintext));

      // Cross encrypted stripe 3 (6144..8191) into plaintext stripe 4
      final (sCross, hCross, bCross) = await fetch('bytes=6000-8500');
      expect(sCross, equals(206));
      expect(
        hCross.value('content-range'),
        equals('bytes 6000-8500/${plaintext.length}'),
      );
      expect(bCross, equals(plaintext.sublist(6000, 8501)));

      // Suffix range hitting encrypted stripe 6 + trailing 333 plaintext bytes
      final (sSuf, hSuf, bSuf) = await fetch('bytes=-1000');
      expect(sSuf, equals(206));
      expect(
        hSuf.value('content-range'),
        equals('bytes ${plaintext.length - 1000}-${plaintext.length - 1}/${plaintext.length}'),
      );
      expect(bSuf, equals(plaintext.sublist(plaintext.length - 1000)));

      // Out-of-bounds -> 416
      final (sOob, hOob, _) = await fetch('bytes=${plaintext.length + 5}-');
      expect(sOob, equals(416));
      expect(hOob.value('content-range'), equals('bytes */${plaintext.length}'));
    },
  );

  test(
    'qobuz.wasm via wasm-segment assembles, caches, and serves selective 206/416 Range requests',
    () async {
      const keyHex = '15f27328dddff2b91ab4461cb98c0ecf';
      const initUuidHex = 'c7c75df0fdd951e98fc22971e4acf8d2';
      const segUuidHex = '3b42129256f35f75923663b69a1f52b2';
      final keyBytes = JumoCryptoUtils.hexToBytes(keyHex);
      final initUuid = JumoCryptoUtils.hexToBytes(initUuidHex);
      final segUuid = JumoCryptoUtils.hexToBytes(segUuidHex);

      // Synthetic 42-byte FLAC header (without last-block flag; qobuz.wasm sets 0x80)
      final rawFlacHdr = Uint8List(42);
      rawFlacHdr.setRange(0, 4, ascii.encode('fLaC'));
      rawFlacHdr[4] = 0x00;
      for (var i = 5; i < 42; i++) {
        rawFlacHdr[i] = i;
      }
      final expectedFlacHdr = Uint8List.fromList(rawFlacHdr)..[4] = 0x80;

      Uint8List genPlain(int len, int seed) =>
          Uint8List.fromList(List.generate(len, (i) => (i * seed + 13) & 0xff));

      final seg1A = genPlain(120, 3);
      final seg1B = genPlain(80, 5);
      final seg2A = genPlain(150, 7);
      final seg3A = genPlain(90, 11);
      final seg3B = genPlain(110, 17);

      final seg1Plain = Uint8List.fromList([...seg1A, ...seg1B]);
      final seg2Plain = seg2A;
      final seg3Plain = Uint8List.fromList([...seg3A, ...seg3B]);

      final expectedAll = Uint8List.fromList([
        ...expectedFlacHdr,
        ...seg1Plain,
        ...seg2Plain,
        ...seg3Plain,
      ]);

      final initBytes = _buildQobuzInitSegment(initUuid, rawFlacHdr, [
        (seg1Plain.length, 44100),
        (seg2Plain.length, 44100),
        (seg3Plain.length, 44100),
      ]);
      final seg1Enc = _buildQobuzMediaSegment(segUuid, keyBytes, [
        (seg1A, true, Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8])),
        (seg1B, false, Uint8List(8)),
      ]);
      final seg2Enc = _buildQobuzMediaSegment(segUuid, keyBytes, [
        (seg2A, true, Uint8List.fromList([9, 8, 7, 6, 5, 4, 3, 2])),
      ]);
      final seg3Enc = _buildQobuzMediaSegment(segUuid, keyBytes, [
        (seg3A, true, Uint8List.fromList([0xaa, 0xbb, 0xcc, 0xdd, 1, 2, 3, 4])),
        (seg3B, true, Uint8List.fromList([0x10, 0x20, 0x30, 0x40, 5, 6, 7, 8])),
      ]);

      final requestedSegments = <int>[];
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => upstream.close(force: true));
      upstream.listen((HttpRequest req) async {
        final s = int.tryParse(req.uri.queryParameters['s'] ?? '');
        if (s == 0) {
          req.response.add(initBytes);
        } else if (s == 1) {
          requestedSegments.add(1);
          req.response.add(seg1Enc);
        } else if (s == 2) {
          requestedSegments.add(2);
          req.response.add(seg2Enc);
        } else if (s == 3) {
          requestedSegments.add(3);
          req.response.add(seg3Enc);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final template = 'http://127.0.0.1:${upstream.port}/seg?s=\$SEGMENT\$';
      final initUrl = 'http://127.0.0.1:${upstream.port}/seg?s=0';
      final desc = SegmentedAudioDescriptor(
        initSegmentUrl: initUrl,
        segmentUrlTemplate: template,
        segmentCount: 3,
        container: 'flac',
        cipher: SegmentCipherConfig(
          algorithm: 'wasm-segment',
          wasmModule: 'qobuz.wasm',
          configHex: '$keyHex$initUuidHex$segUuidHex',
          keyHex: keyHex,
          ivMode: 'mp4-uuid',
          initUuidHex: initUuidHex,
          segmentUuidHex: segUuidHex,
        ),
      );

      final client = HttpClient();
      addTearDown(() => client.close(force: true));

      final uncachedUrl = AudioStreamingProxy.instance.buildProxyUrl(
        trackId: 'qobuz_wasm_range_1',
        videoId: 'qobuz_vid_1',
        trackTitle: 'Qobuz WASM Range',
        artistName: 'Test Artist',
        cartridgeId: 'qobuz',
        targetUrl: initUrl,
        spool: false,
        segmentedDescriptor: desc,
      );

      Future<(int, HttpHeaders, Uint8List)> fetch(String url, String? range) async {
        final req = await client.getUrl(Uri.parse(url));
        if (range != null) req.headers.set('range', range);
        final res = await req.close();
        final bytes = await res.fold<List<int>>([], (acc, c) => acc..addAll(c));
        return (res.statusCode, res.headers, Uint8List.fromList(bytes));
      }

      // 1. Selective mid-stream Range spanning segment 2 -> segment 3 must NOT fetch segment 1!
      // Layout: [0..41] header (42), [42..241] seg1 (200), [242..391] seg2 (150), [392..591] seg3 (200)
      requestedSegments.clear();
      final (sMid, hMid, bMid) = await fetch(uncachedUrl, 'bytes=280-450');
      expect(sMid, equals(206));
      expect(hMid.value('accept-ranges'), equals('bytes'));
      expect(hMid.value('content-range'), equals('bytes 280-450/${expectedAll.length}'));
      expect(bMid, equals(expectedAll.sublist(280, 451)));
      expect(requestedSegments, equals([2, 3]));

      // 2. Range starting inside FLAC header and crossing into segment 1
      requestedSegments.clear();
      final (sHdr, hHdr, bHdr) = await fetch(uncachedUrl, 'bytes=10-100');
      expect(sHdr, equals(206));
      expect(hHdr.value('content-range'), equals('bytes 10-100/${expectedAll.length}'));
      expect(bHdr, equals(expectedAll.sublist(10, 101)));
      expect(requestedSegments, equals([1]));

      // 3. Suffix range inside segment 3
      requestedSegments.clear();
      final (sSuf, hSuf, bSuf) = await fetch(uncachedUrl, 'bytes=-100');
      expect(sSuf, equals(206));
      expect(
        hSuf.value('content-range'),
        equals('bytes ${expectedAll.length - 100}-${expectedAll.length - 1}/${expectedAll.length}'),
      );
      expect(bSuf, equals(expectedAll.sublist(expectedAll.length - 100)));
      expect(requestedSegments, equals([3]));

      // 4. Out-of-bounds -> 416
      final (sOob, hOob, _) = await fetch(uncachedUrl, 'bytes=${expectedAll.length}-');
      expect(sOob, equals(416));
      expect(hOob.value('content-range'), equals('bytes */${expectedAll.length}'));

      // 5. Full GET with spooling caches the assembled FLAC and advertises bytes + exact length
      final spooledUrl = AudioStreamingProxy.instance.buildProxyUrl(
        trackId: 'qobuz_wasm_spool_1',
        videoId: 'qobuz_vid_2',
        trackTitle: 'Qobuz WASM Spooled',
        artistName: 'Test Artist',
        cartridgeId: 'qobuz',
        targetUrl: initUrl,
        spool: true,
        segmentedDescriptor: desc,
      );
      final (sFull, hFull, bFull) = await fetch(spooledUrl, null);
      expect(sFull, equals(200));
      expect(hFull.value('accept-ranges'), equals('bytes'));
      expect(hFull.value('content-length'), equals(expectedAll.length.toString()));
      expect(bFull, equals(expectedAll));

      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(AudioStorageService.instance.isTrackCached('qobuz_wasm_spool_1'), isTrue);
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
