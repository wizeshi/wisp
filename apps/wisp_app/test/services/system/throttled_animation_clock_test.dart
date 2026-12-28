// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';
import 'package:wisp/shared/widgets/display/focus_freeze_builder.dart';
import 'package:wisp/shared/widgets/overlay/waveform.dart';

void main() {
  setUp(() {
    ThrottledAnimationClock.instance.resetForTesting();
    ThrottledAnimationClock.cap60.resetForTesting();
    AppFocusService.instance.isFocused.value = true;
  });

  tearDown(() {
    ThrottledAnimationClock.instance.resetForTesting();
    ThrottledAnimationClock.cap60.resetForTesting();
    AppFocusService.instance.isFocused.value = true;
  });

  group('ThrottledAnimationClock', () {
    test('defaults to 30 fps and cap60 runs at 60 fps with auto start/stop', () {
      expect(ThrottledAnimationClock.defaultFps, equals(30));
      expect(ThrottledAnimationClock.instance.fps, equals(30));
      expect(ThrottledAnimationClock.cap60.fps, equals(60));
      expect(ThrottledAnimationClock.cap60.isRunning, isFalse);

      void listener() {}
      ThrottledAnimationClock.cap60.addListener(listener);
      expect(ThrottledAnimationClock.cap60.isRunning, isTrue);

      ThrottledAnimationClock.cap60.removeListener(listener);
      expect(ThrottledAnimationClock.cap60.isRunning, isFalse);
    });
    test('auto-starts on first listener and auto-stops on last listener', () async {
      final clock = ThrottledAnimationClock.instance;
      expect(clock.isRunning, isFalse);

      var ticks = 0;
      void listener() => ticks++;

      clock.setFps(20);
      clock.addListener(listener);
      expect(clock.isRunning, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(ticks, greaterThanOrEqualTo(2));

      final ticksBeforeStop = ticks;
      clock.removeListener(listener);
      expect(clock.isRunning, isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(ticks, equals(ticksBeforeStop));
    });

    test('setFps reschedules timer live', () async {
      final clock = ThrottledAnimationClock.instance;
      var ticks = 0;
      void listener() => ticks++;

      clock.setFps(5); // 200ms period
      clock.addListener(listener);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(ticks, lessThanOrEqualTo(1));

      ticks = 0;
      clock.setFps(50); // 20ms period
      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(ticks, greaterThanOrEqualTo(4));

      clock.removeListener(listener);
      expect(clock.isRunning, isFalse);
    });
  });

  group('FocusFreezeBuilder', () {
    testWidgets('freezes updates while unfocused and catches up on regain', (
      tester,
    ) async {
      var buildCount = 0;
      int? lastBuilt;

      Widget buildApp(int value) {
        return Directionality(
          textDirection: TextDirection.ltr,
          child: FocusFreezeBuilder<int>(
            value: value,
            builder: (context, v) {
              buildCount++;
              lastBuilt = v;
              return Text('$v');
            },
          ),
        );
      }

      await tester.pumpWidget(buildApp(1));
      expect(buildCount, 1);
      expect(lastBuilt, 1);

      AppFocusService.instance.isFocused.value = false;
      await tester.pump();
      await tester.pumpWidget(buildApp(2));
      await tester.pumpWidget(buildApp(3));
      expect(buildCount, 1);
      expect(lastBuilt, 1);
      expect(ThrottledAnimationClock.instance.isRunning, isFalse);

      AppFocusService.instance.isFocused.value = true;
      await tester.pump();
      expect(buildCount, 2);
      expect(lastBuilt, 3);
    });

    testWidgets('throttles updates while unfocused when throttledFps is set', (
      tester,
    ) async {
      var buildCount = 0;
      int? lastBuilt;

      Widget buildApp(int value) {
        return Directionality(
          textDirection: TextDirection.ltr,
          child: FocusFreezeBuilder<int>(
            value: value,
            throttledFps: 10, // 100ms interval
            builder: (context, v) {
              buildCount++;
              lastBuilt = v;
              return Text('$v');
            },
          ),
        );
      }

      await tester.pumpWidget(buildApp(0));
      expect(buildCount, 1);

      AppFocusService.instance.isFocused.value = false;
      await tester.pump();

      // Set clock FPS to match widget's throttle cadence and advance fake timer.
      ThrottledAnimationClock.instance.setFps(10);
      await tester.pumpWidget(buildApp(1));
      await tester.pumpWidget(buildApp(2));
      // Immediately throttled; only the first build ran.
      expect(buildCount, 1);
      expect(ThrottledAnimationClock.instance.isRunning, isTrue);

      await tester.pump(const Duration(milliseconds: 120));
      expect(buildCount, greaterThanOrEqualTo(2));
      expect(lastBuilt, 2);

      // Clean up widget tree so listener detaches cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(ThrottledAnimationClock.instance.isRunning, isFalse);
    });

    testWidgets('throttles while focused when throttleWhenFocused is true', (
      tester,
    ) async {
      var buildCount = 0;
      int? lastBuilt;

      Widget buildApp(int value) {
        return Directionality(
          textDirection: TextDirection.ltr,
          child: FocusFreezeBuilder<int>(
            value: value,
            throttleWhenFocused: true,
            focusedThrottledFps: 10, // 100ms interval
            builder: (context, v) {
              buildCount++;
              lastBuilt = v;
              return Text('$v');
            },
          ),
        );
      }

      ThrottledAnimationClock.instance.setFps(10);
      await tester.pumpWidget(buildApp(10));
      expect(buildCount, 1);

      await tester.pumpWidget(buildApp(11));
      await tester.pumpWidget(buildApp(12));
      expect(buildCount, 1);

      await tester.pump(const Duration(milliseconds: 120));
      expect(buildCount, greaterThanOrEqualTo(2));
      expect(lastBuilt, 12);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(ThrottledAnimationClock.instance.isRunning, isFalse);
    });
  });

  group('PlayingWaveform clock capping', () {
    testWidgets('uses throttled clock when focused throttling is enabled and cap60 otherwise', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = PreferencesProvider();
      await tester.pump();

      expect(prefs.throttleFocusedPlaybackAnimations, isTrue);
      expect(prefs.throttledAnimationFps, equals(30));

      Widget buildWaveform({bool active = true}) {
        return ChangeNotifierProvider<PreferencesProvider>.value(
          value: prefs,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: PlayingWaveform(
              color: Colors.white,
              active: active,
            ),
          ),
        );
      }

      // Focused + throttled (24 fps) -> uses instance, not cap60.
      await prefs.setThrottledAnimationFps(24);
      await tester.pumpWidget(buildWaveform());
      expect(ThrottledAnimationClock.instance.fps, equals(24));
      expect(ThrottledAnimationClock.instance.isRunning, isTrue);
      expect(ThrottledAnimationClock.cap60.isRunning, isFalse);

      // Focused + unthrottled -> capped at 60 fps via cap60, instance stopped.
      await prefs.setThrottleFocusedPlaybackAnimations(false);
      await tester.pump();
      expect(ThrottledAnimationClock.instance.isRunning, isFalse);
      expect(ThrottledAnimationClock.cap60.isRunning, isTrue);

      // Inactive waveform -> both clocks stop.
      await tester.pumpWidget(buildWaveform(active: false));
      expect(ThrottledAnimationClock.instance.isRunning, isFalse);
      expect(ThrottledAnimationClock.cap60.isRunning, isFalse);

      // Re-activate then dispose -> both clocks stop cleanly.
      await tester.pumpWidget(buildWaveform(active: true));
      expect(ThrottledAnimationClock.cap60.isRunning, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(ThrottledAnimationClock.instance.isRunning, isFalse);
      expect(ThrottledAnimationClock.cap60.isRunning, isFalse);
    });
  });
}
