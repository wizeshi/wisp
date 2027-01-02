// Copyright © 2026 wizeshi

import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/lyrics/lyrics_scroll_metrics.dart'
    show formatBackgroundVocalContent;
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/services/system/app_focus_service.dart';
import 'package:wisp/services/system/throttled_animation_clock.dart';
import 'package:wisp/shared/widgets/lyrics/lyrics_shared_widgets.dart';
import 'package:wisp/shared/widgets/lyrics/word_fill_lyrics_line.dart';

class AnimatedLyricsPreviewList extends StatefulWidget {
  final List<LyricsLine> lines;
  final TextStyle textStyle;
  final EdgeInsetsGeometry itemPadding;
  final int? maxLines;
  final TextOverflow overflow;
  final Duration duration;
  final String? resetKey;
  final int? currentPositionMs;
  final ValueListenable<int>? positionMsListenable;
  final Color? activeWordColor;
  final Color? inactiveWordColor;
  final bool enableWordFill;
  final bool pauseWhenUnfocused;
  final Set<int>? activeIndices;
  final bool isSynced;

  const AnimatedLyricsPreviewList({
    super.key,
    required this.lines,
    required this.textStyle,
    this.itemPadding = const EdgeInsets.only(bottom: 6),
    this.maxLines,
    this.overflow = TextOverflow.visible,
    this.duration = const Duration(milliseconds: 190),
    this.resetKey,
    this.currentPositionMs,
    this.positionMsListenable,
    this.activeWordColor,
    this.inactiveWordColor,
    this.enableWordFill = true,
    this.pauseWhenUnfocused = true,
    this.activeIndices,
    this.isSynced = true,
  });

  @override
  State<AnimatedLyricsPreviewList> createState() =>
      _AnimatedLyricsPreviewListState();
}

class _AnimatedLyricsPreviewListState extends State<AnimatedLyricsPreviewList>
    with SingleTickerProviderStateMixin {
  GlobalKey<AnimatedListState> _listKey = GlobalKey<AnimatedListState>();
  List<LyricsLine> _items = [];
  String? _currentResetKey;
  int _updateToken = 0;

  final ValueNotifier<int> _internalPositionMs = ValueNotifier<int>(0);
  Ticker? _ticker;
  bool _tickerEnabled = true;
  bool _listeningToClock = false;
  PlaybackCoordinator? _coordinatorRef;
  ValueListenable<Duration>? _coordinatorPositionRef;
  LyricsCartridge? _lyricsCartridgeRef;
  WispAudioHandler? _audioHandlerRef;
  PreferencesProvider? _prefsRef;

  bool get _needsInternalTicker =>
      widget.positionMsListenable == null &&
      widget.isSynced &&
      widget.enableWordFill &&
      _coordinatorRef != null;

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

  ValueListenable<int>? get _effectivePositionListenable =>
      widget.positionMsListenable ??
      (_needsInternalTicker ? _internalPositionMs : null);

  int _readEffectiveInterpolatedMs() {
    final coordinator = _coordinatorRef;
    if (coordinator == null) return _internalPositionMs.value;
    final basePosMs = coordinator.effectiveInterpolatedPosition.inMilliseconds;
    final trackId = _audioHandlerRef?.currentTrack?.id;
    final delaySeconds = (trackId != null && _lyricsCartridgeRef != null)
        ? _lyricsCartridgeRef!.getDelaySecondsCached(trackId)
        : 0.0;
    return math.max(0, basePosMs - (delaySeconds * 1000).round());
  }

  void _updateRefs() {
    try {
      final coordinator = context.read<PlaybackCoordinator>();
      if (!identical(_coordinatorRef, coordinator)) {
        _coordinatorRef?.removeListener(_syncTickerState);
        _coordinatorPositionRef?.removeListener(_onCoordinatorPositionTick);
        _coordinatorRef = coordinator;
        _coordinatorPositionRef = coordinator.effectivePositionListenable;
        _coordinatorRef?.addListener(_syncTickerState);
        _coordinatorPositionRef?.addListener(_onCoordinatorPositionTick);
      }
    } catch (_) {
      _coordinatorRef?.removeListener(_syncTickerState);
      _coordinatorPositionRef?.removeListener(_onCoordinatorPositionTick);
      _coordinatorRef = null;
      _coordinatorPositionRef = null;
    }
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

  void _onCoordinatorPositionTick() {
    if (!_needsInternalTicker || _shouldFreezeForFocus) return;
    _internalPositionMs.value = _readEffectiveInterpolatedMs();
  }

  void _handleFocusChanged() {
    _syncTickerState();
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

  void _onTick(Duration _) {
    if (!mounted) return;
    if (!_needsInternalTicker || !_tickerEnabled || _shouldFreezeForFocus) {
      _ticker?.stop();
      return;
    }
    _internalPositionMs.value = _readEffectiveInterpolatedMs();
  }

  void _onClockTick() {
    if (!mounted) return;
    if (!_needsInternalTicker || !_tickerEnabled || _shouldFreezeForFocus) {
      _detachClock();
      return;
    }
    _internalPositionMs.value = _readEffectiveInterpolatedMs();
  }

  void _syncTickerState() {
    if (!_needsInternalTicker) {
      _ticker?.stop();
      _detachClock();
      return;
    }

    final coordinator = _coordinatorRef!;
    final isPlaying = coordinator.effectiveIsPlaying;
    if (!_shouldFreezeForFocus) {
      _internalPositionMs.value = _readEffectiveInterpolatedMs();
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

  @override
  void initState() {
    super.initState();
    _currentResetKey = widget.resetKey;
    _items = List<LyricsLine>.from(widget.lines);
    AppFocusService.instance.isFocused.addListener(_handleFocusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _updateRefs();
    _syncTickerState();
  }

  @override
  void didUpdateWidget(covariant AnimatedLyricsPreviewList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionMsListenable != widget.positionMsListenable ||
        oldWidget.isSynced != widget.isSynced ||
        oldWidget.enableWordFill != widget.enableWordFill ||
        oldWidget.pauseWhenUnfocused != widget.pauseWhenUnfocused) {
      _syncTickerState();
    }
    if (widget.resetKey != _currentResetKey) {
      _currentResetKey = widget.resetKey;
      _items = List<LyricsLine>.from(widget.lines);
      _listKey = GlobalKey<AnimatedListState>();
      return;
    }

    _syncLines(widget.lines);
  }

  @override
  void dispose() {
    AppFocusService.instance.isFocused.removeListener(_handleFocusChanged);
    _coordinatorRef?.removeListener(_syncTickerState);
    _coordinatorPositionRef?.removeListener(_onCoordinatorPositionTick);
    _prefsRef?.removeListener(_syncTickerState);
    _detachClock();
    _ticker?.dispose();
    _internalPositionMs.dispose();
    super.dispose();
  }

  bool _isSameLine(LyricsLine a, LyricsLine b) {
    return a.startTimeMs == b.startTimeMs &&
        a.content == b.content &&
        a.speaker == b.speaker &&
        a.words.length == b.words.length &&
        a.background.length == b.background.length;
  }

  bool _isShiftForward(List<LyricsLine> oldLines, List<LyricsLine> newLines) {
    if (oldLines.length != newLines.length || oldLines.isEmpty) return false;
    if (oldLines.length == 1) {
      return !_isSameLine(oldLines.first, newLines.first);
    }
    return _isSameLine(oldLines[1], newLines.first);
  }

  void _syncLines(List<LyricsLine> newLines) {
    _updateToken += 1;
    final token = _updateToken;
    if (_items.length == newLines.length && _items.isNotEmpty) {
      var allSame = true;
      for (var i = 0; i < _items.length; i++) {
        if (!_isSameLine(_items[i], newLines[i])) {
          allSame = false;
          break;
        }
      }
      if (allSame) return;
    } else if (_items.isEmpty && newLines.isEmpty) {
      return;
    }

    if (_isShiftForward(_items, newLines)) {
      final listState = _listKey.currentState;
      if (listState == null) {
        _items = List<LyricsLine>.from(newLines);
        return;
      }

      final removedLine = _items.first;
      final previousLength = _items.length;
      final newTailLine = newLines.last;

      _items.removeAt(0);
      for (var i = 0; i < _items.length; i++) {
        _items[i] = newLines[i];
      }
      _items.add(newTailLine);

      listState.removeItem(
        0,
        (context, animation) =>
            _buildAnimatedItem(removedLine, animation, isRemoving: true),
        duration: widget.duration,
      );

      if (!mounted || token != _updateToken) return;
      _listKey.currentState?.insertItem(
        previousLength - 1,
        duration: widget.duration,
      );
      return;
    }

    _items = List<LyricsLine>.from(newLines);
    _listKey = GlobalKey<AnimatedListState>();
  }

  bool _isIndexActive(int index) {
    if (!widget.isSynced) return false;
    final set = widget.activeIndices;
    if (set != null) {
      return set.contains(index);
    }
    return index == 0;
  }

  Widget _buildAnimatedItem(
    LyricsLine line,
    Animation<double> animation, {
    required bool isRemoving,
    bool isActive = false,
  }) {
    final progress = isRemoving ? ReverseAnimation(animation) : animation;
    final isRight = line.isRightSpeaker;

    final slideAnimation = isRemoving
        ? Tween<Offset>(
            begin: Offset.zero,
            end: const Offset(0, -0.32),
          ).animate(
            CurvedAnimation(
              parent: progress,
              curve: Curves.easeInOutCubicEmphasized,
            ),
          )
        : Tween<Offset>(begin: const Offset(0, 0.28), end: Offset.zero).animate(
            CurvedAnimation(parent: progress, curve: Curves.easeOutCubic),
          );

    final opacityAnimation = isRemoving
        ? Tween<double>(begin: 1, end: 0).animate(
            CurvedAnimation(parent: progress, curve: Curves.easeInCubic),
          )
        : CurvedAnimation(parent: progress, curve: Curves.easeOutCubic);

    final sizeAnimation = isRemoving
        ? Tween<double>(
            begin: 1,
            end: 0,
          ).animate(CurvedAnimation(parent: progress, curve: Curves.linear))
        : Tween<double>(
            begin: 0,
            end: 1,
          ).animate(CurvedAnimation(parent: progress, curve: Curves.linear));

    final content = _PreviewLineItem(
      line: line,
      textStyle: widget.textStyle,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      isActive: isActive && !isRemoving,
      isSynced: widget.isSynced,
      isRemoving: isRemoving,
      enableWordFill: widget.enableWordFill,
      currentPositionMs: widget.currentPositionMs,
      positionMsListenable: _effectivePositionListenable,
      activeWordColor: widget.activeWordColor,
      inactiveWordColor: widget.inactiveWordColor,
      pauseWhenUnfocused: widget.pauseWhenUnfocused,
    );

    return SizeTransition(
      sizeFactor: sizeAnimation,
      alignment: isRight ? Alignment.topRight : Alignment.topLeft,
      child: FadeTransition(
        opacity: opacityAnimation,
        child: SlideTransition(
          position: slideAnimation,
          child: Padding(
            padding: widget.itemPadding,
            child: content,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedList(
      key: _listKey,
      padding: EdgeInsets.zero,
      clipBehavior: Clip.hardEdge,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      initialItemCount: _items.length,
      itemBuilder: (context, index, animation) {
        return _buildAnimatedItem(
          _items[index],
          animation,
          isRemoving: false,
          isActive: _isIndexActive(index),
        );
      },
    );
  }
}

class _PreviewLineItem extends StatefulWidget {
  final LyricsLine line;
  final TextStyle textStyle;
  final int? maxLines;
  final TextOverflow overflow;
  final bool isActive;
  final bool isSynced;
  final bool isRemoving;
  final bool enableWordFill;
  final int? currentPositionMs;
  final ValueListenable<int>? positionMsListenable;
  final Color? activeWordColor;
  final Color? inactiveWordColor;
  final bool pauseWhenUnfocused;

  const _PreviewLineItem({
    required this.line,
    required this.textStyle,
    required this.maxLines,
    required this.overflow,
    required this.isActive,
    required this.isSynced,
    required this.isRemoving,
    required this.enableWordFill,
    required this.currentPositionMs,
    required this.positionMsListenable,
    required this.activeWordColor,
    required this.inactiveWordColor,
    required this.pauseWhenUnfocused,
  });

  @override
  State<_PreviewLineItem> createState() => _PreviewLineItemState();
}

class _PreviewLineItemState extends State<_PreviewLineItem> {
  late List<List<TextSelection>> _bgWordRanges;
  late List<LyricsLine> _cachedBgLines;
  int _bgActiveMask = 0;

  @override
  void initState() {
    super.initState();
    _initBgCaches();
    _syncPositionListener(null, widget.positionMsListenable);
    _bgActiveMask = _computeBgActiveMask(_resolvedPositionMs());
  }

  @override
  void didUpdateWidget(covariant _PreviewLineItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line != widget.line) {
      _initBgCaches();
    }
    _syncPositionListener(
      oldWidget.positionMsListenable,
      widget.positionMsListenable,
    );
    _bgActiveMask = _computeBgActiveMask(_resolvedPositionMs());
  }

  @override
  void dispose() {
    widget.positionMsListenable?.removeListener(_onPositionTick);
    super.dispose();
  }

  void _syncPositionListener(
    ValueListenable<int>? oldListenable,
    ValueListenable<int>? newListenable,
  ) {
    if (identical(oldListenable, newListenable)) return;
    oldListenable?.removeListener(_onPositionTick);
    if (newListenable != null && widget.line.hasBackground && !widget.isRemoving) {
      newListenable.addListener(_onPositionTick);
    }
  }

  void _onPositionTick() {
    if (!mounted || !widget.line.hasBackground || !widget.isActive) return;
    final nextMask = _computeBgActiveMask(_resolvedPositionMs());
    if (nextMask != _bgActiveMask) {
      setState(() => _bgActiveMask = nextMask);
    }
  }

  int _resolvedPositionMs() {
    return widget.positionMsListenable?.value ?? widget.currentPositionMs ?? 0;
  }

  int _computeBgActiveMask(int positionMs) {
    if (!widget.line.hasBackground || !widget.isSynced || !widget.isActive) {
      return 0;
    }
    var mask = 0;
    final bgs = widget.line.background;
    for (var i = 0; i < bgs.length; i++) {
      final bg = bgs[i];
      final start = bg.startTimeMs;
      int? end = bg.endTimeMs;
      if (end == null && bg.words.isNotEmpty) {
        final lastWord = bg.words.last;
        end = lastWord.endTimeMs ?? (lastWord.startTimeMs + 800);
      }
      end ??= (widget.line.endTimeMs ?? (start + 2000));
      if (positionMs >= start && positionMs < end) {
        mask |= 1 << (i & 30);
      }
    }
    return mask;
  }

  void _initBgCaches() {
    if (!widget.line.hasBackground) {
      _bgWordRanges = const [];
      _cachedBgLines = const [];
      return;
    }
    _bgWordRanges = widget.line.background
        .map(
          (bg) => resolveWordRanges(
            formatBackgroundVocalContent(bg.content),
            bg.words,
          ),
        )
        .toList(growable: false);
    _cachedBgLines = widget.line.background.map((bg) {
      final bgStart = bg.startTimeMs;
      int? resolvedBgEnd = bg.endTimeMs;
      if (resolvedBgEnd == null && bg.words.isNotEmpty) {
        final lastWord = bg.words.last;
        resolvedBgEnd = lastWord.endTimeMs ?? (lastWord.startTimeMs + 800);
      }
      resolvedBgEnd ??= (widget.line.endTimeMs ?? (bgStart + 2000));
      return LyricsLine(
        content: formatBackgroundVocalContent(bg.content),
        startTimeMs: bgStart,
        endTimeMs: resolvedBgEnd,
        words: bg.words,
        speaker: widget.line.speaker,
      );
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final isRight = widget.line.isRightSpeaker;
    final textAlign = isRight ? TextAlign.right : TextAlign.left;
    final baseColor = widget.textStyle.color ?? context.colors.textPrimary;
    final activeColor = widget.activeWordColor ?? baseColor;
    final inactiveColor =
        widget.inactiveWordColor ?? baseColor.withValues(alpha: 0.55);
    final softWrap = widget.maxLines == null ? true : widget.maxLines! > 1;
    final effectiveOverflow = widget.maxLines == null
        ? widget.overflow
        : TextOverflow.ellipsis;

    final Widget leadContent;
    if (widget.enableWordFill && widget.isActive && !widget.isRemoving) {
      leadContent = WordFillLyricsLine(
        line: widget.line,
        positionMs: widget.positionMsListenable == null
            ? widget.currentPositionMs
            : null,
        positionMsListenable: widget.positionMsListenable,
        isActive: true,
        textStyle: widget.textStyle,
        textAlign: textAlign,
        activeColor: activeColor,
        inactiveColor: inactiveColor,
        maxLines: widget.maxLines,
        overflow: effectiveOverflow,
        enableTicker: widget.positionMsListenable == null,
        pauseWhenUnfocused: widget.pauseWhenUnfocused,
      );
    } else {
      final style = widget.isActive || !widget.isSynced
          ? widget.textStyle
          : widget.textStyle.copyWith(color: baseColor.withValues(alpha: 0.6));
      leadContent = Text(
        widget.line.content,
        textAlign: textAlign,
        softWrap: softWrap,
        maxLines: widget.maxLines,
        overflow: effectiveOverflow,
        style: style,
      );
    }

    final Widget? bgContent;
    if (widget.line.hasBackground) {
      final fontSize = widget.textStyle.fontSize ?? 16.0;
      bgContent = LyricsBackgroundVocals(
        line: widget.line,
        bgWordRanges: _bgWordRanges,
        cachedBgLines: _cachedBgLines,
        formatContent: formatBackgroundVocalContent,
        isSynced: widget.isSynced && !widget.isRemoving,
        isLineActive: widget.isActive && !widget.isRemoving,
        positionMs: _resolvedPositionMs(),
        positionMsListenable:
            widget.isRemoving ? null : widget.positionMsListenable,
        baseOpacity: widget.isActive || !widget.isSynced ? 1.0 : 0.6,
        effectiveBaseStyle: widget.textStyle,
        fontSize: fontSize,
        activeColor: activeColor,
        inactiveColor: inactiveColor,
        isRight: isRight,
        textAlign: textAlign,
        topSpacing: 2.0,
        pauseWhenUnfocused: widget.pauseWhenUnfocused,
      );
    } else {
      bgContent = null;
    }

    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            isRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          leadContent,
          ?bgContent,
        ],
      ),
    );
  }
}
