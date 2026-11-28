// Copyright © 2026 wizeshi

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// Standard width threshold (logical pixels) below which adaptive UI surfaces
/// switch to compact/mobile-friendly modal or stacked layouts.
const double kCompactWidthBreakpoint = 600.0;

/// Whether the app is running on a desktop operating system (Linux, macOS, Windows).
bool get isDesktopPlatform =>
    !kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows);

/// Whether the app is running on Windows.
bool get isWindowsPlatform => !kIsWeb && Platform.isWindows;

/// Whether the app is running on a mobile operating system (Android, iOS).
bool get isMobilePlatform => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Whether the app is running on an Apple operating system (iOS, macOS).
bool get isApplePlatform => !kIsWeb && (Platform.isIOS || Platform.isMacOS);

/// Responsive layout helpers for [BuildContext].
extension WispResponsiveContext on BuildContext {
  /// Returns `true` when the current window/screen width is below
  /// [kCompactWidthBreakpoint].
  bool get isCompactWidth => MediaQuery.sizeOf(this).width < kCompactWidthBreakpoint;
}
