// Copyright © 2026 wizeshi

library;

import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/shared/widgets/lyrics/word_fill_lyrics_line.dart';

/// Shared waiting-dots indicator shown during instrumental/lead-in gaps.
class LyricsWaitingDots extends StatelessWidget {
  final double progress;
  final Color color;
  final bool isRight;
  final double dotSize;
  final double minOpacity;
  final double verticalPadding;

  const LyricsWaitingDots({
    super.key,
    required this.progress,
    required this.color,
    required this.isRight,
    this.dotSize = 12.0,
    this.minOpacity = 0.24,
    this.verticalPadding = 18.0,
  });

  @override
  Widget build(BuildContext context) {
    final dots = List<Widget>.generate(3, (index) {
      final start = index / 3;
      final end = (index + 1) / 3;
      final localProgress =
          ((progress - start) / (end - start)).clamp(0.0, 1.0);
      final opacity = lerpDouble(minOpacity, 1.0, localProgress)!;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7),
        child: Container(
          width: dotSize,
          height: dotSize,
          decoration: BoxDecoration(
            color: color.withValues(alpha: opacity),
            shape: BoxShape.circle,
          ),
        ),
      );
    });

    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: verticalPadding),
        child: Align(
          alignment: isRight ? Alignment.centerRight : Alignment.centerLeft,
          child: Row(mainAxisSize: MainAxisSize.min, children: dots),
        ),
      ),
    );
  }
}

/// Renders synchronized background vocal phrases under a primary lyrics line.
class LyricsBackgroundVocals extends StatelessWidget {
  final LyricsLine line;
  final List<List<TextSelection>> bgWordRanges;
  final List<LyricsLine>? cachedBgLines;
  final String Function(String content) formatContent;
  final bool isSynced;
  final bool isLineActive;
  final int positionMs;
  final ValueListenable<int>? positionMsListenable;
  final double baseOpacity;
  final TextStyle effectiveBaseStyle;
  final double fontSize;
  final Color activeColor;
  final Color inactiveColor;
  final bool isRight;
  final TextAlign textAlign;
  final double topSpacing;
  final bool pauseWhenUnfocused;

  const LyricsBackgroundVocals({
    super.key,
    required this.line,
    required this.bgWordRanges,
    this.cachedBgLines,
    required this.formatContent,
    required this.isSynced,
    required this.isLineActive,
    required this.positionMs,
    this.positionMsListenable,
    required this.baseOpacity,
    required this.effectiveBaseStyle,
    required this.fontSize,
    required this.activeColor,
    required this.inactiveColor,
    required this.isRight,
    required this.textAlign,
    this.topSpacing = 3.0,
    required this.pauseWhenUnfocused,
  });

  @override
  Widget build(BuildContext context) {
    if (!line.hasBackground) return const SizedBox.shrink();

    final bgWidgets = <Widget>[];
    final baseBgFontSize = fontSize * 0.72;

    for (var bIdx = 0; bIdx < line.background.length; bIdx++) {
      final bg = line.background[bIdx];
      final bgRanges = bIdx < bgWordRanges.length
          ? bgWordRanges[bIdx]
          : const <TextSelection>[];
      final bgFormattedText = formatContent(bg.content);

      final bgStart = bg.startTimeMs;
      int? resolvedBgEnd = bg.endTimeMs;
      if (resolvedBgEnd == null && bg.words.isNotEmpty) {
        final lastWord = bg.words.last;
        resolvedBgEnd = lastWord.endTimeMs ?? (lastWord.startTimeMs + 800);
      }
      resolvedBgEnd ??= (line.endTimeMs ?? (bgStart + 2000));

      final isBgActive =
          isSynced &&
          isLineActive &&
          positionMs >= bgStart &&
          positionMs < resolvedBgEnd;
      final isBgPast =
          isSynced &&
          (positionMs >= resolvedBgEnd ||
              (!isLineActive && positionMs >= bgStart));
      final isBgUpcoming = isSynced && positionMs < bgStart;

      var bgOpacity = baseOpacity;
      if (isSynced) {
        if (isBgActive) {
          bgOpacity = 1.0;
        } else if (isBgPast) {
          bgOpacity = (baseOpacity * 0.65).clamp(0.2, 0.7);
        } else if (isBgUpcoming) {
          bgOpacity = (baseOpacity * 0.35).clamp(0.1, 0.4);
        }
      }

      final bgBaseStyle = effectiveBaseStyle.copyWith(
        fontSize: baseBgFontSize,
        fontStyle: FontStyle.italic,
        color: (isBgActive ? activeColor : inactiveColor).withValues(
          alpha: (isBgActive ? bgOpacity : (inactiveColor.a * bgOpacity)).clamp(
            0.0,
            1.0,
          ),
        ),
      );

      final Widget phraseWidget;
      if (isBgActive && bg.hasWordTiming && bgRanges.isNotEmpty) {
        final bgLine = (cachedBgLines != null && bIdx < cachedBgLines!.length)
            ? cachedBgLines![bIdx]
            : LyricsLine(
                content: bgFormattedText,
                startTimeMs: bgStart,
                endTimeMs: resolvedBgEnd,
                words: bg.words,
                speaker: line.speaker,
              );
        phraseWidget = WordFillLyricsLine(
          line: bgLine,
          positionMs: positionMsListenable == null ? positionMs : null,
          positionMsListenable: positionMsListenable,
          textStyle: bgBaseStyle,
          activeColor: activeColor.withValues(alpha: bgOpacity),
          inactiveColor: activeColor.withValues(alpha: 0.45 * bgOpacity),
          textAlign: textAlign,
          enableTicker: false,
          pauseWhenUnfocused: pauseWhenUnfocused,
        );
      } else {
        phraseWidget = Text(
          bgFormattedText,
          style: bgBaseStyle,
          textAlign: textAlign,
        );
      }

      bgWidgets.add(
        Padding(
          padding: EdgeInsets.only(top: topSpacing),
          child: phraseWidget,
        ),
      );
    }

    if (bgWidgets.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          isRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: bgWidgets,
    );
  }
}

/// Parses markdown `[label](url)` links in lyrics attribution text and manages
/// recognizer disposal automatically.
class LyricsAttributionText extends StatefulWidget {
  final String text;
  final TextStyle baseStyle;
  final TextStyle linkStyle;

  const LyricsAttributionText({
    super.key,
    required this.text,
    required this.baseStyle,
    required this.linkStyle,
  });

  @override
  State<LyricsAttributionText> createState() => _LyricsAttributionTextState();
}

class _LyricsAttributionTextState extends State<LyricsAttributionText> {
  static final RegExp _linkRegex = RegExp(
    r'\[([^\]]+)\]\((https?://[^\)]+)\)',
  );

  final List<TapGestureRecognizer> _recognizers = [];
  List<InlineSpan> _spans = const [];

  @override
  void initState() {
    super.initState();
    _rebuildSpans();
  }

  @override
  void didUpdateWidget(covariant LyricsAttributionText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.baseStyle != widget.baseStyle ||
        oldWidget.linkStyle != widget.linkStyle) {
      _rebuildSpans();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  void _rebuildSpans() {
    _disposeRecognizers();
    final spans = <InlineSpan>[];
    var lastMatchEnd = 0;

    for (final match in _linkRegex.allMatches(widget.text)) {
      if (match.start > lastMatchEnd) {
        spans.add(
          TextSpan(
            text: widget.text.substring(lastMatchEnd, match.start),
            style: widget.baseStyle,
          ),
        );
      }
      final linkText = match.group(1) ?? '';
      final linkUrl = match.group(2) ?? '';
      final recognizer = TapGestureRecognizer()
        ..onTap = () async {
          final uri = Uri.tryParse(linkUrl);
          if (uri != null && await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        };
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: linkText,
          style: widget.linkStyle,
          recognizer: recognizer,
        ),
      );
      lastMatchEnd = match.end;
    }

    if (lastMatchEnd < widget.text.length) {
      spans.add(
        TextSpan(
          text: widget.text.substring(lastMatchEnd),
          style: widget.baseStyle,
        ),
      );
    }

    _spans = spans;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(TextSpan(children: _spans), textAlign: TextAlign.left);
  }
}
