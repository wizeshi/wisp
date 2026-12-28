// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/sources/cartridges/cartridge_tcp_bridge.dart';
import 'package:wisp/data/sources/cartridges/crypto_bridge_utils.dart';

String _bytesToHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('CryptoBridgeUtils generic binary helpers', () {
    test('sha1Bytes hashes raw binary bytes including >= 0x80 accurately', () {
      // SHA-1("") = da39a3ee5e6b4b0d3255bfef95601890afd80709
      expect(
        _bytesToHex(CryptoBridgeUtils.sha1Bytes(Uint8List(0))),
        equals('da39a3ee5e6b4b0d3255bfef95601890afd80709'),
      );
      // SHA-1(0xff, 0x80, 0x00, 0xfe, 'a') — invalid UTF-8 sequence to verify binary path
      final raw = Uint8List.fromList([0xff, 0x80, 0x00, 0xfe, 0x61]);
      final hex = _bytesToHex(CryptoBridgeUtils.sha1Bytes(raw));
      expect(hex.length, equals(40));
      // Must NOT equal sha1Hex of replacement-char decoded text
      expect(hex, isNot(equals(CryptoBridgeUtils.sha1Hex(utf8.decode(raw, allowMalformed: true)))));
    });

    test('hmacSha1Bytes matches RFC 2202 test vector 2', () {
      final key = Uint8List.fromList(utf8.encode('Jefe'));
      final data = Uint8List.fromList(utf8.encode('what do ya want for nothing?'));
      final mac = CryptoBridgeUtils.hmacSha1Bytes(key, data);
      expect(
        _bytesToHex(mac),
        equals('effcdf6ae5eb2fa2d27416d5f184df9c259a7c79'),
      );
    });

    test('modPowHex computes modular exponentiation and respects padBytes', () {
      // 2^10 mod 1000 = 24 = 0x18
      expect(CryptoBridgeUtils.modPowHex('2', 'a', '3e8'), equals('18'));
      expect(
        CryptoBridgeUtils.modPowHex('2', 'a', '3e8', padBytes: 4),
        equals('00000018'),
      );
      expect(
        () => CryptoBridgeUtils.modPowHex('2', '3', '0'),
        throwsArgumentError,
      );
    });
  });

  group('CartridgeTcpBridge', () {
    late ServerSocket server;
    late CartridgeTcpBridge bridge;

    setUp(() async {
      bridge = CartridgeTcpBridge();
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((client) {
        client.listen((chunk) {
          client.add(chunk);
        }, onDone: () {
          unawaited(client.close());
        });
      });
    });

    tearDown(() async {
      bridge.closeAll();
      await server.close();
    });

    test('connects, writes, reads exact bytes, and closes cleanly', () async {
      final id = await bridge.connect(
        ownerKey: 'auth/test',
        host: server.address.address,
        port: server.port,
      );

      final payload = Uint8List.fromList(utf8.encode('hello-tcp-bridge'));
      await bridge.write(ownerKey: 'auth/test', socketId: id, bytes: payload);
      final echoed = await bridge.readExact(
        ownerKey: 'auth/test',
        socketId: id,
        length: payload.length,
      );
      expect(echoed, equals(payload));

      bridge.close(ownerKey: 'auth/test', socketId: id);
      expect(
        () => bridge.readExact(ownerKey: 'auth/test', socketId: id, length: 1),
        throwsA(isA<SocketException>()),
      );
    });

    test('rejects cross-owner socket access', () async {
      final id = await bridge.connect(
        ownerKey: 'auth/owner',
        host: server.address.address,
        port: server.port,
      );

      expect(
        () => bridge.write(
          ownerKey: 'auth/other',
          socketId: id,
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
        throwsStateError,
      );
      expect(
        () => bridge.readExact(
          ownerKey: 'auth/other',
          socketId: id,
          length: 1,
        ),
        throwsStateError,
      );
      expect(
        () => bridge.close(ownerKey: 'auth/other', socketId: id),
        throwsStateError,
      );
    });

    test('enforces maxSocketsPerOwner and closeAllForOwner', () async {
      for (var i = 0; i < CartridgeTcpBridge.maxSocketsPerOwner; i++) {
        await bridge.connect(
          ownerKey: 'auth/capped',
          host: server.address.address,
          port: server.port,
        );
      }

      await expectLater(
        bridge.connect(
          ownerKey: 'auth/capped',
          host: server.address.address,
          port: server.port,
        ),
        throwsStateError,
      );

      bridge.closeAllForOwner('auth/capped');
      final reopened = await bridge.connect(
        ownerKey: 'auth/capped',
        host: server.address.address,
        port: server.port,
      );
      expect(reopened, greaterThan(0));
    });
  });
}
