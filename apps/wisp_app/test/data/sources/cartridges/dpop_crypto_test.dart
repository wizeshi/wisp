// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/sources/cartridges/auth_device_code_dialog.dart';
import 'package:wisp/data/sources/cartridges/jumo_crypto_utils.dart';

Map<String, dynamic> _decodeJwtPart(String part) {
  var b64 = part.replaceAll('-', '+').replaceAll('_', '/');
  while (b64.length % 4 != 0) {
    b64 += '=';
  }
  return jsonDecode(utf8.decode(base64Decode(b64))) as Map<String, dynamic>;
}

List<int> _decodeB64UrlBytes(String part) {
  var b64 = part.replaceAll('-', '+').replaceAll('_', '/');
  while (b64.length % 4 != 0) {
    b64 += '=';
  }
  return base64Decode(b64);
}

void main() {
  test('createDpopProof emits valid RFC 9449 ES256 JWT and verifies signature', () {
    final pair = JumoCryptoUtils.generateP256KeyPair();
    final jwt = JumoCryptoUtils.createDpopProof(
      privateKeyHex: pair['privateKeyHex']!,
      publicKeyB64Url: pair['publicKey']!,
      method: 'post',
      url: 'https://accounts.spotify.com/api/token?foo=bar#frag',
      nonce: 'server-nonce-123',
      iatOverride: 1700000000,
      jtiOverride: 'fixed-jti-001',
    );

    final parts = jwt.split('.');
    expect(parts.length, 3);

    final header = _decodeJwtPart(parts[0]);
    expect(header['typ'], 'dpop+jwt');
    expect(header['alg'], 'ES256');
    final jwk = header['jwk'] as Map<String, dynamic>;
    expect(jwk['kty'], 'EC');
    expect(jwk['crv'], 'P-256');
    expect(_decodeB64UrlBytes(jwk['x'] as String).length, 32);
    expect(_decodeB64UrlBytes(jwk['y'] as String).length, 32);

    final claims = _decodeJwtPart(parts[1]);
    expect(claims['jti'], 'fixed-jti-001');
    expect(claims['htm'], 'POST');
    expect(claims['htu'], 'https://accounts.spotify.com/api/token');
    expect(claims['iat'], 1700000000);
    expect(claims['nonce'], 'server-nonce-123');

    final sigBytes = _decodeB64UrlBytes(parts[2]);
    expect(sigBytes.length, 64);

    expect(JumoCryptoUtils.verifyDpopProofSignature(jwt), isTrue);

    // Tampered payload must fail signature verification.
    final tamperedClaims = base64UrlEncode(
      utf8.encode(jsonEncode({...claims, 'htm': 'GET'})),
    ).replaceAll('=', '');
    expect(
      JumoCryptoUtils.verifyDpopProofSignature('${parts[0]}.$tamperedClaims.${parts[2]}'),
      isFalse,
    );
  });

  test('createDpopProof omits nonce when null or empty', () {
    final pair = JumoCryptoUtils.generateP256KeyPair();
    final jwt = JumoCryptoUtils.createDpopProof(
      privateKeyHex: pair['privateKeyHex']!,
      publicKeyB64Url: pair['publicKey']!,
      method: 'POST',
      url: 'https://accounts.spotify.com/api/token',
    );

    final parts = jwt.split('.');
    final claims = _decodeJwtPart(parts[1]);
    expect(claims.containsKey('nonce'), isFalse);
    expect(claims['jti'], isA<String>());
    expect((claims['jti'] as String).length, 32);
    expect(JumoCryptoUtils.verifyDpopProofSignature(jwt), isTrue);
  });

  test('createDpopProof always normalizes ES256 signature s to low-S', () {
    final curveOrderN = BigInt.parse(
      'FFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551',
      radix: 16,
    );
    final halfN = curveOrderN >> 1;
    final pair = JumoCryptoUtils.generateP256KeyPair();

    for (var i = 0; i < 16; i++) {
      final jwt = JumoCryptoUtils.createDpopProof(
        privateKeyHex: pair['privateKeyHex']!,
        publicKeyB64Url: pair['publicKey']!,
        method: 'POST',
        url: 'https://accounts.spotify.com/api/token',
        jtiOverride: 'low-s-test-$i',
      );
      expect(JumoCryptoUtils.verifyDpopProofSignature(jwt), isTrue);

      final sigBytes = _decodeB64UrlBytes(jwt.split('.')[2]);
      expect(sigBytes.length, 64);
      final sHex = sigBytes
          .sublist(32, 64)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      final s = BigInt.parse(sHex, radix: 16);
      expect(s.compareTo(BigInt.one) >= 0, isTrue);
      expect(s.compareTo(halfN) <= 0, isTrue);
    }
  });

  test('AuthDeviceCodeDialog.createDpopProofInIsolate works from instance holding a Timer', () async {
    final holder = _TimerHolder();
    try {
      final pair = JumoCryptoUtils.generateP256KeyPair();
      final jwt = await holder.mintProof(
        privateKeyHex: pair['privateKeyHex']!,
        publicKeyB64Url: pair['publicKey']!,
        url: 'https://accounts.spotify.com/api/token',
        nonce: 'nonce-123',
      );
      expect(JumoCryptoUtils.verifyDpopProofSignature(jwt), isTrue);
    } finally {
      holder.dispose();
    }
  });
}

class _TimerHolder {
  final Timer _timer = Timer.periodic(const Duration(seconds: 60), (_) {});

  Future<String> mintProof({
    required String privateKeyHex,
    required String publicKeyB64Url,
    required String url,
    String? nonce,
  }) async {
    Future<String> nested() async {
      return AuthDeviceCodeDialog.createDpopProofInIsolate(
        privateKeyHex: privateKeyHex,
        publicKeyB64Url: publicKeyB64Url,
        url: url,
        nonce: nonce,
      );
    }

    return nested();
  }

  void dispose() => _timer.cancel();
}
