import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/services/preflight_service.dart';

class WindowsIntegrationService {
  static String _psSingleQuote(String value) => value.replaceAll("'", "''");

  static String _uninstallRegKeyPath(WindowsInstallScope scope) {
    return scope == WindowsInstallScope.allUsers
        ? r'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\wisp'
        : r'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\wisp';
  }

  static String _regExeKeyPath(WindowsInstallScope scope) {
    return scope == WindowsInstallScope.allUsers
        ? r'HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\wisp'
        : r'HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\wisp';
  }

  /// Relaunches this installer with UAC elevation, passing [options] via a
  /// temporary JSON config file (including the invoking user's support directory).
  ///
  /// When packaged as a 7-Zip SFX, exiting the non-elevated instance early
  /// causes `7zSD.sfx` to delete the extracted temp directory (including
  /// `payload/` and `data/`) while the elevated instance is still running.
  /// This method therefore waits for the elevated process to exit before
  /// returning `true`. Once UAC is accepted and the elevated process starts,
  /// [onElevatedStarted] is invoked so the caller can hide its window.
  ///
  /// Returns `true` if the elevated process started (and has now exited),
  /// or `false` if UAC was declined or launch failed.
  static Future<bool> relaunchElevated(
    InstallOptions options, {
    Future<void> Function()? onElevatedStarted,
  }) async {
    final supportDir = await PreflightService.resolveSupportDirectory(
      overridePath: options.supportDirOverride,
    );
    final updatedOptions = options.copyWith(supportDirOverride: supportDir.path);

    final tempDir = await Directory.systemTemp.createTemp('wisp_uac_');
    final configFile = File(p.join(tempDir.path, 'elevated_config.json'));
    await configFile.writeAsString(jsonEncode(updatedOptions.toJson()));

    final exe = _psSingleQuote(Platform.resolvedExecutable);
    final arg = _psSingleQuote('--elevated-config=${configFile.path}');
    const readySentinel = 'WISP_ELEVATED_STARTED';

    final script = '''
\$ErrorActionPreference = 'Stop'
\$p = Start-Process -FilePath '$exe' -ArgumentList '$arg' -Verb RunAs -PassThru
if (-not \$p) { exit 1 }
Write-Output '$readySentinel'
[Console]::Out.Flush()
\$p.WaitForExit()
''';

    final process = await Process.start('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      script,
    ]);

    // Drain stderr so the subprocess can never block on a full pipe buffer.
    final stderrDrain = process.stderr.drain<void>();

    var elevatedStarted = false;
    await for (final line in process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      if (!elevatedStarted && line.trim() == readySentinel) {
        elevatedStarted = true;
        try {
          await onElevatedStarted?.call();
        } catch (_) {}
      }
    }

    await stderrDrain;
    await process.exitCode;

    if (!elevatedStarted) {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
      return false;
    }
    return true;
  }

  static Future<void> createShortcuts({
    required File executable,
    required Directory workingDirectory,
    required WindowsInstallScope scope,
    required bool desktop,
    required bool startMenu,
  }) async {
    final targetPath = _psSingleQuote(executable.path);
    final workingPath = _psSingleQuote(workingDirectory.path);

    if (desktop) {
      final desktopExpr = scope == WindowsInstallScope.allUsers
          ? '[Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory)'
          : '[Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)';
      await _runShortcutScript(
        directoryExpression: desktopExpr,
        targetPath: targetPath,
        workingPath: workingPath,
      );
    }

    if (startMenu) {
      final startMenuExpr = scope == WindowsInstallScope.allUsers
          ? "Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonStartMenu)) 'Programs'"
          : "Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::StartMenu)) 'Programs'";
      await _runShortcutScript(
        directoryExpression: startMenuExpr,
        targetPath: targetPath,
        workingPath: workingPath,
      );
    }
  }

  static Future<void> _runShortcutScript({
    required String directoryExpression,
    required String targetPath,
    required String workingPath,
  }) async {
    final script =
        '''
\$directory = $directoryExpression
[IO.Directory]::CreateDirectory(\$directory) | Out-Null
\$shell = New-Object -ComObject WScript.Shell
\$shortcut = \$shell.CreateShortcut((Join-Path \$directory 'wisp.lnk'))
\$shortcut.TargetPath = '$targetPath'
\$shortcut.WorkingDirectory = '$workingPath'
\$shortcut.IconLocation = '$targetPath,0'
\$shortcut.Save()
''';

    final result = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      script,
    ]);

    if (result.exitCode != 0) {
      throw ProcessException(
        'powershell',
        const [],
        'Failed to create wisp shortcut: ${result.stderr}',
        result.exitCode,
      );
    }
  }

  static Future<void> removeShortcuts() async {
    const script = r'''
$candidates = @(
  (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)) 'wisp.lnk'),
  (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory)) 'wisp.lnk'),
  (Join-Path (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::StartMenu)) 'Programs') 'wisp.lnk'),
  (Join-Path (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonStartMenu)) 'Programs') 'wisp.lnk')
)
foreach ($path in $candidates) {
  if ($path -and (Test-Path -LiteralPath $path)) {
    Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
  }
}
''';

    await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      script,
    ]);
  }

  static Future<void> registerUninstaller({
    required Directory installDir,
    required File executable,
    required WindowsInstallScope scope,
    required String version,
    required Directory supportDir,
  }) async {
    final uninstallPs1 = File(p.join(installDir.path, 'uninstall.ps1'));
    final uninstallCmd = File(p.join(installDir.path, 'uninstall.cmd'));

    final regPsPath = _uninstallRegKeyPath(scope);
    final installDirEscaped = _psSingleQuote(installDir.path);
    final supportDirEscaped = _psSingleQuote(supportDir.path);

    final psContent =
        '''
param([switch]\$Silent)
\$ErrorActionPreference = 'SilentlyContinue'
\$installDir = '$installDirEscaped'
\$supportDir = '$supportDirEscaped'
\$removeUserData = \$false

if (-not \$Silent) {
  Add-Type -AssemblyName System.Windows.Forms
  \$confirm = [System.Windows.Forms.MessageBox]::Show(
    "Are you sure you want to uninstall wisp?",
    "Uninstall wisp",
    [System.Windows.Forms.MessageBoxButtons]::YesNo,
    [System.Windows.Forms.MessageBoxIcon]::Question
  )
  if (\$confirm -ne [System.Windows.Forms.DialogResult]::Yes) { exit 0 }

  \$dataConfirm = [System.Windows.Forms.MessageBox]::Show(
    "Do you also want to remove user data, downloaded runtimes (Java, YT-DLP), and cartridges?`n`nPath: \$supportDir",
    "Remove user data?",
    [System.Windows.Forms.MessageBoxButtons]::YesNo,
    [System.Windows.Forms.MessageBoxIcon]::Question,
    [System.Windows.Forms.MessageBoxDefaultButton]::Button2
  )
  if (\$dataConfirm -eq [System.Windows.Forms.DialogResult]::Yes) {
    \$removeUserData = \$true
  }
}

Get-Process -Name 'wisp' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 400

\$shortcuts = @(
  (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop)) 'wisp.lnk'),
  (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory)) 'wisp.lnk'),
  (Join-Path (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::StartMenu)) 'Programs') 'wisp.lnk'),
  (Join-Path (Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::CommonStartMenu)) 'Programs') 'wisp.lnk')
)
foreach (\$sc in \$shortcuts) {
  if (\$sc -and (Test-Path -LiteralPath \$sc)) { Remove-Item -LiteralPath \$sc -Force }
}

if (Test-Path -LiteralPath '$regPsPath') {
  Remove-Item -LiteralPath '$regPsPath' -Recurse -Force
}

if (\$removeUserData -and \$supportDir -and (Test-Path -LiteralPath \$supportDir)) {
  Remove-Item -LiteralPath \$supportDir -Recurse -Force
}

\$cmdArg = "/c ping 127.0.0.1 -n 3 > nul & rmdir /s /q `"\$installDir`""
Start-Process -FilePath 'cmd.exe' -ArgumentList \$cmdArg -WindowStyle Hidden
''';

    await uninstallPs1.writeAsString(psContent);
    await uninstallCmd.writeAsString(
      '@echo off\r\npowershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0uninstall.ps1" %*\r\n',
    );

    final estimatedKb = await _computeDirectorySizeKb(installDir);
    final quietUninstall =
        'powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "${uninstallPs1.path}" -Silent';

    final regScript =
        '''
New-Item -Path '$regPsPath' -Force | Out-Null
Set-ItemProperty -Path '$regPsPath' -Name 'DisplayName' -Value 'wisp'
Set-ItemProperty -Path '$regPsPath' -Name 'DisplayVersion' -Value '${_psSingleQuote(version)}'
Set-ItemProperty -Path '$regPsPath' -Name 'Publisher' -Value 'wizeshi'
Set-ItemProperty -Path '$regPsPath' -Name 'InstallLocation' -Value '$installDirEscaped'
Set-ItemProperty -Path '$regPsPath' -Name 'DisplayIcon' -Value '${_psSingleQuote(executable.path)}'
Set-ItemProperty -Path '$regPsPath' -Name 'UninstallString' -Value '"${_psSingleQuote(uninstallCmd.path)}"'
Set-ItemProperty -Path '$regPsPath' -Name 'QuietUninstallString' -Value '${_psSingleQuote(quietUninstall)}'
Set-ItemProperty -Path '$regPsPath' -Name 'NoModify' -Type DWord -Value 1
Set-ItemProperty -Path '$regPsPath' -Name 'NoRepair' -Type DWord -Value 1
Set-ItemProperty -Path '$regPsPath' -Name 'EstimatedSize' -Type DWord -Value $estimatedKb
''';

    final result = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-Command',
      regScript,
    ]);

    if (result.exitCode != 0) {
      throw ProcessException(
        'powershell',
        const [],
        'Failed to register Windows uninstaller: ${result.stderr}',
        result.exitCode,
      );
    }
  }

  static Future<void> unregisterUninstaller({
    required WindowsInstallScope scope,
  }) async {
    final key = _regExeKeyPath(scope);
    await Process.run('reg', ['delete', key, '/f']);
  }

  static Future<int> _computeDirectorySizeKb(Directory dir) async {
    try {
      var totalBytes = 0;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          totalBytes += await entity.length();
        }
      }
      return (totalBytes / 1024).ceil();
    } catch (_) {
      return 0;
    }
  }

  static Future<void> launchAppNormally(
    String executablePath, {
    required bool isElevated,
  }) async {
    if (isElevated) {
      // Launching via explorer.exe spawns the child with the logged-in user's
      // standard (non-elevated) desktop token.
      await Process.start(
        'explorer.exe',
        [executablePath],
        mode: ProcessStartMode.detached,
      );
    } else {
      await Process.start(
        executablePath,
        const [],
        mode: ProcessStartMode.detached,
      );
    }
  }
}
