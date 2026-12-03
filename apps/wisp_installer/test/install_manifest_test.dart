import 'package:flutter_test/flutter_test.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/install_manifest.dart';
import 'package:wisp_installer/installation/models/installer_provider_item.dart';

void main() {
  group('Manifest and Options Serialization Tests', () {
    test('InstallManifest round-trips through JSON', () {
      final original = InstallManifest(
        version: 'pre-26.12.1',
        installedAt: DateTime.utc(2026, 11, 28, 12, 30),
        scope: WindowsInstallScope.allUsers,
        installDirectory: r'C:\Program Files\wisp',
        desktopShortcut: true,
        startMenuShortcut: false,
        installedComponents: const ['wisp', 'Java 21 Runtime (JVM)', 'InnerTubeX'],
        installedProviders: const ['Spotify (metadata)'],
      );

      final decoded = InstallManifest.fromJson(original.toJson());
      expect(decoded.version, original.version);
      expect(decoded.installedAt, original.installedAt);
      expect(decoded.scope, WindowsInstallScope.allUsers);
      expect(decoded.installDirectory, original.installDirectory);
      expect(decoded.desktopShortcut, isTrue);
      expect(decoded.startMenuShortcut, isFalse);
      expect(decoded.installedComponents, original.installedComponents);
      expect(decoded.installedProviders, original.installedProviders);
    });

    test('InstallOptions round-trips through JSON including supportDirOverride', () {
      final provider = InstallerProviderItem(
        id: 'lrclib',
        name: 'LRCLIB',
        type: 'lyrics',
        version: '1.0.0',
        description: 'Lyrics',
        author: 'wizeshi',
        path: 'lyrics/lrclib',
        files: const ['manifest.json', 'index.js', 'icon.png'],
        capabilities: const ['line'],
        iconFile: 'icon.png',
        isSelected: true,
      );

      final original = InstallOptions(
        mode: InstallerMode.custom,
        windowsScope: WindowsInstallScope.allUsers,
        installDirectory: r'C:\Program Files\wisp',
        createDesktopShortcut: false,
        createStartMenuShortcut: true,
        selectedComponents: const {
          InstallationComponent.Core: true,
          InstallationComponent.EdgeWebView2: true,
          InstallationComponent.JavaRuntime: true,
          InstallationComponent.NewPipeExtractor: false,
          InstallationComponent.InnerTubeX: true,
          InstallationComponent.YT_DLP: false,
        },
        selectedProviders: [provider],
        autoInstallAllProviders: false,
        removeUserDataOnUninstall: false,
        supportDirOverride: r'C:\Users\Alice\AppData\Roaming\dev.wizeshi\wisp',
      );

      final decoded = InstallOptions.fromJson(original.toJson());
      expect(decoded.mode, InstallerMode.custom);
      expect(decoded.windowsScope, WindowsInstallScope.allUsers);
      expect(decoded.installDirectory, original.installDirectory);
      expect(decoded.createDesktopShortcut, isFalse);
      expect(decoded.createStartMenuShortcut, isTrue);
      expect(decoded.selectedComponents[InstallationComponent.InnerTubeX], isTrue);
      expect(decoded.selectedComponents[InstallationComponent.YT_DLP], isFalse);
      expect(decoded.selectedProviders.length, 1);
      expect(decoded.selectedProviders.first.uniqueKey, 'lyrics/lrclib');
      expect(decoded.supportDirOverride, original.supportDirOverride);
    });
  });
}
