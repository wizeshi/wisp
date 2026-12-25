// Copyright © 2026 wizeshi

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/core/utils/ui_scale.dart';

/// Custom [WidgetsFlutterBinding] that scales the desktop render viewport and
/// incoming pointer/hit-test coordinates proportionally to the active monitor's
/// logical resolution and the user's UI scale percentage.
class WispScaledWidgetsBinding extends WidgetsFlutterBinding {
  static WispScaledWidgetsBinding? _instance;

  /// Returns the initialized [WispScaledWidgetsBinding], or `null` when
  /// running under a different binding (e.g. `TestWidgetsFlutterBinding`).
  static WispScaledWidgetsBinding? get maybeInstance => _instance;

  /// Ensures [WispScaledWidgetsBinding] is initialized as the app binding.
  static WispScaledWidgetsBinding ensureInitialized() {
    if (_instance == null) {
      WispScaledWidgetsBinding();
    }
    return _instance!;
  }

  int _userScalePercent = kDefaultUiScalePercent;
  final Map<int, double> _cachedScaleByViewId = {};

  int get userScalePercent => _userScalePercent;

  /// Updates the user scale percentage (`70`..`130`) and triggers a metrics
  /// refresh so [RenderView] configurations update immediately.
  void setUserScalePercent(int percent) {
    final normalized = normalizeUiScalePercent(percent);
    if (normalized == _userScalePercent) return;
    _userScalePercent = normalized;
    _cachedScaleByViewId.clear();
    if (renderViews.isNotEmpty) {
      handleMetricsChanged();
    }
  }

  @override
  void handleMetricsChanged() {
    _cachedScaleByViewId.clear();
    super.handleMetricsChanged();
  }

  /// Automatic monitor-resolution scale factor for [view].
  double autoScaleForView(ui.FlutterView view) {
    if (!isDesktopPlatform) return 1.0;
    return computeAutoScaleForDisplay(view.display);
  }

  /// Combined monitor auto-scale and user scale percentage for [view].
  double effectiveScaleForView(ui.FlutterView view) {
    return computeEffectiveUiScale(
      autoScale: autoScaleForView(view),
      userScalePercent: _userScalePercent,
      enabled: isDesktopPlatform,
    );
  }

  /// Combined effective UI scale for the view matching [viewId].
  double effectiveScaleForViewId(int viewId) {
    final cached = _cachedScaleByViewId[viewId];
    if (cached != null) return cached;
    final view = platformDispatcher.view(id: viewId);
    if (view == null) return 1.0;
    final computed = effectiveScaleForView(view);
    _cachedScaleByViewId[viewId] = computed;
    return computed;
  }

  @override
  void initInstances() {
    super.initInstances();
    _instance = this;

    final originalOnPointerDataPacket = platformDispatcher.onPointerDataPacket;
    if (originalOnPointerDataPacket != null) {
      platformDispatcher.onPointerDataPacket = (ui.PointerDataPacket packet) {
        originalOnPointerDataPacket(_scalePointerDataPacket(packet));
      };
    }

    final originalOnHitTest = platformDispatcher.onHitTest;
    if (originalOnHitTest != null) {
      platformDispatcher.onHitTest = (ui.HitTestRequest request) {
        return originalOnHitTest(_scaleHitTestRequest(request));
      };
    }
  }

  ui.PointerDataPacket _scalePointerDataPacket(ui.PointerDataPacket packet) {
    if (!isDesktopPlatform || packet.data.isEmpty) {
      return packet;
    }

    var needsScaling = false;
    for (final data in packet.data) {
      final scale = effectiveScaleForViewId(data.viewId);
      if ((scale - 1.0).abs() >= 1e-6) {
        needsScaling = true;
        break;
      }
    }
    if (!needsScaling) {
      return packet;
    }

    final scaledData = <ui.PointerData>[];
    for (final data in packet.data) {
      final scale = effectiveScaleForViewId(data.viewId);
      if ((scale - 1.0).abs() < 1e-6) {
        scaledData.add(data);
        continue;
      }
      scaledData.add(
        ui.PointerData(
          viewId: data.viewId,
          embedderId: data.embedderId,
          timeStamp: data.timeStamp,
          change: data.change,
          kind: data.kind,
          signalKind: data.signalKind,
          device: data.device,
          pointerIdentifier: data.pointerIdentifier,
          physicalX: data.physicalX / scale,
          physicalY: data.physicalY / scale,
          physicalDeltaX: data.physicalDeltaX / scale,
          physicalDeltaY: data.physicalDeltaY / scale,
          buttons: data.buttons,
          obscured: data.obscured,
          synthesized: data.synthesized,
          pressure: data.pressure,
          pressureMin: data.pressureMin,
          pressureMax: data.pressureMax,
          distance: data.distance,
          distanceMax: data.distanceMax,
          size: data.size,
          radiusMajor: data.radiusMajor,
          radiusMinor: data.radiusMinor,
          radiusMin: data.radiusMin,
          radiusMax: data.radiusMax,
          orientation: data.orientation,
          tilt: data.tilt,
          platformData: data.platformData,
          scrollDeltaX: data.scrollDeltaX / scale,
          scrollDeltaY: data.scrollDeltaY / scale,
          panX: data.panX / scale,
          panY: data.panY / scale,
          panDeltaX: data.panDeltaX / scale,
          panDeltaY: data.panDeltaY / scale,
          scale: data.scale,
          rotation: data.rotation,
          onRespond: ({bool allowPlatformDefault = false}) =>
              data.respond(allowPlatformDefault: allowPlatformDefault),
        ),
      );
    }

    return ui.PointerDataPacket(data: scaledData);
  }

  ui.HitTestRequest _scaleHitTestRequest(ui.HitTestRequest request) {
    if (!isDesktopPlatform) return request;
    final scale = effectiveScaleForView(request.view);
    if ((scale - 1.0).abs() < 1e-6) return request;
    return ui.HitTestRequest(
      view: request.view,
      offset: request.offset / scale,
    );
  }

  @override
  ViewConfiguration createViewConfigurationFor(RenderView renderView) {
    final scale = effectiveScaleForView(renderView.flutterView);
    if (!isDesktopPlatform || (scale - 1.0).abs() < 1e-6) {
      return super.createViewConfigurationFor(renderView);
    }

    final view = renderView.flutterView;
    final effectiveDpr = view.devicePixelRatio * scale;
    final physicalConstraints = BoxConstraints.fromViewConstraints(
      view.physicalConstraints,
    );
    return ViewConfiguration(
      logicalConstraints: physicalConstraints / effectiveDpr,
      physicalConstraints: physicalConstraints,
      devicePixelRatio: effectiveDpr,
    );
  }
}
