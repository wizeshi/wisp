// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';

/// Base mobile overlay height (60px player bar + 8px gap + style-specific nav bar),
/// excluding system bottom safe-area inset and caller [extra] spacing.
double mobileBottomBarBaseHeight(AppStyle style) {
  final navHeight = switch (style) {
    AppStyle.AppleMusic => 74.0,
    AppStyle.Original => 80.0,
    AppStyle.Spotify => 56.0,
  };
  return 60.0 + 8.0 + navHeight;
}

/// Calculates the bottom padding required on mobile so that scrollable content
/// can scroll underneath the floating player bar and bottom navigation bar,
/// but still be fully accessible when scrolled to the end.
double mobileBottomBarPadding(BuildContext context, {double extra = 20.0}) {
  final isMobile = isMobilePlatform;
  if (!isMobile) return extra;

  final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
  if (keyboardHeight > 0) return extra;

  final systemBottom = MediaQuery.paddingOf(context).bottom;
  return mobileBottomBarBaseHeight(context.appStyle) + systemBottom + extra;
}

/// A sliver that provides bottom padding on mobile to clear the floating
/// player bar and bottom navigation bar overlays.
class MobileBottomPaddingSliver extends StatelessWidget {
  final double extra;

  const MobileBottomPaddingSliver({super.key, this.extra = 20.0});

  @override
  Widget build(BuildContext context) {
    final padding = mobileBottomBarPadding(context, extra: extra);
    return SliverToBoxAdapter(
      child: SizedBox(height: padding),
    );
  }
}
