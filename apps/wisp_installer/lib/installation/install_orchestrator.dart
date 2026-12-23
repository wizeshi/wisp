import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp_innertubex_manager/installer/innertubex_installer.dart';
import 'package:wisp_installer/installation/install_controller.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/install_manifest.dart';
import 'package:wisp_installer/installation/models/install_session.dart';
import 'package:wisp_installer/installation/models/install_task.dart';
import 'package:wisp_installer/installation/models/preflight_state.dart';
import 'package:wisp_installer/installation/services/linux_integration_service.dart';
import 'package:wisp_installer/installation/services/macos_app_installer.dart';
import 'package:wisp_installer/installation/services/preflight_service.dart';
import 'package:wisp_installer/installation/services/cartridge_catalog_service.dart';
import 'package:wisp_installer/installation/services/windows_integration_service.dart';
import 'package:wisp_jvm/wisp_jvm.dart';
import 'package:wisp_newpipe_manager/installer/newpipe_installer.dart';
import 'package:wisp_ytdlp_manager/installer/ytdlp_installer.dart';

class InstallOrchestrator {
  InstallOrchestrator(this._controller, this._options);

  final InstallController _controller;
  final InstallOptions _options;
  final InstallSession _session = InstallSession();
  final MacOSAppInstaller _macOSAppInstaller = MacOSAppInstaller();
  final CartridgeCatalogService _cartridgeCatalog = CartridgeCatalogService();

  Future<void> run({int startIndex = 0}) async {
    try {
      for (var i = startIndex; i < _controller.tasks.length; i++) {
        final task = _controller.tasks[i];
        if (task.state == TaskExecutionState.completed ||
            task.state == TaskExecutionState.skipped) {
          continue;
        }

        _controller.advanceToTask(i);

        switch (task.id) {
          case InstallTaskId.stopRunningApp:
            await _stopRunningApp();
          case InstallTaskId.installCore:
            await _installCore();
          case InstallTaskId.installEdgeWebView2:
            await _installEdgeWebView2();
          case InstallTaskId.integrateOs:
            await _integrateOs();
          case InstallTaskId.downloadJavaRuntime:
            await _installJavaRuntime();
          case InstallTaskId.downloadNewPipe:
            await _installNewPipeExtractor();
          case InstallTaskId.downloadInnerTubeX:
            await _installInnerTubeX();
          case InstallTaskId.downloadYtDlp:
            await _installYtDlpAndNode();
          case InstallTaskId.installCartridges:
            await _installCartridges();
          case InstallTaskId.writeManifestAndUninstaller:
            await _writeManifestAndUninstaller();
          case InstallTaskId.removeShortcutsAndRegistry:
          case InstallTaskId.removeAppFiles:
          case InstallTaskId.removeUserData:
            break;
        }

        _controller.markCurrentTaskCompleted();
      }
    } finally {
      await _session.cleanup();
    }
  }

  Future<void> runUninstall(
    ExistingInstallation existing, {
    int startIndex = 0,
  }) async {
    for (var i = startIndex; i < _controller.tasks.length; i++) {
      final task = _controller.tasks[i];
      if (task.state == TaskExecutionState.completed ||
          task.state == TaskExecutionState.skipped) {
        continue;
      }

      _controller.advanceToTask(i);

      switch (task.id) {
        case InstallTaskId.stopRunningApp:
          await _stopRunningApp();
        case InstallTaskId.removeShortcutsAndRegistry:
          await _removeShortcutsAndRegistry(existing);
        case InstallTaskId.removeAppFiles:
          await _removeAppFiles(existing);
        case InstallTaskId.removeUserData:
          await _removeUserData();
        default:
          break;
      }

      _controller.markCurrentTaskCompleted();
    }
  }

  Future<void> _stopRunningApp() async {
    const category = 'Install/Process';
    _controller.log(category, 'Closing running wisp process...');
    _controller.setTaskProgress(0.3, detail: 'Stopping wisp...');
    await PreflightService.terminateRunningWisp();
    _controller.setTaskProgress(1.0, detail: 'Closed');
    _controller.log(category, 'Running wisp process closed.');
  }

  // ---------------------------------------------------------------------
  // App core: installed from the embedded payload in this installer binary.
  // ---------------------------------------------------------------------

  Future<void> _installCore() async {
    if (Platform.isMacOS) {
      await _installCoreMacOS();
      return;
    }

    if (Platform.isWindows) {
      await _installCoreWindows();
      return;
    }

    if (Platform.isLinux) {
      await _installCoreLinux();
      return;
    }

    throw UnsupportedError(
      'No embedded-payload install path defined for this platform.',
    );
  }

  Future<void> _installCoreMacOS() async {
    const category = 'Install/Core';

    final appBundle = resolveMacOSAppBundle();
    if (!await appBundle.exists()) {
      throw StateError(
        'Embedded app bundle not found at ${appBundle.path}. '
        'This installer build is missing its payload.',
      );
    }

    _session.appBundle = appBundle;
    _controller.setTaskProgress(1.0, detail: 'Payload ready');
    _controller.log(category, 'Located embedded ${MacOSAppInstaller.appBundleName}.');
  }

  Future<void> _installCoreWindows() async {
    const category = 'Install/Core';

    final payloadDir = resolveWindowsPayloadDir();
    if (!await payloadDir.exists()) {
      throw StateError(
        'Embedded app payload not found at ${payloadDir.path}. '
        'This installer build is missing its payload.',
      );
    }

    final targetDirPath = _options.installDirectory.isNotEmpty
        ? _options.installDirectory
        : PreflightService.defaultInstallDirectory(_options.windowsScope);

    final installationDirectory = Directory(targetDirPath);
    _controller.log(
      category,
      'Installing wisp to ${installationDirectory.path}...',
    );

    if (await installationDirectory.exists()) {
      await installationDirectory.delete(recursive: true);
    }

    await _copyDirectoryRecursive(
      payloadDir,
      installationDirectory,
      onProgress: (copied, total) {
        _controller.logTaskProgress(
          category,
          copied,
          total,
          bytesAreFileCounts: true,
        );
      },
    );

    final executable = await _findFileNamed(installationDirectory, 'wisp.exe');
    _session.installedApp = installationDirectory;
    _session.installedExecutable = executable;
    _controller.setTaskProgress(1.0, detail: installationDirectory.path);
    _controller.log(
      category,
      'Installed wisp to ${installationDirectory.path}.',
    );
  }

  Future<void> _installCoreLinux() async {
    const category = 'Install/Core';

    final payloadDir = resolveLinuxPayloadDir();
    if (!await payloadDir.exists()) {
      throw StateError(
        'Embedded app payload not found at ${payloadDir.path}. '
        'Make sure this installer is being run from within its AppImage.',
      );
    }

    final targetDirPath = _options.installDirectory.isNotEmpty
        ? _options.installDirectory
        : PreflightService.defaultInstallDirectory(
            WindowsInstallScope.currentUser,
          );
    final installationDirectory = Directory(targetDirPath);
    _controller.log(
      category,
      'Installing wisp to ${installationDirectory.path}...',
    );

    if (await installationDirectory.exists()) {
      await installationDirectory.delete(recursive: true);
    }

    await _copyDirectoryRecursive(
      payloadDir,
      installationDirectory,
      onProgress: (copied, total) {
        _controller.logTaskProgress(
          category,
          copied,
          total,
          bytesAreFileCounts: true,
        );
      },
    );

    final executable = await _findFileNamed(installationDirectory, 'wisp');
    await Process.run('chmod', ['+x', executable.path]);

    _session.installedApp = installationDirectory;
    _session.installedExecutable = executable;
    _controller.setTaskProgress(1.0, detail: installationDirectory.path);
    _controller.log(
      category,
      'Installed wisp to ${installationDirectory.path}.',
    );
  }

  Future<void> _installEdgeWebView2() async {
    const category = 'Install/WebView2';
    if (!Platform.isWindows) {
      throw UnsupportedError('Edge WebView2 can only be installed on Windows.');
    }

    if (await PreflightService.isEdgeWebView2Installed()) {
      _controller.setTaskProgress(1.0, detail: 'Already installed');
      _controller.log(
        category,
        'Microsoft Edge WebView2 Runtime is already installed.',
      );
      return;
    }

    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'wisp_webview2_',
    );
    final installer = File(
      p.join(temporaryDirectory.path, 'MicrosoftEdgeWebview2Setup.exe'),
    );
    final client = http.Client();
    try {
      _controller.log(category, 'Downloading Microsoft Edge WebView2 Runtime...');
      final response = await client.send(
        http.Request(
          'GET',
          Uri.parse('https://go.microsoft.com/fwlink/p/?LinkId=2124703'),
        ),
      );
      if (response.statusCode != 200) {
        throw HttpException(
          'WebView2 download failed with HTTP ${response.statusCode}.',
          uri: response.request?.url,
        );
      }

      final contentLength = response.contentLength;
      var received = 0;
      final sink = installer.openWrite();
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        _controller.logTaskProgress(
          category,
          received,
          contentLength,
          taskProgressStart: 0.0,
          taskProgressEnd: 0.8,
        );
      }
      await sink.close();

      _controller.setTaskProgress(0.8, detail: 'Running WebView2 setup...');
      _controller.log(
        category,
        'Installing Microsoft Edge WebView2 Runtime...',
      );
      final result = await Process.run(
        installer.path,
        const ['/silent', '/install'],
      );
      if (result.exitCode != 0) {
        throw ProcessException(
          installer.path,
          const ['/silent', '/install'],
          'WebView2 installer failed: ${result.stderr}',
          result.exitCode,
        );
      }
      _controller.setTaskProgress(1.0, detail: 'Installed');
      _controller.log(
        category,
        'Microsoft Edge WebView2 Runtime installed successfully.',
      );
    } finally {
      client.close();
      if (await temporaryDirectory.exists()) {
        await temporaryDirectory.delete(recursive: true);
      }
    }
  }

  Future<void> _integrateOs() async {
    if (Platform.isMacOS) {
      await _integrateOsMacOS();
      return;
    }

    if (Platform.isWindows) {
      await _integrateOsWindows();
      return;
    }

    if (Platform.isLinux) {
      await _integrateOsLinux();
      return;
    }

    throw UnsupportedError(
      'No OS integration path defined for this platform.',
    );
  }

  Future<void> _integrateOsMacOS() async {
    const category = 'Install/OS';
    final appBundle = _session.appBundle;

    if (appBundle == null) {
      throw StateError(
        'Cannot integrate with OS before App Core has been installed.',
      );
    }

    _controller.log(category, 'Copying wisp to Applications folder...');
    _controller.setTaskProgress(0.4, detail: 'Copying bundle...');

    final targetDir = _options.installDirectory.isNotEmpty
        ? _options.installDirectory
        : MacOSAppInstaller.applicationsDir;
    final installedApp = await _macOSAppInstaller.installToApplications(
      appBundle,
      targetDirectory: targetDir,
    );
    _session.installedApp = installedApp;
    _controller.setInstalledAppPath(installedApp.path);

    _controller.setTaskProgress(1.0, detail: installedApp.path);
    _controller.log(category, 'Installed to ${installedApp.path}.');
    _controller.log(category, 'OS integration complete.');
  }

  Future<void> _integrateOsWindows() async {
    const category = 'Install/OS';
    final installedApp = _session.installedApp;
    final executable = _session.installedExecutable;

    if (installedApp == null || executable == null) {
      throw StateError(
        'Cannot integrate with OS before App Core has been installed.',
      );
    }

    _controller.log(category, 'Creating requested Windows shortcuts...');
    _controller.setTaskProgress(0.4, detail: 'Creating shortcuts...');
    await WindowsIntegrationService.createShortcuts(
      executable: executable,
      workingDirectory: installedApp,
      scope: _options.windowsScope,
      desktop: _options.createDesktopShortcut,
      startMenu: _options.createStartMenuShortcut,
    );

    _controller.setInstalledAppPath(executable.path);
    _controller.setTaskProgress(1.0, detail: 'Shortcuts configured');
    _controller.log(category, 'OS integration complete.');
  }

  Future<void> _integrateOsLinux() async {
    const category = 'Install/OS';
    final executable = _session.installedExecutable;

    if (executable == null) {
      throw StateError(
        'Cannot integrate with OS before App Core has been installed.',
      );
    }

    _controller.log(category, 'Installing desktop entry and application icon...');
    _controller.setTaskProgress(0.4, detail: 'Creating .desktop & icon...');
    await LinuxIntegrationService.installDesktopEntryAndIcon(
      executable: executable,
      createDesktopShortcut: _options.createDesktopShortcut,
    );

    _controller.setInstalledAppPath(executable.path);
    _controller.setTaskProgress(1.0, detail: 'Desktop entry installed');
    _controller.log(category, 'OS integration complete.');
  }

  Future<void> _installJavaRuntime() async {
    const category = 'Install/Java';

    try {
      await for (final progress in JvmRuntimeManager.instance.installJre()) {
        _controller.log(category, progress.stage);

        if (progress.totalBytes != null && progress.totalBytes! > 0) {
          _controller.logTaskProgress(
            category,
            progress.bytesReceived ?? 0,
            progress.totalBytes,
          );
        } else {
          _controller.setTaskDetail(progress.stage);
        }
      }
      _controller.setTaskProgress(1.0, detail: 'Java 21 ready');
      _controller.log(
        category,
        'Java 21 runtime installed successfully.',
      );
    } catch (e) {
      _controller.logError(category, 'Failed to install Java 21 runtime: $e');
      rethrow;
    }
  }

  Future<void> _installNewPipeExtractor() async {
    const category = 'Install/NewPipe';

    final installer = NewPipeInstaller();
    try {
      await for (final progress in installer.installJarOnly()) {
        _controller.log(category, progress.stage);

        if (progress.totalBytes != null && progress.totalBytes! > 0) {
          _controller.logTaskProgress(
            category,
            progress.bytesReceived ?? 0,
            progress.totalBytes,
          );
        } else {
          _controller.setTaskDetail(progress.stage);
        }
      }
      _controller.setTaskProgress(1.0, detail: 'Ready');
      _controller.log(
        category,
        'NewPipeStreamExtractor installed successfully.',
      );
    } finally {
      await installer.cleanup();
    }
  }

  Future<void> _installInnerTubeX() async {
    const category = 'Install/InnerTubeX';

    final installer = InnerTubeXInstaller();
    try {
      await for (final progress in installer.installJarOnly()) {
        _controller.log(category, progress.stage);

        if (progress.totalBytes != null && progress.totalBytes! > 0) {
          _controller.logTaskProgress(
            category,
            progress.bytesReceived ?? 0,
            progress.totalBytes,
          );
        } else {
          _controller.setTaskDetail(progress.stage);
        }
      }
      _controller.setTaskProgress(1.0, detail: 'Ready');
      _controller.log(
        category,
        'InnerTubeXStreamExtractor installed successfully.',
      );
    } finally {
      await installer.cleanup();
    }
  }

  Future<void> _installYtDlpAndNode() async {
    const category = 'Install/YT-DLP';

    final installer = YtDlpInstaller();
    var isDownloadingNode = false;
    try {
      await for (final progress in installer.installYtDlpAndNode()) {
        _controller.log(category, progress.stage);

        if (progress.stage.startsWith('Downloading Node.js')) {
          isDownloadingNode = true;
        }

        if (progress.totalBytes != null && progress.totalBytes! > 0) {
          _controller.logTaskProgress(
            category,
            progress.bytesReceived ?? 0,
            progress.totalBytes,
            taskProgressStart: isDownloadingNode ? 0.5 : 0.0,
            taskProgressEnd: isDownloadingNode ? 1.0 : 0.5,
          );
        } else {
          _controller.setTaskDetail(progress.stage);
        }
      }
      _controller.setTaskProgress(1.0, detail: 'Ready');
      _controller.log(category, 'yt-dlp and Node.js installed successfully.');
    } finally {
      await installer.cleanup();
    }
  }

  Future<void> _installCartridges() async {
    const category = 'Install/Cartridges';

    var toInstall = _options.selectedCartridges
        .where((p) => p.isSelected)
        .toList();

    if (toInstall.isEmpty && _options.autoInstallAllCartridges) {
      _controller.log(category, 'Fetching official cartridge catalog...');
      _controller.setTaskProgress(0.1, detail: 'Fetching cartridge catalog...');
      final result = await _cartridgeCatalog.fetchCatalog();
      if (result.cartridges.isEmpty) {
        throw StateError(
          result.errorMessage ??
              'Could not fetch any cartridges from repository.',
        );
      }
      toInstall = result.cartridges;
    }

    if (toInstall.isEmpty) {
      _controller.setTaskProgress(1.0, detail: 'None selected');
      _controller.log(category, 'No cartridges selected.');
      return;
    }

    final supportDir = await PreflightService.resolveSupportDirectory(
      overridePath: _options.supportDirOverride,
    );
    final baseCartridgesDir = Directory(p.join(supportDir.path, 'cartridges'));

    final installed = await _cartridgeCatalog.installSelectedCartridges(
      toInstall,
      baseCartridgesDir,
      onProgress: (completed, total, message) {
        final fraction = total > 0 ? completed / total : 1.0;
        _controller.setTaskProgress(
          0.1 + 0.9 * fraction,
          detail: message,
        );
      },
      onLog: (message) => _controller.log(category, message),
    );

    _controller.setInstalledCartridges(installed);
    _controller.setTaskProgress(
      1.0,
      detail: '${installed.length} cartridges installed',
    );
    _controller.log(
      category,
      'Installed ${installed.length} cartridges successfully.',
    );
  }

  Future<void> _writeManifestAndUninstaller() async {
    const category = 'Install/Finalize';
    final supportDir = await PreflightService.resolveSupportDirectory(
      overridePath: _options.supportDirOverride,
    );
    if (!await supportDir.exists()) {
      await supportDir.create(recursive: true);
    }

    final installDir =
        _session.installedApp ??
        Directory(
          _options.installDirectory.isNotEmpty
              ? _options.installDirectory
              : PreflightService.defaultInstallDirectory(_options.windowsScope),
        );

    final manifest = InstallManifest(
      version: WispInfo.version,
      installedAt: DateTime.now(),
      scope: _options.windowsScope,
      installDirectory: installDir.path,
      desktopShortcut: _options.createDesktopShortcut,
      startMenuShortcut: _options.createStartMenuShortcut,
      installedComponents: _controller.installedComponentSummary,
      installedCartridges: _controller.installedCartridgeNames,
    );

    final encoded = const JsonEncoder.withIndent('  ').convert(
      manifest.toJson(),
    );

    final supportManifestFile = File(
      p.join(supportDir.path, InstallManifest.fileName),
    );
    await supportManifestFile.writeAsString(encoded);

    if (!Platform.isMacOS && await installDir.exists()) {
      final installManifestFile = File(
        p.join(installDir.path, InstallManifest.fileName),
      );
      await installManifestFile.writeAsString(encoded);
    }

    if (Platform.isWindows && _session.installedExecutable != null) {
      _controller.setTaskProgress(
        0.5,
        detail: 'Registering Windows Apps & Features...',
      );
      _controller.log(category, 'Registering Windows uninstaller...');
      await WindowsIntegrationService.registerUninstaller(
        installDir: installDir,
        executable: _session.installedExecutable!,
        scope: _options.windowsScope,
        version: WispInfo.version,
        supportDir: supportDir,
      );
    }

    _controller.setTaskProgress(1.0, detail: 'Complete');
    _controller.log(category, 'Installation metadata finalized.');
  }

  Future<void> _removeShortcutsAndRegistry(
    ExistingInstallation existing,
  ) async {
    const category = 'Uninstall/OS';
    _controller.setTaskProgress(0.3, detail: 'Removing shortcuts...');
    if (Platform.isWindows) {
      await WindowsIntegrationService.removeShortcuts();
      await WindowsIntegrationService.unregisterUninstaller(
        scope: existing.scope,
      );
      await WindowsIntegrationService.unregisterUninstaller(
        scope: existing.scope == WindowsInstallScope.allUsers
            ? WindowsInstallScope.currentUser
            : WindowsInstallScope.allUsers,
      );
    } else if (Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        final files = [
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
        for (final f in files) {
          if (await f.exists()) await f.delete();
        }
      }
    }
    _controller.setTaskProgress(1.0, detail: 'Removed');
    _controller.log(category, 'Removed OS shortcuts and registry entries.');
  }

  Future<void> _removeAppFiles(ExistingInstallation existing) async {
    const category = 'Uninstall/Core';
    _controller.setTaskProgress(0.3, detail: 'Deleting application files...');

    if (Platform.isMacOS) {
      await _macOSAppInstaller.uninstall(
        installedApp: Directory(existing.executablePath),
      );
    } else {
      final installDir = Directory(existing.installDirectory);
      if (await installDir.exists()) {
        await installDir.delete(recursive: true);
      }
    }

    final supportDir = await PreflightService.resolveSupportDirectory(
      overridePath: _options.supportDirOverride,
    );
    final manifestFile = File(
      p.join(supportDir.path, InstallManifest.fileName),
    );
    if (!_options.removeUserDataOnUninstall && await manifestFile.exists()) {
      await manifestFile.delete();
    }

    _controller.setTaskProgress(1.0, detail: 'Removed');
    _controller.log(category, 'Removed wisp application files.');
  }

  Future<void> _removeUserData() async {
    const category = 'Uninstall/Data';
    final supportDir = await PreflightService.resolveSupportDirectory(
      overridePath: _options.supportDirOverride,
    );
    _controller.setTaskProgress(0.3, detail: supportDir.path);
    if (await supportDir.exists()) {
      await supportDir.delete(recursive: true);
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        final extras = <FileSystemEntity>[
          File(p.join(home, 'Library', 'Preferences', 'dev.wizeshi.wisp.plist')),
          Directory(p.join(home, 'Library', 'Caches', 'dev.wizeshi.wisp')),
          Directory(
            p.join(
              home,
              'Library',
              'Saved Application State',
              'dev.wizeshi.wisp.savedState',
            ),
          ),
        ];
        for (final entity in extras) {
          try {
            if (await entity.exists()) {
              await entity.delete(recursive: true);
            }
          } catch (_) {}
        }
      }
    }
    _controller.setTaskProgress(1.0, detail: 'Removed');
    _controller.log(category, 'Removed user data, runtimes, and cartridges.');
  }

  // ---------------------------------------------------------------------
  // Shared helpers
  // ---------------------------------------------------------------------

  Future<void> _copyDirectoryRecursive(
    Directory source,
    Directory destination, {
    void Function(int copied, int total)? onProgress,
  }) async {
    await destination.create(recursive: true);

    final entries = await source.list(recursive: true).toList();
    final files = entries.whereType<File>().toList();
    var copied = 0;

    for (final file in files) {
      final relativePath = p.relative(file.path, from: source.path);
      final destinationFile = File(p.join(destination.path, relativePath));
      await destinationFile.parent.create(recursive: true);
      await file.copy(destinationFile.path);

      copied++;
      onProgress?.call(copied, files.length);
    }
  }

  Future<File> _findFileNamed(Directory root, String name) async {
    final normalizedName = name.toLowerCase();
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      if (p.basename(entity.path).toLowerCase() == normalizedName) {
        return entity;
      }
    }
    throw StateError('Installed payload did not contain $name.');
  }

  /// Windows: EVB virtualizes a `payload/` folder placed next to the
  /// installer exe at pack time (see scripts/windows/build_installer.ps1).
  Directory resolveWindowsPayloadDir() {
    final exeDir = p.dirname(Platform.resolvedExecutable);
    return Directory(p.join(exeDir, 'payload'));
  }

  /// macOS: the app bundle is copied into this installer's own
  /// Contents/Resources/ at packaging time.
  Directory resolveMacOSAppBundle() {
    final exeDir = p.dirname(Platform.resolvedExecutable);
    return Directory(
      p.join(exeDir, '..', 'Resources', MacOSAppInstaller.appBundleName),
    );
  }

  /// Linux: the AppImage runtime sets $APPDIR to the mount point of the
  /// image while it's running.
  Directory resolveLinuxPayloadDir() {
    final appDir = Platform.environment['APPDIR'];
    if (appDir == null || appDir.isEmpty) {
      throw StateError(
        'APPDIR is not set. This installer must be run from within its '
        'AppImage, not invoked as a bare binary.',
      );
    }
    return Directory(p.join(appDir, 'usr', 'wisp_app_payload'));
  }
}
