// Copyright © 2026 wizeshi

import 'dart:ui' show PointerDeviceKind;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/overlay/hover.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

void main() {
  group('GenericIconButton', () {
    testWidgets('renders CupertinoButton when style is AppleMusic', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: GenericIconButton(
              style: AppStyle.AppleMusic,
              icon: const Icon(Icons.play_arrow),
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byType(CupertinoButton), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('renders IconButton when style is Spotify', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: GenericIconButton(
              style: AppStyle.Spotify,
              icon: const Icon(Icons.play_arrow),
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byType(IconButton), findsOneWidget);
      expect(find.byType(CupertinoButton), findsNothing);
    });

    testWidgets('infers AppleMusic from ambient theme when style is omitted', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: GenericIconButton(
              icon: const Icon(Icons.play_arrow),
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byType(CupertinoButton), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('infers Spotify from ambient theme when style is omitted', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: GenericIconButton(
              icon: const Icon(Icons.play_arrow),
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byType(IconButton), findsOneWidget);
      expect(find.byType(CupertinoButton), findsNothing);
    });

    testWidgets('triggers onPressed when clicked', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: GenericIconButton(
              icon: const Icon(Icons.play_arrow),
              onPressed: () => tapped = true,
            ),
          ),
        ),
      );

      await tester.tap(find.byType(GenericIconButton));
      expect(tapped, isTrue);
    });

    testWidgets('Cupertino button inside InkWell does not trigger parent InkWell', (tester) async {
      var parentTapped = false;
      var childTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: Material(
              child: InkWell(
                onTap: () => parentTapped = true,
                child: SizedBox(
                  width: 100,
                  height: 100,
                  child: Center(
                    child: GenericIconButton(
                      style: AppStyle.AppleMusic,
                      icon: const Icon(Icons.more_horiz),
                      onPressed: () => childTapped = true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(GenericIconButton));
      expect(childTapped, isTrue);
      expect(parentTapped, isFalse);
    });

    testWidgets('Cupertino icon button has comfortable minimum size by default', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: GenericIconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: () {},
            ),
          ),
        ),
      );

      final button = tester.widget<CupertinoButton>(find.byType(CupertinoButton));
      expect(button.minimumSize, const Size(40, 40));
      expect(button.padding, const EdgeInsets.all(8));
    });

    testWidgets('applies hoverColor in Spotify mode', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: GenericIconButton(
              icon: const Icon(Icons.close),
              onPressed: () {},
              hoverColor: Colors.red,
            ),
          ),
        ),
      );

      final iconBtn = tester.widget<IconButton>(find.byType(IconButton));
      expect(iconBtn.hoverColor, Colors.red);
      final overlay = iconBtn.style?.overlayColor?.resolve({WidgetState.hovered});
      expect(overlay, Colors.red);
    });

    testWidgets('applies hoverColor in AppleMusic mode on hover', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: GenericIconButton(
              icon: const Icon(Icons.close),
              onPressed: () {},
              hoverColor: Colors.red,
            ),
          ),
        ),
      );

      var cupertinoBtn = tester.widget<CupertinoButton>(find.byType(CupertinoButton));
      expect(cupertinoBtn.color, isNull);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(tester.getCenter(find.byType(GenericIconButton)));
      await tester.pumpAndSettle();

      cupertinoBtn = tester.widget<CupertinoButton>(find.byType(CupertinoButton));
      expect(cupertinoBtn.color, Colors.red);

      await gesture.moveTo(const Offset(500, 500));
      await tester.pumpAndSettle();

      cupertinoBtn = tester.widget<CupertinoButton>(find.byType(CupertinoButton));
      expect(cupertinoBtn.color, isNull);
    });
  });

  group('GenericFilledButton', () {
    testWidgets('renders CupertinoButton when style is AppleMusic', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: GenericFilledButton(
              style: AppStyle.AppleMusic,
              onPressed: () {},
              child: const Text('Play'),
            ),
          ),
        ),
      );

      expect(find.byType(CupertinoButton), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('renders FilledButton when style is Spotify', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: GenericFilledButton(
              style: AppStyle.Spotify,
              onPressed: () {},
              child: const Text('Play'),
            ),
          ),
        ),
      );

      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.byType(CupertinoButton), findsNothing);
    });

    testWidgets('renders icon and label properly with .icon constructor', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
          home: Scaffold(
            body: GenericFilledButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: const Text('Play'),
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.text('Play'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);
      expect(find.byType(CupertinoButton), findsOneWidget);
    });
  });

  group('GenericButton and convenience classes', () {
    testWidgets('renders TextButton and CupertinoButton appropriately', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: GenericTextButton(
              onPressed: () {},
              child: const Text('TextBtn'),
            ),
          ),
        ),
      );

      expect(find.byType(TextButton), findsOneWidget);
      expect(find.byType(CupertinoButton), findsNothing);
    });

    testWidgets('renders OutlinedButton and CupertinoButton appropriately', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: GenericOutlinedButton(
              onPressed: () {},
              child: const Text('OutlinedBtn'),
            ),
          ),
        ),
      );

      expect(find.byType(OutlinedButton), findsOneWidget);
      expect(find.byType(CupertinoButton), findsNothing);
    });

    testWidgets('renders ElevatedButton and CupertinoButton appropriately', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: GenericElevatedButton(
              onPressed: () {},
              child: const Text('ElevatedBtn'),
            ),
          ),
        ),
      );

      expect(find.byType(ElevatedButton), findsOneWidget);
      expect(find.byType(CupertinoButton), findsNothing);
    });
  });

  group('Original M3E button variants', () {
    testWidgets('GenericIconButton renders M3EIconButton for AppStyle.Original', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: Scaffold(
            body: GenericIconButton(
              icon: const Icon(Icons.play_arrow),
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byType(M3EIconButton), findsOneWidget);
      expect(find.byType(CupertinoButton), findsNothing);
    });

    testWidgets('GenericFilledButton and GenericButton render M3EButton for AppStyle.Original', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: Scaffold(
            body: Column(
              children: [
                GenericFilledButton(
                  onPressed: () {},
                  child: const Text('Filled'),
                ),
                GenericOutlinedButton(
                  onPressed: () {},
                  child: const Text('Outlined'),
                ),
                GenericTextButton(
                  onPressed: () {},
                  child: const Text('Text'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(M3EButton), findsNWidgets(3));
    });

    testWidgets('GenericIconButton with zero padding and empty constraints renders tightly in Original', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Original),
          home: Scaffold(
            body: Center(
              child: GenericIconButton(
                style: AppStyle.Original,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: const Icon(Icons.volume_up, size: 18),
                onPressed: () {},
              ),
            ),
          ),
        ),
      );

      final buttonSize = tester.getSize(find.byType(M3EIconButton));
      expect(buttonSize, const Size(18, 18));
    });

    testWidgets(
      'GenericFilledButton with CircleBorder in 48x48 renders circular md M3EIconButton',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: GenericFilledButton(
                    style: AppStyle.Original,
                    onPressed: () {},
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                    child: const Icon(Icons.play_arrow, size: 26),
                  ),
                ),
              ),
            ),
          ),
        );

        final m3eBtn = tester.widget<M3EIconButton>(find.byType(M3EIconButton));
        expect(m3eBtn.size, M3EIconButtonSize.md);
        expect(m3eBtn.shape, M3EIconButtonShapeVariant.round);
        expect(tester.getSize(find.byType(M3EIconButton)), const Size(48, 48));

        final innerIconButton = tester.widget<IconButton>(
          find.byType(IconButton),
        );
        expect(innerIconButton.style?.fixedSize?.resolve({}), const Size(48, 48));
        final resolvedShape =
            innerIconButton.style?.shape?.resolve({}) as RoundedRectangleBorder;
        final resolvedRadius =
            resolvedShape.borderRadius.resolve(TextDirection.ltr);
        expect(resolvedRadius.topLeft.x, greaterThanOrEqualTo(24));
      },
    );

    testWidgets(
      'GenericFilledButton with CircleBorder in 36x36 renders circular sm M3EIconButton',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: GenericFilledButton(
                    style: AppStyle.Original,
                    onPressed: () {},
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                    child: const Icon(Icons.play_arrow, size: 20),
                  ),
                ),
              ),
            ),
          ),
        );

        final m3eBtn = tester.widget<M3EIconButton>(find.byType(M3EIconButton));
        expect(m3eBtn.size, M3EIconButtonSize.sm);
        expect(m3eBtn.shape, M3EIconButtonShapeVariant.round);
        expect(tester.getSize(find.byType(M3EIconButton)), const Size(36, 36));

        final innerIconButton = tester.widget<IconButton>(
          find.byType(IconButton),
        );
        final resolvedShape =
            innerIconButton.style?.shape?.resolve({}) as RoundedRectangleBorder;
        final resolvedRadius =
            resolvedShape.borderRadius.resolve(TextDirection.ltr);
        expect(resolvedRadius.topLeft.x, greaterThanOrEqualTo(18));
      },
    );

    testWidgets(
      'GenericButton.filled forwards CircleBorder to circular M3EIconButton',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: GenericButton.filled(
                    style: AppStyle.Original,
                    onPressed: () {},
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                    child: const Icon(Icons.play_arrow, size: 24),
                  ),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(M3EIconButton), findsOneWidget);
        expect(tester.getSize(find.byType(M3EIconButton)), const Size(48, 48));
      },
    );

    testWidgets(
      'GenericIconButton with lightweight: true renders IconButton instead of M3EIconButton in Original',
      (tester) async {
        var tapped = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: GenericIconButton(
                style: AppStyle.Original,
                lightweight: true,
                icon: const Icon(Icons.favorite_border),
                onPressed: () => tapped = true,
              ),
            ),
          ),
        );

        expect(find.byType(IconButton), findsOneWidget);
        expect(find.byType(M3EIconButton), findsNothing);
        await tester.tap(find.byType(GenericIconButton));
        expect(tapped, isTrue);
      },
    );

    testWidgets(
      'GenericIconButton and GenericFilledButton use Flutter Tooltip instead of M3ETooltip in Original',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: Column(
                children: [
                  GenericIconButton(
                    style: AppStyle.Original,
                    tooltip: 'Like',
                    icon: const Icon(Icons.favorite),
                    onPressed: () {},
                  ),
                  GenericFilledButton(
                    style: AppStyle.Original,
                    tooltip: 'Play',
                    onPressed: () {},
                    child: const Text('Play'),
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.byType(Tooltip), findsNWidgets(2));
        expect(find.byType(M3ETooltip), findsNothing);
      },
    );
  });

  group('Tooltip semantics safety', () {
    testWidgets(
      'Original GenericIconButton shows tooltip and leaves cleanly with semantics enabled',
      (tester) async {
        final semantics = tester.ensureSemantics();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: Center(
                child: GenericIconButton(
                  style: AppStyle.Original,
                  tooltip: 'Like',
                  icon: const Icon(Icons.favorite),
                  onPressed: () {},
                ),
              ),
            ),
          ),
        );

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        await gesture.moveTo(tester.getCenter(find.byType(GenericIconButton)));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(find.text('Like'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await gesture.moveTo(Offset.zero);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );

    testWidgets(
      'Original circular GenericFilledButton shows tooltip and leaves cleanly with semantics enabled',
      (tester) async {
        final semantics = tester.ensureSemantics();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: GenericFilledButton(
                    style: AppStyle.Original,
                    tooltip: 'Play',
                    onPressed: () {},
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                    child: const Icon(Icons.play_arrow, size: 26),
                  ),
                ),
              ),
            ),
          ),
        );

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        await gesture.moveTo(
          tester.getCenter(find.byType(GenericFilledButton)),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(find.text('Play'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await gesture.moveTo(Offset.zero);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );

    testWidgets(
      'HoverVisible fading to opacity 0 while tooltip is visible keeps semantics valid',
      (tester) async {
        final semantics = tester.ensureSemantics();

        var alwaysVisible = true;
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: Center(
                child: StatefulBuilder(
                  builder: (context, setState) {
                    setHostState = setState;
                    return HoverVisible(
                      alwaysVisible: alwaysVisible,
                      child: GenericIconButton(
                        style: AppStyle.Original,
                        tooltip: 'Hover action',
                        icon: const Icon(Icons.more_horiz),
                        onPressed: () {},
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        await gesture.moveTo(tester.getCenter(find.byType(GenericIconButton)));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(find.text('Hover action'), findsOneWidget);
        expect(tester.takeException(), isNull);

        setHostState(() => alwaysVisible = false);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );

    testWidgets(
      'Adjacent Original GenericIconButtons inside shared GestureDetector show tooltips cleanly',
      (tester) async {
        final semantics = tester.ensureSemantics();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: Center(
                child: GestureDetector(
                  onTap: () {},
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GenericIconButton(
                        key: const Key('first_btn'),
                        style: AppStyle.Original,
                        tooltip: 'First action',
                        icon: const Icon(Icons.skip_previous),
                        onPressed: () {},
                      ),
                      GenericIconButton(
                        key: const Key('second_btn'),
                        style: AppStyle.Original,
                        tooltip: 'Second action',
                        icon: const Icon(Icons.skip_next),
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);

        await gesture.moveTo(tester.getCenter(find.byKey(const Key('first_btn'))));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(find.text('First action'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await gesture.moveTo(
          tester.getCenter(find.byKey(const Key('second_btn'))),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(find.text('Second action'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await gesture.moveTo(Offset.zero);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );
  });
}
