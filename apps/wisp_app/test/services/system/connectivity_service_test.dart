// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/services/system/connectivity_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final service = ConnectivityService.instance;

  tearDown(() {
    service.resetForTesting();
  });

  group('ConnectivityService reachability guard', () {
    test('stays online when platform reports none but probe succeeds', () async {
      var probeCalls = 0;
      service.resetForTesting(probe: () async {
        probeCalls++;
        return true;
      });

      final emissions = <bool>[];
      final sub = service.onConnectivityChanged.listen(emissions.add);
      addTearDown(sub.cancel);

      final online = await service.applyPlatformResultsForTesting(
        const [ConnectivityResult.none],
      );
      await Future<void>.delayed(Duration.zero);

      expect(online, isTrue);
      expect(service.isOnline, isTrue);
      expect(service.isOnlineNotifier.value, isTrue);
      expect(probeCalls, equals(1));
      expect(emissions, isEmpty);
    });

    test('goes offline when platform reports none and probe fails', () async {
      var probeCalls = 0;
      service.resetForTesting(probe: () async {
        probeCalls++;
        return false;
      });

      final emissions = <bool>[];
      final sub = service.onConnectivityChanged.listen(emissions.add);
      addTearDown(sub.cancel);

      final online = await service.applyPlatformResultsForTesting(
        const [ConnectivityResult.none],
      );
      await Future<void>.delayed(Duration.zero);

      expect(online, isFalse);
      expect(service.isOnline, isFalse);
      expect(service.isOnlineNotifier.value, isFalse);
      expect(probeCalls, equals(1));
      expect(emissions, equals([false]));
    });

    test('recovers online when forceProbe succeeds after going offline', () async {
      var probeResult = false;
      service.resetForTesting(probe: () async => probeResult);

      final emissions = <bool>[];
      final sub = service.onConnectivityChanged.listen(emissions.add);
      addTearDown(sub.cancel);

      expect(
        await service.applyPlatformResultsForTesting(
          const [ConnectivityResult.none],
        ),
        isFalse,
      );

      probeResult = true;
      expect(
        await service.applyPlatformResultsForTesting(
          const [ConnectivityResult.none],
          forceProbe: true,
        ),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);

      expect(service.isOnline, isTrue);
      expect(service.isOnlineNotifier.value, isTrue);
      expect(emissions, equals([false, true]));
    });

    test('throttles repeated probes during failed probe cooldown', () async {
      var probeCalls = 0;
      service.resetForTesting(probe: () async {
        probeCalls++;
        return false;
      });

      expect(
        await service.applyPlatformResultsForTesting(
          const [ConnectivityResult.none],
        ),
        isFalse,
      );
      expect(
        await service.applyPlatformResultsForTesting(
          const [ConnectivityResult.none],
        ),
        isFalse,
      );
      expect(probeCalls, equals(1));

      expect(
        await service.applyPlatformResultsForTesting(
          const [ConnectivityResult.none],
          forceProbe: true,
        ),
        isFalse,
      );
      expect(probeCalls, equals(2));
    });

    test('ignores stale offline probe result after wifi event arrives', () async {
      final probeCompleter = Completer<bool>();
      service.resetForTesting(probe: () => probeCompleter.future);

      final offlineFuture = service.applyPlatformResultsForTesting(
        const [ConnectivityResult.none],
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        await service.applyPlatformResultsForTesting(
          const [ConnectivityResult.wifi],
        ),
        isTrue,
      );
      expect(service.isOnline, isTrue);

      probeCompleter.complete(false);
      await offlineFuture;

      expect(service.isOnline, isTrue);
      expect(service.isOnlineNotifier.value, isTrue);
    });

    test('setMockOnline overrides checkOnline without invoking probe', () async {
      var probeCalls = 0;
      service.resetForTesting(probe: () async {
        probeCalls++;
        return true;
      });

      service.setMockOnline(false);

      expect(await service.checkOnline(), isFalse);
      expect(service.isOnline, isFalse);
      expect(probeCalls, equals(0));
    });
  });
}
