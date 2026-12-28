// Copyright © 2026 wizeshi

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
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

  int _resolveStartIndex(
    LyricsResult lyrics,
    List<LyricsLine> lines,
    Duration basePosition,
    double delaySeconds,
  ) {
    if (lines.isEmpty || lyrics.syncMode == LyricsSyncMode.unsynced) {
      return 0;
    }
    final delayMs = (delaySeconds * 1000).round();
    final adjustedPosition = basePosition.inMilliseconds - delayMs;
    final effectivePosition = adjustedPosition < 0 ? 0 : adjustedPosition;
    final timing = resolveSyncedLyricsTiming(lines, effectivePosition);
    return timing.activeIndex >= 0
        ? timing.activeIndex
        : (timing.nextIndex ?? timing.previousIndex ?? 0);
  }

  @override
  Widget build(BuildContext context) {
    final currentTrack = widget.player.currentTrack;
    if (currentTrack == null || currentTrack.isNarration) {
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
          const Text(
            'Loading lyrics…',
            style: TextStyle(color: Colors.white, fontSize: 13),
          )
        else
          _DesktopLyricsPreviewGate(
            positionListenable: coordinator.effectivePositionListenable,
            lyrics: lyrics!,
            nonEmptyLines: nonEmptyLines,
            trackId: currentTrack.id,
            delaySeconds: delaySeconds,
            resolveStartIndex: _resolveStartIndex,
            freezeWhenUnfocused: prefState.freezeWhenUnfocused,
            behavior: prefState.behavior,
            throttleFocused: prefState.throttleFocused,
            fps: prefState.fps,
          ),
        const SizedBox(height: 6),
        Text(
          lyrics == null ? '' : 'Lyrics provided by ${lyrics.cartridgeLabel}',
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
  final int Function(
    LyricsResult lyrics,
    List<LyricsLine> lines,
    Duration basePosition,
    double delaySeconds,
  ) resolveStartIndex;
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
    required this.resolveStartIndex,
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
  Widget? _cachedPreview;

  @override
  void didUpdateWidget(covariant _DesktopLyricsPreviewGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackId != widget.trackId ||
        !identical(oldWidget.lyrics, widget.lyrics) ||
        oldWidget.freezeWhenUnfocused != widget.freezeWhenUnfocused) {
      _lastStartIndex = -1;
      _cachedPreview = null;
    }
  }

  Widget _buildForIndex(int index) {
    if (index == _lastStartIndex && _cachedPreview != null) {
      return _cachedPreview!;
    }
    _lastStartIndex = index;
    final previewLines = widget.lyrics.syncMode == LyricsSyncMode.unsynced
        ? widget.nonEmptyLines.take(5).toList()
        : widget.nonEmptyLines.skip(index).take(5).toList();
    final built = AnimatedLyricsPreviewList(
      lines: previewLines,
      resetKey: widget.trackId,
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
        final startIndex = widget.resolveStartIndex(
          widget.lyrics,
          widget.nonEmptyLines,
          basePosition,
          widget.delaySeconds,
        );
        if (widget.freezeWhenUnfocused || widget.throttleFocused) {
          return FocusFreezeBuilder<int>(
            value: startIndex,
            freezeWhenUnfocused: widget.freezeWhenUnfocused,
            throttledFps: widget.behavior == BackgroundWidgetBehavior.throttle
                ? widget.fps
                : null,
            throttleWhenFocused: widget.throttleFocused,
            focusedThrottledFps: widget.throttleFocused ? widget.fps : null,
            builder: (context, frozenIndex) => _buildForIndex(frozenIndex),
          );
        }
        return _buildForIndex(startIndex);
      },
    );
  }
}
