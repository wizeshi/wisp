import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp_jvm/wisp_jvm.dart';

void main() {
  group('JvmDaemonIdleTracker', () {
    test('fires idle shutdown after timeout when no requests are in flight', () async {
      var running = true;
      var shutdownCalls = 0;
      final tracker = JvmDaemonIdleTracker(
        idleTimeout: const Duration(milliseconds: 60),
        isRunning: () => running,
        onIdleShutdown: () async {
          shutdownCalls++;
          running = false;
        },
      );

      final result = await tracker.runTracked(() async => 42);
      expect(result, 42);
      expect(tracker.inFlightCount, 0);
      expect(tracker.isIdleTimerActive, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 110));
      expect(shutdownCalls, 1);
      expect(running, isFalse);
      expect(tracker.isIdleTimerActive, isFalse);
    });

    test('suppresses shutdown while any request is in flight', () async {
      var running = true;
      var shutdownCalls = 0;
      final tracker = JvmDaemonIdleTracker(
        idleTimeout: const Duration(milliseconds: 50),
        isRunning: () => running,
        onIdleShutdown: () async {
          shutdownCalls++;
          running = false;
        },
      );

      final gate = Completer<void>();
      final first = tracker.runTracked(() => gate.future);
      expect(tracker.inFlightCount, 1);
      expect(tracker.isIdleTimerActive, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(shutdownCalls, 0);

      gate.complete();
      await first;
      expect(tracker.inFlightCount, 0);
      expect(tracker.isIdleTimerActive, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(shutdownCalls, 1);
    });
  });
}
