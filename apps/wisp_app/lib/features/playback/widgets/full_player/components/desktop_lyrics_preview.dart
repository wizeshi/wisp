// Copyright © 2026 wizeshi

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/features/playback/widgets/animated_lyrics_preview.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart' as global_audio_player;
import 'package:wisp/shared/widgets/display/focus_freeze_builder.dart';

class DesktopLyricsPreviewWidget extends StatefulWidget {
  final global_audio_player.WispAudioHandler player;
  final LyricsCartridge lyricsCartridge;
  final Color bgColor;
  final Color? btnColor;
  final bool inCard;

  const DesktopLyricsPreviewWidget({
    super.key,
    required this.player,
    required this.lyricsCartridge,
    required this.bgColor,
    required this.btnColor,
    this.inCard = false,
  });

  @override
  State<DesktopLyricsPreviewWidget> createState() =>
      _DesktopLyricsPreviewWidgetState();
}

class _DesktopLyricsPreviewWidgetState
    extends State<DesktopLyricsPreviewWidget> {
  LyricsResult? _cachedLyricsRef;
  List<LyricsLine> _cachedNonEmptyLines = const [];
  String? _lastDelayLoadedTrackId;

  List<LyricsLine> _getNonEmptyLines(LyricsResult lyrics) {
    if (!identical(_cachedLyricsRef, lyrics)) {
      _cachedLyricsRef = lyrics;
      _cachedNonEmptyLines = nonEmptyLyricsLines(lyrics.lines);
    }
    return _cachedNonEmptyLines;
  }

  void _ensureDelayLoadedForTrack(GenericSong? track) {
    if (track == null || track.id == _lastDelayLoadedTrackId) return;
    _lastDelayLoadedTrackId = track.id;
    widget.lyricsCartridge.ensureDelayLoaded(track.id);
  }

  @override
  void initState() {
    super.initState();
    _ensureDelayLoadedForTrack(widget.player.currentTrack);
  }

  @override
  void didUpdateWidget(covariant DesktopLyricsPreviewWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ensureDelayLoadedForTrack(widget.player.currentTrack);
  }

  ({int startIndex, Set<int> relativeActiveIndices}) _resolveWindow(
    LyricsResult lyrics,
    List<LyricsLine> lines,
    Duration basePosition,
    double delaySeconds,
  ) {
    if (lines.isEmpty || lyrics.syncMode == LyricsSyncMode.unsynced) {
      return (startIndex: 0, relativeActiveIndices: const <int>{});
    }
    final delayMs = (delaySeconds * 1000).round();
    final adjustedPosition = basePosition.inMilliseconds - delayMs;
    final effectivePosition = adjustedPosition < 0 ? 0 : adjustedPosition;
    final timing = resolveSyncedLyricsTiming(lines, effectivePosition);
    final startIndex = timing.activeIndices.isNotEmpty
        ? timing.activeIndices.first
        : (timing.activeIndex >= 0
              ? timing.activeIndex
              : (timing.nextIndex ?? timing.previousIndex ?? 0));
    final relativeActive = <int>{};
    for (final idx in timing.activeIndices) {
      final rel = idx - startIndex;
      if (rel >= 0 && rel < 5) {
        relativeActive.add(rel);
      }
    }
    if (relativeActive.isEmpty && timing.activeIndex >= startIndex) {
      final rel = timing.activeIndex - startIndex;
      if (rel >= 0 && rel < 5) {
        relativeActive.add(rel);
      }
    }
    return (startIndex: startIndex, relativeActiveIndices: relativeActive);
  }

  @override
  Widget build(BuildContext context) {
    final currentTrack = widget.player.currentTrack;
    if (currentTrack == null ||
        currentTrack.isNarration ||
        currentTrack.isEpisode) {
      return const SizedBox.shrink();
    }
    _ensureDelayLoadedForTrack(currentTrack);

    final lyricsSlice = context.select<
      LyricsCartridge,
      ({
        LyricsFetchState wordState,
        LyricsFetchState lineState,
        double delaySeconds,
      })
    >(
      (cartridge) => (
        wordState: cartridge.getState(currentTrack, LyricsSyncMode.word),
        lineState: cartridge.getState(currentTrack, LyricsSyncMode.line),
        delaySeconds: cartridge.getDelaySecondsCached(currentTrack.id),
      ),
    );
    final wordState = lyricsSlice.wordState;
    final lineState = lyricsSlice.lineState;
    final delaySeconds = lyricsSlice.delaySeconds;
    final lyricsCartridge = context.read<LyricsCartridge>();

    if (!wordState.isLoading &&
        wordState.lyrics == null &&
        wordState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        lyricsCartridge.ensureLyrics(currentTrack, LyricsSyncMode.word);
      });
    }

    final wordLyrics = wordState.lyrics;
    final lyrics = wordLyrics?.isWordSynced == true
        ? wordLyrics
        : wordState.hasFetched && !wordState.isLoading
        ? lineState.lyrics ?? wordLyrics
        : null;

    if ((wordLyrics == null || !wordLyrics.isWordSynced) &&
        !lineState.isLoading &&
        lineState.lyrics == null &&
        lineState.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        lyricsCartridge.ensureLyrics(currentTrack, LyricsSyncMode.line);
      });
    }

    final prefState = context.select<
      PreferencesProvider,
      ({
        bool freezeWhenUnfocused,
        BackgroundWidgetBehavior behavior,
        bool throttleFocused,
        int fps,
      })
    >(
      (prefs) => (
        freezeWhenUnfocused: prefs.pausedBackgroundWidgetsEnabled.contains(
          PausedBackgroundWidget.lyricsPreview,
        ),
        behavior: prefs.backgroundWidgetBehavior,
        throttleFocused: prefs.throttleFocusedPlaybackAnimations,
        fps: prefs.throttledAnimationFps,
      ),
    );

    final isLoading =
        wordState.isLoading || (wordState.lyrics == null && lineState.isLoading);
    final nonEmptyLines =
        lyrics == null ? const <LyricsLine>[] : _getNonEmptyLines(lyrics);

    if (!isLoading && (lyrics == null || nonEmptyLines.isEmpty)) {
      return const SizedBox.shrink();
    }

    final coordinator = context.read<PlaybackCoordinator>();

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isLoading && lyrics == null)
          Text(
            context.l10n.sidebarLoadingLyrics,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          )
        else
          _DesktopLyricsPreviewGate(
            positionListenable: coordinator.effectivePositionListenable,
            lyrics: lyrics!,
            nonEmptyLines: nonEmptyLines,
            trackId: currentTrack.id,
            delaySeconds: delaySeconds,
            resolveWindow: _resolveWindow,
            freezeWhenUnfocused: prefState.freezeWhenUnfocused,
            behavior: prefState.behavior,
            throttleFocused: prefState.throttleFocused,
            fps: prefState.fps,
          ),
        const SizedBox(height: 6),
        Text(
          lyrics == null
              ? ''
              : context.l10n.sidebarLyricsProvidedBy(lyrics.cartridgeLabel),
          style: const TextStyle(color: Colors.white, fontSize: 12),
        ),
      ],
    );

    if (widget.inCard) {
      return RepaintBoundary(child: content);
    }

    return RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          color: widget.bgColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: (widget.btnColor ?? Colors.white).withValues(alpha: 0.12),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: content,
      ),
    );
  }
}

class _DesktopLyricsPreviewGate extends StatefulWidget {
  final ValueListenable<Duration> positionListenable;
  final LyricsResult lyrics;
  final List<LyricsLine> nonEmptyLines;
  final String trackId;
  final double delaySeconds;
  final ({int startIndex, Set<int> relativeActiveIndices}) Function(
    LyricsResult lyrics,
    List<LyricsLine> lines,
    Duration basePosition,
    double delaySeconds,
  ) resolveWindow;
  final bool freezeWhenUnfocused;
  final BackgroundWidgetBehavior behavior;
  final bool throttleFocused;
  final int fps;

  const _DesktopLyricsPreviewGate({
    required this.positionListenable,
    required this.lyrics,
    required this.nonEmptyLines,
    required this.trackId,
    required this.delaySeconds,
    required this.resolveWindow,
    required this.freezeWhenUnfocused,
    required this.behavior,
    required this.throttleFocused,
    required this.fps,
  });

  @override
  State<_DesktopLyricsPreviewGate> createState() =>
      _DesktopLyricsPreviewGateState();
}

class _DesktopLyricsPreviewGateState extends State<_DesktopLyricsPreviewGate> {
  int _lastStartIndex = -1;
  Set<int> _lastActiveIndices = const <int>{};
  Widget? _cachedPreview;

  @override
  void didUpdateWidget(covariant _DesktopLyricsPreviewGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackId != widget.trackId ||
        !identical(oldWidget.lyrics, widget.lyrics) ||
        oldWidget.freezeWhenUnfocused != widget.freezeWhenUnfocused) {
      _lastStartIndex = -1;
      _lastActiveIndices = const <int>{};
      _cachedPreview = null;
    }
  }

  Widget _buildForWindow(
    ({int startIndex, Set<int> relativeActiveIndices}) win,
  ) {
    if (win.startIndex == _lastStartIndex &&
        setEquals(win.relativeActiveIndices, _lastActiveIndices) &&
        _cachedPreview != null) {
      return _cachedPreview!;
    }
    _lastStartIndex = win.startIndex;
    _lastActiveIndices = Set<int>.unmodifiable(win.relativeActiveIndices);
    final isSynced = widget.lyrics.syncMode != LyricsSyncMode.unsynced;
    final previewLines = !isSynced
        ? widget.nonEmptyLines.take(5).toList()
        : widget.nonEmptyLines.skip(win.startIndex).take(5).toList();
    final built = AnimatedLyricsPreviewList(
      lines: previewLines,
      resetKey: widget.trackId,
      activeIndices: isSynced ? _lastActiveIndices : null,
      isSynced: isSynced,
      textStyle: const TextStyle(
        color: Colors.white,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
      pauseWhenUnfocused: widget.freezeWhenUnfocused,
    );
    _cachedPreview = built;
    return built;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.positionListenable,
      builder: (context, basePosition, _) {
        final win = widget.resolveWindow(
          widget.lyrics,
          widget.nonEmptyLines,
          basePosition,
          widget.delaySeconds,
        );
        if (widget.freezeWhenUnfocused || widget.throttleFocused) {
          return FocusFreezeBuilder<
            ({int startIndex, Set<int> relativeActiveIndices})
          >(
            value: win,
            freezeWhenUnfocused: widget.freezeWhenUnfocused,
            throttledFps: widget.behavior == BackgroundWidgetBehavior.throttle
                ? widget.fps
                : null,
            throttleWhenFocused: widget.throttleFocused,
            focusedThrottledFps: widget.throttleFocused ? widget.fps : null,
            builder: (context, frozenWin) => _buildForWindow(frozenWin),
          );
        }
        return _buildForWindow(win);
      },
    );
  }
}
