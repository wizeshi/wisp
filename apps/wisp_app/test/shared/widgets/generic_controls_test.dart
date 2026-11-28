// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:wisp/shared/widgets/style/generic_radio.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';

void main() {
  group('GenericSwitch', () {
    testWidgets('uses Theme primary instead of Spotify green in AppleMusic', (
      tester,
    ) async {
      const appleAccent = Color(0xFFFA233B);
      final theme = AppTheme.dark(appStyle: AppStyle.AppleMusic).copyWith(
        colorScheme: const ColorScheme.dark(primary: appleAccent),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: GenericSwitch(
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      final glassSwitch = tester.widget<LiquidGlassSwitch>(
        find.byType(LiquidGlassSwitch),
      );
      expect(glassSwitch.activeColor, equals(appleAccent));
      expect(glassSwitch.activeColor, isNot(equals(const Color(0xFF1DB954))));
    });

    testWidgets('renders style-appropriate switches without PreferencesProvider', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('original'),
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: Scaffold(
            body: GenericSwitch(
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      expect(find.byType(M3ESwitch), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('spotify'),
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: GenericSwitch(
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      expect(find.byType(Switch), findsOneWidget);
    });
  });

  group('GenericSlider', () {
    testWidgets('renders M3ESlider for Original and clamps out-of-range values', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: Scaffold(
            body: Center(
              child: GenericSlider(
                value: 2.5,
                min: 0.0,
                max: 1.0,
                trackHeight: 5,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      final m3eSlider = tester.widget<M3ESlider>(find.byType(M3ESlider));
      expect(m3eSlider.value, 1.0);
      expect(m3eSlider.trackThickness, 5);
    });

    testWidgets('renders Material Slider for Spotify', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: Center(
              child: GenericSlider(
                value: -1.0,
                min: 0.0,
                max: 1.0,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 0.0);
    });

    testWidgets('fires continuous onChanged in AppleMusic even in unconstrained width', (
      tester,
    ) async {
      double? updated;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: UnconstrainedBox(
              child: GenericSlider(
                value: 0.25,
                min: 0.0,
                max: 1.0,
                onChanged: (v) => updated = v,
              ),
            ),
          ),
        ),
      );

      final glassSlider = tester.widget<LiquidGlassSlider>(
        find.byType(LiquidGlassSlider),
      );
      expect(glassSlider.isContinuous, isTrue);
      expect(glassSlider.layout.width, 280.0);
      glassSlider.onChanged(0.75);
      expect(updated, 0.75);
    });

    testWidgets('AppleMusic GenericSlider fills 100% of constrained width with compact thumbs', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('am-compact'),
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 100.0,
                child: GenericSlider(
                  value: 0.5,
                  trackHeight: 4,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 3,
                  ),
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      final glassSlider = tester.widget<LiquidGlassSlider>(
        find.byType(LiquidGlassSlider),
      );
      expect(glassSlider.layout.width, 100.0);
      expect(glassSlider.layout.horizontalInset, 0.0);
      expect(glassSlider.layout.thumbWidth, 8.0);
      expect(glassSlider.layout.thumbHeight, 8.0);
      expect(glassSlider.layout.liftedThumbWidth, lessThanOrEqualTo(16.0));
      expect(glassSlider.layout.liftedThumbHeight, lessThanOrEqualTo(14.0));
    });

    testWidgets('Original GenericSlider uses compact thumbLength and height when styled compactly', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('orig-compact'),
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 120.0,
                child: GenericSlider(
                  value: 0.5,
                  trackHeight: 4,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      final m3eSlider = tester.widget<M3ESlider>(find.byType(M3ESlider));
      expect(m3eSlider.thumbLength, isNotNull);
      expect(m3eSlider.thumbLength!, lessThanOrEqualTo(24.0));
      expect(m3eSlider.thumbLength!, lessThan(44.0));
      expect(tester.getSize(find.byType(M3ESlider)).height, lessThanOrEqualTo(32.0));
    });
  });

  group('GenericHorizontalRadioGroup', () {
    final scaleOptions = kUiScalePercentOptions
        .map((p) => GenericRadioOption<int>(value: p, label: '$p%'))
        .toList(growable: false);

    testWidgets('renders CupertinoRadio in AppleMusic and Radio in Original/Spotify', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('radio-apple'),
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: GenericHorizontalRadioGroup<int>(
              options: scaleOptions,
              groupValue: 100,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      expect(find.byType(CupertinoRadio<int>), findsNWidgets(7));
      expect(find.byType(Radio<int>), findsNothing);

      for (final style in [AppStyle.Original, AppStyle.Spotify]) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('radio-${style.name}'),
            theme: AppTheme.dark(appStyle: style),
            home: Scaffold(
              body: GenericHorizontalRadioGroup<int>(
                options: scaleOptions,
                groupValue: 100,
                onChanged: (_) {},
              ),
            ),
          ),
        );
        expect(find.byType(Radio<int>), findsNWidgets(7));
        expect(find.byType(CupertinoRadio<int>), findsNothing);
      }
    });

    testWidgets('displays all 7 percentage labels and fires onChanged on radio or label tap', (
      tester,
    ) async {
      int selected = 100;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return GenericHorizontalRadioGroup<int>(
                  options: scaleOptions,
                  groupValue: selected,
                  onChanged: (value) => setState(() => selected = value),
                );
              },
            ),
          ),
        ),
      );

      for (final p in kUiScalePercentOptions) {
        expect(find.text('$p%'), findsOneWidget);
      }

      await tester.tap(find.text('120%'));
      await tester.pump();
      expect(selected, 120);

      await tester.tap(find.byType(Radio<int>).first);
      await tester.pump();
      expect(selected, 70);
    });

    testWidgets('renders dotted connector by default and omits when showConnector is false', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('connector-on'),
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: Scaffold(
            body: GenericHorizontalRadioGroup<int>(
              options: scaleOptions,
              groupValue: 100,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(GenericHorizontalRadioGroup<int>),
          matching: find.byKey(
            const ValueKey('generic-horizontal-radio-connector'),
          ),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('connector-off'),
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: Scaffold(
            body: GenericHorizontalRadioGroup<int>(
              options: scaleOptions,
              groupValue: 100,
              showConnector: false,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      expect(
        find.descendant(
          of: find.byType(GenericHorizontalRadioGroup<int>),
          matching: find.byKey(
            const ValueKey('generic-horizontal-radio-connector'),
          ),
        ),
        findsNothing,
      );
    });
  });
}
