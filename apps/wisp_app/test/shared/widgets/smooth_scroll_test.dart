// Copyright © 2026 wizeshi

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/rails/card_rail.dart';

void main() {
  group('DesktopSmoothScrollBehavior', () {
    testWidgets('provides ClampingScrollPhysics and desktop drag devices',
        (tester) async {
      const behavior = DesktopSmoothScrollBehavior();
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            final physics = behavior.getScrollPhysics(context);
            expect(physics, isA<ClampingScrollPhysics>());
            expect(behavior.dragDevices, contains(PointerDeviceKind.mouse));
            expect(behavior.dragDevices, contains(PointerDeviceKind.touch));
            expect(behavior.dragDevices, contains(PointerDeviceKind.trackpad));
            return const Placeholder();
          },
        ),
      );
    });
  });

  group('SmoothScrollController and SmoothScrollPosition', () {
    testWidgets('creates SmoothScrollPosition and responds to pointerScroll',
        (tester) async {
      final controller = SmoothScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: ListView.builder(
                controller: controller,
                itemCount: 50,
                itemBuilder: (context, index) => SizedBox(
                  height: 40,
                  child: Text('Item $index'),
                ),
              ),
            ),
          ),
        ),
      );

      expect(controller.position, isA<SmoothScrollPosition>());
      final pos = controller.position as SmoothScrollPosition;
      expect(pos.pixels, 0.0);

      // Simulate a mouse pointer scroll event
      pos.pointerScroll(100.0);
      expect(pos.activity, isA<SmoothScrollActivity>());

      // Pump frames to let exponential smoothing progress
      await tester.pump(const Duration(milliseconds: 50));
      expect(pos.pixels, greaterThan(0.0));

      // Pump until idle
      await tester.pumpAndSettle();
      expect(pos.pixels, 100.0);
    });

    testWidgets('proxies to clientController transparently', (tester) async {
      final clientController = ScrollController();
      addTearDown(clientController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: WispListView.builder(
                controller: clientController,
                itemCount: 50,
                itemBuilder: (context, index) => SizedBox(
                  height: 40,
                  child: Text('Item $index'),
                ),
              ),
            ),
          ),
        ),
      );

      expect(clientController.hasClients, isTrue);
      expect(clientController.position, isA<SmoothScrollPosition>());
      expect(clientController.offset, 0.0);

      final pos = clientController.position as SmoothScrollPosition;
      pos.pointerScroll(80.0);
      await tester.pumpAndSettle();
      expect(clientController.offset, 80.0);
    });
  });

  group('WispSingleChildScrollView', () {
    testWidgets('renders child and supports smooth pointer scrolling',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: WispSingleChildScrollView(
                controller: controller,
                child: Column(
                  children: List.generate(
                    30,
                    (i) => SizedBox(height: 30, child: Text('Row $i')),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Row 0'), findsOneWidget);
      expect(controller.hasClients, isTrue);
      expect(controller.position, isA<SmoothScrollPosition>());

      final pos = controller.position as SmoothScrollPosition;
      pos.pointerScroll(60.0);
      await tester.pumpAndSettle();
      expect(controller.offset, 60.0);
    });
  });

  group('WispListView', () {
    testWidgets('standard WispListView renders children and attaches SmoothScrollPosition',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: WispListView(
                controller: controller,
                children: const [
                  SizedBox(height: 50, child: Text('Child 1')),
                  SizedBox(height: 50, child: Text('Child 2')),
                  SizedBox(height: 50, child: Text('Child 3')),
                  SizedBox(height: 50, child: Text('Child 4')),
                  SizedBox(height: 50, child: Text('Child 5')),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Child 1'), findsOneWidget);
      expect(controller.position, isA<SmoothScrollPosition>());
    });

    testWidgets('WispListView.builder renders items with SmoothScrollPosition',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: WispListView.builder(
                controller: controller,
                itemCount: 20,
                itemBuilder: (context, index) => SizedBox(
                  height: 40,
                  child: Text('Built $index'),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Built 0'), findsOneWidget);
      expect(controller.position, isA<SmoothScrollPosition>());
    });

    testWidgets('WispListView.separated renders items and separators',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: WispListView.separated(
                controller: controller,
                itemCount: 5,
                separatorBuilder: (context, index) => const Divider(),
                itemBuilder: (context, index) => SizedBox(
                  height: 40,
                  child: Text('Sep $index'),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Sep 0'), findsOneWidget);
      expect(find.byType(Divider), findsWidgets);
      expect(controller.position, isA<SmoothScrollPosition>());
    });
  });

  group('WispCustomScrollView', () {
    testWidgets('renders slivers with SmoothScrollPosition', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: WispCustomScrollView(
                controller: controller,
                slivers: [
                  SliverToBoxAdapter(
                    child: Container(height: 100, color: Colors.red),
                  ),
                  SliverToBoxAdapter(
                    child: Container(height: 200, color: Colors.blue),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(controller.hasClients, isTrue);
      expect(controller.position, isA<SmoothScrollPosition>());

      final pos = controller.position as SmoothScrollPosition;
      pos.pointerScroll(50.0);
      await tester.pumpAndSettle();
      expect(controller.offset, 50.0);
    });
  });

  group('GlobalKey and primary ScrollController safety', () {
    testWidgets('WispListView supports GlobalKey without duplicate-key assertion', (
      tester,
    ) async {
      final listKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 200,
              child: WispListView(
                key: listKey,
                children: const [
                  SizedBox(height: 50, child: Text('Row A')),
                  SizedBox(height: 50, child: Text('Row B')),
                ],
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byKey(listKey), findsOneWidget);
      expect(find.text('Row A'), findsOneWidget);
    });

    testWidgets('WispSingleChildScrollView supports GlobalKey and primary=true', (
      tester,
    ) async {
      final scrollKey = GlobalKey();
      final primaryController = ScrollController();
      addTearDown(primaryController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: PrimaryScrollController(
            controller: primaryController,
            child: Scaffold(
              body: SizedBox(
                height: 200,
                child: WispSingleChildScrollView(
                  key: scrollKey,
                  primary: true,
                  child: const SizedBox(height: 400, child: Text('Content')),
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byKey(scrollKey), findsOneWidget);
      expect(find.text('Content'), findsOneWidget);
    });
  });

  group('DraggableScrollableSheet integration', () {
    testWidgets(
      'WispSingleChildScrollView preserves custom DraggableScrollableSheet controller and allows downward drag',
      (tester) async {
        late ScrollController sheetScrollController;
        final extents = <double>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NotificationListener<DraggableScrollableNotification>(
                onNotification: (notification) {
                  extents.add(notification.extent);
                  return false;
                },
                child: DraggableScrollableSheet(
                  initialChildSize: 1.0,
                  minChildSize: 0.45,
                  maxChildSize: 1.0,
                  snap: true,
                  snapSizes: const [0.45, 1.0],
                  builder: (context, scrollController) {
                    sheetScrollController = scrollController;
                    return WispSingleChildScrollView(
                      controller: scrollController,
                      physics: const ClampingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      child: const SizedBox(
                        height: 800,
                        child: Center(child: Text('Sheet Body')),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(sheetScrollController.hasClients, isTrue);
        expect(sheetScrollController.position, isNot(isA<SmoothScrollPosition>()));
        expect(() => sheetScrollController.offset, returnsNormally);
        expect(() => sheetScrollController.toString(), returnsNormally);

        await tester.drag(find.text('Sheet Body'), const Offset(0, 300));
        await tester.pumpAndSettle();

        expect(extents, isNotEmpty);
        expect(extents.any((e) => e < 1.0), isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WispSingleChildScrollView works with DraggableScrollableSheet for short content',
      (tester) async {
        late ScrollController sheetScrollController;
        final extents = <double>[];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NotificationListener<DraggableScrollableNotification>(
                onNotification: (notification) {
                  extents.add(notification.extent);
                  return false;
                },
                child: DraggableScrollableSheet(
                  initialChildSize: 1.0,
                  minChildSize: 0.45,
                  maxChildSize: 1.0,
                  snap: true,
                  snapSizes: const [0.45, 1.0],
                  builder: (context, scrollController) {
                    sheetScrollController = scrollController;
                    return WispSingleChildScrollView(
                      controller: scrollController,
                      child: const SizedBox(
                        height: 150,
                        child: Center(child: Text('Short Sheet Body')),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(sheetScrollController.hasClients, isTrue);
        expect(sheetScrollController.position, isNot(isA<SmoothScrollPosition>()));
        expect(() => sheetScrollController.offset, returnsNormally);
        expect(() => sheetScrollController.toString(), returnsNormally);

        await tester.drag(find.text('Short Sheet Body'), const Offset(0, 300));
        await tester.pumpAndSettle();

        expect(extents, isNotEmpty);
        expect(extents.any((e) => e < 1.0), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Regression tests', () {
    testWidgets(
      'SmoothScrollActivity clamps large frame gaps instead of dropping ticks',
      (tester) async {
        final controller = SmoothScrollController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                height: 200,
                child: ListView.builder(
                  controller: controller,
                  itemCount: 50,
                  itemBuilder: (context, index) => SizedBox(
                    height: 40,
                    child: Text('Item $index'),
                  ),
                ),
              ),
            ),
          ),
        );

        final pos = controller.position as SmoothScrollPosition;
        pos.pointerScroll(200.0);

        // Initial tick starts the clock
        await tester.pump(const Duration(milliseconds: 16));
        final afterFirstTick = pos.pixels;
        expect(afterFirstTick, greaterThan(0.0));

        // Simulate a slow >100ms frame gap (e.g., heavy rebuild / image decode)
        await tester.pump(const Duration(milliseconds: 200));
        expect(pos.pixels, greaterThan(afterFirstTick));

        await tester.pumpAndSettle();
        expect(pos.pixels, 200.0);
      },
    );

    testWidgets(
      'CardRail starts at horizontal offset 0 inside a PageStorageKey vertical WispListView',
      (tester) async {
        final verticalController = ScrollController();
        addTearDown(verticalController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: WispListView(
                  key: const PageStorageKey('home_test'),
                  controller: verticalController,
                  cacheExtent: 0,
                  children: [
                    const SizedBox(height: 500, child: Text('Top Spacer 1')),
                    const SizedBox(height: 500, child: Text('Top Spacer 2')),
                    CardRail<int>(
                      key: const ValueKey('test_rail'),
                      title: 'Test Rail',
                      items: List.generate(12, (i) => i),
                      itemWidth: 160,
                      itemHeight: 160,
                      itemBuilder: (context, item) => SizedBox(
                        width: 160,
                        height: 160,
                        child: Text('Card $item'),
                      ),
                    ),
                    const SizedBox(height: 500, child: Text('Bottom Spacer')),
                  ],
                ),
              ),
            ),
          ),
        );

        // CardRail should not be built yet with cacheExtent: 0
        expect(find.byKey(const ValueKey('test_rail')), findsNothing);

        // Scroll down to 800px so PageStorage records 800.0 under 'home_test'
        verticalController.jumpTo(800.0);
        await tester.pumpAndSettle();

        // Now scroll further so CardRail mounts into view
        verticalController.jumpTo(950.0);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('test_rail')), findsOneWidget);

        final railListFinder = find.descendant(
          of: find.byKey(const ValueKey('test_rail')),
          matching: find.byType(Scrollable),
        );
        expect(railListFinder, findsOneWidget);

        final railScrollableState = tester.state<ScrollableState>(
          railListFinder,
        );
        expect(railScrollableState.position.pixels, 0.0);
      },
    );
  });
}
