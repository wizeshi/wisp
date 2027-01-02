// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/library/state/local_playlists.dart';
import 'package:wisp/features/navigation/router/app_routes.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/features/navigation/views/library/view.dart';
import 'package:wisp/features/navigation/views/search/view.dart';
import 'package:wisp/features/navigation/views/user/view.dart';
import 'package:wisp/features/playback/widgets/full_player/components/canvas_video.dart';
import 'package:wisp/features/search/state/search_state.dart';
import 'package:wisp/features/navigation/views/settings/desktop/desktop_settings_shell.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/shared/widgets/display/marquee_text.dart';

class _StubMetadataManager extends MetadataManager {
  _StubMetadataManager();

  @override
  bool get hasEnabledCartridges => false;

  @override
  bool get isAuthenticated => false;
}

class _StubLibraryState extends ChangeNotifier implements LibraryState {
  @override
  List<GenericPlaylist> get playlists => const [];

  @override
  List<GenericAlbum> get albums => const [];

  @override
  List<GenericSimpleArtist> get artists => const [];

  @override
  String get selectedCartridgeId => '';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Provider.debugCheckInvalidValueType = null;
  });

  group('Dropped route parameter wiring', () {
    testWidgets('SearchPageView forwards query and source into SearchState', (
      tester,
    ) async {
      final searchState = SearchState();
      final metadataManager = _StubMetadataManager();
      addTearDown(searchState.dispose);
      addTearDown(metadataManager.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SearchState>.value(value: searchState),
            ChangeNotifierProvider<MetadataManager>.value(value: metadataManager),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Spotify),
            home: const Scaffold(
              body: SearchPageView(query: 'daft punk', source: 'spotify'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(searchState.controller.text, 'daft punk');
      expect(searchState.explicitSelectedSource, 'spotify');
    });

    testWidgets('LibraryPageView applies filter and expands requested folderId', (
      tester,
    ) async {
      final metadataManager = _StubMetadataManager();
      final libraryState = _StubLibraryState();
      final localPlaylistState = LocalPlaylistState();
      final folderState = LibraryFolderState();
      await tester.pump();
      await folderState.setFolderCollapsed('folder_abc', true);
      expect(folderState.isFolderCollapsed('folder_abc'), isTrue);

      addTearDown(metadataManager.dispose);
      addTearDown(libraryState.dispose);
      addTearDown(localPlaylistState.dispose);
      addTearDown(folderState.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<MetadataManager>.value(value: metadataManager),
            ChangeNotifierProvider<LibraryState>.value(value: libraryState),
            ChangeNotifierProvider<LocalPlaylistState>.value(
              value: localPlaylistState,
            ),
            ChangeNotifierProvider<LibraryFolderState>.value(value: folderState),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.Spotify),
            home: const Scaffold(
              body: LibraryPageView(filter: 'albums', folderId: 'folder_abc'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tabState = tester.state<LibraryTabViewState>(
        find.byType(LibraryTabView),
      );
      expect(tabState.selectedTab, LibraryView.albums);
      expect(folderState.isFolderCollapsed('folder_abc'), isFalse);
    });

    testWidgets('UserView forwards source and UserDetailView resolves ambient style', (
      tester,
    ) async {
      final metadataManager = _StubMetadataManager();
      addTearDown(metadataManager.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<MetadataManager>.value(
          value: metadataManager,
          child: MaterialApp(
            theme: AppTheme.dark(appStyle: AppStyle.AppleMusic),
            home: const Scaffold(
              body: UserView(id: 'user_42', source: 'qobuz'),
            ),
          ),
        ),
      );

      final detailWidget = tester.widget<UserDetailView>(
        find.byType(UserDetailView),
      );
      final detailState = tester.state<UserDetailViewState>(
        find.byType(UserDetailView),
      );
      expect(detailWidget.source, 'qobuz');
      expect(detailWidget.style, isNull);
      expect(detailState.effectiveStyle, AppStyle.AppleMusic);
    });

    testWidgets(
      'DesktopSettingsShell selects category for requested initialSection',
      (tester) async {
        final prefs = PreferencesProvider();
        final localPlaylistState = LocalPlaylistState();
        addTearDown(prefs.dispose);
        addTearDown(localPlaylistState.dispose);

        await tester.binding.setSurfaceSize(const Size(1100, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<LocalPlaylistState>.value(
                value: localPlaylistState,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(appStyle: AppStyle.Spotify),
              home: Scaffold(
                body: DesktopSettingsShell(
                  initialSection: 'credits',
                  checkForUpdatesOnInit: false,
                  aboutUpdateCheckOverride: () async => true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Made with <3 by wizeshi'), findsOneWidget);
        expect(find.text('Version & updates'), findsOneWidget);
        expect(find.text('GitHub'), findsOneWidget);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<LocalPlaylistState>.value(
                value: localPlaylistState,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(appStyle: AppStyle.Spotify),
              home: Scaffold(
                body: DesktopSettingsShell(
                  initialSection: 'audio',
                  checkForUpdatesOnInit: false,
                  aboutUpdateCheckOverride: () async => true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Streaming quality'), findsOneWidget);
        expect(find.text('Gapless playback'), findsOneWidget);
      },
    );
  });

  group('Route constants & PausedBackgroundWidget additions', () {
    test('defines settings sub-routes and fromSettings query key', () {
      expect(AppRoutes.settingsDownloads, '/settings/downloads');
      expect(AppRoutes.settingsMarketplace, '/settings/marketplace');
      expect(AppRoutes.paramFromSettings, 'fromSettings');
    });

    test('includes animatedCanvasFullscreen and marqueeText categories', () {
      expect(
        PausedBackgroundWidget.values,
        containsAll([
          PausedBackgroundWidget.animatedCanvasFullscreen,
          PausedBackgroundWidget.marqueeText,
        ]),
      );
      expect(
        PausedBackgroundWidget.animatedCanvasFullscreen.displayName,
        'Animated Canvas - Fullscreen',
      );
      expect(
        PausedBackgroundWidget.marqueeText.displayName,
        'Scrolling Marquee Text',
      );
    });

    test('CanvasVideo defaults to animatedCanvasFullscreen and MarqueeText allows null pref-driven pause', () {
      const canvas = CanvasVideo(url: '', fallbackUrl: '');
      expect(
        canvas.pausedWidgetCategory,
        PausedBackgroundWidget.animatedCanvasFullscreen,
      );

      const marquee = MarqueeText(
        text: 'Sample',
        style: TextStyle(),
      );
      expect(marquee.pauseWhenUnfocused, isNull);
    });
  });
}
