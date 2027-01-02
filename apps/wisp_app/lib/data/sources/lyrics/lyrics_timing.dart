// Copyright © 2026 wizeshi

import 'dart:math' as math;
import 'package:flutter/foundation.dart' show ValueListenable, listEquals;

import 'package:material_ui/material_ui.dart';

import 'package:wisp/data/models/metadata_models.dart';

const int kLyricsWaitingGapThresholdMs = 10000;
const int kLyricsInitialWaitingGapThresholdMs =
    kLyricsWaitingGapThresholdMs ~/ 2;
const int kLyricsFadeOutWindowMs = 140;

final RegExp _outerNonWordRegex = RegExp(r'^[^\w]+|[^\w]+$');
final RegExp _wordCharRegex = RegExp(r'[\w]');
final RegExp _whitespaceRegex = RegExp(r'\s+');
final RegExp _musicNotesOnlyRegex = RegExp(r'^[♪]+$');
final RegExp _punctuationRegex = RegExp(r'[\.,;:!?]');

class LyricsTimingState {
  final int activeIndex;
  final Set<int> activeIndices;
  final int? previousIndex;
  final int? nextIndex;
  final int gapMs;
  final double progressToNext;
  final double fadeOutProgress;

  const LyricsTimingState({
    required this.activeIndex,
    this.activeIndices = const {},
    required this.previousIndex,
    required this.nextIndex,
    required this.gapMs,
    required this.progressToNext,
    required this.fadeOutProgress,
  });

  bool get showWaitingDots {
    final thresholdMs = previousIndex == null
        ? kLyricsInitialWaitingGapThresholdMs
        : kLyricsWaitingGapThresholdMs;
    return activeIndex < 0 && nextIndex != null && gapMs > thresholdMs;
  }

  bool get shouldFadePreviousLine =>
      previousIndex != null &&
      nextIndex != null &&
      gapMs > 0 &&
      gapMs <= kLyricsWaitingGapThresholdMs;
}

class LyricsFrame {
  final int activeIndex;
  final Set<int> activeIndices;
  final LyricsTimingState? timing;
  final int positionMs;
  final int delayMs;

  const LyricsFrame({
    required this.activeIndex,
    this.activeIndices = const {},
    required this.timing,
    required this.positionMs,
    required this.delayMs,
  });

  const LyricsFrame.unsynced()
      : activeIndex = 0,
        activeIndices = const {0},
        timing = null,
        positionMs = 0,
        delayMs = 0;
}

class LyricsWordTimingState {
  final int activeIndex;
  final int? previousIndex;
  final int? nextIndex;

  const LyricsWordTimingState({
    required this.activeIndex,
    required this.previousIndex,
    required this.nextIndex,
  });

  bool get hasActiveWord => activeIndex >= 0;
}

List<LyricsLine> nonEmptyLyricsLines(List<LyricsLine> lines) {
  final filtered = <({LyricsLine line, int index})>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_shouldKeepLyricsLine(line)) {
      filtered.add((line: line, index: i));
    }
  }

  filtered.sort((a, b) {
    final byStart = a.line.startTimeMs.compareTo(b.line.startTimeMs);
    if (byStart != 0) return byStart;
    return a.index.compareTo(b.index);
  });

  return List<LyricsLine>.unmodifiable(filtered.map((entry) => entry.line));
}

LyricsWordTimingState resolveWordLyricsTiming(
  List<LyricsWord> words,
  int positionMs,
) {
  final safePositionMs = positionMs < 0 ? 0 : positionMs;

  if (words.isEmpty) {
    return const LyricsWordTimingState(
      activeIndex: -1,
      previousIndex: null,
      nextIndex: null,
    );
  }

  int? previousIndex;
  int? nextIndex;

  for (var i = 0; i < words.length; i++) {
    if (words[i].startTimeMs <= safePositionMs) {
      previousIndex = i;
      continue;
    }
    nextIndex = i;
    break;
  }

  if (previousIndex == null) {
    return LyricsWordTimingState(
      activeIndex: -1,
      previousIndex: null,
      nextIndex: nextIndex,
    );
  }

  return LyricsWordTimingState(
    activeIndex: previousIndex,
    previousIndex: previousIndex,
    nextIndex: nextIndex,
  );
}

/// Aligns timed [words] against [lineContent] and returns whether each word
/// should be preceded by a space. Syllables of the same word stay unspaced.
List<bool> resolveWordLeadingSpaces(
  String lineContent,
  List<LyricsWord> words,
) {
  if (words.isEmpty) {
    return const [];
  }

  final leadingSpaces = List<bool>.filled(words.length, false);
  var pos = 0;

  for (var i = 0; i < words.length; i++) {
    if (i > 0) {
      final spaceStart = pos;
      while (pos < lineContent.length && lineContent[pos] == ' ') {
        pos++;
      }
      leadingSpaces[i] = pos > spaceStart;
    }

    final word = words[i].content;
    if (word.isEmpty) {
      continue;
    }

    if (lineContent.startsWith(word, pos)) {
      pos += word.length;
      continue;
    }

    final idx = lineContent.indexOf(word, pos);
    if (idx >= 0) {
      if (idx > pos) {
        leadingSpaces[i] = lineContent.substring(pos, idx).contains(' ');
      }
      pos = idx + word.length;
      continue;
    }

    pos += word.length;
  }

  return leadingSpaces;
}

/// Maps each [LyricsWord] to its [TextSelection] range within [lineContent].
List<TextSelection> resolveWordRanges(
  String lineContent,
  List<LyricsWord> words,
) {
  if (words.isEmpty) {
    return const [];
  }

  final ranges = <TextSelection>[];
  var pos = 0;

  for (var i = 0; i < words.length; i++) {
    final word = words[i];
    final rawWord = word.content;
    if (rawWord.isEmpty) {
      ranges.add(TextSelection(baseOffset: pos, extentOffset: pos));
      continue;
    }

    // First try exact match from current pos
    var idx = lineContent.indexOf(rawWord, pos);

    // If not found, try stripped punctuation match (e.g. word is "happen" but line is "happen,")
    if (idx < 0) {
      final stripped = rawWord.replaceAll(_outerNonWordRegex, '');
      if (stripped.isNotEmpty) {
        idx = lineContent.indexOf(stripped, pos);
      }
    }

    if (idx < 0) {
      idx = pos;
    }

    var end = (idx + rawWord.length).clamp(0, lineContent.length);

    // Expand end to include trailing punctuation before whitespace or next word
    if (i == words.length - 1) {
      end = lineContent.length;
    } else if (!word.partOfWord) {
      final nextContent = words[i + 1].content;
      while (end < lineContent.length &&
          lineContent[end] != ' ' &&
          !_wordCharRegex.hasMatch(lineContent[end])) {
        if (nextContent.isNotEmpty && lineContent.startsWith(nextContent, end)) {
          break;
        }
        end++;
      }
    }

    ranges.add(TextSelection(baseOffset: idx, extentOffset: end));
    pos = end;
  }

  return ranges;
}

/// Computes the effective end time in milliseconds for [line].
int resolveLineEndTimeMs(
  LyricsLine line, {
  int? nextLineStartTimeMs,
}) {
  int effectiveEnd;
  if (line.hasWordTiming && line.words.isNotEmpty) {
    final lastWord = line.words.last;
    final lastWordEnd = lastWord.endTimeMs ?? (lastWord.startTimeMs + 800);
    if (line.endTimeMs != null && line.endTimeMs! > line.startTimeMs) {
      effectiveEnd = math.max(line.endTimeMs!, lastWordEnd);
    } else {
      effectiveEnd = lastWordEnd;
    }
  } else if (line.endTimeMs != null && line.endTimeMs! > line.startTimeMs) {
    effectiveEnd = line.endTimeMs!;
  } else if (nextLineStartTimeMs != null && nextLineStartTimeMs > line.startTimeMs) {
    final span = nextLineStartTimeMs - line.startTimeMs;
    if (span <= kLyricsWaitingGapThresholdMs) {
      effectiveEnd = nextLineStartTimeMs;
    } else {
      effectiveEnd = line.startTimeMs + _estimateLineActiveMs(line.content, span);
    }
  } else {
    effectiveEnd = line.startTimeMs + _estimateLineActiveMs(line.content, 8000);
  }

  // Ensure background vocals are fully accommodated if they extend past main vocals
  for (final bg in line.background) {
    int? bgEnd = bg.endTimeMs;
    if (bgEnd == null && bg.words.isNotEmpty) {
      final lastWord = bg.words.last;
      bgEnd = lastWord.endTimeMs ?? (lastWord.startTimeMs + 800);
    }
    bgEnd ??= (line.endTimeMs ?? (bg.startTimeMs + 2000));
    if (bgEnd > effectiveEnd) {
      effectiveEnd = bgEnd;
    }
  }

  return effectiveEnd;
}

/// A clipper that reveals the filled (sung) portion of a lyrics line from left to right.
///
/// Used in dual-layer lyrics line rendering where an identical inactive line is
/// overlaid with a clipped active line. This ensures zero layout shifts or baseline
/// jumps during the fill animation.
@immutable
class LyricsLineLayoutMetrics {
  final String lineContent;
  final List<LyricsWord> words;
  final TextStyle style;
  final TextAlign textAlign;
  final TextScaler textScaler;
  final double maxWidth;
  final List<double> lineTops;
  final List<double> lineBottoms;
  final List<List<TextBox>> wordBoxes;

  const LyricsLineLayoutMetrics._({
    required this.lineContent,
    required this.words,
    required this.style,
    required this.textAlign,
    required this.textScaler,
    required this.maxWidth,
    required this.lineTops,
    required this.lineBottoms,
    required this.wordBoxes,
  });

static bool _layoutStyleMatches(TextStyle a, TextStyle b) {
  return a.inherit == b.inherit &&
      a.fontFamily == b.fontFamily &&
      a.fontSize == b.fontSize &&
      a.fontWeight == b.fontWeight &&
      a.fontStyle == b.fontStyle &&
      a.letterSpacing == b.letterSpacing &&
      a.wordSpacing == b.wordSpacing &&
      a.height == b.height &&
      a.leadingDistribution == b.leadingDistribution &&
      a.textBaseline == b.textBaseline &&
      a.locale == b.locale &&
      listEquals(a.fontFamilyFallback, b.fontFamilyFallback) &&
      listEquals(a.fontFeatures, b.fontFeatures) &&
      listEquals(a.fontVariations, b.fontVariations);
}

  bool matches({
    required String lineContent,
    required List<LyricsWord> words,
    required TextStyle style,
    required TextAlign textAlign,
    required TextScaler textScaler,
    required double maxWidth,
  }) {
    final widthMatches = (maxWidth.isInfinite && this.maxWidth.isInfinite) ||
        (maxWidth.isFinite &&
            this.maxWidth.isFinite &&
            (this.maxWidth - maxWidth).abs() < 0.5);
    return this.lineContent == lineContent &&
        identical(this.words, words) &&
        _layoutStyleMatches(this.style, style) &&
        this.textAlign == textAlign &&
        this.textScaler == textScaler &&
        widthMatches;
  }

  static LyricsLineLayoutMetrics compute({
    required String lineContent,
    required List<LyricsWord> words,
    required List<TextSelection> wordRanges,
    required TextStyle style,
    required TextAlign textAlign,
    required TextScaler textScaler,
    required double maxWidth,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: lineContent, style: style),
      textDirection: TextDirection.ltr,
      textAlign: textAlign,
      textScaler: textScaler,
    );
    try {
      tp.layout(maxWidth: maxWidth);
      final lineMetrics = tp.computeLineMetrics();
      final lineCount = lineMetrics.isEmpty ? 1 : lineMetrics.length;
      final lineTops = List<double>.filled(lineCount, 0.0);
      final lineBottoms = List<double>.filled(lineCount, tp.height);

      if (lineMetrics.length > 1) {
        var currentTop = 0.0;
        for (var l = 0; l < lineMetrics.length; l++) {
          final lm = lineMetrics[l];
          lineTops[l] = currentTop;
          currentTop += lm.height;
          lineBottoms[l] = currentTop;
        }
        lineTops[0] = 0.0;
      }

      final wordBoxes = <List<TextBox>>[
        for (final range in wordRanges) tp.getBoxesForSelection(range),
      ];

      return LyricsLineLayoutMetrics._(
        lineContent: lineContent,
        words: words,
        style: style,
        textAlign: textAlign,
        textScaler: textScaler,
        maxWidth: maxWidth,
        lineTops: List.unmodifiable(lineTops),
        lineBottoms: List.unmodifiable(lineBottoms),
        wordBoxes: List.unmodifiable(wordBoxes),
      );
    } finally {
      tp.dispose();
    }
  }
}

class LyricsLineFillClipper extends CustomClipper<Path> {
  final String lineContent;
  final List<LyricsWord> words;
  final List<TextSelection> wordRanges;
  final int? lineEndTimeMs;
  final TextStyle style;
  final TextAlign textAlign;
  final TextScaler? textScaler;
  final double? layoutWidth;
  final int positionMs;
  final ValueListenable<int>? positionMsListenable;
  final LyricsLineLayoutMetrics? cachedLayout;

  const LyricsLineFillClipper({
    required this.lineContent,
    required this.words,
    required this.wordRanges,
    this.lineEndTimeMs,
    required this.style,
    this.textAlign = TextAlign.left,
    this.textScaler,
    this.layoutWidth,
    this.positionMs = 0,
    this.positionMsListenable,
    this.cachedLayout,
    super.reclip,
  });

  static final List<LyricsLineLayoutMetrics> _fallbackLayoutCache = [];
  static const int _maxFallbackLayoutCacheSize = 16;

  static LyricsLineLayoutMetrics _getOrComputeFallbackLayout({
    required String lineContent,
    required List<LyricsWord> words,
    required List<TextSelection> wordRanges,
    required TextStyle style,
    required TextAlign textAlign,
    required TextScaler textScaler,
    required double maxWidth,
  }) {
    for (var i = _fallbackLayoutCache.length - 1; i >= 0; i--) {
      final entry = _fallbackLayoutCache[i];
      if (entry.matches(
        lineContent: lineContent,
        words: words,
        style: style,
        textAlign: textAlign,
        textScaler: textScaler,
        maxWidth: maxWidth,
      )) {
        return entry;
      }
    }
    final computed = LyricsLineLayoutMetrics.compute(
      lineContent: lineContent,
      words: words,
      wordRanges: wordRanges,
      style: style,
      textAlign: textAlign,
      textScaler: textScaler,
      maxWidth: maxWidth,
    );
    if (_fallbackLayoutCache.length >= _maxFallbackLayoutCacheSize) {
      _fallbackLayoutCache.removeAt(0);
    }
    _fallbackLayoutCache.add(computed);
    return computed;
  }

  int get _effectivePositionMs => positionMsListenable?.value ?? positionMs;

  static ({int activeLineIdx, double fillX, bool fullReveal, bool empty})
      computeFillGeometry({
    required List<LyricsWord> words,
    required int? lineEndTimeMs,
    required int positionMs,
    required LyricsLineLayoutMetrics layout,
    required double width,
    required double height,
  }) {
    if (words.isEmpty) {
      return (activeLineIdx: 0, fillX: 0.0, fullReveal: false, empty: true);
    }

    final lineEnd = lineEndTimeMs ??
        (words.last.endTimeMs ?? (words.last.startTimeMs + 800));

    // If position is past the line's end, fully reveal the line
    if (positionMs >= lineEnd) {
      return (activeLineIdx: 0, fillX: width + 10.0, fullReveal: true, empty: false);
    }

    final wordTiming = resolveWordLyricsTiming(words, positionMs);
    final activeIndex = wordTiming.activeIndex;

    if (activeIndex < 0 && positionMs < words.first.startTimeMs) {
      return (activeLineIdx: 0, fillX: 0.0, fullReveal: false, empty: true);
    }

    final safeActiveIndex = activeIndex.clamp(0, words.length - 1);
    final activeWord = words[safeActiveIndex];
    final activeStartMs = activeWord.startTimeMs;
    final int activeEndMs;
    if (activeWord.endTimeMs != null && activeWord.endTimeMs! > activeStartMs) {
      activeEndMs = activeWord.endTimeMs!;
    } else if (safeActiveIndex + 1 < words.length) {
      activeEndMs = words[safeActiveIndex + 1].startTimeMs;
    } else if (lineEndTimeMs != null && lineEndTimeMs > activeStartMs) {
      activeEndMs = lineEndTimeMs;
    } else {
      activeEndMs = activeStartMs + 800;
    }

    final double activeWordProgress;
    if (positionMs <= activeStartMs) {
      activeWordProgress = 0.0;
    } else if (positionMs >= activeEndMs || activeEndMs <= activeStartMs) {
      activeWordProgress = 1.0;
    } else {
      activeWordProgress =
          ((positionMs - activeStartMs) / (activeEndMs - activeStartMs)).clamp(0.0, 1.0);
    }

    // If last word finished, fully reveal entire line
    if (safeActiveIndex >= words.length - 1 && activeWordProgress >= 1.0) {
      return (activeLineIdx: 0, fillX: width + 10.0, fullReveal: true, empty: false);
    }

    final lineTops = layout.lineTops;
    final lineCount = lineTops.length;
    final lineBottoms = layout.lineBottoms;

    double lineBottom(int idx) =>
        idx == lineCount - 1 ? height : lineBottoms[idx];

    var activeLineIdx = 0;
    var currentFillX = 0.0;

    if (safeActiveIndex < layout.wordBoxes.length) {
      final activeBoxes = layout.wordBoxes[safeActiveIndex];

      if (activeBoxes.isNotEmpty) {
        if (activeBoxes.length == 1) {
          final box = activeBoxes.first;
          final midY = (box.top + box.bottom) / 2;
          for (var l = 0; l < lineCount; l++) {
            if (midY >= lineTops[l] && midY <= lineBottom(l)) {
              activeLineIdx = l;
              break;
            }
          }
          currentFillX = box.left + (box.right - box.left) * activeWordProgress;
          if (activeWordProgress >= 1.0) {
            if (safeActiveIndex == words.length - 1) {
              currentFillX = width + 10.0;
            } else {
              currentFillX = box.right;
            }
          }
        } else {
          final totalWidth = activeBoxes.fold<double>(
            0.0,
            (sum, b) => sum + (b.right - b.left).clamp(0.0, double.infinity),
          );
          var remainingProgressWidth = totalWidth * activeWordProgress;

          for (var b = 0; b < activeBoxes.length; b++) {
            final box = activeBoxes[b];
            final boxWidth = box.right - box.left;
            final midY = (box.top + box.bottom) / 2;
            var boxLine = 0;
            for (var l = 0; l < lineCount; l++) {
              if (midY >= lineTops[l] && midY <= lineBottom(l)) {
                boxLine = l;
                break;
              }
            }

            if (remainingProgressWidth <= boxWidth || b == activeBoxes.length - 1) {
              activeLineIdx = boxLine;
              currentFillX = box.left + remainingProgressWidth.clamp(0.0, boxWidth);
              if (activeWordProgress >= 1.0 && safeActiveIndex == words.length - 1) {
                currentFillX = width + 10.0;
              }
              break;
            } else {
              remainingProgressWidth -= boxWidth;
            }
          }
        }
      }
    }

    return (
      activeLineIdx: activeLineIdx,
      fillX: currentFillX,
      fullReveal: false,
      empty: false,
    );
  }

  @override
  Path getClip(Size size) {
    if (words.isEmpty) return Path();

    final positionMs = _effectivePositionMs;
    final maxW = (layoutWidth != null && layoutWidth!.isFinite && layoutWidth! > 0)
        ? math.max(layoutWidth!, size.width)
        : double.infinity;

    final effectiveScaler = textScaler ?? TextScaler.noScaling;
    final LyricsLineLayoutMetrics layout;
    if (cachedLayout != null &&
        cachedLayout!.matches(
          lineContent: lineContent,
          words: words,
          style: style,
          textAlign: textAlign,
          textScaler: effectiveScaler,
          maxWidth: maxW,
        )) {
      layout = cachedLayout!;
    } else {
      layout = _getOrComputeFallbackLayout(
        lineContent: lineContent,
        words: words,
        wordRanges: wordRanges,
        style: style,
        textAlign: textAlign,
        textScaler: effectiveScaler,
        maxWidth: maxW,
      );
    }

    final geom = computeFillGeometry(
      words: words,
      lineEndTimeMs: lineEndTimeMs,
      positionMs: positionMs,
      layout: layout,
      width: size.width,
      height: size.height,
    );

    if (geom.empty) return Path();
    if (geom.fullReveal) {
      return Path()
        ..addRect(Rect.fromLTWH(0, 0, size.width + 10, size.height + 10));
    }

    final lineTops = layout.lineTops;
    final lineCount = lineTops.length;
    final lineBottoms = layout.lineBottoms;
    double lineBottom(int idx) =>
        idx == lineCount - 1 ? size.height : lineBottoms[idx];

    final path = Path();
    // Merge all completed wrapped lines into one single rectangle.
    if (geom.activeLineIdx > 0) {
      path.addRect(
        Rect.fromLTRB(0, 0, size.width + 10.0, lineBottom(geom.activeLineIdx - 1)),
      );
    }
    if (geom.fillX > 0) {
      path.addRect(
        Rect.fromLTRB(
          0,
          lineTops[geom.activeLineIdx],
          geom.fillX,
          lineBottom(geom.activeLineIdx),
        ),
      );
    }
    return path;
  }

  @override
  bool shouldReclip(LyricsLineFillClipper oldClipper) {
    return !identical(oldClipper.positionMsListenable, positionMsListenable) ||
        (positionMsListenable == null && oldClipper.positionMs != positionMs) ||
        oldClipper.style != style ||
        oldClipper.textAlign != textAlign ||
        oldClipper.textScaler != textScaler ||
        oldClipper.layoutWidth != layoutWidth ||
        oldClipper.lineContent != lineContent ||
        oldClipper.lineEndTimeMs != lineEndTimeMs ||
        !identical(oldClipper.cachedLayout, cachedLayout);
  }
}

InlineSpan buildLyricsLineSpan({
  required LyricsLine line,
  required LyricsSyncMode syncMode,
  required int positionMs,
  required TextStyle baseStyle,
  required Color activeWordColor,
  required Color inactiveWordColor,
  required bool highlightWords,
  bool animateWordFill = false,
}) {
  if (!highlightWords ||
      syncMode != LyricsSyncMode.word ||
      !line.hasWordTiming) {
    return TextSpan(text: line.content, style: baseStyle);
  }

  final wordTiming = resolveWordLyricsTiming(line.words, positionMs);
  if (line.words.isEmpty) {
    return TextSpan(text: line.content, style: baseStyle);
  }

  final leadingSpaces = resolveWordLeadingSpaces(line.content, line.words);
  final spans = <InlineSpan>[];
  for (var index = 0; index < line.words.length; index++) {
    final word = line.words[index];
    final isActiveWord = wordTiming.activeIndex == index;
    final wordStartMs = word.startTimeMs;
    final wordEndMs =
        word.endTimeMs ??
        (index + 1 < line.words.length
            ? line.words[index + 1].startTimeMs
            : wordStartMs + 300);
    final fillProgress = index < wordTiming.activeIndex
        ? 1.0
        : index > wordTiming.activeIndex || positionMs <= wordStartMs
        ? 0.0
        : positionMs >= wordEndMs || wordEndMs <= wordStartMs
        ? 1.0
        : ((positionMs - wordStartMs) / (wordEndMs - wordStartMs)).clamp(
            0.0,
            1.0,
          );

    if (leadingSpaces[index]) {
      spans.add(
        TextSpan(
          text: ' ',
          style: baseStyle.copyWith(color: inactiveWordColor),
        ),
      );
    }

    if (animateWordFill) {
      final color = Color.lerp(inactiveWordColor, activeWordColor, fillProgress);
      spans.add(
        TextSpan(
          text: word.content,
          style: baseStyle.copyWith(color: color),
        ),
      );
      continue;
    }

    spans.add(
      TextSpan(
        text: word.content,
        style: baseStyle.copyWith(
          color: isActiveWord ? activeWordColor : inactiveWordColor,
        ),
      ),
    );
  }

  return TextSpan(style: baseStyle, children: spans);
}

bool _shouldKeepLyricsLine(LyricsLine line) {
  final trimmed = line.content.trim();
  if (trimmed.isEmpty) return false;

  final normalized = trimmed.replaceAll(_whitespaceRegex, '');
  if (normalized.isEmpty) return false;
  if (_musicNotesOnlyRegex.hasMatch(normalized)) return false;

  return true;
}

final Expando<LyricsResult> _nonEmptyLyricsCache =
    Expando<LyricsResult>('nonEmptyLyrics');

LyricsResult removeEmptyLyricsLines(LyricsResult lyrics) {
  final cached = _nonEmptyLyricsCache[lyrics];
  if (cached != null) return cached;

  final cleanedLines = nonEmptyLyricsLines(lyrics.lines);
  final result = cleanedLines.length == lyrics.lines.length
      ? lyrics
      : LyricsResult(
          cartridge: lyrics.cartridge,
          customCartridgeName: lyrics.customCartridgeName,
          syncMode: lyrics.syncMode,
          attribution: lyrics.attribution,
          lines: cleanedLines,
        );
  _nonEmptyLyricsCache[lyrics] = result;
  return result;
}

class _LyricsTimingIndex {
  final int length;
  final List<int> lineEndTimes;
  final List<int> prefixMaxEnd;
  final bool isSorted;

  const _LyricsTimingIndex({
    required this.length,
    required this.lineEndTimes,
    required this.prefixMaxEnd,
    required this.isSorted,
  });
}

final Expando<_LyricsTimingIndex> _timingIndexCache =
    Expando<_LyricsTimingIndex>('lyricsTimingIndex');

_LyricsTimingIndex _getTimingIndex(List<LyricsLine> lines) {
  final cached = _timingIndexCache[lines];
  if (cached != null && cached.length == lines.length) {
    return cached;
  }
  final n = lines.length;
  final lineEndTimes = List<int>.filled(n, 0);
  final prefixMaxEnd = List<int>.filled(n, 0);
  var isSorted = true;
  var runningMax = 0;
  for (var i = 0; i < n; i++) {
    if (i > 0 && lines[i].startTimeMs < lines[i - 1].startTimeMs) {
      isSorted = false;
    }
    final nextStart = i + 1 < n ? lines[i + 1].startTimeMs : null;
    final end = resolveLineEndTimeMs(lines[i], nextLineStartTimeMs: nextStart);
    lineEndTimes[i] = end;
    if (i == 0 || end > runningMax) {
      runningMax = end;
    }
    prefixMaxEnd[i] = runningMax;
  }
  final index = _LyricsTimingIndex(
    length: n,
    lineEndTimes: lineEndTimes,
    prefixMaxEnd: prefixMaxEnd,
    isSorted: isSorted,
  );
  _timingIndexCache[lines] = index;
  return index;
}

/// Computes a half-open `[startMs, endMs)` interval during which
/// [resolveSyncedLyricsTiming] would return the exact same active/previous/next
/// line indices, no waiting dots, no fade-out animation, and no background-vocal
/// activation changes. Returns `null` when callers must re-evaluate each tick.
({int startMs, int endMs})? computeStableTimingWindow(
  List<LyricsLine> lines,
  LyricsTimingState timing,
  int positionMs,
) {
  if (lines.isEmpty || timing.showWaitingDots || timing.shouldFadePreviousLine) {
    return null;
  }
  final timingIndex = _getTimingIndex(lines);
  if (!timingIndex.isSorted) return null;

  var windowStart = 0;
  var windowEnd = 1 << 30;

  for (final i in timing.activeIndices) {
    if (i < 0 || i >= lines.length) return null;
    final line = lines[i];
    if (line.startTimeMs > windowStart) {
      windowStart = line.startTimeMs;
    }
    final lineEnd = timingIndex.lineEndTimes[i];
    if (lineEnd < windowEnd) {
      windowEnd = lineEnd;
    }
    if (line.hasBackground) {
      for (final bg in line.background) {
        final bgStart = bg.startTimeMs;
        int? bgEnd = bg.endTimeMs;
        if (bgEnd == null && bg.words.isNotEmpty) {
          final lastWord = bg.words.last;
          bgEnd = lastWord.endTimeMs ?? (lastWord.startTimeMs + 800);
        }
        bgEnd ??= (line.endTimeMs ?? (bgStart + 2000));
        if (bgStart > positionMs) {
          if (bgStart < windowEnd) windowEnd = bgStart;
        } else if (bgStart > windowStart) {
          windowStart = bgStart;
        }
        if (bgEnd > positionMs) {
          if (bgEnd < windowEnd) windowEnd = bgEnd;
        } else if (bgEnd > windowStart) {
          windowStart = bgEnd;
        }
      }
    }
  }

  if (timing.nextIndex != null) {
    final nextIdx = timing.nextIndex!;
    final nextStart = lines[nextIdx].startTimeMs;
    if (nextStart < windowEnd) windowEnd = nextStart;

    if (timing.previousIndex != null) {
      final prevEnd = timingIndex.lineEndTimes[timing.previousIndex!];
      final gapMs = (nextStart - prevEnd).clamp(0, 1 << 31).toInt();
      if (gapMs > 0 && gapMs <= kLyricsWaitingGapThresholdMs) {
        final fadeWindowMs = math.min(gapMs, kLyricsFadeOutWindowMs);
        final fadeStartMs = nextStart - fadeWindowMs;
        if (fadeStartMs <= positionMs) return null;
        if (fadeStartMs < windowEnd) windowEnd = fadeStartMs;
      }
      if (prevEnd > positionMs) {
        if (prevEnd < windowEnd) windowEnd = prevEnd;
      } else if (prevEnd > windowStart) {
        windowStart = prevEnd;
      }
    }
  }

  if (positionMs < windowStart || positionMs >= windowEnd || windowEnd <= windowStart) {
    return null;
  }
  return (startMs: windowStart, endMs: windowEnd);
}

LyricsTimingState resolveSyncedLyricsTiming(
  List<LyricsLine> lines,
  int positionMs,
) {
  final safePositionMs = positionMs < 0 ? 0 : positionMs;

  if (lines.isEmpty) {
    return const LyricsTimingState(
      activeIndex: -1,
      activeIndices: {},
      previousIndex: null,
      nextIndex: null,
      gapMs: 0,
      progressToNext: 0,
      fadeOutProgress: 0,
    );
  }

  final timingIndex = _getTimingIndex(lines);
  final lineEndTimes = timingIndex.lineEndTimes;

  Set<int> activeIndices = const <int>{};
  int? previousIndex;
  int? nextIndex;

  if (timingIndex.isSorted) {
    // Upper bound: first index where lines[i].startTimeMs > safePositionMs
    var lo = 0;
    var hi = lines.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].startTimeMs <= safePositionMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final ub = lo;
    previousIndex = ub > 0 ? ub - 1 : null;
    nextIndex = ub < lines.length ? ub : null;

    if (previousIndex != null) {
      List<int>? matches;
      for (var i = previousIndex; i >= 0; i--) {
        if (timingIndex.prefixMaxEnd[i] <= safePositionMs) {
          break;
        }
        if (safePositionMs < lineEndTimes[i]) {
          (matches ??= <int>[]).add(i);
        }
      }
      if (matches != null) {
        final set = <int>{};
        for (var k = matches.length - 1; k >= 0; k--) {
          set.add(matches[k]);
        }
        activeIndices = set;
      }
    }
  } else {
    Set<int>? matches;
    for (var i = 0; i < lines.length; i++) {
      final start = lines[i].startTimeMs;
      final end = lineEndTimes[i];
      if (start <= safePositionMs && safePositionMs < end) {
        (matches ??= <int>{}).add(i);
      }
      if (start <= safePositionMs) {
        previousIndex = i;
      } else {
        nextIndex ??= i;
      }
    }
    if (matches != null) {
      activeIndices = matches;
    }
  }

  if (previousIndex == null) {
    final nextStart = nextIndex == null ? 0 : lines[nextIndex].startTimeMs;
    final gapMs = nextStart < 0 ? 0 : nextStart;
    final progress = gapMs <= 0
        ? 0.0
        : (safePositionMs.clamp(0, gapMs) / gapMs);

    return LyricsTimingState(
      activeIndex: -1,
      activeIndices: const {},
      previousIndex: null,
      nextIndex: nextIndex,
      gapMs: gapMs,
      progressToNext: progress.clamp(0.0, 1.0),
      fadeOutProgress: 0.0,
    );
  }

  if (nextIndex == null) {
    final active = activeIndices.isNotEmpty
        ? activeIndices.last
        : (safePositionMs < lineEndTimes[previousIndex] ? previousIndex : -1);
    return LyricsTimingState(
      activeIndex: active,
      activeIndices: activeIndices,
      previousIndex: previousIndex,
      nextIndex: null,
      gapMs: 0,
      progressToNext: 1,
      fadeOutProgress: 1,
    );
  }

  final nextStart = lines[nextIndex].startTimeMs;
  final lineEndMs = lineEndTimes[previousIndex];

  final gapMs = (nextStart - lineEndMs).clamp(0, 1 << 31).toInt();
  final isPastLineEnd = safePositionMs >= lineEndMs;

  final progress = gapMs <= 0
      ? 1.0
      : ((safePositionMs - lineEndMs).clamp(0, gapMs) / gapMs).toDouble();

  final fadeWindowMs = gapMs <= 0 ? 0 : math.min(gapMs, kLyricsFadeOutWindowMs);
  final fadeStartMs = nextStart - fadeWindowMs;
  final fadeOutProgress = fadeWindowMs <= 0
      ? 0.0
      : ((safePositionMs - fadeStartMs).clamp(0, fadeWindowMs) / fadeWindowMs)
            .toDouble();

  final isLongGap = gapMs > kLyricsWaitingGapThresholdMs;
  final int activeIndex;
  if (activeIndices.isNotEmpty) {
    activeIndex = activeIndices.last;
  } else if (isLongGap && isPastLineEnd) {
    activeIndex = -1;
  } else {
    activeIndex = previousIndex;
  }

  return LyricsTimingState(
    activeIndex: activeIndex,
    activeIndices: activeIndices,
    previousIndex: previousIndex,
    nextIndex: nextIndex,
    gapMs: gapMs,
    progressToNext: progress.clamp(0.0, 1.0),
    fadeOutProgress: fadeOutProgress.clamp(0.0, 1.0),
  );
}

int _estimateLineActiveMs(String content, int availableSpanMs) {
  if (availableSpanMs <= 0) return 0;

  final trimmed = content.trim();
  if (trimmed.isEmpty) {
    return math.min(availableSpanMs, 650);
  }

  final charCount = trimmed.length;
  final wordCount = trimmed
      .split(_whitespaceRegex)
      .where((w) => w.isNotEmpty)
      .length;
  final punctuationCount = _punctuationRegex.allMatches(trimmed).length;

  final estimatedMs =
      520 + (charCount * 36) + (wordCount * 70) + (punctuationCount * 110);

  final lowerBound = math.min(availableSpanMs, 700);
  final upperBound = math.min(availableSpanMs, 8000);

  if (upperBound <= lowerBound) {
    return upperBound;
  }

  return estimatedMs.clamp(lowerBound, upperBound).toInt();
}
