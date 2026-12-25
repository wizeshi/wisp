// Copyright © 2026 wizeshi

import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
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
}
