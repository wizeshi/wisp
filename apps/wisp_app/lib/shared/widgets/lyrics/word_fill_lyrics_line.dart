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
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';

/// Renders a single lyrics line with word/syllable-level fill animations (karaoke style)
/// based on the wisp Lyrics Format.
///
/// Dual-layer text rendering ensures zero layout shift while syllables fill continuously
/// from left to right via [LyricsLineFillClipper] driven directly by a [Listenable]
/// (zero per-frame widget tree churn). Respects [ThrottledAnimationClock] when
/// animation throttling is enabled.
class WordFillLyricsLine extends StatefulWidget {
  final LyricsLine line;
  final TextStyle? textStyle;
  final Color? activeColor;
  final Color? inactiveColor;

  /// Current position in milliseconds. If omitted, will be read from [positionMsListenable]
  /// or driven automatically by an internal [Ticker] / [ThrottledAnimationClock].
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

  /// Whether an internal ticker should drive syllable filling when no external
  /// [positionMsListenable] is provided.
  final bool enableTicker;

  /// Whether the internal ticker should pause/throttle when the app/window is unfocused.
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

/// Filters a source position listenable so [LyricsLineFillClipper] only re-clips
/// when playback position is within the line's active `[startMs, endMs]` window
/// (plus one edge transition when entering/exiting the window).
class _WindowedPositionNotifier extends ValueNotifier<int> {
  _WindowedPositionNotifier(super.value);

  int _startMs = 0;
  int _endMs = 0;
  bool _hasBounds = false;
  bool _discreteOnly = false;
  int _lastEdgeState = -2; // -1 = before, 0 = inside, 1 = after

  LyricsLineLayoutMetrics? _pixelLayout;
  List<LyricsWord>? _pixelWords;
  int? _pixelLineEndMs;
  double _pixelWidth = 0.0;
  double _pixelHeight = 0.0;
  double _pixelDpr = 1.0;
  (int, int, bool, bool)? _lastQuantized;

  void configureBounds(int startMs, int endMs, {bool discreteOnly = false}) {
    if (_hasBounds &&
        _startMs == startMs &&
        _endMs == endMs &&
        _discreteOnly == discreteOnly) {
      return;
    }
    _startMs = startMs;
    _endMs = endMs;
    _discreteOnly = discreteOnly;
    _hasBounds = true;
    _lastEdgeState = -2;
    _lastQuantized = null;
  }

  void configurePixelFilter({
    required LyricsLineLayoutMetrics layout,
    required List<LyricsWord> words,
    required int? lineEndTimeMs,
    required double width,
    required double height,
    required double devicePixelRatio,
  }) {
    if (identical(_pixelLayout, layout) &&
        identical(_pixelWords, words) &&
        _pixelLineEndMs == lineEndTimeMs &&
        (_pixelWidth - width).abs() < 0.5 &&
        (_pixelHeight - height).abs() < 0.5 &&
        _pixelDpr == devicePixelRatio) {
      return;
    }
    _pixelLayout = layout;
    _pixelWords = words;
    _pixelLineEndMs = lineEndTimeMs;
    _pixelWidth = width;
    _pixelHeight = height;
    _pixelDpr = devicePixelRatio > 0 ? devicePixelRatio : 1.0;
    _lastQuantized = null;
  }

  void updatePosition(int ms) {
    if (!_hasBounds) {
      value = ms;
      return;
    }
    final int state = ms < _startMs ? -1 : (ms >= _endMs ? 1 : 0);
    if ((state != 0 || _discreteOnly) && state == _lastEdgeState) {
      return;
    }
    if (state == 0 && !_discreteOnly) {
      final layout = _pixelLayout;
      final words = _pixelWords;
      if (layout != null && words != null && _pixelWidth > 0) {
        final geom = LyricsLineFillClipper.computeFillGeometry(
          words: words,
          lineEndTimeMs: _pixelLineEndMs,
          positionMs: ms,
          layout: layout,
          width: _pixelWidth,
          height: _pixelHeight,
        );
        final key = (
          geom.activeLineIdx,
          (geom.fillX * _pixelDpr).round(),
          geom.fullReveal,
          geom.empty,
        );
        if (state == _lastEdgeState && key == _lastQuantized) {
          return;
        }
        _lastQuantized = key;
      } else {
        _lastQuantized = null;
      }
    } else {
      _lastQuantized = null;
    }
    _lastEdgeState = state;
    value = ms;
  }
}

class _WordFillLyricsLineState extends State<WordFillLyricsLine>
    with SingleTickerProviderStateMixin {
  late List<TextSelection> _wordRanges;
  late final _WindowedPositionNotifier _windowedNotifier =
      _WindowedPositionNotifier(widget.positionMs ?? 0);
  ValueListenable<int>? _attachedExternalListenable;
  Ticker? _ticker;
  bool _listeningToClock = false;
  PlaybackCoordinator? _coordinatorRef;
  LyricsCartridge? _lyricsCartridgeRef;
  WispAudioHandler? _audioHandlerRef;
  PreferencesProvider? _prefsRef;
  LyricsLineLayoutMetrics? _cachedLayoutMetrics;

  int get _effectiveLineEndMs {
    final line = widget.line;
    if (line.endTimeMs != null && line.endTimeMs! > line.startTimeMs) {
      if (line.hasWordTiming && line.words.isNotEmpty) {
        final lastEnd =
            line.words.last.endTimeMs ?? (line.words.last.startTimeMs + 800);
        return math.max(line.endTimeMs!, lastEnd);
      }
      return line.endTimeMs!;
    }
    if (line.hasWordTiming && line.words.isNotEmpty) {
      final last = line.words.last;
      return last.endTimeMs ?? (last.startTimeMs + 800);
    }
    return line.startTimeMs + 800;
  }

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
    _attachExternalListenable();
    AppFocusService.instance.isFocused.addListener(_handleFocusChanged);
  }

  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _updateRefs();
    _syncTickerState();
  }

  @override
  void didUpdateWidget(WordFillLyricsLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line.content != widget.line.content ||
        oldWidget.line.words != widget.line.words ||
        oldWidget.line.startTimeMs != widget.line.startTimeMs ||
        oldWidget.line.endTimeMs != widget.line.endTimeMs) {
      _initRanges();
    }
    if (!identical(
      oldWidget.positionMsListenable,
      widget.positionMsListenable,
    )) {
      _attachExternalListenable();
    }
    if (widget.positionMs != null && widget.positionMs != oldWidget.positionMs) {
      _windowedNotifier.updatePosition(widget.positionMs!);
    }
    _syncTickerState();
  }

  @override
  void dispose() {
    AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
    _coordinatorRef?.removeListener(_syncTickerState);
    _prefsRef?.removeListener(_syncTickerState);
    _detachExternalListenable();
    _detachClock();
    _ticker?.dispose();
    _windowedNotifier.dispose();
    super.dispose();
  }

  void _initRanges() {
    _cachedLayoutMetrics = null;
    if (widget.line.hasWordTiming) {
      _wordRanges = resolveWordRanges(widget.line.content, widget.line.words);
      final firstStart = widget.line.words.isNotEmpty
          ? math.min(widget.line.startTimeMs, widget.line.words.first.startTimeMs)
          : widget.line.startTimeMs;
      _windowedNotifier.configureBounds(
        firstStart,
        _effectiveLineEndMs,
        discreteOnly: false,
      );
    } else {
      _wordRanges = const [];
      _windowedNotifier.configureBounds(
        widget.line.startTimeMs,
        _effectiveLineEndMs,
        discreteOnly: true,
      );
    }
  }

  void _attachExternalListenable() {
    _detachExternalListenable();
    final ext = widget.positionMsListenable;
    if (ext != null) {
      _attachedExternalListenable = ext;
      _windowedNotifier.updatePosition(ext.value);
      ext.addListener(_onExternalPositionChanged);
    }
  }

  void _detachExternalListenable() {
    _attachedExternalListenable?.removeListener(_onExternalPositionChanged);
    _attachedExternalListenable = null;
  }

  void _onExternalPositionChanged() {
    final ext = _attachedExternalListenable;
    if (ext != null) {
      _windowedNotifier.updatePosition(ext.value);
    }
  }

  void _updateRefs() {
    try {
      final coordinator = context.read<PlaybackCoordinator>();
      if (!identical(_coordinatorRef, coordinator)) {
        _coordinatorRef?.removeListener(_syncTickerState);
        _coordinatorRef = coordinator;
        _coordinatorRef?.addListener(_syncTickerState);
      }
    } catch (_) {}
    try {
      final prefs = context.read<PreferencesProvider>();
      if (!identical(_prefsRef, prefs)) {
        _prefsRef?.removeListener(_syncTickerState);
        _prefsRef = prefs;
        _prefsRef?.addListener(_syncTickerState);
      }
    } catch (_) {}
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

  bool get _shouldThrottle {
    final prefs = _prefsRef;
    if (prefs == null) return false;
    final focused = AppFocusService.instance.isFocused.value;
    if (focused) {
      return prefs.throttleFocusedPlaybackAnimations;
    }
    return widget.pauseWhenUnfocused &&
        prefs.backgroundWidgetBehavior == BackgroundWidgetBehavior.throttle;
  }

  bool get _shouldFreezeForFocus {
    if (!widget.pauseWhenUnfocused) return false;
    if (AppFocusService.instance.isFocused.value) return false;
    final prefs = _prefsRef;
    if (prefs == null) return true;
    return prefs.backgroundWidgetBehavior == BackgroundWidgetBehavior.pause;
  }

  void _attachClock() {
    if (_listeningToClock) return;
    _listeningToClock = true;
    ThrottledAnimationClock.instance.addListener(_onClockTick);
  }

  void _detachClock() {
    if (!_listeningToClock) return;
    _listeningToClock = false;
    ThrottledAnimationClock.instance.removeListener(_onClockTick);
  }

  void _syncTickerState() {
    if (!_needsInternalTicker) {
      _ticker?.stop();
      _detachClock();
      return;
    }

    final isPlaying = _coordinatorRef?.effectiveIsPlaying ?? true;

    if (!isPlaying && _coordinatorRef != null) {
      final basePosMs =
          _coordinatorRef!.effectiveInterpolatedPosition.inMilliseconds;
      final trackId = _audioHandlerRef?.currentTrack?.id;
      final delaySeconds = (trackId != null && _lyricsCartridgeRef != null)
          ? _lyricsCartridgeRef!.getDelaySecondsCached(trackId)
          : 0.0;
      final effectiveMs = math.max(0, basePosMs - (delaySeconds * 1000).round());
      _windowedNotifier.updatePosition(effectiveMs);
    }

    if (_tickerEnabled && !_shouldFreezeForFocus && isPlaying) {
      if (_shouldThrottle) {
        _ticker?.stop();
        _attachClock();
      } else {
        _detachClock();
        _ticker ??= createTicker(_onTick);
        if (!_ticker!.isActive) {
          _ticker!.start();
        }
      }
    } else {
      _ticker?.stop();
      _detachClock();
    }
  }

  void _onClockTick() {
    if (!mounted) return;
    if (!_tickerEnabled || _shouldFreezeForFocus) {
      _detachClock();
      return;
    }
    _sampleCoordinatorPosition();
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    if (_shouldFreezeForFocus) {
      _ticker?.stop();
      return;
    }
    _sampleCoordinatorPosition();
  }

  void _sampleCoordinatorPosition() {
    final coordinator = _coordinatorRef;
    if (coordinator == null || !coordinator.effectiveIsPlaying) {
      _ticker?.stop();
      _detachClock();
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
    _windowedNotifier.updatePosition(effectiveMs);
  }

  @override
  Widget build(BuildContext context) {
    final defaultTextStyle = DefaultTextStyle.of(context).style;
    final effectiveBaseStyle = defaultTextStyle.merge(widget.textStyle);
    final textScaler =
        MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;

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

    final hasLiveListenable =
        widget.positionMsListenable != null || _needsInternalTicker;
    final effectiveSoftWrap =
        widget.softWrap ?? (widget.maxLines == 1 ? false : true);
    final effectiveOverflow = widget.overflow ??
        (widget.maxLines != null ? TextOverflow.ellipsis : null);

    if (hasLiveListenable && widget.line.hasWordTiming) {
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
            final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
            final layoutHeight = cachedLayout.lineBottoms.isNotEmpty
                ? cachedLayout.lineBottoms.last
                : 0.0;
            _windowedNotifier.configurePixelFilter(
              layout: cachedLayout,
              words: widget.line.words,
              lineEndTimeMs: widget.line.endTimeMs,
              width: effectiveMaxW.isFinite ? effectiveMaxW : 0.0,
              height: layoutHeight,
              devicePixelRatio: dpr,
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
                  clipBehavior: Clip.hardEdge,
                  clipper: LyricsLineFillClipper(
                    lineContent: widget.line.content,
                    words: widget.line.words,
                    wordRanges: _wordRanges,
                    lineEndTimeMs: widget.line.endTimeMs,
                    style: effectiveBaseStyle,
                    textAlign: textAlign,
                    textScaler: textScaler,
                    layoutWidth: layoutWidth,
                    positionMsListenable: _windowedNotifier,
                    cachedLayout: cachedLayout,
                    reclip: _windowedNotifier,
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

    // Static position or line-level fallback
    final pos = widget.positionMs ?? _windowedNotifier.value;
    final hasWords = widget.line.hasWordTiming && _wordRanges.isNotEmpty;

    if (!hasWords) {
      if (widget.isActive == null && hasLiveListenable) {
        return RepaintBoundary(
          child: ValueListenableBuilder<int>(
            valueListenable: _windowedNotifier,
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
          ),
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
                clipBehavior: Clip.hardEdge,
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
