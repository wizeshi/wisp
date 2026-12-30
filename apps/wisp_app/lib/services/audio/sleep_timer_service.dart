// Copyright © 2026 wizeshi

library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';

enum SleepTimerMode { off, duration, endOfTrack }

/// Manages the playback sleep timer ("5 min".."1 hour", "End of track", "Turn off").
class SleepTimerService extends ChangeNotifier {
  SleepTimerService._();
  static final SleepTimerService instance = SleepTimerService._();

  static const List<Duration> presetDurations = [
    Duration(minutes: 5),
    Duration(minutes: 10),
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(minutes: 45),
    Duration(hours: 1),
  ];

  SleepTimerMode _mode = SleepTimerMode.off;
  DateTime? _endsAt;
  Timer? _tickTimer;
  PlaybackCoordinator? _coordinator;
  String? _endOfTrackId;
  VoidCallback? _playerListener;

  SleepTimerMode get mode => _mode;
  bool get isActive => _mode != SleepTimerMode.off;
  DateTime? get endsAt => _endsAt;

  Duration? get remaining {
    if (_mode != SleepTimerMode.duration || _endsAt == null) return null;
    final diff = _endsAt!.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Short human-readable label for menus and toolbars, or `null` when inactive.
  String? get statusLabel {
    if (_mode == SleepTimerMode.endOfTrack) return 'End of track';
    final rem = remaining;
    if (rem == null) return null;
    final totalSecs = rem.inSeconds;
    if (totalSecs <= 0) return '0:00';
    final hours = totalSecs ~/ 3600;
    final mins = (totalSecs % 3600) ~/ 60;
    final secs = totalSecs % 60;
    if (hours > 0) {
      return '$hours:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  void bindCoordinator(PlaybackCoordinator coordinator) {
    if (identical(_coordinator, coordinator)) return;
    _detachPlayerListener();
    _coordinator = coordinator;
    _attachPlayerListenerIfNeeded();
  }

  void _attachPlayerListenerIfNeeded() {
    final handler = _coordinator?.audioHandler;
    if (handler == null || _mode != SleepTimerMode.endOfTrack) return;
    _detachPlayerListener();
    _playerListener = () {
      if (_mode != SleepTimerMode.endOfTrack) return;
      final currentId = handler.currentTrack?.id;
      if (_endOfTrackId != null &&
          currentId != null &&
          currentId != _endOfTrackId) {
        unawaited(_triggerPause());
      }
    };
    handler.addListener(_playerListener!);
  }

  void _detachPlayerListener() {
    if (_playerListener != null) {
      _coordinator?.audioHandler?.removeListener(_playerListener!);
      _playerListener = null;
    }
  }

  void startDuration(Duration duration) {
    cancel(notify: false);
    if (duration <= Duration.zero) {
      notifyListeners();
      return;
    }
    _mode = SleepTimerMode.duration;
    _endsAt = DateTime.now().add(duration);
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final rem = remaining;
      if (rem == null || rem <= Duration.zero) {
        unawaited(_triggerPause());
      } else {
        notifyListeners();
      }
    });
    notifyListeners();
  }

  void startEndOfTrack() {
    cancel(notify: false);
    _mode = SleepTimerMode.endOfTrack;
    _endOfTrackId = _coordinator?.audioHandler?.currentTrack?.id;
    _attachPlayerListenerIfNeeded();
    notifyListeners();
  }

  void cancel({bool notify = true}) {
    _tickTimer?.cancel();
    _tickTimer = null;
    _detachPlayerListener();
    _mode = SleepTimerMode.off;
    _endsAt = null;
    _endOfTrackId = null;
    if (notify) notifyListeners();
  }

  Future<void> _triggerPause() async {
    cancel(notify: false);
    try {
      await _coordinator?.pause();
    } catch (_) {}
    notifyListeners();
  }

  @override
  void dispose() {
    cancel(notify: false);
    super.dispose();
  }
}
