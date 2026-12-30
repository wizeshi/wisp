// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/sources/cartridges/cartridge_package_model.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/settings/views/marketplace_view.dart';

class _FakeMetadataManager extends ChangeNotifier implements MetadataManager {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  List<MetadataCartridge> get availableCartridges => const [];

  @override
  List<MetadataCartridge> get allCartridges => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('MarketplaceView Tests', () {
    testWidgets(
      'displays Marketplace title, trust disclaimer, and provenance badges',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prefs = PreferencesProvider();
        final packages = [
          const CartridgePackage(
            id: 'spotify',
            name: 'Spotify Metadata',
            version: '1.3.2',
            type: 'metadata',
            author: 'wizeshi',
            description: 'Official Spotify metadata cartridge',
            path: 'metadata/spotify',
            repoId: 'official',
            repoName: 'Official',
            isOfficial: true,
            isInstalled: true,
            installedVersion: '1.3.2',
            installedRepoId: 'official',
          ),
          const CartridgePackage(
            id: 'apple-music',
            name: 'Apple Music Community',
            version: '1.0.0',
            type: 'metadata',
            author: 'alice',
            description: 'Community metadata cartridge',
            path: 'metadata/apple-music',
            repoId: 'github:alice/cartridges@main',
            repoName: 'alice/cartridges',
            isOfficial: false,
            isInstalled: false,
          ),
        ];

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<MetadataManager>(
                create: (_) => _FakeMetadataManager(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: MarketplaceView(initialPackages: packages),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Marketplace'), findsOneWidget);
        expect(
          find.textContaining('Cartridges run JavaScript code inside wisp.'),
          findsOneWidget,
        );
        expect(find.text('Official'), findsWidgets);
        expect(find.text('alice/cartridges'), findsOneWidget);
        expect(find.text('Spotify Metadata'), findsOneWidget);
        expect(find.text('Apple Music Community'), findsOneWidget);
      },
    );

    testWidgets(
      'shows third-party repository trust warning dialog when adding a remote repo',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prefs = PreferencesProvider();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<PreferencesProvider>.value(value: prefs),
              ChangeNotifierProvider<MetadataManager>(
                create: (_) => _FakeMetadataManager(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: const MarketplaceView(initialPackages: []),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is Tooltip && w.message == 'Manage Repositories',
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Cartridge Repositories'), findsOneWidget);

        await tester.enterText(find.byType(TextField).last, 'alice/cartridges');
        await tester.tap(find.text('Add'));
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('Add Third-Party Repository?'), findsOneWidget);
        expect(
          find.textContaining('Only add repositories maintained by authors you trust'),
          findsOneWidget,
        );

        await tester.tap(find.text('Add Repository'));
        await tester.pump(const Duration(milliseconds: 250));

        expect(prefs.cartridgeRepositories.length, 2);
      },
    );
  });
}
