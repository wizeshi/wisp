// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/sources/cartridges/cartridge_ws_bridge.dart';

void main() {
  group('CartridgeWebSocketBridge', () {
    late HttpServer server;
    late String wsUrl;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.transform(WebSocketTransformer()).listen((WebSocket client) {
        client.listen((dynamic data) {
          client.add(data);
        });
      });
      wsUrl = 'ws://127.0.0.1:${server.port}/';
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('echoes text and binary messages and emits close once', () async {
      final bridge = CartridgeWebSocketBridge();
      final events = <Map<String, dynamic>>[];
      final textReceived = Completer<void>();
      final binaryReceived = Completer<void>();
      final closedReceived = Completer<void>();

      final wsId = await bridge.connect(
        ownerKey: 'handoff/test',
        url: wsUrl,
        onEvent: (_, event) {
          events.add(event);
          if (event['type'] == 'message' && event['isBinary'] == false && !textReceived.isCompleted) {
            textReceived.complete();
          }
          if (event['type'] == 'message' && event['isBinary'] == true && !binaryReceived.isCompleted) {
            binaryReceived.complete();
          }
          if (event['type'] == 'close' && !closedReceived.isCompleted) {
            closedReceived.complete();
          }
        },
      );

      bridge.send(ownerKey: 'handoff/test', wsId: wsId, data: 'hello-ws');
      await textReceived.future.timeout(const Duration(seconds: 5));

      bridge.send(
        ownerKey: 'handoff/test',
        wsId: wsId,
        bytes: Uint8List.fromList([1, 2, 3, 4]),
      );
      await binaryReceived.future.timeout(const Duration(seconds: 5));

      bridge.close(ownerKey: 'handoff/test', wsId: wsId);
      await closedReceived.future.timeout(const Duration(seconds: 5));
      bridge.close(ownerKey: 'handoff/test', wsId: wsId);

      expect(events.where((e) => e['type'] == 'message' && e['data'] == 'hello-ws'), hasLength(1));
      expect(events.where((e) => e['type'] == 'message' && e['isBinary'] == true), hasLength(1));
      expect(events.where((e) => e['type'] == 'close'), hasLength(1));

      bridge.closeAll();
    });

    test('enforces maxSocketsPerOwner and isolates closeAllForOwner', () async {
      final bridge = CartridgeWebSocketBridge();
      final ownerAClosed = <int>[];
      final ownerBClosed = <int>[];

      final a1 = await bridge.connect(
        ownerKey: 'ownerA',
        url: wsUrl,
        onEvent: (id, evt) {
          if (evt['type'] == 'close') ownerAClosed.add(id);
        },
      );
      final a2 = await bridge.connect(
        ownerKey: 'ownerA',
        url: wsUrl,
        onEvent: (id, evt) {
          if (evt['type'] == 'close') ownerAClosed.add(id);
        },
      );
      await expectLater(
        bridge.connect(ownerKey: 'ownerA', url: wsUrl, onEvent: (_, _) {}),
        throwsStateError,
      );

      final b1 = await bridge.connect(
        ownerKey: 'ownerB',
        url: wsUrl,
        onEvent: (id, evt) {
          if (evt['type'] == 'close') ownerBClosed.add(id);
        },
      );

      bridge.closeAllForOwner('ownerA');
      expect(ownerAClosed, containsAll([a1, a2]));
      expect(ownerBClosed, isEmpty);

      // ownerB socket must still be usable
      expect(() => bridge.send(ownerKey: 'ownerB', wsId: b1, data: 'still-open'), returnsNormally);
      bridge.closeAll();
    });
  });
}
