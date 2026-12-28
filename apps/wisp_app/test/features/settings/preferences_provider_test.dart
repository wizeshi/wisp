// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/utils/ui_scale.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';

Future<void> _waitUntilLoaded(PreferencesProvider provider) async {
  if (provider.isLoaded) return;
  final completer = Completer<void>();
  void listener() {
    if (provider.isLoaded && !completer.isCompleted) {
      completer.complete();
    }
  }

  provider.addListener(listener);
  try {
    await completer.future.timeout(const Duration(seconds: 5));
  } finally {
    provider.removeListener(listener);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PreferencesProvider paused background widgets', () {
    test('defaults to all PausedBackgroundWidget values when unset', () async {
      SharedPreferences.setMockInitialValues({});

      final provider = PreferencesProvider();
      await _waitUntilLoaded(provider);

      expect(
        provider.pausedBackgroundWidgetsEnabled,
        equals(PausedBackgroundWidget.values),
      );
      expect(
        provider.pausedBackgroundWidgetsEnabled,
        contains(PausedBackgroundWidget.lyricsPreview),
      );
    });

    test('preserves explicitly saved empty list', () async {
      SharedPreferences.setMockInitialValues({
        'paused_background_widgets_enabled': <String>[],
      });

      final provider = PreferencesProvider();
      await _waitUntilLoaded(provider);

      expect(provider.pausedBackgroundWidgetsEnabled, isEmpty);
    });
  });

  group('PreferencesProvider LAN Connect', () {
    test('defaults to true when unset and persists toggles', () async {
      SharedPreferences.setMockInitialValues({});

      final provider = PreferencesProvider();
      await _waitUntilLoaded(provider);
      expect(provider.lanConnectEnabled, isTrue);

      await provider.setLanConnectEnabled(false);
      expect(provider.lanConnectEnabled, isFalse);

      final reloaded = PreferencesProvider();
      await _waitUntilLoaded(reloaded);
      expect(reloaded.lanConnectEnabled, isFalse);

      await reloaded.setLanConnectEnabled(true);
      expect(reloaded.lanConnectEnabled, isTrue);
    });
  });

  group('PreferencesProvider provider order & unified enablement', () {
    test('persists and restores audio provider priority order across restarts', () async {
      SharedPreferences.setMockInitialValues({});

      final provider = PreferencesProvider();
      await _waitUntilLoaded(provider);

      await provider.setCartridgeOrder('audio', ['qobuz', 'spotify', 'youtube']);
      expect(provider.getCartridgeOrder('audio'), ['qobuz', 'spotify', 'youtube']);

      final reloaded = PreferencesProvider();
      await _waitUntilLoaded(reloaded);
      expect(reloaded.getCartridgeOrder('audio'), ['qobuz', 'spotify', 'youtube']);
      expect(
        await PreferencesProvider.getCartridgeOrderStatic('audio'),
        ['qobuz', 'spotify', 'youtube'],
      );
    });

    test('migrates legacy bool enablement keys and persists uniformly', () async {
      SharedPreferences.setMockInitialValues({
        'audio_youtube_enabled': false,
        'lyrics_lrclib_enabled': false,
        'lyrics_spotify_enabled': true,
      });

      final provider = PreferencesProvider();
      await _waitUntilLoaded(provider);

      expect(provider.isCartridgeEnabled('youtube', type: 'audio'), isFalse);
      expect(provider.isCartridgeEnabled('lrclib', type: 'lyrics'), isFalse);
      expect(provider.isCartridgeEnabled('spotify', type: 'lyrics'), isTrue);

      await provider.setCartridgeEnabled('spotify', false, type: 'lyrics');
      await provider.setCartridgeEnabled('lrclib', true, type: 'lyrics');
      await provider.setCartridgeEnabled('youtube', true, type: 'audio');

      final reloaded = PreferencesProvider();
      await _waitUntilLoaded(reloaded);
      expect(reloaded.isCartridgeEnabled('youtube', type: 'audio'), isTrue);
      expect(reloaded.isCartridgeEnabled('lrclib', type: 'lyrics'), isTrue);
      expect(reloaded.isCartridgeEnabled('spotify', type: 'lyrics'), isFalse);
      expect(
        await PreferencesProvider.isCartridgeEnabledStatic(
          'spotify',
          type: 'lyrics',
        ),
        isFalse,
      );
      expect(
        await PreferencesProvider.isCartridgeEnabledStatic(
          'lrclib',
          type: 'lyrics',
        ),
        isTrue,
      );
      expect(
        await PreferencesProvider.isCartridgeEnabledStatic(
          'youtube',
          type: 'audio',
        ),
        isTrue,
      );
    });
  });

  group('PreferencesProvider UI scale', () {
    test('defaults to 100%, persists changes, and normalizes invalid stored values', () async {
      SharedPreferences.setMockInitialValues({});

      final provider = PreferencesProvider();
      await _waitUntilLoaded(provider);
      expect(provider.uiScalePercent, kDefaultUiScalePercent);
      expect(await PreferencesProvider.getUiScalePercentStatic(), 100);

      await provider.setUiScalePercent(120);
      expect(provider.uiScalePercent, 120);
      expect(await PreferencesProvider.getUiScalePercentStatic(), 120);

      final reloaded = PreferencesProvider();
      await _waitUntilLoaded(reloaded);
      expect(reloaded.uiScalePercent, 120);

      SharedPreferences.setMockInitialValues({'ui_scale_percent': 95});
      final snapped = PreferencesProvider();
      await _waitUntilLoaded(snapped);
      expect(snapped.uiScalePercent, 90);
      expect(await PreferencesProvider.getUiScalePercentStatic(), 90);
    });

    test('stepUiScalePercent steps cleanly and clamps at 70% and 130%', () async {
      SharedPreferences.setMockInitialValues({});

      final provider = PreferencesProvider();
      await _waitUntilLoaded(provider);

      await provider.stepUiScalePercent(1);
      expect(provider.uiScalePercent, 110);

      await provider.setUiScalePercent(130);
      await provider.stepUiScalePercent(1);
      expect(provider.uiScalePercent, 130);

      await provider.setUiScalePercent(70);
      await provider.stepUiScalePercent(-1);
      expect(provider.uiScalePercent, 70);
    });
  });

  group('PreferencesProvider bypass cartridge min version', () {
    tearDown(() {
      AppVersionUtils.bypassMinAppVersion = false;
    });

    test('persists bypass setting and gates activation on debugModeEnabled', () async {
      SharedPreferences.setMockInitialValues({
        'debug_mode_enabled': true,
      });

      final provider = PreferencesProvider();
      await _waitUntilLoaded(provider);

      expect(provider.debugModeEnabled, isTrue);
      expect(provider.bypassCartridgeMinVersion, isFalse);
      expect(AppVersionUtils.bypassMinAppVersion, isFalse);

      await provider.setBypassCartridgeMinVersion(true);
      expect(provider.bypassCartridgeMinVersion, isTrue);
      expect(AppVersionUtils.bypassMinAppVersion, isTrue);
      expect(
        await PreferencesProvider.isBypassCartridgeMinVersionEnabledStatic(),
        isTrue,
      );

      // Disabling debug mode turns off the active bypass immediately.
      await provider.setDebugModeEnabled(false);
      expect(AppVersionUtils.bypassMinAppVersion, isFalse);
      expect(
        await PreferencesProvider.isBypassCartridgeMinVersionEnabledStatic(),
        isFalse,
      );

      // Re-enabling debug mode restores the persisted bypass flag.
      await provider.setDebugModeEnabled(true);
      expect(AppVersionUtils.bypassMinAppVersion, isTrue);
    });
  });

  group('PreferencesProvider EQ, loudness normalization, and playback speed', () {
    test('defaults and persists 5-band EQ, presets, loudness, and playback speed', () async {
      SharedPreferences.setMockInitialValues({});

      final provider = PreferencesProvider();
      await _waitUntilLoaded(provider);

      expect(provider.equalizerEnabled, isFalse);
      expect(provider.equalizerBands, [0.0, 0.0, 0.0, 0.0, 0.0]);
      expect(provider.equalizerPreset, 'Flat');
      expect(provider.loudnessNormalizationEnabled, isFalse);
      expect(provider.playbackSpeed, 1.0);

      await provider.setEqualizerEnabled(true);
      await provider.setEqualizerPreset('Bass Boost');
      await provider.setLoudnessNormalizationEnabled(true);
      await provider.setPlaybackSpeed(1.5);

      expect(provider.equalizerEnabled, isTrue);
      expect(provider.equalizerPreset, 'Bass Boost');
      expect(provider.equalizerBands, PreferencesProvider.equalizerPresets['Bass Boost']);
      expect(provider.loudnessNormalizationEnabled, isTrue);
      expect(provider.playbackSpeed, 1.5);

      // Custom curve switches preset to Custom and clamps gains to [-12, 12].
      await provider.setEqualizerBands([20, 0, -2, 1, -20]);
      expect(provider.equalizerPreset, 'Custom');
      expect(provider.equalizerBands, [12.0, 0.0, -2.0, 1.0, -12.0]);

      // Out-of-range playback speed clamps cleanly.
      await provider.setPlaybackSpeed(5.0);
      expect(provider.playbackSpeed, 2.0);
      await provider.setPlaybackSpeed(0.1);
      expect(provider.playbackSpeed, 0.5);
      await provider.setPlaybackSpeed(1.25);

      final reloaded = PreferencesProvider();
      await _waitUntilLoaded(reloaded);
      expect(reloaded.equalizerEnabled, isTrue);
      expect(reloaded.equalizerPreset, 'Custom');
      expect(reloaded.equalizerBands, [12.0, 0.0, -2.0, 1.0, -12.0]);
      expect(reloaded.loudnessNormalizationEnabled, isTrue);
      expect(reloaded.playbackSpeed, 1.25);
    });
  });
}
