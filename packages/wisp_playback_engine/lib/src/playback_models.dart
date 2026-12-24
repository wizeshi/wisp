import 'dart:collection';

/// A resolved item which the playback engine can play without knowing about
/// wisp's metadata cartridges, cache, or queue model.
class PlaybackSource {
  final Uri uri;
  final Map<String, String> headers;
  final Duration? expectedDuration;
  final String debugLabel;
  final bool isLossless;

  PlaybackSource({
    required this.uri,
    Map<String, String>? headers,
    this.expectedDuration,
    this.debugLabel = '',
    this.isLossless = false,
  }) : assert(
         expectedDuration == null || !expectedDuration.isNegative,
         'Expected duration must be non-negative.',
       ),
       headers = UnmodifiableMapView(Map.of(headers ?? const {}));
}

class PlaybackEngineSettings {
  final bool gaplessEnabled;
  final bool crossfadeEnabled;
  final Duration crossfadeDuration;

  PlaybackEngineSettings({
    this.gaplessEnabled = false,
    this.crossfadeEnabled = false,
    this.crossfadeDuration = const Duration(seconds: 3),
  }) : assert(
         !crossfadeDuration.isNegative,
         'Crossfade duration must be non-negative.',
       );

  PlaybackEngineSettings copyWith({
    bool? gaplessEnabled,
    bool? crossfadeEnabled,
    Duration? crossfadeDuration,
  }) => PlaybackEngineSettings(
    gaplessEnabled: gaplessEnabled ?? this.gaplessEnabled,
    crossfadeEnabled: crossfadeEnabled ?? this.crossfadeEnabled,
    crossfadeDuration: crossfadeDuration ?? this.crossfadeDuration,
  );
}

/// A playback failure reported by an engine operation or its native backend.
/// The handler can present [message] while retaining [operation] for logs and
/// retry policy without importing a backend-specific exception type.
class PlaybackEngineError {
  final String operation;
  final String message;
  final Object? cause;

  const PlaybackEngineError({
    required this.operation,
    required this.message,
    this.cause,
  });

  @override
  String toString() => '$operation: $message';
}

class PlaybackEngineState {
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration bufferedPosition;
  final Duration duration;
  final double volume;
  /// The source currently audible (or paused) in the active slot.
  final PlaybackSource? source;
  /// True once a next source has been opened in the private standby slot.
  final PlaybackSource? preloadedSource;
  /// True while a crossfade is running. Commands must be able to cancel it.
  final bool isTransitioning;

  /// The audio bitrate of the currently playing source, if available.
  final double? audioBitrate;

  final int? audioSampleRate;

  final PlaybackEngineError? error;

  const PlaybackEngineState({
    required this.isPlaying,
    required this.isBuffering,
    required this.position,
    this.bufferedPosition = Duration.zero,
    required this.duration,
    required this.volume,
    this.source,
    this.preloadedSource,
    this.isTransitioning = false,
    this.audioBitrate,
    this.audioSampleRate,
    this.error,
  });

  PlaybackEngineState copyWith({
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? bufferedPosition,
    Duration? duration,
    double? volume,
    PlaybackSource? source,
    PlaybackSource? preloadedSource,
    bool? isTransitioning,
    double? audioBitrate,
    int? audioSampleRate,
    PlaybackEngineError? error,
  }) => PlaybackEngineState(
    isPlaying: isPlaying ?? this.isPlaying,
    isBuffering: isBuffering ?? this.isBuffering,
    position: position ?? this.position,
    bufferedPosition: bufferedPosition ?? this.bufferedPosition,
    duration: duration ?? this.duration,
    volume: volume ?? this.volume,
    source: source ?? this.source,
    preloadedSource: preloadedSource ?? this.preloadedSource,
    isTransitioning: isTransitioning ?? this.isTransitioning,
    audioBitrate: audioBitrate ?? this.audioBitrate,
    audioSampleRate: audioSampleRate ?? this.audioSampleRate,
    error: error ?? this.error,
  );

  static const initial = PlaybackEngineState(
    isPlaying: false,
    isBuffering: false,
    position: Duration.zero,
    bufferedPosition: Duration.zero,
    duration: Duration.zero,
    volume: 1,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlaybackEngineState &&
        other.isPlaying == isPlaying &&
        other.isBuffering == isBuffering &&
        other.position == position &&
        other.bufferedPosition == bufferedPosition &&
        other.duration == duration &&
        other.volume == volume &&
        other.source == source &&
        other.preloadedSource == preloadedSource &&
        other.isTransitioning == isTransitioning &&
        other.audioBitrate == audioBitrate &&
        other.audioSampleRate == audioSampleRate &&
        other.error == error;
  }

  @override
  int get hashCode => Object.hash(
    isPlaying,
    isBuffering,
    position,
    bufferedPosition,
    duration,
    volume,
    source,
    preloadedSource,
    isTransitioning,
    audioBitrate,
    audioSampleRate,
    error,
  );
}
