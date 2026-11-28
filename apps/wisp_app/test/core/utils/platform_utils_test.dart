// Copyright © 2026 wizeshi

import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/utils/platform_utils.dart';

void main() {
  group('platform_utils', () {
    test('kCompactWidthBreakpoint is 600.0', () {
      expect(kCompactWidthBreakpoint, 600.0);
    });

    test('platform flags match dart:io Platform invariants', () {
      final expectedDesktop =
          Platform.isLinux || Platform.isMacOS || Platform.isWindows;
      final expectedMobile = Platform.isAndroid || Platform.isIOS;
      final expectedApple = Platform.isIOS || Platform.isMacOS;

      expect(isDesktopPlatform, expectedDesktop);
      expect(isMobilePlatform, expectedMobile);
      expect(isApplePlatform, expectedApple);
      expect(isDesktopPlatform, isNot(equals(isMobilePlatform)));
    });

    testWidgets('context.isCompactWidth breaks cleanly at 600.0', (
      tester,
    ) async {
      Future<bool> probeWidth(double width) async {
        late bool compact;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(size: Size(width, 800)),
            child: Builder(
              builder: (context) {
                compact = context.isCompactWidth;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        return compact;
      }

      expect(await probeWidth(599.0), isTrue);
      expect(await probeWidth(600.0), isFalse);
      expect(await probeWidth(800.0), isFalse);
    });
  });
}
