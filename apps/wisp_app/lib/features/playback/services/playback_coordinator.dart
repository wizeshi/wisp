// Copyright © 2026 wizeshi

import 'package:flutter/foundation.dart';

import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/services/audio/blocked_artists_store.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'playback_transport.dart';

class PlaybackCoordinator extends ChangeNotifier {
  WispAudioHandler? _audioHandler;
  PlaybackTransport? _transport;
  final ValueNotifier<Duration> _effectivePositionNotifier =
      ValueNotifier<Duration>(Duration.zero);
  bool _disposed = false;

  void _notifyFromSource() {
    _syncEffectivePosition();
    notifyListeners();
  }

  void _syncEffectivePosition() {
    if (_disposed) return;
    final next = effectiveThrottledPosition;
    if (_effectivePositionNotifier.value != next) {
      _effectivePositionNotifier.value = next;
    }
  }

  WispAudioHandler? get audioHandler => _audioHandler;
  PlaybackTransport? get transport => _transport;
  ValueListenable<Duration> get effectivePositionListenable =>
      _effectivePositionNotifier;

  bool get isLinked => _transport?.isLinked ?? false;
  bool get isHost => _transport?.isHost ?? false;
  bool get isTarget => _transport?.isTarget ?? false;
  bool get useLinkedPlaybackState => isLinked && isHost;

  bool get effectiveIsPlaying {
    if (useLinkedPlaybackState) {
      return _transport?.linkedIsPlaying ?? false;
    }
    return _audioHandler?.isPlaying ?? false;
  }

  double get effectivePlaybackSpeed {
    if (useLinkedPlaybackState) {
      return _transport?.linkedPlaybackSpeed ?? 1.0;
    }
    return _audioHandler?.playbackSpeed ?? 1.0;
  }

  Duration get effectiveInterpolatedPosition {
    if (useLinkedPlaybackState) {
      return _transport?.linkedInterpolatedPosition ?? Duration.zero;
    }
    return _audioHandler?.interpolatedPosition ?? Duration.zero;
  }

  Duration get effectiveThrottledPosition {
    if (useLinkedPlaybackState) {
      return _transport?.linkedInterpolatedPosition ?? Duration.zero;
    }
    return _audioHandler?.throttledPosition ?? Duration.zero;
  }

  Duration get effectiveBufferedPosition {
    if (useLinkedPlaybackState) {
      return Duration.zero;
    }
    return _audioHandler?.bufferedPosition ?? Duration.zero;
  }

  void bindAudioHandler(WispAudioHandler audioHandler) {
    if (identical(_audioHandler, audioHandler)) return;
    _audioHandler?.removeListener(_notifyFromSource);
    _audioHandler?.positionListenable.removeListener(_syncEffectivePosition);
    _audioHandler = audioHandler;
    _audioHandler?.addListener(_notifyFromSource);
    _audioHandler?.positionListenable.addListener(_syncEffectivePosition);
    _syncEffectivePosition();
    notifyListeners();
  }

  void bindTransport(PlaybackTransport transport) {
    if (identical(_transport, transport)) return;
    _transport?.removeListener(_notifyFromSource);
    _transport?.linkedPositionListenable.removeListener(_syncEffectivePosition);
    _transport = transport;
    _transport?.addListener(_notifyFromSource);
    _transport?.linkedPositionListenable.addListener(_syncEffectivePosition);
    _syncEffectivePosition();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _audioHandler?.removeListener(_notifyFromSource);
    _audioHandler?.positionListenable.removeListener(_syncEffectivePosition);
    _transport?.removeListener(_notifyFromSource);
    _transport?.linkedPositionListenable.removeListener(_syncEffectivePosition);
    _effectivePositionNotifier.dispose();
    super.dispose();
  }

  Future<void> play() async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendPlayCommand();
      return;
    }

    if (audio.isTrackTransitioning) {
      return;
    }

    if (audio.currentTrack != null) {
      await audio.play();
    } else if (audio.queueTracks.isNotEmpty) {
      await audio.playTrack(audio.queueTracks.first);
    }
  }

  Future<void> pause() async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendPauseCommand();
      return;
    }

    await audio.pause();
  }

  Future<void> seek(Duration position) async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendSeekCommand(position);
      return;
    }

    await audio.seek(position);
  }

  Future<void> skipNext() async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendSkipNextCommand();
      return;
    }

    await audio.skipNext();
  }

  Future<void> skipDJSpeech() async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendSkipNextCommand();
      return;
    }

    await audio.skipDJSpeech();
  }

  Future<void> skipPrevious() async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendSkipPreviousCommand();
      return;
    }

    await audio.skipPrevious();
  }

  Future<void> toggleShuffle() async {
    final audio = _audioHandler;
    if (audio == null || audio.isDJMode) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendToggleShuffleCommand();
      return;
    }

    audio.toggleShuffle();
  }

  Future<void> toggleRepeat() async {
    final audio = _audioHandler;
    if (audio == null || audio.isDJMode) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendToggleRepeatCommand();
      return;
    }

    audio.toggleRepeat();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.isFinite ? speed.clamp(0.5, 3.0).toDouble() : 1.0;
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendSetPlaybackSpeedCommand(clamped);
      return;
    }

    await audio.setPlaybackSpeed(clamped);
  }

  Future<void> setRepeatMode(RepeatMode mode) async {
    final audio = _audioHandler;
    if (audio == null || audio.isDJMode) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      final current = audio.repeatMode;
      final steps = (mode.index - current.index + RepeatMode.values.length) %
          RepeatMode.values.length;
      for (var i = 0; i < steps; i++) {
        await transport!.sendToggleRepeatCommand();
      }
      return;
    }

    audio.setRepeatModeUi(mode);
  }

  Future<void> playQueueIndex(int index) async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendPlayQueueIndexCommand(index);
      return;
    }

    if (index < 0 || index >= audio.queueTracks.length) return;
    await audio.skipToQueueItem(index);
  }

  Future<void> removeFromQueue(int index) async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendRemoveFromQueueCommand(index);
      return;
    }

    audio.removeFromQueue(index);
  }

  Future<void> clearQueue() async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendClearQueueCommand();
      return;
    }

    audio.clearQueue();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    final audio = _audioHandler;
    if (audio == null) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendReorderQueueCommand(oldIndex, newIndex);
      return;
    }

    audio.reorderQueue(oldIndex, newIndex);
  }

  Future<void> setQueue(
    List<GenericSong> tracks, {
    int startIndex = 0,
    bool play = true,
    PlaybackContext? playbackContext,
    bool shuffleEnabled = false,
    List<GenericSong>? originalQueue,
    RepeatMode? repeatMode,
  }) async {
    final audio = _audioHandler;
    if (audio == null) return;

    // Filter blocked artists from multi-track queues while honoring explicit single-track play.
    List<GenericSong> effectiveTracks = tracks;
    int effectiveStart = startIndex;
    if (tracks.length > 1 && BlockedArtistsStore.instance.blockedArtists.isNotEmpty) {
      final selectedTrack =
          (startIndex >= 0 && startIndex < tracks.length) ? tracks[startIndex] : null;
      final filtered = <GenericSong>[];
      for (var i = 0; i < tracks.length; i++) {
        final t = tracks[i];
        if (!BlockedArtistsStore.instance.isTrackBlocked(t) || i == startIndex) {
          filtered.add(t);
        }
      }
      if (filtered.isNotEmpty) {
        effectiveTracks = filtered;
        if (selectedTrack != null) {
          final nextIdx = filtered.indexWhere((t) => t.id == selectedTrack.id);
          effectiveStart = nextIdx >= 0 ? nextIdx : 0;
        }
      }
    }

    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendSetQueueCommand(
        effectiveTracks,
        startIndex: effectiveStart,
        play: play,
        playbackContext: playbackContext,
        shuffleEnabled: shuffleEnabled,
        originalQueue: originalQueue,
      );
      if (repeatMode != null) {
        await setRepeatMode(repeatMode);
      }
      return;
    }

    await audio.setQueue(
      effectiveTracks,
      startIndex: effectiveStart,
      play: play,
      playbackContext: playbackContext,
      shuffleEnabled: shuffleEnabled,
      originalQueue: originalQueue,
      repeatMode: repeatMode,
    );
  }

  /// Inserts [tracks] directly after the currently playing track so they play next.
  Future<void> playNext(List<GenericSong> tracks) async {
    final audio = _audioHandler;
    if (audio == null || tracks.isEmpty) return;
    if (audio.currentTrack == null) {
      await setQueue(tracks, startIndex: 0, play: true);
      return;
    }
    final currentQueue = List<GenericSong>.from(audio.queueTracks);
    final insertIndex = (audio.currentIndex + 1).clamp(0, currentQueue.length);
    final updatedQueue = [
      ...currentQueue.sublist(0, insertIndex),
      ...tracks,
      ...currentQueue.sublist(insertIndex),
    ];
    final transport = _transport;
    if (transport?.isHost ?? false) {
      await transport!.sendSetQueueCommand(
        updatedQueue,
        startIndex: audio.currentIndex,
        play: audio.isPlaying,
        playbackContext: audio.playbackContext,
        shuffleEnabled: audio.shuffleEnabled,
        originalQueue: audio.originalQueueTracks.isNotEmpty
            ? [...audio.originalQueueTracks, ...tracks]
            : null,
      );
      return;
    }
    await audio.setQueue(
      updatedQueue,
      startIndex: audio.currentIndex,
      play: audio.isPlaying,
      playbackContext: audio.playbackContext,
      shuffleEnabled: audio.shuffleEnabled,
      originalQueue: audio.originalQueueTracks.isNotEmpty
          ? [...audio.originalQueueTracks, ...tracks]
          : null,
    );
  }

  Future<void> addTracksToQueue(List<GenericSong> tracks) async {
    final audio = _audioHandler;
    if (audio == null || tracks.isEmpty) return;

    final transport = _transport;
    if (transport?.isHost ?? false) {
      final updatedQueue = [...audio.queueTracks, ...tracks];
      await transport!.sendSetQueueCommand(
        updatedQueue,
        startIndex: audio.currentIndex,
        play: audio.isPlaying,
        playbackContext: audio.playbackContext,
        shuffleEnabled: audio.shuffleEnabled,
        originalQueue: audio.originalQueueTracks.isNotEmpty
            ? [...audio.originalQueueTracks, ...tracks]
            : null,
      );
      return;
    }

    audio.addTracksToQueue(tracks);
  }
}
