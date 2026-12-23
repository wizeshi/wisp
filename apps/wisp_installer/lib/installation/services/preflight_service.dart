import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/install_manifest.dart';
import 'package:wisp_installer/installation/models/preflight_state.dart';
import 'package:wisp_jvm/wisp_jvm.dart';

class PreflightService {
  static Future<Directory> resolveSupportDirectory({
    String? overridePath,
  }) async {
    if (overridePath != null && overridePath.trim().isNotEmpty) {
      return Directory(overridePath);
    }
    final supportDirectory = await getApplicationSupportDirectory();
    return resolveWispSupportDirectory(supportDirectory);
  }

  static String defaultInstallDirectory(WindowsInstallScope scope) {
    if (Platform.isWindows) {
      if (scope == WindowsInstallScope.allUsers) {
        final programFiles =
            Platform.environment['ProgramW6432'] ??
            Platform.environment['ProgramFiles'] ??
            r'C:\Program Files';
        return p.join(programFiles, 'wisp');
      }

      final localAppData =
          Platform.environment['LOCALAPPDATA'] ??
          p.join(
            Platform.environment['USERPROFILE'] ?? r'C:\Users\Default',
            'AppData',
            'Local',
          );
      return p.join(localAppData, 'Programs', 'wisp');
    }

    if (Platform.isMacOS) {
      if (scope == WindowsInstallScope.allUsers) {
        return '/Applications';
      }
      final home = Platform.environment['HOME'] ?? '';
      return home.isEmpty ? '/Applications' : p.join(home, 'Applications');
    }

    final home = Platform.environment['HOME'] ?? '';
    return p.join(home, '.local', 'share', 'wisp');
  }

  Future<PreflightReport> runPreflight({String? supportDirOverride}) async {
    final defaultUserDir = defaultInstallDirectory(
      WindowsInstallScope.currentUser,
    );
    final defaultSystemDir = defaultInstallDirectory(
      WindowsInstallScope.allUsers,
    );

    final supportDir = await resolveSupportDirectory(
      overridePath: supportDirOverride,
    );

    final isElevated = await isCurrentProcessElevated();
    final isRunning = await isWispRunning();
    final existing = await detectExistingInstallation(supportDir: supportDir);
    final installedComponents = await detectInstalledComponents(
      supportDir: supportDir,
    );
    final installedCartridges = await detectInstalledCartridgeKeys(
      supportDir: supportDir,
    );

    return PreflightReport(
      existingInstallation: existing,
      installedComponents: installedComponents,
      installedCartridgeKeys: installedCartridges,
      isWispRunning: isRunning,
      isElevated: isElevated,
      defaultUserInstallDir: defaultUserDir,
      defaultSystemInstallDir: defaultSystemDir,
    );
  }

  static Future<bool> isCurrentProcessElevated() async {
    if (!Platform.isWindows) return false;
    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'''
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  exit 0
}
exit 1
''',
      ]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isWispRunning() async {
    try {
      if (Platform.isWindows) {
        final result = await Process.run('tasklist', [
          '/FI',
          'IMAGENAME eq wisp.exe',
          '/NH',
        ]);
        return result.stdout.toString().toLowerCase().contains('wisp.exe');
      }
      if (Platform.isMacOS) {
        final user = Platform.environment['USER'];
        final args = user != null && user.isNotEmpty
            ? ['-u', user, '-f', '/wisp.app/Contents/MacOS/wisp']
            : ['-f', '/wisp.app/Contents/MacOS/wisp'];
        final result = await Process.run('pgrep', args);
        return result.exitCode == 0;
      }
      final result = await Process.run('pgrep', ['-x', 'wisp']);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<void> terminateRunningWisp() async {
    if (!await isWispRunning()) return;

    if (Platform.isWindows) {
      await Process.run('taskkill', ['/IM', 'wisp.exe']);
      await Future.delayed(const Duration(milliseconds: 1500));
      if (await isWispRunning()) {
        await Process.run('taskkill', ['/F', '/IM', 'wisp.exe']);
        await Future.delayed(const Duration(milliseconds: 500));
      }
      return;
    }

    if (Platform.isMacOS) {
      try {
        await Process.run('osascript', [
          '-e',
          'tell application id "dev.wizeshi.wisp" to quit',
        ]);
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 1500));
      if (!await isWispRunning()) return;
      final user = Platform.environment['USER'];
      final args = user != null && user.isNotEmpty
          ? ['-u', user, '-f', '/wisp.app/Contents/MacOS/wisp']
          : ['-f', '/wisp.app/Contents/MacOS/wisp'];
      await Process.run('pkill', args);
      await Future.delayed(const Duration(milliseconds: 1500));
      if (await isWispRunning()) {
        await Process.run('pkill', ['-9', ...args]);
        await Future.delayed(const Duration(milliseconds: 500));
      }
      return;
    }

    await Process.run('pkill', ['-x', 'wisp']);
    await Future.delayed(const Duration(milliseconds: 1500));
    if (await isWispRunning()) {
      await Process.run('pkill', ['-9', '-x', 'wisp']);
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }

  static Future<bool> isEdgeWebView2Installed() async {
    if (!Platform.isWindows) return false;
    const clientId = '{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}';
    final paths = [
      r'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\' +
          clientId,
      r'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\EdgeUpdate\Clients\' + clientId,
      r'HKEY_CURRENT_USER\Software\Microsoft\EdgeUpdate\Clients\' + clientId,
    ];

    for (final regPath in paths) {
      try {
        final result = await Process.run('reg', ['query', regPath, '/v', 'pv']);
        if (result.exitCode != 0) continue;
        final output = result.stdout.toString();
        final match = RegExp(r'pv\s+REG_SZ\s+(\S+)').firstMatch(output);
        if (match != null) {
          final version = match.group(1)?.trim() ?? '';
          if (version.isNotEmpty && version != '0.0.0.0') {
            return true;
          }
        }
      } catch (_) {}
    }
    return false;
  }

  Future<Map<InstallationComponent, bool>> detectInstalledComponents({
    required Directory supportDir,
  }) async {
    final result = <InstallationComponent, bool>{};

    if (Platform.isWindows) {
      result[InstallationComponent.EdgeWebView2] =
          await isEdgeWebView2Installed();
    }

    result[InstallationComponent.JavaRuntime] = await _isJavaInstalled(
      supportDir,
    );
    result[InstallationComponent.NewPipeExtractor] = await File(
      p.join(supportDir.path, 'newpipe', 'newpipestreamextractor.jar'),
    ).exists();
    result[InstallationComponent.InnerTubeX] = await File(
      p.join(supportDir.path, 'innertubex', 'innertubex.jar'),
    ).exists();

    final ytDlpName = Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp';
    final hasYtDlp = await File(
      p.join(supportDir.path, 'yt-dlp', ytDlpName),
    ).exists();
    final hasNode = await Directory(p.join(supportDir.path, 'node')).exists();
    result[InstallationComponent.YT_DLP] = hasYtDlp && hasNode;

    return result;
  }

  Future<bool> _isJavaInstalled(Directory supportDir) async {
    try {
      final javaDir = Directory(p.join(supportDir.path, 'java'));
      if (!await javaDir.exists()) return false;
      final binName = Platform.isWindows ? 'java.exe' : 'java';
      await for (final entity in javaDir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File && p.basename(entity.path).toLowerCase() == binName) {
          return true;
        }
      }
      return await JvmRuntimeManager.instance.isInstalled();
    } catch (_) {
      return false;
    }
  }

  Future<Set<String>> detectInstalledCartridgeKeys({
    required Directory supportDir,
  }) async {
    final keys = <String>{};
    final dir = Directory(p.join(supportDir.path, 'cartridges'));
    if (!await dir.exists()) return keys;

    try {
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File &&
            p.basename(entity.path).toLowerCase() == 'manifest.json') {
          try {
            final raw = await entity.readAsString();
            final json = jsonDecode(raw);
            if (json is Map<String, dynamic>) {
              final id = (json['id'] as String? ?? '').trim().toLowerCase();
              final type = (json['type'] as String? ?? 'lyrics')
                  .trim()
                  .toLowerCase();
              if (id.isNotEmpty) {
                keys.add('$type/$id');
              }
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
    return keys;
  }

  Future<ExistingInstallation?> detectExistingInstallation({
    required Directory supportDir,
  }) async {
    final supportManifest = await InstallManifest.tryReadFromFile(
      File(p.join(supportDir.path, InstallManifest.fileName)),
    );

    if (Platform.isWindows) {
      // Check registry first (HKCU then HKLM)
      final regCandidates = [
        (
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\wisp',
          WindowsInstallScope.currentUser,
        ),
        (
          r'HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\wisp',
          WindowsInstallScope.allUsers,
        ),
      ];

      for (final (regKey, scope) in regCandidates) {
        final installLoc = await _readRegistryValue(regKey, 'InstallLocation');
        if (installLoc != null && installLoc.isNotEmpty) {
          final exe = File(p.join(installLoc, 'wisp.exe'));
          if (await exe.exists()) {
            final manifest =
                await InstallManifest.tryReadFromFile(
                  File(p.join(installLoc, InstallManifest.fileName)),
                ) ??
                supportManifest;
            final version =
                manifest?.version ??
                await _readRegistryValue(regKey, 'DisplayVersion');
            return ExistingInstallation(
              installDirectory: installLoc,
              executablePath: exe.path,
              version: version,
              scope: manifest?.scope ?? scope,
              manifest: manifest,
            );
          }
        }
      }

      // Fallback: check manifest path or default install directories
      final fallbackCandidates = <(String, WindowsInstallScope)>[
        if (supportManifest != null &&
            supportManifest.installDirectory.isNotEmpty)
          (supportManifest.installDirectory, supportManifest.scope),
        (
          defaultInstallDirectory(WindowsInstallScope.currentUser),
          WindowsInstallScope.currentUser,
        ),
        (
          defaultInstallDirectory(WindowsInstallScope.allUsers),
          WindowsInstallScope.allUsers,
        ),
      ];

      for (final (dirPath, scope) in fallbackCandidates) {
        final exe = File(p.join(dirPath, 'wisp.exe'));
        if (await exe.exists()) {
          final manifest =
              await InstallManifest.tryReadFromFile(
                File(p.join(dirPath, InstallManifest.fileName)),
              ) ??
              supportManifest;
          return ExistingInstallation(
            installDirectory: dirPath,
            executablePath: exe.path,
            version: manifest?.version,
            scope: manifest?.scope ?? scope,
            manifest: manifest,
          );
        }
      }
      return null;
    }

    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? '';
      final candidates = <String>[
        if (supportManifest?.installDirectory.isNotEmpty == true)
          supportManifest!.installDirectory,
        '/Applications/wisp.app',
        if (home.isNotEmpty) p.join(home, 'Applications', 'wisp.app'),
        '/Applications/wisp_app.app',
      ];
      for (final appPath in candidates) {
        if (appPath.endsWith('.app') && await Directory(appPath).exists()) {
          final isSystem = appPath.startsWith('/Applications/');
          return ExistingInstallation(
            installDirectory: appPath,
            executablePath: appPath,
            version: supportManifest?.version,
            scope: isSystem
                ? WindowsInstallScope.allUsers
                : WindowsInstallScope.currentUser,
            manifest: supportManifest,
          );
        }
      }
      return null;
    }

    if (Platform.isLinux) {
      final installDir =
          supportManifest?.installDirectory.isNotEmpty == true
          ? supportManifest!.installDirectory
          : defaultInstallDirectory(WindowsInstallScope.currentUser);
      final exe = File(p.join(installDir, 'wisp'));
      if (await exe.exists()) {
        final manifest =
            await InstallManifest.tryReadFromFile(
              File(p.join(installDir, InstallManifest.fileName)),
            ) ??
            supportManifest;
        return ExistingInstallation(
          installDirectory: installDir,
          executablePath: exe.path,
          version: manifest?.version,
          scope: WindowsInstallScope.currentUser,
          manifest: manifest,
        );
      }
    }

    return null;
  }

  Future<String?> _readRegistryValue(String key, String valueName) async {
    try {
      final result = await Process.run('reg', ['query', key, '/v', valueName]);
      if (result.exitCode != 0) return null;
      final output = result.stdout.toString();
      final match = RegExp(
        '${RegExp.escape(valueName)}\\s+REG_\\w+\\s+(.+)',
        caseSensitive: false,
      ).firstMatch(output);
      return match?.group(1)?.trim();
    } catch (_) {
      return null;
    }
  }
}
