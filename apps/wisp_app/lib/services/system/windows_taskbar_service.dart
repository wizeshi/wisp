// Copyright © 2026 wizeshi

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/playback/services/playback_coordinator.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';

typedef _ToolbarStateSnapshot = ({
  bool canLike,
  bool isLiked,
  bool canPrevious,
  bool canPlayPause,
  bool isPlaying,
  bool canNext,
});

/// Bridges wisp playback and like state to the native Win32 taskbar thumbnail
/// toolbar (`ITaskbarList3`) hosted in the Windows runner.
class WindowsTaskbarService {
  WindowsTaskbarService._(this._channel, this._isWindowsOverride);

  /// Creates an isolated instance for unit tests.
  @visibleForTesting
  factory WindowsTaskbarService.forTesting({
    MethodChannel? channel,
    bool isWindows = true,
  }) {
    return WindowsTaskbarService._(
      channel ?? const MethodChannel(channelName),
      isWindows,
    );
  }

  static const String channelName = 'dev.wizeshi.wisp/windows_taskbar';

  static final WindowsTaskbarService instance = WindowsTaskbarService._(
    const MethodChannel(channelName),
    null,
  );

  final MethodChannel _channel;
  final bool? _isWindowsOverride;

  WispAudioHandler? _audioHandler;
  PlaybackCoordinator? _playbackCoordinator;
  MetadataManager? _metadataManager;

  bool _handlerInstalled = false;
  String? _lastTrackId;
  String? _lastTrackSource;
  _ToolbarStateSnapshot? _lastSentState;

  bool get _isSupported => _isWindowsOverride ?? Platform.isWindows;

  /// Binds playback state and transport controls for the taskbar toolbar.
  void bindPlayback({
    required WispAudioHandler audioHandler,
    required PlaybackCoordinator playbackCoordinator,
  }) {
    if (!_isSupported) return;

    _ensureMethodCallHandler();

    if (!identical(_audioHandler, audioHandler)) {
      _audioHandler?.removeListener(_onStateChanged);
      _audioHandler = audioHandler;
      _audioHandler?.addListener(_onStateChanged);
    }

    if (!identical(_playbackCoordinator, playbackCoordinator)) {
      _playbackCoordinator?.removeListener(_onStateChanged);
      _playbackCoordinator = playbackCoordinator;
      _playbackCoordinator?.addListener(_onStateChanged);
    }

    _syncLikedTracksIfNeeded();
    _pushStateIfChanged();
  }

  /// Binds the metadata manager used to read and toggle track likes.
  void bindMetadataManager(MetadataManager metadataManager) {
    if (!_isSupported) return;

    _ensureMethodCallHandler();

    if (identical(_metadataManager, metadataManager)) return;
    _metadataManager?.removeListener(_onStateChanged);
    _metadataManager = metadataManager;
    _metadataManager?.addListener(_onStateChanged);

    _syncLikedTracksIfNeeded();
    _pushStateIfChanged();
  }

  /// Detaches listeners and clears the platform channel handler.
  void dispose() {
    _audioHandler?.removeListener(_onStateChanged);
    _audioHandler = null;
    _playbackCoordinator?.removeListener(_onStateChanged);
    _playbackCoordinator = null;
    _metadataManager?.removeListener(_onStateChanged);
    _metadataManager = null;

    if (_handlerInstalled) {
      _channel.setMethodCallHandler(null);
      _handlerInstalled = false;
    }

    _lastTrackId = null;
    _lastTrackSource = null;
    _lastSentState = null;
  }

  void _ensureMethodCallHandler() {
    if (_handlerInstalled) return;
    _channel.setMethodCallHandler(_handleMethodCall);
    _handlerInstalled = true;
  }

  void _onStateChanged() {
    _syncLikedTracksIfNeeded();
    _pushStateIfChanged();
  }

  void _syncLikedTracksIfNeeded() {
    final track = _audioHandler?.currentTrack;
    final trackId = track?.id;
    final trackSource = track?.source;
    if (trackId == _lastTrackId && trackSource == _lastTrackSource) {
      return;
    }
    _lastTrackId = trackId;
    _lastTrackSource = trackSource;

    final manager = _metadataManager;
    if (track == null || track.isNarration || manager == null) {
      return;
    }
    if (!manager.hasLoadedLikedTracksFor(source: track.source)) {
      unawaited(manager.ensureLikedTracksLoaded(source: track.source));
    }
  }

  _ToolbarStateSnapshot _computeSnapshot() {
    final audio = _audioHandler;
    final coordinator = _playbackCoordinator;
    final manager = _metadataManager;

    final track = audio?.currentTrack;
    final hasQueue = audio?.queueTracks.isNotEmpty ?? false;
    final hasAnyMedia = track != null || hasQueue;
    final canLike = track != null && !track.isNarration && manager != null;
    final isLiked =
        canLike && manager.isTrackLiked(track.id, source: track.source);
    final isPlaying = coordinator?.effectiveIsPlaying ?? audio?.isPlaying ?? false;

    return (
      canLike: canLike,
      isLiked: isLiked,
      canPrevious: hasAnyMedia,
      canPlayPause: hasAnyMedia,
      isPlaying: isPlaying,
      canNext: hasAnyMedia,
    );
  }

  void _pushStateIfChanged() {
    if (!_isSupported) return;
    final next = _computeSnapshot();
    if (next == _lastSentState) return;
    _lastSentState = next;
    unawaited(_sendState(next));
  }

  Future<void> _sendState(_ToolbarStateSnapshot snapshot) async {
    try {
      await _channel.invokeMethod<void>('updateState', <String, bool>{
        'canLike': snapshot.canLike,
        'isLiked': snapshot.isLiked,
        'canPrevious': snapshot.canPrevious,
        'canPlayPause': snapshot.canPlayPause,
        'isPlaying': snapshot.isPlaying,
        'canNext': snapshot.canNext,
      });
    } on MissingPluginException {
      // Native runner toolbar not available (e.g. unsupported host/tests).
    } on PlatformException catch (e) {
      logger.d('[WindowsTaskbar] updateState failed: ${e.code} ${e.message}');
    } catch (e) {
      logger.d('[WindowsTaskbar] updateState failed: $e');
    }
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (call.method != 'onButtonClicked') return;
    final action = call.arguments;
    final coordinator = _playbackCoordinator;
    try {
      switch (action) {
        case 'like':
          final track = _audioHandler?.currentTrack;
          final manager = _metadataManager;
          if (track != null && !track.isNarration && manager != null) {
            await manager.toggleTrackLike(track);
          }
          break;
        case 'previous':
          await coordinator?.skipPrevious();
          break;
        case 'playPause':
          if (coordinator != null) {
            if (coordinator.effectiveIsPlaying) {
              await coordinator.pause();
            } else {
              await coordinator.play();
            }
          }
          break;
        case 'next':
          await coordinator?.skipNext();
          break;
        default:
          logger.d('[WindowsTaskbar] Unknown button action: $action');
          break;
      }
    } catch (e) {
      logger.d('[WindowsTaskbar] Action "$action" failed: $e');
    }
  }
}
