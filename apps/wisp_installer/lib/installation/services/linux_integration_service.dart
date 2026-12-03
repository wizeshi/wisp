import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:wisp_assets/wisp_assets.dart';

class LinuxIntegrationService {
  static Future<void> installDesktopEntryAndIcon({
    required File executable,
    required bool createDesktopShortcut,
  }) async {
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) {
      throw StateError('Could not determine HOME directory.');
    }

    // 1. Install hicolor icon so `Icon=wisp` resolves in desktop launchers
    final iconDir = Directory(
      p.join(home, '.local', 'share', 'icons', 'hicolor', '256x256', 'apps'),
    );
    await iconDir.create(recursive: true);
    final iconFile = File(p.join(iconDir.path, 'wisp.png'));

    try {
      final iconData = await rootBundle.load(WispIcons.logo);
      await iconFile.writeAsBytes(
        iconData.buffer.asUint8List(),
        flush: true,
      );
    } catch (_) {
      // Best-effort: continue even if bundle asset fails in non-asset context
    }

    // 2. Write .desktop entry under ~/.local/share/applications
    final applicationsDir = Directory(
      p.join(home, '.local', 'share', 'applications'),
    );
    await applicationsDir.create(recursive: true);

    final desktopContent = '''
[Desktop Entry]
Type=Application
Name=wisp
Comment=The open, fast & unified music player
Exec="${executable.path}"
Icon=wisp
Terminal=false
Categories=AudioVideo;Audio;Player;
StartupWMClass=wisp
''';

    final desktopFile = File(p.join(applicationsDir.path, 'wisp.desktop'));
    await desktopFile.writeAsString(desktopContent);
    await Process.run('chmod', ['+x', desktopFile.path]);

    // 3. Optional Desktop shortcut
    if (createDesktopShortcut) {
      final userDesktopDir = Directory(p.join(home, 'Desktop'));
      if (await userDesktopDir.exists()) {
        final shortcutFile = File(p.join(userDesktopDir.path, 'wisp.desktop'));
        await shortcutFile.writeAsString(desktopContent);
        await Process.run('chmod', ['+x', shortcutFile.path]);
      }
    }

    // 4. Refresh desktop/icon caches on best-effort basis
    try {
      await Process.run('update-desktop-database', [applicationsDir.path]);
    } catch (_) {}
    try {
      await Process.run('gtk-update-icon-cache', [
        '-f',
        '-t',
        p.join(home, '.local', 'share', 'icons', 'hicolor'),
      ]);
    } catch (_) {}
  }

  static Future<void> uninstall({
    required Directory installDir,
    Directory? supportDirToRemove,
  }) async {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      final filesToDelete = [
        File(p.join(home, '.local', 'share', 'applications', 'wisp.desktop')),
        File(p.join(home, 'Desktop', 'wisp.desktop')),
        File(
          p.join(
            home,
            '.local',
            'share',
            'icons',
            'hicolor',
            '256x256',
            'apps',
            'wisp.png',
          ),
        ),
      ];
      for (final file in filesToDelete) {
        if (await file.exists()) {
          await file.delete();
        }
      }
    }

    if (await installDir.exists()) {
      await installDir.delete(recursive: true);
    }
    if (supportDirToRemove != null && await supportDirToRemove.exists()) {
      await supportDirToRemove.delete(recursive: true);
    }
  }
}
