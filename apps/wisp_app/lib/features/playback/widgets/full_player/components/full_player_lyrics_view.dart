// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:ui';
import 'package:wisp/core/l10n/l10n.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/lyrics/lyrics_scroll_metrics.dart';
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart'
    as global_audio_player;
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/lyrics/lyrics_shared_widgets.dart';
import 'package:wisp/shared/widgets/lyrics/word_fill_lyrics_line.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/features/playback/widgets/lyrics_share/lyrics_share_dialog.dart';

/// Dedicated full-player lyrics container that resolves synced/unsynced lyrics
/// via [LyricsCartridge] and displays them with [FullPlayerSyncedLyricsView].
class FullPlayerLyricsSection extends StatelessWidget {
  final global_audio_player.WispAudioHandler player;
  final LyricsCartridge lyricsCartridge;
  final double activeFontSize;
  final double inactiveFontSize;
  final Color activeColor;
  final Color? waitingDotColor;
  final double topPadding;

  const FullPlayerLyricsSection({
    super.key,
    required this.player,
    required this.lyricsCartridge,
    this.activeFontSize = 34.0,
    this.inactiveFontSize = 30.0,
    this.activeColor = Colors.white,
    this.waitingDotColor,
    this.topPadding = 24.0,
  });

  @override
  Widget build(BuildContext context) {
    final currentTrack = player.currentTrack;
    if (currentTrack == null) {
      return Center(
        child: Text(
          context.l10n.playerNoTrackPlaying,
          style: TextStyle(color: Colors.grey[400], fontSize: 16),
        ),
      );
    }

    if (currentTrack.isEpisode) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.podcasts_rounded,
                size: 36,
                color: Colors.white.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 10),
              Text(
                context.l10n.lyricsOpenEpisodeTranscript,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.8),
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (currentTrack.isNarration) {
      final transcript = currentTrack.narrationText?.trim();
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
                color: Colors.white.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 12),
              Text(
                hasTranscript
                    ? transcript
                    : context.l10n.lyricsUnavailableDj,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: hasTranscript ? Colors.grey[300] : Colors.grey[400],
                  fontSize: 16,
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
    context.select<
      LyricsCartridge,
      (bool, bool, LyricsFetchState, LyricsFetchState, LyricsFetchState)
    >(
      (c) => (
        c.isInitialized,
        c.hasSources,
        c.getState(currentTrack, LyricsSyncMode.word),
        c.getState(currentTrack, LyricsSyncMode.line),
        c.getState(currentTrack, LyricsSyncMode.unsynced),
      ),
    );
    final syncedState = lyricsCartridge.getState(
      currentTrack,
      LyricsSyncMode.word,
    );
    final lineState = lyricsCartridge.getState(
      currentTrack,
      LyricsSyncMode.line,
    );
    if (!syncedState.isLoading &&
        syncedState.lyrics == null &&
        syncedState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        lyricsCartridge.ensureLyrics(currentTrack, LyricsSyncMode.word);
      });
    }

    lyricsCartridge.ensureDelayLoaded(currentTrack.id);

    final wordLyrics = syncedState.lyrics;
    final syncedLyrics = wordLyrics?.isWordSynced == true
        ? wordLyrics
        : syncedState.hasFetched && !syncedState.isLoading
        ? lineState.lyrics ?? wordLyrics
        : null;
    if ((wordLyrics == null || !wordLyrics.isWordSynced) &&
        !lineState.isLoading &&
        lineState.lyrics == null &&
        lineState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        lyricsCartridge.ensureLyrics(currentTrack, LyricsSyncMode.line);
      });
    }
    final unsyncedState = lyricsCartridge.getState(
      currentTrack,
      LyricsSyncMode.unsynced,
    );
    if (syncedLyrics == null &&
        !unsyncedState.isLoading &&
        unsyncedState.lyrics == null &&
        unsyncedState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        lyricsCartridge.ensureLyrics(currentTrack, LyricsSyncMode.unsynced);
      });
    }

    final lyrics = syncedLyrics ?? unsyncedState.lyrics;
    final isLoading =
        (syncedState.isLoading ||
            lineState.isLoading ||
            unsyncedState.isLoading) &&
        lyrics == null;

    if (lyricsCartridge.isInitialized && !lyricsCartridge.hasSources) {
      return Center(
        child: Text(
          context.l10n.lyricsNoCartridgesAvailable,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey[400], fontSize: 16, height: 1.4),
        ),
      );
    }

    if (isLoading) {
      return const Center(child: WispSpinner(strokeWidth: 2));
    }
    if (lyrics == null || lyrics.lines.isEmpty) {
      final noCartridges = !lyricsCartridge.hasSources;
      return Center(
        child: Text(
          noCartridges
              ? context.l10n.lyricsNoCartridgesAvailable
              : context.l10n.lyricsNoneFound,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey[400], fontSize: 16, height: 1.4),
        ),
      );
    }

    final normalizedLyrics = removeEmptyLyricsLines(lyrics);
    if (normalizedLyrics.lines.isEmpty) {
      final noCartridges = !lyricsCartridge.hasSources;
      return Center(
        child: Text(
          noCartridges
              ? context.l10n.lyricsNoCartridgesAvailable
              : context.l10n.lyricsNoneFound,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey[400], fontSize: 16, height: 1.4),
        ),
      );
    }
    final lyricsRenderMode = normalizedLyrics.isWordSynced
        ? LyricsSyncMode.word
        : normalizedLyrics.syncMode;

    return FullPlayerSyncedLyricsView(
      key: ValueKey<String>('${currentTrack.id}_${normalizedLyrics.syncMode}'),
      lyrics: normalizedLyrics,
      lyricsRenderMode: lyricsRenderMode,
      currentTrack: currentTrack,
      player: player,
      lyricsCartridge: lyricsCartridge,
      activeFontSize: activeFontSize,
      inactiveFontSize: inactiveFontSize,
      activeColor: activeColor,
      waitingDotColor: waitingDotColor,
      topPadding: topPadding,
    );
  }
}

class FullPlayerSyncedLyricsView extends StatefulWidget {
  final LyricsResult lyrics;
  final LyricsSyncMode lyricsRenderMode;
  final GenericSong currentTrack;
  final global_audio_player.WispAudioHandler player;
  final LyricsCartridge lyricsCartridge;
  final double activeFontSize;
  final double inactiveFontSize;
  final Color activeColor;
  final Color? waitingDotColor;
  final double topPadding;

  const FullPlayerSyncedLyricsView({
    super.key,
    required this.lyrics,
    required this.lyricsRenderMode,
    required this.currentTrack,
    required this.player,
    required this.lyricsCartridge,
    this.activeFontSize = 34.0,
    this.inactiveFontSize = 30.0,
    this.activeColor = Colors.white,
    this.waitingDotColor,
    this.topPadding = 24.0,
  });

  @override
  State<FullPlayerSyncedLyricsView> createState() =>
      _FullPlayerSyncedLyricsViewState();
}

class _FullPlayerSyncedLyricsViewState extends State<FullPlayerSyncedLyricsView>
    with SingleTickerProviderStateMixin {
  final GlobalKey _listKey = GlobalKey();
  late final ScrollController _scrollController = ScrollController();
  late List<GlobalKey> _lineKeys;
  late List<ValueNotifier<LyricsFrame>> _lineTimingNotifiers;
  Ticker? _positionTicker;
  bool _listeningToClock = false;
  VoidCallback? _focusListener;
  PlaybackCoordinator? _coordinatorRef;
  bool _freezeWhenUnfocused = false;
  BackgroundWidgetBehavior _backgroundBehavior = BackgroundWidgetBehavior.pause;
  bool _throttleFocused = false;
  bool _tickerEnabled = true;
  int _currentLineIndex = -1;
  Set<int> _currentActiveIndices = {};
  int? _previousWaitingDotsIndex;
  int _lastFocusIndex = -1;
  int? _lastNotifiedDelayMs;
  double _lastNotifiedFadeOut = -1.0;
  double _lastNotifiedWaitingProgress = -1.0;
  int _lastBgActiveMask = 0;
  LyricsResult? _timingWindowLyrics;
  int? _timingWindowDelayMs;
  int _timingWindowStartMs = 0;
  int _timingWindowEndMs = -1;
  final ValueNotifier<int> _effectivePositionMsNotifier = ValueNotifier<int>(0);
  bool _userInteracting = false;
  bool _autoScrollPaused = false;
  int _programmaticScrollDepth = 0;
  Timer? _resumeAutoScrollTimer;
  final LyricsScrollLayoutEstimator _scrollEstimator =
      LyricsScrollLayoutEstimator();
  int _scrollGeneration = 0;
  double _lastViewportWidth = 0.0;
  double _lastViewportHeight = 0.0;

  @override
  void initState() {
    super.initState();
    _initLines();
    _setupFocusListener();
    _startTicker();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateCurrentLine();
      final focusIndex = _lastFocusIndex >= 0 ? _lastFocusIndex : 0;
      _scrollToLine(focusIndex, instant: true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    try {
      final coordinator = context.read<PlaybackCoordinator>();
      if (!identical(_coordinatorRef, coordinator)) {
        _coordinatorRef?.removeListener(_handleCoordinatorChanged);
        _coordinatorRef = coordinator;
        _coordinatorRef?.addListener(_handleCoordinatorChanged);
      }
    } catch (_) {}
    _syncTickerState();
  }

  void _handleCoordinatorChanged() {
    if (!mounted) return;
    _syncTickerState();
    if (!(_coordinatorRef?.effectiveIsPlaying ?? false)) {
      _updateCurrentLine();
    }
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
    if (!_tickerEnabled ||
        !(_coordinatorRef?.effectiveIsPlaying ?? false) ||
        widget.lyricsRenderMode == LyricsSyncMode.unsynced ||
        (_freezeWhenUnfocused &&
            _backgroundBehavior == BackgroundWidgetBehavior.pause &&
            !AppFocusService.instance.isFocused.value)) {
      _detachClock();
      return;
    }
    _updateCurrentLine();
  }

  void _syncTickerState() {
    final isPlaying = _coordinatorRef?.effectiveIsPlaying ?? false;
    final pausedForFocus =
        _freezeWhenUnfocused &&
        _backgroundBehavior == BackgroundWidgetBehavior.pause &&
        !AppFocusService.instance.isFocused.value;
    final canTick =
        _tickerEnabled &&
        isPlaying &&
        widget.lyricsRenderMode != LyricsSyncMode.unsynced &&
        !pausedForFocus;
    if (canTick) {
      if (_shouldThrottleClock) {
        _positionTicker?.stop();
        _attachClock();
      } else {
        _detachClock();
        if (_positionTicker != null && !_positionTicker!.isActive) {
          _positionTicker!.start();
        }
      }
    } else {
      _positionTicker?.stop();
      _detachClock();
    }
  }

  void _setupFocusListener() {
    _focusListener = () {
      if (!mounted) return;
      final isFocused = AppFocusService.instance.isFocused.value;
      _syncTickerState();
      if (isFocused) {
        _updateCurrentLine();
        if (!_userInteracting &&
            _lastFocusIndex >= 0 &&
            widget.lyricsRenderMode != LyricsSyncMode.unsynced) {
          _scrollToLine(_lastFocusIndex);
        }
      }
    };
    AppFocusService.instance.isFocused.addListener(_focusListener!);
  }

  void _initLines() {
    _lineKeys = List.generate(widget.lyrics.lines.length, (_) => GlobalKey());
    final delayMs =
        (widget.lyricsCartridge.getDelaySecondsCached(widget.currentTrack.id) *
                1000)
            .round();
    final initialPos = _effectivePositionMs(delayMs);
    final initialTiming = widget.lyricsRenderMode != LyricsSyncMode.unsynced
        ? resolveSyncedLyricsTiming(widget.lyrics.lines, initialPos)
        : null;
    final initialFrame = LyricsFrame(
      activeIndex: initialTiming?.activeIndex ?? 0,
      activeIndices: initialTiming?.activeIndices ?? const {0},
      timing: initialTiming,
      positionMs: initialPos,
      delayMs: delayMs,
    );
    _lineTimingNotifiers = List.generate(
      widget.lyrics.lines.length,
      (_) => ValueNotifier<LyricsFrame>(initialFrame),
    );
  }

  void _disposeLines() {
    for (final notifier in _lineTimingNotifiers) {
      notifier.dispose();
    }
  }

  @override
  void didUpdateWidget(FullPlayerSyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentTrack.id != oldWidget.currentTrack.id ||
        widget.lyrics.lines.length != oldWidget.lyrics.lines.length ||
        widget.lyricsRenderMode != oldWidget.lyricsRenderMode) {
      _resumeAutoScrollTimer?.cancel();
      _userInteracting = false;
      _disposeLines();
      _currentLineIndex = -1;
      _currentActiveIndices = {};
      _previousWaitingDotsIndex = null;
      _lastFocusIndex = -1;
      _lastNotifiedDelayMs = null;
      _lastNotifiedFadeOut = -1.0;
      _lastNotifiedWaitingProgress = -1.0;
      _timingWindowEndMs = -1;
      _initLines();
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
  }

  @override
  void dispose() {
    if (_focusListener != null) {
      AppFocusService.instance.isFocused.removeListener(_focusListener!);
      _focusListener = null;
    }
    _coordinatorRef?.removeListener(_handleCoordinatorChanged);
    _resumeAutoScrollTimer?.cancel();
    _detachClock();
    _positionTicker?.dispose();
    _disposeLines();
    _effectivePositionMsNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _startTicker() {
    _positionTicker?.dispose();
    _positionTicker = createTicker((_) {
      if (!mounted) return;
      if (_freezeWhenUnfocused && !AppFocusService.instance.isFocused.value) {
        return;
      }
      if (!(_coordinatorRef?.effectiveIsPlaying ?? true)) {
        _positionTicker?.stop();
        return;
      }
      _updateCurrentLine();
    });
    _syncTickerState();
  }

  int _effectivePositionMs(int delayMs) {
    final coordinator =
        _coordinatorRef ?? (mounted ? context.read<PlaybackCoordinator>() : null);
    final basePos = coordinator?.effectiveInterpolatedPosition.inMilliseconds ?? 0;
    final adjusted = basePos - delayMs;
    return adjusted < 0 ? 0 : adjusted;
  }

  void _updateCurrentLine() {
    final delayMs =
        (widget.lyricsCartridge.getDelaySecondsCached(widget.currentTrack.id) *
                1000)
            .round();
    final effectivePosition = _effectivePositionMs(delayMs);
    if (_effectivePositionMsNotifier.value != effectivePosition) {
      _effectivePositionMsNotifier.value = effectivePosition;
    }

    if (widget.lyricsRenderMode == LyricsSyncMode.unsynced) {
      final newIndex = widget.lyrics.lines.isEmpty ? -1 : 0;
      if (newIndex != _currentLineIndex) {
        _currentLineIndex = newIndex;
        _currentActiveIndices = {0};
        _previousWaitingDotsIndex = null;
        _timingWindowEndMs = -1;
        _notifyTimingLines(const LyricsFrame.unsynced());
      }
      return;
    }

    if (identical(_timingWindowLyrics, widget.lyrics) &&
        _timingWindowDelayMs == delayMs &&
        effectivePosition >= _timingWindowStartMs &&
        effectivePosition < _timingWindowEndMs) {
      return;
    }

    final timing = resolveSyncedLyricsTiming(
      widget.lyrics.lines,
      effectivePosition,
    );
    final stableWindow = computeStableTimingWindow(
      widget.lyrics.lines,
      timing,
      effectivePosition,
    );
    if (stableWindow != null) {
      _timingWindowLyrics = widget.lyrics;
      _timingWindowDelayMs = delayMs;
      _timingWindowStartMs = stableWindow.startMs;
      _timingWindowEndMs = stableWindow.endMs;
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
      if (i >= 0 &&
          i < widget.lyrics.lines.length &&
          widget.lyrics.lines[i].hasBackground) {
        final line = widget.lyrics.lines[i];
        for (var b = 0; b < line.background.length; b++) {
          final bg = line.background[b];
          final bgStart = bg.startTimeMs;
          int? resolvedBgEnd = bg.endTimeMs;
          if (resolvedBgEnd == null && bg.words.isNotEmpty) {
            final lastWord = bg.words.last;
            resolvedBgEnd = lastWord.endTimeMs ?? (lastWord.startTimeMs + 800);
          }
          resolvedBgEnd ??= (line.endTimeMs ?? (bgStart + 2000));
          if (effectivePosition >= bgStart &&
              effectivePosition < resolvedBgEnd) {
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
        !indicesChanged) {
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

    final focusIndex = timing.activeIndices.isNotEmpty
        ? timing.activeIndices.last
        : (timing.activeIndex >= 0
              ? timing.activeIndex
              : (timing.nextIndex ?? timing.previousIndex ?? 0));

    _notifyTimingLines(
      frame,
      previousActiveIndices: previousActiveIndices,
      previousIndex: previousIndex,
      previousWaitingDotsIndex: previousWaitingDotsIndex,
    );

    if (focusIndex != _lastFocusIndex) {
      _lastFocusIndex = focusIndex;
      if (!_userInteracting) {
        _scrollToLine(focusIndex);
      }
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

  void _configureEstimator(double viewportWidth) {
    _scrollEstimator.configure(
      lyricsIdentity: widget.lyrics,
      lines: widget.lyrics.lines,
      contentWidth: viewportWidth.clamp(1.0, double.infinity),
      inactiveFontSize: widget.inactiveFontSize,
      activeFontSize: widget.activeFontSize,
      verticalPadding: 24.0,
      backgroundTopSpacing: 2.0,
      leadLineHeight: 1.1,
      backgroundLineHeight: 1.2,
      inactiveFontWeight: FontWeight.w600,
      activeFontWeight: FontWeight.w700,
      textScaler: MediaQuery.textScalerOf(context),
    );
  }

  void _scrollToLine(int focusIndex, {bool instant = false, int retries = 3}) {
    final generation = ++_scrollGeneration;
    _scrollToLineInternal(
      focusIndex,
      generation: generation,
      instant: instant,
      retries: retries,
    );
  }

  void _scrollToLineInternal(
    int focusIndex, {
    required int generation,
    required bool instant,
    required int retries,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _scrollGeneration) return;
      if (!_scrollController.hasClients) return;
      if (_userInteracting || _autoScrollPaused) return;
      if (focusIndex < 0 || focusIndex >= _lineKeys.length) return;
      final listContext = _listKey.currentContext;
      final listBox = listContext?.findRenderObject() as RenderBox?;
      final lineContext = _lineKeys[focusIndex].currentContext;
      final lineBox = lineContext?.findRenderObject() as RenderBox?;
      if (lineBox == null ||
          listBox == null ||
          !lineBox.hasSize ||
          !listBox.hasSize) {
        if (retries > 0) {
          final pos = _scrollController.position;
          final estimatedOffset = _scrollEstimator
              .estimateScrollOffset(
                index: focusIndex,
                topPadding: widget.topPadding,
                viewportHeight: pos.viewportDimension,
                anchorMode: LyricsScrollAnchorMode.topBiased,
                topAnchorPadding: widget.topPadding,
                topMargin: 12.0,
                bottomMargin: 24.0,
              )
              .clamp(pos.minScrollExtent, pos.maxScrollExtent);
          if ((_scrollController.offset - estimatedOffset).abs() > 1.0) {
            _runProgrammaticJump(estimatedOffset);
          }
          _scrollToLineInternal(
            focusIndex,
            generation: generation,
            instant: instant,
            retries: retries - 1,
          );
        }
        return;
      }

      final viewportGlobalTop = listBox.localToGlobal(Offset.zero).dy;
      final lineGlobalTop = lineBox.localToGlobal(Offset.zero).dy;
      final lineTopInViewport = lineGlobalTop - viewportGlobalTop;
      _scrollEstimator.recordMeasuredHeight(focusIndex, lineBox.size.height);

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

      final clampedOffset = computeLyricsTargetScrollOffset(
        currentOffset: _scrollController.offset,
        viewportHeight: _scrollController.position.viewportDimension,
        minScrollExtent: _scrollController.position.minScrollExtent,
        maxScrollExtent: _scrollController.position.maxScrollExtent,
        primaryLineTopInViewport: lineTopInViewport,
        primaryLineHeight: lineBox.size.height,
        activeSpanTopInViewport: spanTop,
        activeSpanBottomInViewport: spanBottom,
        anchorMode: LyricsScrollAnchorMode.topBiased,
        topAnchorPadding: widget.topPadding,
        topMargin: 12.0,
        bottomMargin: 24.0,
      );

      if ((_scrollController.offset - clampedOffset).abs() < 2.0) {
        return;
      }

      if (instant) {
        _runProgrammaticJump(clampedOffset);
      } else {
        unawaited(
          _runProgrammaticAnimateTo(
            clampedOffset,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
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

  @override
  Widget build(BuildContext context) {
    final prefState = context.select<
      PreferencesProvider,
      ({bool checked, BackgroundWidgetBehavior behavior, bool throttleFocused})
    >(
      (prefs) => (
        checked: prefs.pausedBackgroundWidgetsEnabled.contains(
          PausedBackgroundWidget.lyricsFullscreen,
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
      _syncTickerState();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final bottomPadding = constraints.maxHeight * 0.75;
        final viewportChanged =
            _lastViewportWidth > 0 &&
            _lastViewportHeight > 0 &&
            ((_lastViewportWidth - constraints.maxWidth).abs() > 2.0 ||
                (_lastViewportHeight - constraints.maxHeight).abs() > 2.0);
        _lastViewportWidth = constraints.maxWidth;
        _lastViewportHeight = constraints.maxHeight;
        _configureEstimator(constraints.maxWidth);
        if (viewportChanged &&
            !_userInteracting &&
            !_autoScrollPaused &&
            widget.lyricsRenderMode != LyricsSyncMode.unsynced &&
            _lastFocusIndex >= 0) {
          _scrollToLine(_lastFocusIndex, instant: true, retries: 2);
        }

        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (_programmaticScrollDepth > 0 &&
                  !(notification is ScrollStartNotification &&
                      notification.dragDetails != null)) {
                return false;
              }
              if (notification is ScrollStartNotification &&
                  notification.dragDetails != null) {
                _userInteracting = true;
                _autoScrollPaused = true;
                _resumeAutoScrollTimer?.cancel();
              } else if (notification is UserScrollNotification) {
                if (notification.direction != ScrollDirection.idle) {
                  _userInteracting = true;
                  _autoScrollPaused = true;
                  _resumeAutoScrollTimer?.cancel();
                } else if (_userInteracting) {
                  _userInteracting = false;
                  _resumeAutoScrollTimer?.cancel();
                  if (widget.lyricsRenderMode != LyricsSyncMode.unsynced) {
                    _resumeAutoScrollTimer = Timer(
                      const Duration(seconds: 4),
                      () {
                        if (!mounted ||
                            widget.lyricsRenderMode ==
                                LyricsSyncMode.unsynced) {
                          return;
                        }
                        _autoScrollPaused = false;
                        final focusIndex = _lastFocusIndex >= 0
                            ? _lastFocusIndex
                            : 0;
                        _scrollToLine(focusIndex);
                      },
                    );
                  }
                }
              } else if (notification is ScrollEndNotification) {
                if (_userInteracting) {
                  _userInteracting = false;
                  _resumeAutoScrollTimer?.cancel();
                  if (widget.lyricsRenderMode != LyricsSyncMode.unsynced) {
                    _resumeAutoScrollTimer = Timer(
                      const Duration(seconds: 4),
                      () {
                        if (!mounted ||
                            widget.lyricsRenderMode ==
                                LyricsSyncMode.unsynced) {
                          return;
                        }
                        _autoScrollPaused = false;
                        final focusIndex = _lastFocusIndex >= 0
                            ? _lastFocusIndex
                            : 0;
                        _scrollToLine(focusIndex);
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
                itemCount: widget.lyrics.lines.length + 1,
              padding: EdgeInsets.fromLTRB(
                0,
                widget.topPadding,
                0,
                bottomPadding,
              ),
              itemBuilder: (context, index) {
                if (index == widget.lyrics.lines.length) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.sidebarLyricsProvidedBy(
                            widget.lyrics.cartridgeLabel,
                          ),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 12,
                          ),
                          textAlign: TextAlign.left,
                        ),
                        if (widget.lyrics.attribution != null &&
                            widget.lyrics.attribution!.trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          _buildAttributionText(
                            widget.lyrics.attribution!,
                            baseStyle: TextStyle(
                              color: Colors.white.withValues(alpha: 0.5),
                              fontSize: 11,
                            ),
                            linkStyle: const TextStyle(
                              color: Colors.white,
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
                return _FullPlayerLyricsLineItem(
                  key: ValueKey<String>('fp-lyrics-line-$index'),
                  contentKey: _lineKeys[index],
                  line: widget.lyrics.lines[index],
                  index: index,
                  syncMode: widget.lyricsRenderMode,
                  frameListenable: _lineTimingNotifiers[index],
                  positionMsListenable: _effectivePositionMsNotifier,
                  activeFontSize: widget.activeFontSize,
                  inactiveFontSize: widget.inactiveFontSize,
                  activeColor: widget.activeColor,
                  waitingDotColor: widget.waitingDotColor ?? Colors.white,
                  pauseWhenUnfocused: _freezeWhenUnfocused,
                  onSeek: (position) {
                    _resumeAutoScrollTimer?.cancel();
                    _userInteracting = false;
                    _lastFocusIndex = index;
                    _scrollToLine(index);
                    unawaited(
                      context.read<PlaybackCoordinator>().seek(position),
                    );
                  },
                  onLongPress: widget.player.currentTrack == null
                      ? null
                      : () => unawaited(
                          openLyricsShareDialog(
                            context,
                            track: widget.player.currentTrack!,
                            lyrics: widget.lyrics,
                            initialLineIndex: index,
                          ),
                        ),
                );
              },
            ),
            ),
          ),
        );
      },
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
}

class _FullPlayerLyricsLineItem extends StatefulWidget {
  final LyricsLine line;
  final int index;
  final LyricsSyncMode syncMode;
  final ValueListenable<LyricsFrame> frameListenable;
  final ValueListenable<int>? positionMsListenable;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onLongPress;
  final double activeFontSize;
  final double inactiveFontSize;
  final Color activeColor;
  final Color waitingDotColor;
  final bool pauseWhenUnfocused;
  final GlobalKey? contentKey;

  const _FullPlayerLyricsLineItem({
    super.key,
    required this.line,
    required this.index,
    required this.syncMode,
    required this.frameListenable,
    this.positionMsListenable,
    required this.onSeek,
    this.onLongPress,
    required this.activeFontSize,
    required this.inactiveFontSize,
    required this.activeColor,
    required this.waitingDotColor,
    this.pauseWhenUnfocused = true,
    this.contentKey,
  });

  @override
  State<_FullPlayerLyricsLineItem> createState() =>
      _FullPlayerLyricsLineItemState();
}

class _FullPlayerLyricsLineItemState extends State<_FullPlayerLyricsLineItem> {
  late List<List<TextSelection>> _bgWordRanges;
  late List<LyricsLine> _cachedBgLines;

  String _formatBgContent(String content) =>
      formatBackgroundVocalContent(content);

  @override
  void initState() {
    super.initState();
    _initRanges();
  }

  @override
  void didUpdateWidget(_FullPlayerLyricsLineItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.line != oldWidget.line) {
      _initRanges();
    }
  }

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
      builder: (context, frame, _) {
        final isSynced = widget.syncMode != LyricsSyncMode.unsynced;
        final timing = frame.timing;
        final anchorIndex = frame.activeIndex >= 0
            ? frame.activeIndex
            : (timing?.nextIndex ?? timing?.previousIndex ?? 0);
        final distance = (widget.index - anchorIndex).abs();
        final isLineActive =
            !isSynced ||
            frame.activeIndices.contains(widget.index) ||
            frame.activeIndex == widget.index;

        var opacity = (!isSynced || isLineActive)
            ? 1.0
            : (1.0 - (distance * 0.22)).clamp(0.16, 0.72);
        var fontSize = (!isSynced || isLineActive)
            ? widget.activeFontSize
            : widget.inactiveFontSize;
        var fontWeight = (!isSynced || isLineActive)
            ? FontWeight.w700
            : FontWeight.w600;
        var color = (!isSynced || isLineActive)
            ? widget.activeColor
            : Colors.grey[500]!;

        if (isSynced &&
            timing != null &&
            !isLineActive &&
            timing.shouldFadePreviousLine &&
            timing.previousIndex == widget.index &&
            timing.nextIndex != null) {
          opacity = lerpDouble(1.0, 0.72, timing.fadeOutProgress)!;
          fontSize = lerpDouble(
            widget.activeFontSize,
            widget.inactiveFontSize,
            timing.fadeOutProgress,
          )!;
          fontWeight = timing.fadeOutProgress < 0.55
              ? FontWeight.w700
              : FontWeight.w600;
          color = Color.lerp(
            widget.activeColor,
            Colors.grey[500],
            timing.fadeOutProgress,
          )!;
        }

        final baseStyle = TextStyle(
          color: color.withValues(alpha: (color.a * opacity).clamp(0.0, 1.0)),
          fontSize: fontSize,
          fontWeight: fontWeight,
          height: 1.1,
        );
        final defaultTextStyle = DefaultTextStyle.of(context).style;
        final effectiveBaseStyle = defaultTextStyle.merge(baseStyle);

        final isRight = widget.line.isRightSpeaker;
        final textAlign = isRight ? TextAlign.right : TextAlign.left;
        final alignment = isRight
            ? Alignment.centerRight
            : Alignment.centerLeft;

        final Widget textContent;
        if (isLineActive &&
            widget.syncMode == LyricsSyncMode.word &&
            widget.line.hasWordTiming) {
          textContent = WordFillLyricsLine(
            line: widget.line,
            positionMs:
                widget.positionMsListenable == null ? frame.positionMs : null,
            positionMsListenable: widget.positionMsListenable,
            textStyle: effectiveBaseStyle,
            activeColor: widget.activeColor.withValues(alpha: opacity),
            inactiveColor: widget.activeColor.withValues(alpha: 0.45 * opacity),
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

        final inactiveBgColor =
            Color.lerp(Colors.grey[500]!, Colors.black, 0.2) ??
            Colors.grey[600]!;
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
                fontSize: fontSize,
                activeColor: widget.activeColor,
                inactiveColor: inactiveBgColor,
                isRight: isRight,
                textAlign: textAlign,
                topSpacing: 2,
                pauseWhenUnfocused: widget.pauseWhenUnfocused,
              )
            : null;

        final canSeek = isSynced && widget.line.startTimeMs > 0;

        final fullContent = backgroundContent == null
            ? textContent
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: isRight
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [textContent, backgroundContent],
              );

        final lineWidget = Padding(
          key: widget.contentKey,
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            mouseCursor: canSeek
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onTap: canSeek
                ? () => widget.onSeek(
                    Duration(
                      milliseconds: widget.line.startTimeMs + frame.delayMs,
                    ),
                  )
                : null,
            onLongPress: widget.onLongPress,
            child: Align(alignment: alignment, child: fullContent),
          ),
        );

        final showWaitingDots =
            isSynced &&
            timing != null &&
            timing.showWaitingDots &&
            timing.nextIndex == widget.index;

        if (!showWaitingDots) {
          return lineWidget;
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: isRight
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            _buildWaitingDots(timing.progressToNext, isRight: isRight),
            lineWidget,
          ],
        );
      },
    );
  }

  Widget _buildWaitingDots(double progress, {required bool isRight}) {
    return LyricsWaitingDots(
      progress: progress,
      color: widget.waitingDotColor,
      isRight: isRight,
      dotSize: 13.0,
      minOpacity: 0.2,
      verticalPadding: 12,
    );
  }
}
