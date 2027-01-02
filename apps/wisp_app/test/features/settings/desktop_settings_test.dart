// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/local_playlist.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/navigation/views/settings/desktop/desktop_settings_components.dart';
import 'package:wisp/features/navigation/views/settings/desktop/desktop_settings_shell.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp_discord_sdk/wisp_discord_sdk.dart';

class _FakeDiscordService extends Fake implements DiscordService {
  final bool _isLinked;
  final bool _sessionExpired;
  final DiscordConnectionState _connectionState;

  _FakeDiscordService({
    this._isLinked = false,
    this._sessionExpired = false,
    this._connectionState = DiscordConnectionState.unlinked,
  });

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  Future<void> dispose() async {}

  @override
  bool get isLinked => _isLinked;

  @override
  bool get isAuthorizing => false;

  @override
  bool get sessionExpired => _sessionExpired;

  @override
  bool get isPresenceEnabled => true;

  @override
  bool get isSupportedPlatform => true;

  @override
  DiscordConnectionState get connectionState => _connectionState;

  @override
  DiscordUser? get currentUser => null;
}

class _FakeLocalPlaylistState extends Fake implements LocalPlaylistState {
  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  void dispose() {}

  @override
  List<LocalPlaylist> get trashedPlaylists => const [];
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

Widget _wrapTestApp({
  required Widget child,
  required PreferencesProvider prefs,
  DiscordService? discord,
  LocalPlaylistState? localPlaylists,
  ThemeData? theme,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
      ChangeNotifierProvider<DiscordService>.value(
        value: discord ?? _FakeDiscordService(),
      ),
      ChangeNotifierProvider<LocalPlaylistState>.value(
        value: localPlaylists ?? _FakeLocalPlaylistState(),
      ),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.dark(appStyle: AppStyle.Original),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('DesktopSettingsShell navigation & aliases', () {
    testWidgets(
      'renders category rail + Marketplace and switches categories on tap',
      (tester) async {
        final prefs = await _createLoadedPreferences();
        addTearDown(prefs.dispose);
        await tester.binding.setSurfaceSize(const Size(1280, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapTestApp(
            prefs: prefs,
            child: DesktopSettingsShell(
              checkForUpdatesOnInit: false,
              aboutUpdateCheckOverride: () async => true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('Accounts'), findsWidgets);
        expect(find.text('Appearance'), findsOneWidget);
        expect(find.text('Playback'), findsOneWidget);
        expect(find.text('Connections'), findsOneWidget);
        expect(find.text('Storage & Downloads'), findsOneWidget);
        expect(find.text('About'), findsOneWidget);
        expect(find.text('Marketplace'), findsOneWidget);
        expect(find.text('Developer'), findsNothing);
        expect(find.text('Allow writing'), findsOneWidget);

        await tester.tap(find.text('Appearance'));
        await tester.pumpAndSettle();
        expect(find.text('THEME & STYLE'), findsOneWidget);
        expect(find.text('UI scale'), findsOneWidget);

        await tester.tap(find.text('Storage & Downloads'));
        await tester.pumpAndSettle();
        expect(find.text('OVERVIEW'), findsOneWidget);
        expect(find.text('Open folder'), findsOneWidget);
        expect(find.text('Clear cache'), findsOneWidget);

        await tester.tap(find.text('About'));
        await tester.pumpAndSettle();
        expect(find.text('Made with <3 by wizeshi'), findsOneWidget);
        expect(
          find.text(
            WispInfo.version.startsWith('pre-') ? 'Pre-Release' : 'Up to date',
          ),
          findsOneWidget,
        );
        expect(find.text('Open-source licenses'), findsOneWidget);

        await tester.tap(find.text('Open-source licenses'));
        await tester.pumpAndSettle();
        expect(find.text('wisp — GNU GPL v3.0 or later'), findsOneWidget);
        expect(find.text('Google Sans'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'Rustify');
        await tester.pumpAndSettle();
        expect(
          find.text('Rustify (pre-relicense MIT portions)'),
          findsOneWidget,
        );
        expect(find.text('Google Sans'), findsNothing);

        await tester.tap(find.text('Rustify (pre-relicense MIT portions)'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Copyright (c) Davidonchik and Rustify contributors'),
          findsOneWidget,
        );
      },
    );

    testWidgets('maps initialSection canonical slugs and legacy aliases', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences();
      addTearDown(prefs.dispose);
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final cases = <(String, String)>[
        ('credits', 'Made with <3 by wizeshi'),
        ('audio', 'Streaming quality'),
        ('handoff', 'LAN Connect'),
        ('cache', 'Auto-cache while playing'),
        ('preferences', 'Animated canvas'),
      ];

      for (final (section, expectedText) in cases) {
        await tester.pumpWidget(
          _wrapTestApp(
            prefs: prefs,
            child: DesktopSettingsShell(
              key: ValueKey(section),
              initialSection: section,
              checkForUpdatesOnInit: false,
              aboutUpdateCheckOverride: () async => true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(expectedText),
          findsOneWidget,
          reason: 'Expected section "$section" to show "$expectedText"',
        );
      }
    });

    testWidgets(
      'hides Developer when debugModeEnabled is false and falls back when toggled off',
      (tester) async {
        final prefs = await _createLoadedPreferences({
          'debug_mode_enabled': true,
        });
        addTearDown(prefs.dispose);
        await tester.binding.setSurfaceSize(const Size(1280, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapTestApp(
            prefs: prefs,
            child: DesktopSettingsShell(
              initialSection: SettingsCategory.developer.slug,
              checkForUpdatesOnInit: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Developer'), findsWidgets);
        expect(find.text('Recover playlist by ID'), findsOneWidget);

        await prefs.setDebugModeEnabled(false);
        await tester.pumpAndSettle();

        expect(find.text('Developer'), findsNothing);
        expect(find.text('Allow writing'), findsOneWidget);
      },
    );

    testWidgets(
      'Marketplace rail item invokes callback and shows amber update badge',
      (tester) async {
        final prefs = await _createLoadedPreferences();
        addTearDown(prefs.dispose);
        final previousCount =
            CartridgesRepositoryService.instance.updatesAvailableCount.value;
        addTearDown(() {
          CartridgesRepositoryService.instance.updatesAvailableCount.value =
              previousCount;
        });

        CartridgesRepositoryService.instance.updatesAvailableCount.value = 3;
        var marketplaceOpened = false;

        await tester.binding.setSurfaceSize(const Size(1280, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapTestApp(
            prefs: prefs,
            child: DesktopSettingsShell(
              checkForUpdatesOnInit: false,
              onOpenMarketplace: () => marketplaceOpened = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('3'), findsOneWidget);
        expect(find.byType(DesktopSettingsStatusBadge), findsOneWidget);

        await tester.tap(find.text('Marketplace'));
        await tester.pumpAndSettle();
        expect(marketplaceOpened, isTrue);
      },
    );

    testWidgets(
      'shows Discord session-expired banner and reconnect CTA in Connections',
      (tester) async {
        final prefs = await _createLoadedPreferences();
        addTearDown(prefs.dispose);
        final discord = _FakeDiscordService(
          isLinked: false,
          sessionExpired: true,
          connectionState: DiscordConnectionState.sessionExpired,
        );
        await tester.binding.setSurfaceSize(const Size(1280, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapTestApp(
            prefs: prefs,
            discord: discord,
            child: const DesktopSettingsShell(
              initialSection: 'connections',
              checkForUpdatesOnInit: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Account disconnected. Reconnect to resume sharing your listening activity.',
          ),
          findsOneWidget,
        );
        expect(find.text('Reconnect'), findsOneWidget);
      },
    );
  });

  group('DesktopSettingsShell controls & interactions', () {
    testWidgets(
      'Appearance segmented controls and UI scale update PreferencesProvider',
      (tester) async {
        final prefs = await _createLoadedPreferences();
        addTearDown(prefs.dispose);
        await tester.binding.setSurfaceSize(const Size(1280, 820));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapTestApp(
            prefs: prefs,
            child: const DesktopSettingsShell(
              initialSection: 'appearance',
              checkForUpdatesOnInit: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Apple Music'));
        await tester.pumpAndSettle();
        expect(prefs.style, AppStyle.AppleMusic);

        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();
        expect(prefs.themeMode, ThemeMode.light);

        await tester.tap(find.text('120%'));
        await tester.pumpAndSettle();
        expect(prefs.uiScalePercent, 120);
      },
    );

    testWidgets('Playback Crossfade toggle reveals duration slider', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences();
      addTearDown(prefs.dispose);
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          child: const DesktopSettingsShell(
            initialSection: 'playback',
            checkForUpdatesOnInit: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Crossfade duration'), findsNothing);

      await tester.tap(find.text('Crossfade'));
      await tester.pumpAndSettle();

      expect(prefs.crossfadeEnabled, isTrue);
      expect(find.text('Crossfade duration'), findsOneWidget);
    });
  });

  group('DesktopSettingsShell responsive & theme parity', () {
    testWidgets(
      'renders without overflow at wide (1440px), medium (800px), and narrow (550px) widths',
      (tester) async {
        final prefs = await _createLoadedPreferences();
        addTearDown(prefs.dispose);

        for (final size in const [
          Size(1440, 900),
          Size(800, 700),
          Size(550, 700),
        ]) {
          await tester.binding.setSurfaceSize(size);
          for (final section in const [
            'accounts',
            'appearance',
            'playback',
            'connections',
            'storage',
            'about',
          ]) {
            await tester.pumpWidget(
              _wrapTestApp(
                prefs: prefs,
                child: DesktopSettingsShell(
                  key: ValueKey('${size.width}-$section'),
                  initialSection: section,
                  checkForUpdatesOnInit: false,
                  aboutUpdateCheckOverride: () async => true,
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Overflow/exception at $size on section "$section"',
            );
          }
        }
        addTearDown(() => tester.binding.setSurfaceSize(null));
      },
    );

    testWidgets(
      'renders cleanly across Original, Spotify, and Apple Music in Dark and Light themes',
      (tester) async {
        final prefs = await _createLoadedPreferences();
        addTearDown(prefs.dispose);
        await tester.binding.setSurfaceSize(const Size(1100, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final style in AppStyle.values) {
          for (final brightness in Brightness.values) {
            final theme = AppTheme.fromBrightness(brightness, appStyle: style);
            await tester.pumpWidget(
              _wrapTestApp(
                prefs: prefs,
                theme: theme,
                child: DesktopSettingsShell(
                  key: ValueKey('$style-$brightness'),
                  initialSection: 'appearance',
                  checkForUpdatesOnInit: false,
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Exception in $style / $brightness',
            );
          }
        }
      },
    );
  });
}
