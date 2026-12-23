import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/install_task.dart';
import 'package:wisp_installer/installation/services/macos_app_installer.dart';
import 'package:wisp_installer/installation/services/preflight_service.dart';

void main() {
  group('macOS Installer & Preflight Tests', () {
    test('MacOSAppInstaller exposes expected bundle name and install dirs', () {
      expect(MacOSAppInstaller.appBundleName, equals('wisp.app'));
      expect(MacOSAppInstaller.applicationsDir, equals('/Applications'));
      expect(
        MacOSAppInstaller.userApplicationsDir,
        contains('Applications'),
      );
    });

    test('defaultInstallDirectory respects scope on macOS', () {
      if (!Platform.isMacOS) return;

      expect(
        PreflightService.defaultInstallDirectory(WindowsInstallScope.allUsers),
        equals('/Applications'),
      );
      expect(
        PreflightService.defaultInstallDirectory(
          WindowsInstallScope.currentUser,
        ),
        endsWith('/Applications'),
      );
    });

    test('buildUninstallTaskPlan omits shortcuts step on macOS', () {
      final macPlan = buildUninstallTaskPlan(
        includeStopRunningApp: false,
        removeUserData: true,
        includeRemoveShortcuts: false,
      );
      expect(
        macPlan,
        equals([
          InstallTaskId.removeAppFiles,
          InstallTaskId.removeUserData,
        ]),
      );
    });

    test('MacOSAppInstaller installs and uninstalls a bundle in a temp target dir', () async {
      if (!Platform.isMacOS) return;

      final temp = Directory.systemTemp.createTempSync('wisp_macos_inst_');
      addTearDown(() => temp.deleteSync(recursive: true));

      final sourceBundle = Directory(p.join(temp.path, 'src', 'wisp.app'))
        ..createSync(recursive: true);
      File(p.join(sourceBundle.path, 'Contents', 'Info.plist'))
        ..createSync(recursive: true)
        ..writeAsStringSync('<plist/>');

      final targetRoot = Directory(p.join(temp.path, 'Applications'));
      final installer = MacOSAppInstaller();

      final installed = await installer.installToApplications(
        sourceBundle,
        targetDirectory: targetRoot.path,
      );
      expect(installed.path, equals(p.join(targetRoot.path, 'wisp.app')));
      expect(installed.existsSync(), isTrue);
      expect(
        File(p.join(installed.path, 'Contents', 'Info.plist')).existsSync(),
        isTrue,
      );

      await installer.uninstall(installedApp: installed);
      expect(installed.existsSync(), isFalse);
    });
  });
}
