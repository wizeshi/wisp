// Copyright © 2026 wizeshi

import 'dart:ui';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';

import 'package:material_ui/material_ui.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_scroll_metrics.dart'
    show formatBackgroundVocalContent;
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/shared/widgets/lyrics/lyrics_shared_widgets.dart';
import 'package:wisp/shared/widgets/lyrics/word_fill_lyrics_line.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';


class LyricsLineItem extends StatefulWidget {
  final LyricsLine line;
  final int index;
  final bool isDesktop;
  final LyricsSyncMode syncMode;
  final Color backgroundColor;
  final WispAudioHandler player;
  final ValueListenable<LyricsFrame> frameListenable;
  final ValueListenable<int>? positionMsListenable;
  final Future<void> Function(Duration) onSeek;
  final VoidCallback? onLongPress;
  final bool pauseWhenUnfocused;
  final GlobalKey? contentKey;

  const LyricsLineItem({
    super.key,
    required this.line,
    required this.index,
    required this.isDesktop,
    required this.syncMode,
    required this.backgroundColor,
    required this.player,
    required this.frameListenable,
    this.positionMsListenable,
    required this.onSeek,
    this.onLongPress,
    this.pauseWhenUnfocused = true,
    this.contentKey,
  });

  @override
  State<LyricsLineItem> createState() => _LyricsLineItemState();
}

class _LyricsLineItemState extends State<LyricsLineItem> {
  bool _hovered = false;
  late List<List<TextSelection>> _bgWordRanges;
  late List<LyricsLine> _cachedBgLines;

  @override
  void initState() {
    super.initState();
    _initRanges();
  }

  @override
  void didUpdateWidget(LyricsLineItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line != widget.line) {
      _initRanges();
    }
  }

  String _formatBgContent(String content) =>
      formatBackgroundVocalContent(content);

  void _initRanges() {
    _bgWordRanges = widget.line.background
        .map((bg) => resolveWordRanges(_formatBgContent(bg.content), bg.words))
        .toList();
    _cachedBgLines = widget.line.background.map((bg) {
      final bgStart = bg.startTimeMs;
      int? resolvedBgEnd = bg.endTimeMs;
      if (resolvedBgEnd == null && bg.words.isNotEmpty) {
        final lastWord = bg.words.last;
        resolvedBgEnd = lastWord.endTimeMs ?? (lastWord.startTimeMs + 800);
      }
      resolvedBgEnd ??= (widget.line.endTimeMs ?? (bgStart + 2000));
      return LyricsLine(
        content: _formatBgContent(bg.content),
        startTimeMs: bgStart,
        endTimeMs: resolvedBgEnd,
        words: bg.words,
        speaker: widget.line.speaker,
      );
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LyricsFrame>(
      valueListenable: widget.frameListenable,
      builder: (context, frame, child) {
        final timing = frame.timing;
        final isSynced = widget.syncMode != LyricsSyncMode.unsynced;
        final isLineActive = !isSynced ||
            (frame.activeIndices.contains(widget.index) ||
                frame.activeIndex == widget.index);

        var opacity = 1.0;
        if (isSynced &&
            (frame.activeIndices.isNotEmpty || frame.activeIndex >= 0)) {
          if (isLineActive) {
            opacity = 1.0;
          } else {
            final minActive = frame.activeIndices.isNotEmpty
                ? frame.activeIndices.reduce(math.min)
                : frame.activeIndex;
            final maxActive = frame.activeIndices.isNotEmpty
                ? frame.activeIndices.reduce(math.max)
                : frame.activeIndex;

            if (widget.index < minActive) {
              final pastDistance = minActive - widget.index;
              opacity = (0.45 - (pastDistance * 0.07)).clamp(0.2, 0.45);
            } else if (widget.index > maxActive) {
              final futureDistance = widget.index - maxActive;
              opacity = (0.75 - (futureDistance * 0.05)).clamp(0.45, 0.75);
            }
          }
        }
        if (isSynced &&
            timing != null &&
            !isLineActive &&
            timing.shouldFadePreviousLine &&
            timing.previousIndex == widget.index &&
            timing.nextIndex != null) {
          opacity = lerpDouble(1.0, 0.5, timing.fadeOutProgress)!;
        }
        final isActiveLine = isLineActive &&
            !(timing != null &&
                timing.shouldFadePreviousLine &&
                timing.fadeOutProgress > 0 &&
                timing.previousIndex == widget.index);
        final ink =
            ThemeData.estimateBrightnessForColor(widget.backgroundColor) ==
                Brightness.dark
            ? Colors.white
            : const Color(0xFF141416);
        final inactiveColor =
            Color.lerp(ink, widget.backgroundColor, 0.58) ??
            ink.withValues(alpha: 0.6);
        final baseColor = isActiveLine ? ink : inactiveColor;
        final baseStyle = TextStyle(
          color: baseColor.withValues(
            alpha: (baseColor.a * opacity).clamp(0.0, 1.0),
          ),
          fontSize: widget.isDesktop ? 42.0 : 26.0,
          letterSpacing: widget.isDesktop ? -1.5 : -0.3,
          fontWeight: widget.isDesktop ? FontWeight.w700 : FontWeight.w800,
          height: widget.isDesktop ? 1.4 : 1.1,
          decoration: _hovered ? TextDecoration.underline : TextDecoration.none,
          decorationColor: ink.withValues(
            alpha: (0.7 * opacity).clamp(0.0, 1.0),
          ),
        );
        final activeWordColor = ink.withValues(alpha: opacity);
        final inactiveWordColor = isActiveLine
            ? ink.withValues(alpha: 0.45 * opacity)
            : inactiveColor.withValues(
                alpha: (inactiveColor.a * opacity).clamp(0.0, 1.0),
              );

        final defaultTextStyle = DefaultTextStyle.of(context).style;
        final effectiveBaseStyle = defaultTextStyle.merge(baseStyle);

        final isRight = widget.line.isRightSpeaker;
        final textAlign = isRight ? TextAlign.right : TextAlign.left;
        final alignment = isRight ? Alignment.centerRight : Alignment.centerLeft;

        Widget textContent;
        if (isActiveLine &&
            widget.syncMode == LyricsSyncMode.word &&
            widget.line.hasWordTiming) {
          textContent = WordFillLyricsLine(
            line: widget.line,
            positionMs:
                widget.positionMsListenable == null ? frame.positionMs : null,
            positionMsListenable: widget.positionMsListenable,
            textStyle: effectiveBaseStyle,
            activeColor: activeWordColor,
            inactiveColor: inactiveWordColor,
            textAlign: textAlign,
            enableTicker: false,
            pauseWhenUnfocused: widget.pauseWhenUnfocused,
          );
        } else {
          textContent = Text(
            widget.line.content,
            style: effectiveBaseStyle,
            textAlign: textAlign,
          );
        }

        final backgroundContent = widget.line.hasBackground
            ? LyricsBackgroundVocals(
                line: widget.line,
                bgWordRanges: _bgWordRanges,
                cachedBgLines: _cachedBgLines,
                formatContent: _formatBgContent,
                isSynced: isSynced,
                isLineActive: isLineActive,
                positionMs: frame.positionMs,
                positionMsListenable: widget.positionMsListenable,
                baseOpacity: opacity,
                effectiveBaseStyle: effectiveBaseStyle,
                fontSize: effectiveBaseStyle.fontSize ?? 24,
                activeColor: ink,
                inactiveColor: inactiveColor,
                isRight: isRight,
                textAlign: textAlign,
                topSpacing: 3,
                pauseWhenUnfocused: widget.pauseWhenUnfocused,
              )
            : null;

        final canSeek = widget.line.startTimeMs > 0;

        final lineWidget = Padding(
          key: widget.contentKey,
          padding: EdgeInsets.symmetric(vertical: widget.isDesktop ? 8 : 12),
          child: Align(
            alignment: alignment,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                mouseCursor: canSeek ? SystemMouseCursors.click : MouseCursor.defer,
                onHover: widget.isDesktop
                    ? (hovering) => setState(() => _hovered = hovering)
                    : null,
                onTap: canSeek
                    ? () => widget.onSeek(
                        Duration(
                          milliseconds: widget.line.startTimeMs + frame.delayMs,
                        ),
                      )
                    : null,
                onLongPress: widget.onLongPress,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: isRight
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.start,
                    children: [
                      textContent,
                      ?backgroundContent,
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        final showWaitingDots = isSynced &&
            timing != null &&
            timing.showWaitingDots &&
            timing.nextIndex == widget.index;

        if (!showWaitingDots) {
          return lineWidget;
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              isRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            _buildWaitingDots(
              progress: timing.progressToNext,
              isDesktop: widget.isDesktop,
              isRight: isRight,
            ),
            lineWidget,
          ],
        );
      },
    );
  }

  Widget _buildWaitingDots({
    required double progress,
    required bool isDesktop,
    required bool isRight,
  }) {
    final dotColor =
        ThemeData.estimateBrightnessForColor(widget.backgroundColor) ==
            Brightness.dark
        ? Colors.white
        : const Color(0xFF141416);
    return LyricsWaitingDots(
      progress: progress,
      color: dotColor,
      isRight: isRight,
      dotSize: isDesktop ? 12.0 : 10.0,
      minOpacity: 0.24,
      verticalPadding: 18,
    );
  }
}

