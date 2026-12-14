// Copyright © 2026 wizeshi

import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/app_focus_service.dart';

/// Renders a single lyrics line with word/syllable-level fill animations (karaoke style)
/// based on the wisp Lyrics Format.
///
/// Dual-layer text rendering ensures zero layout shift while syllables fill continuously
/// from left to right at display VSYNC framerate via [LyricsLineFillClipper].
///
/// Falls back gracefully to discrete line highlighting when word timestamps are unavailable,
/// and plain text when unsynced.
class WordFillLyricsLine extends StatefulWidget {
  final LyricsLine line;
  final TextStyle? textStyle;
  final Color? activeColor;
  final Color? inactiveColor;

  /// Current position in milliseconds. If omitted, will be read from [positionMsListenable]
  /// or driven automatically by an internal VSYNC [Ticker].
  final int? positionMs;

  /// Optional listenable providing high-frequency position ticks.
  final ValueListenable<int>? positionMsListenable;

  /// Whether this line is considered active in the broader lyrics flow.
  /// If null, defaults to whether current playback position falls within line timing.
  final bool? isActive;

  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;
  final double? layoutWidth;

  /// Whether an internal VSYNC ticker should drive syllable filling when no external
  /// [positionMsListenable] is provided.
  final bool enableTicker;

  /// Whether the internal ticker should pause when the app/window is unfocused.
  final bool pauseWhenUnfocused;

  const WordFillLyricsLine({
    super.key,
    required this.line,
    this.textStyle,
    this.activeColor,
    this.inactiveColor,
    this.positionMs,
    this.positionMsListenable,
    this.isActive,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
    this.layoutWidth,
    this.enableTicker = true,
    this.pauseWhenUnfocused = true,
  });

  @override
  State<WordFillLyricsLine> createState() => _WordFillLyricsLineState();
}

class _WordFillLyricsLineState extends State<WordFillLyricsLine>
    with SingleTickerProviderStateMixin {
  late List<TextSelection> _wordRanges;
  ValueNotifier<int>? _internalPositionNotifier;
  Ticker? _ticker;
  PlaybackCoordinator? _coordinatorRef;
  LyricsCartridge? _lyricsCartridgeRef;
  WispAudioHandler? _audioHandlerRef;
  LyricsLineLayoutMetrics? _cachedLayoutMetrics;

  LyricsLineLayoutMetrics _getCachedLayout({
    required TextStyle style,
    required TextAlign textAlign,
    required TextScaler textScaler,
    required double maxWidth,
  }) {
    final existing = _cachedLayoutMetrics;
    if (existing != null &&
        existing.matches(
          lineContent: widget.line.content,
          words: widget.line.words,
          style: style,
          textAlign: textAlign,
          textScaler: textScaler,
          maxWidth: maxWidth,
        )) {
      return existing;
    }
    final computed = LyricsLineLayoutMetrics.compute(
      lineContent: widget.line.content,
      words: widget.line.words,
      wordRanges: _wordRanges,
      style: style,
      textAlign: textAlign,
      textScaler: textScaler,
      maxWidth: maxWidth,
    );
    _cachedLayoutMetrics = computed;
    return computed;
  }

  @override
  void initState() {
    super.initState();
    _initRanges();
    AppFocusService.instance.isFocused.addListener(_handleFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateCoordinatorListener();
    _syncTickerState();
  }

  @override
  void didUpdateWidget(WordFillLyricsLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line.content != widget.line.content ||
        oldWidget.line.words != widget.line.words) {
      _initRanges();
    }
    if (widget.positionMs != null &&
        widget.positionMs != oldWidget.positionMs &&
        _internalPositionNotifier != null) {
      _internalPositionNotifier!.value = widget.positionMs!;
    }
    _syncTickerState();
  }

  @override
  void dispose() {
    AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
    _coordinatorRef?.removeListener(_syncTickerState);
    _ticker?.dispose();
    _internalPositionNotifier?.dispose();
    super.dispose();
  }

  void _initRanges() {
    _cachedLayoutMetrics = null;
    if (widget.line.hasWordTiming) {
      _wordRanges = resolveWordRanges(widget.line.content, widget.line.words);
    } else {
      _wordRanges = const [];
    }
  }

  void _updateCoordinatorListener() {
    try {
      final coordinator = context.read<PlaybackCoordinator>();
      if (!identical(_coordinatorRef, coordinator)) {
        _coordinatorRef?.removeListener(_syncTickerState);
        _coordinatorRef = coordinator;
        _coordinatorRef?.addListener(_syncTickerState);
      }
    } catch (_) {
      // Coordinator may not be present in all test harnesses
    }
    try {
      _lyricsCartridgeRef = context.read<LyricsCartridge>();
    } catch (_) {
      _lyricsCartridgeRef = null;
    }
    try {
      _audioHandlerRef = context.read<WispAudioHandler>();
    } catch (_) {
      _audioHandlerRef = null;
    }
  }

  void _handleFocusChanged() {
    _syncTickerState();
  }

  bool get _needsInternalTicker =>
      widget.positionMsListenable == null && widget.enableTicker;

  void _syncTickerState() {
    if (!_needsInternalTicker) {
      _ticker?.stop();
      return;
    }

    _internalPositionNotifier ??= ValueNotifier<int>(widget.positionMs ?? 0);

    final isFocused =
        !widget.pauseWhenUnfocused || AppFocusService.instance.isFocused.value;
    final isPlaying = _coordinatorRef?.effectiveIsPlaying ?? true;

    if (!isPlaying && _coordinatorRef != null) {
      final basePosMs =
          _coordinatorRef!.effectiveInterpolatedPosition.inMilliseconds;
      final trackId = _audioHandlerRef?.currentTrack?.id;
      final delaySeconds = (trackId != null && _lyricsCartridgeRef != null)
          ? _lyricsCartridgeRef!.getDelaySecondsCached(trackId)
          : 0.0;
      final effectiveMs = math.max(0, basePosMs - (delaySeconds * 1000).round());
      if (_internalPositionNotifier!.value != effectiveMs) {
        _internalPositionNotifier!.value = effectiveMs;
      }
    }

    if (isFocused && isPlaying) {
      _ticker ??= createTicker(_onTick);
      if (!_ticker!.isActive) {
        _ticker!.start();
      }
    } else {
      _ticker?.stop();
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    if (widget.pauseWhenUnfocused && !AppFocusService.instance.isFocused.value) {
      return;
    }

    final coordinator = _coordinatorRef;
    if (coordinator == null || !coordinator.effectiveIsPlaying) {
      _ticker?.stop();
      return;
    }

    final basePosMs = coordinator.effectiveInterpolatedPosition.inMilliseconds;
    double delaySeconds = 0.0;
    final lyricsCartridge = _lyricsCartridgeRef;
    final trackId = _audioHandlerRef?.currentTrack?.id;
    if (lyricsCartridge != null && trackId != null) {
      delaySeconds = lyricsCartridge.getDelaySecondsCached(trackId);
    }

    final delayMs = (delaySeconds * 1000).round();
    final effectiveMs = math.max(0, basePosMs - delayMs);

    if (_internalPositionNotifier != null &&
        _internalPositionNotifier!.value != effectiveMs) {
      _internalPositionNotifier!.value = effectiveMs;
    }
  }

  @override
  Widget build(BuildContext context) {
    final defaultTextStyle = DefaultTextStyle.of(context).style;
    final effectiveBaseStyle = defaultTextStyle.merge(widget.textStyle);
    final textScaler = MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;

    final textAlign = widget.textAlign ??
        (widget.line.isRightSpeaker ? TextAlign.right : TextAlign.left);
    final alignment = widget.line.isRightSpeaker
        ? Alignment.centerRight
        : Alignment.centerLeft;

    final activeColor =
        widget.activeColor ??
        effectiveBaseStyle.color ??
        context.colors.textPrimary;
    final inactiveColor = widget.inactiveColor ??
        activeColor.withValues(alpha: (activeColor.a * 0.45).clamp(0.0, 1.0));

    final effectiveListenable = widget.positionMsListenable ?? _internalPositionNotifier;
    final effectiveSoftWrap = widget.softWrap ?? (widget.maxLines == 1 ? false : true);
    final effectiveOverflow = widget.overflow ?? (widget.maxLines != null ? TextOverflow.ellipsis : null);

    if (effectiveListenable != null && widget.line.hasWordTiming) {
      return RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layoutWidth = widget.layoutWidth ??
                (constraints.maxWidth.isFinite && constraints.maxWidth > 0
                    ? constraints.maxWidth
                    : null);
            final effectiveMaxW =
                (layoutWidth != null && layoutWidth.isFinite && layoutWidth > 0)
                    ? layoutWidth
                    : (constraints.maxWidth.isFinite &&
                              constraints.maxWidth > 0
                          ? constraints.maxWidth
                          : double.infinity);
            final cachedLayout = _getCachedLayout(
              style: effectiveBaseStyle,
              textAlign: textAlign,
              textScaler: textScaler,
              maxWidth: effectiveMaxW,
            );

            return Stack(
              alignment: alignment,
              children: [
                Text(
                  widget.line.content,
                  style: effectiveBaseStyle.copyWith(color: inactiveColor),
                  textAlign: textAlign,
                  maxLines: widget.maxLines,
                  overflow: effectiveOverflow,
                  softWrap: effectiveSoftWrap,
                ),
                ValueListenableBuilder<int>(
                  valueListenable: effectiveListenable,
                  builder: (context, positionMs, child) {
                    return ClipPath(
                      clipper: LyricsLineFillClipper(
                        lineContent: widget.line.content,
                        words: widget.line.words,
                        wordRanges: _wordRanges,
                        lineEndTimeMs: widget.line.endTimeMs,
                        style: effectiveBaseStyle,
                        textAlign: textAlign,
                        textScaler: textScaler,
                        layoutWidth: layoutWidth,
                        positionMs: positionMs,
                        cachedLayout: cachedLayout,
                      ),
                      child: child,
                    );
                  },
                  child: Text(
                    widget.line.content,
                    style: effectiveBaseStyle.copyWith(color: activeColor),
                    textAlign: textAlign,
                    maxLines: widget.maxLines,
                    overflow: effectiveOverflow,
                    softWrap: effectiveSoftWrap,
                  ),
                ),
              ],
            );
          },
        ),
      );
    }

    // Static position or line-level fallback
    final pos = widget.positionMs ?? _internalPositionNotifier?.value ?? 0;
    final hasWords = widget.line.hasWordTiming && _wordRanges.isNotEmpty;

    if (!hasWords) {
      if (widget.isActive == null && effectiveListenable != null) {
        return ValueListenableBuilder<int>(
          valueListenable: effectiveListenable,
          builder: (context, currentPos, _) {
            final isLineActive = currentPos >= widget.line.startTimeMs &&
                (widget.line.endTimeMs == null ||
                    currentPos < widget.line.endTimeMs!);
            return Text(
              widget.line.content,
              style: effectiveBaseStyle.copyWith(
                color: isLineActive ? activeColor : inactiveColor,
              ),
              textAlign: textAlign,
              maxLines: widget.maxLines,
              overflow: effectiveOverflow,
              softWrap: effectiveSoftWrap,
            );
          },
        );
      }

      final isLineActive = widget.isActive ??
          (widget.positionMs == null &&
                  widget.positionMsListenable == null &&
                  !widget.enableTicker
              ? true
              : (pos >= widget.line.startTimeMs &&
                  (widget.line.endTimeMs == null ||
                      pos < widget.line.endTimeMs!)));
      return Text(
        widget.line.content,
        style: effectiveBaseStyle.copyWith(
          color: isLineActive ? activeColor : inactiveColor,
        ),
        textAlign: textAlign,
        maxLines: widget.maxLines,
        overflow: effectiveOverflow,
        softWrap: effectiveSoftWrap,
      );
    }

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final layoutWidth = widget.layoutWidth ??
              (constraints.maxWidth.isFinite && constraints.maxWidth > 0
                  ? constraints.maxWidth
                  : null);
          final effectiveMaxW =
              (layoutWidth != null && layoutWidth.isFinite && layoutWidth > 0)
                  ? layoutWidth
                  : (constraints.maxWidth.isFinite &&
                            constraints.maxWidth > 0
                        ? constraints.maxWidth
                        : double.infinity);
          final cachedLayout = _getCachedLayout(
            style: effectiveBaseStyle,
            textAlign: textAlign,
            textScaler: textScaler,
            maxWidth: effectiveMaxW,
          );

          return Stack(
            alignment: alignment,
            children: [
              Text(
                widget.line.content,
                style: effectiveBaseStyle.copyWith(color: inactiveColor),
                textAlign: textAlign,
                maxLines: widget.maxLines,
                overflow: effectiveOverflow,
                softWrap: effectiveSoftWrap,
              ),
              ClipPath(
                clipper: LyricsLineFillClipper(
                  lineContent: widget.line.content,
                  words: widget.line.words,
                  wordRanges: _wordRanges,
                  lineEndTimeMs: widget.line.endTimeMs,
                  style: effectiveBaseStyle,
                  textAlign: textAlign,
                  textScaler: textScaler,
                  layoutWidth: layoutWidth,
                  positionMs: pos,
                  cachedLayout: cachedLayout,
                ),
                child: Text(
                  widget.line.content,
                  style: effectiveBaseStyle.copyWith(color: activeColor),
                  textAlign: textAlign,
                  maxLines: widget.maxLines,
                  overflow: effectiveOverflow,
                  softWrap: effectiveSoftWrap,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
