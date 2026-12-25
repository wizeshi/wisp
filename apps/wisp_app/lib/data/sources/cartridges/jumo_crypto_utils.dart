// Copyright © 2026 wizeshi

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';

class JumoCryptoUtils {
  JumoCryptoUtils._();

  static final ECDomainParameters _p256Params = () {
    final domain = ECCurve_secp256r1();
    return ECDomainParametersImpl(
      'secp256r1',
      domain.curve,
      domain.G,
      domain.n,
      domain.h,
      domain.seed,
    );
  }();

  /// Generates a P-256 keypair and returns base64url-encoded components.
  static Map<String, String> generateP256KeyPair() {
    final keyGen = ECKeyGenerator();
    final secureRandom = FortunaRandom();
    final rand = Random.secure();
    final seed = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      seed[i] = rand.nextInt(256);
    }
    secureRandom.seed(KeyParameter(seed));

    final genParams = ECKeyGeneratorParameters(_p256Params);
    keyGen.init(ParametersWithRandom(genParams, secureRandom));

    final pair = keyGen.generateKeyPair();
    final priv = pair.privateKey;
    final pub = pair.publicKey;

    // 65-byte uncompressed public key: 0x04 || X || Y
    final pubBytes = pub.Q!.getEncoded(false);
    final pubB64Url = _bytesToBase64Url(pubBytes);
    // 32-byte big-endian private key
    final privHex = priv.d!.toRadixString(16).padLeft(64, '0');

    return {
      'publicKey': pubB64Url,
      'privateKeyHex': privHex,
    };
  }

  /// Derives the ECDH shared secret (32-byte X coordinate).
  static Uint8List deriveSharedSecretX(String clientPrivHex, String serverPubKeyB64Url) {
    final clientD = BigInt.parse(clientPrivHex, radix: 16);
    final serverPubBytes = _base64UrlToBytes(serverPubKeyB64Url);
    final serverPoint = _p256Params.curve.decodePoint(serverPubBytes);

    // Compute shared point = clientD * serverPoint
    final sharedPoint = serverPoint! * clientD;
    final xCoord = sharedPoint!.x!.toBigInteger()!;
    final xHex = xCoord.toRadixString(16).padLeft(64, '0');
    return _hexToBytes(xHex);
  }

  /// Derives AES-GCM key using HKDF-SHA256.
  static Uint8List deriveAesGcmKey(
    Uint8List sharedSecretX, {
    String saltStr = '',
    String infoStr = '',
  }) {
    final hkdf = HKDFKeyDerivator(SHA256Digest());
    final salt = Uint8List.fromList(utf8.encode(saltStr));
    final info = Uint8List.fromList(utf8.encode(infoStr));
    hkdf.init(HkdfParameters(sharedSecretX, 32, salt, info));
    return hkdf.process(Uint8List(0));
  }

  /// Decrypts AES-GCM ciphertext with tag.
  static Uint8List decryptAesGcm({
    required Uint8List key,
    required Uint8List iv,
    required Uint8List ciphertextWithTag,
    required Uint8List aad,
  }) {
    final cipher = GCMBlockCipher(AESEngine());
    final params = AEADParameters(KeyParameter(key), 128, iv, aad);
    cipher.init(false, params);
    return cipher.process(ciphertextWithTag);
  }

  /// AES-CTR decryption for individual Qobuz audio frames.
  static Uint8List decryptAesCtr({
    required Uint8List key,
    required Uint8List counter16,
    required Uint8List ciphertext,
  }) {
    final cipher = CTRStreamCipher(AESEngine());
    cipher.init(false, ParametersWithIV(KeyParameter(key), counter16));
    final out = Uint8List(ciphertext.length);
    cipher.processBytes(ciphertext, 0, ciphertext.length, out, 0);
    return out;
  }

  /// Parses Segment 0 initialization MP4/UUID atom to extract the FLAC header
  /// and the table of audio segment byte lengths and sample counts.
  static QobuzSegment0Info parseSegment0(
    Uint8List seg0Bytes, {
    String? initUuidHex,
  }) {
    final normalizedUuid = (initUuidHex != null && initUuidHex.trim().isNotEmpty)
        ? initUuidHex.trim()
        : 'c7c75df0fdd951e98fc22971e4acf8d2';
    final xeMagic = _hexToBytes(normalizedUuid);
    final view = ByteData.sublistView(seg0Bytes);

    for (final atom in _parseAtoms(seg0Bytes)) {
      if (atom.type != 'uuid' || atom.start + 24 > atom.end) continue;
      if (!_matchesBytes(seg0Bytes, xeMagic, atom.start + 8)) continue;

      final payload = seg0Bytes.sublist(atom.start + 24, atom.end);
      if (payload.length < 28) throw Exception('Truncated Qobuz segment 0 uuid payload');

      final headerLen = view.getUint16(atom.start + 24 + 26, Endian.big);
      final headerBytes = (headerLen > 0 && 28 + headerLen <= payload.length)
          ? payload.sublist(28, 28 + headerLen)
          : payload.sublist(28);

      var tableOffset = 28 + headerLen;
      final table = <QobuzSegmentTableEntry>[];

      if (tableOffset + 1 <= payload.length) {
        final extra = payload[tableOffset];
        tableOffset += 1 + extra;
        if (tableOffset + 2 <= payload.length) {
          final count = view.getUint16(atom.start + 24 + tableOffset, Endian.big);
          tableOffset += 2;
          for (var i = 0; i < count && tableOffset + 8 <= payload.length; i++) {
            final byteLen = view.getUint32(atom.start + 24 + tableOffset, Endian.big);
            final samples = view.getUint32(atom.start + 24 + tableOffset + 4, Endian.big);
            tableOffset += 8;
            table.add(QobuzSegmentTableEntry(byteLength: byteLen, sampleCount: samples));
          }
        }
      }

      // Check for FLAC magic 'fLaC' in candidate header
      final flacIndex = _findPattern(headerBytes, [102, 76, 97, 67]);
      if (flacIndex >= 0 && flacIndex + 42 <= headerBytes.length) {
        final flacHeader = Uint8List.fromList(headerBytes.sublist(flacIndex, flacIndex + 42));
        // Set last metadata block flag on block type byte
        flacHeader[4] |= 0x80;
        return QobuzSegment0Info(kind: 'flac', header: flacHeader, table: table);
      }

      return QobuzSegment0Info(kind: 'mp4', header: seg0Bytes, table: table);
    }

    throw Exception('No valid Qobuz initialization atom found in segment 0');
  }

  /// Parses and decrypts a segmented audio chunk (s >= 1).
  static Uint8List decryptSegmentAudio({
    required Uint8List segmentBytes,
    required Uint8List contentKey,
    String? segmentUuidHex,
  }) {
    final normalizedUuid =
        (segmentUuidHex != null && segmentUuidHex.trim().isNotEmpty)
            ? segmentUuidHex.trim()
            : '3b42129256f35f75923663b69a1f52b2';
    final yeMagic = _hexToBytes(normalizedUuid);
    final view = ByteData.sublistView(segmentBytes);

    int uuidStart = -1;
    for (final atom in _parseAtoms(segmentBytes)) {
      if (atom.type == 'uuid' && atom.start + 24 <= atom.end && _matchesBytes(segmentBytes, yeMagic, atom.start + 8)) {
        uuidStart = atom.start;
        break;
      }
    }

    if (uuidStart < 0) {
      throw Exception('Qobuz segment UUID atom not found');
    }

    final base = uuidStart + 24;
    final dataOffset = view.getUint32(base + 4, Endian.big);
    final ivLen = segmentBytes[base + 8];
    final count = (segmentBytes[base + 9] << 16) | (segmentBytes[base + 10] << 8) | segmentBytes[base + 11];

    final dataStart = uuidStart + dataOffset;
    final firstEntryOffset = base + 12;
    final entrySize = 8 + ivLen;

    // Pass 1: validate frame entries and compute exact output buffer size.
    var entryOffset = firstEntryOffset;
    var cursor = dataStart;
    var totalDecryptedBytes = 0;
    for (var i = 0; i < count; i++) {
      if (entryOffset + entrySize > segmentBytes.length) {
        throw Exception('Truncated segment frame entries');
      }
      final size = view.getUint32(entryOffset, Endian.big);
      if (cursor + size > segmentBytes.length) {
        throw Exception('Frame overruns segment data');
      }
      totalDecryptedBytes += size;
      cursor += size;
      entryOffset += entrySize;
    }

    // Pass 2: decrypt directly into a single pre-allocated output buffer.
    final result = Uint8List(totalDecryptedBytes);
    final counter = Uint8List(16);
    final keyParam = KeyParameter(contentKey);
    final cipher = CTRStreamCipher(AESEngine());
    final copyLen = ivLen < 8 ? ivLen : 8;

    entryOffset = firstEntryOffset;
    cursor = dataStart;
    var outPos = 0;
    for (var i = 0; i < count; i++) {
      final size = view.getUint32(entryOffset, Endian.big);
      final flags = view.getUint16(entryOffset + 6, Endian.big);

      if (flags == 0) {
        result.setRange(outPos, outPos + size, segmentBytes, cursor);
      } else {
        if (copyLen > 0) {
          counter.setRange(0, copyLen, segmentBytes, entryOffset + 8);
        }
        if (copyLen < 16) {
          counter.fillRange(copyLen, 16, 0);
        }
        cipher.init(false, ParametersWithIV(keyParam, counter));
        cipher.processBytes(segmentBytes, cursor, size, result, outPos);
      }

      cursor += size;
      outPos += size;
      entryOffset += entrySize;
    }

    return result;
  }

  static Iterable<_Mp4Atom> _parseAtoms(Uint8List bytes) sync* {
    final view = ByteData.sublistView(bytes);
    var offset = 0;
    while (offset + 8 <= bytes.length) {
      var size = view.getUint32(offset, Endian.big);
      final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
      if (size == 1) {
        size = bytes.length - offset;
      }
      if (size < 8 || offset + size > bytes.length) return;
      yield _Mp4Atom(type: type, start: offset, end: offset + size);
      offset += size;
    }
  }

  static bool _matchesBytes(Uint8List buf, Uint8List target, int offset) {
    if (buf.length < offset + target.length) return false;
    for (var i = 0; i < target.length; i++) {
      if (buf[offset + i] != target[i]) return false;
    }
    return true;
  }

  static int _findPattern(Uint8List buf, List<int> pattern) {
    for (var i = 0; i <= buf.length - pattern.length; i++) {
      var match = true;
      for (var j = 0; j < pattern.length; j++) {
        if (buf[i + j] != pattern[j]) {
          match = false;
          break;
        }
      }
      if (match) return i;
    }
    return -1;
  }

  static String _bytesToBase64Url(Uint8List bytes) {
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static Uint8List _base64UrlToBytes(String str) {
    var b64 = str.replaceAll('-', '+').replaceAll('_', '/');
    while (b64.length % 4 != 0) {
      b64 += '=';
    }
    return base64Decode(b64);
  }

  static Uint8List hexToBytes(String hex) => _hexToBytes(hex);

  static Uint8List _hexToBytes(String hex) {
    final result = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < result.length; i++) {
      result[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return result;
  }

  static Uint8List _bigIntToFixedBytes(BigInt value, int length) {
    if (value.isNegative) {
      throw ArgumentError.value(value, 'value', 'must be non-negative');
    }
    final hex = value.toRadixString(16).padLeft(length * 2, '0');
    if (hex.length > length * 2) {
      throw ArgumentError.value(value, 'value', 'exceeds $length bytes');
    }
    return _hexToBytes(hex);
  }

  /// Creates an RFC 9449 ES256 DPoP proof JWT bound to a P-256 keypair.
  static String createDpopProof({
    required String privateKeyHex,
    required String publicKeyB64Url,
    required String method,
    required String url,
    String? nonce,
    int? iatOverride,
    String? jtiOverride,
  }) {
    final pubBytes = _base64UrlToBytes(publicKeyB64Url);
    final Uint8List x;
    final Uint8List y;
    if (pubBytes.length == 65 && pubBytes[0] == 0x04) {
      x = Uint8List.sublistView(pubBytes, 1, 33);
      y = Uint8List.sublistView(pubBytes, 33, 65);
    } else if (pubBytes.length == 64) {
      x = Uint8List.sublistView(pubBytes, 0, 32);
      y = Uint8List.sublistView(pubBytes, 32, 64);
    } else {
      throw ArgumentError.value(
        pubBytes.length,
        'publicKeyB64Url',
        'expected 65-byte uncompressed or 64-byte raw P-256 public key',
      );
    }

    final parsed = Uri.parse(url);
    final htu = Uri(
      scheme: parsed.scheme,
      userInfo: parsed.userInfo,
      host: parsed.host,
      port: parsed.hasPort ? parsed.port : null,
      path: parsed.path,
    ).toString();

    final header = <String, Object>{
      'typ': 'dpop+jwt',
      'alg': 'ES256',
      'jwk': <String, String>{
        'kty': 'EC',
        'crv': 'P-256',
        'x': _bytesToBase64Url(x),
        'y': _bytesToBase64Url(y),
      },
    };

    final String jti;
    if (jtiOverride != null && jtiOverride.isNotEmpty) {
      jti = jtiOverride;
    } else {
      final rand = Random.secure();
      final jtiBytes = Uint8List(16);
      for (var i = 0; i < jtiBytes.length; i++) {
        jtiBytes[i] = rand.nextInt(256);
      }
      jti = jtiBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    }

    final claims = <String, Object>{
      'jti': jti,
      'htm': method.toUpperCase(),
      'htu': htu,
      'iat': iatOverride ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000),
      if (nonce != null && nonce.isNotEmpty) 'nonce': nonce,
    };

    final headerB64 = _bytesToBase64Url(Uint8List.fromList(utf8.encode(jsonEncode(header))));
    final claimsB64 = _bytesToBase64Url(Uint8List.fromList(utf8.encode(jsonEncode(claims))));
    final signingInput = '$headerB64.$claimsB64';

    final d = BigInt.parse(privateKeyHex, radix: 16);
    final privKey = ECPrivateKey(d, _p256Params);
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64));
    signer.init(true, PrivateKeyParameter<ECPrivateKey>(privKey));
    final sig = signer.generateSignature(
      Uint8List.fromList(utf8.encode(signingInput)),
    ) as ECSignature;

    final halfN = _p256Params.n >> 1;
    final normalizedS = sig.s > halfN ? _p256Params.n - sig.s : sig.s;
    final raw = Uint8List(64)
      ..setRange(0, 32, _bigIntToFixedBytes(sig.r, 32))
      ..setRange(32, 64, _bigIntToFixedBytes(normalizedS, 32));
    return '$signingInput.${_bytesToBase64Url(raw)}';
  }

  /// Verifies the ES256 signature of an RFC 9449 DPoP proof JWT against its
  /// embedded JWK public key.
  static bool verifyDpopProofSignature(String jwt) {
    final parts = jwt.split('.');
    if (parts.length != 3) return false;
    try {
      final header = jsonDecode(utf8.decode(_base64UrlToBytes(parts[0]))) as Map<String, dynamic>;
      if (header['typ'] != 'dpop+jwt' || header['alg'] != 'ES256') return false;
      final jwk = header['jwk'] as Map<String, dynamic>?;
      if (jwk == null || jwk['kty'] != 'EC' || jwk['crv'] != 'P-256') return false;

      final xBytes = _base64UrlToBytes(jwk['x'] as String);
      final yBytes = _base64UrlToBytes(jwk['y'] as String);
      if (xBytes.length != 32 || yBytes.length != 32) return false;

      final uncompressed = Uint8List(65)
        ..[0] = 0x04
        ..setRange(1, 33, xBytes)
        ..setRange(33, 65, yBytes);
      final point = _p256Params.curve.decodePoint(uncompressed);
      if (point == null) return false;

      final sigBytes = _base64UrlToBytes(parts[2]);
      if (sigBytes.length != 64) return false;
      final rHex = sigBytes.sublist(0, 32).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final sHex = sigBytes.sublist(32, 64).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final sig = ECSignature(BigInt.parse(rHex, radix: 16), BigInt.parse(sHex, radix: 16));

      final pubKey = ECPublicKey(point, _p256Params);
      final verifier = ECDSASigner(SHA256Digest(), null);
      verifier.init(false, PublicKeyParameter<ECPublicKey>(pubKey));
      return verifier.verifySignature(
        Uint8List.fromList(utf8.encode('${parts[0]}.${parts[1]}')),
        sig,
      );
    } catch (_) {
      return false;
    }
  }
}

class _Mp4Atom {
  final String type;
  final int start;
  final int end;
  _Mp4Atom({required this.type, required this.start, required this.end});
}

class QobuzSegmentTableEntry {
  final int byteLength;
  final int sampleCount;
  QobuzSegmentTableEntry({required this.byteLength, required this.sampleCount});
}

class QobuzSegment0Info {
  final String kind;
  final Uint8List header;
  final List<QobuzSegmentTableEntry> table;
  QobuzSegment0Info({required this.kind, required this.header, required this.table});
}

