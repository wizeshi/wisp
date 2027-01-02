// Copyright © 2026 wizeshi

import 'package:flutter/foundation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';

import 'package:wisp/data/models/metadata_models.dart';

abstract class PlaybackTransport implements Listenable {
  bool get isLinked;
  bool get isHost;
  bool get isTarget;
  bool get linkedIsPlaying;
  double get linkedPlaybackSpeed;
  Duration get linkedInterpolatedPosition;
  ValueListenable<Duration> get linkedPositionListenable;

  Future<void> sendPlayCommand();
  Future<void> sendPauseCommand();
  Future<void> sendSeekCommand(Duration position);
  Future<void> sendSkipNextCommand();
  Future<void> sendSkipPreviousCommand();
  Future<void> sendToggleShuffleCommand();
  Future<void> sendToggleRepeatCommand();
  Future<void> sendSetPlaybackSpeedCommand(double speed);
  Future<void> sendSetVolumeCommand(double volume01);
  Future<void> sendPlayQueueIndexCommand(int index);
  Future<void> sendRemoveFromQueueCommand(int index);
  Future<void> sendClearQueueCommand();
  Future<void> sendReorderQueueCommand(int oldIndex, int newIndex);
  Future<void> sendSetQueueCommand(
    List<GenericSong> tracks, {
    int startIndex,
    bool play,
    PlaybackContext? playbackContext,
    bool shuffleEnabled,
    List<GenericSong>? originalQueue,
  });
}
