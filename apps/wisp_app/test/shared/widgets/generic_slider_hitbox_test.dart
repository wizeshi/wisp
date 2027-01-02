// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';

void main() {
  testWidgets(
    'GenericSlider with minInteractiveHeight expands vertical hit target without altering layout height',
    (tester) async {
      double? latestValue;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 24),
                  SizedBox(
                    width: 240,
                    child: GenericSlider(
                      key: const ValueKey('slider'),
                      value: 0.25,
                      padding: EdgeInsets.zero,
                      trackHeight: 4,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 5,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 6,
                      ),
                      minInteractiveHeight: 44,
                      style: AppStyle.Spotify,
                      onChanged: (v) => latestValue = v,
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      );

      final sliderBox = tester.getRect(find.byKey(const ValueKey('slider')));
      final innerSliderBox = tester.getRect(find.byType(Slider));
      // Interactive hit box expands to at least 44dp while visual Slider stays compact.
      expect(sliderBox.height, equals(44));
      expect(innerSliderBox.height, lessThan(20));

      // Tapping 16px below the vertical center is still inside the 44dp hit box.
      await tester.tapAt(Offset(sliderBox.center.dx, sliderBox.center.dy + 16));
      await tester.pump();
      expect(latestValue, isNotNull);
      expect(latestValue!, closeTo(0.5, 0.08));
    },
  );
}
