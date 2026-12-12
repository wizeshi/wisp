// Copyright © 2026 wizeshi

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/features/connect/services/lan_connect_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const permissionChannel = MethodChannel(
    'flutter.baseflow.com/permissions/methods',
  );
  const multicastChannel = MethodChannel('flutter_multicast_lock');

  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(permissionChannel, (call) async {
      if (call.method == 'requestPermissions') {
        final List<dynamic> permissions =
            (call.arguments as List<dynamic>?) ?? const [];
        return <int, int>{for (final p in permissions.cast<int>()) p: 1};
      }
      if (call.method == 'checkPermissionStatus') {
        return 1;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(multicastChannel, (call) async {
      if (call.method == 'isMulticastLockHeld') {
        return true;
      }
      return null;
    });
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(permissionChannel, null);
    messenger.setMockMethodCallHandler(multicastChannel, null);
  });

  test(
    'LanConnectService does not deadlock when port 47112 is already bound and disposes promptly',
    () async {
      ServerSocket? blocker;
      try {
        blocker = await ServerSocket.bind(InternetAddress.anyIPv4, 47112);
      } on SocketException {
        // Port 47112 is already occupied on this host, which exercises the same path.
      }
      addTearDown(() async {
        await blocker?.close();
      });

      final service = LanConnectService();

      await expectLater(
        service.start(
          localDeviceId: 'test-device',
          localDeviceName: 'Test Device',
          localPlatform: 'windows',
        ),
        throwsA(isA<SocketException>()),
      );

      final watch = Stopwatch()..start();
      await service.dispose().timeout(const Duration(milliseconds: 500));
      watch.stop();

      expect(watch.elapsedMilliseconds, lessThan(500));
    },
  );
}
