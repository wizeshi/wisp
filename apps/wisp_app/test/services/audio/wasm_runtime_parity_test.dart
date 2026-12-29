// Copyright © 2026 wizeshi

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wasm_run/wasm_run.dart';
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';
import 'package:wisp/services/audio/wasm_cipher_runtime.dart';

Directory _resolveSpotifyCartridgeDir() {
  final d1 = Directory(
    p.join(Directory.current.path, 'cartridges', 'audio', 'spotify'),
  );
  if (d1.existsSync()) return d1;
  final d2 = Directory(
    p.join(
      Directory.current.path,
      '..',
      '..',
      'cartridges',
      'audio',
      'spotify',
    ),
  );
  if (d2.existsSync()) return d2;
  return d1;
}

String _sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

Uint8List _deterministicBytes(int length, int seed) {
  final out = Uint8List(length);
  var state = seed & 0xffffffff;
  for (var i = 0; i < length; i++) {
    // Simple deterministic xorshift32
    state ^= (state << 13) & 0xffffffff;
    state ^= (state >>> 17) & 0xffffffff;
    state ^= (state << 5) & 0xffffffff;
    out[i] = (state ^ i) & 0xff;
  }
  return out;
}

void main() {
  const refLicenseHex = '0a1014f2da22259bec7c2bd1aa4e3d70c5011204b8c1648f';
  const refOutputHex =
      '4bffef38ce2cb20ea8209b6772a768e51d70bc9bc30c706352488b81ee31d15d'
      '799d0664caecebbeae65bde49554391b5cf7afc8f1b8348f857a7b91e11dd82e';

  // Three valid 24-byte protobuf-shaped PlayPlay licenses (field 1 = 16-byte key, field 2 = 4-byte token).
  const licenses = <String, String>{
    'ref': refLicenseHex,
    'alt_a': '0a1000112233445566778899aabbccddeeff120401020304',
    'alt_b': '0a10deadbeefcafebabe0123456789abcdef1204aabbccdd',
  };

  group('WASM runtime parity suite (playplay.wasm)', () {
    late String wasmPath;
    WasmRuntimeFeatures? features;
    final digests = <String, String>{};

    setUpAll(() async {
      final dir = _resolveSpotifyCartridgeDir();
      final file = File(p.join(dir.path, 'playplay.wasm'));
      expect(file.existsSync(), isTrue, reason: 'playplay.wasm must exist');
      wasmPath = file.absolute.path;
      await WasmRunLibrary.setUp();
      final f = await wasmRuntimeFeatures();
      features = f;
      // ignore: avoid_print
      print(
        '[wasm_parity] runtime=${f.name} version=${f.version} '
        'isBrowser=${f.isBrowser}',
      );
    });

    tearDownAll(() {
      final f = features;
      if (f == null) return;

      final writePath = Platform.environment['WASM_PARITY_WRITE_BASELINE'];
      if (writePath != null && writePath.isNotEmpty) {
        final payload = <String, Object>{
          'runtimeName': f.name,
          'runtimeVersion': f.version,
          'digests': digests,
        };
        final file = File(writePath);
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(payload),
        );
        // ignore: avoid_print
        print('[wasm_parity] wrote baseline to $writePath');
      }

      final comparePath = Platform.environment['WASM_PARITY_COMPARE_BASELINE'];
      if (comparePath != null && comparePath.isNotEmpty) {
        final file = File(comparePath);
        expect(
          file.existsSync(),
          isTrue,
          reason: 'Baseline file does not exist: $comparePath',
        );
        final baseline =
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        final baselineDigests =
            (baseline['digests'] as Map<String, dynamic>).cast<String, String>();
        // ignore: avoid_print
        print(
          '[wasm_parity] comparing ${f.name} ${f.version} '
          'against baseline ${baseline['runtimeName']} ${baseline['runtimeVersion']} '
          '(${baselineDigests.length} digests)',
        );
        expect(
          digests.keys.toSet(),
          equals(baselineDigests.keys.toSet()),
          reason: 'Parity digest key set mismatch',
        );
        for (final entry in baselineDigests.entries) {
          expect(
            digests[entry.key],
            equals(entry.value),
            reason:
                'Output mismatch for "${entry.key}" between '
                '${f.name} ${f.version} and '
                '${baseline['runtimeName']} ${baseline['runtimeVersion']}',
          );
        }
        // ignore: avoid_print
        print('[wasm_parity] all ${digests.length} digests match byte-for-byte!');
      }
    });

    test('matches expected runtime name and version when configured', () {
      final f = features!;
      final expectedName = Platform.environment['WASM_EXPECT_RUNTIME_NAME'];
      final expectedVersion = Platform.environment['WASM_EXPECT_RUNTIME_VERSION'];
      if (expectedName != null && expectedName.isNotEmpty) {
        expect(f.name, equals(expectedName));
      }
      if (expectedVersion != null && expectedVersion.isNotEmpty) {
        expect(f.version, equals(expectedVersion));
      }
    });

    test('matches exact PlayPlay reference vector', () async {
      final engine = WasmCipherEngine();
      try {
        final streamId = await engine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: JumoCryptoUtils.hexToBytes(refLicenseHex),
        );
        final input = Uint8List.fromList(
          List.generate(64, (i) => (i * 3) & 0xff),
        );
        final out = engine.decryptChunk(streamId, 0, input);
        engine.closeStream(streamId);

        expect(out, equals(JumoCryptoUtils.hexToBytes(refOutputHex)));
        digests['ref_vector'] = _sha256Hex(out);
      } finally {
        engine.dispose();
      }
    });

    test('65536B whole-buffer and piecewise alignMod=16 alignRem=8 match',
        () async {
      final engine = WasmCipherEngine();
      try {
        final license = JumoCryptoUtils.hexToBytes(refLicenseHex);
        const total = 65536;
        final original = _deterministicBytes(total, 0x12345678);

        final s1 = await engine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: license,
        );
        final whole = engine.decryptChunk(s1, 0, original);
        engine.closeStream(s1);

        final s2 = await engine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: license,
        );
        final rebuilt = BytesBuilder(copy: false);
        var offset = 0;
        while (offset < total) {
          final end = offset + 4096 >= total
              ? total
              : ((offset + 4096 - 8) ~/ 16) * 16 + 8;
          final part = Uint8List.fromList(
            Uint8List.sublistView(original, offset, end),
          );
          rebuilt.add(engine.decryptChunk(s2, offset, part));
          offset = end;
        }
        engine.closeStream(s2);

        final piecewise = rebuilt.toBytes();
        expect(piecewise, equals(whole));
        digests['whole_64k'] = _sha256Hex(whole);
        digests['piecewise_64k'] = _sha256Hex(piecewise);
      } finally {
        engine.dispose();
      }
    });

    test('1 MiB multi-license stream and random-offset seeks', () async {
      final engine = WasmCipherEngine();
      try {
        const total = 1024 * 1024;
        final payload = _deterministicBytes(total, 0x9e3779b9);
        const seekOffsets = <int>[
          0,
          16,
          4096,
          65528,
          131080,
          524288,
          1048560,
        ];

        for (final entry in licenses.entries) {
          final licenseBytes = JumoCryptoUtils.hexToBytes(entry.value);
          final streamId = await engine.openStream(
            canonicalWasmPath: wasmPath,
            configBytes: licenseBytes,
          );
          final fullOut = BytesBuilder(copy: false);
          for (var offset = 0; offset < total; offset += 65536) {
            final end = (offset + 65536).clamp(0, total);
            final chunk = Uint8List.fromList(
              Uint8List.sublistView(payload, offset, end),
            );
            fullOut.add(engine.decryptChunk(streamId, offset, chunk));
          }
          final fullBytes = fullOut.toBytes();
          digests['stream_1m_${entry.key}'] = _sha256Hex(fullBytes);

          for (final off in seekOffsets) {
            const len = 16;
            final slice = Uint8List.fromList(
              Uint8List.sublistView(payload, off, off + len),
            );
            final seekOut = engine.decryptChunk(streamId, off, slice);
            final expectedSlice = Uint8List.sublistView(fullBytes, off, off + len);
            expect(
              seekOut,
              equals(expectedSlice),
              reason: 'Seek mismatch for license=${entry.key} offset=$off',
            );
            digests['seek_${entry.key}_$off'] = _sha256Hex(seekOut);
          }

          engine.closeStream(streamId);
        }
      } finally {
        engine.dispose();
      }
    });

    test('concurrent open stream handles with interleaved decrypts', () async {
      final engine = WasmCipherEngine();
      try {
        final sA = await engine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: JumoCryptoUtils.hexToBytes(licenses['alt_a']!),
        );
        final sB = await engine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: JumoCryptoUtils.hexToBytes(licenses['alt_b']!),
        );

        final dataA = _deterministicBytes(32768, 0xa1a1a1a1);
        final dataB = _deterministicBytes(32768, 0xb2b2b2b2);
        final outA = BytesBuilder(copy: false);
        final outB = BytesBuilder(copy: false);

        for (var off = 0; off < 32768; off += 4096) {
          outA.add(
            engine.decryptChunk(
              sA,
              off,
              Uint8List.fromList(Uint8List.sublistView(dataA, off, off + 4096)),
            ),
          );
          outB.add(
            engine.decryptChunk(
              sB,
              off,
              Uint8List.fromList(Uint8List.sublistView(dataB, off, off + 4096)),
            ),
          );
        }

        engine.closeStream(sA);
        engine.closeStream(sB);

        digests['concurrent_a'] = _sha256Hex(outA.toBytes());
        digests['concurrent_b'] = _sha256Hex(outB.toBytes());
      } finally {
        engine.dispose();
      }
    });

    test('invalid license error parity and dispose/reopen lifecycle', () async {
      final engine = WasmCipherEngine();
      String? errMsg;
      try {
        await engine.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: Uint8List(10),
        );
        fail('Expected StateError for invalid license length');
      } on StateError catch (e) {
        errMsg = e.message;
        expect(errMsg, contains('24 bytes'));
      } finally {
        engine.dispose();
      }
      digests['error_invalid_license'] = _sha256Hex(utf8.encode(errMsg));

      // Dispose and reopen with a fresh engine instance.
      final engine2 = WasmCipherEngine();
      try {
        final sid = await engine2.openStream(
          canonicalWasmPath: wasmPath,
          configBytes: JumoCryptoUtils.hexToBytes(refLicenseHex),
        );
        final input = Uint8List.fromList(
          List.generate(64, (i) => (i * 3) & 0xff),
        );
        final out = engine2.decryptChunk(sid, 0, input);
        engine2.closeStream(sid);
        expect(out, equals(JumoCryptoUtils.hexToBytes(refOutputHex)));
        digests['reopen_ref_vector'] = _sha256Hex(out);
      } finally {
        engine2.dispose();
      }
    });
  });
}
