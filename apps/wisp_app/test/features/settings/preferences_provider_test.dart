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
}
