// Copyright © 2026 wizeshi

library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:wisp/data/models/metadata_models.dart';

/// Anchor strategy used when scrolling synced lyrics into view.
enum LyricsScrollAnchorMode {
  /// Centers the active lyric vertically in the viewport (e.g. `LyricsView`).
  centered,

  /// Anchors the active lyric near the top of the viewport
  /// (e.g. Apple Music / `FullPlayerSyncedLyricsView`).
  topBiased,
}

/// Ensures background vocal text is wrapped in parentheses once.
String formatBackgroundVocalContent(String content) {
  final trimmed = content.trim();
  if (trimmed.startsWith('(') && trimmed.endsWith(')')) {
    return trimmed;
  }
  return '($trimmed)';
}

/// Estimates and caches per-line lyric heights including wrapped text and
/// background vocal sublines, overlaying exact laid-out heights once mounted.
class LyricsScrollLayoutEstimator {
  Object? _lyricsIdentity;
  int _contentWidthKey = -1;
  double _inactiveFontSize = -1;
  double _activeFontSize = -1;
  double _textScaleFactor = -1;
  double _verticalPadding = -1;
  double _backgroundTopSpacing = -1;
  double _leadLineHeight = 1.2;
  double _backgroundLineHeight = 1.2;
  FontWeight _inactiveFontWeight = FontWeight.w600;
  FontWeight _activeFontWeight = FontWeight.w700;
  double _letterSpacing = 0.0;
  String? _fontFamily;

  List<LyricsLine> _lines = const [];
  final Map<int, double> _estimatedInactiveHeights = {};
  final Map<int, double> _estimatedActiveHeights = {};
  final Map<int, double> _measuredHeights = {};

  void clear() {
    _lyricsIdentity = null;
    _estimatedInactiveHeights.clear();
    _estimatedActiveHeights.clear();
    _measuredHeights.clear();
    _lines = const [];
  }

  /// Updates estimator layout parameters, clearing cached estimates whenever
  /// layout inputs change materially.
  void configure({
    required Object lyricsIdentity,
    required List<LyricsLine> lines,
    required double contentWidth,
    required double inactiveFontSize,
    required double activeFontSize,
    required double verticalPadding,
    double backgroundTopSpacing = 3.0,
    double leadLineHeight = 1.2,
    double backgroundLineHeight = 1.2,
    FontWeight inactiveFontWeight = FontWeight.w600,
    FontWeight activeFontWeight = FontWeight.w700,
    double letterSpacing = 0.0,
    String? fontFamily,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    final widthKey = contentWidth.isFinite ? math.max(1, contentWidth.round()) : 1;
    final scaleFactor = textScaler.scale(14.0) / 14.0;
    final changed = !identical(_lyricsIdentity, lyricsIdentity) ||
        _lines.length != lines.length ||
        _contentWidthKey != widthKey ||
        (_inactiveFontSize - inactiveFontSize).abs() > 0.1 ||
        (_activeFontSize - activeFontSize).abs() > 0.1 ||
        (_textScaleFactor - scaleFactor).abs() > 0.01 ||
        (_verticalPadding - verticalPadding).abs() > 0.1 ||
        (_backgroundTopSpacing - backgroundTopSpacing).abs() > 0.1 ||
        (_leadLineHeight - leadLineHeight).abs() > 0.01 ||
        (_backgroundLineHeight - backgroundLineHeight).abs() > 0.01 ||
        _inactiveFontWeight != inactiveFontWeight ||
        _activeFontWeight != activeFontWeight ||
        (_letterSpacing - letterSpacing).abs() > 0.05 ||
        _fontFamily != fontFamily;

    if (!changed) return;

    _lyricsIdentity = lyricsIdentity;
    _lines = lines;
    _contentWidthKey = widthKey;
    _inactiveFontSize = inactiveFontSize;
    _activeFontSize = activeFontSize;
    _textScaleFactor = scaleFactor;
    _verticalPadding = verticalPadding;
    _backgroundTopSpacing = backgroundTopSpacing;
    _leadLineHeight = leadLineHeight;
    _backgroundLineHeight = backgroundLineHeight;
    _inactiveFontWeight = inactiveFontWeight;
    _activeFontWeight = activeFontWeight;
    _letterSpacing = letterSpacing;
    _fontFamily = fontFamily;
    _estimatedInactiveHeights.clear();
    _estimatedActiveHeights.clear();
    _measuredHeights.clear();
  }

  /// Stores the real laid-out height of a lyric content box (excluding
  /// waiting dots) so subsequent cumulative estimates stay accurate.
  void recordMeasuredHeight(int index, double height) {
    if (index < 0 || index >= _lines.length || !height.isFinite || height <= 0) {
      return;
    }
    _measuredHeights[index] = height;
  }

  /// Returns the estimated height for [index], including wrapped lead text and
  /// every background vocal entry in [LyricsLine.background].
  double estimateLineHeight(int index, {bool isActive = false}) {
    if (index < 0 || index >= _lines.length) {
      return (_inactiveFontSize > 0 ? _inactiveFontSize : 28.0) * 1.4 +
          (_verticalPadding > 0 ? _verticalPadding : 16.0);
    }

    final cache = isActive ? _estimatedActiveHeights : _estimatedInactiveHeights;
    final cached = cache[index];
    if (cached != null) return cached;

    final line = _lines[index];
    final maxWidth = _contentWidthKey.toDouble();
    final fontSize = isActive ? _activeFontSize : _inactiveFontSize;
    final fontWeight = isActive ? _activeFontWeight : _inactiveFontWeight;
    final textScaler = TextScaler.linear(_textScaleFactor > 0 ? _textScaleFactor : 1.0);

    final leadPainter = TextPainter(
      text: TextSpan(
        text: line.content,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: fontWeight,
          height: _leadLineHeight,
          letterSpacing: _letterSpacing,
          fontFamily: _fontFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);

    var totalHeight = leadPainter.height + _verticalPadding;
    leadPainter.dispose();

    if (line.hasBackground) {
      final bgFontSize = fontSize * 0.72;
      for (final bg in line.background) {
        final formatted = formatBackgroundVocalContent(bg.content);
        final bgPainter = TextPainter(
          text: TextSpan(
            text: formatted,
            style: TextStyle(
              fontSize: bgFontSize,
              fontWeight: fontWeight,
              fontStyle: FontStyle.italic,
              height: _backgroundLineHeight,
              letterSpacing: _letterSpacing * 0.5,
              fontFamily: _fontFamily,
            ),
          ),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        )..layout(maxWidth: maxWidth);

        totalHeight += _backgroundTopSpacing + bgPainter.height;
        bgPainter.dispose();
      }
    }

    cache[index] = totalHeight;
    return totalHeight;
  }

  /// Best-known height for [index], preferring exact measured height over
  /// the text-painter estimate.
  double heightForLine(int index, {bool isActive = false}) {
    final measured = _measuredHeights[index];
    if (measured != null) return measured;
    return estimateLineHeight(index, isActive: isActive);
  }

  /// Estimates the top scroll offset of line [index] relative to scroll `0`,
  /// starting from [topPadding].
  double estimateLineTopOffset(int index, {required double topPadding}) {
    if (index <= 0) return topPadding;
    final clampedIndex = math.min(index, _lines.length);
    var offset = topPadding;
    for (var i = 0; i < clampedIndex; i++) {
      offset += heightForLine(i, isActive: false);
    }
    return offset;
  }

  /// Computes a target scroll offset for unmounted line [index] using the
  /// estimator's cumulative lead + background vocal height.
  double estimateScrollOffset({
    required int index,
    required double topPadding,
    required double viewportHeight,
    required LyricsScrollAnchorMode anchorMode,
    double anchorFraction = 0.45,
    double topAnchorPadding = 24.0,
    double topMargin = 16.0,
    double bottomMargin = 20.0,
  }) {
    final lineTop = estimateLineTopOffset(index, topPadding: topPadding);
    final lineHeight = estimateLineHeight(index, isActive: true);
    return computeLyricsTargetScrollOffset(
      currentOffset: 0,
      viewportHeight: viewportHeight,
      minScrollExtent: 0,
      maxScrollExtent: double.infinity,
      primaryLineTopInViewport: lineTop,
      primaryLineHeight: lineHeight,
      anchorMode: anchorMode,
      anchorFraction: anchorFraction,
      topAnchorPadding: topAnchorPadding,
      topMargin: topMargin,
      bottomMargin: bottomMargin,
    );
  }
}

/// Computes an optically anchored scroll offset that accounts for tall lines
/// with background vocals and overlapping multi-speaker active spans.
double computeLyricsTargetScrollOffset({
  required double currentOffset,
  required double viewportHeight,
  required double minScrollExtent,
  required double maxScrollExtent,
  required double primaryLineTopInViewport,
  required double primaryLineHeight,
  double? activeSpanTopInViewport,
  double? activeSpanBottomInViewport,
  required LyricsScrollAnchorMode anchorMode,
  double anchorFraction = 0.45,
  double topAnchorPadding = 24.0,
  double topMargin = 16.0,
  double bottomMargin = 20.0,
}) {
  if (!viewportHeight.isFinite || viewportHeight <= 0) {
    return currentOffset.clamp(minScrollExtent, maxScrollExtent);
  }

  double targetTopInViewport;
  double targetHeight;

  final hasOverlapSpan = activeSpanTopInViewport != null &&
      activeSpanBottomInViewport != null &&
      activeSpanBottomInViewport > activeSpanTopInViewport;

  if (hasOverlapSpan &&
      (activeSpanBottomInViewport - activeSpanTopInViewport) <=
          viewportHeight * 0.70) {
    targetTopInViewport = activeSpanTopInViewport;
    targetHeight = activeSpanBottomInViewport - activeSpanTopInViewport;
  } else {
    targetTopInViewport = primaryLineTopInViewport;
    targetHeight = primaryLineHeight;
  }

  final targetAbsoluteTop = currentOffset + targetTopInViewport;
  double desiredTopInViewport;

  switch (anchorMode) {
    case LyricsScrollAnchorMode.centered:
      desiredTopInViewport = (viewportHeight * anchorFraction) - (targetHeight / 2);
      break;
    case LyricsScrollAnchorMode.topBiased:
      desiredTopInViewport = topAnchorPadding;
      break;
  }

  // Keep the bottom (including active background vocals) inside the viewport
  // when possible without pushing the lead vocal above topMargin.
  final projectedBottom = desiredTopInViewport + targetHeight;
  final maxBottom = viewportHeight - bottomMargin;
  if (projectedBottom > maxBottom) {
    desiredTopInViewport -= (projectedBottom - maxBottom);
  }

  if (desiredTopInViewport < topMargin) {
    desiredTopInViewport = topMargin;
  }

  final rawOffset = targetAbsoluteTop - desiredTopInViewport;
  if (!maxScrollExtent.isFinite) {
    return math.max(minScrollExtent, rawOffset);
  }
  return rawOffset.clamp(minScrollExtent, maxScrollExtent);
}
