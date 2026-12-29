import 'package:flutter_test/flutter_test.dart';
import 'package:wisp_playback_engine/wisp_playback_engine.dart';

void main() {
  group('PlaybackEngineState equality', () {
    test('treats identical state snapshots as equal', () {
      final source = PlaybackSource(
        uri: Uri.parse('https://example.com/audio.m4a'),
        debugLabel: 'track-1',
      );
      final a = PlaybackEngineState(
        isPlaying: true,
        isBuffering: false,
        position: const Duration(seconds: 12),
        bufferedPosition: const Duration(seconds: 30),
        duration: const Duration(minutes: 3),
        volume: 0.85,
        source: source,
        audioBitrate: 256,
        audioSampleRate: 48000,
      );
      final b = PlaybackEngineState(
        isPlaying: true,
        isBuffering: false,
        position: const Duration(seconds: 12),
        bufferedPosition: const Duration(seconds: 30),
        duration: const Duration(minutes: 3),
        volume: 0.85,
        source: source,
        audioBitrate: 256,
        audioSampleRate: 48000,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('distinguishes states when any tracked field changes', () {
      final base = PlaybackEngineState.initial;
      expect(base.copyWith(isPlaying: true), isNot(equals(base)));
      expect(
        base.copyWith(position: const Duration(milliseconds: 250)),
        isNot(equals(base)),
      );
      expect(base.copyWith(volume: 0.5), isNot(equals(base)));
    });

    test('copyWith preserves audioBitrate and audioSampleRate', () {
      const state = PlaybackEngineState(
        isPlaying: true,
        isBuffering: false,
        position: Duration.zero,
        bufferedPosition: Duration.zero,
        duration: Duration(minutes: 2),
        volume: 1,
        audioBitrate: 320,
        audioSampleRate: 44100,
      );

      final updated = state.copyWith(position: const Duration(seconds: 10));
      expect(updated.audioBitrate, 320);
      expect(updated.audioSampleRate, 44100);

      final overridden = updated.copyWith(
        audioBitrate: 960,
        audioSampleRate: 96000,
      );
      expect(overridden.audioBitrate, 960);
      expect(overridden.audioSampleRate, 96000);
    });

    test('tracks playbackRate in equality and copyWith', () {
      const base = PlaybackEngineState.initial;
      expect(base.playbackRate, 1.0);
      final fast = base.copyWith(playbackRate: 1.5);
      expect(fast.playbackRate, 1.5);
      expect(fast, isNot(equals(base)));
      expect(fast.copyWith(playbackRate: 1.0), equals(base));
    });
  });

  group('PlaybackEngineSettings & audio filter builder', () {
    test('defaults to 5 flat bands and disabled filters', () {
      final settings = PlaybackEngineSettings();
      expect(kEqualizerBandFrequencies, [60, 230, 910, 3600, 14000]);
      expect(settings.equalizerEnabled, isFalse);
      expect(settings.equalizerBands, [0, 0, 0, 0, 0]);
      expect(settings.loudnessNormalizationEnabled, isFalse);
      expect(buildAudioFilterString(settings), isEmpty);
    });

    test('deep equality compares equalizerBands values', () {
      final a = PlaybackEngineSettings(
        equalizerEnabled: true,
        equalizerBands: [3, 1, 0, -1, 2],
        loudnessNormalizationEnabled: true,
      );
      final b = PlaybackEngineSettings(
        equalizerEnabled: true,
        equalizerBands: [3, 1, 0, -1, 2],
        loudnessNormalizationEnabled: true,
      );
      final c = a.copyWith(equalizerBands: [4, 1, 0, -1, 2]);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('normalizes length and clamps out-of-range gains', () {
      expect(normalizeEqualizerBands([20, -25, double.nan]), [
        12.0,
        -12.0,
        0.0,
        0.0,
        0.0,
      ]);
      expect(
        normalizeEqualizerBands([1, 2, 3, 4, 5, 6]),
        [1, 2, 3, 4, 5],
      );
    });

    test('builds filter string for EQ-only cut', () {
      final settings = PlaybackEngineSettings(
        equalizerEnabled: true,
        equalizerBands: [-4, 0, -2, 0, 0],
      );
      expect(
        buildAudioFilterString(settings),
        'lavfi=[equalizer=f=60:t=q:w=1.41:g=-4.00,equalizer=f=910:t=q:w=1.41:g=-2.00]',
      );
    });

    test('emits only equalizer filters when boosting (no alimiter)', () {
      final settings = PlaybackEngineSettings(
        equalizerEnabled: true,
        equalizerBands: [5, 0, 0, 0, -2],
      );
      expect(
        buildAudioFilterString(settings),
        'lavfi=[equalizer=f=60:t=q:w=1.41:g=5.00,equalizer=f=14000:t=q:w=1.41:g=-2.00]',
      );
    });

    test('does not emit dynaudnorm for loudness normalization', () {
      final settings = PlaybackEngineSettings(
        loudnessNormalizationEnabled: true,
      );
      expect(buildAudioFilterString(settings), isEmpty);
    });

    test('combines EQ without alimiter or dynaudnorm when both enabled', () {
      final settings = PlaybackEngineSettings(
        equalizerEnabled: true,
        equalizerBands: [3, 0, 0, 0, 0],
        loudnessNormalizationEnabled: true,
      );
      expect(
        buildAudioFilterString(settings),
        'lavfi=[equalizer=f=60:t=q:w=1.41:g=3.00]',
      );
    });

    test('returns empty string when EQ enabled but all bands flat', () {
      final settings = PlaybackEngineSettings(
        equalizerEnabled: true,
        equalizerBands: [0, 0.02, -0.04, 0, 0],
      );
      expect(buildAudioFilterString(settings), isEmpty);
    });
  });

  group('MediaKitPlaybackEngine.detectIosSimulator', () {
    test('returns false on non-iOS even with simulator env vars', () {
      expect(
        MediaKitPlaybackEngine.detectIosSimulator(
          isIOS: false,
          environment: {
            'SIMULATOR_DEVICE_NAME': 'iPhone 16 Pro',
            'SIMULATOR_UDID': '00000000-0000-0000-0000-000000000000',
            'SIMULATOR_MODEL_IDENTIFIER': 'iPhone17,1',
          },
        ),
        isFalse,
      );
    });

    test('returns false on iOS without simulator env vars', () {
      expect(
        MediaKitPlaybackEngine.detectIosSimulator(
          isIOS: true,
          environment: {'HOME': '/var/mobile/Containers/Data/Application/ABC'},
        ),
        isFalse,
      );
    });

    test('returns true on iOS when any simulator env var is present', () {
      expect(
        MediaKitPlaybackEngine.detectIosSimulator(
          isIOS: true,
          environment: {'SIMULATOR_DEVICE_NAME': 'iPhone 16 Pro'},
        ),
        isTrue,
      );
      expect(
        MediaKitPlaybackEngine.detectIosSimulator(
          isIOS: true,
          environment: {'SIMULATOR_UDID': '12345678-1234-1234-1234-1234567890AB'},
        ),
        isTrue,
      );
      expect(
        MediaKitPlaybackEngine.detectIosSimulator(
          isIOS: true,
          environment: {'SIMULATOR_MODEL_IDENTIFIER': 'iPhone17,1'},
        ),
        isTrue,
      );
    });
  });

  group('MediaKitPlaybackEngine.mpvBuildLacksIosAudioDriver', () {
    test('returns true for simulator build config without audio drivers', () {
      const simConfig =
          '-Dalsa=disabled -Daudiounit=disabled -Dcoreaudio=disabled '
          '-Djack=disabled -Dopenal=disabled';
      expect(
        MediaKitPlaybackEngine.mpvBuildLacksIosAudioDriver(simConfig),
        isTrue,
      );
    });

    test('returns false for device build config with audiounit enabled', () {
      const deviceConfig =
          '-Dalsa=disabled -Daudiounit=enabled -Dcoreaudio=disabled '
          '-Djack=disabled -Dopenal=disabled';
      expect(
        MediaKitPlaybackEngine.mpvBuildLacksIosAudioDriver(deviceConfig),
        isFalse,
      );
    });

    test('returns false when coreaudio is enabled', () {
      const macConfig =
          '-Dalsa=disabled -Daudiounit=disabled -Dcoreaudio=enabled';
      expect(
        MediaKitPlaybackEngine.mpvBuildLacksIosAudioDriver(macConfig),
        isFalse,
      );
    });

    test('returns false for empty configuration string', () {
      expect(MediaKitPlaybackEngine.mpvBuildLacksIosAudioDriver(''), isFalse);
    });
  });
}
