// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/utils/ui_scale.dart';

void main() {
  group('computeAutoScaleForLogicalDisplaySize', () {
    test('anchors 2560x1440 and 3440x1440 ultrawide to 1.0x', () {
      expect(computeAutoScaleForLogicalDisplaySize(const Size(2560, 1440)), 1.0);
      expect(computeAutoScaleForLogicalDisplaySize(const Size(3440, 1440)), 1.0);
      expect(computeAutoScaleForLogicalDisplaySize(const Size(1440, 2560)), 1.0);
    });

    test('scales 1080p to 0.75x and clamps lower resolutions to 0.75x', () {
      expect(computeAutoScaleForLogicalDisplaySize(const Size(1920, 1080)), 0.75);
      expect(computeAutoScaleForLogicalDisplaySize(const Size(1366, 768)), 0.75);
    });

    test('scales 4K@100% to 1.5x and clamps higher resolutions to 1.5x', () {
      expect(computeAutoScaleForLogicalDisplaySize(const Size(3840, 2160)), 1.5);
      expect(computeAutoScaleForLogicalDisplaySize(const Size(5120, 2880)), 1.5);
    });

    test('scales 4K@150% OS DPI (2560x1440 logical) to 1.0x', () {
      const physical4k = Size(3840, 2160);
      const osDpr = 1.5;
      final logical = physical4k / osDpr;
      expect(computeAutoScaleForLogicalDisplaySize(logical), 1.0);
    });

    test('falls back to 1.0x for zero or invalid sizes', () {
      expect(computeAutoScaleForLogicalDisplaySize(Size.zero), 1.0);
      expect(
        computeAutoScaleForLogicalDisplaySize(const Size(double.nan, 1440)),
        1.0,
      );
    });
  });

  group('normalizeUiScalePercent & stepUiScalePercentValue', () {
    test('returns default 100 for null and keeps valid options', () {
      expect(normalizeUiScalePercent(null), kDefaultUiScalePercent);
      for (final option in kUiScalePercentOptions) {
        expect(normalizeUiScalePercent(option), option);
      }
    });

    test('snaps out-of-range and intermediate values to nearest stop', () {
      expect(normalizeUiScalePercent(50), 70);
      expect(normalizeUiScalePercent(160), 130);
      expect(normalizeUiScalePercent(84), 80);
      expect(normalizeUiScalePercent(86), 90);
    });

    test('steps forward and backward and clamps at 70 and 130', () {
      expect(stepUiScalePercentValue(100, 1), 110);
      expect(stepUiScalePercentValue(100, -1), 90);
      expect(stepUiScalePercentValue(130, 1), 130);
      expect(stepUiScalePercentValue(70, -1), 70);
    });
  });

  group('computeEffectiveUiScale', () {
    test('multiplies autoScale and user percentage when enabled', () {
      expect(
        computeEffectiveUiScale(
          autoScale: 0.75,
          userScalePercent: 120,
          enabled: true,
        ),
        closeTo(0.9, 1e-6),
      );
      expect(
        computeEffectiveUiScale(
          autoScale: 1.5,
          userScalePercent: 80,
          enabled: true,
        ),
        closeTo(1.2, 1e-6),
      );
    });

    test('returns 1.0 when disabled', () {
      expect(
        computeEffectiveUiScale(
          autoScale: 1.5,
          userScalePercent: 130,
          enabled: false,
        ),
        1.0,
      );
    });
  });

  group('computeDesktopWindowSizes', () {
    test('keeps 1280x800 and 800x600 at 1.0x on 1440p', () {
      final result = computeDesktopWindowSizes(const Size(2560, 1440), 1.0);
      expect(result.initialSize, const Size(1280, 800));
      expect(result.minimumSize, const Size(800, 600));
    });

    test('scales proportionally on 1080p and 4K', () {
      final fhd = computeDesktopWindowSizes(const Size(1920, 1080), 0.75);
      expect(fhd.initialSize, const Size(960, 600));
      expect(fhd.minimumSize, const Size(600, 450));

      final uhd = computeDesktopWindowSizes(const Size(3840, 2160), 1.5);
      expect(uhd.initialSize, const Size(1920, 1200));
      expect(uhd.minimumSize, const Size(1200, 900));
    });

    test('clamps window size within small display bounds', () {
      final small = computeDesktopWindowSizes(const Size(1024, 600), 1.0);
      expect(small.minimumSize.width, lessThanOrEqualTo(1024 * 0.85));
      expect(small.minimumSize.height, lessThanOrEqualTo(600 * 0.85));
      expect(small.initialSize.width, lessThanOrEqualTo(1024 * 0.92));
      expect(small.initialSize.height, lessThanOrEqualTo(600 * 0.92));
    });
  });

  group('scaleMediaQueryData & unscaleMediaQueryData', () {
    test('round-trips size, dpr, and insets accurately', () {
      const base = MediaQueryData(
        size: Size(1920, 1080),
        devicePixelRatio: 1.0,
        padding: EdgeInsets.only(top: 24, bottom: 16),
        viewInsets: EdgeInsets.only(bottom: 12),
        viewPadding: EdgeInsets.only(top: 24, bottom: 16),
        systemGestureInsets: EdgeInsets.only(left: 8),
      );
      const scale = 0.75;
      final scaled = scaleMediaQueryData(base, scale);
      expect(scaled.size, const Size(2560, 1440));
      expect(scaled.devicePixelRatio, 0.75);
      expect(scaled.padding, const EdgeInsets.only(top: 32, bottom: 64 / 3));

      final restored = unscaleMediaQueryData(scaled, scale);
      expect(restored.size.width, closeTo(base.size.width, 1e-6));
      expect(restored.size.height, closeTo(base.size.height, 1e-6));
      expect(restored.devicePixelRatio, closeTo(base.devicePixelRatio, 1e-6));
      expect(restored.padding.top, closeTo(base.padding.top, 1e-6));
    });
  });
}
