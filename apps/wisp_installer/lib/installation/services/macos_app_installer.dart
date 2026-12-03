import 'dart:io';

import 'package:path/path.dart' as p;

class MacOSAppInstaller {
  static const applicationsDir = '/Applications';

  Future<Directory> installToApplications(
    Directory appBundle, {
    String? targetDirectory,
  }) async {
    final appName = p.basename(appBundle.path);
    final baseDir = (targetDirectory != null && targetDirectory.isNotEmpty)
        ? targetDirectory
        : applicationsDir;
    final destination = Directory(p.join(baseDir, appName));

    if (!await destination.parent.exists()) {
      await destination.parent.create(recursive: true);
    }

    if (await destination.exists()) {
      await destination.delete(recursive: true);
    }

    final result = await Process.run('ditto', [
      appBundle.path,
      destination.path,
    ]);

    if (result.exitCode != 0) {
      final stderr = result.stderr.toString().trim();
      throw ProcessException(
        'ditto',
        [appBundle.path, destination.path],
        stderr.isEmpty ? 'Failed to copy app bundle to Applications.' : stderr,
        result.exitCode,
      );
    }

    return destination;
  }

  Future<void> uninstall({
    required Directory installedApp,
    Directory? supportDirToRemove,
  }) async {
    if (await installedApp.exists()) {
      await installedApp.delete(recursive: true);
    }
    if (supportDirToRemove != null && await supportDirToRemove.exists()) {
      await supportDirToRemove.delete(recursive: true);
    }
  }
}
