// Copyright © 2026 wizeshi

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Responsive layout metrics for desktop playlist/album detail views, driven
/// strictly by `LayoutBuilder`'s actual content pane width (never full window
/// width via `MediaQuery.sizeOf(context).width`).
@immutable
class DesktopListLayoutMetrics {
  final double paneWidth;
  final double horizontalPadding;
  final double availableWidth;
  final double artworkSize;
  final double titleFontSize;
  final bool isCompactHeader;
  final bool stackOriginalActions;
  final bool wrapActions;
  final bool showAlbumColumn;
  final bool showDateAddedColumn;
  final bool showArtistColumn;

  const DesktopListLayoutMetrics({
    required this.paneWidth,
    required this.horizontalPadding,
    required this.availableWidth,
    required this.artworkSize,
    required this.titleFontSize,
    required this.isCompactHeader,
    required this.stackOriginalActions,
    required this.wrapActions,
    required this.showAlbumColumn,
    required this.showDateAddedColumn,
    required this.showArtistColumn,
  });

  /// Computes responsive metrics for a desktop list page.
  ///
  /// When [title] and [titleStyle] are provided, [titleFontSize] is scaled by
  /// both [paneWidth] and text length, then verified with a `TextPainter` fit
  /// check against `maxLines: 2` inside the estimated text column width.
  factory DesktopListLayoutMetrics.fromPane({
    required double paneWidth,
    required String title,
    required bool isPlaylist,
    required bool hasDatesAdded,
    double minArtworkSize = 128.0,
    double maxArtworkSize = 220.0,
    double minPadding = 16.0,
    double maxPadding = 28.0,
    double baseMaxTitleSize = 54.0,
    double minTitleSize = 22.0,
    FontWeight titleWeight = FontWeight.w700,
    double titleLineHeight = 1.0,
    bool reserveActionsColumn = false,
  }) {
    final safePane = paneWidth.isFinite && paneWidth > 0 ? paneWidth : 800.0;
    final horizontalPadding = (safePane * 0.032)
        .clamp(minPadding, maxPadding)
        .toDouble();
    final availableWidth = math.max(0.0, safePane - horizontalPadding * 2);

    final isCompactHeader = safePane < 680.0;
    final stackOriginalActions = safePane < 760.0;
    final wrapActions = safePane < 620.0;

    final artworkSize = (safePane * 0.22)
        .clamp(minArtworkSize, maxArtworkSize)
        .toDouble();

    final showDateAddedColumn =
        isPlaylist && hasDatesAdded && availableWidth > 820.0;
    final showAlbumColumn = isPlaylist && availableWidth > 640.0;
    final showArtistColumn = availableWidth > 560.0;

    // Estimate width left for title next to artwork inside header.
    final gapAfterArt = isCompactHeader ? 16.0 : 22.0;
    final actionsReserve =
        (reserveActionsColumn && !stackOriginalActions) ? 280.0 : 0.0;
    final textWidth = math.max(
      120.0,
      availableWidth - artworkSize - gapAfterArt - actionsReserve,
    );

    final titleFontSize = computeResponsiveTitleFontSize(
      title: title,
      paneWidth: safePane,
      maxTextWidth: textWidth,
      minFontSize: minTitleSize,
      maxFontSize: baseMaxTitleSize,
      fontWeight: titleWeight,
      lineHeight: titleLineHeight,
    );

    return DesktopListLayoutMetrics(
      paneWidth: safePane,
      horizontalPadding: horizontalPadding,
      availableWidth: availableWidth,
      artworkSize: artworkSize,
      titleFontSize: titleFontSize,
      isCompactHeader: isCompactHeader,
      stackOriginalActions: stackOriginalActions,
      wrapActions: wrapActions,
      showAlbumColumn: showAlbumColumn,
      showDateAddedColumn: showDateAddedColumn,
      showArtistColumn: showArtistColumn,
    );
  }

  /// Computes a title font size balancing pane width, character length, and a
  /// real `TextPainter` 2-line width check so short titles stay expressive and
  /// long titles scale down cleanly without harsh truncation.
  static double computeResponsiveTitleFontSize({
    required String title,
    required double paneWidth,
    required double maxTextWidth,
    double minFontSize = 22.0,
    double maxFontSize = 54.0,
    FontWeight fontWeight = FontWeight.w700,
    double lineHeight = 1.0,
  }) {
    final safePane = paneWidth.isFinite && paneWidth > 0 ? paneWidth : 800.0;
    // Pane-width baseline smoothly grows from narrow (480px) to wide (1200px).
    final widthT = ((safePane - 420.0) / 760.0).clamp(0.0, 1.0);
    final widthBaseline = minFontSize + (maxFontSize - minFontSize) * widthT;

    // Length multiplier: short titles keep full scale, long titles step down.
    final len = title.trim().length;
    final lengthFactor = len <= 14
        ? 1.0
        : len <= 28
        ? 0.88
        : len <= 44
        ? 0.74
        : 0.62;

    var candidate = (widthBaseline * lengthFactor)
        .clamp(minFontSize, maxFontSize)
        .toDouble();

    final safeTextWidth = math.max(80.0, maxTextWidth);
    if (title.trim().isEmpty) return candidate;

    // Step down if the title would overflow 2 lines at the candidate size.
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      maxLines: 2,
    );
    while (candidate > minFontSize) {
      painter
        ..text = TextSpan(
          text: title,
          style: TextStyle(
            fontSize: candidate,
            fontWeight: fontWeight,
            height: lineHeight,
          ),
        )
        ..layout(maxWidth: safeTextWidth);
      if (!painter.didExceedMaxLines) break;
      candidate = math.max(minFontSize, candidate - 2.0);
    }

    return candidate;
  }

  /// Estimated scroll offset before the sticky header bar should appear.
  double get stickyScrollThreshold => math.max(150.0, artworkSize + 24.0);
}
