import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/preflight_state.dart';
import 'package:wisp_installer/installation/services/cartridge_catalog_service.dart';
import 'package:wisp_installer/main.dart';

void main() {
  PreflightReport buildFreshPreflight() {
    return const PreflightReport(
      existingInstallation: null,
      installedComponents: {
        InstallationComponent.JavaRuntime: true,
      },
      installedCartridgeKeys: {},
      isWispRunning: false,
      isElevated: false,
      defaultUserInstallDir: r'C:\Users\Test\AppData\Local\Programs\wisp',
      defaultSystemInstallDir: r'C:\Program Files\wisp',
    );
  }

  CartridgeCatalogResult buildSampleCatalog() {
    return CartridgeCatalogResult(
      cartridges: [
        InstallerCartridgeItem(
          id: 'spotify',
          name: 'Spotify Auth',
          type: 'auth',
          version: '1.0.0',
          description: 'Spotify authentication cartridge',
          author: 'wizeshi',
          path: 'auth/spotify',
          files: const ['manifest.json', 'index.js'],
          capabilities: const [],
        ),
        InstallerCartridgeItem(
          id: 'spotify',
          name: 'Spotify',
          type: 'metadata',
          version: '1.3.2',
          description: 'Spotify metadata cartridge',
          author: 'wizeshi',
          path: 'metadata/spotify',
          files: const ['manifest.json', 'index.js'],
          capabilities: const ['search'],
          dependencies: const ['auth/spotify'],
        ),
      ],
    );
  }

  Future<void> pumpInstaller(
    WidgetTester tester, {
    ThemeMode themeMode = ThemeMode.dark,
    PreflightReport? preflight,
  }) async {
    tester.view.physicalSize = const Size(880, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      WispInstallerApp(
        themeMode: themeMode,
        initialPreflight: preflight ?? buildFreshPreflight(),
        catalogLoader: () async => buildSampleCatalog(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders Welcome screen in Dark and Light modes without overflow', (
    tester,
  ) async {
    await pumpInstaller(tester, themeMode: ThemeMode.dark);
    expect(find.text('Welcome to wisp Setup'), findsOneWidget);
    expect(find.text('Express Install'), findsOneWidget);
    expect(find.text('Custom Setup'), findsOneWidget);

    await pumpInstaller(tester, themeMode: ThemeMode.light);
    expect(find.text('Welcome to wisp Setup'), findsOneWidget);
  });

  testWidgets('opens and closes GPLv3 License dialog', (tester) async {
    await pumpInstaller(tester);
    await tester.tap(find.text('View License'));
    await tester.pumpAndSettle();

    expect(find.text('GNU General Public License v3'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('GNU General Public License v3'), findsNothing);
  });

  testWidgets('navigates Custom Setup -> Components -> Cartridges', (
    tester,
  ) async {
    await pumpInstaller(tester);

    await tester.tap(find.text('Custom Setup'));
    await tester.pumpAndSettle();
    expect(find.text('Components & Install Options'), findsOneWidget);
    expect(find.text('InnerTubeX'), findsOneWidget);

    await tester.tap(find.text('Next: Cartridges'));
    await tester.pumpAndSettle();
    expect(find.text('Modular Cartridges'), findsOneWidget);
    expect(
      find.textContaining('Cartridges execute JavaScript code inside wisp'),
      findsOneWidget,
    );
    expect(find.text('Spotify Auth'), findsOneWidget);
    expect(find.text('Spotify'), findsOneWidget);
  });

  testWidgets('shows Update, Modify, and Uninstall when existing install detected', (
    tester,
  ) async {
    const existingReport = PreflightReport(
      existingInstallation: ExistingInstallation(
        installDirectory: r'C:\Users\Test\AppData\Local\Programs\wisp',
        executablePath: r'C:\Users\Test\AppData\Local\Programs\wisp\wisp.exe',
        version: 'pre-26.12.0',
      ),
      isWispRunning: true,
      defaultUserInstallDir: r'C:\Users\Test\AppData\Local\Programs\wisp',
      defaultSystemInstallDir: r'C:\Program Files\wisp',
    );

    await pumpInstaller(tester, preflight: existingReport);
    expect(find.text('Manage your wisp installation'), findsOneWidget);
    expect(find.text('Update / Reinstall wisp'), findsOneWidget);
    expect(find.text('Modify or Repair Components'), findsOneWidget);
    expect(find.text('Uninstall wisp'), findsOneWidget);
  });
}
