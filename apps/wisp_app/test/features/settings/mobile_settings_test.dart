// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/models/local_playlist.dart';
import 'package:wisp/data/sources/cartridges/cartridge_manifest_models.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_about_settings_page.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_appearance_settings_page.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_connections_settings_page.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_developer_settings_page.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_settings_category.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_settings_home.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_storage_settings_page.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/widgets/cache_deletion_dialog.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp_discord_sdk/wisp_discord_sdk.dart';

class _FakeDiscordService extends Fake implements DiscordService {
  final bool _isLinked;
  final bool _sessionExpired;
  final bool _isPresenceEnabled;
  final DiscordConnectionState _connectionState;
  final DiscordUser? _currentUser;

  _FakeDiscordService({
    this._isLinked = false,
    this._sessionExpired = false,
    this._isPresenceEnabled = true,
    this._connectionState = DiscordConnectionState.unlinked,
    this._currentUser,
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
  bool get isPresenceEnabled => _isPresenceEnabled;

  @override
  bool get isSupportedPlatform => true;

  @override
  DiscordConnectionState get connectionState => _connectionState;

  @override
  DiscordUser? get currentUser => _currentUser;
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
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
      ChangeNotifierProvider<DiscordService>.value(
        value: discord ?? _FakeDiscordService(),
      ),
      if (localPlaylists != null)
        ChangeNotifierProvider<LocalPlaylistState>.value(value: localPlaylists),
    ],
    child: MaterialApp(
      theme: AppTheme.dark(appStyle: prefs.style),
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    CartridgesRepositoryService.instance.updatesAvailableCount.value = 0;
    AppVersionUtils.bypassMinAppVersion = false;
  });

  group('MobileSettingsCategory', () {
    test('maps canonical and legacy section slugs', () {
      expect(
        MobileSettingsCategory.fromSection('accounts'),
        MobileSettingsCategory.accounts,
      );
      expect(
        MobileSettingsCategory.fromSection('preferences'),
        MobileSettingsCategory.appearance,
      );
      expect(
        MobileSettingsCategory.fromSection('audio'),
        MobileSettingsCategory.playback,
      );
      expect(
        MobileSettingsCategory.fromSection('handoff'),
        MobileSettingsCategory.connections,
      );
      expect(
        MobileSettingsCategory.fromSection('social'),
        MobileSettingsCategory.connections,
      );
      expect(
        MobileSettingsCategory.fromSection('cache'),
        MobileSettingsCategory.storage,
      );
      expect(
        MobileSettingsCategory.fromSection('trash'),
        MobileSettingsCategory.storage,
      );
      expect(
        MobileSettingsCategory.fromSection('debug'),
        MobileSettingsCategory.developer,
      );
      expect(
        MobileSettingsCategory.fromSection('credits'),
        MobileSettingsCategory.about,
      );
      expect(
        MobileSettingsCategory.fromSection('  APPEARANCE '),
        MobileSettingsCategory.appearance,
      );
      expect(MobileSettingsCategory.fromSection('unknown'), isNull);
      expect(MobileSettingsCategory.fromSection(null), isNull);
    });
  });

  group('MobileSettingsHome', () {
    testWidgets(
      'hides Developer when disabled and reveals it when debug mode is enabled',
      (tester) async {
        final prefs = await _createLoadedPreferences();
        final tappedCategories = <MobileSettingsCategory>[];
        var marketplaceTapped = false;

        await tester.pumpWidget(
          _wrapTestApp(
            prefs: prefs,
            child: MobileSettingsHome(
              checkForUpdatesOnInit: false,
              onOpenCategory: tappedCategories.add,
              onOpenMarketplace: () => marketplaceTapped = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Settings'),
          ),
          findsOneWidget,
        );
        expect(find.text('SERVICES'), findsNothing);
        expect(find.text('APP & MEDIA'), findsNothing);
        expect(find.text('SYSTEM'), findsNothing);
        expect(find.byType(Divider), findsNothing);

        for (final title in [
          'Accounts',
          'Marketplace',
          'Appearance',
          'Playback',
          'Connections',
          'Storage & Downloads',
          'About',
        ]) {
          await tester.scrollUntilVisible(find.text(title), 200);
          expect(find.text(title), findsOneWidget);
        }
        expect(find.text('Developer'), findsNothing);

        await prefs.setDebugModeEnabled(true);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Developer'), 200);
        expect(find.text('Developer'), findsOneWidget);

        await tester.scrollUntilVisible(find.text('Accounts'), -200);
        await tester.tap(find.text('Accounts'));
        await tester.pump();
        expect(tappedCategories, [MobileSettingsCategory.accounts]);

        await tester.tap(find.text('Marketplace'));
        await tester.pump();
        expect(marketplaceTapped, isTrue);
      },
    );

    testWidgets('shows marketplace update pill when updates are available', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences();
      CartridgesRepositoryService.instance.updatesAvailableCount.value = 2;

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          child: const MobileSettingsHome(checkForUpdatesOnInit: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 updates'), findsOneWidget);
    });
  });

  group('MobileAppearanceSettingsPage', () {
    testWidgets('picks style from bottom sheet and toggles animated canvas', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences({
        'preferred_style': 'Spotify',
        'animated_canvas_enabled': true,
      });

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          child: const MobileAppearanceSettingsPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Spotify'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);

      await tester.tap(find.text('Style'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Apple Music'));
      await tester.pumpAndSettle();

      expect(prefs.style, AppStyle.AppleMusic);
      expect(find.text('Apple Music'), findsOneWidget);

      await tester.tap(find.text('Animated canvas'));
      await tester.pumpAndSettle();

      expect(prefs.animatedCanvasEnabled, isFalse);
    });
  });

  group('MobileConnectionsSettingsPage', () {
    testWidgets('shows simplified unlinked and sessionExpired Discord states', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences();
      final unlinkedDiscord = _FakeDiscordService(
        isLinked: false,
        sessionExpired: false,
      );

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          discord: unlinkedDiscord,
          child: const MobileConnectionsSettingsPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Connect Discord'), 200);
      expect(find.text('LAN HANDOFF'), findsNothing);
      expect(find.text('DISCORD'), findsOneWidget);
      expect(find.text('Connect Discord'), findsOneWidget);
      expect(find.text('Share listening activity on Discord'), findsOneWidget);

      final expiredDiscord = _FakeDiscordService(
        isLinked: false,
        sessionExpired: true,
      );

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          discord: expiredDiscord,
          child: const MobileConnectionsSettingsPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Reconnect Discord'), 200);
      expect(find.text('Reconnect Discord'), findsOneWidget);
      expect(
        find.text('Session expired · Reconnect to resume'),
        findsOneWidget,
      );
    });

    testWidgets('shows linked Discord profile and toggles listening activity', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences({
        'discord_presence_enabled': true,
      });
      final linkedDiscord = _FakeDiscordService(
        isLinked: true,
        isPresenceEnabled: true,
        connectionState: DiscordConnectionState.connected,
        currentUser: const DiscordUser(
          id: 123,
          username: 'wizeshi',
          displayName: 'Wizeshi',
          globalName: 'Wizeshi',
          avatarUrl: '',
        ),
      );

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          discord: linkedDiscord,
          child: const MobileConnectionsSettingsPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Disconnect Discord'), 200);
      expect(find.text('Wizeshi'), findsOneWidget);
      expect(find.text('@wizeshi · Connected'), findsOneWidget);
      expect(find.text('Share listening activity'), findsOneWidget);
      expect(find.text('Disconnect Discord'), findsOneWidget);

      await tester.ensureVisible(find.text('Share listening activity'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share listening activity'));
      await tester.pumpAndSettle();
      expect(prefs.discordPresenceEnabled, isFalse);
    });
  });

  group('MobileDeveloperSettingsPage & MobileAboutSettingsPage', () {
    testWidgets('toggles debug mode to reveal auto-register cartridges', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences({
        'debug_mode_enabled': false,
      });

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          child: const MobileDeveloperSettingsPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Auto-register local cartridges'), findsNothing);
      expect(find.text('Recover playlist by ID'), findsOneWidget);

      await tester.tap(find.text('Debug mode'));
      await tester.pumpAndSettle();

      expect(prefs.debugModeEnabled, isTrue);
      expect(find.text('Auto-register local cartridges'), findsOneWidget);
    });

    testWidgets('renders About hero and update status cleanly', (tester) async {
      final prefs = await _createLoadedPreferences();

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          child: MobileAboutSettingsPage(
            checkForUpdatesOverride: () async => false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('wisp'), findsOneWidget);
      expect(find.text('made with <3 by wizeshi'), findsOneWidget);
      expect(find.text('GitHub'), findsOneWidget);
      expect(find.text('Open-source licenses'), findsOneWidget);
      expect(find.textContaining('Update available'), findsOneWidget);

      await tester.tap(find.text('Open-source licenses'));
      await tester.pumpAndSettle();
      expect(find.text('wisp — GNU GPL v3.0 or later'), findsOneWidget);
      expect(find.text('Google Sans'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'librespot');
      await tester.pumpAndSettle();
      expect(find.text('librespot (shannon-0.2.0)'), findsOneWidget);
      expect(find.text('Google Sans'), findsNothing);

      await tester.tap(find.text('librespot (shannon-0.2.0)'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Copyright (c) librespot contributors'),
        findsOneWidget,
      );
    });
  });

  group('MobileStorageSettingsPage & CacheDeletionDialog', () {
    test('storage cap stops span 100 MB to 12 GB with clean formatting', () {
      expect(kStorageCapStopsMB.first, 100);
      expect(kStorageCapStopsMB.last, 12288);

      expect(storageCapStopIndexForMB(750), kStorageCapStopsMB.indexOf(750));
      expect(storageCapStopIndexForMB(12288), kStorageCapStopsMB.length - 1);
      // Legacy intermediate value maps cleanly to the nearest stop (1024 MB).
      expect(
        kStorageCapStopsMB[storageCapStopIndexForMB(1151)],
        1024,
      );

      expect(storageCapMBForStopIndex(0), 100);
      expect(
        storageCapMBForStopIndex((kStorageCapStopsMB.length - 1).toDouble()),
        12288,
      );
      expect(storageCapMBForStopIndex(-5), 100);
      expect(storageCapMBForStopIndex(999), 12288);

      expect(formatStorageCapMB(750), '750 MB');
      expect(formatStorageCapMB(1024), '1 GB');
      expect(formatStorageCapMB(1536), '1.5 GB');
      expect(formatStorageCapMB(4096), '4 GB');
      expect(formatStorageCapMB(12288), '12 GB');
    });

    testWidgets('persists and displays 12 GB max cache size', (tester) async {
      addTearDown(AudioStorageService.instance.resetForTesting);
      final prefs = await _createLoadedPreferences();
      final localPlaylists = _FakeLocalPlaylistState();

      await AudioCacheManager.instance.setMaxCacheSize(12288 * 1024 * 1024);
      expect(AudioCacheManager.instance.maxCacheSizeMB, 12288);

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          localPlaylists: localPlaylists,
          child: const MobileStorageSettingsPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('12 GB'), 200);
      expect(find.text('12 GB'), findsOneWidget);
    });

    testWidgets('shows only TRASH section header on storage page', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences();
      final localPlaylists = _FakeLocalPlaylistState();

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          localPlaylists: localPlaylists,
          child: const MobileStorageSettingsPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('STORAGE'), findsNothing);
      expect(find.text('BEHAVIOR'), findsNothing);
      expect(find.text('LIMITS'), findsNothing);

      await tester.scrollUntilVisible(find.text('TRASH'), 200);
      expect(find.text('TRASH'), findsOneWidget);
    });

    testWidgets('CacheDeletionDialog toggles categories and select all', (
      tester,
    ) async {
      final prefs = await _createLoadedPreferences();

      await tester.pumpWidget(
        _wrapTestApp(
          prefs: prefs,
          child: const Scaffold(
            body: CacheDeletionDialog(isBottomSheet: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Clear cache'), findsOneWidget);
      expect(find.text('Choose what to remove'), findsOneWidget);
      expect(find.text('Streaming Audio Cache'), findsOneWidget);
      expect(find.text('Offline Downloads'), findsOneWidget);
      expect(find.text('Artwork & Cover Images'), findsOneWidget);
      expect(find.text('Lyrics & Sync Offsets'), findsOneWidget);
      expect(find.text('Metadata & Catalog Data'), findsOneWidget);
      expect(find.text('YouTube Audio Match Cache'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Streaming Audio Cache'));
      await tester.pumpAndSettle();
      expect(find.text('Delete (1)'), findsOneWidget);

      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      expect(find.text('Clear all'), findsOneWidget);
      expect(find.text('Delete (6)'), findsOneWidget);

      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();
      expect(find.text('Select all'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });
  });

  group('MobileDeveloperSettingsPage', () {
    testWidgets(
      'shows Bypass Cartridge minimum version toggle only when debug mode is enabled',
      (tester) async {
        final prefsOff = await _createLoadedPreferences({
          'debug_mode_enabled': false,
        });
        await tester.pumpWidget(
          _wrapTestApp(
            prefs: prefsOff,
            localPlaylists: _FakeLocalPlaylistState(),
            child: const MobileDeveloperSettingsPage(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Debug mode'), findsOneWidget);
        expect(find.text('Auto-register local cartridges'), findsNothing);
        expect(find.text('Bypass cartridge minimum version'), findsNothing);

        final prefsOn = await _createLoadedPreferences({
          'debug_mode_enabled': true,
        });
        await tester.pumpWidget(
          _wrapTestApp(
            prefs: prefsOn,
            localPlaylists: _FakeLocalPlaylistState(),
            child: const MobileDeveloperSettingsPage(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Auto-register local cartridges'), findsOneWidget);
        expect(find.text('Bypass cartridge minimum version'), findsOneWidget);

        await tester.tap(find.text('Bypass cartridge minimum version'));
        await tester.pumpAndSettle();
        expect(prefsOn.bypassCartridgeMinVersion, isTrue);
        expect(AppVersionUtils.bypassMinAppVersion, isTrue);
      },
    );
  });
}
