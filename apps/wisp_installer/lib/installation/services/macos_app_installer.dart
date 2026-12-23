import 'dart:io';

import 'package:path/path.dart' as p;

class MacOSAppInstaller {
  static const applicationsDir = '/Applications';
  static const appBundleName = 'wisp.app';
  static const _lsRegisterPath =
      '/System/Library/Frameworks/CoreServices.framework/Frameworks/'
      'LaunchServices.framework/Support/lsregister';

  static String get userApplicationsDir {
    final home = Platform.environment['HOME'] ?? '';
    return home.isEmpty ? applicationsDir : p.join(home, 'Applications');
  }

  static String _shellQuote(String value) {
    return "'${value.replaceAll("'", "'\\''")}'";
  }

  static String _escapeAppleScript(String value) {
    return value.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
  }

  Future<bool> _runElevatedShell(String shellCommand) async {
    final script =
        'do shell script "${_escapeAppleScript(shellCommand)}" with administrator privileges';
    final result = await Process.run('osascript', ['-e', script]);
    return result.exitCode == 0;
  }

  Future<void> _stripQuarantine(String appPath) async {
    try {
      await Process.run('xattr', ['-dr', 'com.apple.quarantine', appPath]);
    } catch (_) {}
  }

  Future<void> _registerWithLaunchServices(String appPath) async {
    try {
      if (await File(_lsRegisterPath).exists()) {
        await Process.run(_lsRegisterPath, ['-f', appPath]);
      }
    } catch (_) {}
  }

  Future<Directory> installToApplications(
    Directory appBundle, {
    String? targetDirectory,
  }) async {
    final baseDir = (targetDirectory != null && targetDirectory.isNotEmpty)
        ? targetDirectory
        : applicationsDir;
    final destination = Directory(p.join(baseDir, appBundleName));

    var installed = false;
    try {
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

      if (result.exitCode == 0) {
        installed = true;
      } else {
        final stderr = result.stderr.toString().trim();
        if (!stderr.toLowerCase().contains('permission denied') &&
            !stderr.toLowerCase().contains('operation not permitted')) {
          throw ProcessException(
            'ditto',
            [appBundle.path, destination.path],
            stderr.isEmpty
                ? 'Failed to copy app bundle to $baseDir.'
                : stderr,
            result.exitCode,
          );
        }
      }
    } on FileSystemException {
      // Fall through to admin elevation prompt below.
    }

    if (!installed) {
      final cmd =
          'mkdir -p ${_shellQuote(baseDir)} && '
          'rm -rf ${_shellQuote(destination.path)} && '
          'ditto ${_shellQuote(appBundle.path)} ${_shellQuote(destination.path)}';
      final ok = await _runElevatedShell(cmd);
      if (!ok) {
        throw ProcessException(
          'ditto',
          [appBundle.path, destination.path],
          'Administrator authorization failed or was cancelled while installing to $baseDir.',
          1,
        );
      }
    }

    await _stripQuarantine(destination.path);
    await _registerWithLaunchServices(destination.path);
    return destination;
  }

  Future<void> uninstall({
    required Directory installedApp,
    Directory? supportDirToRemove,
  }) async {
    if (await installedApp.exists()) {
      try {
        await installedApp.delete(recursive: true);
      } on FileSystemException {
        final ok = await _runElevatedShell(
          'rm -rf ${_shellQuote(installedApp.path)}',
        );
        if (!ok) {
          throw FileSystemException(
            'Administrator authorization failed while removing ${installedApp.path}.',
            installedApp.path,
          );
        }
      }
    }
    if (supportDirToRemove != null && await supportDirToRemove.exists()) {
      await supportDirToRemove.delete(recursive: true);
    }
  }
}
