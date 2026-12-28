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

/// Standard 5-band graphic equalizer center frequencies (Hz).
const List<int> kEqualizerBandFrequencies = [60, 230, 910, 3600, 14000];

/// Minimum and maximum equalizer band gain in dB.
const double kEqualizerMinGainDb = -12.0;
const double kEqualizerMaxGainDb = 12.0;

/// Minimum and maximum playback speed multiplier.
const double kMinPlaybackRate = 0.5;
const double kMaxPlaybackRate = 2.0;

/// Default flat 5-band equalizer gains (dB).
List<double> defaultEqualizerBands() =>
    List<double>.filled(kEqualizerBandFrequencies.length, 0.0);

/// Normalizes an equalizer band list to exactly [kEqualizerBandFrequencies.length]
/// entries clamped to `[kEqualizerMinGainDb, kEqualizerMaxGainDb]`.
List<double> normalizeEqualizerBands(List<double>? bands) {
  final count = kEqualizerBandFrequencies.length;
  if (bands == null || bands.isEmpty) {
    return List<double>.filled(count, 0.0);
  }
  return List<double>.generate(count, (i) {
    final value = i < bands.length ? bands[i] : 0.0;
    if (!value.isFinite) return 0.0;
    return value.clamp(kEqualizerMinGainDb, kEqualizerMaxGainDb).toDouble();
  }, growable: false);
}

/// Builds a mpv `'af'` filter string from EQ settings, or `''` when no EQ
/// bands are active.
///
/// `media_kit_libs_audio` compiles FFmpeg with `--disable-filters
/// --enable-filter=overlay --enable-filter=equalizer`, so only `equalizer` is
/// safe to pass inside `lavfi=[...]`. Loudness normalization uses mpv's native
/// ReplayGain properties.
String buildAudioFilterString(PlaybackEngineSettings settings) {
  if (!settings.equalizerEnabled) return '';

  final filters = <String>[];
  final bands = normalizeEqualizerBands(settings.equalizerBands);
  for (var i = 0; i < kEqualizerBandFrequencies.length; i++) {
    final gain = bands[i];
    if (gain.abs() < 0.05) continue;
    final freq = kEqualizerBandFrequencies[i];
    filters.add('equalizer=f=$freq:t=q:w=1.41:g=${gain.toStringAsFixed(2)}');
  }

  if (filters.isEmpty) return '';
  return 'lavfi=[${filters.join(',')}]';
}

class PlaybackEngineSettings {
  final bool gaplessEnabled;
  final bool crossfadeEnabled;
  final Duration crossfadeDuration;
  final bool equalizerEnabled;
  final List<double> equalizerBands;
  final bool loudnessNormalizationEnabled;

  PlaybackEngineSettings({
    this.gaplessEnabled = false,
    this.crossfadeEnabled = false,
    this.crossfadeDuration = const Duration(seconds: 3),
    this.equalizerEnabled = false,
    List<double>? equalizerBands,
    this.loudnessNormalizationEnabled = false,
  }) : assert(
         !crossfadeDuration.isNegative,
         'Crossfade duration must be non-negative.',
       ),
       equalizerBands = List<double>.unmodifiable(
         normalizeEqualizerBands(equalizerBands),
       );

  PlaybackEngineSettings copyWith({
    bool? gaplessEnabled,
    bool? crossfadeEnabled,
    Duration? crossfadeDuration,
    bool? equalizerEnabled,
    List<double>? equalizerBands,
    bool? loudnessNormalizationEnabled,
  }) => PlaybackEngineSettings(
    gaplessEnabled: gaplessEnabled ?? this.gaplessEnabled,
    crossfadeEnabled: crossfadeEnabled ?? this.crossfadeEnabled,
    crossfadeDuration: crossfadeDuration ?? this.crossfadeDuration,
    equalizerEnabled: equalizerEnabled ?? this.equalizerEnabled,
    equalizerBands: equalizerBands ?? this.equalizerBands,
    loudnessNormalizationEnabled:
        loudnessNormalizationEnabled ?? this.loudnessNormalizationEnabled,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PlaybackEngineSettings) return false;
    if (other.gaplessEnabled != gaplessEnabled ||
        other.crossfadeEnabled != crossfadeEnabled ||
        other.crossfadeDuration != crossfadeDuration ||
        other.equalizerEnabled != equalizerEnabled ||
        other.loudnessNormalizationEnabled != loudnessNormalizationEnabled ||
        other.equalizerBands.length != equalizerBands.length) {
      return false;
    }
    for (var i = 0; i < equalizerBands.length; i++) {
      if (other.equalizerBands[i] != equalizerBands[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    gaplessEnabled,
    crossfadeEnabled,
    crossfadeDuration,
    equalizerEnabled,
    loudnessNormalizationEnabled,
    Object.hashAll(equalizerBands),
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
  final double playbackRate;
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
    this.playbackRate = 1.0,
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
    double? playbackRate,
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
    playbackRate: playbackRate ?? this.playbackRate,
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
    playbackRate: 1.0,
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
        other.playbackRate == playbackRate &&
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
    playbackRate,
    source,
    preloadedSource,
    isTransitioning,
    audioBitrate,
    audioSampleRate,
    error,
  );
}
