// Copyright © 2026 wizeshi
// ignore_for_file: deprecated_member_use

import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:wisp/core/utils/platform_utils.dart';

/// Global scroll behavior for wisp desktop & mobile.
///
/// Enables smooth [ClampingScrollPhysics] and adds mouse-drag scrolling
/// so users can click-drag to scroll just like touch or trackpad.
class DesktopSmoothScrollBehavior extends MaterialScrollBehavior {
  const DesktopSmoothScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return isApplePlatform
        ? const BouncingScrollPhysics()
        : const ClampingScrollPhysics();
  }

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}

/// A [ScrollActivity] that drives high-performance, buttery-smooth scrolling
/// across physical mouse wheel events using frame-rate-independent exponential decay.
///
/// Unlike [DrivenScrollActivity], which cancels and restarts an easing curve
/// on every discrete wheel notch (causing stutter, zero-velocity hitching,
/// and target loss), this activity maintains a single running [Ticker].
/// Consecutive wheel notches continuously accumulate into [_targetPixels],
/// allowing natural acceleration and liquid deceleration without interruptions.
class SmoothScrollActivity extends ScrollActivity {
  SmoothScrollActivity(
    super.delegate, {
    required TickerProvider vsync,
    required double initialTarget,
    this.smoothingRate = 22.0,
  }) : _targetPixels = initialTarget {
    _ticker = vsync.createTicker(_onTick);
    _ticker.start();
  }

  final double smoothingRate;
  late final Ticker _ticker;
  double _targetPixels;
  Duration _lastElapsed = Duration.zero;

  void addDelta(double delta, double min, double max) {
    final double current = (delegate as ScrollPosition).pixels;
    // If user reverses scroll direction, snap target immediately to current offset
    // so direction changes feel instant and responsive rather than fighting inertia.
    if ((delta > 0 && _targetPixels < current) ||
        (delta < 0 && _targetPixels > current)) {
      _targetPixels = current;
    }
    _targetPixels = (_targetPixels + delta).clamp(min, max);
  }

  void _onTick(Duration elapsed) {
    final double dt = _lastElapsed == Duration.zero
        ? 1.0 / 60.0
        : (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;

    if (dt <= 0) return;
    // Clamp large delta-time spikes (e.g. heavy frame, window blur) instead of
    // dropping the tick, so scrolling never stalls after a slow frame.
    final double clampedDt = math.min(dt, 0.05);

    final pos = delegate as ScrollPosition;
    final double current = pos.pixels;

    // Keep target clamped in case extents updated dynamically during content layout
    _targetPixels =
        _targetPixels.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    final double diff = _targetPixels - current;

    if (diff.abs() < 0.5) {
      applyMoveTo(_targetPixels);
      delegate.goIdle();
      return;
    }

    // Frame-rate independent exponential smoothing
    final double factor = 1.0 - math.exp(-smoothingRate * clampedDt);
    final double nextPixels = current + diff * factor;
    if (!applyMoveTo(nextPixels)) {
      delegate.goIdle();
    }
  }

  bool applyMoveTo(double value) {
    return delegate.setPixels(value).abs() < 0.001;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  bool get isScrolling => true;

  @override
  bool get shouldIgnorePointer => false;

  @override
  double get velocity => 0.0;
}

/// A [ScrollPosition] that intercepts [pointerScroll] to provide continuous,
/// interpolated mouse wheel scrolling while strictly respecting desktop conventions:
/// - Holding `Shift` on vertical scroll views drops vertical wheel deltas so
///   horizontal child scrollables (e.g. `CardRail`) can scroll horizontally.
/// - Rapid wheel notches accumulate into a unified physics ticker instead of
///   stepped single-frame jumps.
class SmoothScrollPosition extends ScrollPositionWithSingleContext {
  SmoothScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    super.initialPixels = 0.0,
    super.keepScrollOffset = true,
    super.debugLabel,
    this.smoothingRate = 22.0,
    this.scrollSpeed = 1.0,
  });

  double smoothingRate;
  double scrollSpeed;

  @override
  void pointerScroll(double delta) {
    if (delta == 0.0) {
      goBallistic(0.0);
      return;
    }

    // Check if Shift is held: desktop standard uses Shift + Wheel for horizontal scrolling.
    final bool isShift = HardwareKeyboard.instance.isShiftPressed;
    final bool isVertical = axisDirection == AxisDirection.down ||
        axisDirection == AxisDirection.up;
    if (isShift && isVertical) {
      // Suppress vertical movement when Shift is pressed.
      return;
    }

    if (!hasContentDimensions) return;
    final double min = minScrollExtent;
    final double max = maxScrollExtent;
    if (max <= min) return;

    updateUserScrollDirection(
      -delta > 0.0 ? ScrollDirection.forward : ScrollDirection.reverse,
    );

    if (activity is SmoothScrollActivity) {
      (activity as SmoothScrollActivity).addDelta(
        delta * scrollSpeed,
        min,
        max,
      );
    } else {
      final double target = (pixels + delta * scrollSpeed).clamp(min, max);
      if (target == pixels) return;
      beginActivity(
        SmoothScrollActivity(
          this,
          vsync: context.vsync,
          initialTarget: target,
          smoothingRate: smoothingRate,
        ),
      );
    }
  }
}

/// A [ScrollController] that creates [SmoothScrollPosition] instances and
/// transparently proxies position events to an optional client [ScrollController].
class SmoothScrollController extends ScrollController {
  ScrollController? clientController;
  double smoothingRate;
  double scrollSpeed;

  SmoothScrollController({
    this.clientController,
    this.smoothingRate = 22.0,
    this.scrollSpeed = 1.0,
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
  });

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return SmoothScrollPosition(
      physics: physics,
      context: context,
      oldPosition: oldPosition,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      debugLabel: debugLabel,
      smoothingRate: smoothingRate,
      scrollSpeed: scrollSpeed,
    );
  }

  @override
  void attach(ScrollPosition position) {
    if (clientController != null &&
        !clientController!.positions.contains(position)) {
      clientController!.attach(position);
    }
    super.attach(position);
  }

  @override
  void detach(ScrollPosition position) {
    if (clientController != null &&
        clientController!.positions.contains(position)) {
      clientController!.detach(position);
    }
    super.detach(position);
  }
}

/// Signature for the builder callback used by [WispSmoothScroll].
typedef WispSmoothScrollBuilder = Widget Function(
  BuildContext context,
  ScrollController controller,
  ScrollPhysics physics,
);

/// A lightweight, zero-dependency smooth scroll wrapper for Flutter desktop & web.
///
/// Solves the stepped/ratchet feel of physical mouse wheels by intercepting
/// [ScrollPosition.pointerScroll] and replacing instant single-frame jumps
/// with a continuous exponential smoothing [Ticker].
class WispSmoothScroll extends StatefulWidget {
  final ScrollController? controller;
  final WispSmoothScrollBuilder builder;
  final Axis scrollDirection;
  final double scrollSpeed;
  final double smoothingRate;

  const WispSmoothScroll({
    super.key,
    this.controller,
    required this.builder,
    this.scrollDirection = Axis.vertical,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  });

  @override
  State<WispSmoothScroll> createState() => _WispSmoothScrollState();
}

class _WispSmoothScrollState extends State<WispSmoothScroll> {
  late SmoothScrollController _smoothController;

  bool _isCustomController(ScrollController? controller) =>
      controller != null && controller.runtimeType != ScrollController;

  @override
  void initState() {
    super.initState();
    _smoothController = SmoothScrollController(
      clientController:
          _isCustomController(widget.controller) ? null : widget.controller,
      scrollSpeed: widget.scrollSpeed,
      smoothingRate: widget.smoothingRate,
      initialScrollOffset: widget.controller?.initialScrollOffset ?? 0.0,
      keepScrollOffset: widget.controller?.keepScrollOffset ?? true,
    );
  }

  @override
  void didUpdateWidget(WispSmoothScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    _smoothController.scrollSpeed = widget.scrollSpeed;
    _smoothController.smoothingRate = widget.smoothingRate;

    // Update active positions if they exist
    for (final pos in _smoothController.positions) {
      if (pos is SmoothScrollPosition) {
        pos.scrollSpeed = widget.scrollSpeed;
        pos.smoothingRate = widget.smoothingRate;
      }
    }

    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller != null &&
          !_isCustomController(oldWidget.controller)) {
        for (final pos in _smoothController.positions) {
          if (oldWidget.controller!.positions.contains(pos)) {
            oldWidget.controller!.detach(pos);
          }
        }
      }
      _smoothController.clientController =
          _isCustomController(widget.controller) ? null : widget.controller;
      if (widget.controller != null &&
          !_isCustomController(widget.controller)) {
        for (final pos in _smoothController.positions) {
          if (!widget.controller!.positions.contains(pos)) {
            widget.controller!.attach(pos);
          }
        }
      }
    }
  }

  @override
  void dispose() {
    _smoothController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final physics = isApplePlatform
        ? const BouncingScrollPhysics()
        : const ClampingScrollPhysics();
    final effectiveController = _isCustomController(widget.controller)
        ? widget.controller!
        : _smoothController;
    return widget.builder(context, effectiveController, physics);
  }
}

/// Drop-in replacement for [SingleChildScrollView] with silky smooth desktop scrolling.
class WispSingleChildScrollView extends StatelessWidget {
  final ScrollController? controller;
  final Widget? child;
  final Axis scrollDirection;
  final bool reverse;
  final EdgeInsetsGeometry? padding;
  final bool? primary;
  final ScrollPhysics? physics;
  final DragStartBehavior dragStartBehavior;
  final Clip clipBehavior;
  final HitTestBehavior hitTestBehavior;
  final String? restorationId;
  final ScrollViewKeyboardDismissBehavior keyboardDismissBehavior;
  final double scrollSpeed;
  final double smoothingRate;

  const WispSingleChildScrollView({
    super.key,
    this.controller,
    this.child,
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.padding,
    this.primary,
    this.physics,
    this.dragStartBehavior = DragStartBehavior.start,
    this.clipBehavior = Clip.hardEdge,
    this.hitTestBehavior = HitTestBehavior.opaque,
    this.restorationId,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  });

  @override
  Widget build(BuildContext context) {
    return WispSmoothScroll(
      controller: controller,
      scrollDirection: scrollDirection,
      scrollSpeed: scrollSpeed,
      smoothingRate: smoothingRate,
      builder: (context, ctrl, phys) => SingleChildScrollView(
        controller: ctrl,
        scrollDirection: scrollDirection,
        reverse: reverse,
        padding: padding,
        primary: false,
        physics: physics ?? phys,
        dragStartBehavior: dragStartBehavior,
        clipBehavior: clipBehavior,
        hitTestBehavior: hitTestBehavior,
        restorationId: restorationId,
        keyboardDismissBehavior: keyboardDismissBehavior,
        child: child,
      ),
    );
  }
}

typedef _WispListViewChildBuilder = Widget Function(
  BuildContext context,
  ScrollController controller,
  ScrollPhysics physics,
);

/// Drop-in replacement for [ListView] with silky smooth desktop scrolling.
class WispListView extends StatelessWidget {
  final ScrollController? controller;
  final Axis scrollDirection;
  final double scrollSpeed;
  final double smoothingRate;
  final _WispListViewChildBuilder _builder;

  WispListView({
    super.key,
    this.controller,
    List<Widget> children = const <Widget>[],
    EdgeInsetsGeometry? padding,
    bool shrinkWrap = false,
    ScrollPhysics? physics,
    this.scrollDirection = Axis.vertical,
    bool reverse = false,
    bool? primary,
    double? itemExtent,
    Widget? prototypeItem,
    bool addAutomaticKeepAlives = true,
    bool addRepaintBoundaries = true,
    bool addSemanticIndexes = true,
    double? cacheExtent,
    int? semanticChildCount,
    DragStartBehavior dragStartBehavior = DragStartBehavior.start,
    ScrollViewKeyboardDismissBehavior keyboardDismissBehavior =
        ScrollViewKeyboardDismissBehavior.manual,
    String? restorationId,
    Clip clipBehavior = Clip.hardEdge,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  }) : _builder = ((context, ctrl, phys) => ListView(
              controller: ctrl,
              scrollDirection: scrollDirection,
              reverse: reverse,
              primary: false,
              physics: physics ?? phys,
              shrinkWrap: shrinkWrap,
              padding: padding,
              itemExtent: itemExtent,
              prototypeItem: prototypeItem,
              addAutomaticKeepAlives: addAutomaticKeepAlives,
              addRepaintBoundaries: addRepaintBoundaries,
              addSemanticIndexes: addSemanticIndexes,
              cacheExtent: cacheExtent,
              semanticChildCount: semanticChildCount,
              dragStartBehavior: dragStartBehavior,
              keyboardDismissBehavior: keyboardDismissBehavior,
              restorationId: restorationId,
              clipBehavior: clipBehavior,
              children: children,
            ));

  WispListView.builder({
    super.key,
    this.controller,
    required NullableIndexedWidgetBuilder itemBuilder,
    int? itemCount,
    EdgeInsetsGeometry? padding,
    bool shrinkWrap = false,
    ScrollPhysics? physics,
    this.scrollDirection = Axis.vertical,
    bool reverse = false,
    bool? primary,
    double? itemExtent,
    Widget? prototypeItem,
    int? Function(Key)? findChildIndexCallback,
    bool addAutomaticKeepAlives = true,
    bool addRepaintBoundaries = true,
    bool addSemanticIndexes = true,
    double? cacheExtent,
    ScrollCacheExtent? scrollCacheExtent,
    int? semanticChildCount,
    DragStartBehavior dragStartBehavior = DragStartBehavior.start,
    ScrollViewKeyboardDismissBehavior keyboardDismissBehavior =
        ScrollViewKeyboardDismissBehavior.manual,
    String? restorationId,
    Clip clipBehavior = Clip.hardEdge,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  }) : _builder = ((context, ctrl, phys) => ListView.builder(
              controller: ctrl,
              scrollDirection: scrollDirection,
              reverse: reverse,
              primary: false,
              physics: physics ?? phys,
              shrinkWrap: shrinkWrap,
              padding: padding,
              itemExtent: itemExtent,
              prototypeItem: prototypeItem,
              itemBuilder: itemBuilder,
              findChildIndexCallback: findChildIndexCallback,
              itemCount: itemCount,
              addAutomaticKeepAlives: addAutomaticKeepAlives,
              addRepaintBoundaries: addRepaintBoundaries,
              addSemanticIndexes: addSemanticIndexes,
              cacheExtent: cacheExtent,
              scrollCacheExtent: scrollCacheExtent,
              semanticChildCount: semanticChildCount,
              dragStartBehavior: dragStartBehavior,
              keyboardDismissBehavior: keyboardDismissBehavior,
              restorationId: restorationId,
              clipBehavior: clipBehavior,
            ));

  WispListView.separated({
    super.key,
    this.controller,
    required NullableIndexedWidgetBuilder itemBuilder,
    required IndexedWidgetBuilder separatorBuilder,
    required int itemCount,
    EdgeInsetsGeometry? padding,
    bool shrinkWrap = false,
    ScrollPhysics? physics,
    this.scrollDirection = Axis.vertical,
    bool reverse = false,
    bool? primary,
    int? Function(Key)? findChildIndexCallback,
    bool addAutomaticKeepAlives = true,
    bool addRepaintBoundaries = true,
    bool addSemanticIndexes = true,
    double? cacheExtent,
    DragStartBehavior dragStartBehavior = DragStartBehavior.start,
    ScrollViewKeyboardDismissBehavior keyboardDismissBehavior =
        ScrollViewKeyboardDismissBehavior.manual,
    String? restorationId,
    Clip clipBehavior = Clip.hardEdge,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  }) : _builder = ((context, ctrl, phys) => ListView.separated(
              controller: ctrl,
              scrollDirection: scrollDirection,
              reverse: reverse,
              primary: false,
              physics: physics ?? phys,
              shrinkWrap: shrinkWrap,
              padding: padding,
              itemBuilder: itemBuilder,
              separatorBuilder: separatorBuilder,
              itemCount: itemCount,
              findChildIndexCallback: findChildIndexCallback,
              addAutomaticKeepAlives: addAutomaticKeepAlives,
              addRepaintBoundaries: addRepaintBoundaries,
              addSemanticIndexes: addSemanticIndexes,
              cacheExtent: cacheExtent,
              dragStartBehavior: dragStartBehavior,
              keyboardDismissBehavior: keyboardDismissBehavior,
              restorationId: restorationId,
              clipBehavior: clipBehavior,
            ));

  WispListView.custom({
    super.key,
    this.controller,
    required SliverChildDelegate childrenDelegate,
    EdgeInsetsGeometry? padding,
    bool shrinkWrap = false,
    ScrollPhysics? physics,
    this.scrollDirection = Axis.vertical,
    bool reverse = false,
    bool? primary,
    double? itemExtent,
    Widget? prototypeItem,
    double? cacheExtent,
    int? semanticChildCount,
    DragStartBehavior dragStartBehavior = DragStartBehavior.start,
    ScrollViewKeyboardDismissBehavior keyboardDismissBehavior =
        ScrollViewKeyboardDismissBehavior.manual,
    String? restorationId,
    Clip clipBehavior = Clip.hardEdge,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  }) : _builder = ((context, ctrl, phys) => ListView.custom(
              controller: ctrl,
              scrollDirection: scrollDirection,
              reverse: reverse,
              primary: false,
              physics: physics ?? phys,
              shrinkWrap: shrinkWrap,
              padding: padding,
              itemExtent: itemExtent,
              prototypeItem: prototypeItem,
              childrenDelegate: childrenDelegate,
              cacheExtent: cacheExtent,
              semanticChildCount: semanticChildCount,
              dragStartBehavior: dragStartBehavior,
              keyboardDismissBehavior: keyboardDismissBehavior,
              restorationId: restorationId,
              clipBehavior: clipBehavior,
            ));

  @override
  Widget build(BuildContext context) {
    return WispSmoothScroll(
      controller: controller,
      scrollDirection: scrollDirection,
      scrollSpeed: scrollSpeed,
      smoothingRate: smoothingRate,
      builder: (context, ctrl, phys) => _builder(context, ctrl, phys),
    );
  }
}

/// Drop-in replacement for [CustomScrollView] with silky smooth desktop scrolling.
class WispCustomScrollView extends StatelessWidget {
  final ScrollController? controller;
  final List<Widget> slivers;
  final Axis scrollDirection;
  final bool reverse;
  final bool shrinkWrap;
  final ScrollPhysics? physics;
  final Clip clipBehavior;
  final double anchor;
  final double? cacheExtent;
  final int? semanticChildCount;
  final DragStartBehavior dragStartBehavior;
  final ScrollViewKeyboardDismissBehavior keyboardDismissBehavior;
  final String? restorationId;
  final double scrollSpeed;
  final double smoothingRate;

  const WispCustomScrollView({
    super.key,
    this.controller,
    this.slivers = const <Widget>[],
    this.scrollDirection = Axis.vertical,
    this.reverse = false,
    this.shrinkWrap = false,
    this.physics,
    this.clipBehavior = Clip.hardEdge,
    this.anchor = 0.0,
    this.cacheExtent,
    this.semanticChildCount,
    this.dragStartBehavior = DragStartBehavior.start,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
    this.restorationId,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  });

  @override
  Widget build(BuildContext context) {
    return WispSmoothScroll(
      controller: controller,
      scrollDirection: scrollDirection,
      scrollSpeed: scrollSpeed,
      smoothingRate: smoothingRate,
      builder: (context, ctrl, phys) => CustomScrollView(
        controller: ctrl,
        scrollDirection: scrollDirection,
        reverse: reverse,
        shrinkWrap: shrinkWrap,
        physics: physics ?? phys,
        clipBehavior: clipBehavior,
        anchor: anchor,
        cacheExtent: cacheExtent,
        semanticChildCount: semanticChildCount,
        dragStartBehavior: dragStartBehavior,
        keyboardDismissBehavior: keyboardDismissBehavior,
        restorationId: restorationId,
        slivers: slivers,
      ),
    );
  }
}

typedef _WispGridViewChildBuilder = Widget Function(
  BuildContext context,
  ScrollController controller,
  ScrollPhysics physics,
);

/// Drop-in replacement for [GridView] with silky smooth desktop scrolling.
class WispGridView extends StatelessWidget {
  final ScrollController? controller;
  final Axis scrollDirection;
  final double scrollSpeed;
  final double smoothingRate;
  final _WispGridViewChildBuilder _builder;

  WispGridView({
    super.key,
    this.controller,
    required SliverGridDelegate gridDelegate,
    List<Widget> children = const <Widget>[],
    EdgeInsetsGeometry? padding,
    bool shrinkWrap = false,
    ScrollPhysics? physics,
    this.scrollDirection = Axis.vertical,
    bool reverse = false,
    bool? primary,
    bool addAutomaticKeepAlives = true,
    bool addRepaintBoundaries = true,
    bool addSemanticIndexes = true,
    double? cacheExtent,
    int? semanticChildCount,
    DragStartBehavior dragStartBehavior = DragStartBehavior.start,
    ScrollViewKeyboardDismissBehavior keyboardDismissBehavior =
        ScrollViewKeyboardDismissBehavior.manual,
    String? restorationId,
    Clip clipBehavior = Clip.hardEdge,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  }) : _builder = ((context, ctrl, phys) => GridView(
              controller: ctrl,
              gridDelegate: gridDelegate,
              scrollDirection: scrollDirection,
              reverse: reverse,
              primary: false,
              physics: physics ?? phys,
              shrinkWrap: shrinkWrap,
              padding: padding,
              addAutomaticKeepAlives: addAutomaticKeepAlives,
              addRepaintBoundaries: addRepaintBoundaries,
              addSemanticIndexes: addSemanticIndexes,
              cacheExtent: cacheExtent,
              semanticChildCount: semanticChildCount,
              dragStartBehavior: dragStartBehavior,
              keyboardDismissBehavior: keyboardDismissBehavior,
              restorationId: restorationId,
              clipBehavior: clipBehavior,
              children: children,
            ));

  WispGridView.builder({
    super.key,
    this.controller,
    required SliverGridDelegate gridDelegate,
    required NullableIndexedWidgetBuilder itemBuilder,
    int? itemCount,
    EdgeInsetsGeometry? padding,
    bool shrinkWrap = false,
    ScrollPhysics? physics,
    this.scrollDirection = Axis.vertical,
    bool reverse = false,
    bool? primary,
    int? Function(Key)? findChildIndexCallback,
    bool addAutomaticKeepAlives = true,
    bool addRepaintBoundaries = true,
    bool addSemanticIndexes = true,
    double? cacheExtent,
    int? semanticChildCount,
    DragStartBehavior dragStartBehavior = DragStartBehavior.start,
    ScrollViewKeyboardDismissBehavior keyboardDismissBehavior =
        ScrollViewKeyboardDismissBehavior.manual,
    String? restorationId,
    Clip clipBehavior = Clip.hardEdge,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  }) : _builder = ((context, ctrl, phys) => GridView.builder(
              controller: ctrl,
              gridDelegate: gridDelegate,
              itemBuilder: itemBuilder,
              itemCount: itemCount,
              scrollDirection: scrollDirection,
              reverse: reverse,
              primary: false,
              physics: physics ?? phys,
              shrinkWrap: shrinkWrap,
              padding: padding,
              findChildIndexCallback: findChildIndexCallback,
              addAutomaticKeepAlives: addAutomaticKeepAlives,
              addRepaintBoundaries: addRepaintBoundaries,
              addSemanticIndexes: addSemanticIndexes,
              cacheExtent: cacheExtent,
              semanticChildCount: semanticChildCount,
              dragStartBehavior: dragStartBehavior,
              keyboardDismissBehavior: keyboardDismissBehavior,
              restorationId: restorationId,
              clipBehavior: clipBehavior,
            ));

  WispGridView.count({
    super.key,
    this.controller,
    required int crossAxisCount,
    List<Widget> children = const <Widget>[],
    double mainAxisSpacing = 0.0,
    double crossAxisSpacing = 0.0,
    double childAspectRatio = 1.0,
    EdgeInsetsGeometry? padding,
    bool shrinkWrap = false,
    ScrollPhysics? physics,
    this.scrollDirection = Axis.vertical,
    bool reverse = false,
    bool? primary,
    bool addAutomaticKeepAlives = true,
    bool addRepaintBoundaries = true,
    bool addSemanticIndexes = true,
    double? cacheExtent,
    int? semanticChildCount,
    DragStartBehavior dragStartBehavior = DragStartBehavior.start,
    ScrollViewKeyboardDismissBehavior keyboardDismissBehavior =
        ScrollViewKeyboardDismissBehavior.manual,
    String? restorationId,
    Clip clipBehavior = Clip.hardEdge,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  }) : _builder = ((context, ctrl, phys) => GridView.count(
              controller: ctrl,
              crossAxisCount: crossAxisCount,
              mainAxisSpacing: mainAxisSpacing,
              crossAxisSpacing: crossAxisSpacing,
              childAspectRatio: childAspectRatio,
              scrollDirection: scrollDirection,
              reverse: reverse,
              primary: false,
              physics: physics ?? phys,
              shrinkWrap: shrinkWrap,
              padding: padding,
              addAutomaticKeepAlives: addAutomaticKeepAlives,
              addRepaintBoundaries: addRepaintBoundaries,
              addSemanticIndexes: addSemanticIndexes,
              cacheExtent: cacheExtent,
              semanticChildCount: semanticChildCount,
              dragStartBehavior: dragStartBehavior,
              keyboardDismissBehavior: keyboardDismissBehavior,
              restorationId: restorationId,
              clipBehavior: clipBehavior,
              children: children,
            ));

  @override
  Widget build(BuildContext context) {
    return WispSmoothScroll(
      controller: controller,
      scrollDirection: scrollDirection,
      scrollSpeed: scrollSpeed,
      smoothingRate: smoothingRate,
      builder: (context, ctrl, phys) => _builder(context, ctrl, phys),
    );
  }
}

/// Drop-in replacement for [ReorderableListView] with silky smooth desktop scrolling.
class WispReorderableListView extends StatelessWidget {
  final ScrollController? scrollController;
  final Axis scrollDirection;
  final double scrollSpeed;
  final double smoothingRate;
  final Widget Function(BuildContext, ScrollController, ScrollPhysics) _builder;

  WispReorderableListView.builder({
    super.key,
    this.scrollController,
    required IndexedWidgetBuilder itemBuilder,
    required int itemCount,
    required ReorderCallback onReorder,
    void Function(int)? onReorderStart,
    void Function(int)? onReorderEnd,
    double? itemExtent,
    Widget? prototypeItem,
    ReorderItemProxyDecorator? proxyDecorator,
    bool buildDefaultDragHandles = true,
    EdgeInsets? padding,
    Widget? header,
    Widget? footer,
    bool? primary,
    ScrollPhysics? physics,
    this.scrollDirection = Axis.vertical,
    bool reverse = false,
    DragStartBehavior dragStartBehavior = DragStartBehavior.start,
    Clip clipBehavior = Clip.hardEdge,
    this.scrollSpeed = 1.0,
    this.smoothingRate = 22.0,
  }) : _builder = ((context, ctrl, phys) => ReorderableListView.builder(
              scrollController: ctrl,
              itemBuilder: itemBuilder,
              itemCount: itemCount,
              onReorder: onReorder,
              onReorderStart: onReorderStart,
              onReorderEnd: onReorderEnd,
              itemExtent: itemExtent,
              prototypeItem: prototypeItem,
              proxyDecorator: proxyDecorator,
              buildDefaultDragHandles: buildDefaultDragHandles,
              padding: padding,
              header: header,
              footer: footer,
              primary: false,
              physics: physics ?? phys,
              scrollDirection: scrollDirection,
              reverse: reverse,
              dragStartBehavior: dragStartBehavior,
              clipBehavior: clipBehavior,
            ));

  @override
  Widget build(BuildContext context) {
    return WispSmoothScroll(
      controller: scrollController,
      scrollDirection: scrollDirection,
      scrollSpeed: scrollSpeed,
      smoothingRate: smoothingRate,
      builder: (context, ctrl, phys) => _builder(context, ctrl, phys),
    );
  }
}
