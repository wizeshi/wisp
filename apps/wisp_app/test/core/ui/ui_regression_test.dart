// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/connect/services/connect_models.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_about_settings_page.dart';
import 'package:wisp/features/playback/widgets/animated_lyrics_preview.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/widgets/trusted_devices_dialog.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import 'package:wisp/shared/widgets/rows/track_row.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';

class _FakeAudioHandler extends Fake implements WispAudioHandler {
  @override
  GenericSong? get currentTrack => null;

  @override
  PlaybackContext? get playbackContext => null;

  @override
  bool get isPlaying => false;
}

class _FakeMetadataManager extends Fake implements MetadataManager {
  @override
  bool isTrackLiked(String trackId, {String? cartridgeId, String? source}) =>
      false;

  @override
  Future<void> ensureLikedTracksLoaded({
    String? cartridgeId,
    String? source,
  }) async {}

  @override
  bool hasLoadedLikedTracksFor({String? cartridgeId, String? source}) => true;
}

Future<PreferencesProvider> _createLoadedPreferences([
  Map<String, Object> initialValues = const {},
]) async {
  SharedPreferences.setMockInitialValues(initialValues);
  final prefs = PreferencesProvider();
  if (!prefs.isLoaded) {
    final completer = Completer<void>();
    void listener() {
      if (prefs.isLoaded && !completer.isCompleted) {
        completer.complete();
      }
    }

    prefs.addListener(listener);
    await completer.future.timeout(const Duration(seconds: 5));
    prefs.removeListener(listener);
  }
  return prefs;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Provider.debugCheckInvalidValueType = null;
  });

  group('mobileBottomBarBaseHeight', () {
    test('returns style-specific base overlay heights', () {
      expect(mobileBottomBarBaseHeight(AppStyle.AppleMusic), 142.0);
      expect(mobileBottomBarBaseHeight(AppStyle.Original), 148.0);
      expect(mobileBottomBarBaseHeight(AppStyle.Spotify), 124.0);
    });
  });

  group('NavigationState route sync', () {
    test('maps locations for mobile and desktop layouts', () {
      expect(
        NavigationState.tabIndexForLocation('/home', isDesktop: false),
        0,
      );
      expect(
        NavigationState.tabIndexForLocation('/search?q=abc', isDesktop: false),
        1,
      );
      expect(
        NavigationState.tabIndexForLocation('/library', isDesktop: false),
        2,
      );
      expect(
        NavigationState.tabIndexForLocation('/settings', isDesktop: false),
        isNull,
      );
      expect(
        NavigationState.tabIndexForLocation('/settings', isDesktop: true),
        3,
      );

      final nav = NavigationState();
      nav.syncNavIndexFromLocation('/search', isDesktop: false);
      expect(nav.selectedNavIndex, 1);

      nav.syncNavIndexFromLocation('/settings', isDesktop: false);
      expect(nav.selectedNavIndex, 1);

      nav.syncNavIndexFromLocation('/settings', isDesktop: true);
      expect(nav.selectedNavIndex, 3);
    });
  });

  group('TrackRow multi-artist overflow protection', () {
    testWidgets('truncates long multi-artist names when onArtistTap is set', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences();

      final artists = [
        GenericSimpleArtist(
          id: 'a1',
          name: 'First Very Long Artist Name',
          source: 'spotify',
          thumbnailUrl: '',
        ),
        GenericSimpleArtist(
          id: 'a2',
          name: 'Second Extremely Long Collaborator Name',
          source: 'spotify',
          thumbnailUrl: '',
        ),
      ];
      final track = GenericSong(
        id: 't1',
        source: 'spotify',
        title: 'Long Multi-Artist Track Title Example',
        durationSecs: 180,
        explicit: false,
        artists: artists,
        album: GenericSimpleAlbum(
          id: 'alb1',
          title: 'Album',
          source: 'spotify',
          thumbnailUrl: '',
          label: 'Label',
          releaseDate: DateTime(2025, 1, 1),
          artists: artists,
        ),
        thumbnailUrl: '',
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
            Provider<WispAudioHandler>.value(value: _FakeAudioHandler()),
            Provider<MetadataManager>.value(value: _FakeMetadataManager()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Spotify),
            home: Scaffold(
              body: SizedBox(
                width: 240,
                child: TrackRow(
                  track: track,
                  index: 1,
                  onArtistTap: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('Mobile About 7-tap debug unlock', () {
    testWidgets('enables debug mode on 7th logo tap', (tester) async {
      final prefs = await _createLoadedPreferences();
      expect(prefs.debugModeEnabled, isFalse);

      await tester.pumpWidget(
        ChangeNotifierProvider<PreferencesProvider>.value(
          value: prefs,
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Original),
            home: MobileAboutSettingsPage(
              checkForUpdatesOverride: () async => true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final logoFinder = find.byType(Image);
      expect(logoFinder, findsOneWidget);

      for (var i = 0; i < 6; i++) {
        await tester.tap(logoFinder);
        await tester.pump();
      }
      expect(prefs.debugModeEnabled, isFalse);

      await tester.tap(logoFinder);
      await tester.pumpAndSettle();
      expect(prefs.debugModeEnabled, isTrue);
    });
  });

  group('AppTheme & GenericSwitch contrast', () {
    testWidgets('uses contrasting onPrimary and theme primary on Spotify switch', (
      tester,
    ) async {
      final lightTheme = AppTheme.light(appStyle: AppStyle.Spotify);
      final lightColors = lightTheme.extension<WispColors>()!;
      expect(lightTheme.colorScheme.primary, const Color(0xFF159A43));
      expect(
        lightTheme.colorScheme.onPrimary,
        lightColors.onColor(lightTheme.colorScheme.primary),
      );

      final darkTheme = AppTheme.dark(appStyle: AppStyle.Spotify);
      final darkColors = darkTheme.extension<WispColors>()!;
      expect(darkTheme.colorScheme.primary, const Color(0xFF1DB954));
      expect(
        darkTheme.colorScheme.onPrimary,
        darkColors.onColor(darkTheme.colorScheme.primary),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: GenericSwitch(
              style: AppStyle.Spotify,
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      final materialSwitch = tester.widget<Switch>(find.byType(Switch));
      expect(
        materialSwitch.activeThumbColor,
        lightTheme.colorScheme.primary,
      );

      final appleTheme = AppTheme.dark(appStyle: AppStyle.AppleMusic);
      await tester.pumpWidget(
        MaterialApp(
          theme: appleTheme,
          home: Scaffold(
            body: GenericSwitch(
              style: AppStyle.AppleMusic,
              value: false,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      final appleSwitch = tester.widget<LiquidGlassSwitch>(
        find.byType(LiquidGlassSwitch),
      );
      expect(appleSwitch.thumbColor, Colors.white);
    });
  });

  group('TrustedDevicesDialog styling', () {
    testWidgets('uses surfaceElevated and destructive red Forget button', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences();
      await prefs.upsertTrustedDevice(
        TrustedDevice(
          id: 'dev-1',
          name: 'Living Room PC',
          platform: 'windows',
          trustedAt: DateTime(2026, 1, 1),
          lastConnectionAt: DateTime(2026, 1, 2),
        ),
      );

      final lightTheme = AppTheme.light(appStyle: AppStyle.Original);
      await tester.pumpWidget(
        ChangeNotifierProvider<PreferencesProvider>.value(
          value: prefs,
          child: MaterialApp(
            theme: lightTheme,
            home: const Scaffold(body: TrustedDevicesDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
      expect(
        dialog.backgroundColor,
        lightTheme.extension<WispColors>()!.surfaceElevated,
      );

      final forgetText = tester.widget<Text>(find.text('Forget'));
      expect(forgetText.style?.color, Colors.red[700]);
    });
  });

  group('AnimatedLyricsPreviewList inset handling', () {
    testWidgets('uses EdgeInsets.zero even under top MediaQuery padding', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: const MediaQuery(
            data: MediaQueryData(padding: EdgeInsets.only(top: 48)),
            child: Scaffold(
              body: AnimatedLyricsPreviewList(
                lines: [
                  LyricsLine(content: 'First line', startTimeMs: 0),
                  LyricsLine(content: 'Second line', startTimeMs: 1000),
                ],
                textStyle: TextStyle(fontSize: 16),
                enableWordFill: false,
              ),
            ),
          ),
        ),
      );

      final animatedList = tester.widget<AnimatedList>(
        find.byType(AnimatedList),
      );
      expect(animatedList.padding, EdgeInsets.zero);
    });
  });
}
