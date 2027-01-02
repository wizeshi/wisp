// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io' show File;
import 'dart:ui' show ImageFilter;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/lyrics/lyrics_scroll_metrics.dart';
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';
import 'package:wisp/shared/widgets/display/focus_freeze_builder.dart';
import 'package:wisp/shared/widgets/display/sliding_track_background.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/lyrics/lyrics_shared_widgets.dart';
import 'package:wisp/features/playback/widgets/lyrics_share/lyrics_share_dialog.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_slider.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import '_lyrics_line_item.dart';

class LyricsView extends StatefulWidget {
  final bool hideHeader;
  final bool transparentBackground;

  const LyricsView({
    super.key,
    this.hideHeader = false,
    this.transparentBackground = false,
  });

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listKey = GlobalKey();
  final LyricsScrollLayoutEstimator _scrollEstimator =
      LyricsScrollLayoutEstimator();
  int _scrollGeneration = 0;
  final TextEditingController _delayController = TextEditingController(
    text: '0.0',
  );

  List<GlobalKey> _lineKeys = [];
  List<ValueNotifier<LyricsFrame>> _lineTimingNotifiers = [];

  LyricsSyncMode _syncMode = LyricsSyncMode.word;
  final ValueNotifier<bool> _autoScrollEnabledNotifier =
      ValueNotifier<bool>(true);
  bool get _autoScrollEnabled => _autoScrollEnabledNotifier.value;
  set _autoScrollEnabled(bool value) => _autoScrollEnabledNotifier.value = value;
  bool _wasAutoScrollEnabledBeforeUnfocus = true;
  int _currentLineIndex = -1;
  int _lastAutoScrollIndex = -1;
  Set<int> _currentActiveIndices = {};
  LyricsTimingState? _timingState;
  int? _previousWaitingDotsIndex;
  bool _userInteracting = false;
  int _programmaticScrollDepth = 0;
  Timer? _resumeAutoScrollTimer;

  String? _trackId;
  double _lyricsDelaySeconds = 0.0;
  Ticker? _positionTicker;
  bool _listeningToClock = false;
  LyricsResult? _activeLyrics;
  WispAudioHandler? _playerRef;
  PlaybackCoordinator? _coordinatorRef;
  int _lastPausedPositionMs = -1;

  bool _syncedLyricsAvailable = true;
  bool _didInitialCenter = false;
  bool _initialCenterScheduled = false;
  int _pendingInitialCenterIndex = -1;
  double _lastViewportWidth = 0.0;
  double _lastViewportHeight = 0.0;
  double _lastHorizontalPadding = 0.0;
  double _lastEdgeCenterPadding = 0.0;
  String? _delaySyncTrackId;
  double? _delaySyncValue;

  bool _freezeWhenUnfocused = false;
  BackgroundWidgetBehavior _backgroundBehavior = BackgroundWidgetBehavior.pause;
  bool _throttleFocused = false;
  int? _lastNotifiedDelayMs;
  double _lastNotifiedFadeOut = -1.0;
  double _lastNotifiedWaitingProgress = -1.0;
  int _lastBgActiveMask = 0;
  LyricsResult? _timingWindowLyrics;
  int? _timingWindowDelayMs;
  int _timingWindowStartMs = 0;
  int _timingWindowEndMs = -1;
  int? _timingWindowFocusIndex;
  final ValueNotifier<int> _effectivePositionMsNotifier = ValueNotifier<int>(0);

  static const Duration _lineScrollDuration = Duration(milliseconds: 620);

  bool get _isMobile => isMobilePlatform;
  bool get _isDesktop => isDesktopPlatform;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    AppFocusService.instance.isFocused.addListener(_handleFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (tickerEnabled != _tickerEnabled) {
      _tickerEnabled = tickerEnabled;
      _syncPositionTickerState();
    }
    try {
      final coordinator = context.read<PlaybackCoordinator>();
      if (!identical(_coordinatorRef, coordinator)) {
        _coordinatorRef?.removeListener(_handleCoordinatorChanged);
        _coordinatorRef = coordinator;
        _coordinatorRef?.addListener(_handleCoordinatorChanged);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _resumeAutoScrollTimer?.cancel();
    AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
    _coordinatorRef?.removeListener(_handleCoordinatorChanged);
    _detachClock();
    _positionTicker?.dispose();
    _scrollController.dispose();
    _autoScrollEnabledNotifier.dispose();
    _effectivePositionMsNotifier.dispose();
    _clearLineAllocations();
    _delayController.dispose();
    super.dispose();
  }

  void _clearLineAllocations() {
    for (final notifier in _lineTimingNotifiers) {
      notifier.dispose();
    }
    _lineTimingNotifiers = [];
    _lineKeys = [];
  }

  bool _tickerEnabled = true;

  bool get _shouldRunPositionTicker {
    if (!_tickerEnabled) return false;
    final lyrics = _activeLyrics;
    if (_playerRef == null ||
        lyrics == null ||
        lyrics.syncMode == LyricsSyncMode.unsynced) {
      return false;
    }
    final isPlaying =
        _coordinatorRef?.effectiveIsPlaying ?? _playerRef?.isPlaying ?? false;
    if (!isPlaying) return false;
    if (_freezeWhenUnfocused &&
        _backgroundBehavior == BackgroundWidgetBehavior.pause &&
        !AppFocusService.instance.isFocused.value) {
      return false;
    }
    return true;
  }

  bool get _shouldThrottleClock {
    if (AppFocusService.instance.isFocused.value) {
      return _throttleFocused;
    }
    return _freezeWhenUnfocused &&
        _backgroundBehavior == BackgroundWidgetBehavior.throttle;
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

  void _onClockTick() {
    if (!mounted) return;
    if (!_shouldRunPositionTicker) {
      _detachClock();
      return;
    }
    final lyrics = _activeLyrics;
    if (lyrics == null) return;
    final positionMs = _effectivePositionMs();
    _updateCurrentLine(lyrics, positionMs);
  }

  void _handleCoordinatorChanged() {
    if (!mounted) return;
    _syncPositionTickerState();
    final isPlaying =
        _coordinatorRef?.effectiveIsPlaying ?? _playerRef?.isPlaying ?? false;
    if (!isPlaying && _activeLyrics != null) {
      final posMs = _effectivePositionMs();
      if (posMs != _lastPausedPositionMs) {
        _lastPausedPositionMs = posMs;
        _updateCurrentLine(_activeLyrics!, posMs);
      }
    }
  }

  void _syncPositionTickerState() {
    if (_shouldRunPositionTicker) {
      if (_shouldThrottleClock) {
        if (_positionTicker != null && _positionTicker!.isActive) {
          _positionTicker!.stop();
        }
        _attachClock();
      } else {
        _detachClock();
        if (_positionTicker != null && !_positionTicker!.isActive) {
          _positionTicker!.start();
        }
      }
    } else {
      _detachClock();
      if (_positionTicker != null && _positionTicker!.isActive) {
        _positionTicker!.stop();
      }
    }
  }

  void _handleFocusChanged() {
    final isFocused = AppFocusService.instance.isFocused.value;
    if (isFocused) {
      _syncPositionTickerState();
      if (_activeLyrics != null) {
        _updateCurrentLine(_activeLyrics!, _effectivePositionMs());
      }
      if (_wasAutoScrollEnabledBeforeUnfocus &&
          _currentLineIndex >= 0 &&
          _syncMode != LyricsSyncMode.unsynced) {
        _autoScrollEnabled = true;
        _userInteracting = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _autoScrollEnabled) {
            _scrollToLine(_currentLineIndex);
          }
        });
      }
    } else {
      _resumeAutoScrollTimer?.cancel();
      _wasAutoScrollEnabledBeforeUnfocus = _autoScrollEnabled;
      _syncPositionTickerState();
    }
  }

  void _handleScroll() {
    if (_userInteracting || _programmaticScrollDepth > 0) return;
    if (_syncMode == LyricsSyncMode.unsynced) return;
    final visible = _isCurrentLineVisible();
    if (!visible && _autoScrollEnabled) {
      _autoScrollEnabled = false;
    } else if (visible && !_autoScrollEnabled) {
      _autoScrollEnabled = true;
    }
  }

  void _runProgrammaticJump(double offset) {
    _programmaticScrollDepth++;
    try {
      _scrollController.jumpTo(offset);
    } finally {
      if (_programmaticScrollDepth > 0) {
        _programmaticScrollDepth--;
      }
    }
  }

  Future<void> _runProgrammaticAnimateTo(
    double offset, {
    required Duration duration,
    required Curve curve,
  }) async {
    _programmaticScrollDepth++;
    try {
      await _scrollController.animateTo(
        offset,
        duration: duration,
        curve: curve,
      );
    } finally {
      if (_programmaticScrollDepth > 0) {
        _programmaticScrollDepth--;
      }
    }
  }

  bool _isCurrentLineVisible() {
    if (_currentLineIndex < 0 || _currentLineIndex >= _lineKeys.length) {
      return true;
    }
    final lineContext = _lineKeys[_currentLineIndex].currentContext;
    final listContext = _listKey.currentContext;
    if (lineContext == null || listContext == null) return false;

    final lineBox = lineContext.findRenderObject() as RenderBox?;
    final listBox = listContext.findRenderObject() as RenderBox?;
    if (lineBox == null || listBox == null) return true;

    final lineOffset = lineBox.localToGlobal(Offset.zero, ancestor: listBox);
    final lineTop = lineOffset.dy;
    final lineBottom = lineTop + lineBox.size.height;

    return lineBottom >= 0 && lineTop <= listBox.size.height;
  }

  void _updateCurrentLine(LyricsResult lyrics, int positionMs) {
    final delayMs = (_lyricsDelaySeconds * 1000).round();
    final adjustedPosition = positionMs - delayMs;
    final effectivePosition = adjustedPosition < 0 ? 0 : adjustedPosition;
    if (_effectivePositionMsNotifier.value != effectivePosition) {
      _effectivePositionMsNotifier.value = effectivePosition;
    }

    if (lyrics.syncMode == LyricsSyncMode.unsynced) {
      final newIndex = lyrics.lines.isEmpty ? -1 : 0;
      if (newIndex != _currentLineIndex || _timingState != null) {
        _currentLineIndex = newIndex;
        _timingState = null;
        _currentActiveIndices = {0};
        _previousWaitingDotsIndex = null;
        _timingWindowEndMs = -1;
        _notifyTimingLines(const LyricsFrame.unsynced());
      }
      return;
    }

    if (identical(_timingWindowLyrics, lyrics) &&
        _timingWindowDelayMs == delayMs &&
        effectivePosition >= _timingWindowStartMs &&
        effectivePosition < _timingWindowEndMs &&
        (!_autoScrollEnabled || _lastAutoScrollIndex == _timingWindowFocusIndex)) {
      return;
    }

    final timing = resolveSyncedLyricsTiming(lyrics.lines, effectivePosition);
    final focusIndex = _scrollTargetIndex(timing);
    final shouldScroll =
        _autoScrollEnabled &&
        focusIndex != null &&
        focusIndex != _lastAutoScrollIndex;

    final stableWindow = computeStableTimingWindow(
      lyrics.lines,
      timing,
      effectivePosition,
    );
    if (stableWindow != null) {
      _timingWindowLyrics = lyrics;
      _timingWindowDelayMs = delayMs;
      _timingWindowStartMs = stableWindow.startMs;
      _timingWindowEndMs = stableWindow.endMs;
      _timingWindowFocusIndex = focusIndex;
    } else {
      _timingWindowEndMs = -1;
    }

    final waitingDotsIndex =
        (timing.showWaitingDots && timing.nextIndex != null)
            ? timing.nextIndex
            : null;
    final previousWaitingDotsIndex = _previousWaitingDotsIndex;

    var bgActiveMask = 0;
    for (final i in timing.activeIndices) {
      if (i >= 0 && i < lyrics.lines.length && lyrics.lines[i].hasBackground) {
        final line = lyrics.lines[i];
        for (var b = 0; b < line.background.length; b++) {
          final bg = line.background[b];
          final bgStart = bg.startTimeMs;
          int? resolvedBgEnd = bg.endTimeMs;
          if (resolvedBgEnd == null && bg.words.isNotEmpty) {
            final lastWord = bg.words.last;
            resolvedBgEnd = lastWord.endTimeMs ?? (lastWord.startTimeMs + 800);
          }
          resolvedBgEnd ??= (line.endTimeMs ?? (bgStart + 2000));
          if (effectivePosition >= bgStart && effectivePosition < resolvedBgEnd) {
            bgActiveMask |= 1 << (b & 30);
          }
        }
      }
    }
    final bgStateChanged = bgActiveMask != _lastBgActiveMask;
    final fadeOutChanged = timing.shouldFadePreviousLine &&
        (timing.fadeOutProgress - _lastNotifiedFadeOut).abs() > 0.002;
    final waitingDotsChanged = timing.showWaitingDots &&
        (timing.progressToNext - _lastNotifiedWaitingProgress).abs() > 0.002;
    final indicesChanged = timing.activeIndex != _currentLineIndex ||
        !setEquals(timing.activeIndices, _currentActiveIndices) ||
        waitingDotsIndex != previousWaitingDotsIndex ||
        delayMs != _lastNotifiedDelayMs;

    if (!bgStateChanged &&
        !fadeOutChanged &&
        !waitingDotsChanged &&
        !indicesChanged &&
        !shouldScroll) {
      return;
    }

    _lastBgActiveMask = bgActiveMask;
    _previousWaitingDotsIndex = waitingDotsIndex;
    _lastNotifiedDelayMs = delayMs;
    _lastNotifiedFadeOut = timing.shouldFadePreviousLine
        ? timing.fadeOutProgress
        : -1.0;
    _lastNotifiedWaitingProgress = timing.showWaitingDots
        ? timing.progressToNext
        : -1.0;

    final previousIndex = _currentLineIndex;
    final previousActiveIndices = _currentActiveIndices;
    final frame = LyricsFrame(
      activeIndex: timing.activeIndex,
      activeIndices: timing.activeIndices,
      timing: timing,
      positionMs: effectivePosition,
      delayMs: delayMs,
    );
    _currentLineIndex = timing.activeIndex;
    _currentActiveIndices = timing.activeIndices;
    _timingState = timing;

    _notifyTimingLines(
      frame,
      previousActiveIndices: previousActiveIndices,
      previousIndex: previousIndex,
      previousWaitingDotsIndex: previousWaitingDotsIndex,
    );

    if (shouldScroll) {
      _lastAutoScrollIndex = focusIndex;
      _scrollToLine(focusIndex);
    }
  }

  int? _scrollTargetIndex(LyricsTimingState timing) {
    if (timing.activeIndices.isNotEmpty) {
      return timing.activeIndices.last;
    }
    if (timing.activeIndex >= 0) {
      return timing.activeIndex;
    }
    if (timing.showWaitingDots) {
      return null;
    }
    return timing.nextIndex ?? timing.previousIndex;
  }

  void _notifyTimingLines(
    LyricsFrame frame, {
    Set<int>? previousActiveIndices,
    int? previousIndex,
    int? previousWaitingDotsIndex,
  }) {
    final indices = <int>{
      ?previousIndex,
      ...?previousActiveIndices,
      ?previousWaitingDotsIndex,
      ...frame.activeIndices,
      frame.activeIndex,
      if (frame.timing?.showWaitingDots == true &&
          frame.timing?.nextIndex != null)
        frame.timing!.nextIndex!,
    };

    for (final index in indices) {
      if (index >= 0 && index < _lineTimingNotifiers.length) {
        _lineTimingNotifiers[index].value = frame;
      }
    }
  }

  void _ensurePositionTimer() {
    _positionTicker ??= createTicker((_) {
      if (!mounted) return;
      if (!_shouldRunPositionTicker) {
        _positionTicker?.stop();
        return;
      }
      final lyrics = _activeLyrics;
      if (lyrics == null) return;
      final positionMs = _effectivePositionMs();
      _updateCurrentLine(lyrics, positionMs);
    });

    _syncPositionTickerState();
  }

  int _effectivePositionMs() {
    return (_coordinatorRef ?? context.read<PlaybackCoordinator>())
        .effectiveInterpolatedPosition
        .inMilliseconds;
  }

  void _stopPositionTimer() {
    _detachClock();
    _positionTicker?.stop();
    _activeLyrics = null;
    _playerRef = null;
    _clearLineAllocations();
  }

  void _scrollToLine(int index, {bool instant = false, int retries = 3}) {
    final generation = ++_scrollGeneration;
    _scrollToLineInternal(
      index,
      generation: generation,
      instant: instant,
      retries: retries,
    );
  }

  void _scrollToLineInternal(
    int index, {
    required int generation,
    required bool instant,
    required int retries,
  }) {
    if (index < 0 || index >= _lineKeys.length) return;
    if (!_scrollController.hasClients) return;
    if (generation != _scrollGeneration) return;

    final listContext = _listKey.currentContext;
    final listBox = listContext?.findRenderObject() as RenderBox?;
    final lineContext = _lineKeys[index].currentContext;
    final lineBox = lineContext?.findRenderObject() as RenderBox?;
    final viewportHeight = _scrollController.position.viewportDimension;

    double? targetOffset;

    if (lineBox != null &&
        listBox != null &&
        lineBox.hasSize &&
        listBox.hasSize) {
      final viewportGlobalTop = listBox.localToGlobal(Offset.zero).dy;
      final lineGlobalTop = lineBox.localToGlobal(Offset.zero).dy;
      final lineTopInViewport = lineGlobalTop - viewportGlobalTop;
      _scrollEstimator.recordMeasuredHeight(index, lineBox.size.height);

      double? spanTop;
      double? spanBottom;
      if (_currentActiveIndices.length > 1) {
        for (final activeIdx in _currentActiveIndices) {
          if (activeIdx < 0 || activeIdx >= _lineKeys.length) continue;
          final activeCtx = _lineKeys[activeIdx].currentContext;
          final activeBox = activeCtx?.findRenderObject() as RenderBox?;
          if (activeBox == null || !activeBox.hasSize) continue;
          final top = activeBox.localToGlobal(Offset.zero).dy - viewportGlobalTop;
          final bottom = top + activeBox.size.height;
          _scrollEstimator.recordMeasuredHeight(activeIdx, activeBox.size.height);
          spanTop = spanTop == null ? top : (top < spanTop ? top : spanTop);
          spanBottom = spanBottom == null
              ? bottom
              : (bottom > spanBottom ? bottom : spanBottom);
        }
      }

      targetOffset = computeLyricsTargetScrollOffset(
        currentOffset: _scrollController.offset,
        viewportHeight: viewportHeight,
        minScrollExtent: _scrollController.position.minScrollExtent,
        maxScrollExtent: _scrollController.position.maxScrollExtent,
        primaryLineTopInViewport: lineTopInViewport,
        primaryLineHeight: lineBox.size.height,
        activeSpanTopInViewport: spanTop,
        activeSpanBottomInViewport: spanBottom,
        anchorMode: LyricsScrollAnchorMode.centered,
        anchorFraction: 0.45,
        topMargin: 16.0,
        bottomMargin: 24.0,
      );
    } else if (_activeLyrics != null && _lastViewportHeight > 0) {
      targetOffset = _estimateInitialScrollOffset(
        lyrics: _activeLyrics!,
        index: index,
        viewportWidth: _lastViewportWidth > 0
            ? _lastViewportWidth
            : MediaQuery.sizeOf(context).width,
        viewportHeight: _lastViewportHeight,
        horizontalPadding: _lastHorizontalPadding,
        edgeCenterPadding: _lastEdgeCenterPadding,
      );
      final clampedEst = targetOffset.clamp(
        _scrollController.position.minScrollExtent,
        _scrollController.position.maxScrollExtent,
      );
      if ((_scrollController.offset - clampedEst).abs() > 1.0) {
        _runProgrammaticJump(clampedEst);
      }
      if (retries > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || generation != _scrollGeneration) return;
          if (!_autoScrollEnabled || _userInteracting) return;
          _scrollToLineInternal(
            index,
            generation: generation,
            instant: instant,
            retries: retries - 1,
          );
        });
      }
      return;
    }

    if (targetOffset == null) return;

    final clampedOffset = targetOffset.clamp(
      _scrollController.position.minScrollExtent,
      _scrollController.position.maxScrollExtent,
    );
    if ((_scrollController.offset - clampedOffset).abs() < 2.0) {
      return;
    }

    _resumeAutoScrollTimer?.cancel();
    if (instant) {
      _runProgrammaticJump(clampedOffset);
      return;
    }
    unawaited(
      _runProgrammaticAnimateTo(
        clampedOffset,
        duration: _lineScrollDuration,
        curve: Curves.easeInOutCubic,
      ),
    );
  }

  void _centerCurrentLineOnOpen(WispAudioHandler player, LyricsResult lyrics) {
    if (_didInitialCenter) return;
    final timing = lyrics.syncMode != LyricsSyncMode.unsynced
        ? resolveSyncedLyricsTiming(lyrics.lines, _effectivePositionMs())
        : null;
    final initialIndex = lyrics.syncMode != LyricsSyncMode.unsynced
        ? timing!.activeIndex
        : 0;
    _currentLineIndex = initialIndex;
    _timingState = timing;
    if (initialIndex < 0) {
      _pendingInitialCenterIndex = timing == null
          ? -1
          : (timing.nextIndex ?? timing.previousIndex ?? -1);
      _didInitialCenter = true;
      return;
    }
    _pendingInitialCenterIndex = initialIndex;
  }

  void _scheduleInitialCenterIfNeeded(
    LyricsResult lyrics,
    double viewportWidth,
    double viewportHeight,
    double horizontalPadding,
    double edgeCenterPadding,
  ) {
    if (_didInitialCenter || _initialCenterScheduled) return;
    final index = _pendingInitialCenterIndex;
    if (index < 0) return;
    if (!_scrollController.hasClients) return;

    _initialCenterScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialCenterScheduled = false;
      if (!mounted || _didInitialCenter) return;
      if (_trackId == null) return;
      if (index >= lyrics.lines.length) return;

      final targetOffset = _estimateInitialScrollOffset(
        lyrics: lyrics,
        index: index,
        viewportWidth: viewportWidth,
        viewportHeight: viewportHeight,
        horizontalPadding: horizontalPadding,
        edgeCenterPadding: edgeCenterPadding,
      );

      _didInitialCenter = true;
      _pendingInitialCenterIndex = -1;
      _runProgrammaticJump(
        targetOffset.clamp(
          _scrollController.position.minScrollExtent,
          _scrollController.position.maxScrollExtent,
        ),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_autoScrollEnabled || _userInteracting) return;
        _scrollToLine(index, instant: true, retries: 2);
      });
    });
  }

  void _configureEstimator({
    required LyricsResult lyrics,
    required double viewportWidth,
    required double horizontalPadding,
  }) {
    final contentWidth =
        (viewportWidth - (horizontalPadding * 2) - 8.0).clamp(1.0, double.infinity);
    final fontSize = _isDesktop ? 42.0 : 26.0;
    final verticalPadding = _isDesktop ? 16.0 : 24.0;
    _scrollEstimator.configure(
      lyricsIdentity: lyrics,
      lines: lyrics.lines,
      contentWidth: contentWidth,
      inactiveFontSize: fontSize,
      activeFontSize: fontSize,
      verticalPadding: verticalPadding,
      backgroundTopSpacing: 3.0,
      leadLineHeight: _isDesktop ? 1.4 : 1.1,
      backgroundLineHeight: 1.2,
      inactiveFontWeight: _isDesktop ? FontWeight.w700 : FontWeight.w800,
      activeFontWeight: _isDesktop ? FontWeight.w700 : FontWeight.w800,
      letterSpacing: _isDesktop ? -1.5 : -0.3,
      textScaler: MediaQuery.textScalerOf(context),
    );
  }

  double _estimateInitialScrollOffset({
    required LyricsResult lyrics,
    required int index,
    required double viewportWidth,
    required double viewportHeight,
    required double horizontalPadding,
    required double edgeCenterPadding,
  }) {
    _configureEstimator(
      lyrics: lyrics,
      viewportWidth: viewportWidth,
      horizontalPadding: horizontalPadding,
    );
    return _scrollEstimator.estimateScrollOffset(
      index: index,
      topPadding: edgeCenterPadding,
      viewportHeight: viewportHeight,
      anchorMode: LyricsScrollAnchorMode.centered,
      anchorFraction: 0.45,
      topMargin: 16.0,
      bottomMargin: 24.0,
    );
  }

  void _onSyncModeChanged(LyricsSyncMode mode) {
    if (_syncMode == mode) return;
    _resumeAutoScrollTimer?.cancel();
    setState(() {
      _syncMode = mode;
      _currentLineIndex = mode == LyricsSyncMode.unsynced ? 0 : -1;
      _timingState = null;
      _previousWaitingDotsIndex = null;
      _lastNotifiedDelayMs = null;
      _lastNotifiedFadeOut = -1.0;
      _lastNotifiedWaitingProgress = -1.0;
      _autoScrollEnabled = true;
      _didInitialCenter = false;
    });

    if (_scrollController.hasClients) {
      _runProgrammaticJump(0);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _runProgrammaticJump(0);
        }
      });
    }

    if (mode != LyricsSyncMode.unsynced) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final player = context.read<WispAudioHandler>();
        final cartridge = context.read<LyricsCartridge>();
        final track = player.currentTrack;
        if (track == null) return;
        final syncedState = cartridge.getState(track, mode);
        final syncedLyrics = syncedState.lyrics;
        if (syncedLyrics == null ||
            syncedLyrics.syncMode == LyricsSyncMode.unsynced) {
          return;
        }
        final cleanedSyncedLyrics = removeEmptyLyricsLines(syncedLyrics);
        if (cleanedSyncedLyrics.lines.isEmpty) return;
        final positionMs = _effectivePositionMs();
        final timing = resolveSyncedLyricsTiming(
          cleanedSyncedLyrics.lines,
          positionMs,
        );
        setState(() {
          _currentLineIndex = timing.activeIndex;
          _timingState = timing;
        });
        if (timing.activeIndex >= 0) {
          _scrollToLine(timing.activeIndex);
        }
      });
    }
  }

  void _handleSyncedUnavailable() {
    if (!_syncedLyricsAvailable) return;
    _resumeAutoScrollTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _syncedLyricsAvailable = false;
        _syncMode = LyricsSyncMode.unsynced;
        _currentLineIndex = 0;
        _timingState = null;
        _autoScrollEnabled = true;
      });
      if (_scrollController.hasClients) {
        _runProgrammaticJump(0);
      }
    });
  }

  void _handleDelayChanged(String value) {
    final parsed = double.tryParse(value.trim());
    if (parsed == null) return;
    _lyricsDelaySeconds = parsed;
    if (_activeLyrics != null) {
      _updateCurrentLine(_activeLyrics!, _effectivePositionMs());
    }
    _saveLyricsDelay();
  }

  void _resetDelay() {
    _lyricsDelaySeconds = 0.0;
    _delayController.text = '0.0';
    if (_activeLyrics != null) {
      _updateCurrentLine(_activeLyrics!, _effectivePositionMs());
    }
    _saveLyricsDelay();
  }

  Future<void> _loadLyricsDelay(
    LyricsCartridge lyricsCartridge,
    String trackId,
  ) async {
    try {
      final delay = await lyricsCartridge.getDelaySeconds(trackId);
      if (!mounted) return;
      _lyricsDelaySeconds = delay;
      _delayController.text = delay.toStringAsFixed(1);
      if (_activeLyrics != null) {
        _updateCurrentLine(_activeLyrics!, _effectivePositionMs());
      }
    } catch (e) {
      logger.e('[Views/Lyrics] Error loading lyrics delay', error: e);
    }
  }

  void _syncExternalDelay(LyricsCartridge lyricsCartridge, String trackId) {
    final cartridgeDelay = lyricsCartridge.getDelaySecondsCached(trackId);
    if (_delaySyncTrackId == trackId && _delaySyncValue == cartridgeDelay) {
      return;
    }
    _delaySyncTrackId = trackId;
    _delaySyncValue = cartridgeDelay;
    if (_lyricsDelaySeconds == cartridgeDelay) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _trackId != trackId) return;
      setState(() {
        _lyricsDelaySeconds = cartridgeDelay;
        _delayController.text = cartridgeDelay.toStringAsFixed(1);
      });
    });
  }

  Future<void> _saveLyricsDelay() async {
    final trackId = _trackId;
    if (trackId == null) return;
    final cartridge = context.read<LyricsCartridge>();
    await cartridge.setDelaySeconds(trackId, _lyricsDelaySeconds);
  }

  Future<void> _handleImportTtmlLyrics(
    LyricsCartridge lyricsCartridge,
    GenericSong track,
  ) async {
    try {
      final useMobilePicker = isMobilePlatform;
      final files = await FilePicker.pickFiles(
        type: useMobilePicker ? FileType.any : FileType.custom,
        allowedExtensions: useMobilePicker ? null : ['ttml', 'xml'],
        dialogTitle: context.l10n.lyricsSelectTtmlTitle,
      );
      if (files.isEmpty) return;

      final file = files.first;
      final path = file.path;
      String? content;

      if (path != null) {
        final f = File(path);
        if (await f.exists()) {
          content = await f.readAsString();
        }
      }
      if (content == null || content.trim().isEmpty) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) {
          content = utf8.decode(bytes, allowMalformed: true);
        }
      }

      if (content == null || content.trim().isEmpty) {
        if (!mounted) return;
        context.showWarningAlert(context.l10n.lyricsFileEmpty);
        return;
      }

      if (useMobilePicker) {
        final lowerName = file.name.toLowerCase();
        final trimmed = content.trimLeft();
        final looksLikeXml =
            trimmed.startsWith('<?xml') || trimmed.startsWith('<tt');
        if (!lowerName.endsWith('.ttml') &&
            !lowerName.endsWith('.xml') &&
            !looksLikeXml) {
          if (!mounted) return;
          context.showWarningAlert(context.l10n.lyricsInvalidFile);
          return;
        }
      }

      final imported = await lyricsCartridge.importCustomLyrics(track, content);
      if (!mounted) return;

      final syncLabel = imported.isWordSynced
          ? context.l10n.lyricsWordSyncedShort
          : imported.isLineSynced
              ? context.l10n.lyricsLineSyncedShort
              : context.l10n.lyricsSyncUnsynced;

      // Automatically switch view sync mode to best match imported lyrics
      _onSyncModeChanged(imported.syncMode);

      context.showSuccessAlert(
        context.l10n.lyricsImportedCount(
          imported.lines.length,
          syncLabel,
          track.title,
        ),
      );
    } catch (e) {
      logger.e('[LyricsView] Error importing TTML file', error: e);
      if (!mounted) return;
      context.showErrorAlert(context.l10n.lyricsImportFailed('$e'));
    }
  }

  Future<void> _handleRemoveCustomLyrics(
    LyricsCartridge lyricsCartridge,
    GenericSong track,
  ) async {
    try {
      await lyricsCartridge.removeCustomLyrics(track);
      if (!mounted) return;
      context.showSuccessAlert(context.l10n.lyricsRevertedOnline(track.title));
    } catch (e) {
      logger.e('[LyricsView] Error removing custom lyrics', error: e);
      if (!mounted) return;
      context.showErrorAlert(context.l10n.lyricsRevertFailed('$e'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefState = context.select<
      PreferencesProvider,
      ({bool checked, BackgroundWidgetBehavior behavior, bool throttleFocused})
    >(
      (prefs) => (
        checked: prefs.pausedBackgroundWidgetsEnabled.contains(
          widget.hideHeader
              ? PausedBackgroundWidget.lyricsFullscreen
              : PausedBackgroundWidget.lyricsView,
        ),
        behavior: prefs.backgroundWidgetBehavior,
        throttleFocused: prefs.throttleFocusedPlaybackAnimations,
      ),
    );
    final changed =
        prefState.checked != _freezeWhenUnfocused ||
        prefState.behavior != _backgroundBehavior ||
        prefState.throttleFocused != _throttleFocused;
    _freezeWhenUnfocused = prefState.checked;
    _backgroundBehavior = prefState.behavior;
    _throttleFocused = prefState.throttleFocused;
    if (changed) {
      _syncPositionTickerState();
    }

    final colors = context.colors;
    final theme = Theme.of(context);
    final dominantColor = theme.colorScheme.primary;
    final backgroundColor = widget.transparentBackground
        ? Colors.transparent
        : _tintedDominantColor(dominantColor, colors);
    final ink = widget.transparentBackground
        ? Colors.white
        : colors.onColor(backgroundColor);

    return Selector<WispAudioHandler, GenericSong?>(
      selector: (context, player) => player.currentTrack,
      builder: (context, track, child) {
        final player = context.read<WispAudioHandler>();
        if (track == null) {
          _stopPositionTimer();
          return Center(
            child: Text(
              context.l10n.playerNoTrackPlaying,
              style: TextStyle(color: ink.withValues(alpha: 0.6)),
            ),
          );
        }

        final content = _buildLyricsContent(
          context,
          track,
          player,
          backgroundColor,
          ink,
        );

        final backgroundLayer = widget.transparentBackground
            ? const SizedBox.shrink()
            : SlidingTrackBackground(
                transitionToken: player.trackChangeToken,
                trackId: track.id,
                queueIndex: player.currentIndex,
                child: ColoredBox(color: backgroundColor),
              );

        final appBarColor = _tintedDominantColor(
          dominantColor,
          colors,
          blend: 0.55,
        );
        final appBarInk = colors.onColor(appBarColor);

        final surface = _isDesktop
            ? Material(type: MaterialType.transparency, child: content)
            : Scaffold(
                backgroundColor: Colors.transparent,
                appBar: widget.hideHeader
                    ? null
                    : AppBar(
                        elevation: 0,
                        scrolledUnderElevation: 0,
                        foregroundColor: appBarInk,
                        iconTheme: IconThemeData(color: appBarInk),
                        title: Text(
                          context.l10n.playerLyrics,
                          style: TextStyle(
                            color: appBarInk,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.3,
                          ),
                        ),
                        actions: [
                          if (!widget.hideHeader)
                            Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: Selector<
                                LyricsCartridge,
                                (LyricsFetchState, LyricsFetchState, bool)
                              >(
                                selector: (_, c) => (
                                  c.getState(track, LyricsSyncMode.word),
                                  c.getState(track, LyricsSyncMode.line),
                                  c.hasCustomLyrics(track),
                                ),
                                builder: (context, _, _) =>
                                    _buildLyricsControls(
                                  context.read<LyricsCartridge>(),
                                  track,
                                  isCompact: true,
                                  ink: appBarInk,
                                ),
                              ),
                            ),
                        ],
                        backgroundColor: appBarColor,
                      ),
                body: content,
                bottomNavigationBar: _MobileLyricsPlaybackBar(
                  track: track,
                  dominantColor: dominantColor,
                ),
              );

        return Stack(
          fit: StackFit.expand,
          children: [backgroundLayer, surface],
        );
      },
    );
  }

  Color _tintedDominantColor(
    Color color,
    WispColors colors, {
    double blend = 0.4,
  }) {
    final hsl = HSLColor.fromColor(color);
    if (colors.isDark) {
      final overlay = hsl
          .withLightness(0.22)
          .withSaturation((hsl.saturation * 0.85).clamp(0.0, 1.0))
          .toColor();
      return Color.lerp(color, overlay, blend) ?? color;
    }
    final pastel = hsl
        .withLightness(blend > 0.5 ? 0.89 : 0.92)
        .withSaturation((hsl.saturation * 0.45).clamp(0.0, 0.55))
        .toColor();
    return Color.lerp(colors.canvas, pastel, blend.clamp(0.55, 0.9)) ?? pastel;
  }

  Widget _buildLyricsContent(
    BuildContext context,
    GenericSong track,
    WispAudioHandler player,
    Color backgroundColor,
    Color ink,
  ) {
    if (track.isEpisode) {
      _stopPositionTimer();
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.podcasts_rounded,
                size: 40,
                color: ink.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 12),
              Text(
                context.l10n.lyricsTranscriptInEpisode,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ink.withValues(alpha: 0.8),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (track.isNarration) {
      _stopPositionTimer();
      final transcript = track.narrationText?.trim();
      final hasTranscript = transcript != null && transcript.isNotEmpty;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Symbols.headphones,
                size: 32,
                color: ink.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 12),
              Text(
                hasTranscript
                    ? transcript
                    : context.l10n.lyricsUnavailableDj,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ink.withValues(alpha: hasTranscript ? 0.9 : 0.65),
                  fontSize: hasTranscript ? 20 : 16,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              GenericFilledButton.icon(
                icon: const Icon(Symbols.skip_next, size: 18),
                label: Text(context.l10n.playerSkipSpeech),
                onPressed: () => unawaited(player.skipDJSpeech()),
              ),
            ],
          ),
        ),
      );
    }

    final lyricsCartridge = context.read<LyricsCartridge>();
    context.select<LyricsCartridge, (bool, bool, LyricsFetchState, double)>(
      (c) => (
        c.isInitialized,
        c.hasSources,
        c.getState(track, _syncMode),
        c.getDelaySecondsCached(track.id),
      ),
    );

    if (_trackId != track.id) {
      _trackId = track.id;
      _syncMode = LyricsSyncMode.word;
      _currentLineIndex = -1;
      _timingState = null;
      _previousWaitingDotsIndex = null;
      _lastNotifiedDelayMs = null;
      _lastNotifiedFadeOut = -1.0;
      _lastNotifiedWaitingProgress = -1.0;
      _autoScrollEnabled = true;
      _syncedLyricsAvailable = true;
      _didInitialCenter = false;
      _clearLineAllocations();
      lyricsCartridge.ensureDelayLoaded(track.id);
      _loadLyricsDelay(lyricsCartridge, track.id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(0);
        }
      });
    }

    _syncExternalDelay(lyricsCartridge, track.id);

    final state = lyricsCartridge.getState(track, _syncMode);
    if (!state.isLoading && state.lyrics == null && state.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        lyricsCartridge.ensureLyrics(track, _syncMode);
      });
    }

    if (lyricsCartridge.isInitialized && !lyricsCartridge.hasSources) {
      _stopPositionTimer();
      return Center(
        child: Text(
          context.l10n.lyricsNoCartridgesAvailable,
          textAlign: TextAlign.center,
          style: TextStyle(color: ink.withValues(alpha: 0.65), height: 1.4),
        ),
      );
    }

    if (state.isLoading && state.lyrics == null) {
      _stopPositionTimer();
      return const Center(child: CircularProgressIndicator());
    }

    final rawLyrics = state.lyrics;
    if (rawLyrics == null || rawLyrics.lines.isEmpty) {
      _stopPositionTimer();
      final noCartridges = !lyricsCartridge.hasSources;
      return Center(
        child: Text(
          noCartridges
              ? context.l10n.lyricsNoCartridgesAvailable
              : context.l10n.lyricsNoneFound,
          textAlign: TextAlign.center,
          style: TextStyle(color: ink.withValues(alpha: 0.65), height: 1.4),
        ),
      );
    }

    final lyrics = removeEmptyLyricsLines(rawLyrics);
    if (lyrics.lines.isEmpty) {
      _stopPositionTimer();
      final noCartridges = !lyricsCartridge.hasSources;
      return Center(
        child: Text(
          noCartridges
              ? context.l10n.lyricsNoCartridgesAvailable
              : context.l10n.lyricsNoneFound,
          textAlign: TextAlign.center,
          style: TextStyle(color: ink.withValues(alpha: 0.65), height: 1.4),
        ),
      );
    }

    if (_syncMode != LyricsSyncMode.unsynced &&
        lyrics.syncMode == LyricsSyncMode.unsynced) {
      _handleSyncedUnavailable();
    }

    final lyricsObj = state.lyrics;
    if (state.hasFetched && lyricsObj != null) {
      LyricsSyncMode? fallbackMode;
      if (_syncMode == LyricsSyncMode.word && !lyricsObj.isWordSynced) {
        fallbackMode = lyricsObj.isLineSynced
            ? LyricsSyncMode.line
            : LyricsSyncMode.unsynced;
      } else if (_syncMode == LyricsSyncMode.line &&
          !lyricsObj.isLineSynced &&
          !lyricsObj.isWordSynced) {
        fallbackMode = LyricsSyncMode.unsynced;
      }

      if (fallbackMode != null && fallbackMode != _syncMode) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _trackId != track.id) return;
          if (_syncMode != fallbackMode) {
            _onSyncModeChanged(fallbackMode!);
          }
        });
      }
    }

    if (_lineKeys.length != lyrics.lines.length) {
      _previousWaitingDotsIndex = null;
      _lineKeys = List.generate(lyrics.lines.length, (_) => GlobalKey());
      for (final notifier in _lineTimingNotifiers) {
        notifier.dispose();
      }
      final initialPosition = _effectivePositionMs();
      final initialTiming = lyrics.syncMode != LyricsSyncMode.unsynced
          ? resolveSyncedLyricsTiming(lyrics.lines, initialPosition)
          : null;
      final initialFrame = LyricsFrame(
        activeIndex: initialTiming?.activeIndex ?? 0,
        activeIndices: initialTiming?.activeIndices ?? const {0},
        timing: initialTiming,
        positionMs: initialPosition,
        delayMs: (_lyricsDelaySeconds * 1000).round(),
      );
      _lineTimingNotifiers = List.generate(
        lyrics.lines.length,
        (_) => ValueNotifier<LyricsFrame>(initialFrame),
      );
    }

    _activeLyrics = lyrics;
    _playerRef = player;
    _ensurePositionTimer();
    if (!_shouldRunPositionTicker) {
      _updateCurrentLine(lyrics, _effectivePositionMs());
    }
    _centerCurrentLineOnOpen(player, lyrics);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isDesktop && !widget.hideHeader)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 20, 28, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.l10n.playerLyrics,
                  style: TextStyle(
                    color: ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
                _buildLyricsControls(lyricsCartridge, track, ink: ink),
              ],
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 600 || _isMobile;
                  final edgeCenterPadding = (constraints.maxHeight * 0.45 - 28.0)
                      .clamp(32.0, double.infinity)
                      .toDouble();

                  final widgetWidth = constraints.maxWidth;
                  final horizontalPadding = isCompact
                      ? (widgetWidth * 0.06).clamp(16.0, 32.0)
                      : (widgetWidth * 0.2).clamp(24.0, double.infinity);
                  final topPadding = edgeCenterPadding;

                  final viewportChanged =
                      _lastViewportWidth > 0 &&
                      _lastViewportHeight > 0 &&
                      ((_lastViewportWidth - constraints.maxWidth).abs() > 2.0 ||
                          (_lastViewportHeight - constraints.maxHeight).abs() >
                              2.0);

                  _lastViewportWidth = constraints.maxWidth;
                  _lastViewportHeight = constraints.maxHeight;
                  _lastHorizontalPadding = horizontalPadding;
                  _lastEdgeCenterPadding = edgeCenterPadding;

                  _configureEstimator(
                    lyrics: lyrics,
                    viewportWidth: constraints.maxWidth,
                    horizontalPadding: horizontalPadding,
                  );

                  if (viewportChanged &&
                      _didInitialCenter &&
                      _autoScrollEnabled &&
                      !_userInteracting &&
                      _syncMode != LyricsSyncMode.unsynced) {
                    final target = (_timingState != null
                            ? _scrollTargetIndex(_timingState!)
                            : null) ??
                        _currentLineIndex;
                    if (target >= 0) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted ||
                            !_autoScrollEnabled ||
                            _userInteracting) {
                          return;
                        }
                        _scrollToLine(target, instant: true, retries: 2);
                      });
                    }
                  }

                  _scheduleInitialCenterIfNeeded(
                    lyrics,
                    constraints.maxWidth,
                    constraints.maxHeight,
                    horizontalPadding,
                    edgeCenterPadding,
                  );

                  return Align(
                    alignment: Alignment.topLeft,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(
                        context,
                      ).copyWith(scrollbars: false),
                      child: NotificationListener<ScrollNotification>(
                        onNotification: (notification) {
                          if (_programmaticScrollDepth > 0 &&
                              !(notification is ScrollStartNotification &&
                                  notification.dragDetails != null)) {
                            return false;
                          }
                          if (notification is ScrollStartNotification) {
                            if (notification.dragDetails != null) {
                              _userInteracting = true;
                              _resumeAutoScrollTimer?.cancel();
                              if (_autoScrollEnabled &&
                                  _syncMode != LyricsSyncMode.unsynced) {
                                _autoScrollEnabled = false;
                              }
                            }
                          } else if (notification is UserScrollNotification) {
                            if (notification.direction != ScrollDirection.idle) {
                              _userInteracting = true;
                              _resumeAutoScrollTimer?.cancel();
                              if (_autoScrollEnabled &&
                                  _syncMode != LyricsSyncMode.unsynced) {
                                _autoScrollEnabled = false;
                              }
                            } else {
                              _userInteracting = false;
                              _resumeAutoScrollTimer?.cancel();
                              if (_syncMode != LyricsSyncMode.unsynced) {
                                _resumeAutoScrollTimer = Timer(
                                  const Duration(seconds: 4),
                                  () {
                                    if (!mounted ||
                                        _syncMode == LyricsSyncMode.unsynced) {
                                      return;
                                    }
                                    _autoScrollEnabled = true;
                                    final target = (_timingState != null
                                            ? _scrollTargetIndex(_timingState!)
                                            : null) ??
                                        _currentLineIndex;
                                    if (target >= 0) {
                                      _scrollToLine(target);
                                    }
                                  },
                                );
                              }
                            }
                          } else if (notification is ScrollEndNotification) {
                            if (_userInteracting) {
                              _userInteracting = false;
                              _resumeAutoScrollTimer?.cancel();
                              if (_syncMode != LyricsSyncMode.unsynced) {
                                _resumeAutoScrollTimer = Timer(
                                  const Duration(seconds: 4),
                                  () {
                                    if (!mounted ||
                                        _syncMode == LyricsSyncMode.unsynced) {
                                      return;
                                    }
                                    _autoScrollEnabled = true;
                                    final target = (_timingState != null
                                            ? _scrollTargetIndex(_timingState!)
                                            : null) ??
                                        _currentLineIndex;
                                    if (target >= 0) {
                                      _scrollToLine(target);
                                    }
                                  },
                                );
                              }
                            }
                          }
                          return false;
                        },
                        child: RepaintBoundary(
                          child: WispListView.builder(
                            key: _listKey,
                            controller: _scrollController,
                            scrollCacheExtent: ScrollCacheExtent.pixels(1500),
                            padding: EdgeInsets.fromLTRB(
                              horizontalPadding,
                              topPadding,
                              horizontalPadding,
                              edgeCenterPadding,
                            ),
                            itemCount:
                                lyrics.lines.length + (_isMobile ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (_isMobile && index == lyrics.lines.length) {
                                return Padding(
                                  padding: const EdgeInsets.only(
                                    top: 12,
                                    bottom: 16,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        context.l10n.sidebarLyricsProvidedBy(
                                          lyrics.cartridgeLabel,
                                        ),
                                        style: TextStyle(
                                          color: ink.withValues(
                                            alpha: 0.65,
                                          ),
                                          fontSize: 12,
                                        ),
                                        textAlign: TextAlign.left,
                                      ),
                                      if (lyrics.attribution != null &&
                                          lyrics.attribution!.trim().isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        _buildAttributionText(
                                          lyrics.attribution!,
                                          baseStyle: TextStyle(
                                            color: ink.withValues(
                                              alpha: 0.55,
                                            ),
                                            fontSize: 11,
                                          ),
                                          linkStyle: TextStyle(
                                            color: ink,
                                            fontSize: 11,
                                            decoration: TextDecoration.underline,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              }
                              final line = lyrics.lines[index];
                              return LyricsLineItem(
                                key: ValueKey<String>('lyrics-line-$index'),
                                contentKey: _lineKeys[index],
                                line: line,
                                index: index,
                                isDesktop: _isDesktop,
                                syncMode: _syncMode,
                                backgroundColor: backgroundColor,
                                player: player,
                                frameListenable: _lineTimingNotifiers[index],
                                positionMsListenable:
                                    _effectivePositionMsNotifier,
                                onSeek: (position) => context
                                    .read<PlaybackCoordinator>()
                                    .seek(position),
                                onLongPress: () => unawaited(
                                  openLyricsShareDialog(
                                    context,
                                    track: track,
                                    lyrics: lyrics,
                                    initialLineIndex: index,
                                  ),
                                ),
                                pauseWhenUnfocused: _freezeWhenUnfocused,
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              Positioned(
                bottom: _isMobile ? 24 : 32,
                right: _isMobile ? 20 : 32,
                child: ValueListenableBuilder<bool>(
                  valueListenable: _autoScrollEnabledNotifier,
                  builder: (context, autoScrollEnabled, _) {
                    if (autoScrollEnabled ||
                        _currentLineIndex < 0 ||
                        _syncMode == LyricsSyncMode.unsynced) {
                      return const SizedBox.shrink();
                    }
                    return RepaintBoundary(
                      child: Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(20),
                        color: context.colors.isDark
                            ? ink.withValues(alpha: 0.2)
                            : context.colors.surfaceElevated.withValues(
                                alpha: 0.92,
                              ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () {
                            _resumeAutoScrollTimer?.cancel();
                            _autoScrollEnabled = true;
                            final target = (_timingState != null
                                    ? _scrollTargetIndex(_timingState!)
                                    : null) ??
                                _currentLineIndex;
                            if (target >= 0) {
                              _scrollToLine(target);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: ink.withValues(alpha: 0.22),
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.keyboard_arrow_down,
                                  size: 16,
                                  color: ink,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  context.l10n.lyricsSyncLabel,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (_isDesktop)
                Positioned(
                  left: 32,
                  bottom: 16,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.sidebarLyricsProvidedBy(
                          lyrics.cartridgeLabel,
                        ),
                        style: TextStyle(
                          color: ink.withValues(alpha: 0.6),
                          fontSize: 11,
                        ),
                        textAlign: TextAlign.left,
                      ),
                      if (lyrics.attribution != null &&
                          lyrics.attribution!.trim().isNotEmpty) ...[
                        const SizedBox(height: 3),
                        _buildAttributionText(
                          lyrics.attribution!,
                          baseStyle: TextStyle(
                            color: ink.withValues(alpha: 0.5),
                            fontSize: 11,
                          ),
                          linkStyle: TextStyle(
                            color: ink,
                            fontSize: 11,
                            decoration: TextDecoration.underline,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAttributionText(
    String text, {
    required TextStyle baseStyle,
    required TextStyle linkStyle,
  }) {
    return LyricsAttributionText(
      text: text,
      baseStyle: baseStyle,
      linkStyle: linkStyle,
    );
  }

  Widget _buildDelayInput({bool isCompact = false, Color? ink}) {
    final width = isCompact ? 68.0 : 72.0;
    final height = isCompact ? 32.0 : 28.0;
    final fontSize = isCompact ? 13.0 : 12.0;

    final colors = context.colors;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.isDark
            ? Colors.black.withValues(alpha: 0.28)
            : colors.surface.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(isCompact ? 6 : 5),
        border: Border.all(
          color: (ink ?? colors.textPrimary).withValues(alpha: 0.16),
          width: 1,
        ),
      ),
      child: Center(
        child: TextField(
          controller: _delayController,
          textAlign: TextAlign.center,
          keyboardType: const TextInputType.numberWithOptions(
            signed: true,
            decimal: true,
          ),
          onChanged: _handleDelayChanged,
          style: TextStyle(
            color: ink ?? colors.textPrimary,
            fontSize: fontSize,
            fontWeight: FontWeight.w500,
          ),
          decoration: const InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
    );
  }

  Widget _buildLyricsControls(
    LyricsCartridge lyricsCartridge,
    GenericSong track, {
    bool isCompact = false,
    required Color ink,
  }) {
    if (widget.hideHeader || track.isNarration || track.isEpisode) {
      return const SizedBox.shrink();
    }
    final wordState = lyricsCartridge.getState(track, LyricsSyncMode.word);
    final lineState = lyricsCartridge.getState(track, LyricsSyncMode.line);
    final wordAvailable =
        !wordState.hasFetched || wordState.lyrics?.isWordSynced == true;
    final lineAvailable =
        !lineState.hasFetched ||
        lineState.lyrics?.isLineSynced == true ||
        wordState.lyrics?.isWordSynced == true;

    final btnMinSize = isCompact ? 34.0 : 28.0;
    final iconSize = isCompact ? 18.0 : 16.0;
    final hasCustom = lyricsCartridge.hasCustomLyrics(track);

    return Material(
      color: Colors.transparent,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _buildDelayInput(isCompact: isCompact, ink: ink),
          const SizedBox(width: 4),
          LyricsShareButton(
            track: track,
            color: ink.withValues(alpha: 0.85),
            iconSize: iconSize,
            minSize: btnMinSize,
          ),
          const SizedBox(width: 2),
          GenericIconButton(
            icon: Icon(Icons.refresh, size: iconSize),
            color: ink.withValues(alpha: 0.85),
            tooltip: context.l10n.lyricsResetDelay,
            splashRadius: isCompact ? 18 : 16,
            mouseCursor: SystemMouseCursors.click,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(
              minWidth: btnMinSize,
              minHeight: btnMinSize,
            ),
            onPressed: _resetDelay,
          ),
          SizedBox(width: isCompact ? 6 : 8),
          _buildDesktopSyncSelector(
            wordAvailable: wordAvailable,
            lineAvailable: lineAvailable,
            isCompact: isCompact,
            ink: ink,
          ),
          if (_isDesktop && !isCompact) ...[
            SizedBox(width: isCompact ? 4 : 6),
            if (hasCustom) ...[
              GenericIconButton(
                icon: Icon(Icons.delete_outline, size: iconSize),
                color: ink.withValues(alpha: 0.85),
                tooltip: context.l10n.lyricsRevertOnline,
                splashRadius: isCompact ? 18 : 16,
                mouseCursor: SystemMouseCursors.click,
                padding: EdgeInsets.zero,
                constraints: BoxConstraints(
                  minWidth: btnMinSize,
                  minHeight: btnMinSize,
                ),
                onPressed: () =>
                    _handleRemoveCustomLyrics(lyricsCartridge, track),
              ),
              const SizedBox(width: 2),
            ],
            GenericIconButton(
              icon: Icon(
                hasCustom ? Icons.file_upload : Icons.file_upload_outlined,
                size: iconSize,
              ),
              color: hasCustom
                  ? Theme.of(context).colorScheme.primary
                  : ink.withValues(alpha: 0.85),
              tooltip: hasCustom
                  ? context.l10n.lyricsReplaceTtml
                  : '${context.l10n.lyricsImportTtml} (.ttml)',
              splashRadius: isCompact ? 18 : 16,
              mouseCursor: SystemMouseCursors.click,
              padding: EdgeInsets.zero,
              constraints: BoxConstraints(
                minWidth: btnMinSize,
                minHeight: btnMinSize,
              ),
              onPressed: () =>
                  _handleImportTtmlLyrics(lyricsCartridge, track),
            ),
          ] else ...[
            PopupMenuButton<String>(
              icon: Icon(
                Icons.more_vert,
                size: iconSize,
                color: ink.withValues(alpha: 0.85),
              ),
              padding: EdgeInsets.zero,
              constraints: BoxConstraints(
                minWidth: btnMinSize,
                minHeight: btnMinSize,
              ),
              tooltip: context.l10n.lyricsActionsTooltip,
              onSelected: (value) {
                if (value == 'import') {
                  unawaited(_handleImportTtmlLyrics(lyricsCartridge, track));
                } else if (value == 'revert') {
                  unawaited(_handleRemoveCustomLyrics(lyricsCartridge, track));
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem<String>(
                  value: 'import',
                  child: Row(
                    children: [
                      Icon(
                        hasCustom
                            ? Icons.file_upload
                            : Icons.file_upload_outlined,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        hasCustom
                            ? context.l10n.lyricsReplaceTtml
                            : context.l10n.lyricsImportTtml,
                      ),
                    ],
                  ),
                ),
                if (hasCustom)
                  PopupMenuItem<String>(
                    value: 'revert',
                    child: Row(
                      children: [
                        const Icon(Icons.delete_outline, size: 18),
                        const SizedBox(width: 8),
                        Text(context.l10n.lyricsRevertOnline),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDesktopSyncSelector({
    required bool wordAvailable,
    required bool lineAvailable,
    bool isCompact = false,
    required Color ink,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(isCompact ? 8 : 6),
      ),
      padding: EdgeInsets.all(isCompact ? 3 : 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSyncButton(
            icon: Icons.mic,
            mode: LyricsSyncMode.word,
            enabled: wordAvailable,
            tooltip: context.l10n.lyricsSyncWord,
            isCompact: isCompact,
            ink: ink,
          ),
          SizedBox(width: isCompact ? 3 : 2),
          _buildSyncButton(
            icon: Icons.sync,
            mode: LyricsSyncMode.line,
            enabled: lineAvailable,
            tooltip: context.l10n.lyricsSyncLine,
            isCompact: isCompact,
            ink: ink,
          ),
          SizedBox(width: isCompact ? 3 : 2),
          _buildSyncButton(
            icon: Icons.sync_disabled,
            mode: LyricsSyncMode.unsynced,
            enabled: true,
            tooltip: context.l10n.lyricsSyncUnsynced,
            isCompact: isCompact,
            ink: ink,
          ),
        ],
      ),
    );
  }

  Widget _buildSyncButton({
    required IconData icon,
    required LyricsSyncMode mode,
    required bool enabled,
    required String tooltip,
    bool isCompact = false,
    required Color ink,
  }) {
    final isSelected = _syncMode == mode;
    final buttonColor = isSelected
        ? ink.withValues(alpha: 0.18)
        : Colors.transparent;
    final iconColor = !enabled
        ? ink.withValues(alpha: 0.28)
        : isSelected
            ? ink
            : ink.withValues(alpha: 0.65);

    final size = isCompact ? 30.0 : 26.0;
    final iconSize = isCompact ? 16.0 : 15.0;

    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: InkWell(
          borderRadius: BorderRadius.circular(isCompact ? 6 : 4),
          mouseCursor:
              enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onTap: enabled ? () => _onSyncModeChanged(mode) : null,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: buttonColor,
              borderRadius: BorderRadius.circular(isCompact ? 6 : 4),
            ),
            child: Icon(icon, size: iconSize, color: iconColor),
          ),
        ),
      ),
    );
  }

}

class _MobileLyricsPlaybackBar extends StatefulWidget {
  final GenericSong track;
  final Color dominantColor;

  const _MobileLyricsPlaybackBar({
    required this.track,
    required this.dominantColor,
  });

  @override
  State<_MobileLyricsPlaybackBar> createState() =>
      _MobileLyricsPlaybackBarState();
}

class _MobileLyricsPlaybackBarState extends State<_MobileLyricsPlaybackBar> {
  Color _tintedDominantColor(
    Color color,
    WispColors colors, {
    double blend = 0.4,
  }) {
    final hsl = HSLColor.fromColor(color);
    if (colors.isDark) {
      final overlay = hsl
          .withLightness(0.22)
          .withSaturation((hsl.saturation * 0.85).clamp(0.0, 1.0))
          .toColor();
      return Color.lerp(color, overlay, blend) ?? color;
    }
    final pastel = hsl
        .withLightness(blend > 0.5 ? 0.89 : 0.92)
        .withSaturation((hsl.saturation * 0.45).clamp(0.0, 0.55))
        .toColor();
    return Color.lerp(colors.canvas, pastel, blend.clamp(0.55, 0.9)) ?? pastel;
  }

  @override
  Widget build(BuildContext context) {
    final coordinator = context.read<PlaybackCoordinator>();
    final isPlaying = context.select<PlaybackCoordinator, bool>(
      (c) => c.effectiveIsPlaying,
    );

    final durationSecs = widget.track.durationSecs;
    final colors = context.colors;
    final barBackground =
        _tintedDominantColor(widget.dominantColor, colors, blend: 0.7)
            .withValues(alpha: 0.94);
    final barInk = colors.onColor(barBackground);
    final barOnInk = colors.onColor(barInk);

    return ClipRect(
      child: Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
              child: const SizedBox.expand(),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: barBackground,
              border: Border(
                top: BorderSide(
                  color: barInk.withValues(alpha: 0.12),
                  width: 0.5,
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MobileLyricsProgressScrubber(
                      coordinator: coordinator,
                      durationSecs: durationSecs,
                      barInk: barInk,
                    ),
                    const SizedBox(height: 2),
                    // Controls: Skip Backward, Play/Pause, Skip Forward
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        GenericIconButton(
                          icon: const Icon(
                            Icons.skip_previous_rounded,
                            size: 28,
                          ),
                          color: barInk,
                          splashRadius: 22,
                          onPressed: () => coordinator.skipPrevious(),
                        ),
                        const SizedBox(width: 20),
                        Material(
                          color: barInk,
                          shape: const CircleBorder(),
                          elevation: 2,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              if (isPlaying) {
                                coordinator.pause();
                              } else {
                                coordinator.play();
                              }
                            },
                            child: Container(
                              width: 44,
                              height: 44,
                              alignment: Alignment.center,
                              child: Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 26,
                                color: barOnInk,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 20),
                        GenericIconButton(
                          icon: const Icon(Icons.skip_next_rounded, size: 28),
                          color: barInk,
                          splashRadius: 22,
                          onPressed: () => coordinator.skipNext(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileLyricsProgressScrubber extends StatefulWidget {
  final PlaybackCoordinator coordinator;
  final int durationSecs;
  final Color barInk;

  const _MobileLyricsProgressScrubber({
    required this.coordinator,
    required this.durationSecs,
    required this.barInk,
  });

  @override
  State<_MobileLyricsProgressScrubber> createState() =>
      _MobileLyricsProgressScrubberState();
}

class _MobileLyricsProgressScrubberState
    extends State<_MobileLyricsProgressScrubber> {
  double? _dragPositionRatio;

  String _formatMobileDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds
        .remainder(60)
        .toString()
        .padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final prefState = context.select<
      PreferencesProvider,
      ({
        bool freezeProgress,
        BackgroundWidgetBehavior behavior,
        bool throttleFocused,
        int fps,
      })
    >(
      (prefs) => (
        freezeProgress: prefs.pausedBackgroundWidgetsEnabled.contains(
          PausedBackgroundWidget.playerProgressBar,
        ),
        behavior: prefs.backgroundWidgetBehavior,
        throttleFocused: prefs.throttleFocusedPlaybackAnimations,
        fps: prefs.throttledAnimationFps,
      ),
    );
    final barInk = widget.barInk;
    final durationSecs = widget.durationSecs;

    Widget buildProgress(Duration pos) {
      final duration = durationSecs > 0
          ? Duration(seconds: durationSecs)
          : (pos > Duration.zero ? pos : const Duration(seconds: 1));
      final maxMs = duration.inMilliseconds;
      final curMs = pos.inMilliseconds.clamp(0, maxMs);
      final progress =
          _dragPositionRatio ??
          (maxMs > 0 ? (curMs / maxMs).clamp(0.0, 1.0) : 0.0);
      final displayPosition = _dragPositionRatio != null
          ? Duration(milliseconds: (_dragPositionRatio! * maxMs).round())
          : pos;

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GenericSlider(
            value: progress,
            minInteractiveHeight: 44,
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
            activeTrackColor: barInk,
            inactiveTrackColor: barInk.withValues(alpha: 0.22),
            thumbColor: barInk,
            overlayColor: barInk.withValues(alpha: 0.15),
            onChangeStart: (val) {
              setState(() => _dragPositionRatio = val);
            },
            onChanged: (value) {
              setState(() => _dragPositionRatio = value);
            },
            onChangeEnd: (value) {
              final targetMs = (value * maxMs).round();
              widget.coordinator.seek(Duration(milliseconds: targetMs));
              setState(() => _dragPositionRatio = null);
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatMobileDuration(displayPosition),
                  style: TextStyle(
                    color: barInk.withValues(alpha: 0.6),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  _formatMobileDuration(duration),
                  style: TextStyle(
                    color: barInk.withValues(alpha: 0.6),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return RepaintBoundary(
      child: ValueListenableBuilder<Duration>(
        valueListenable: widget.coordinator.effectivePositionListenable,
        builder: (context, position, _) {
          if ((prefState.freezeProgress || prefState.throttleFocused) &&
              _dragPositionRatio == null) {
            return FocusFreezeBuilder<Duration>(
              value: position,
              freezeWhenUnfocused: prefState.freezeProgress,
              throttledFps:
                  prefState.behavior == BackgroundWidgetBehavior.throttle
                  ? prefState.fps
                  : null,
              throttleWhenFocused: prefState.throttleFocused,
              focusedThrottledFps: prefState.throttleFocused
                  ? prefState.fps
                  : null,
              builder: (context, frozenPos) => buildProgress(frozenPos),
            );
          }
          return buildProgress(position);
        },
      ),
    );
  }
}
